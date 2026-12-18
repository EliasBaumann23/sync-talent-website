"""Creates FICTIONAL sample PDFs for the feasibility benchmark in the folder given as the first argument."""
import os, sys, zlib
import pikepdf
from pikepdf import Dictionary, Name, Array, Stream, String
out = sys.argv[1]; os.makedirs(out, exist_ok=True)

def base(pages=2, text='Fictional CV - Ana Ficticia - Plant Manager'):
    pdf = pikepdf.new()
    font = pdf.make_indirect(Dictionary(Type=Name.Font, Subtype=Name.Type1, BaseFont=Name.Helvetica))
    for i in range(pages):
        content = Stream(pdf, f'BT /F1 12 Tf 72 720 Td ({text} page {i + 1}) Tj ET'.encode())
        pdf.pages.append(pikepdf.Page(pdf.make_indirect(Dictionary(Type=Name.Page, MediaBox=Array([0, 0, 612, 792]), Contents=content, Resources=Dictionary(Font=Dictionary(F1=font))))))
    return pdf
def save(pdf, name, **kw): pdf.save(os.path.join(out, name), **kw); pdf.close()

save(base(), 'ok-simple.pdf')
save(base(), 'ok-object-streams.pdf', object_stream_mode=pikepdf.ObjectStreamMode.generate)   # as Word / Google Docs exports
p = base(); p.Root.OpenAction = p.make_indirect(Dictionary(S=Name.JavaScript, JS=String('app.alert(1)'))); save(p, 'bad-javascript-openaction.pdf')
p = base(); p.Root.Names = Dictionary(JavaScript=Dictionary(Names=Array([String('x'), p.make_indirect(Dictionary(S=Name.JavaScript, JS=String('app.alert(1)')))])))
save(p, 'bad-javascript-compressed.pdf', object_stream_mode=pikepdf.ObjectStreamMode.generate)   # the script sits inside a compressed object stream
p = base(); p.pages[0].AA = Dictionary(O=Dictionary(S=Name.Launch, F=String('cmd.exe'))); save(p, 'bad-launch-action.pdf')
p = base(); p.attachments['payload.exe'] = b'MZ fictional attachment'; save(p, 'bad-embedded-file.pdf')
p = base(); p.Root.AcroForm = Dictionary(Fields=Array([p.make_indirect(Dictionary(FT=Name.Tx, T=String('name')))]), XFA=String('<xdp/>')); save(p, 'bad-xfa-form.pdf')
p = base(); p.pages[0].Annots = Array([p.make_indirect(Dictionary(Type=Name.Annot, Subtype=Name.RichMedia, Rect=Array([0, 0, 10, 10])))]); save(p, 'bad-rich-media.pdf')
save(base(), 'bad-encrypted.pdf', encryption=pikepdf.Encryption(owner='o', user='secret', R=6))
p = base(); p.pages[0].Contents = Stream(p, b'\x00' * (80 * 1024 * 1024)); save(p, 'bad-decompression-bomb.pdf')   # about 80 KB on disk, 80 MB decoded
open(os.path.join(out, 'bad-not-a-pdf.pdf'), 'wb').write(b'MZ\x90\x00 fictional executable header')
raw = open(os.path.join(out, 'ok-simple.pdf'), 'rb').read(); open(os.path.join(out, 'bad-truncated.pdf'), 'wb').write(raw[: len(raw) // 2])
# realistic sizes: 300 KB (typical CV) and 10 MB (limit) with incompressible image data
for name, size in (('ok-typical-300kb.pdf', 300_000), ('ok-limit-10mb.pdf', 10_300_000)):
    p = base(3); img = Stream(p, os.urandom(size)); img.Type = Name.XObject; img.Subtype = Name.Image; img.Width = 1000; img.Height = size // 3000; img.ColorSpace = Name.DeviceRGB; img.BitsPerComponent = 8
    p.pages[0].Resources.XObject = Dictionary(Im1=p.make_indirect(img)); save(p, name)
# the industry-standard harmless antivirus test string, attached to a PDF (proves the malware engine is working)
p = base(); p.attachments['eicar.com'] = b'X5O!P%@AP[4\\PZX54(P^)7CC)7}$' + b'EICAR-STANDARD-ANTIVIRUS-TEST-FILE!$H+H*'; save(p, 'eicar-attached.pdf')
open(os.path.join(out, 'eicar.com.txt'), 'wb').write(b'X5O!P%@AP[4\\PZX54(P^)7CC)7}$' + b'EICAR-STANDARD-ANTIVIRUS-TEST-FILE!$H+H*')
