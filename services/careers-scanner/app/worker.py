"""Keyless pull worker (Revision 3). Started by Cloud Scheduler through POST /v1/run; Cloud Run's own invoker check
admits only the scheduler's dedicated identity. One run:

  1. asks the backend whether any document is waiting          (no engine is started for an empty queue)
  2. only then starts ClamAV, and waits until the loaded signatures are verified and recent enough
  3. leases one document at a time, downloads exactly that file through a short-lived link, checks its SHA-256,
     runs both checks, and reports the two results with the lease ticket
  4. asks the backend to perform whatever scheduled maintenance is due (no parameter; the backend alone decides)

The worker has no database or storage credential, cannot release anything, keeps no document after a report, and logs
identifiers and codes only: never a token, a ticket or a link. Standard library only."""
import base64, hashlib, http.client, json, os, re, resource, ssl, time, uuid
from datetime import datetime, timezone
from urllib.parse import urlsplit
from . import clam, server as srv
from .identity import Identity, IdentityUnavailable
from .policy import MAX_BYTES

# Limits of one run (reasons: README, "Pull worker"). Cloud Run's request timeout is set to 600 s; a run ends by 570 s.
MAX_DOCUMENTS_PER_RUN = 20
RUN_BUDGET_S = 570
# The backend may complete interrupted releases inside a poll and releases a document inside a result: both can take as
# long as one backend invocation (it stops its own work at 135 s; the platform ends it at 150 s).
DOWNLOAD_TIMEOUT_S, DOCUMENT_BUDGET_S, RESULT_TIMEOUT_S, BACKEND_TIMEOUT_S, POLL_TIMEOUT_S = 10, 36, 150, 15, 150
PER_DOCUMENT_RESERVE_S = DOWNLOAD_TIMEOUT_S + DOCUMENT_BUDGET_S + RESULT_TIMEOUT_S + 4      # 200: a document is leased only if all of it still fits
MAX_ANSWER_BYTES = 16_384
MAINTAIN_TIMEOUT_S = 150                                                             # one backend invocation; it stops its own work at 135 s
IDENTITY_HEADER = 'X-Careers-Scanner-Identity'

BACKEND = re.compile(r'^https://[a-z0-9]{20}\.supabase\.co/functions/v1/careers-scanner$')
LOCAL = re.compile(r'^http://127\.0\.0\.1:\d{2,5}/functions/v1/careers-scanner$')            # tests only (SCANNER_TEST_LOCAL_BACKEND=1)
UUID = re.compile(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')
SHA = re.compile(r'^[0-9a-f]{64}$')
TICKET = re.compile(r'^[A-Za-z0-9._-]{20,1024}$')


class BackendError(Exception):
    def __init__(self, status: int): super().__init__('backend'); self.status = status      # 0: no answer


class DownloadError(Exception): pass


def _read(conn, resp, limit: int, deadline: float) -> bytes:
    """At most `limit` + 1 bytes, the whole body within one total time limit."""
    buf = bytearray()
    while len(buf) <= limit:
        left = deadline - time.monotonic()
        if left <= 0: raise TimeoutError
        if conn.sock is not None: conn.sock.settimeout(left)
        part = resp.read1(min(65536, limit + 1 - len(buf)))
        if not part: break
        buf += part
    return bytes(buf)


class Backend:
    """The one backend endpoint and the one storage location this worker may talk to. Redirects are never followed."""
    def __init__(self, url: str, identity: Identity, allow_local: bool = False):
        if not (BACKEND.match(url) or (allow_local and LOCAL.match(url))): raise ValueError('backend address')
        u = urlsplit(url); self.url, self.identity, self.secure, self.netloc, self.path = url, identity, u.scheme == 'https', u.netloc, u.path
        origin = re.escape(f'{u.scheme}://{u.netloc}')
        # A download link is accepted only for one object of the quarantine bucket on this same backend.
        self.link = re.compile(rf'^{origin}(/storage/v1/object/sign/careers-cv-quarantine/[0-9a-f-]{{36}}/[0-9a-f-]{{36}}\?token=[A-Za-z0-9._-]{{20,2000}})$')

    def _connect(self, timeout: float):
        return http.client.HTTPSConnection(self.netloc, timeout=timeout, context=ssl.create_default_context()) if self.secure else http.client.HTTPConnection(self.netloc, timeout=timeout)

    def post(self, body: dict, token: str | None, timeout: float) -> tuple[int, bytes]:
        """One request. The identity token travels in its own header, never in "Authorization" and never in the address."""
        raw = json.dumps(body, separators=(',', ':')).encode(); deadline = time.monotonic() + timeout; c = self._connect(timeout)
        try:
            c.request('POST', self.path, body=raw, headers={'Content-Type': 'application/json', **({IDENTITY_HEADER: token} if token else {})})
            r = c.getresponse(); return r.status, _read(c, r, MAX_ANSWER_BYTES, deadline)
        except (OSError, http.client.HTTPException): raise BackendError(0) from None
        finally: c.close()

    def call(self, body: dict, timeout: float) -> dict:
        status, data = self.post(body, self.identity.token(), timeout)
        r = type('R', (), {'status': status})
        if r.status != 200 or len(data) > MAX_ANSWER_BYTES: raise BackendError(r.status)
        try: out = json.loads(data)
        except ValueError: raise BackendError(r.status) from None
        if not isinstance(out, dict) or out.get('ok') is not True: raise BackendError(r.status)
        return out

    def fetch(self, link: str, size: int, timeout: float) -> bytes:
        m = self.link.match(link) if isinstance(link, str) else None
        if not m: raise DownloadError('link_refused')
        deadline = time.monotonic() + timeout; c = self._connect(timeout)
        try:
            c.request('GET', m.group(1)); r = c.getresponse()
            if r.status != 200: raise DownloadError(f'status_{r.status}')        # includes every redirect
            data = _read(c, r, size, deadline)
        except (OSError, http.client.HTTPException): raise DownloadError('unreachable') from None
        finally: c.close()
        if len(data) != size: raise DownloadError('size_differs')
        return data


def _lease(doc) -> dict | None:
    """The lease exactly as the backend must state it, or None."""
    if not isinstance(doc, dict): return None
    d, r, s, n, t, link, until = (doc.get(k) for k in ('document_id', 'request_id', 'sha256', 'size_bytes', 'ticket', 'download_url', 'lease_expires_at'))
    if not (isinstance(d, str) and UUID.match(d) and isinstance(r, str) and UUID.match(r) and isinstance(s, str) and SHA.match(s) and isinstance(t, str) and TICKET.match(t)): return None
    if not (isinstance(n, int) and not isinstance(n, bool) and 1 <= n <= MAX_BYTES and isinstance(link, str) and isinstance(until, str)): return None
    try: left = datetime.strptime(until, '%Y-%m-%dT%H:%M:%S.%fZ').replace(tzinfo=timezone.utc).timestamp() - time.time()
    except ValueError: return None
    if left < PER_DOCUMENT_RESERVE_S: return None                                   # the lease would end before the report
    return {'document_id': d, 'request_id': r, 'sha256': s, 'size_bytes': n, 'ticket': t, 'link': link}


def _inspect(engine, backend: Backend, lease: dict) -> dict:
    try: data = backend.fetch(lease['link'], lease['size_bytes'], DOWNLOAD_TIMEOUT_S)
    except DownloadError as e:
        srv.log('download_failed', request_id=lease['request_id'], document_id=lease['document_id'], code=str(e)); return {'failure': 'download_failed'}
    if hashlib.sha256(data).hexdigest() != lease['sha256']:
        srv.log('refused', request_id=lease['request_id'], document_id=lease['document_id'], code='checksum_mismatch', size_bytes=len(data)); return {'failure': 'checksum_mismatch'}
    return {'response': srv.process(engine, data, lease['request_id'], lease['document_id'], lease['sha256'], time.monotonic() + DOCUMENT_BUDGET_S)}


def run_once(engine, backend: Backend, budget: float = RUN_BUDGET_S, max_documents: int = MAX_DOCUMENTS_PER_RUN, reserve: float = PER_DOCUMENT_RESERVE_S) -> tuple[int, dict]:
    t0 = time.monotonic(); deadline = t0 + budget
    out = {'ok': True, 'waiting': 0, 'engine': 'not_started', 'leased': 0, 'reported': 0, 'unreported': 0}

    def done(status: int, **more) -> tuple[int, dict]:
        out.update(more); srv.log('run_finished', seconds=round(time.monotonic() - t0, 1), **{k: v for k, v in out.items() if k != 'ok'}); return status, out

    def finish(status: int, **more) -> tuple[int, dict]:
        # Last step of every run that reached the backend: ask it to perform whatever scheduled maintenance is due
        # (emails, clean-up, retention, backups). No parameter is sent and no document is involved; the backend decides.
        left = deadline - time.monotonic()
        if left < 20: return done(status, maintenance='no_time', **more)
        try: tasks = backend.call({'action': 'maintain'}, min(MAINTAIN_TIMEOUT_S, left)).get('tasks')
        except (BackendError, IdentityUnavailable): return done(status, maintenance='unavailable', **more)
        summary = {}
        for job, r in (tasks.items() if isinstance(tasks, dict) else ()):
            if not (isinstance(job, str) and re.fullmatch(r'[a-z_]{1,30}', job)): continue
            summary[job] = ('failed' if r.get('failed') else 'ok' if r.get('ran') else 'busy') if isinstance(r, dict) else str(r)[:10]
        if any(v in ('failed', 'error') for v in summary.values()): srv.log('maintenance_failed', **summary)
        return done(status, maintenance=summary, **more)

    try: waiting = backend.call({'action': 'poll'}, POLL_TIMEOUT_S).get('waiting')
    except IdentityUnavailable: return done(503, ok=False, error='identity_unavailable')
    except BackendError as e: return done(503, ok=False, error='backend_unavailable', backend_status=e.status)
    out['waiting'] = waiting if isinstance(waiting, int) and not isinstance(waiting, bool) and waiting > 0 else 0
    if not out['waiting']: return finish(200)                     # empty queue: the engine is not started, nothing is loaded
    engine.ensure_started()
    sig = srv.ready_within(engine, deadline - reserve)
    if not sig['usable']: return finish(200, engine=sig['code'])  # nothing is leased, no attempt is counted
    out['engine'] = 'ready'
    while out['leased'] < max_documents and deadline - time.monotonic() >= reserve:
        # Checked again before every lease: a verdict is only ever asked of an engine with usable signatures.
        if not engine.alive(): out['engine'] = 'engine_failed'; break
        sig = engine.signatures()
        if not sig['usable']: out['engine'] = sig['code']; break
        try: doc = backend.call({'action': 'lease'}, BACKEND_TIMEOUT_S).get('document')
        except (BackendError, IdentityUnavailable): out.update(ok=False, error='backend_unavailable'); break
        if doc is None: break
        lease = _lease(doc)
        if lease is None: out.update(ok=False, error='lease_malformed'); break       # not processed; the lease expires by itself
        out['leased'] += 1
        report = {'action': 'result', 'ticket': lease['ticket'], **_inspect(engine, backend, lease)}
        outcome = None
        for attempt in (1, 2):                                                       # a lost report is sent once more; the backend accepts a ticket once
            try: outcome = str(backend.call(report, RESULT_TIMEOUT_S if attempt == 1 else min(RESULT_TIMEOUT_S, max(5, deadline - time.monotonic()))).get('outcome'))[:20]; break
            except IdentityUnavailable: break
            except BackendError as e:
                if e.status == 409: outcome = 'already_handled'; break
                if e.status not in (0, 500, 502, 503, 504): break
        out['reported' if outcome else 'unreported'] += 1
        srv.log('document_reported', request_id=lease['request_id'], document_id=lease['document_id'], outcome=outcome)
    return finish(200) if out['ok'] else done(503)


# ---- Hosted qualification (POST /v1/qualify, only while SCANNER_QUALIFY=1) ------------------------------------------
# Synthetic input only, generated here; nothing is read from the caller, nothing is leased, no document of the backend is
# touched. Reports identifiers, codes and timings: never a token.
def synthetic_pdf(catalog: bytes = b'', extra: tuple = (), resources: bytes = b'') -> bytes:
    stream = b'BT /F1 12 Tf 72 770 Td (Synthetic qualification document. No personal data.) Tj ET'
    objects = [b'<< /Type /Catalog /Pages 2 0 R' + catalog + b' >>', b'<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
               b'<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 5 0 R >>' + resources + b' >> /Contents 4 0 R >>',
               b'<< /Length %d >>\nstream\n' % len(stream) + stream + b'\nendstream', b'<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>', *extra]
    out = bytearray(b'%PDF-1.4\n%\xe2\xe3\xcf\xd3\n'); offsets = []
    for i, body in enumerate(objects, 1): offsets.append(len(out)); out += b'%d 0 obj\n' % i + body + b'\nendobj\n'
    xref = len(out); out += b'xref\n0 %d\n0000000000 65535 f \n' % (len(objects) + 1) + b''.join(b'%010d 00000 n \n' % o for o in offsets)
    out += b'trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n' % (len(objects) + 1, xref)
    return bytes(out)


def _claims(token: str) -> tuple[dict, dict]:
    part = lambda p: json.loads(base64.urlsafe_b64decode(p + '=' * (-len(p) % 4)))
    h, c, _ = token.split('.'); return part(h), part(c)


def _mb(path: str):
    try:
        with open(path) as f: v = f.read().strip()
        return round(int(v) / 1048576, 1) if v.isdigit() else v
    except OSError: return None


def qualify(engine, backend: Backend) -> tuple[int, dict]:
    t0 = time.monotonic(); checks = {}; out = {'ok': False, 'policy': srv.POLICY_VERSION, 'checks': checks}

    def done() -> tuple[int, dict]:
        peak = lambda who: round(resource.getrusage(who).ru_maxrss / 1024, 1)
        checks['resources'] = {'service_peak_mb': peak(resource.RUSAGE_SELF), 'children_peak_mb': peak(resource.RUSAGE_CHILDREN), 'container_now_mb': _mb('/sys/fs/cgroup/memory.current'),
                               'container_peak_mb': _mb('/sys/fs/cgroup/memory.peak'), 'container_limit_mb': _mb('/sys/fs/cgroup/memory.max'), 'since_process_start_s': round(time.time() - engine.started_at, 1)}
        out['seconds'] = round(time.monotonic() - t0, 1); out['ok'] = all(c.get('ok', True) for c in checks.values())
        srv.log('qualification', **out); return 200, out

    # 1 The identity the platform gives this instance (claims only; the token itself is never reported).
    t = time.monotonic()
    try: token = backend.identity.token(); header, c = _claims(token)
    except (IdentityUnavailable, ValueError): checks['identity'] = {'ok': False}; return done()
    checks['identity'] = {'ok': c.get('aud') == backend.url and c.get('email_verified') is True and header.get('alg') == 'RS256' and bool(header.get('kid')),
                          'issuer': c.get('iss'), 'audience_is_backend': c.get('aud') == backend.url, 'subject': c.get('sub'), 'email': c.get('email'), 'email_verified': c.get('email_verified'),
                          'lifetime_s': (c.get('exp') or 0) - (c.get('iat') or 0), 'algorithm': header.get('alg'), 'seconds': round(time.monotonic() - t, 2)}

    # 2 The backend: accepts exactly this identity for exactly this audience; refuses everything else like a missing function.
    def status(tok, body={'action': 'poll'}):
        t = time.monotonic()
        try: s, data = backend.post(body, tok, POLL_TIMEOUT_S)
        except BackendError: return 0, None, round(time.monotonic() - t, 2)
        try: parsed = json.loads(data)
        except ValueError: parsed = None
        return s, parsed, round(time.monotonic() - t, 2)
    polls = [status(token) for _ in range(3)]
    checks['backend_accepts_identity'] = {'ok': all(s == 200 and isinstance(b, dict) and b.get('ok') is True for s, b, _ in polls), 'statuses': [s for s, _, _ in polls], 'seconds': [x for _, _, x in polls],
                                          'waiting': polls[0][1].get('waiting') if isinstance(polls[0][1], dict) else None}
    try: other = Identity('https://qualification.invalid/another-audience', backend.identity.host, backend.identity.timeout).token()
    except IdentityUnavailable: other = None
    i = len(token) - 40; flipped = token[:i] + ('A' if token[i] != 'A' else 'B') + token[i + 1:]      # one character of the signature
    for name, tok in (('backend_refuses_another_audience', other), ('backend_refuses_altered_token', flipped), ('backend_refuses_no_identity', None)):
        s = status(tok)[0] if (tok or name.endswith('no_identity')) else -1
        checks[name] = {'ok': s == 404, 'status': s}

    # 3 The engine: a real cold start with a real signature update, as a first working run would see it.
    t = time.monotonic(); engine.ensure_started(); sig = srv.ready_within(engine, t + 420)
    checks['engine'] = {'ok': bool(sig.get('usable')), 'code': sig.get('code'), 'ready_after_s': round(time.monotonic() - t, 1), 'signature_version': sig.get('version'), 'signatures_built_at': sig.get('built_at'),
                        'signature_age_hours': sig.get('age_hours'), 'update_attempts': engine.update_attempts, 'update_confirmed': engine.last_update_ok > 0}
    if not sig.get('usable'): return done()

    # 4 Both checks on synthetic input: a clean PDF, a PDF with active content, and the standard harmless antivirus test string.
    script = (b'<< /Type /Action /S /JavaScript /JS (app.alert\\(1\\);) >>',)
    cases = (('synthetic_clean_pdf', synthetic_pdf(), 'passed', 'clean'), ('synthetic_pdf_with_active_content', synthetic_pdf(b' /OpenAction 6 0 R', script), 'rejected', 'clean'),
             ('antivirus_test_string', clam.TEST_STRING, 'rejected', 'infected'), ('antivirus_test_string_in_pdf', synthetic_pdf(extra=(b'<< /Length %d >>\nstream\n' % len(clam.TEST_STRING) + clam.TEST_STRING + b'\nendstream',), resources=b' /E 6 0 R'), None, 'infected'))
    for name, data, want_pdf, want_scan in cases:
        t = time.monotonic(); r = srv.process(engine, data, str(uuid.uuid4()), str(uuid.uuid4()), hashlib.sha256(data).hexdigest(), time.monotonic() + DOCUMENT_BUDGET_S)
        pdf, scan = r['pdf_inspection']['result'], r['malware_scan']['result']
        checks[name] = {'ok': (want_pdf is None or pdf == want_pdf) and scan == want_scan, 'pdf': pdf, 'reasons': r['pdf_inspection']['reasons'][:5], 'scan': scan, 'seconds': round(time.monotonic() - t, 2), 'bytes': len(data)}
    return done()
