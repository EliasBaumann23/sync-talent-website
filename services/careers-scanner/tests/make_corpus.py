"""Generates FICTIONAL test documents. Nothing here is a real CV, and nothing is live malware.

    python tests/make_corpus.py OUT_DIR

OUT_DIR/ok        ordinary CVs that must pass (about 50, several generators and export variations)
OUT_DIR/bad       documents the PDF policy must reject; the file name starts with the expected reason code
OUT_DIR/allowed   harmless features that must NOT be rejected (regression guard against over-blocking)
OUT_DIR/malware   the industry-standard harmless antivirus test string (EICAR), in several wrappings
Chromium-based exports are added when Playwright is available; otherwise they are skipped and reported."""
import io, os, random, sys, zlib
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pikepdf
from pikepdf import Array, Dictionary, Name, Stream, String
from PIL import Image, ImageDraw
from reportlab.lib.pagesizes import A4, letter
from reportlab.lib.styles import getSampleStyleSheet
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.pdfgen import canvas
from reportlab.platypus import Paragraph, SimpleDocTemplate, Spacer, Table, Image as RLImage
import reportlab

out = sys.argv[1]; rnd = random.Random(42)
for d in ('ok', 'bad', 'allowed', 'malware'): os.makedirs(os.path.join(out, d), exist_ok=True)
P = lambda d, n: os.path.join(out, d, n)
VERA = os.path.join(os.path.dirname(reportlab.__file__), 'fonts', 'Vera.ttf')
PEOPLE = [('Ana Ficticia Robles', 'Plant Manager', 'Puebla, México'), ('José Inventado Núñez', 'Director de Operaciones', 'Querétaro, México'),
          ('Lucía Ejemplo Peña', 'Supply Chain Lead', 'Monterrey, México'), ('Hans Beispiel Müller', 'Quality Director', 'Saltillo, México')]
LOREM = ('Led a fictional plant of 800 people through a lean transformation; reduced scrap by 18 % and improved OEE from 61 % to 74 %. '
         'Responsible for budget, safety, quality and delivery. Fluent in Spanish and English. ') * 3


def photo(w=600, h=800, mode='RGB', noise=False, text='FICTIONAL'):
    img = Image.new(mode, (w, h), 'white' if mode != 'RGBA' else (255, 255, 255, 0)); d = ImageDraw.Draw(img)
    if noise: img = Image.frombytes(mode, (w, h), rnd.randbytes(w * h * len(mode)))
    else:
        for i in range(0, h, 40): d.line([(40, i), (w - 40, i)], fill='black' if mode in ('L', '1') else (30, 30, 30) if mode == 'RGB' else (30, 30, 30, 255))
        d.text((50, 50), text, fill='black' if mode in ('L', '1') else None)
    return img


def img_bytes(img, fmt, **kw):
    b = io.BytesIO(); img.save(b, fmt, **kw); return b.getvalue()


def rl_canvas(path, who, pages=2, size=A4, compress=1, links=False, ttf=False, image=None, outline=False):
    c = canvas.Canvas(path, pagesize=size, pageCompression=compress); c.setTitle(f'CV {who[0]}'); c.setAuthor(who[0])
    if ttf: pdfmetrics.registerFont(TTFont('Vera', VERA))
    for p in range(pages):
        if outline: c.bookmarkPage(f'p{p}'); c.addOutlineEntry(f'Page {p + 1}', f'p{p}')
        c.setFont('Vera' if ttf else 'Helvetica-Bold', 18); c.drawString(72, size[1] - 72, who[0])
        c.setFont('Vera' if ttf else 'Helvetica', 11); c.drawString(72, size[1] - 92, f'{who[1]} · {who[2]} · page {p + 1}')
        y = size[1] - 130
        for line in range(28): c.drawString(72, y, LOREM[line * 3: line * 3 + 95]); y -= 16
        if links and p == 0:
            c.drawString(72, 60, 'linkedin.com/in/fictional  ·  ana@example.invalid')
            c.linkURL('https://www.linkedin.com/in/fictional', (72, 55, 200, 72)); c.linkURL('mailto:ana@example.invalid', (210, 55, 360, 72))
            if pages > 1: c.linkAbsolute('next', 'p1', (370, 55, 420, 72)) if outline else None
        if image and p == 0: c.drawImage(image, size[0] - 180, size[1] - 200, 108, 144)
        c.showPage()
    c.save()


def rl_platypus(path, who, n=3, image=None):
    st = getSampleStyleSheet(); doc = SimpleDocTemplate(path, pagesize=A4, title=f'CV {who[0]}'); flow = [Paragraph(who[0], st['Title']), Paragraph(f'{who[1]} — {who[2]}', st['Heading3'])]
    if image: flow.append(RLImage(image, 90, 120))
    for i in range(n * 6):
        flow += [Paragraph(f'Fictional Company {i + 1}, 20{10 + i % 12}–20{11 + i % 12}', st['Heading4']), Paragraph(LOREM + ' <a href="https://example.invalid/ref" color="blue">reference</a>', st['BodyText']), Spacer(1, 6)]
    flow.append(Table([['Skill', 'Level'], ['Lean', 'Expert'], ['SAP', 'Advanced'], ['English', 'C1']], style=[('GRID', (0, 0), (-1, -1), 0.5, (0, 0, 0))]))
    doc.build(flow)


def fpdf_cv(path, who, ttf=False, image=None, link=True):
    from fpdf import FPDF
    pdf = FPDF(); pdf.add_page()
    if ttf: pdf.add_font('Vera', '', VERA); pdf.set_font('Vera', size=16)
    else: pdf.set_font('Helvetica', size=16)
    pdf.cell(0, 10, who[0] if ttf else who[0].encode('latin-1', 'replace').decode('latin-1'), new_x='LMARGIN', new_y='NEXT'); pdf.set_font_size(11)
    pdf.multi_cell(0, 6, (LOREM * 4).replace('%', 'percent'))
    if link: pdf.cell(0, 8, 'https://example.invalid/profile', link='https://example.invalid/profile', new_x='LMARGIN', new_y='NEXT')
    if image: pdf.image(image, x=150, y=20, w=40)
    pdf.add_page(); pdf.multi_cell(0, 6, (LOREM * 6).replace('%', 'percent')); pdf.output(path)


def raw_pdf(pages=2, text='Fictional CV - Ana Ficticia - Plant Manager'):
    pdf = pikepdf.new(); font = pdf.make_indirect(Dictionary(Type=Name.Font, Subtype=Name.Type1, BaseFont=Name.Helvetica))
    for i in range(pages):
        content = Stream(pdf, f'BT /F1 12 Tf 72 720 Td ({text} page {i + 1}) Tj ET'.encode())
        pdf.pages.append(pikepdf.Page(pdf.make_indirect(Dictionary(Type=Name.Page, MediaBox=Array([0, 0, 612, 792]), Contents=content, Resources=Dictionary(Font=Dictionary(F1=font))))))
    return pdf


def save(pdf, d, name, **kw): pdf.save(P(d, name), **kw); pdf.close()


def variants(src, stem):
    """Common export variations of the same document, produced by qpdf."""
    for suffix, kw in (('objstm', dict(object_stream_mode=pikepdf.ObjectStreamMode.generate)), ('linearized', dict(linearize=True)),
                       ('v14-plain', dict(object_stream_mode=pikepdf.ObjectStreamMode.disable, force_version='1.4')),
                       ('uncompressed', dict(stream_decode_level=pikepdf.StreamDecodeLevel.generalized, compress_streams=False))):
        with pikepdf.open(src) as p: p.save(P('ok', f'{stem}-{suffix}.pdf'), **kw)


# ---------------------------------------------------------------- ordinary CVs
jpg, png, gray = P('ok', '_photo.jpg'), P('ok', '_photo.png'), P('ok', '_gray.jpg')
photo().save(jpg, 'JPEG', quality=85); photo(mode='RGBA').save(png, 'PNG'); photo(mode='L').save(gray, 'JPEG', quality=80)
rl_canvas(P('ok', 'rl-text-a4.pdf'), PEOPLE[0]); rl_canvas(P('ok', 'rl-text-letter-nocompress.pdf'), PEOPLE[1], size=letter, compress=0)
rl_canvas(P('ok', 'rl-links.pdf'), PEOPLE[2], links=True, outline=True); rl_canvas(P('ok', 'rl-ttf-embedded.pdf'), PEOPLE[1], ttf=True)
rl_canvas(P('ok', 'rl-photo-jpeg.pdf'), PEOPLE[0], image=jpg, links=True); rl_canvas(P('ok', 'rl-photo-png-alpha.pdf'), PEOPLE[3], image=png)
rl_canvas(P('ok', 'rl-long-12-pages.pdf'), PEOPLE[2], pages=12, ttf=True, image=jpg, links=True, outline=True)
rl_platypus(P('ok', 'platypus-table-links.pdf'), PEOPLE[1]); rl_platypus(P('ok', 'platypus-photo.pdf'), PEOPLE[0], image=jpg); rl_platypus(P('ok', 'platypus-long.pdf'), PEOPLE[3], n=8, image=gray)
fpdf_cv(P('ok', 'fpdf-text-link.pdf'), PEOPLE[0]); fpdf_cv(P('ok', 'fpdf-ttf-unicode.pdf'), PEOPLE[1], ttf=True); fpdf_cv(P('ok', 'fpdf-photo.pdf'), PEOPLE[2], image=jpg)
save(raw_pdf(), 'ok', 'raw-minimal.pdf'); save(raw_pdf(40), 'ok', 'raw-40-pages.pdf')
# scanned CVs: every page is one image
import img2pdf
scans = [img_bytes(photo(1240, 1754, 'L', text=f'SCANNED PAGE {i}'), 'JPEG', quality=70) for i in range(3)]
open(P('ok', 'scan-gray-jpeg-3p.pdf'), 'wb').write(img2pdf.convert(scans))
open(P('ok', 'scan-rgb-jpeg-2p.pdf'), 'wb').write(img2pdf.convert([img_bytes(photo(1654, 2339, 'RGB', text='COLOUR SCAN'), 'JPEG', quality=75)] * 2))
open(P('ok', 'scan-png-flate-2p.pdf'), 'wb').write(img2pdf.convert([img_bytes(photo(1240, 1754, 'L', text='PNG SCAN'), 'PNG')] * 2))
open(P('ok', 'scan-bilevel-ccitt.pdf'), 'wb').write(img2pdf.convert([img_bytes(photo(1654, 2339, '1', text='FAX'), 'TIFF', compression='group4')]))
open(P('ok', 'scan-rgb-300dpi-flate.pdf'), 'wb').write(img2pdf.convert([img_bytes(photo(2480, 3508, 'RGB', text='300 DPI'), 'PNG')]))
# near the 10 MB limit: incompressible image data
big = raw_pdf(3); raw = rnd.randbytes(10_380_000); im = Stream(big, raw); im.Type = Name.XObject; im.Subtype = Name.Image; im.Width = 2000; im.Height = len(raw) // 6000; im.ColorSpace = Name.DeviceRGB; im.BitsPerComponent = 8
big.pages[0].Resources.XObject = Dictionary(Im1=big.make_indirect(im)); save(big, 'ok', 'near-limit-10mb.pdf', compress_streams=False)
assert 10_300_000 < os.path.getsize(P('ok', 'near-limit-10mb.pdf')) <= 10_485_760
open(P('ok', 'scan-noise-jpeg-8mb.pdf'), 'wb').write(img2pdf.convert([img_bytes(photo(2480, 3508, 'RGB', noise=True), 'JPEG', quality=92)]))
# Chromium ("Save as PDF" / Google Docs style export)
try:
    from playwright.sync_api import sync_playwright
    html = lambda who, extra='': f'''<html lang="es"><head><meta charset="utf-8"><title>CV {who[0]}</title><style>body{{font-family:Georgia,serif;margin:40px}}h1{{color:#234}}.c{{columns:2}}</style></head>
      <body><h1>{who[0]}</h1><p><b>{who[1]}</b> — {who[2]} — <a href="https://example.invalid/in/x">LinkedIn</a> · <a href="mailto:x@example.invalid">x@example.invalid</a></p>{extra}
      <div class="c">{''.join(f"<h3>Empresa Ficticia {i}</h3><p>{LOREM}</p>" for i in range(9))}</div><table border=1><tr><td>Inglés</td><td>C1</td></tr></table></body></html>'''
    import base64
    data_uri = 'data:image/jpeg;base64,' + base64.b64encode(open(jpg, 'rb').read()).decode()
    with sync_playwright() as pw:
        b = pw.chromium.launch(headless=True); page = b.new_page()
        for name, who, extra, kw in (('chromium-a4.pdf', PEOPLE[1], '', dict(format='A4')), ('chromium-letter-photo.pdf', PEOPLE[0], f'<img src="{data_uri}" width="120">', dict(format='Letter', print_background=True)),
                                     ('chromium-tagged-outline.pdf', PEOPLE[3], '', dict(format='A4', tagged=True, outline=True))):
            page.set_content(html(who, extra)); page.pdf(path=P('ok', name), **kw)
        b.close()
except Exception as e: print('SKIPPED chromium exports:', type(e).__name__, str(e)[:120])
for src in sorted(os.listdir(P('ok', ''))):
    if src.endswith('.pdf') and src.split('-')[0] in ('rl', 'platypus', 'fpdf', 'chromium') and 'long' not in src: variants(P('ok', src), src[:-4])
for f in (jpg, png, gray): os.unlink(f)

# ---------------------------------------------------------------- harmless features that must stay allowed
p = raw_pdf(); p.Root.OpenAction = Array([p.pages[0].obj, Name.XYZ, 0, 792, 0]); save(p, 'allowed', 'openaction-destination-array.pdf')          # LibreOffice writes this
p = raw_pdf(); p.Root.OpenAction = Dictionary(S=Name.GoTo, D=Array([p.pages[1].obj, Name.Fit])); save(p, 'allowed', 'openaction-goto.pdf')
p = raw_pdf(); p.Root.AcroForm = Dictionary(Fields=Array([]), DA=String('/Helv 0 Tf')); save(p, 'allowed', 'empty-acroform.pdf')                      # Word writes this
p = raw_pdf(); p.pages[0].Trans = Dictionary(Type=Name.Trans, S=Name.Dissolve); save(p, 'allowed', 'page-transition.pdf')
p = raw_pdf(); p.pages[0].Annots = Array([p.make_indirect(Dictionary(Type=Name.Annot, Subtype=Name.Highlight, Rect=Array([72, 700, 200, 720]), Contents=String('note'))),
    p.make_indirect(Dictionary(Type=Name.Annot, Subtype=Name.Link, Rect=Array([72, 600, 200, 620]), A=Dictionary(S=Name.URI, URI=String('https://example.invalid/'))))]); save(p, 'allowed', 'comment-and-link.pdf')
p = raw_pdf(); se = p.make_indirect(Dictionary(Type=Name.StructElem, S=Name.P, A=Dictionary(O=Name.Layout, TextAlign=Name.Center)))
p.Root.StructTreeRoot = p.make_indirect(Dictionary(Type=Name.StructTreeRoot, K=Array([se]))); p.Root.MarkInfo = Dictionary(Marked=True); save(p, 'allowed', 'tagged-structure-attributes.pdf')
p = raw_pdf(); p.Root.Metadata = p.make_indirect(Stream(p, b'<?xpacket begin=""?><x:xmpmeta xmlns:x="adobe:ns:meta/"></x:xmpmeta><?xpacket end="w"?>', Type=Name.Metadata, Subtype=Name.XML)); save(p, 'allowed', 'xmp-metadata.pdf')
p = raw_pdf(); p.pages[0].Contents = Stream(p, zlib.compress(b'BT /F1 12 Tf 72 720 Td (flate content) Tj ET')); p.pages[0].Contents.Filter = Name.FlateDecode
save(p, 'allowed', 'flate-content-stream.pdf')

# ---------------------------------------------------------------- documents that must be rejected (name = expected reason)
js = lambda p: p.make_indirect(Dictionary(S=Name.JavaScript, JS=String('app.alert(1)')))
p = raw_pdf(); p.Root.OpenAction = js(p); save(p, 'bad', 'javascript--openaction.pdf')
p = raw_pdf(); p.Root.Names = Dictionary(JavaScript=Dictionary(Names=Array([String('x'), js(p)]))); save(p, 'bad', 'javascript--names-tree-in-object-stream.pdf', object_stream_mode=pikepdf.ObjectStreamMode.generate)
p = raw_pdf(); p.pages[0].Annots = Array([p.make_indirect(Dictionary(Type=Name.Annot, Subtype=Name.Link, Rect=Array([0, 0, 600, 800]), A=js(p)))]); save(p, 'bad', 'javascript--link-annotation.pdf')
p = raw_pdf(); p.pages[0].Annots = Array([p.make_indirect(Dictionary(Type=Name.Annot, Subtype=Name.Link, Rect=Array([0, 0, 600, 800]),
    A=Dictionary(S=Name.URI, URI=String('https://example.invalid/'), Next=p.make_indirect(Dictionary(S=Name.GoTo, D=Array([p.pages[0].obj, Name.Fit]), Next=js(p))))))]); save(p, 'bad', 'javascript--hidden-in-next-chain.pdf')
p = raw_pdf(); p.pages[0].AA = Dictionary(O=Dictionary(S=Name.GoTo, D=Array([p.pages[1].obj, Name.Fit]))); save(p, 'bad', 'automatic_action--page-open.pdf')
p = raw_pdf(); p.Root.OpenAction = Dictionary(S=Name.Launch, F=String('cmd.exe')); save(p, 'bad', 'launch_action--openaction.pdf')
p = raw_pdf(); p.attachments['payload.exe'] = b'MZ fictional attachment'; save(p, 'bad', 'embedded_file--attachment.pdf')
p = raw_pdf(); p.pages[0].Annots = Array([p.make_indirect(Dictionary(Type=Name.Annot, Subtype=Name.FileAttachment, Rect=Array([0, 0, 10, 10]), FS=Dictionary(Type=Name.Filespec, F=String('x.docx'))))]); save(p, 'bad', 'embedded_file--file-attachment-annotation.pdf')
p = raw_pdf(); p.Root.AcroForm = Dictionary(Fields=Array([]), XFA=String('<xdp/>')); save(p, 'bad', 'xfa_form--xfa.pdf')
p = raw_pdf(); w = p.make_indirect(Dictionary(Type=Name.Annot, Subtype=Name.Widget, FT=Name.Tx, T=String('name'), Rect=Array([72, 600, 300, 620]))); p.pages[0].Annots = Array([w]); p.Root.AcroForm = Dictionary(Fields=Array([w])); save(p, 'bad', 'interactive_form--text-field.pdf')
p = raw_pdf(); p.pages[0].Annots = Array([p.make_indirect(Dictionary(Type=Name.Annot, Subtype=Name.Link, Rect=Array([0, 0, 9, 9]), A=Dictionary(S=Name.SubmitForm, F=String('https://example.invalid/collect'))))]); save(p, 'bad', 'form_action--submit.pdf')
p = raw_pdf(); p.pages[0].Annots = Array([p.make_indirect(Dictionary(Type=Name.Annot, Subtype=Name.RichMedia, Rect=Array([0, 0, 10, 10])))]); save(p, 'bad', 'rich_media--richmedia-annotation.pdf')
p = raw_pdf(); p.pages[0].Annots = Array([p.make_indirect(Dictionary(Type=Name.Annot, Subtype=Name.Screen, Rect=Array([0, 0, 10, 10]), A=Dictionary(S=Name.Rendition, OP=0)))]); save(p, 'bad', 'rich_media--screen-rendition.pdf')
p = raw_pdf(); p.pages[0].Annots = Array([p.make_indirect(Dictionary(Type=Name.Annot, Subtype=Name.Link, Rect=Array([0, 0, 9, 9]), A=Dictionary(S=Name.GoToR, F=String('\\\\\\\\host\\\\share\\\\x.pdf'), D=Array([0, Name.Fit]))))]); save(p, 'bad', 'remote_action--gotor-unc-path.pdf')
for scheme, name in (('javascript:alert(1)', 'javascript-uri'), ('file:///C:/Windows/system32/calc.exe', 'file-uri'), ('ms-msdt:/id x', 'custom-scheme')):
    p = raw_pdf(); p.pages[0].Annots = Array([p.make_indirect(Dictionary(Type=Name.Annot, Subtype=Name.Link, Rect=Array([0, 0, 9, 9]), A=Dictionary(S=Name.URI, URI=String(scheme))))]); save(p, 'bad', f'unsafe_link--{name}.pdf')
p = raw_pdf(); p.pages[0].Annots = Array([p.make_indirect(Dictionary(Type=Name.Annot, Subtype=Name.Link, Rect=Array([0, 0, 9, 9]), A=Dictionary(S=Name.Named, N=Name.Print)))]); save(p, 'bad', 'prohibited_action--named.pdf')
p = raw_pdf(); ps = Stream(p, b'%!PS\nshowpage'); ps.Type = Name.XObject; ps.Subtype = Name.PS; p.pages[0].Resources.XObject = Dictionary(P1=p.make_indirect(ps)); save(p, 'bad', 'postscript--xobject.pdf')
p = raw_pdf(); ext = Stream(p, b''); ext.F = String('C:/secret.txt'); p.pages[0].Resources.XObject = Dictionary(E1=p.make_indirect(ext)); save(p, 'bad', 'external_stream--file-backed-stream.pdf')
save(raw_pdf(), 'bad', 'encrypted--user-password.pdf', encryption=pikepdf.Encryption(owner='o', user='secret', R=6))
save(raw_pdf(), 'bad', 'encrypted--owner-only-restrictions.pdf', encryption=pikepdf.Encryption(owner='o', user='', R=4, allow=pikepdf.Permissions(extract=False)))
p = raw_pdf(); p.pages[0].Contents = Stream(p, b'\x00' * (80 * 1024 * 1024)); save(p, 'bad', 'excessive_decompression--80mb-single-stream.pdf')
p = raw_pdf()
for i in range(5): p.pages[0].Resources[f'/X{i}'] = p.make_indirect(Stream(p, b'\x00' * (50 * 1024 * 1024)))
save(p, 'bad', 'excessive_decompression--250mb-in-five-streams.pdf')
p = raw_pdf(); bomb = zlib.compress(zlib.compress(b'\x00' * (1024 * 1024 * 1024), 9), 9); s = Stream(p, bomb); s.Filter = Array([Name.FlateDecode, Name.FlateDecode]); p.pages[0].Resources.Bomb = p.make_indirect(s)
save(p, 'bad', 'excessive_decompression--1gb-nested-flate.pdf', compress_streams=False, stream_decode_level=pikepdf.StreamDecodeLevel.none)
p = raw_pdf(1)
for i in range(60_000): p.make_indirect(Dictionary(N=i))
p.Root.Junk = p.make_indirect(Array(list(p.objects)[-60_000:])); save(p, 'bad', 'too_many_objects--60000.pdf', object_stream_mode=pikepdf.ObjectStreamMode.generate)
save(raw_pdf(250), 'bad', 'too_many_pages--250.pdf')
p = raw_pdf(); deep = Array([]); cur = deep
for i in range(80): nxt = Array([]); cur.append(nxt); cur = nxt
p.Root.Deep = deep; save(p, 'bad', 'excessive_nesting--80-levels.pdf')
p = raw_pdf(); st = Stream(p, b'x'); st.Filter = Name('/FooDecode'); p.pages[0].Resources.C = p.make_indirect(st); save(p, 'bad', 'unsupported_filter--unknown-filter.pdf', compress_streams=False, stream_decode_level=pikepdf.StreamDecodeLevel.none)
good = open(P('ok', 'rl-text-a4.pdf'), 'rb').read()
open(P('bad', 'empty--zero-bytes.pdf'), 'wb').write(b'')
open(P('bad', 'not_pdf--windows-executable-header.pdf'), 'wb').write(b'MZ\x90\x00' + b'\x00' * 200 + b'fictional executable')
open(P('bad', 'not_pdf--html-page.pdf'), 'wb').write(b'<!doctype html><html><body>not a pdf</body></html>')
open(P('bad', 'not_pdf--zip-archive.pdf'), 'wb').write(b'PK\x03\x04' + b'\x00' * 100)
open(P('bad', 'not_pdf--polyglot-pdf-after-other-header.pdf'), 'wb').write(b'MZ\x90\x00' + b' ' * 60 + good)
open(P('bad', 'malformed--truncated-half.pdf'), 'wb').write(good[: len(good) // 2])
open(P('bad', 'malformed--header-only.pdf'), 'wb').write(b'%PDF-1.7\n%%EOF\n')
open(P('bad', 'malformed--random-bytes-after-header.pdf'), 'wb').write(b'%PDF-1.4\n' + rnd.randbytes(5000))
open(P('bad', 'malformed--broken-cross-reference.pdf'), 'wb').write(good.replace(b'startxref', b'startxrfe'))
open(P('bad', 'too_large--10mb-plus-one-byte.pdf'), 'wb').write(good + b'\n%' + b'x' * (10_485_761 - len(good) - 2))
assert os.path.getsize(P('bad', 'too_large--10mb-plus-one-byte.pdf')) == 10_485_761

# ---------------------------------------------------------------- review corrections (policy 1.1.0): actions that open by themselves, image size accounting
import fixtures_rev1; fixtures_rev1.build(out)

# ---------------------------------------------------------------- harmless antivirus test string (EICAR)
EICAR = b'X5O!P%@AP[4\\PZX54(P^)7CC)7}$' + b'EICAR-STANDARD-ANTIVIRUS-TEST-FILE!$H+H*'
open(P('malware', 'eicar-plain.pdf'), 'wb').write(EICAR)                                       # named .pdf, is not a PDF
p = raw_pdf(); p.attachments['eicar.com'] = EICAR; save(p, 'malware', 'eicar-attached-compressed.pdf')
p = raw_pdf(); p.attachments['eicar.com'] = EICAR; save(p, 'malware', 'eicar-attached-uncompressed.pdf', compress_streams=False, stream_decode_level=pikepdf.StreamDecodeLevel.generalized)
p = raw_pdf(); p.pages[0].Resources.E = p.make_indirect(Stream(p, EICAR)); save(p, 'malware', 'eicar-in-plain-stream.pdf', compress_streams=False, stream_decode_level=pikepdf.StreamDecodeLevel.generalized)
print({d: len([f for f in os.listdir(P(d, '')) if not f.startswith('_')]) for d in ('ok', 'bad', 'allowed', 'malware')})
