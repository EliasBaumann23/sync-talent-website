"""Focused tests of the keyless pull worker (Revision 3) with FICTIONAL documents.

    python tests/run_pull_tests.py SIGNATURE_DIR --clamd PATH --freshclam PATH

[MOCK BACKEND] one local server stands in for the Supabase endpoint, the storage link and Google's metadata server.
The tokens it hands out are NOT Google tokens: real Google authentication can only be verified on the hosted platform.
[real ClamAV] / [real qpdf] where marked. The backend's side of the same exchange is tested in tests/careers/apply."""
import base64, hashlib, http.client, json, os, shutil, signal, socket, subprocess, sys, tempfile, threading, time, uuid
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); sys.path.insert(0, ROOT); sys.path.insert(0, os.path.join(ROOT, 'tests'))
from app import clam, identity, server as srv, worker
import fixtures_rev1

sigdir = sys.argv[1]; arg = lambda n, d: sys.argv[sys.argv.index(n) + 1] if n in sys.argv else d
CLAMD, FRESHCLAM = arg('--clamd', shutil.which('clamd')), arg('--freshclam', shutil.which('freshclam'))
results = []


def check(name, ok, detail=''):
    results.append({'name': name, 'ok': bool(ok), 'detail': str(detail)[:900]})
    print(('PASS  ' if ok else 'FAIL  ') + name + ('' if ok else f'\n        {str(detail)[:900]}'), flush=True)


out = tempfile.mkdtemp(prefix='pull-'); fixtures_rev1.build(out)
GOOD = open(os.path.join(out, 'allowed', 'jpeg-plain.pdf'), 'rb').read()
BAD = open(os.path.join(out, 'bad', sorted(os.listdir(os.path.join(out, 'bad')))[0]), 'rb').read()
b64 = lambda b: base64.urlsafe_b64encode(b).rstrip(b'=').decode()


class Mock:
    """[MOCK BACKEND] scripted queue; records everything the worker sends."""
    def __init__(self):
        self.queue, self.docs, self.calls, self.results, self.meta, self.downloads = [], {}, [], [], [], []
        self.flavor, self.audience, self.poll_delay, self.result_status, self.lease_over = 'Google', None, 0, [], {}
        self.tokens, self.tickets, self.links = set(), set(), set()
        self.maintains, self.tasks, self.maintain_status = [], {}, 200
        mock = self

        class H(BaseHTTPRequestHandler):
            protocol_version = 'HTTP/1.1'
            def log_message(self, *_): pass
            def _send(self, status, raw, headers=None):
                self.send_response(status)
                for k, v in (headers or {}).items(): self.send_header(k, v)
                self.send_header('Content-Length', str(len(raw))); self.end_headers(); self.wfile.write(raw)
            def do_GET(self):
                if self.path.startswith('/computeMetadata/'):
                    mock.meta.append({'path': self.path, 'flavor': self.headers.get('Metadata-Flavor')})
                    from urllib.parse import parse_qs, urlsplit
                    aud = mock.audience or parse_qs(urlsplit(self.path).query).get('audience', [mock.url])[0]
                    token = f"{b64(json.dumps({'alg': 'RS256', 'kid': 'mock'}).encode())}.{b64(json.dumps({'iss': 'https://accounts.google.com', 'aud': aud, 'sub': '112233445566778899001', 'email': 'careers-scanner-runtime@fictional-project.iam.gserviceaccount.com', 'email_verified': True, 'iat': int(time.time()), 'exp': int(time.time()) + 3600}).encode())}.{b64(os.urandom(64))}"; mock.tokens.add(token)
                    return self._send(200, token.encode(), {'Metadata-Flavor': mock.flavor} if mock.flavor else {})
                d = mock.docs.get(self.path.split('?')[0].rsplit('careers-cv-quarantine/', 1)[-1]); mock.downloads.append(self.path.split('?')[0])
                if not d or d['mode'] == 'missing': return self._send(404, b'{}')
                if d['mode'] == 'redirect': return self._send(302, b'', {'Location': f'{mock.origin}/elsewhere'})
                self._send(200, d['bytes'][:-5] if d['mode'] == 'short' else d['bytes'] + b'xxxxx' if d['mode'] == 'long' else d['bytes'])
            def do_POST(self):
                body = json.loads(self.rfile.read(int(self.headers.get('Content-Length') or 0)) or b'{}'); auth = self.headers.get('X-Careers-Scanner-Identity') or ''; assert not self.headers.get('Authorization')
                if body.get('action') == 'maintain':
                    mock.maintains.append(body)
                    return self._send(mock.maintain_status, json.dumps({'ok': True, 'tasks': mock.tasks}).encode())
                mock.calls.append({'action': body.get('action'), 'auth': auth, 'path': self.path, 'at': time.monotonic()})
                if body.get('action') == 'poll':
                    time.sleep(mock.poll_delay); return self._send(200, json.dumps({'ok': True, 'waiting': min(10, len(mock.queue)), 'released': 0}).encode())
                if body.get('action') == 'lease':
                    if not mock.queue: return self._send(200, b'{"ok":true,"document":null}')
                    d = mock.queue.pop(0); ticket = 'v1.' + b64(os.urandom(60)) + '.' + b64(os.urandom(32)); mock.tickets.add(ticket)
                    link = d.get('link') or f"{mock.origin}/storage/v1/object/sign/careers-cv-quarantine/{d['path']}?token={b64(os.urandom(40))}"; mock.links.add(link)
                    until = datetime.fromtimestamp(time.time() + d.get('lease', 300), timezone.utc).strftime('%Y-%m-%dT%H:%M:%S.%f')[:-3] + 'Z'
                    doc = {'document_id': d['id'], 'request_id': d['request'], 'sha256': d['sha'], 'size_bytes': len(d['bytes']), 'lease_expires_at': until, 'download_url': link, 'ticket': ticket, **d.get('over', {})}
                    d['ticket'] = ticket; return self._send(200, json.dumps({'ok': True, 'document': doc}).encode())
                if body.get('action') == 'result':
                    status = mock.result_status.pop(0) if mock.result_status else 200; mock.results.append({**body, 'status': status})
                    return self._send(status, json.dumps({'ok': status == 200, 'outcome': 'recorded'}).encode())
                self._send(400, b'{}')

        self.server = ThreadingHTTPServer(('127.0.0.1', 0), H); self.server.daemon_threads = True; self.port = self.server.server_address[1]
        self.origin = f'http://127.0.0.1:{self.port}'; self.url = f'{self.origin}/functions/v1/careers-scanner'
        threading.Thread(target=self.server.serve_forever, daemon=True).start()

    def add(self, data, **over):
        d = {'id': str(uuid.uuid4()), 'request': str(uuid.uuid4()), 'bytes': data, 'sha': hashlib.sha256(data).hexdigest(), 'path': f'{uuid.uuid4()}/{uuid.uuid4()}', 'mode': 'ok', **over}
        self.queue.append(d); self.docs[d['path']] = d; return d

    def reset(self):
        self.queue.clear(); self.calls.clear(); self.results.clear(); self.downloads.clear(); self.meta.clear(); self.result_status = []


def start(mock, env_over=None):
    run = tempfile.mkdtemp(prefix='pull-run-'); logf = open(os.path.join(run, 'service.log'), 'wb'); s = socket.socket(); s.bind(('127.0.0.1', 0)); p = s.getsockname()[1]; s.close()
    env = {'PATH': os.environ['PATH'], 'LD_LIBRARY_PATH': os.environ.get('LD_LIBRARY_PATH', ''), 'PORT': str(p), 'SCANNER_DB_DIR': sigdir, 'SCANNER_RUN_DIR': os.path.join(run, 'r'), 'SCANNER_CLAMD_BIN': CLAMD,
           'SCANNER_FRESHCLAM_BIN': FRESHCLAM, 'SCANNER_UPDATE_SIGNATURES': '0', 'SCANNER_BACKEND_URL': mock.url, 'SCANNER_TEST_LOCAL_BACKEND': '1', 'GCE_METADATA_HOST': f'127.0.0.1:{mock.port}', **(env_over or {})}
    proc = subprocess.Popen([sys.executable, '-m', 'app.server'], cwd=ROOT, env=env, stdout=logf, stderr=subprocess.STDOUT); t0 = time.monotonic()
    while time.monotonic() - t0 < 20:
        try: socket.create_connection(('127.0.0.1', p), 1).close(); break
        except OSError: time.sleep(0.05)
    return {'proc': proc, 'port': p, 'log': os.path.join(run, 'service.log'), 'run': os.path.join(run, 'r'), 'boot': round(time.monotonic() - t0, 2)}


def stop(svc):
    if svc['proc'].poll() is None:
        svc['proc'].send_signal(signal.SIGTERM)
        try: svc['proc'].wait(15)
        except subprocess.TimeoutExpired: svc['proc'].kill()


def call(svc, method, path, body=None, headers=None, timeout=600):
    c = http.client.HTTPConnection('127.0.0.1', svc['port'], timeout=timeout); t = time.monotonic(); c.request(method, path, body=body, headers=headers or {})
    r = c.getresponse(); raw = r.read(); c.close()
    try: return r.status, json.loads(raw), round(time.monotonic() - t, 2)
    except ValueError: return r.status, {}, round(time.monotonic() - t, 2)


def events(svc): return [json.loads(l) for l in open(svc['log']) if l.startswith('{')]
def children(svc): return subprocess.run(['pgrep', '-P', str(svc['proc'].pid)], capture_output=True, text=True).stdout.split()
ENGINE_EVENTS = {'signature_update', 'signatures_verified', 'engine_ready', 'engine_failed', 'inspected'}

# ------------------------------------------------------------------ W1-W4: empty queue, identity, configuration (no engine at all)
mock = Mock(); svc = start(mock)
s1, b1, t1 = call(svc, 'POST', '/v1/run', body=b'{}'); s2, b2, t2 = call(svc, 'POST', '/v1/run'); ev = events(svc)
check(f'W1 [MOCK BACKEND] empty queue: the run asks once and ends; the scanning engine is NOT started (no clamd process, no socket, no signature update, no engine event). Measured locally: process start {svc["boot"]} s, first run {t1} s, second {t2} s',
      (s1, s2) == (200, 200) and b1 == {'ok': True, 'waiting': 0, 'engine': 'not_started', 'leased': 0, 'reported': 0, 'unreported': 0, 'maintenance': {}} and b2 == b1 and children(svc) == [] and not os.path.exists(os.path.join(svc['run'], 'clamd.sock'))
      and not [e for e in ev if e['event'] in ENGINE_EVENTS] and [c['action'] for c in mock.calls] == ['poll', 'poll'], f'{s1} {b1} {s2} {b2} children={children(svc)} {[e["event"] for e in ev]} {[c["action"] for c in mock.calls]}')
m = mock.meta[0] if mock.meta else {}
check('W2 [MOCK metadata server] identity: one token request with the Metadata-Flavor header, for exactly the backend address as audience, format=full; the token is cached and sent in its own header (never "Authorization") with every backend call; no key file or secret is configured',
      len(mock.meta) == 1 and m['flavor'] == 'Google' and m['path'] == '/computeMetadata/v1/instance/service-accounts/default/identity?audience=' + mock.url.replace(':', '%3A').replace('/', '%2F') + '&format=full'
      and all(c['auth'] in mock.tokens and c['path'] == '/functions/v1/careers-scanner' for c in mock.calls) and not [k for k in os.environ if 'SA_KEY' in k], f'{mock.meta} {mock.calls}')
d = mock.add(GOOD); s3, b3, _ = call(svc, 'GET', '/readyz'); h = {'Content-Type': 'application/pdf', 'X-Request-Id': d['request'], 'X-Document-Id': d['id'], 'X-Content-Sha256': d['sha']}
s4, b4, _ = call(svc, 'POST', '/v1/inspect', body=GOOD, headers=h); s5, _, _ = call(svc, 'GET', '/v1/run'); s6, _, _ = call(svc, 'POST', '/v1/run/x')
check('W3 the earlier push endpoints are closed: /readyz and /v1/inspect answer 404 and start nothing; only POST /v1/run exists', (s3, s4, s5, s6) == (404, 404, 404, 404) and children(svc) == [], f'{s3} {s4} {s5} {s6} {children(svc)}')
stop(svc); mock.reset()
bad_urls = ['', 'https://evil.example/functions/v1/careers-scanner', 'http://abcdefghijklmnopqrst.supabase.co/functions/v1/careers-scanner', 'https://abcdefghijklmnopqrst.supabase.co/functions/v1/careers-scanner/x',
            'https://abcdefghijklmnopqrst.supabase.co.evil.example/functions/v1/careers-scanner', 'https://abcdefghijklmnopqrst.supabase.co/functions/v1/other', mock.url]
refused = []
for u in bad_urls:
    try: worker.Backend(u, identity.Identity(u)); refused.append(False)
    except ValueError: refused.append(True)
ok_url = worker.Backend('https://abcdefghijklmnopqrst.supabase.co/functions/v1/careers-scanner', identity.Identity('x'))
svc = start(mock, {'SCANNER_BACKEND_URL': 'https://evil.example/functions/v1/careers-scanner'}); s, b, _ = call(svc, 'POST', '/v1/run'); stop(svc)
check('W4 configuration: only the project\'s own Supabase endpoint over https is accepted as backend (a local address only with the test switch); otherwise every run answers 503 "not_configured" and contacts nothing',
      all(refused) and ok_url.secure and (s, b) == (503, {'ok': False, 'error': 'not_configured'}) and not mock.calls and not mock.meta, f'{refused} {s} {b} {mock.calls}')

# identity failures, in process
seen = []; srv.log = lambda event, **f: seen.append({'event': event, **f})
class P:
    def poll(self): return None
class NoEngine:
    """Any use of the engine in these tests would be an error."""
    cfg = srv.Config; failed = False; ready = threading.Event(); started = 0
    def ensure_started(self): self.started += 1
    def alive(self): return False
ne = NoEngine(); outs = []
for name, setup in [('answer without the metadata header', lambda: setattr(mock, 'flavor', None)), ('token for another audience', lambda: (setattr(mock, 'flavor', 'Google'), setattr(mock, 'audience', 'https://other.example'))),
                    ('metadata server unreachable', lambda: None)]:
    setup(); mock.calls.clear(); mock.add(GOOD)
    ident = identity.Identity(mock.url, '127.0.0.1:9' if 'unreachable' in name else f'127.0.0.1:{mock.port}', timeout=2)
    outs.append((name, worker.run_once(ne, worker.Backend(mock.url, ident, True)), len(mock.calls)))
mock.flavor, mock.audience = 'Google', None; mock.reset()
check('W5 [MOCK metadata server] no trustworthy identity token (answer without the platform header, token for another audience, server unreachable): the run ends with 503 and the backend is never contacted',
      all(o == (503, {'ok': False, 'waiting': 0, 'engine': 'not_started', 'leased': 0, 'reported': 0, 'unreported': 0, 'error': 'identity_unavailable'}) and n == 0 for _, o, n in outs) and ne.started == 0, outs)

# ------------------------------------------------------------------ W6-W7: real engine through the service process
for i in range(23): mock.add([GOOD, BAD, clam.TEST_STRING][i % 3] if i < 3 else GOOD + b'\n%' + str(i).encode())
first3 = list(mock.queue[:3]); svc = start(mock); s, b, took = call(svc, 'POST', '/v1/run'); ev = events(svc); order = [e['event'] for e in ev]
res = {r['ticket']: r for r in mock.results}; by = lambda d: res.get(d.get('ticket'), {}).get('response', {})
r0, r1, r2 = by(first3[0]), by(first3[1]), by(first3[2])
check(f'W6 [real ClamAV, real qpdf, MOCK BACKEND] work waiting: the engine starts only after the poll, signatures are verified before the first lease, each document is fetched through its own link and reported with its ticket ({took} s for 20 documents incl. engine start)',
      s == 200 and b['engine'] == 'ready' and order.index('signatures_verified') < order.index('inspected') and [c['action'] for c in mock.calls[:2]] == ['poll', 'lease']
      and all(set(r) == {'action', 'ticket', 'response', 'status'} for r in mock.results) and all(by(d).get(k) == v for d in first3 for k, v in (('request_id', d['request']), ('document_id', d['id']), ('sha256', d['sha']), ('size_bytes', len(d['bytes']))))
      and (r0['pdf_inspection']['result'], r0['malware_scan']['result'], r0['retryable'], r0['policy_version']) == ('passed', 'clean', False, '1.1.0') and r1['pdf_inspection']['result'] == 'rejected' and r1['malware_scan']['result'] == 'clean'
      and r2['malware_scan']['result'] == 'infected' and len(set(mock.downloads)) == 20, f'{s} {b} {order[:8]} {json.dumps([r0, r1, r2])[:600]}')
check(f'W7 [real engines] bounded batch: 23 documents waiting, {worker.MAX_DOCUMENTS_PER_RUN} leased and reported in one run, the rest left for the next run; one lease at a time (each lease follows the previous report)',
      (b['leased'], b['reported'], b['unreported'], len(mock.queue), len(mock.results)) == (20, 20, 0, 3, 20)
      and [c['action'] for c in mock.calls] == ['poll'] + ['lease', 'result'] * 20, f"{b} queue={len(mock.queue)} {[c['action'] for c in mock.calls][:9]}")
# overlapping invocations
mock.poll_delay = 1.5; rs = [None, None]
def go(i): rs[i] = call(svc, 'POST', '/v1/run')
n0 = len([c for c in mock.calls if c['action'] == 'poll']); ts = [threading.Thread(target=go, args=(i,)) for i in (0, 1)]; ts[0].start(); time.sleep(0.4); ts[1].start(); [t.join() for t in ts]; mock.poll_delay = 0
check('W8 [real service] overlapping scheduler invocations: the second one is answered 429 "busy" at once and contacts nothing; the first one completes (3 remaining documents)',
      rs[1][0] == 429 and rs[1][1] == {'ok': False, 'error': 'busy'} and rs[1][2] < 0.5 and rs[0][0] == 200 and rs[0][1]['leased'] == 3 and len([c for c in mock.calls if c['action'] == 'poll']) - n0 == 1, rs)
text = open(svc['log']).read()
check('W9 logs: no identity token, lease ticket or download link (nor any part of a link\'s token) appears in the service log; documents are named by identifier only',
      not [x for x in list(mock.tokens) + list(mock.tickets) + list(mock.links) if x in text] and 'token=' not in text and 'Bearer' not in text and 'storage/v1' not in text and 'document_reported' in text, text[-400:])
stop(svc); mock.reset()

# ------------------------------------------------------------------ W10-W13: in-process engine [real ClamAV]
class C(srv.Config):
    db_dir = sigdir; run_dir = tempfile.mkdtemp(prefix='pull-eng-'); clamd = CLAMD; freshclam = FRESHCLAM; update_enabled = False
eng = srv.Engine(C); eng.ensure_started(); eng.ready.wait(120); be = worker.Backend(mock.url, identity.Identity(mock.url, f'127.0.0.1:{mock.port}'), True)
fine = mock.add(GOOD + b'\n%fine')
cases = [mock.add(GOOD + b'\n%a', link='https://evil.example/storage/v1/object/sign/careers-cv-quarantine/' + f'{uuid.uuid4()}/{uuid.uuid4()}?token=' + 'T' * 40),
         mock.add(GOOD + b'\n%b', link=f'{mock.origin}/storage/v1/object/sign/careers-cv/{uuid.uuid4()}/{uuid.uuid4()}?token=' + 'T' * 40),
         mock.add(GOOD + b'\n%c', link=f'{mock.origin}/storage/v1/object/sign/careers-cv-quarantine/../../rest/v1/x?token=' + 'T' * 40),
         mock.add(GOOD + b'\n%d', mode='redirect'), mock.add(GOOD + b'\n%e', mode='short'), mock.add(GOOD + b'\n%f', mode='long'), mock.add(GOOD + b'\n%g', mode='missing'),
         mock.add(GOOD + b'\n%h', sha=hashlib.sha256(b'other bytes').hexdigest())]
seen.clear(); st, o = worker.run_once(eng, be); res = {r['ticket']: r for r in mock.results}
check('W10 [real ClamAV, MOCK BACKEND] the worker fetches only the one leased object from the quarantine location of its own backend, never follows a redirect, accepts exactly the leased size and checksum: anything else is reported as a failure and NOT inspected',
      st == 200 and o['reported'] == 9 and 'response' in res[fine['ticket']] and [res[c['ticket']].get('failure') for c in cases] == ['download_failed'] * 7 + ['checksum_mismatch'] and all('response' not in res[c['ticket']] for c in cases)
      and len([e for e in seen if e['event'] == 'inspected']) == 1 and '/elsewhere' not in mock.downloads and not [p for p in mock.downloads if 'rest/v1' in p or 'careers-cv/' in p], f'{st} {o} {[res[c["ticket"]].get("failure") for c in cases]} {mock.downloads[-4:]}')
mock.reset(); outs = []
for name, over in [('document identifier not an identifier', {'over': {'document_id': 'x'}}), ('size above 10 MB', {'over': {'size_bytes': 10_485_761}}), ('lease ending before a report could arrive', {'lease': 100}),
                   ('ticket missing', {'over': {'ticket': None}}), ('checksum malformed', {'over': {'sha256': 'abc'}})]:
    mock.reset(); mock.add(GOOD, **over); st, o = worker.run_once(eng, be); outs.append((name, st, o.get('error'), o['leased'], len(mock.results), len(mock.downloads)))
check('W11 [MOCK BACKEND] a lease that is not exactly what the contract states is not processed: nothing is downloaded, inspected or reported', all(x[1:] == (503, 'lease_malformed', 0, 0, 0) for x in outs), outs)
mock.reset(); mock.add(GOOD + b'\n%r1'); mock.add(GOOD + b'\n%r2'); mock.add(GOOD + b'\n%r3'); mock.result_status = [500, 200, 409, 403]; st, o = worker.run_once(eng, be)
check('W12 [MOCK BACKEND] reports: a report that got no usable answer is sent once more with the same ticket; "409" (the backend already has it) and a refusal are not repeated',
      (o['reported'], o['unreported'], [r['status'] for r in mock.results]) == (2, 1, [500, 200, 409, 403]) and mock.results[0]['ticket'] == mock.results[1]['ticket'], f"{o} {[r['status'] for r in mock.results]}")
mock.reset(); mock.add(GOOD); st1, o1 = worker.run_once(eng, be, budget=worker.PER_DOCUMENT_RESERVE_S - 1); n1 = [c['action'] for c in mock.calls]
eng.verified = None; eng.last_reload_attempt = time.time(); mock.calls.clear(); st2, o2 = worker.run_once(eng, be); n2 = [c['action'] for c in mock.calls]
eng.last_reload_attempt = 0; mock.calls.clear(); st3, o3 = worker.run_once(eng, be); n3 = [c['action'] for c in mock.calls]
check('W13 [real ClamAV] fail closed: not enough time left for a whole document -> nothing leased; signatures not verified -> nothing leased ("signatures_not_verified"); after a verified reload the same document is leased and reported',
      (o1['leased'], n1) == (0, ['poll']) and (st2, o2['engine'], o2['leased'], n2) == (200, 'signatures_not_verified', 0, ['poll']) and (o3['engine'], o3['leased'], o3['reported'], n3) == ('ready', 1, 1, ['poll', 'lease', 'result', 'lease']), f'{o1} {n1} | {o2} {n2} | {o3} {n3}')
blind = srv.Engine(C); blind.proc = P(); blind.ready.set(); blind.requested = True; blind.sock = os.path.join(tempfile.mkdtemp(), 'none'); mock.reset(); mock.add(GOOD); st, o = worker.run_once(blind, be)
check('W14 [MOCK ENGINE] an engine that does not answer: nothing is leased, nothing is reported', (o['leased'], o['reported'], [c['action'] for c in mock.calls]) == (0, 0, ['poll']) and o['engine'] != 'ready', f'{st} {o}')
check('W15 limits: one document fits its reserve (10 download + 36 checks + 150 report + 4 = 200 s); the 12 s inspection and 22 s scan fit the 36 s document budget; a run (570 s) ends before the 600 s platform timeout; the reserve is shorter than the 300 s lease; a poll or report may take as long as one backend invocation (150 s); after the longest poll the worst engine start and one document still fit',
      worker.PER_DOCUMENT_RESERVE_S == 200 and worker.POLL_TIMEOUT_S >= 150 and worker.RESULT_TIMEOUT_S >= 150 and worker.RUN_BUDGET_S - worker.POLL_TIMEOUT_S - worker.PER_DOCUMENT_RESERVE_S >= 0 and srv.Config.inspect_timeout_s + srv.Config.scan_timeout_s + 2 <= worker.DOCUMENT_BUDGET_S and worker.RUN_BUDGET_S < 600 and worker.PER_DOCUMENT_RESERVE_S < 300
      and worker.RUN_BUDGET_S - worker.PER_DOCUMENT_RESERVE_S >= srv.Config.start_timeout_s + srv.Config.startup_update_timeout_s)
# hosted qualification endpoint
mock.reset(); n_inspected = len([e for e in seen if e['event'] == 'inspected']); st, q = worker.qualify(eng, be); c = q['checks']; qtext = json.dumps(q)
refusals = [x for x in mock.calls if x['action'] == 'poll'][3:]
check('W16 [real ClamAV, real qpdf, MOCK BACKEND] qualification run: reports the identity claims (never the token), three accepted polls with timings, sends a token for another audience, an altered token and no token, cold-start and signature figures, both checks on four synthetic inputs, and memory; nothing is leased',
      st == 200 and c['identity']['audience_is_backend'] and c['backend_accepts_identity']['statuses'] == [200, 200, 200] and len(mock.calls) == 6 and [bool(x['auth']) for x in mock.calls] == [True] * 5 + [False]
      and len({x['auth'] for x in mock.calls[:3]}) == 1 and mock.calls[3]['auth'] != mock.calls[0]['auth'] and c['engine']['ok'] and (c['synthetic_clean_pdf']['pdf'], c['synthetic_clean_pdf']['scan']) == ('passed', 'clean')
      and c['synthetic_pdf_with_active_content']['pdf'] == 'rejected' and c['antivirus_test_string']['scan'] == 'infected' and c['antivirus_test_string_in_pdf']['scan'] == 'infected' and c['resources']['service_peak_mb'] > 5
      and not [t for t in mock.tokens if t in qtext] and 'lease' not in [x['action'] for x in mock.calls] and len(qtext) < 16000, qtext[:1500])
mock.reset(); mock.maintains.clear(); mock.tasks = {'email_retry': {'ran': True, 'processed': 2, 'failed': 0}, 'cv_backup': {'ran': True, 'processed': 0, 'failed': 1}, 'retention_check': 'deferred', 'upload_cleanup': {'ran': False}, 'Bad Name': {'ran': True}}
st, o = worker.run_once(eng, be); sent = list(mock.maintains); mock.maintain_status = 500; st2, o2 = worker.run_once(eng, be); mock.maintain_status = 200; mock.tasks = {}
st3, o3 = worker.run_once(eng, be, budget=10)
check('W18 [MOCK BACKEND] maintenance trigger: every run ends by asking the backend once, with no parameter; the answer is reduced to a status per process; a failing or unreachable maintenance call never fails the run; no time left: not asked',
      (st, o['maintenance']) == (200, {'email_retry': 'ok', 'cv_backup': 'failed', 'retention_check': 'deferred', 'upload_cleanup': 'busy'}) and sent == [{'action': 'maintain'}]
      and (st2, o2['maintenance']) == (200, 'unavailable') and (st3, o3['maintenance']) == (200, 'no_time'), f'{st} {o} {sent} {st2} {o2} {st3} {o3}')
eng.stop()
svc = start(mock); s1, _, _ = call(svc, 'POST', '/v1/qualify'); stop(svc); svc = start(mock, {'SCANNER_QUALIFY': '1'}); mock.reset(); s2, b2, _ = call(svc, 'POST', '/v1/qualify'); s3, _, _ = call(svc, 'GET', '/v1/qualify'); stop(svc)
check('W17 [real service] the qualification endpoint does not exist (404) unless the service was deployed with SCANNER_QUALIFY=1; with it, POST /v1/qualify answers the complete report (the mock backend accepts every token, so the three refusal checks cannot pass here: hosted only)',
      s1 == 404 and s3 == 404 and s2 == 200 and b2.get('checks', {}).get('engine', {}).get('ok') is True and b2['checks']['synthetic_clean_pdf']['ok'] and b2['checks']['antivirus_test_string']['ok'], f'{s1} {s2} {s3} {json.dumps(b2)[:600]}')

failed = [r for r in results if not r['ok']]
json.dump({'results': results}, open(os.path.join(out, 'pull-results.json'), 'w'), indent=1)
print(f"\n{len(results) - len(failed)} passed, {len(failed)} failed   (results: {out}/pull-results.json)"); os._exit(1 if failed else 0)
