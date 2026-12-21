"""Keyless pull worker (Revision 3). Started by Cloud Scheduler through POST /v1/run; Cloud Run's own invoker check
admits only the scheduler's dedicated identity. One run:

  1. asks the backend whether any document is waiting          (no engine is started for an empty queue)
  2. only then starts ClamAV, and waits until the loaded signatures are verified and recent enough
  3. leases one document at a time, downloads exactly that file through a short-lived link, checks its SHA-256,
     runs both checks, and reports the two results with the lease ticket

The worker has no database or storage credential, cannot release anything, keeps no document after a report, and logs
identifiers and codes only: never a token, a ticket or a link. Standard library only."""
import hashlib, http.client, json, re, ssl, time
from datetime import datetime, timezone
from urllib.parse import urlsplit
from . import server as srv
from .identity import Identity, IdentityUnavailable
from .policy import MAX_BYTES

# Limits of one run (reasons: README, "Pull worker"). Cloud Run's request timeout is set to 600 s; a run ends by 540 s.
MAX_DOCUMENTS_PER_RUN = 20
RUN_BUDGET_S = 540
DOWNLOAD_TIMEOUT_S, DOCUMENT_BUDGET_S, RESULT_TIMEOUT_S, BACKEND_TIMEOUT_S = 10, 36, 90, 15
PER_DOCUMENT_RESERVE_S = DOWNLOAD_TIMEOUT_S + DOCUMENT_BUDGET_S + RESULT_TIMEOUT_S + 4      # 140: a document is leased only if all of it still fits
MAX_ANSWER_BYTES = 16_384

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

    def call(self, body: dict, timeout: float) -> dict:
        token = self.identity.token(); raw = json.dumps(body, separators=(',', ':')).encode(); deadline = time.monotonic() + timeout; c = self._connect(timeout)
        try:
            c.request('POST', self.path, body=raw, headers={'Authorization': f'Bearer {token}', 'Content-Type': 'application/json'})
            r = c.getresponse(); data = _read(c, r, MAX_ANSWER_BYTES, deadline)
        except (OSError, http.client.HTTPException): raise BackendError(0) from None
        finally: c.close()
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

    try: waiting = backend.call({'action': 'poll'}, BACKEND_TIMEOUT_S).get('waiting')
    except IdentityUnavailable: return done(503, ok=False, error='identity_unavailable')
    except BackendError as e: return done(503, ok=False, error='backend_unavailable', backend_status=e.status)
    out['waiting'] = waiting if isinstance(waiting, int) and not isinstance(waiting, bool) and waiting > 0 else 0
    if not out['waiting']: return done(200)                       # empty queue: the engine is not started, nothing is loaded
    engine.ensure_started()
    sig = srv.ready_within(engine, deadline - reserve)
    if not sig['usable']: return done(200, engine=sig['code'])    # nothing is leased, no attempt is counted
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
    return done(200 if out['ok'] else 503)
