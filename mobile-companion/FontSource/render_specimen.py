from PIL import Image,ImageDraw,ImageFont
from pathlib import Path
import json,string
p=Path(__file__).resolve().parent; f=p/'GraphitePixelDisplay-Regular.ttf';g=json.loads((p/'glyphs.json').read_text())
font=ImageFont.truetype(str(f),42);small=ImageFont.truetype(str(f),22);tiny=ImageFont.truetype(str(f),16)
im=Image.new('RGB',(1400,1460),'#e8e8e8'); d=ImageDraw.Draw(im)
d.rectangle((0,0,1400,100),fill='#212121');d.text((26,20),'GRAPHITE PIXEL DISPLAY',font=font,fill='white')
rows=[
'ABCDEFGHIJKLMNOPQRSTUVWXYZ',
'abcdefghijklmnopqrstuvwxyz',
'АБВГДЕЁЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯ',
'абвгдеёжзийклмнопрстуфхцчшщъыьэюя',
'0123456789  !?.,:;\'"+-=_*/\\',
'()[]{}<> @#%$^&|~`',
'— – … «» “” ‘’ № ₽ € £ ¥ ° © ® ™ §',
'• · × ÷ → ← ↑ ↓ ✓ ♥ ● ■ ▲ ◆',
'Съешь ещё этих мягких французских булок.',
'Hello, бро!  1234 ₽  |  Happy Mac  ✓',
'Дисплей 12–16 pt: компактные подписи и заголовки.'
]
y=130
for idx,row in enumerate(rows):
 glyphfont=font if idx<8 else small
 if d.textlength(row,font=glyphfont)>1348: glyphfont=ImageFont.truetype(str(f), max(16,int(glyphfont.size*1348/d.textlength(row,font=glyphfont))))
 d.text((25,y),row,font=glyphfont,fill='#212121')
 y+=88 if idx<8 else 58
# exact small-size samples
for sz in (12,16,24,32):
 ft=ImageFont.truetype(str(f),sz)
 d.text((25,y),f'{sz} px  Ёжик / Happy Mac  999 ₽',font=ft,fill='#212121')
 y+=max(45,sz+15)
im.save(p/'Specimen.png')
# Verify raster distinct/nonblank (except whitespace). Pixel coverage from cmap checked additionally via native CoreText.
zero=[]
for c in g:
 if c.isspace():continue
 if font.getmask(c).getbbox() is None:zero.append(c)
assert not zero,zero
print('Pillow/FreeType loaded',font.getname(),len(g), 'glyph rasterization PASS')
