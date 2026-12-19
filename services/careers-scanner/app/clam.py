"""Minimal client for a local clamd (unix socket) and reading of the signature files' own headers. Standard library only."""
import os, socket, struct, time
from datetime import datetime, timezone

CHUNK = 64 * 1024
# The industry-standard harmless antivirus test string, kept in two pieces so that this source file is not itself
# reported by an antivirus program. Used only for the self-test after signatures are loaded.
TEST_STRING = b'X5O!P%@AP[4\\PZX54(P^)7CC)7}$' + b'EICAR-STANDARD-ANTIVIRUS-TEST-FILE!$H+H*'
HARMLESS = b'%PDF-1.4\n% self-test\n%%EOF\n'


def self_test(sock_path: str, timeout: float = 5) -> bool:
    """The loaded signatures really detect: the test string is reported as infected AND a harmless buffer as clean."""
    return scan(sock_path, TEST_STRING, timeout)[0] == 'infected' and scan(sock_path, HARMLESS, timeout)[0] == 'clean'


def _command(sock_path: str, command: bytes, timeout: float) -> str:
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
        s.settimeout(timeout); s.connect(sock_path); s.sendall(b'z' + command + b'\0')
        return _reply(s)


def _reply(s: socket.socket) -> str:
    buf = b''
    while not buf.endswith(b'\0') and len(buf) < 4096:
        part = s.recv(4096)
        if not part: break
        buf += part
    return buf.rstrip(b'\0').decode('ascii', 'replace').strip()


def ping(sock_path: str) -> bool:
    try: return _command(sock_path, b'PING', 3) == 'PONG'
    except OSError: return False


def loaded(sock_path: str) -> tuple[str, str] | None:
    """(engine version, daily signature version) as clamd itself reports them, e.g. ('1.5.5', '28214')."""
    try: parts = _command(sock_path, b'VERSION', 5).split('/')
    except OSError: return None
    if len(parts) < 2 or not parts[0].startswith('ClamAV '): return None
    return parts[0][7:].strip(), parts[1].strip()


def reload(sock_path: str) -> bool:
    try: return _command(sock_path, b'RELOAD', 10) == 'RELOADING'
    except OSError: return False


def scan(sock_path: str, data: bytes, timeout: float) -> tuple[str, str]:
    """('clean' | 'infected' | 'error', detail). detail: signature name, or an error code. Never raises."""
    deadline = time.monotonic() + timeout
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
            s.settimeout(timeout); s.connect(sock_path); s.sendall(b'zINSTREAM\0')
            for i in range(0, len(data), CHUNK):
                if time.monotonic() > deadline: return 'error', 'scan_timeout'
                part = data[i:i + CHUNK]; s.sendall(struct.pack('!L', len(part)) + part)
            s.sendall(struct.pack('!L', 0))
            s.settimeout(max(1.0, deadline - time.monotonic()))
            answer = _reply(s)
    except socket.timeout: return 'error', 'scan_timeout'
    except OSError: return 'error', 'engine_unavailable'
    if answer == 'stream: OK': return 'clean', ''
    if answer.startswith('stream: ') and answer.endswith(' FOUND'):
        name = answer[8:-6].strip()[:120]
        # A limit was reached: the file was not inspected completely. That is not a verdict.
        if name.startswith('Heuristics.Limits.Exceeded'): return 'error', 'scan_incomplete'
        return 'infected', name
    return 'error', 'scan_failed'       # includes "... ERROR" answers such as a size limit or an internal failure


def signature_files(db_dir: str) -> dict[str, tuple[str, float]] | None:
    """{'daily': (version, build time as epoch seconds), 'main': ..., 'bytecode': ...} from each file's 512-byte header.
    None when a required file is missing or its header cannot be read."""
    out = {}
    for name in ('daily', 'main', 'bytecode'):
        best = None
        for ext in ('cld', 'cvd'):
            path = os.path.join(db_dir, f'{name}.{ext}')
            try:
                with open(path, 'rb') as f: fields = f.read(512).decode('ascii', 'replace').strip().split(':')
            except OSError: continue
            if len(fields) < 8 or fields[0] != 'ClamAV-VDB' or not fields[2].isdigit(): continue
            built = None
            if len(fields) > 8 and fields[8].strip().isdigit(): built = float(fields[8].strip())
            else:
                try: built = datetime.strptime(fields[1].strip(), '%d %b %Y %H-%M %z').astimezone(timezone.utc).timestamp()
                except ValueError: continue
            if best is None or int(fields[2]) > int(best[0]): best = (fields[2], built)
        if best is None: return None
        out[name] = best
    return out
