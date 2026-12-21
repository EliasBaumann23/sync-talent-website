"""Hosted check of the signed download link, run by Lovable from its own workspace after approval (it holds the
project's service key; the key is read from the environment and never printed).

TEMPORARY HOSTED OBJECT: one synthetic PDF in the private bucket careers-cv-quarantine, removed at the end whatever
happens; the bucket must be empty before and after. No database record is created.

Checks, with the worker's own code (app/worker.py): the real link has the form the worker accepts; the worker downloads
exactly the stored bytes through it; a link for another object, another bucket or with an altered token is refused by
the storage service; the link stops working after its 120 seconds."""
import hashlib, json, os, sys, time, urllib.error, urllib.request, uuid
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'services', 'careers-scanner'))
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'scanner'))
from app import identity, worker

REF, BUCKET = 'whshftshatlasonqjsxe', 'careers-cv-quarantine'
BASE = f'https://{REF}.supabase.co'; KEY = os.environ['SUPABASE_SERVICE_ROLE_KEY']; path = f'{uuid.uuid4()}/{uuid.uuid4()}'
results = []


def check(name, ok, detail=''): results.append(ok); print(('PASS  ' if ok else 'FAIL  ') + name + ('' if ok else f'   {detail}'))


def api(method, url, body=None, content='application/json'):
    headers = {'Authorization': f'Bearer {KEY}', 'apikey': KEY}
    if body is not None: headers['Content-Type'] = content   # the storage service refuses a JSON content type without a body
    req = urllib.request.Request(BASE + url, data=body, method=method, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=30) as r: return r.status, r.read()
    except urllib.error.HTTPError as e: return e.code, b''


def listed(): return json.loads(api('POST', f'/storage/v1/object/list/{BUCKET}', json.dumps({'prefix': '', 'limit': 100}).encode())[1] or b'[]')


def status(url):
    try:
        with urllib.request.urlopen(url, timeout=30) as r: return r.status
    except urllib.error.HTTPError as e: return e.code


if listed(): sys.exit('STOPPED: the quarantine bucket is not empty; nothing was changed')
data = worker.synthetic_pdf(); backend = worker.Backend(f'{BASE}/functions/v1/careers-scanner', identity.Identity('unused'))
try:
    s, _ = api('POST', f'/storage/v1/object/{BUCKET}/{path}', data, 'application/pdf'); check('synthetic PDF stored in quarantine', s == 200, s)
    s, raw = api('POST', f'/storage/v1/object/sign/{BUCKET}/{path}', json.dumps({'expiresIn': 120}).encode()); t0 = time.time()
    link = f"{BASE}/storage/v1{json.loads(raw)['signedURL']}" if s == 200 else ''
    check('the real signed link has exactly the form the worker accepts', bool(backend.link.match(link)), f'status {s}, form: {link.split("?")[0][len(BASE):]}?token=<{len(link.split("token=")[-1])} characters>')
    got = backend.fetch(link, len(data), 10) if link else b''
    check('the worker downloads the stored bytes through it (size and SHA-256 equal)', hashlib.sha256(got).hexdigest() == hashlib.sha256(data).hexdigest())
    other = link.replace(path, f'{uuid.uuid4()}/{uuid.uuid4()}'); i = len(link) - 20; altered = link[:i] + ('A' if link[i] != 'A' else 'B') + link[i + 1:]
    check('the link opens nothing else: another object, the staff bucket, an altered token', all(status(u) >= 400 for u in (other, link.replace(BUCKET, 'careers-cv'), altered)))
    check('without the link the object is not readable', status(f'{BASE}/storage/v1/object/{BUCKET}/{path}') >= 400 and status(f'{BASE}/storage/v1/object/public/{BUCKET}/{path}') >= 400)
    time.sleep(max(0, 125 - (time.time() - t0))) if os.environ.get("LINK_EXPIRY", "1") == "1" else None
    if os.environ.get('LINK_EXPIRY', '1') == '1': check('the link has stopped working after 120 seconds', status(link) >= 400)
finally:
    s, _ = api('DELETE', f'/storage/v1/object/{BUCKET}/{path}'); check('the temporary object was deleted', s == 200, s); left = listed()
    check('the temporary object is removed and the bucket is empty again', left == [], f'{len(left)} object(s) left: remove {path}')
sys.exit(0 if all(results) else 1)
