"""Strict PDF inspection (policy in PDF_POLICY.md). Parses with qpdf through pikepdf; never renders, executes, repairs
or rewrites the document. Runs as a short-lived child process with hard memory and processor limits:

    python -m app.policy < document.pdf   ->  one JSON line {"result": "passed" | "rejected", "reasons": [...]}

Exit status 0 = verdict printed. Any other exit (crash, kill) is reported by the caller as an inspection ERROR, never
as a pass. Nothing about the document is printed except the reason codes below."""
import base64, io, json, resource, sys, zlib
import pikepdf

POLICY_VERSION = '1.1.0'   # the backend accepts answers of exactly this version (EXPECTED_POLICY_VERSION in scanner.ts)
MAX_BYTES = 10_485_760
MAX_OBJECTS, MAX_PAGES, MAX_DEPTH = 50_000, 200, 40
MAX_STREAM_BYTES, MAX_TOTAL_STREAM_BYTES = 64 * 1024 * 1024, 192 * 1024 * 1024   # decoded sizes, counted while streaming
MEMORY_LIMIT_BYTES, CPU_LIMIT_SECONDS = 768 * 1024 * 1024, 10
MAX_IMAGE_SIDE = 30_000                                     # pixels, each side, as stated by the image data itself or its dictionary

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
IMAGE_FILTERS = {'/DCTDecode', '/JPXDecode', '/CCITTFaxDecode', '/JBIG2Decode'}   # image codecs: pixels are never decoded here; their decoded SIZE is counted
KNOWN_FILTERS = IMAGE_FILTERS | {'/FlateDecode', '/LZWDecode', '/ASCII85Decode', '/ASCIIHexDecode', '/RunLengthDecode'}
CONTAINERS = (pikepdf.Dictionary, pikepdf.Array, pikepdf.Stream)


def _names(v):
    if isinstance(v, pikepdf.Name): return [str(v)]
    if isinstance(v, pikepdf.Array): return [str(x) for x in v]
    return []


def _action(a, reasons, hops=0, automatic=False):
    """An action reached through /A, /PA, /OpenAction or /Next: only GoTo and URI, also along the whole /Next chain.
    automatic=True (the document's open action and everything chained to it): only GoTo. A link that the reader must
    click may lead to a web address; nothing may open one, or anything else outside the document, by itself."""
    if hops > 20: reasons.add('prohibited_action'); return
    if isinstance(a, pikepdf.Array):
        for x in a:
            if isinstance(x, pikepdf.Dictionary): _action(x, reasons, hops + 1, automatic)
        return
    if not isinstance(a, pikepdf.Dictionary) or '/S' not in a: return      # a destination, or a structure attribute object
    kind = str(a.get('/S'))
    if kind not in ALLOWED_ACTIONS: reasons.add(FORBIDDEN_NAMES.get(kind, 'prohibited_action'))
    elif automatic and kind != '/GoTo': reasons.add('automatic_action')
    if kind == '/URI':
        uri = a.get('/URI')
        text = (bytes(uri).decode('latin-1') if isinstance(uri, pikepdf.String) else '').strip().lower()
        head = text.split('/', 1)[0]
        if not text or (':' in head and not text.startswith(ALLOWED_URI_SCHEMES)): reasons.add('unsafe_link')
    if '/Next' in a: _action(a.get('/Next'), reasons, hops + 1, automatic)


def _walk(obj, reasons, depth):
    """One object and everything stored directly inside it. Indirect children are visited by the main loop."""
    if depth > MAX_DEPTH: reasons.add('excessive_nesting'); return
    if isinstance(obj, (pikepdf.Dictionary, pikepdf.Stream)):
        for key in obj.keys():
            if key in FORBIDDEN_KEYS: reasons.add(FORBIDDEN_KEYS[key])
            val = obj.get(key)
            if key in ('/S', '/Subtype', '/Type') and isinstance(val, pikepdf.Name) and str(val) in FORBIDDEN_NAMES: reasons.add(FORBIDDEN_NAMES[str(val)])
            if key in ('/A', '/PA', '/Next'): _action(val, reasons)
            elif key == '/OpenAction' and isinstance(val, pikepdf.Dictionary): _action(val, reasons, automatic=True)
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


def _decode_bounded(name, data, cap):
    """One general-purpose filter, decoded here with a hard output limit. None = over the limit. Raises when undecodable."""
    if name == '/FlateDecode':
        d = zlib.decompressobj(); out = bytearray(); buf = data
        while buf:
            part = d.decompress(buf, 1 << 20); out += part
            if len(out) > cap: return None
            buf = d.unconsumed_tail
            if not part and not buf: break
        return bytes(out)
    if name == '/ASCIIHexDecode':
        text = bytes(c for c in data.split(b'>', 1)[0] if c not in b' \t\r\n\x0c\x00')
        return bytes.fromhex((text + (b'0' if len(text) % 2 else b'')).decode('ascii'))
    if name == '/ASCII85Decode':
        out = base64.a85decode(data.split(b'~>', 1)[0], ignorechars=b' \t\r\n\x0c\x00')
        return out if len(out) <= cap else None
    if name == '/RunLengthDecode':
        out = bytearray(); i = 0; n = len(data)
        while i < n:
            length = data[i]; i += 1
            if length == 128: break
            if length < 128: out += data[i:i + length + 1]; i += length + 1
            else:
                if i >= n: break
                out += data[i:i + 1] * (257 - length); i += 1
            if len(out) > cap: return None
        return bytes(out)
    raise ValueError(name)


def _jpeg_frame(d):
    """(width, height, components, bits) from the frame header of JPEG data, read without decoding. None = no frame header."""
    if d[:2] != b'\xff\xd8': return None
    i = 2; n = len(d)
    while i + 4 <= n:
        if d[i] != 0xFF: return None
        m = d[i + 1]
        if m == 0xFF: i += 1; continue
        if m in (0x01, 0xD8) or 0xD0 <= m <= 0xD7: i += 2; continue
        if m in (0xD9, 0xDA): return None                      # image data before any frame header
        size = int.from_bytes(d[i + 2:i + 4], 'big')
        if size < 2: return None
        if 0xC0 <= m <= 0xCF and m not in (0xC4, 0xC8, 0xCC):
            if i + 10 > n: return None
            return int.from_bytes(d[i + 7:i + 9], 'big'), int.from_bytes(d[i + 5:i + 7], 'big'), d[i + 9], d[i + 4]
        i += 2 + size
    return None


def _jpx_frame(d):
    """(width, height, components, bits) from a JPEG 2000 file's image header box or a raw codestream's size marker."""
    k = d.find(b'ihdr', 0, 4096)
    if k >= 0 and k + 15 <= len(d):
        return int.from_bytes(d[k + 8:k + 12], 'big'), int.from_bytes(d[k + 4:k + 8], 'big'), int.from_bytes(d[k + 12:k + 14], 'big'), (d[k + 14] & 0x7F) + 1
    if d[:4] == b'\xff\x4f\xff\x51' and len(d) >= 43:
        x, y, xo, yo = (int.from_bytes(d[o:o + 4], 'big') for o in (8, 12, 16, 20))
        return x - xo, y - yo, int.from_bytes(d[40:42], 'big'), (d[42] & 0x7F) + 1
    return None


def _int(obj, key):
    try: return int(obj.get(key))
    except Exception: return None


def _image_size(codec, data, obj):
    """Bytes the image occupies once decoded, from the image data's own header and the image dictionary (the larger of
    the two wins). None = cannot be determined. -1 = a side is longer than MAX_IMAGE_SIDE."""
    w, h = _int(obj, '/Width') or 0, _int(obj, '/Height') or 0
    comps, bits = 4, _int(obj, '/BitsPerComponent') or 8      # without a header: assume the largest ordinary pixel
    frame = _jpeg_frame(data) if codec == '/DCTDecode' else _jpx_frame(data) if codec == '/JPXDecode' else None
    if codec == '/DCTDecode' and frame is None: return None  # not JPEG data at all
    if frame: w, h, comps, bits = max(w, frame[0]), max(h, frame[1]), frame[2], frame[3]
    if codec in ('/CCITTFaxDecode', '/JBIG2Decode'):
        comps, bits = 1, 1
        parms = obj.get('/DecodeParms')
        if isinstance(parms, pikepdf.Array) and len(parms): parms = parms[len(parms) - 1]
        if isinstance(parms, pikepdf.Dictionary): w, h = max(w, _int(parms, '/Columns') or 0), max(h, _int(parms, '/Rows') or 0)
    if w <= 0 or h <= 0 or comps <= 0 or not 1 <= bits <= 16: return None
    if w > MAX_IMAGE_SIDE or h > MAX_IMAGE_SIDE: return -1
    return ((w * comps * bits + 7) // 8) * h


def _stream_size(obj, reasons, budget):
    """Decoded size of one stream, bounded. Returns None when the limits are exceeded.
    The same accounting for every stream: what counts is the size after ALL its filters. Image codecs are not run;
    for them the decoded size is calculated from the image's own header, after any general filter in front has been
    decoded here under the same limit."""
    if '/F' in obj: reasons.add('external_stream')            # stream data kept in another file
    filters = _names(obj.get('/Filter'))
    if any(f not in KNOWN_FILTERS for f in filters): reasons.add('unsupported_filter'); return 0
    cap = min(MAX_STREAM_BYTES, budget)
    codecs = [f for f in filters if f in IMAGE_FILTERS]
    if codecs:
        # One image codec, and it must be the last filter. LZW in front of an image codec is not supported.
        if len(codecs) > 1 or filters[-1] not in IMAGE_FILTERS or '/LZWDecode' in filters: reasons.add('unsupported_filter'); return 0
        data = obj.read_raw_bytes()
        for f in filters[:-1]:
            try: data = _decode_bounded(f, data, cap)
            except MemoryError: return None
            except Exception: reasons.add('undecodable_stream'); return 0
            if data is None: return None
        pixels = _image_size(filters[-1], data, obj)
        if pixels is None: reasons.add('undecodable_stream'); return 0
        size = max(len(data), pixels)
        return size if pixels >= 0 and size <= cap else None
    if not filters: size = len(obj.read_raw_bytes()); return size if size <= cap else None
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
        base = root.get('/URI')                                 # a base address would turn every relative link into something else
        if isinstance(base, pikepdf.Dictionary) and '/Base' in base:
            b = base.get('/Base'); text = (bytes(b).decode('latin-1') if isinstance(b, pikepdf.String) else '').strip().lower()
            if not text.startswith(('http://', 'https://')): reasons.add('unsafe_link')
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
