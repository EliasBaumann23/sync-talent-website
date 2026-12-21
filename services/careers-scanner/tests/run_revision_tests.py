"""Focused tests of the Stage 4.2B review corrections (ATLAS-SCN-02, -03, -04) with FICTIONAL documents.

    python tests/run_revision_tests.py SIGNATURE_DIR --clamd PATH --freshclam PATH

Part P: PDF policy 1.1.0 regression documents, real qpdf, in the limited child process.
Part R: readiness and signature verification with a real ClamAV daemon and real signatures ([MOCK ENGINE] where marked).
Part T: time limits. The complete suite is tests/run_tests.py; this file runs only what the corrections changed."""
import hashlib, http.client, json, os, shutil, signal, socket, subprocess, sys, tempfile, threading, time, uuid
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); sys.path.insert(0, ROOT); sys.path.insert(0, os.path.join(ROOT, 'tests'))
from app import clam, policy, server as srv
import fixtures_rev1

sigdir = sys.argv[1]; arg = lambda n, d: sys.argv[sys.argv.index(n) + 1] if n in sys.argv else d
CLAMD, FRESHCLAM = arg('--clamd', shutil.which('clamd')), arg('--freshclam', shutil.which('freshclam'))
results = []


def check(name, ok, detail=''):
    results.append({'name': name, 'ok': None if ok is None else bool(ok), 'detail': str(detail)[:700]})
    print(('NOT EXECUTED  ' if ok is None else 'PASS  ' if ok else 'FAIL  ') + name + ('' if ok else f'\n        {str(detail)[:700]}'), flush=True)


# ------------------------------------------------------------------ Part P
out = tempfile.mkdtemp(prefix='rev1-'); fixtures_rev1.build(out); wrong = {'allowed': [], 'bad': []}; slow = 0
for d in ('allowed', 'bad'):
    for f in sorted(os.listdir(os.path.join(out, d))):
        t = time.monotonic(); r = srv.inspect_pdf(open(os.path.join(out, d, f), 'rb').read(), 12); slow = max(slow, time.monotonic() - t)
        if not (r == ('passed', []) if d == 'allowed' else (r[0] == 'rejected' and f.split('--')[0] in r[1])): wrong[d].append(f'{f}: {r}')
names = lambda d, w: [f for f in sorted(os.listdir(os.path.join(out, d))) if w(f)]
act = lambda f: any(k in f for k in ('action', 'link', 'destination', 'bookmark'))
check(f'P1 [real qpdf] actions: nothing may open a web address or a program by itself ({len(names("bad", act))} rejected); an open destination, clicked web links, a bookmark and a web base address stay allowed ({len(names("allowed", act))})',
      not [w for w in wrong['bad'] + wrong['allowed'] if act(w.split(':')[0])], '; '.join(wrong['bad'] + wrong['allowed']))
check(f'P2 [real qpdf] image size accounting: {len(names("bad", lambda f: not act(f)))} documents whose images decode beyond the limits, hide a layer in front of the image codec, or are not image data, are rejected',
      not [w for w in wrong['bad'] if not act(w.split(':')[0])], '; '.join(wrong['bad']))
check(f'P3 [real qpdf] {len(names("allowed", lambda f: not act(f)))} ordinary image encodings still pass (JPEG alone and behind Flate, ASCII85, ASCIIHex, RunLength; fax; JPEG 2000; six colour pages at 300 dpi)',
      not [w for w in wrong['allowed'] if not act(w.split(':')[0])], '; '.join(wrong['allowed']))
check('P4 the slowest regression document stays far inside the 10-second processor limit and 12-second wall limit', slow < 5, f'{slow:.2f} s')


# ------------------------------------------------------------------ helpers
def start(env_over, db=sigdir):
    run = tempfile.mkdtemp(prefix='scn-run-'); logf = open(os.path.join(run, 'service.log'), 'wb'); port = socket.socket(); port.bind(('127.0.0.1', 0)); p = port.getsockname()[1]; port.close()
    env = {'PATH': os.environ['PATH'], 'LD_LIBRARY_PATH': os.environ.get('LD_LIBRARY_PATH', ''), 'PORT': str(p), 'SCANNER_DB_DIR': db, 'SCANNER_RUN_DIR': os.path.join(run, 'r'), 'SCANNER_CLAMD_BIN': CLAMD, 'SCANNER_FRESHCLAM_BIN': FRESHCLAM,
           'SCANNER_DIRECT_API': '1', 'SCANNER_UPDATE_SIGNATURES': '0', **env_over}
    proc = subprocess.Popen([sys.executable, '-m', 'app.server'], cwd=ROOT, env=env, stdout=logf, stderr=subprocess.STDOUT)
    svc = {'proc': proc, 'port': p, 'log': os.path.join(run, 'service.log')}; t0 = time.monotonic()
    while time.monotonic() - t0 < 20:
        try: socket.create_connection(('127.0.0.1', p), 1).close(); break
        except OSError: time.sleep(0.1)
    return svc


def stop(svc):
    if svc['proc'].poll() is None:
        svc['proc'].send_signal(signal.SIGTERM)
        try: svc['proc'].wait(15)
        except subprocess.TimeoutExpired: svc['proc'].kill()


def call(svc, method, path, body=None, headers=None, timeout=90):
    c = http.client.HTTPConnection('127.0.0.1', svc['port'], timeout=timeout)
    try: c.request(method, path, body=body, headers=headers or {})
    except (BrokenPipeError, ConnectionResetError): pass
    r = c.getresponse(); raw = r.read(); c.close()
    try: return r.status, json.loads(raw)
    except ValueError: return r.status, {'raw': raw[:200].decode('latin-1')}


def inspect(svc, data):
    h = {'Content-Type': 'application/pdf', 'X-Request-Id': str(uuid.uuid4()), 'X-Document-Id': str(uuid.uuid4()), 'X-Content-Sha256': hashlib.sha256(data).hexdigest()}
    t = time.monotonic(); s, b = call(svc, 'POST', '/v1/inspect', body=data, headers=h); return s, b, round(time.monotonic() - t, 2)


def events(svc): return [json.loads(l) for l in open(svc['log']) if l.startswith('{')]
def ready(svc, tries=6):
    for _ in range(tries):
        s, b = call(svc, 'GET', '/readyz')
        if s == 200 or b.get('error') not in ('warming',): return s, b
    return s, b


good = open(os.path.join(out, 'allowed', 'jpeg-plain.pdf'), 'rb').read()

# ------------------------------------------------------------------ Part R
svc = start({}); s, b = ready(svc); ev = events(svc); ver = [e for e in ev if e['event'] == 'signatures_verified']
order = [e['event'] for e in ev if e['event'] in ('signatures_verified', 'engine_ready')]
check('R1 [real ClamAV] ready only after the loaded signatures passed the self-test (test string detected, harmless buffer clean); readiness reports version, build time and age',
      s == 200 and b.get('ready') is True and set(b['signatures']) == {'version', 'built_at', 'age_hours'} and ver and ver[0]['ok'] and order[:2] == ['signatures_verified', 'engine_ready'], f'{s} {b} {order}')
age = b.get('signatures', {}).get('age_hours', 0)
s, b, sec = inspect(svc, good)
check('R2 [real engines] with usable signatures a document still gets both results, policy version 1.1.0, signature build time, and retryable false',
      s == 200 and b['pdf_inspection'] == {'result': 'passed', 'engine': b['pdf_inspection']['engine'], 'reasons': []} and b['pdf_inspection']['engine'].startswith('sync-pdf-policy/1.1.0 ') and b['policy_version'] == '1.1.0'
      and b['malware_scan']['result'] == 'clean' and 'code' not in b['malware_scan'] and b['malware_scan']['signatures']['built_at'].endswith('Z') and b['retryable'] is False, json.dumps(b)[:400])
# T1 here, on the running service: a sender that stalls
c = socket.create_connection(('127.0.0.1', svc['port'])); t = time.monotonic()
c.sendall(f'POST /v1/inspect HTTP/1.1\r\nHost: x\r\nContent-Type: application/pdf\r\nContent-Length: 5000\r\nX-Request-Id: {uuid.uuid4()}\r\nX-Document-Id: {uuid.uuid4()}\r\nX-Content-Sha256: {"a" * 64}\r\n\r\n'.encode() + b'%PDF-')
def drip():
    for _ in range(40):
        try: c.sendall(b'x'); time.sleep(0.25)
        except OSError: return
threading.Thread(target=drip, daemon=True).start(); c.settimeout(30); head = c.recv(200); took = time.monotonic() - t; c.close()
t1 = (head[:12], round(took, 1))
stop(svc)

if age > 1.05:
    svc = start({'SCANNER_MAX_SIGNATURE_AGE_HOURS': '1'}); s, b = ready(svc); s1, b1, _ = inspect(svc, good); s2, b2, _ = inspect(svc, clam.TEST_STRING); ev = events(svc)
    check(f'R3 [real ClamAV] signatures too old (real signatures {age} h old, limit set to 1 h for this test): engine running but NOT ready (503 "signatures_stale"); documents get no verdict and are not read; nothing is inspected',
          (s, b.get('error'), b.get('retryable')) == (503, 'signatures_stale', True) and (s1, b1) == (503, {'error': 'signatures_stale', 'retryable': True}) and (s2, b2) == (s1, b1)
          and not [e for e in ev if e['event'] == 'inspected'] and [e for e in ev if e['event'] == 'engine_ready'], f'{s} {b} {s1} {b1} {s2} {b2}'); stop(svc)
else: check('R3 stale signatures', None, "today's signatures are under one hour old")

# signature files on disk differ from what the daemon loaded, and cannot be loaded (their own digital signature no longer matches)
shadow = tempfile.mkdtemp(prefix='scn-db-'); [shutil.copy(os.path.join(sigdir, f), shadow) for f in os.listdir(sigdir)]
svc = start({'SCANNER_UNUSABLE_RETRY_MINUTES': '1'}, db=shadow); s0, _ = ready(svc)
dn = 'daily.cld' if os.path.exists(os.path.join(shadow, 'daily.cld')) else 'daily.cvd'; raw = open(os.path.join(shadow, dn), 'rb').read(); head = raw[:512].split(b':'); head[2] = str(int(head[2]) + 1).encode()
open(os.path.join(shadow, dn), 'wb').write((b':'.join(head))[:512].ljust(512) + raw[512:])
s1, b1, _ = inspect(svc, good); t = time.monotonic(); s, b = call(svc, 'GET', '/readyz'); took = time.monotonic() - t; time.sleep(0.5); gone = svc['proc'].poll()
try: s2, b2, _ = inspect(svc, good)
except OSError: s2, b2 = 0, {}
check('R4 [real ClamAV] signature files changed on disk and not loadable: no verdict before the reload attempt (503), the reload is attempted and NOT accepted without verification, and afterwards the service is never ready and never reports clean',
      s0 == 200 and (s1, b1) == (503, {'error': 'signatures_not_loaded', 'retryable': True}) and s == 503 and s2 in (0, 503) and took < srv.READY_BUDGET_S + 2, f'{s0} {s1} {b1} | readyz {s} {b} in {took:.1f}s exit={gone} | then {s2} {b2}'); stop(svc)

# in-process engine with the real daemon: verification lost -> unusable -> restored only by a passed self-test
class C(srv.Config):
    db_dir = sigdir; run_dir = tempfile.mkdtemp(prefix='scn-eng-'); clamd = CLAMD; freshclam = FRESHCLAM; update_enabled = False
eng = srv.Engine(C); srv.log = lambda *a, **k: None; eng.start()
a = eng.signatures(); eng.verified = None; b = eng.signatures(); eng.maintain(time.monotonic() + srv.READY_BUDGET_S); c2 = eng.signatures()
eng.verified = None; eng.last_reload_attempt = 0; eng.maintain(time.monotonic() + 5); d = eng.signatures()      # not enough time left: the step is not started
check('R5 [real ClamAV] usable only while the loaded version is the verified one: verification missing -> "signatures_not_verified"; restored by a reload check with self-test; a step that does not fit before the deadline is not started',
      a['usable'] and (b['usable'], b['code']) == (False, 'signatures_not_verified') and c2['usable'] and (d['usable'], d.get('code')) == (False, 'signatures_not_verified'), f'{a} {b} {c2} {d}')
check('R6 [real ClamAV] the self-test itself: test string "infected", harmless buffer "clean"', clam.scan(eng.sock, clam.TEST_STRING, 5)[0] == 'infected' and clam.scan(eng.sock, clam.HARMLESS, 5) == ('clean', ''))
real_version = clam.loaded(eng.sock)

def fake(version_reply, scan_reply):
    """[MOCK ENGINE] answers PING/VERSION like clamd, and every scan with scan_reply."""
    path = os.path.join(tempfile.mkdtemp(prefix='scn-fake-'), 's'); s = socket.socket(socket.AF_UNIX); s.bind(path); s.listen(8)
    def serve():
        while True:
            try: conn, _ = s.accept()
            except OSError: return
            conn.settimeout(3); buf = b''
            try:
                while not (buf.endswith(b'\0') and not buf.startswith(b'zINSTREAM')) and not buf.endswith(b'\0\0\0\0'):
                    part = conn.recv(65536)
                    if not part: break
                    buf += part
                conn.sendall(b'PONG\0' if buf.startswith(b'zPING') else version_reply if buf.startswith(b'zVERSION') else scan_reply)
            except OSError: pass
            conn.close()
    threading.Thread(target=serve, daemon=True).start(); return path
class P:                                                    # stands in for the daemon process handle
    def poll(self): return None
    def terminate(self): pass
    def wait(self, *_): pass
blind = srv.Engine(C); blind.proc = P(); blind.ready.set(); blind.sock = fake(f'ClamAV {real_version[0]}/{real_version[1]}/x\0'.encode(), b'stream: OK\0')
ok = blind.verify_loaded(3); sig = blind.signatures()
check('R7 [MOCK ENGINE] a daemon that runs, answers and reports the right version but detects nothing is NOT usable (self-test fails)', ok is False and blind.verified is None and (sig['usable'], sig['code']) == (False, 'signatures_not_verified'), f'{ok} {sig}')
old = srv.Engine(C); old.proc = P(); old.ready.set(); old.sock = fake(b'ClamAV 1.5.5/1/x\0', b'stream: Eicar FOUND\0'); t = time.monotonic(); ok = old.verify_loaded(2)
check('R8 [MOCK ENGINE] a daemon that still reports another signature version than the files on disk is never verified, and the wait ends at its limit', ok is False and old.verified is None and 1.9 < time.monotonic() - t < 3.5, f'{ok} {time.monotonic() - t:.1f}')

# ------------------------------------------------------------------ Part T
cfg = srv.Config
check('T1 [real service] a sender that stalls cannot hold a request open: the whole body has one 8-second limit (408), not a limit per read', t1[0] == b'HTTP/1.1 408' and 7 < t1[1] < 10.5, str(t1))
check('T2 inner limits fit inside the request budgets, and those inside the caller\'s and the platform\'s (8+2+12+22 <= 45 < 50 < 60; 12+20+3 <= 38 < 40; child processor limit 10 < 12; clamd 20 < 22)',
      cfg.read_timeout_s + cfg.post_ready_wait_s + cfg.inspect_timeout_s + cfg.scan_timeout_s <= srv.REQUEST_BUDGET_S < 50 and cfg.update_timeout_s + cfg.reload_timeout_s + 3 <= srv.READY_BUDGET_S < 40 and cfg.ready_wait_s < srv.READY_BUDGET_S
      and policy.CPU_LIMIT_SECONDS < cfg.inspect_timeout_s and 'MaxScanTime 20000' in open(os.path.join(ROOT, 'conf', 'clamd.conf')).read() and cfg.scan_timeout_s == 22)
os.environ.update(SCANNER_PDF_TIMEOUT_SECONDS='600', SCANNER_SCAN_TIMEOUT_SECONDS='600', SCANNER_READ_TIMEOUT_SECONDS='600', SCANNER_READY_WAIT_SECONDS='600', SCANNER_UPDATE_TIMEOUT_SECONDS='600', SCANNER_RELOAD_TIMEOUT_SECONDS='600')
check('T3 configuration cannot lengthen a step past its reviewed maximum', [srv._int('SCANNER_PDF_TIMEOUT_SECONDS', 12, 1, 12), srv._int('SCANNER_SCAN_TIMEOUT_SECONDS', 22, 2, 22), srv._int('SCANNER_READ_TIMEOUT_SECONDS', 8, 1, 8),
      srv._int('SCANNER_READY_WAIT_SECONDS', 36, 0, 36), srv._int('SCANNER_UPDATE_TIMEOUT_SECONDS', 12, 5, 12), srv._int('SCANNER_RELOAD_TIMEOUT_SECONDS', 20, 5, 20)] == [12, 22, 8, 36, 12, 20])
t = time.monotonic(); body = srv.process(eng, good, str(uuid.uuid4()), str(uuid.uuid4()), hashlib.sha256(good).hexdigest(), time.monotonic() + 1.2)
check('T4 [real engines] a request whose budget is used up produces errors (retryable), not late results: nothing runs past the deadline',
      body['pdf_inspection'] == {'result': 'error', 'engine': body['pdf_inspection']['engine'], 'reasons': ['inspection_timeout']} and body['malware_scan']['result'] == 'error' and body['retryable'] is True and time.monotonic() - t < 1.5, json.dumps(body)[:300])
eng.stop()

failed = [r for r in results if r['ok'] is False]
json.dump({'results': results}, open(os.path.join(out, 'revision-results.json'), 'w'), indent=1)
print(f"\n{sum(1 for r in results if r['ok'])} passed, {len(failed)} failed, {sum(1 for r in results if r['ok'] is None)} not executed   (results: {out}/revision-results.json)"); os._exit(1 if failed else 0)
