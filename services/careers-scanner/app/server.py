"""Private CV inspection service: strict PDF inspection + ClamAV, two independent results bound to one SHA-256.

It receives the document's bytes and three opaque technical identifiers. It has no database or storage credentials,
keeps no document after the request, cannot release anything, and logs identifiers and result codes only.
Standard library only (the PDF inspection child process uses pikepdf)."""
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
    update_interval_s = _int('SCANNER_UPDATE_INTERVAL_MINUTES', 180, 30, 1440) * 60  # at most one update attempt per interval
    update_timeout_s = _int('SCANNER_UPDATE_TIMEOUT_SECONDS', 45, 5, 120)
    start_timeout_s = _int('SCANNER_ENGINE_START_TIMEOUT_SECONDS', 180, 10, 600)
    inspect_timeout_s = _int('SCANNER_PDF_TIMEOUT_SECONDS', 20, 2, 60)
    scan_timeout_s = _int('SCANNER_SCAN_TIMEOUT_SECONDS', 35, 2, 60)
    ready_wait_s = _int('SCANNER_READY_WAIT_SECONDS', 45, 0, 55)
    read_timeout_s = _int('SCANNER_READ_TIMEOUT_SECONDS', 15, 2, 30)
    update_enabled = os.environ.get('SCANNER_UPDATE_SIGNATURES', '1') != '0'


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
        self.ready = threading.Event(); self.failed = False; self.lock = threading.Lock()
        self.last_update_attempt = 0.0; self.last_update_ok = 0.0; self.update_attempts = 0; self.started_at = time.time()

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

    def update_signatures(self, reason: str) -> bool:
        """One bounded freshclam run. Returns True when freshclam confirmed the files are current."""
        if not self.cfg.update_enabled: return False
        self.last_update_attempt = time.time(); self.update_attempts += 1; t = time.monotonic()
        before = clam.signature_files(self.cfg.db_dir)
        try:
            r = subprocess.run([self.cfg.freshclam, f'--config-file={self.freshclam_conf}', '--stdout', '--quiet'], stdin=subprocess.DEVNULL,
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=self.cfg.update_timeout_s)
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
            self.update_signatures('startup')
            t = time.monotonic()
            self.proc = subprocess.Popen([self.cfg.clamd, f'--config-file={clamd_conf}'], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            while time.monotonic() - t < self.cfg.start_timeout_s:
                if self.proc.poll() is not None: break
                if os.path.exists(self.sock) and clam.ping(self.sock):
                    log('engine_ready', seconds=round(time.monotonic() - t, 1), since_process_start=round(time.time() - self.started_at, 1)); self.ready.set(); return
                time.sleep(0.25)
            log('engine_failed', exited=self.proc.poll() is not None)
        except Exception as e: log('engine_failed', kind=type(e).__name__)
        self.failed = True

    def alive(self) -> bool:
        return self.ready.is_set() and self.proc is not None and self.proc.poll() is None

    def refresh_if_due(self) -> None:
        """Long-lived instance: at most one update attempt per interval; a changed file is loaded before the next scan."""
        if not self.cfg.update_enabled or time.time() - self.last_update_attempt < self.cfg.update_interval_s: return
        before = clam.signature_files(self.cfg.db_dir)
        self.update_signatures('interval')
        after = clam.signature_files(self.cfg.db_dir)
        if after and after != before and clam.reload(self.sock):
            t = time.monotonic()
            while time.monotonic() - t < 90:
                now = clam.loaded(self.sock)
                if now and now[1] == after['daily'][0]: break
                time.sleep(0.5)

    def signatures(self) -> dict:
        """State of the signatures clamd has actually loaded. 'usable' is False when anything is missing, inconsistent or too old."""
        files = clam.signature_files(self.cfg.db_dir); now = clam.loaded(self.sock)
        if not files or not now: return {'usable': False, 'code': 'signatures_unavailable'}
        version, built = files['daily']
        age_h = round(max(0.0, time.time() - built) / 3600, 2)
        info = {'version': version, 'built_at': datetime.fromtimestamp(built, timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ'), 'age_hours': age_h,
                'main': files['main'][0], 'bytecode': files['bytecode'][0], 'engine': now[0]}
        if now[1] != version: return {**info, 'usable': False, 'code': 'signatures_not_loaded'}     # files on disk differ from what clamd uses
        if built > time.time() + 3600: return {**info, 'usable': False, 'code': 'signatures_invalid'}
        if age_h > self.cfg.max_signature_age_h: return {**info, 'usable': False, 'code': 'signatures_stale'}
        return {**info, 'usable': True}

    def stop(self) -> None:
        if self.proc and self.proc.poll() is None:
            self.proc.terminate()
            try: self.proc.wait(10)
            except subprocess.TimeoutExpired: self.proc.kill()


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


def process(engine: Engine, data: bytes, request_id: str, document_id: str, sha: str) -> dict:
    cfg = engine.cfg; t0 = time.monotonic()
    pdf_result, reasons = inspect_pdf(data, cfg.inspect_timeout_s); t1 = time.monotonic()
    scan_result, detail, sig = 'error', 'engine_unavailable', {'usable': False, 'code': 'signatures_unavailable'}
    if engine.alive():
        engine.refresh_if_due()
        sig = engine.signatures()
        scan_result, detail = clam.scan(engine.sock, data, cfg.scan_timeout_s)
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


def make_handler(engine: Engine):
    busy = threading.Semaphore(1)      # one document at a time, whatever the platform's concurrency setting

    class Handler(BaseHTTPRequestHandler):
        protocol_version = 'HTTP/1.1'; server_version = 'scanner'; sys_version = ''

        def log_message(self, *_): pass            # no access log: paths and headers stay out of the logs

        def _send(self, status: int, body: dict, close: bool = False) -> None:
            raw = json.dumps(body, separators=(',', ':')).encode()[:4096]
            self.send_response(status); self.send_header('Content-Type', 'application/json'); self.send_header('Cache-Control', 'no-store')
            self.send_header('X-Content-Type-Options', 'nosniff'); self.send_header('Content-Length', str(len(raw)))
            if close: self.send_header('Connection', 'close'); self.close_connection = True
            self.end_headers(); self.wfile.write(raw)

        def do_GET(self):
            path = self.path.split('?', 1)[0]
            if path == '/readyz':
                # Held open while the engine loads: under request-based billing the processor is only available during a request.
                engine.ready.wait(0 if engine.failed else engine.cfg.ready_wait_s)
                if engine.alive(): return self._send(200, {'ready': True, 'signatures': {k: v for k, v in engine.signatures().items() if k in ('version', 'age_hours', 'usable')}})
                return self._send(503, {'ready': False, 'error': 'engine_failed' if engine.failed else 'warming'})
            self._send(404, {'error': 'not_found'})

        def do_POST(self):
            self.connection.settimeout(engine.cfg.read_timeout_s)
            if self.path != '/v1/inspect': return self._send(404, {'error': 'not_found'}, close=True)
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
                if not engine.ready.wait(engine.cfg.ready_wait_s): return self._send(503, {'error': 'warming', 'retryable': True}, close=True)
                try: data = self.rfile.read(int(length))
                except OSError: return self._send(408, {'error': 'read_timeout', 'retryable': True}, close=True)
                if len(data) != int(length): return self._send(400, {'error': 'incomplete_body', 'retryable': True}, close=True)
                if hashlib.sha256(data).hexdigest() != sha:
                    log('refused', request_id=request_id, document_id=document_id, code='checksum_mismatch', size_bytes=len(data))
                    return self._send(422, {'error': 'checksum_mismatch'})
                self._send(200, process(engine, data, request_id, document_id, sha))
            except Exception as e:
                log('request_failed', request_id=request_id, document_id=document_id, kind=type(e).__name__)
                try: self._send(500, {'error': 'internal', 'retryable': True}, close=True)
                except Exception: pass
            finally:
                busy.release()
                if engine.ready.is_set() and not engine.alive(): os._exit(70)     # the daemon died: let the platform replace this instance

    return Handler


def main() -> None:
    engine = Engine()
    os.makedirs(Config.run_dir, mode=0o700, exist_ok=True)
    threading.Thread(target=engine.start, daemon=True).start()
    server = ThreadingHTTPServer(('0.0.0.0', Config.port), make_handler(engine)); server.daemon_threads = True

    def stop(*_):
        engine.stop(); os._exit(0)
    signal.signal(signal.SIGTERM, stop); signal.signal(signal.SIGINT, stop)
    log('listening', port=Config.port, policy=POLICY_VERSION, pdf_engine=PDF_ENGINE)
    server.serve_forever()


if __name__ == '__main__': main()
