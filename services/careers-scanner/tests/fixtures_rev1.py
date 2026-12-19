"""FICTIONAL regression documents for the Stage 4.2B review corrections (ATLAS-SCN-02). Nothing here is a real CV.

    build(OUT_DIR)  writes OUT_DIR/bad (file name starts with the expected reason code) and OUT_DIR/allowed.

Used by make_corpus.py (full corpus) and by run_revision_tests.py (focused run). Needs pikepdf and pillow only."""
import base64, io, os, zlib
import pikepdf
from pikepdf import Array, Dictionary, Name, Stream, String
from PIL import Image

RAW = dict(compress_streams=False, stream_decode_level=pikepdf.StreamDecodeLevel.none)   # keep every stream exactly as written


def _pdf(pages=2):
    pdf = pikepdf.new(); font = pdf.make_indirect(Dictionary(Type=Name.Font, Subtype=Name.Type1, BaseFont=Name.Helvetica))
    for i in range(pages):
        content = Stream(pdf, f'BT /F1 12 Tf 72 720 Td (Fictional CV - Ana Ficticia - page {i + 1}) Tj ET'.encode())
        pdf.pages.append(pikepdf.Page(pdf.make_indirect(Dictionary(Type=Name.Page, MediaBox=Array([0, 0, 612, 792]), Contents=content, Resources=Dictionary(Font=Dictionary(F1=font))))))
    return pdf


def _jpeg(w=200, h=260):
    b = io.BytesIO(); Image.new('RGB', (w, h), (200, 210, 220)).save(b, 'JPEG', quality=80); return b.getvalue()


def _forged_jpeg(w, h, comps=3):
    """A JPEG frame header that claims w x h pixels, followed by no image data: small file, huge declared image."""
    frame = bytes([8]) + h.to_bytes(2, 'big') + w.to_bytes(2, 'big') + bytes([comps]) + b''.join(bytes([i + 1, 0x11, 0]) for i in range(comps))
    return b'\xff\xd8\xff\xc0' + (len(frame) + 2).to_bytes(2, 'big') + frame + b'\xff\xd9'


def _image(pdf, data, filters, w=200, h=260, page=0, name='/Im1', **extra):
    s = Stream(pdf, data); s.Type = Name.XObject; s.Subtype = Name.Image; s.Width = w; s.Height = h; s.ColorSpace = Name.DeviceRGB; s.BitsPerComponent = 8
    s.Filter = Name(filters[0]) if len(filters) == 1 else Array([Name(f) for f in filters])
    for k, v in extra.items(): s[f'/{k}'] = v
    res = pdf.pages[page].Resources
    if '/XObject' not in res: res.XObject = Dictionary()
    res.XObject[name] = pdf.make_indirect(s)


def _runlength(data):
    return b''.join(bytes([len(data[i:i + 128]) - 1]) + data[i:i + 128] for i in range(0, len(data), 128)) + b'\x80'


def build(out):
    for d in ('bad', 'allowed'): os.makedirs(os.path.join(out, d), exist_ok=True)
    def save(p, d, name): p.save(os.path.join(out, d, name), **RAW); p.close()
    link = lambda p, action: p.make_indirect(Dictionary(Type=Name.Annot, Subtype=Name.Link, Rect=Array([72, 600, 200, 620]), A=action))
    goto = lambda p, n=1, **kw: Dictionary(S=Name.GoTo, D=Array([p.pages[n].obj, Name.Fit]), **kw)
    web = lambda p: Dictionary(S=Name.URI, URI=String('https://example.invalid/profile'))
    jpg = _jpeg()

    # ---- actions: what opens by itself, and what the reader has to click
    p = _pdf(); p.Root.OpenAction = web(p); save(p, 'bad', 'automatic_action--web-address-opened-on-open.pdf')
    p = _pdf(); p.Root.OpenAction = goto(p, Next=p.make_indirect(web(p))); save(p, 'bad', 'automatic_action--web-address-chained-after-open-destination.pdf')
    p = _pdf(); p.Root.OpenAction = p.make_indirect(goto(p, Next=Array([goto(p, 0), p.make_indirect(Dictionary(S=Name.Launch, F=String('cmd.exe')))]))); save(p, 'bad', 'launch_action--program-chained-after-open-destination.pdf')
    p = _pdf(); p.Root.URI = Dictionary(Base=String('file:///C:/Users/')); p.pages[0].Annots = Array([link(p, Dictionary(S=Name.URI, URI=String('Documents/x.exe')))]); save(p, 'bad', 'unsafe_link--relative-link-with-file-base.pdf')
    p = _pdf(); p.pages[0].Annots = Array([p.make_indirect(Dictionary(Type=Name.Annot, Subtype=Name.Link, Rect=Array([0, 0, 9, 9]), PA=Dictionary(S=Name.Launch, F=String('cmd.exe'))))]); save(p, 'bad', 'launch_action--in-link-path-action.pdf')
    p = _pdf(); p.Root.OpenAction = goto(p, Next=goto(p, 0)); save(p, 'allowed', 'open-destination-then-destination.pdf')
    p = _pdf(); p.pages[0].Annots = Array([link(p, web(p)), link(p, goto(p))])
    item = p.make_indirect(Dictionary(Title=String('Profile'), A=web(p))); p.Root.Outlines = p.make_indirect(Dictionary(Type=Name.Outlines, First=item, Last=item, Count=1)); item.Parent = p.Root.Outlines
    save(p, 'allowed', 'clicked-web-links-and-bookmark.pdf')
    p = _pdf(); p.Root.URI = Dictionary(Base=String('https://example.invalid/')); p.pages[0].Annots = Array([link(p, Dictionary(S=Name.URI, URI=String('cv/ana')))]); save(p, 'allowed', 'relative-link-with-web-base.pdf')

    # ---- images: the decoded size counts, whatever the filter chain
    for name, filters, data in (('jpeg-plain', ['/DCTDecode'], jpg), ('jpeg-after-flate', ['/FlateDecode', '/DCTDecode'], zlib.compress(jpg)),
                                ('jpeg-after-ascii85', ['/ASCII85Decode', '/DCTDecode'], base64.a85encode(jpg) + b'~>'), ('jpeg-after-asciihex', ['/ASCIIHexDecode', '/DCTDecode'], jpg.hex().encode() + b'>'),
                                ('jpeg-after-runlength', ['/RunLengthDecode', '/DCTDecode'], _runlength(jpg))):
        p = _pdf(); _image(p, data, filters); save(p, 'allowed', f'{name}.pdf')
    scan = _jpeg(2480, 3508)                                                               # a real JPEG the size of an A4 page scanned at 300 dpi
    p = _pdf(6)
    for i in range(6): _image(p, scan, ['/DCTDecode'], 2480, 3508, page=i)
    save(p, 'allowed', 'six-colour-pages-at-300dpi.pdf')                      # 6 x 26 MB decoded = 157 MB: inside the 192 MB total
    p = _pdf(); _image(p, b'\x00' * 400, ['/CCITTFaxDecode'], 1654, 2339, DecodeParms=Dictionary(K=-1, Columns=1654, Rows=2339)); save(p, 'allowed', 'fax-page-ordinary-size.pdf')
    jp2 = b'\x00\x00\x00\x0cjP  \r\n\x87\n' + b'\x00\x00\x00\x16ihdr' + (260).to_bytes(4, 'big') + (200).to_bytes(4, 'big') + (3).to_bytes(2, 'big') + bytes([7, 7, 0, 0])
    p = _pdf(); _image(p, jp2, ['/JPXDecode']); save(p, 'allowed', 'jpeg2000-header-ordinary-size.pdf')

    p = _pdf(8)
    for i in range(8): _image(p, scan, ['/DCTDecode'], 2480, 3508, page=i)
    save(p, 'bad', 'excessive_decompression--eight-colour-pages-at-300dpi-exceed-total.pdf')   # 209 MB decoded
    p = _pdf(); _image(p, _forged_jpeg(60000, 60000), ['/DCTDecode']); save(p, 'bad', 'excessive_decompression--jpeg-header-claims-60000-pixels-a-side.pdf')
    p = _pdf(); _image(p, _forged_jpeg(20000, 20000), ['/DCTDecode']); save(p, 'bad', 'excessive_decompression--jpeg-header-claims-1200mb.pdf')
    p = _pdf(); _image(p, jpg, ['/DCTDecode'], 25000, 25000); save(p, 'bad', 'excessive_decompression--dictionary-claims-far-more-than-the-jpeg.pdf')
    p = _pdf(); _image(p, zlib.compress(b'\x00' * (200 * 1024 * 1024), 9), ['/FlateDecode', '/DCTDecode']); save(p, 'bad', 'excessive_decompression--200mb-flate-layer-in-front-of-jpeg.pdf')
    p = _pdf(); _image(p, bytes([129, 0]) * 600_000 + b'\x80', ['/RunLengthDecode', '/DCTDecode']); save(p, 'bad', 'excessive_decompression--runlength-layer-in-front-of-jpeg.pdf')
    p = _pdf(); _image(p, zlib.compress(zlib.compress(b'\x00' * (300 * 1024 * 1024), 9)), ['/FlateDecode', '/FlateDecode', '/DCTDecode']); save(p, 'bad', 'excessive_decompression--two-flate-layers-in-front-of-jpeg.pdf')
    p = _pdf(); _image(p, b'\x00' * 100, ['/CCITTFaxDecode'], 30000, 30000); save(p, 'bad', 'excessive_decompression--fax-image-112mb.pdf')
    p = _pdf(); _image(p, jp2[:26] + (50000).to_bytes(4, 'big') + (50000).to_bytes(4, 'big') + jp2[34:], ['/JPXDecode']); save(p, 'bad', 'excessive_decompression--jpeg2000-header-claims-50000-pixels-a-side.pdf')
    p = _pdf(); _image(p, b'MZ this is not image data', ['/DCTDecode']); save(p, 'bad', 'undecodable_stream--jpeg-filter-without-jpeg-data.pdf')
    p = _pdf(); _image(p, b'not zlib data', ['/FlateDecode', '/DCTDecode']); save(p, 'bad', 'undecodable_stream--broken-layer-in-front-of-jpeg.pdf')
    p = _pdf(); _image(p, jpg, ['/DCTDecode', '/FlateDecode']); save(p, 'bad', 'unsupported_filter--image-codec-is-not-the-last-filter.pdf')
    p = _pdf(); _image(p, jpg, ['/LZWDecode', '/DCTDecode']); save(p, 'bad', 'unsupported_filter--lzw-in-front-of-jpeg.pdf')
    p = _pdf(); _image(p, jpg, ['/DCTDecode', '/DCTDecode']); save(p, 'bad', 'unsupported_filter--two-image-codecs.pdf')
