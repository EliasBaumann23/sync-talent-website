"""Focused acceptance tests of the scanner service with FICTIONAL documents.

    python tests/run_tests.py CORPUS_DIR SIGNATURE_DIR [--clamd PATH --freshclam PATH]

Part A runs the real PDF inspection (qpdf through pikepdf) in its limited child process.
Part B starts the real service with a real ClamAV daemon and real, current signatures, and calls it over HTTP.
Part C provokes failures. Lines marked [MOCK ENGINE] replace clamd by a stand-in; everything else uses the real engines.
Prints PASS / FAIL per check and writes results.json next to the corpus. Exit status 1 when anything failed."""
import hashlib, http.client, json, os, shutil, signal, socket, subprocess, sys, tempfile, threading, time, uuid, resource
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); sys.path.insert(0, ROOT)
from app import clam, server as srv

corpus, sigdir = sys.argv[1], sys.argv[2]
arg = lambda n, d: sys.argv[sys.argv.index(n) + 1] if n in sys.argv else d
CLAMD, FRESHCLAM = arg('--clamd', shutil.which('clamd')), arg('--freshclam', shutil.which('freshclam'))
results, measures = [], {}


def check(name, ok, detail=''):
    results.append({'name': name, 'ok': bool(ok), 'detail': detail}); print(('PASS  ' if ok else 'FAIL  ') + name + ('' if ok else f'\n        {str(detail)[:700]}'), flush=True)


def files(d): return sorted(f for f in os.listdir(os.path.join(corpus, d)) if f.endswith('.pdf'))
def read(d, f): return open(os.path.join(corpus, d, f), 'rb').read()


# ------------------------------------------------------------------ Part A: PDF policy, real engine
t = time.monotonic(); wrong = []; slowest = (0, '')
for f in files('ok') + files('allowed'):
    d = 'ok' if f in files('ok') else 'allowed'; a = time.monotonic(); r = srv.inspect_pdf(read(d, f), 12); s = time.monotonic() - a
    if s > slowest[0]: slowest = (round(s, 3), f)
    if r != ('passed', []): wrong.append(f'{f}: {r}')
n_ok, n_allowed = len(files('ok')), len(files('allowed'))
check(f'A1 [real qpdf] {n_ok} ordinary synthetic CVs pass the PDF inspection (text, images, scans, links, fonts, export variations)', not [w for w in wrong if w.split(':')[0] in files('ok')], '; '.join(wrong))
check(f'A2 [real qpdf] {n_allowed} harmless features are not blocked (destination open action, empty form dictionary, comments, links, tags, transitions)', not [w for w in wrong if w.split(':')[0] in files('allowed')], '; '.join(wrong))
measures['pdf_inspection_seconds_total_ok'] = round(time.monotonic() - t, 2); measures['pdf_inspection_slowest'] = slowest
wrong = []; groups = {}
for f in files('bad'):
    expected = f.split('--')[0]; a = time.monotonic(); r = srv.inspect_pdf(read('bad', f), 12); groups.setdefault(expected, []).append(round(time.monotonic() - a, 2))
    if r[0] != 'rejected' or expected not in r[1]: wrong.append(f'{f}: {r}')
check(f'A3 [real qpdf] {len(files("bad"))} prohibited or uninspectable documents are rejected with the expected reason ({", ".join(sorted(groups))})', not wrong, '; '.join(wrong))
measures['pdf_rejection_seconds_by_reason'] = {k: max(v) for k, v in groups.items()}
measures['pdf_child_peak_rss_mb'] = round(resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss / 1024)
check('A4 [real qpdf] wall-clock timeout of the inspection is an ERROR (retryable), never a pass', srv.inspect_pdf(read('ok', 'near-limit-10mb.pdf'), 0.02) == ('error', ['inspection_timeout']))
r = subprocess.run([sys.executable, '-I', os.path.join(ROOT, 'app', 'policy.py')], input=read('ok', 'raw-minimal.pdf'), capture_output=True, env=srv.CHILD_ENV)
check('A5 the inspection child prints a verdict and reason codes only', r.returncode == 0 and json.loads(r.stdout) == {'result': 'passed', 'reasons': []} and r.stderr == b'')


# ------------------------------------------------------------------ service helpers
def start(env_over, db=sigdir, wait=True):
    run = tempfile.mkdtemp(prefix='scn-run-'); logf = open(os.path.join(run, 'service.log'), 'wb'); port = socket.socket(); port.bind(('127.0.0.1', 0)); p = port.getsockname()[1]; port.close()
    env = {'PATH': os.environ['PATH'], 'LD_LIBRARY_PATH': os.environ.get('LD_LIBRARY_PATH', ''), 'PORT': str(p), 'SCANNER_DB_DIR': db, 'SCANNER_RUN_DIR': os.path.join(run, 'r'), 'SCANNER_CLAMD_BIN': CLAMD, 'SCANNER_FRESHCLAM_BIN': FRESHCLAM,
           'SCANNER_DIRECT_API': '1', 'SCANNER_UPDATE_SIGNATURES': '0', 'SCANNER_READY_WAIT_SECONDS': '2', **env_over}
    t0 = time.monotonic(); proc = subprocess.Popen([sys.executable, '-m', 'app.server'], cwd=ROOT, env=env, stdout=logf, stderr=subprocess.STDOUT)
    svc = {'proc': proc, 'port': p, 'run': run, 'log': os.path.join(run, 'service.log'), 't0': t0}
    while wait and time.monotonic() - t0 < 240 and proc.poll() is None:
        try:
            s, b = call(svc, 'GET', '/readyz', timeout=60)
            if s == 200: svc['ready_seconds'] = round(time.monotonic() - t0, 1); break
            if b.get('error') == 'engine_failed': break
        except OSError: time.sleep(0.2)
    return svc


def stop(svc):
    svc['proc'].send_signal(signal.SIGTERM)
    try: svc['proc'].wait(15)
    except subprocess.TimeoutExpired: svc['proc'].kill()


def call(svc, method, path, body=None, headers=None, timeout=90):
    c = http.client.HTTPConnection('127.0.0.1', svc['port'], timeout=timeout)
    try: c.request(method, path, body=body, headers=headers or {})
    except (BrokenPipeError, ConnectionResetError): pass          # the service answered and closed before the whole body was sent
    r = c.getresponse(); raw = r.read(); c.close()
    try: return r.status, json.loads(raw)
    except ValueError: return r.status, {'raw': raw[:200].decode('latin-1')}


def inspect(svc, data, **over):
    rid, did = str(uuid.uuid4()), str(uuid.uuid4()); sha = hashlib.sha256(data).hexdigest()
    h = {'Content-Type': 'application/pdf', 'X-Request-Id': rid, 'X-Document-Id': did, 'X-Content-Sha256': sha, **over.get('headers', {})}
    for k in over.get('drop', []): h.pop(k)
    t = time.monotonic(); s, b = call(svc, 'POST', over.get('path', '/v1/inspect'), body=data, headers=h); return s, b, round(time.monotonic() - t, 3), (rid, did, sha)


def children(pid):
    out = subprocess.run(['pgrep', '-P', str(pid)], capture_output=True, text=True).stdout.split(); return [int(x) for x in out]
def rss(pid, key='VmRSS'):
    try: return next(int(l.split()[1]) // 1024 for l in open(f'/proc/{pid}/status') if l.startswith(key))
    except (OSError, StopIteration): return None


# ------------------------------------------------------------------ Part B: the real service, real ClamAV, real signatures
svc = start({'SCANNER_UPDATE_SIGNATURES': '1', 'SCANNER_READY_WAIT_SECONDS': '36'})
check('B1 [real ClamAV] the service starts, updates and loads signatures, and reports ready', 'ready_seconds' in svc, open(svc['log']).read()[-600:])
if 'ready_seconds' not in svc: sys.exit(1)
clamd_pid = children(svc['proc'].pid)[0]; lines = [json.loads(l) for l in open(svc['log']) if l.startswith('{')]
measures.update(ready_seconds=svc['ready_seconds'], engine_load_seconds=next(l['seconds'] for l in lines if l['event'] == 'engine_ready'), startup_update=next(({k: l[k] for k in ('ok', 'changed', 'seconds', 'daily')} for l in lines if l['event'] == 'signature_update'), None),
                clamd_rss_after_load_mb=rss(clamd_pid), service_rss_mb=rss(svc['proc'].pid))
wrong = []; timings = []; sig = None
for f in files('ok'):
    data = read('ok', f); s, b, sec, (rid, did, sha) = inspect(svc, data); timings.append((len(data), sec, f)); sig = b.get('malware_scan', {}).get('signatures') or sig
    good = (s == 200 and b['pdf_inspection']['result'] == 'passed' and b['malware_scan']['result'] == 'clean' and b['request_id'] == rid and b['document_id'] == did and b['sha256'] == sha and b['size_bytes'] == len(data)
            and b['retryable'] is False and 0 <= b['malware_scan']['signatures']['age_hours'] <= 48 and b['malware_scan']['signatures']['version'].isdigit() and b['policy_version'] and b['processed_at'].endswith('Z'))
    if not good: wrong.append(f'{f}: {s} {json.dumps(b)[:300]}')
check(f'B2 [real ClamAV + real qpdf] all {n_ok} ordinary CVs: inspection passed AND scan clean, bound to the same checksum, size and identifiers, with engine, policy and signature versions', not wrong, '; '.join(wrong[:4]))
timings.sort(); measures['end_to_end_seconds'] = {'smallest': timings[0][:2], 'median': timings[len(timings) // 2][:2], 'largest': timings[-1][:2], 'slowest': max(timings, key=lambda x: x[1])}
measures['signatures'] = sig
wrong = []
for f in files('bad'):
    data = read('bad', f); expected = f.split('--')[0]; s, b, sec, _ = inspect(svc, data)
    if expected == 'too_large': good = s == 413 and b == {'error': 'too_large'}
    elif expected == 'empty': good = s == 400 and b == {'error': 'empty'}
    else:
        good = s == 200 and b['pdf_inspection']['result'] == 'rejected' and expected in b['pdf_inspection']['reasons'] and b['malware_scan']['result'] in ('clean', 'infected', 'error')
        if s == 200 and b['malware_scan']['result'] != 'clean': measures.setdefault('scan_of_rejected_documents', {})[f] = b['malware_scan'].get('code', b['malware_scan']['result'])
    if not good: wrong.append(f'{f}: {s} {json.dumps(b)[:300]}')
check('B3 [real engines] prohibited documents are rejected by the service whatever the antivirus says; oversized and empty requests are refused before processing (413 / 400)', not wrong, '; '.join(wrong[:4]))
eic = {f: inspect(svc, read('malware', f))[1] for f in files('malware')}; measures['eicar'] = {f: (b['pdf_inspection']['result'], b['malware_scan']['result']) for f, b in eic.items()}
check('B4 [real ClamAV] the standard harmless antivirus test file is detected: scan "infected", never "clean"', eic['eicar-plain.pdf']['malware_scan']['result'] == 'infected' and eic['eicar-plain.pdf']['pdf_inspection']['result'] == 'rejected', json.dumps(measures['eicar']))
check('B5 [real engines] the test string hidden inside a PDF never yields a releasable result (blocked by the scan, the inspection, or both)',
      all(not (b['pdf_inspection']['result'] == 'passed' and b['malware_scan']['result'] == 'clean') for b in eic.values()), json.dumps(measures['eicar']))
data = read('ok', 'raw-minimal.pdf')
cases = {'wrong checksum': (inspect(svc, data, headers={'X-Content-Sha256': 'e' * 64})[:2], (422, {'error': 'checksum_mismatch'})),
         'checksum of other bytes (document changed in transit)': (inspect(svc, data + b' ', headers={'X-Content-Sha256': hashlib.sha256(data).hexdigest()})[:2], (422, {'error': 'checksum_mismatch'})),
         'no document id': (inspect(svc, data, drop=['X-Document-Id'])[:2], (400, {'error': 'invalid_identifiers'})), 'malformed request id': (inspect(svc, data, headers={'X-Request-Id': '../../etc/passwd'})[:2], (400, {'error': 'invalid_identifiers'})),
         'wrong content type': (inspect(svc, data, headers={'Content-Type': 'application/zip'})[:2], (415, {'error': 'unsupported_type'})), 'unknown path': (inspect(svc, data, path='/v1/other')[:2], (404, {'error': 'not_found'})),
         'GET instead of POST': (call(svc, 'GET', '/v1/inspect'), (404, {'error': 'not_found'})), 'declared length above the limit': (call(svc, 'POST', '/v1/inspect', body=b'x', headers={'Content-Length': '99999999', 'Content-Type': 'application/pdf'}), (413, {'error': 'too_large'}))}
c = http.client.HTTPConnection('127.0.0.1', svc['port'], timeout=20); c.putrequest('POST', '/v1/inspect'); c.putheader('Transfer-Encoding', 'chunked'); c.putheader('Content-Type', 'application/pdf'); c.endheaders(); r = c.getresponse()
cases['no declared length (chunked)'] = ((r.status, json.loads(r.read())), (411, {'error': 'length_required'})); c.close()
bad = {k: v[0] for k, v in cases.items() if tuple(v[0]) != v[1]}
check(f'B6 invalid requests are refused with a short fixed answer and no result ({len(cases)} variants: checksum, identifiers, type, path, method, length)', not bad, json.dumps(bad)[:500])
big = read('ok', 'near-limit-10mb.pdf'); out = []
ts = [threading.Thread(target=lambda: out.append(inspect(svc, big)[0])) for _ in range(3)]; [x.start() for x in ts]; [x.join() for x in ts]
check('B7 one document at a time: simultaneous requests get "busy" (429, retryable), not a second concurrent scan', sorted(out)[0] == 200 and 429 in out, str(out))
measures.update(clamd_rss_after_scans_mb=rss(clamd_pid), clamd_peak_rss_mb=rss(clamd_pid, 'VmHWM'), service_peak_rss_mb=rss(svc['proc'].pid, 'VmHWM'))
leftovers = [os.path.join(dp, f) for dp, _, fs in os.walk(svc['run']) for f in fs if not f.endswith(('.conf', '.log', '.sock'))]
check('B8 no document or temporary file remains on disk after the requests', not leftovers, str(leftovers[:5]))
logtext = open(svc['log']).read(); leaked = [w for w in ('Ficticia', 'FICTIONAL', 'example.invalid', 'Inventado', 'Plant Manager', '%PDF', 'cmd.exe', 'eicar-plain') if w in logtext]
check('B9 the service log holds identifiers, sizes, durations and result codes only: no document text, names, links or file names', not leaked and '"event":"inspected"' in logtext, str(leaked))
# the daemon dies while the service runs
os.kill(clamd_pid, signal.SIGKILL); time.sleep(0.5); s, b, _, _ = inspect(svc, data)
died = s == 200 and b['malware_scan']['result'] == 'error' and b['retryable'] is True and b['pdf_inspection']['result'] == 'passed'
try: code = svc['proc'].wait(10)
except subprocess.TimeoutExpired: code = None
check('C1 [real ClamAV, killed] engine lost during operation: scan "error" (retryable), nothing reported clean, and the instance exits to be replaced', died and code == 70, f'{s} {json.dumps(b)[:300]} exit={code}')

# ------------------------------------------------------------------ Part C: failures
svc = start({'SCANNER_CLAMD_BIN': '/bin/false'}); s, b, _, _ = inspect(svc, data)
check('C2 engine cannot start: every request is refused as unavailable (503, retryable); no verdict is produced', (s, b) == (503, {'error': 'engine_failed', 'retryable': True}) and call(svc, 'GET', '/readyz')[0] == 503, f'{s} {b}'); stop(svc)
empty = tempfile.mkdtemp(prefix='scn-empty-'); svc = start({}, db=empty); s, b, _, _ = inspect(svc, data)
check('C3 [real ClamAV] signatures missing: the engine does not start and nothing is scanned (503, retryable)', (s, b) == (503, {'error': 'engine_failed', 'retryable': True}), f'{s} {b}'); stop(svc)
age = sig['age_hours'] if sig else 0
if age > 1.05:
    svc = start({'SCANNER_MAX_SIGNATURE_AGE_HOURS': '1', 'SCANNER_READY_WAIT_SECONDS': '36'}, wait=False); time.sleep(1); rs, rb = call(svc, 'GET', '/readyz', timeout=60); s, b, _, _ = inspect(svc, data); s2, b2, _, _ = inspect(svc, read('malware', 'eicar-plain.pdf'))
    check(f'C4 [real ClamAV] signatures older than the allowed age (real signatures {age} h old, limit set to 1 h for this test): the service is NOT ready and gives no verdict at all (503 "signatures_stale", retryable)',
          (rs, rb.get('error')) == (503, 'signatures_stale') and (s, b) == (503, {'error': 'signatures_stale', 'retryable': True}) and (s2, b2) == (s, b) and '"event":"inspected"' not in open(svc['log']).read(), f'{rs} {rb} {s} {b}'); stop(svc)
else: results.append({'name': 'C4 stale signatures', 'ok': None, 'detail': 'NOT EXECUTED: today\'s signatures are under one hour old'}); print('NOT EXECUTED  C4 stale signatures')
# signature files on disk differ from what the daemon loaded
shadow = tempfile.mkdtemp(prefix='scn-db-'); [shutil.copy(os.path.join(sigdir, f), shadow) for f in os.listdir(sigdir)]
svc = start({}, db=shadow); dn = 'daily.cld' if os.path.exists(os.path.join(shadow, 'daily.cld')) else 'daily.cvd'; raw = open(os.path.join(shadow, dn), 'rb').read(); head = raw[:512].split(b':'); head[2] = str(int(head[2]) + 1).encode()
open(os.path.join(shadow, dn), 'wb').write((b':'.join(head))[:512].ljust(512) + raw[512:]); s, b, _, _ = inspect(svc, data)
check('C5 [real ClamAV] signature files changed without being loaded: no verdict (503 "signatures_not_loaded", retryable)', (s, b) == (503, {'error': 'signatures_not_loaded', 'retryable': True}), json.dumps(b)[:300]); stop(svc)
# clamd stand-ins: silent, refusing, and limit reached
def fake(answer):
    path = os.path.join(tempfile.mkdtemp(prefix='scn-fake-'), 's'); s = socket.socket(socket.AF_UNIX); s.bind(path); s.listen(2)
    def run():
        c, _ = s.accept(); c.settimeout(5)
        tail = b''
        try:
            while not tail.endswith(b'\0\0\0\0'):          # the end-of-stream marker of the INSTREAM protocol
                part = c.recv(65536)
                if not part: break
                tail = (tail + part)[-8:]
        except OSError: pass
        try:
            if answer is not None: c.sendall(answer)
            else: time.sleep(4)
        except OSError: pass
        c.close()
    threading.Thread(target=run, daemon=True).start(); return path
check('C6 [MOCK ENGINE] the daemon accepts the file and never answers: "error / scan_timeout" within the time limit', clam.scan(fake(None), data, 1.5) == ('error', 'scan_timeout'))
check('C7 [MOCK ENGINE] a scan limit was reached (inspection incomplete): "error / scan_incomplete", never clean or infected', clam.scan(fake(b'stream: Heuristics.Limits.Exceeded.MaxFiles FOUND\0'), data, 3) == ('error', 'scan_incomplete'))
check('C8 [MOCK ENGINE] the daemon answers with an error or with something unexpected: "error"', clam.scan(fake(b'INSTREAM size limit exceeded. ERROR\0'), data, 3)[0] == 'error' and clam.scan(fake(b'OK\0'), data, 3)[0] == 'error' and clam.scan('/nonexistent/sock', data, 1) == ('error', 'engine_unavailable'))

failed = [r for r in results if r['ok'] is False]
json.dump({'results': results, 'measures': measures}, open(os.path.join(corpus, 'results.json'), 'w'), indent=1)
print('\nMEASURES ' + json.dumps(measures)); print(f"\n{sum(1 for r in results if r['ok'])} passed, {len(failed)} failed, {sum(1 for r in results if r['ok'] is None)} not executed"); sys.exit(1 if failed else 0)
