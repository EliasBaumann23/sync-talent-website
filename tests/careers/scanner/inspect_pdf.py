"""PROTOTYPE of the strict PDF inspection (feasibility only, not the production service).
Parses the file with qpdf (through pikepdf), never renders or executes it, and walks every object, including objects
stored inside compressed object streams. Rejects active or hidden content; anything it cannot fully parse is rejected.
Usage: inspect_pdf.py FILE...   -> one JSON line per file."""
import json, resource, sys, time
import pikepdf

MAX_OBJECTS, MAX_PAGES, MAX_STREAM_BYTES, MAX_TOTAL_STREAM_BYTES = 50_000, 200, 64 * 1024 * 1024, 256 * 1024 * 1024
FORBIDDEN_KEYS = {'/JS': 'javascript', '/JavaScript': 'javascript', '/OpenAction': 'automatic_action', '/AA': 'automatic_action', '/Launch': 'launch_action',
                  '/EmbeddedFiles': 'embedded_file', '/EmbeddedFile': 'embedded_file', '/EF': 'embedded_file', '/RichMedia': 'rich_media', '/XFA': 'xfa_form', '/Encrypt': 'encrypted',
                  '/GoToR': 'remote_action', '/GoToE': 'embedded_goto', '/ImportData': 'import_action', '/SubmitForm': 'submit_action'}
FORBIDDEN_NAMES = {'/JavaScript': 'javascript', '/Launch': 'launch_action', '/RichMedia': 'rich_media', '/Movie': 'rich_media', '/Sound': 'rich_media', '/3D': 'rich_media',
                   '/SubmitForm': 'submit_action', '/ImportData': 'import_action', '/GoToR': 'remote_action', '/GoToE': 'embedded_goto', '/Rendition': 'rich_media', '/FileAttachment': 'embedded_file'}

def walk(obj, reasons, depth):
    """Checks a dictionary or stream and every dictionary or array nested directly inside it (indirect objects are visited by the caller)."""
    if depth > 40: reasons.add('excessive_nesting'); return
    if isinstance(obj, (pikepdf.Dictionary, pikepdf.Stream)):
        for key in obj.keys():
            if key in FORBIDDEN_KEYS: reasons.add(FORBIDDEN_KEYS[key])
            val = obj.get(key)
            if key in ('/S', '/Subtype', '/Type') and isinstance(val, pikepdf.Name) and str(val) in FORBIDDEN_NAMES: reasons.add(FORBIDDEN_NAMES[str(val)])
            if isinstance(val, (pikepdf.Dictionary, pikepdf.Array)) and not val.is_indirect: walk(val, reasons, depth + 1)
    elif isinstance(obj, pikepdf.Array):
        for val in obj:
            if isinstance(val, (pikepdf.Dictionary, pikepdf.Array)) and not val.is_indirect: walk(val, reasons, depth + 1)

def inspect(path):
    reasons = set()
    try:
        with open(path, 'rb') as f:
            head = f.read(1024)
        if b'%PDF-' not in head:
            return ['not_pdf']
        pdf = pikepdf.open(path)   # raises on a password; qpdf repairs minor damage and reports it
    except pikepdf.PasswordError:
        return ['encrypted']
    except Exception:
        return ['malformed']
    try:
        if pdf.is_encrypted: reasons.add('encrypted')
        if len(pdf.objects) > MAX_OBJECTS: return ['too_many_objects']
        if len(pdf.pages) == 0: reasons.add('no_pages')
        if len(pdf.pages) > MAX_PAGES: reasons.add('too_many_pages')
        if '/AcroForm' in pdf.Root:
            form = pdf.Root.AcroForm
            if '/XFA' in form: reasons.add('xfa_form')
            if len(form.get('/Fields', [])) > 0: reasons.add('interactive_form')
        total = 0
        for obj in pdf.objects:
            if isinstance(obj, pikepdf.Stream):
                declared = int(obj.get('/Length', 0))
                try:
                    size = len(obj.read_bytes())   # decoded size: guards against decompression bombs
                except Exception:
                    # image codecs qpdf does not decode (JPEG, JPEG 2000, fax) are normal in scanned CVs; anything else is suspicious
                    filters = obj.get('/Filter'); names = [str(filters)] if isinstance(filters, pikepdf.Name) else [str(x) for x in (filters or [])]
                    if not names or not set(names) & {'/DCTDecode', '/JPXDecode', '/CCITTFaxDecode', '/JBIG2Decode'}: reasons.add('undecodable_stream')
                    size = declared
                total += size
                if size > MAX_STREAM_BYTES or total > MAX_TOTAL_STREAM_BYTES: return sorted(reasons | {'excessive_decompression'})
            walk(obj, reasons, 0)
        if pdf.check_pdf_syntax(): reasons.add('structure_errors')   # qpdf's own full syntax check
    except Exception:
        reasons.add('malformed')
    finally:
        pdf.close()
    return sorted(reasons)

if __name__ == '__main__':
    for p in sys.argv[1:]:
        t = time.perf_counter(); r = inspect(p)
        print(json.dumps({'file': p.split('/')[-1], 'result': 'rejected' if r else 'passed', 'reasons': r, 'seconds': round(time.perf_counter() - t, 3),
                          'peak_rss_mb': round(resource.getrusage(resource.RUSAGE_SELF).ru_maxrss / 1024)}))
