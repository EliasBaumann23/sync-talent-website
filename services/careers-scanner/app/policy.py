"""Strict PDF inspection (policy in PDF_POLICY.md). Parses with qpdf through pikepdf; never renders, executes, repairs
or rewrites the document. Runs as a short-lived child process with hard memory and processor limits:

    python -m app.policy < document.pdf   ->  one JSON line {"result": "passed" | "rejected", "reasons": [...]}

Exit status 0 = verdict printed. Any other exit (crash, kill) is reported by the caller as an inspection ERROR, never
as a pass. Nothing about the document is printed except the reason codes below."""
import io, json, resource, sys, zlib
import pikepdf

POLICY_VERSION = '1.0.0'
MAX_BYTES = 10_485_760
MAX_OBJECTS, MAX_PAGES, MAX_DEPTH = 50_000, 200, 40
MAX_STREAM_BYTES, MAX_TOTAL_STREAM_BYTES = 64 * 1024 * 1024, 192 * 1024 * 1024   # decoded sizes, counted while streaming
MEMORY_LIMIT_BYTES, CPU_LIMIT_SECONDS = 768 * 1024 * 1024, 15

# Keys that must not appear in any dictionary, wherever it is stored (directly, indirectly or in an object stream).
FORBIDDEN_KEYS = {'/JS': 'javascript', '/JavaScript': 'javascript', '/AA': 'automatic_action', '/EmbeddedFiles': 'embedded_file', '/EF': 'embedded_file',
                  '/Collection': 'embedded_file', '/RichMedia': 'rich_media', '/RichMediaContent': 'rich_media', '/XFA': 'xfa_form', '/Encrypt': 'encrypted', '/FFilter': 'external_stream'}
# Values of /S, /Subtype or /Type that must not appear anywhere.
FORBIDDEN_NAMES = {'/JavaScript': 'javascript', '/Launch': 'launch_action', '/GoToR': 'remote_action', '/GoToE': 'embedded_goto', '/SubmitForm': 'form_action', '/ImportData': 'form_action',
                   '/ResetForm': 'form_action', '/Hide': 'prohibited_action', '/Named': 'prohibited_action', '/SetOCGState': 'prohibited_action',
                   '/GoTo3DView': 'rich_media', '/RichMediaExecute': 'rich_media', '/Rendition': 'rich_media', '/Movie': 'rich_media', '/Sound': 'rich_media', '/3D': 'rich_media',
                   '/RichMedia': 'rich_media', '/Screen': 'rich_media', '/FileAttachment': 'embedded_file', '/EmbeddedFile': 'embedded_file', '/Filespec': 'file_reference',
                   '/Widget': 'interactive_form', '/PS': 'postscript', '/Crypt': 'encrypted'}
ALLOWED_ACTIONS = {'/GoTo', '/URI'}                       # internal navigation and ordinary links only
ALLOWED_URI_SCHEMES = ('http://', 'https://', 'mailto:', 'tel:')
IMAGE_FILTERS = {'/DCTDecode', '/JPXDecode', '/CCITTFaxDecode', '/JBIG2Decode'}   # image codecs: accepted without decoding
KNOWN_FILTERS = IMAGE_FILTERS | {'/FlateDecode', '/LZWDecode', '/ASCII85Decode', '/ASCIIHexDecode', '/RunLengthDecode'}
CONTAINERS = (pikepdf.Dictionary, pikepdf.Array, pikepdf.Stream)


def _names(v):
    if isinstance(v, pikepdf.Name): return [str(v)]
    if isinstance(v, pikepdf.Array): return [str(x) for x in v]
    return []


def _action(a, reasons, hops=0):
    """An action reached through /A, /OpenAction or /Next: only GoTo and URI, also along the whole /Next chain."""
    if hops > 20: reasons.add('prohibited_action'); return
    if isinstance(a, pikepdf.Array):
        for x in a:
            if isinstance(x, pikepdf.Dictionary): _action(x, reasons, hops + 1)
        return
    if not isinstance(a, pikepdf.Dictionary) or '/S' not in a: return      # a destination, or a structure attribute object
    kind = str(a.get('/S'))
    if kind not in ALLOWED_ACTIONS: reasons.add(FORBIDDEN_NAMES.get(kind, 'prohibited_action'))
    if kind == '/URI':
        uri = a.get('/URI')
        text = (bytes(uri).decode('latin-1') if isinstance(uri, pikepdf.String) else '').strip().lower()
        head = text.split('/', 1)[0]
        if not text or (':' in head and not text.startswith(ALLOWED_URI_SCHEMES)): reasons.add('unsafe_link')
    if '/Next' in a: _action(a.get('/Next'), reasons, hops + 1)


def _walk(obj, reasons, depth):
    """One object and everything stored directly inside it. Indirect children are visited by the main loop."""
    if depth > MAX_DEPTH: reasons.add('excessive_nesting'); return
    if isinstance(obj, (pikepdf.Dictionary, pikepdf.Stream)):
        for key in obj.keys():
            if key in FORBIDDEN_KEYS: reasons.add(FORBIDDEN_KEYS[key])
            val = obj.get(key)
            if key in ('/S', '/Subtype', '/Type') and isinstance(val, pikepdf.Name) and str(val) in FORBIDDEN_NAMES: reasons.add(FORBIDDEN_NAMES[str(val)])
            if key in ('/A', '/Next') or (key == '/OpenAction' and isinstance(val, pikepdf.Dictionary)): _action(val, reasons)
            if isinstance(val, CONTAINERS) and not val.is_indirect: _walk(val, reasons, depth + 1)
    elif isinstance(obj, pikepdf.Array):
        for val in obj:
            if isinstance(val, CONTAINERS) and not val.is_indirect: _walk(val, reasons, depth + 1)


def _flate_size(raw, cap):
    """Decoded length of a Flate stream, counted in 1 MB steps without keeping the output. None = over the cap."""
    d = zlib.decompressobj(); total = 0; buf = raw
    while buf:
        out = d.decompress(buf, 1 << 20); total += len(out)
        if total > cap: return None
        buf = d.unconsumed_tail
        if not out and not buf: break
    return total


def _stream_size(obj, reasons, budget):
    """Decoded size of one stream, bounded. Returns None when the limits are exceeded."""
    if '/F' in obj: reasons.add('external_stream')            # stream data kept in another file
    filters = _names(obj.get('/Filter'))
    if any(f not in KNOWN_FILTERS for f in filters): reasons.add('unsupported_filter'); return 0
    if set(filters) & IMAGE_FILTERS: return len(obj.read_raw_bytes())
    if not filters: return len(obj.read_raw_bytes())
    cap = min(MAX_STREAM_BYTES, budget)
    if filters == ['/FlateDecode']:
        try: return _flate_size(obj.read_raw_bytes(), cap)
        except zlib.error: pass                               # qpdf is more tolerant of truncated checksums: try it below
    try: size = len(obj.read_bytes())                         # other filter chains: decoded by qpdf under the memory limit
    except MemoryError: return None
    except Exception as e:
        if 'bad_alloc' in str(e): return None                 # qpdf ran into the memory limit while decoding
        reasons.add('undecodable_stream'); return 0
    return size if size <= cap else None


def inspect(data: bytes) -> list[str]:
    if len(data) == 0: return ['empty']
    if len(data) > MAX_BYTES: return ['too_large']
    if not data.startswith(b'%PDF-'): return ['not_pdf']      # the first bytes decide; name, extension and declared type are ignored
    try: pdf = pikepdf.open(io.BytesIO(data), attempt_recovery=False)    # a damaged file is refused, never repaired
    except pikepdf.PasswordError: return ['encrypted']
    except MemoryError: return ['excessive_decompression']
    except Exception as e: return ['excessive_decompression' if 'bad_alloc' in str(e) else 'malformed']
    reasons: set[str] = set()
    try:
        if pdf.is_encrypted: reasons.add('encrypted')
        if len(pdf.objects) > MAX_OBJECTS: return ['too_many_objects']
        pages = len(pdf.pages)
        if pages == 0: reasons.add('no_pages')
        if pages > MAX_PAGES: reasons.add('too_many_pages')
        root = pdf.Root
        form = root.get('/AcroForm')
        if isinstance(form, pikepdf.Dictionary):
            if '/XFA' in form: reasons.add('xfa_form')
            fields = form.get('/Fields')
            if isinstance(fields, pikepdf.Array) and len(fields) > 0: reasons.add('interactive_form')
        _walk(pdf.trailer, reasons, 0)
        total = 0
        for obj in pdf.objects:
            if isinstance(obj, pikepdf.Stream):
                size = _stream_size(obj, reasons, MAX_TOTAL_STREAM_BYTES - total)
                if size is None: return sorted(reasons | {'excessive_decompression'})
                total += size
            if isinstance(obj, CONTAINERS): _walk(obj, reasons, 0)
        if pdf.check_pdf_syntax(): reasons.add('structure_errors')      # qpdf's complete syntax check, every stream decoded
    except MemoryError: reasons.add('excessive_decompression')
    except RecursionError: reasons.add('excessive_nesting')
    except Exception: reasons.add('malformed')
    finally: pdf.close()
    return sorted(reasons)


def main() -> int:
    resource.setrlimit(resource.RLIMIT_AS, (MEMORY_LIMIT_BYTES, MEMORY_LIMIT_BYTES))
    resource.setrlimit(resource.RLIMIT_CPU, (CPU_LIMIT_SECONDS, CPU_LIMIT_SECONDS))     # exceeded: the kernel kills this process
    resource.setrlimit(resource.RLIMIT_FSIZE, (0, 0))                                  # writes no file
    resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
    try: reasons = inspect(sys.stdin.buffer.read(MAX_BYTES + 1))
    except MemoryError: reasons = ['excessive_decompression']
    sys.stdout.write(json.dumps({'result': 'rejected' if reasons else 'passed', 'reasons': reasons}) + '\n')
    return 0


if __name__ == '__main__': sys.exit(main())
