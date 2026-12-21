"""Private CV inspection service: strict PDF inspection + ClamAV, two independent results bound to one SHA-256.

Revision 3 (keyless pull): the service ASKS the backend for work when Cloud Scheduler calls POST /v1/run (app/worker.py).
It has no database or storage credentials and no key of any kind, keeps no document after a report, cannot release
anything, and logs identifiers and result codes only. The engine is started only when a document is waiting.
The earlier push endpoints (/v1/inspect, /readyz) answer 404 unless SCANNER_DIRECT_API=1, which is set by the local
tests only. Standard library only (the PDF inspection child process uses pikepdf)."""
import hashlib, json, os, re, shutil, signal, subprocess, sys, threading, time
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from . import clam
from .policy import MAX_BYTES, POLICY_VERSION

HERE = os.path.dirname(os.path.abspath(__file__))


def _int(name: str, default: int, low: int, high: int) -> int:
    try: return max(low, min(high, int(os.environ.get(name, default))))
    except ValueError: return default


class Config:
    port = _int('PORT', 8080, 1, 65535)
    db_dir = os.environ.get('SCANNER_DB_DIR', '/var/lib/clamav')
    run_dir = os.environ.get('SCANNER_RUN_DIR', '/tmp/scanner')
    conf_dir = os.environ.get('SCANNER_CONF_DIR', os.path.join(os.path.dirname(HERE), 'conf'))
    clamd = os.environ.get('SCANNER_CLAMD_BIN') or shutil.which('clamd') or '/usr/sbin/clamd'
    freshclam = os.environ.get('SCANNER_FRESHCLAM_BIN') or shutil.which('freshclam') or '/usr/bin/freshclam'
    max_signature_age_h = _int('SCANNER_MAX_SIGNATURE_AGE_HOURS', 48, 1, 48)        # can be tightened, never loosened
    update_interval_s = _int('SCANNER_UPDATE_INTERVAL_MINUTES', 180, 30, 1440) * 60  # at most one update attempt per interval while signatures are usable
    retry_unusable_s = _int('SCANNER_UNUSABLE_RETRY_MINUTES', 5, 1, 60) * 60         # ... and per this interval while they are not
    # Time limits. Every default is also the MAXIMUM: configuration can shorten a step, never lengthen it past the
    # request budgets below. Startup runs in the background, outside any request, and has its own limits.
    startup_update_timeout_s = _int('SCANNER_STARTUP_UPDATE_TIMEOUT_SECONDS', 45, 5, 45)
    start_timeout_s = _int('SCANNER_ENGINE_START_TIMEOUT_SECONDS', 180, 10, 180)
    read_timeout_s = _int('SCANNER_READ_TIMEOUT_SECONDS', 8, 1, 8)                   # whole request body, not per read
    post_ready_wait_s = _int('SCANNER_POST_READY_WAIT_SECONDS', 2, 0, 2)
    inspect_timeout_s = _int('SCANNER_PDF_TIMEOUT_SECONDS', 12, 1, 12)               # wall clock; the child's own processor limit is 10 s
    scan_timeout_s = _int('SCANNER_SCAN_TIMEOUT_SECONDS', 22, 2, 22)                 # clamd stops by itself after 20 s (MaxScanTime)
    ready_wait_s = _int('SCANNER_READY_WAIT_SECONDS', 36, 0, 36)
    update_timeout_s = _int('SCANNER_UPDATE_TIMEOUT_SECONDS', 12, 5, 12)             # update inside /readyz
    reload_timeout_s = _int('SCANNER_RELOAD_TIMEOUT_SECONDS', 20, 5, 20)             # reload + verification inside /readyz
    update_enabled = os.environ.get('SCANNER_UPDATE_SIGNATURES', '1') != '0'
    backend_url = os.environ.get('SCANNER_BACKEND_URL', '')                           # https://<project>.supabase.co/functions/v1/careers-scanner; also the token audience
    metadata_host = os.environ.get('GCE_METADATA_HOST', 'metadata.google.internal')  # never set in production
    local_backend = os.environ.get('SCANNER_TEST_LOCAL_BACKEND') == '1'              # tests only: a backend on 127.0.0.1
    direct_api = os.environ.get('SCANNER_DIRECT_API') == '1'                         # tests only: the push endpoints
    qualify = os.environ.get('SCANNER_QUALIFY') == '1'                               # hosted qualification only: POST /v1/qualify (synthetic input, no lease)


# Request budgets (ATLAS-SCN-04). /v1/inspect: 8 read + 2 wait + 12 inspection + 22 scan = 44 <= 45. /readyz: either the
# wait for a starting engine (36), or one update (12) + reload and verification (20) + self-test (about 2) = 34 <= 38.
# Outside: the caller gives up after 50 s (inspect) and 40 s (readiness); the platform's request timeout is 60 s.
REQUEST_BUDGET_S, READY_BUDGET_S = 45, 38

# The inspection child gets an empty environment (plus the library path where the platform needs one to load qpdf).
CHILD_ENV = {'PATH': '/usr/bin:/bin', **({'LD_LIBRARY_PATH': os.environ['LD_LIBRARY_PATH']} if os.environ.get('LD_LIBRARY_PATH') else {})}
UUID = re.compile(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')
SHA = re.compile(r'^[0-9a-f]{64}$')


def log(event: str, **fields) -> None:
    """Identifiers, sizes, durations and result codes only. Never file content, names or text taken from a document."""
    sys.stdout.write(json.dumps({'severity': 'INFO', 'event': event, **fields}, separators=(',', ':')) + '\n'); sys.stdout.flush()


class Engine:
    """Owns the private clamd process and the signature files."""
    def __init__(self, cfg=Config):
        self.cfg = cfg; self.sock = os.path.join(cfg.run_dir, 'clamd.sock'); self.proc = None
        self.ready = threading.Event(); self.failed = False; self.busy = threading.Semaphore(1)     # one document, or one maintenance step, at a time
        self.verified = None; self.last_reload_attempt = 0.0      # verified: the daily version that was loaded AND passed the self-test
        self.last_update_attempt = 0.0; self.last_update_ok = 0.0; self.update_attempts = 0; self.started_at = time.time()
        self.requested = False; self._request_lock = threading.Lock()

    def ensure_started(self) -> None:
        """Starts the engine in the background, once. Called only when a document is waiting: an empty queue loads nothing."""
        with self._request_lock:
            if self.requested: return
            self.requested = True
        threading.Thread(target=self.start, daemon=True).start()

    def _render(self, name: str) -> str:
        with open(os.path.join(self.cfg.conf_dir, name)) as f: text = f.read()
        path = os.path.join(self.cfg.run_dir, name)
        text = text.replace('@DB_DIR@', self.cfg.db_dir).replace('@RUN_DIR@', self.cfg.run_dir)
        # The container runs unprivileged. Only a local run as root needs to name the owner of the signature files.
        if name == 'freshclam.conf' and os.geteuid() == 0: text += 'DatabaseOwner root\n'
        with open(path, 'w') as f: f.write(text)
        return path

    def purge_temporary(self) -> None:
        tmp = os.path.join(self.cfg.run_dir, 'clamd-tmp')
        for entry in os.listdir(tmp) if os.path.isdir(tmp) else []:
            path = os.path.join(tmp, entry)
            try: shutil.rmtree(path) if os.path.isdir(path) and not os.path.islink(path) else os.unlink(path)
            except OSError: pass

    def update_signatures(self, reason: str, timeout: float) -> bool:
        """One bounded freshclam run. Returns True when freshclam confirmed the files are current."""
        if not self.cfg.update_enabled: return False
        self.last_update_attempt = time.time(); self.update_attempts += 1; t = time.monotonic()
        before = clam.signature_files(self.cfg.db_dir)
        try:
            r = subprocess.run([self.cfg.freshclam, f'--config-file={self.freshclam_conf}', '--stdout', '--quiet'], stdin=subprocess.DEVNULL,
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=timeout)
            ok = r.returncode == 0
        except (subprocess.TimeoutExpired, OSError): ok = False
        after = clam.signature_files(self.cfg.db_dir)
        if ok: self.last_update_ok = time.time()
        log('signature_update', reason=reason, ok=ok, changed=before != after, seconds=round(time.monotonic() - t, 1),
            daily=after['daily'][0] if after else None, attempt=self.update_attempts)
        return ok

    def start(self) -> None:
        """Runs once in the background: update signatures, start clamd, wait until it answers."""
        try:
            os.makedirs(os.path.join(self.cfg.run_dir, 'clamd-tmp'), mode=0o700, exist_ok=True); os.chmod(self.cfg.run_dir, 0o700)
            self.purge_temporary()
            try: os.unlink(self.sock)
            except OSError: pass
            self.freshclam_conf = self._render('freshclam.conf'); clamd_conf = self._render('clamd.conf')
            self.update_signatures('startup', self.cfg.startup_update_timeout_s)
            t = time.monotonic()
            self.proc = subprocess.Popen([self.cfg.clamd, f'--config-file={clamd_conf}'], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            while time.monotonic() - t < self.cfg.start_timeout_s:
                if self.proc.poll() is not None: break
                if os.path.exists(self.sock) and clam.ping(self.sock):
                    # "Running" is not enough: the engine counts as started only once the loaded signatures are the
                    # ones on disk and really detect. Whether they are also recent enough is decided per request.
                    if not self.verify_loaded(max(5.0, self.cfg.start_timeout_s - (time.monotonic() - t))): break
                    log('engine_ready', seconds=round(time.monotonic() - t, 1), since_process_start=round(time.time() - self.started_at, 1)); self.ready.set(); return
                time.sleep(0.25)
            log('engine_failed', exited=self.proc.poll() is not None)
        except Exception as e: log('engine_failed', kind=type(e).__name__)
        self.failed = True

    def alive(self) -> bool:
        return self.ready.is_set() and self.proc is not None and self.proc.poll() is None

    def verify_loaded(self, timeout: float) -> bool:
        """Waits until clamd answers again, reports the daily version that is on disk, and passes the self-test with it.
        Only then is that version recorded as verified. A reload that was merely requested proves nothing."""
        t = time.monotonic()
        while time.monotonic() - t < timeout:
            if self.proc is None or self.proc.poll() is not None: return False
            files = clam.signature_files(self.cfg.db_dir); now = clam.loaded(self.sock)
            if files and now and now[1] == files['daily'][0] and clam.ping(self.sock):
                ok = clam.self_test(self.sock)
                again = clam.loaded(self.sock)                      # nothing changed underneath the self-test
                ok = ok and again is not None and again[1] == now[1]
                self.verified = now[1] if ok else None
                log('signatures_verified', ok=ok, daily=now[1], seconds=round(time.monotonic() - t, 1))
                return ok
            time.sleep(0.25)
        log('signatures_verified', ok=False, daily=None, seconds=round(time.monotonic() - t, 1))
        return False

    def maintain(self, deadline: float) -> None:
        """Called from /readyz only, never while a document is processed, and only for steps that still fit before the
        deadline: at most one update attempt per interval, then a reload with verification when the files on disk are
        not the verified loaded ones."""
        sig = self.signatures()
        due = time.time() - self.last_update_attempt >= (self.cfg.update_interval_s if sig['usable'] else self.cfg.retry_unusable_s)
        if self.cfg.update_enabled and due and deadline - time.monotonic() >= self.cfg.update_timeout_s + self.cfg.reload_timeout_s + 3:
            self.update_signatures('interval' if sig['usable'] else 'unusable', self.cfg.update_timeout_s)
        files = clam.signature_files(self.cfg.db_dir); now = clam.loaded(self.sock)
        if not files or not now or (now[1] == files['daily'][0] and self.verified == now[1]): return
        if deadline - time.monotonic() < self.cfg.reload_timeout_s + 3 or time.time() - self.last_reload_attempt < 60: return
        self.last_reload_attempt = time.time()
        if now[1] != files['daily'][0] and not clam.reload(self.sock): return
        self.verify_loaded(self.cfg.reload_timeout_s)

    def signatures(self) -> dict:
        """State of the signatures clamd has actually loaded. 'usable' is False when anything is missing, inconsistent or too old."""
        files = clam.signature_files(self.cfg.db_dir); now = clam.loaded(self.sock)
        if not files or not now: return {'usable': False, 'code': 'signatures_unavailable'}
        version, built = files['daily']
        age_h = round(max(0.0, time.time() - built) / 3600, 2)
        info = {'version': version, 'built_at': datetime.fromtimestamp(built, timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ'), 'age_hours': age_h,
                'main': files['main'][0], 'bytecode': files['bytecode'][0], 'engine': now[0]}
        if now[1] != version: return {**info, 'usable': False, 'code': 'signatures_not_loaded'}     # files on disk differ from what clamd uses
        if self.verified != version: return {**info, 'usable': False, 'code': 'signatures_not_verified'}   # loaded, but the self-test has not passed for this version
        if built > time.time() + 3600: return {**info, 'usable': False, 'code': 'signatures_invalid'}
        if age_h > self.cfg.max_signature_age_h: return {**info, 'usable': False, 'code': 'signatures_stale'}
        return {**info, 'usable': True}

    def stop(self) -> None:
        if self.proc and self.proc.poll() is None:
            self.proc.terminate()
            try: self.proc.wait(10)
            except subprocess.TimeoutExpired: self.proc.kill()


def ready_within(engine: Engine, deadline: float) -> dict:
    """Waits (until the deadline) for a starting engine, runs one maintenance pass, and returns the signature state:
    {'usable': True, ...} only when the loaded signatures are verified by the self-test and recent enough. The caller
    holds the 'busy' lock, so no document is processed meanwhile."""
    while not engine.ready.is_set() and not engine.failed and time.monotonic() < deadline: engine.ready.wait(min(1.0, max(0.0, deadline - time.monotonic())))
    if not engine.alive(): return {'usable': False, 'code': 'engine_failed' if engine.failed or engine.ready.is_set() else 'warming'}
    try: engine.maintain(min(deadline, time.monotonic() + READY_BUDGET_S))
    except Exception as e: log('maintenance_failed', kind=type(e).__name__)
    sig = engine.signatures()
    if not sig['usable']: log('not_ready', code=sig['code'], signatures=sig.get('version'), signature_age_hours=sig.get('age_hours'))
    return sig


def inspect_pdf(data: bytes, timeout: int) -> tuple[str, list[str]]:
    """('passed' | 'rejected' | 'error', reason codes). The document is parsed in a separate, limited process."""
    try:
        r = subprocess.run([sys.executable, '-I', os.path.join(HERE, 'policy.py')], input=data, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=timeout,
                           cwd='/', env=CHILD_ENV)
    except subprocess.TimeoutExpired: return 'error', ['inspection_timeout']          # wall-clock: may be the host, so retryable
    except OSError: return 'error', ['inspection_unavailable']
    if r.returncode in (-signal.SIGXCPU, -signal.SIGKILL): return 'rejected', ['resource_limit']   # the document itself exceeded the processor limit
    if r.returncode != 0: return 'error', ['inspection_failed']
    try:
        out = json.loads(r.stdout[:4096]); result = out['result']; reasons = [str(x)[:40] for x in out['reasons']][:20]
    except Exception: return 'error', ['inspection_failed']
    if result == 'passed' and not reasons: return 'passed', []
    if result == 'rejected' and reasons: return 'rejected', reasons
    return 'error', ['inspection_failed']


def process(engine: Engine, data: bytes, request_id: str, document_id: str, sha: str, deadline: float) -> dict:
    """Both checks, each limited by its own maximum AND by what is left of the request budget (the scan keeps its share)."""
    cfg = engine.cfg; t0 = time.monotonic()
    pdf_time = min(cfg.inspect_timeout_s, deadline - t0 - cfg.scan_timeout_s)
    pdf_result, reasons = inspect_pdf(data, pdf_time) if pdf_time >= 1 else ('error', ['inspection_timeout']); t1 = time.monotonic()
    scan_result, detail, sig = 'error', 'engine_unavailable', {'usable': False, 'code': 'signatures_unavailable'}
    if engine.alive():
        sig = engine.signatures()
        scan_time = min(cfg.scan_timeout_s, deadline - time.monotonic() - 0.5)
        scan_result, detail = clam.scan(engine.sock, data, scan_time) if scan_time >= 1 else ('error', 'scan_timeout')
        after = engine.signatures()
        if after.get('version') != sig.get('version'): scan_result, detail = 'error', 'signatures_changed'
        # "clean" counts only with current, consistent signatures. A detection stands whatever their age.
        if scan_result == 'clean' and not sig['usable']: scan_result, detail = 'error', sig['code']
    engine.purge_temporary(); t2 = time.monotonic()
    engine_name = f"ClamAV/{sig['engine']}" if sig.get('engine') else 'ClamAV'
    body = {
        'request_id': request_id, 'document_id': document_id, 'sha256': sha, 'size_bytes': len(data),
        'processed_at': datetime.now(timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ'), 'policy_version': POLICY_VERSION,
        'pdf_inspection': {'result': pdf_result, 'engine': f'sync-pdf-policy/{POLICY_VERSION} {PDF_ENGINE}', 'reasons': reasons},
        'malware_scan': {'result': scan_result, 'engine': engine_name, **({'code': detail} if scan_result == 'error' else {}),
                         **({'signatures': {k: sig[k] for k in ('version', 'built_at', 'age_hours', 'main', 'bytecode')}} if 'version' in sig else {})},
        'retryable': pdf_result == 'error' or scan_result == 'error',
    }
    log('inspected', request_id=request_id, document_id=document_id, size_bytes=len(data), pdf=pdf_result, pdf_reasons=reasons, scan=scan_result,
        scan_detail=detail if scan_result != 'clean' else None, signatures=sig.get('version'), signature_age_hours=sig.get('age_hours'),
        pdf_seconds=round(t1 - t0, 3), scan_seconds=round(t2 - t1, 3))
    return body


def _pdf_engine() -> str:
    try:
        import pikepdf
        return f'qpdf/{pikepdf.__libqpdf_version__} pikepdf/{pikepdf.__version__}'
    except Exception: return 'unavailable'


PDF_ENGINE = _pdf_engine()


def read_body(conn, rfile, length: int, seconds: float) -> bytes:
    """The whole body within one total time limit (a slow sender cannot stretch it read by read)."""
    end = time.monotonic() + seconds; buf = bytearray()
    while len(buf) < length:
        left = end - time.monotonic()
        if left <= 0: raise TimeoutError
        conn.settimeout(left); part = rfile.read1(min(65536, length - len(buf)))
        if not part: break
        buf += part
    return bytes(buf)


def make_handler(engine: Engine, backend=None):
    busy = engine.busy                 # one run, or one document, at a time, whatever the platform's concurrency setting
    direct = engine.cfg.direct_api

    class Handler(BaseHTTPRequestHandler):
        protocol_version = 'HTTP/1.1'; server_version = 'scanner'; sys_version = ''

        def log_message(self, *_): pass            # no access log: paths and headers stay out of the logs

        def _send(self, status: int, body: dict, close: bool = False, limit: int = 4096) -> None:
            raw = json.dumps(body, separators=(',', ':')).encode()[:limit]
            self.send_response(status); self.send_header('Content-Type', 'application/json'); self.send_header('Cache-Control', 'no-store')
            self.send_header('X-Content-Type-Options', 'nosniff'); self.send_header('Content-Length', str(len(raw)))
            if close: self.send_header('Connection', 'close'); self.close_connection = True
            self.end_headers(); self.wfile.write(raw)

        def do_GET(self):
            path = self.path.split('?', 1)[0]
            if path == '/readyz' and direct:
                engine.ensure_started()
                # Ready means: engine loaded AND signatures loaded, verified by the self-test, and recent enough.
                # Held open while the engine loads or signatures are refreshed: under request-based billing the
                # processor is only available during a request. Always answers within READY_BUDGET_S.
                deadline = time.monotonic() + READY_BUDGET_S
                engine.ready.wait(0 if engine.failed else engine.cfg.ready_wait_s)
                if not engine.alive():
                    self._send(503, {'ready': False, 'error': 'engine_failed' if engine.failed or engine.ready.is_set() else 'warming', 'retryable': True})
                    if engine.ready.is_set(): os._exit(70)        # the daemon died: let the platform replace this instance
                    return
                if busy.acquire(blocking=False):
                    try: engine.maintain(deadline)
                    except Exception as e: log('maintenance_failed', kind=type(e).__name__)
                    finally: busy.release()
                sig = engine.signatures()
                if sig['usable']: return self._send(200, {'ready': True, 'signatures': {k: sig[k] for k in ('version', 'built_at', 'age_hours')}})
                log('not_ready', code=sig['code'], signatures=sig.get('version'), signature_age_hours=sig.get('age_hours'))
                self._send(503, {'ready': False, 'error': sig['code'], 'retryable': True})
                if engine.ready.is_set() and not engine.alive(): os._exit(70)
                return
            self._send(404, {'error': 'not_found'})

        def do_POST(self):
            deadline = time.monotonic() + REQUEST_BUDGET_S; self.connection.settimeout(engine.cfg.read_timeout_s)
            if self.path == '/v1/run': return self._run()
            if self.path == '/v1/qualify' and engine.cfg.qualify: return self._run(qualify=True)
            if self.path != '/v1/inspect' or not direct: return self._send(404, {'error': 'not_found'}, close=True)
            engine.ensure_started()
            h = self.headers
            request_id, document_id, sha = (h.get('X-Request-Id') or '').lower(), (h.get('X-Document-Id') or '').lower(), (h.get('X-Content-Sha256') or '').lower()
            length = h.get('Content-Length') or ''
            if h.get('Transfer-Encoding'): return self._send(411, {'error': 'length_required'}, close=True)
            if not length.isdigit(): return self._send(411, {'error': 'length_required'}, close=True)
            if int(length) > MAX_BYTES: return self._send(413, {'error': 'too_large'}, close=True)      # refused before a single byte of the body is read
            if int(length) == 0: return self._send(400, {'error': 'empty'}, close=True)
            if (h.get('Content-Type') or '').split(';')[0].strip().lower() != 'application/pdf': return self._send(415, {'error': 'unsupported_type'}, close=True)
            if not UUID.match(request_id) or not UUID.match(document_id) or not SHA.match(sha): return self._send(400, {'error': 'invalid_identifiers'}, close=True)
            if not busy.acquire(blocking=False): return self._send(429, {'error': 'busy', 'retryable': True}, close=True)
            try:
                if engine.failed: return self._send(503, {'error': 'engine_failed', 'retryable': True}, close=True)
                if not engine.ready.wait(engine.cfg.post_ready_wait_s): return self._send(503, {'error': 'warming', 'retryable': True}, close=True)
                # Signatures known to be unusable: no verdict of any kind, and the document is not even read. The
                # caller keeps it in quarantine without counting an attempt; /readyz repairs the signatures.
                sig = engine.signatures()
                if not sig['usable'] and engine.alive():
                    log('refused', request_id=request_id, document_id=document_id, code=sig['code'])
                    return self._send(503, {'error': sig['code'], 'retryable': True}, close=True)
                try: data = read_body(self.connection, self.rfile, int(length), engine.cfg.read_timeout_s)
                except OSError: return self._send(408, {'error': 'read_timeout', 'retryable': True}, close=True)
                if len(data) != int(length): return self._send(400, {'error': 'incomplete_body', 'retryable': True}, close=True)
                if hashlib.sha256(data).hexdigest() != sha:
                    log('refused', request_id=request_id, document_id=document_id, code='checksum_mismatch', size_bytes=len(data))
                    return self._send(422, {'error': 'checksum_mismatch'})
                self._send(200, process(engine, data, request_id, document_id, sha, deadline))
            except Exception as e:
                log('request_failed', request_id=request_id, document_id=document_id, kind=type(e).__name__)
                try: self._send(500, {'error': 'internal', 'retryable': True}, close=True)
                except Exception: pass
            finally:
                busy.release()
                if engine.ready.is_set() and not engine.alive(): os._exit(70)     # the daemon died: let the platform replace this instance

        def _run(self, qualify: bool = False):
            """One pull run. Nothing is read from the caller: whoever may invoke the service can start a run, nothing more."""
            from . import worker
            if backend is None: return self._send(503, {'ok': False, 'error': 'not_configured'}, close=True)
            if not busy.acquire(blocking=False): return self._send(429, {'ok': False, 'error': 'busy'}, close=True)      # an overlapping run does nothing
            try:
                status, body = worker.qualify(engine, backend) if qualify else worker.run_once(engine, backend)
                self._send(status, body, close=True, limit=16384)
            except Exception as e:
                log('run_failed', kind=type(e).__name__)
                try: self._send(500, {'ok': False, 'error': 'internal'}, close=True)
                except Exception: pass
            finally:
                busy.release()
                if engine.failed or (engine.ready.is_set() and not engine.alive()): os._exit(70)     # let the platform start a fresh instance

    return Handler


def main() -> None:
    from . import worker
    from .identity import Identity
    engine = Engine(); backend = None
    os.makedirs(Config.run_dir, mode=0o700, exist_ok=True)
    # The engine is NOT started here: it is started by the first run that finds a document waiting.
    try: backend = worker.Backend(Config.backend_url, Identity(Config.backend_url, Config.metadata_host), Config.local_backend)
    except ValueError: log('not_configured')          # every run answers 503; nothing is ever leased
    server = ThreadingHTTPServer(('0.0.0.0', Config.port), make_handler(engine, backend)); server.daemon_threads = True

    def stop(*_):
        engine.stop(); os._exit(0)
    signal.signal(signal.SIGTERM, stop); signal.signal(signal.SIGINT, stop)
    log('listening', port=Config.port, policy=POLICY_VERSION, pdf_engine=PDF_ENGINE, configured=backend is not None)
    server.serve_forever()


if __name__ == '__main__': main()
