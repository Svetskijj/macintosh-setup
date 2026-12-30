#!/usr/bin/env python3
"""Macintosh Pixel — original two-color 32px glyph system, exported losslessly.
No external fonts/assets/logos enter icon glyphs. Python + Pillow only.
Source geometry uses one logical 32×32 pixel grid, with 1–2px strokes.
"""
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont
import csv, json, hashlib, math, sys
BASE = Path(__file__).resolve().parent
BG=(33,33,33); FG=(232,232,232)
N=32; OUT=1024
# Letter forms are hand-designed 3x5 bitmaps, not imported typefaces/logos.
FONT={
 '0':('111','101','101','101','111'),'1':('010','110','010','010','111'),
 '2':('111','001','111','100','111'),'3':('111','001','111','001','111'),
 '4':('101','101','111','001','001'),'5':('111','100','111','001','111'),
 '6':('111','100','111','101','111'),'7':('111','001','010','010','010'),
 '8':('111','101','111','101','111'),'9':('111','101','111','001','111'),
 'W':('101','101','101','111','101'),'B':('110','101','110','101','110'),
 'G':('111','100','101','101','111'),'Y':('101','101','010','010','010'),
 'Я':('111','101','111','011','101'),'S':('111','100','111','001','111'),
 'C':('111','100','100','100','111'),'P':('110','101','110','100','100'),
 'A':('010','101','111','101','101'),'M':('101','111','111','101','101'),
}
class C:
 def __init__(self):self.im=Image.new('RGB',(N,N),BG);self.d=ImageDraw.Draw(self.im)
 def R(self,b,fill=True,w=2,ink=FG):self.d.rectangle(b,fill=ink if fill else None,outline=None if fill else ink,width=w)
 def E(self,b,fill=True,w=2,ink=FG):self.d.ellipse(b,fill=ink if fill else None,outline=None if fill else ink,width=w)
 def L(self,p,w=2,ink=FG):self.d.line(p,fill=ink,width=w,joint='curve')
 def P(self,p,fill=True,w=2,ink=FG):
  if fill:self.d.polygon(p,fill=ink)
  else:self.L([*p,p[0]],w,ink)
 def D(self,x,y,size=2,ink=FG):self.R((x,y,x+size-1,y+size-1),ink=ink)
 def T(self,text,x,y,scale=1,ink=FG):
  xx=x
  for ch in text:
   for yy,line in enumerate(FONT[ch]):
    for i,bit in enumerate(line):
     if bit=='1':self.R((xx+i*scale,y+yy*scale,xx+(i+1)*scale-1,y+(yy+1)*scale-1),ink=ink)
   xx+=4*scale
 def circle(self,x,y,r,w=2):self.E((x-r,y-r,x+r,y+r),False,w)
 def window(self,x=5,y=6,x2=26,y2=25):
  self.R((x,y,x2,y2),False);self.L([(x,y+5),(x2,y+5)],1);self.D(x+3,y+2,1);self.D(x+5,y+2,1)
 def bubble(self,x=5,y=7,x2=26,y2=21):
  self.P([(x+2,y),(x2-2,y),(x2,y+2),(x2,y2-2),(x2-2,y2),(x+9,y2),(x+3,y2+4),(x+4,y2),(x+2,y2),(x,y2-2),(x,y+2)],False,2)
 def heart(self,x=4,y=6,scale=1):
  p=[(2,0),(7,0),(11,4),(15,0),(20,0),(22,3),(22,8),(11,19),(0,8),(0,3)];self.P([(x+a*scale,y+b*scale) for a,b in p],True)
 def magnify(self,x=13,y=13,r=6):self.circle(x,y,r,2);self.L([(x+r-1,y+r-1),(x+r+7,y+r+7)],3)
 def bag(self,x=6,y=11,x2=25,y2=26):self.R((x,y,x2,y2),False);self.L([(x+5,y),(x+5,y-3),(x+7,y-5),(x2-7,y-5),(x2-5,y-3),(x2-5,y)],2)
 def phone(self,x=5,y=5,scale=1):
  # stepped, thick handset on a 22px logical box, open toward upper-right
  p=[(1,1),(5,0),(9,6),(9,8),(6,11),(9,15),(13,18),(16,15),(18,15),(22,20),(22,23),(17,25),(11,23),(5,18),(1,12),(0,6)]
  self.P([(x+round(a*scale),y+round(b*scale)) for a,b in p],True)
 def check(self,x=9,y=15,scale=1,ink=FG):self.L([(x,y),(x+4*scale,y+4*scale),(x+11*scale,y-4*scale)],2,ink)
 def computer(self,feet=False,smile=True):
  self.P([(6,5),(21,5),(25,9),(25,24),(21,27),(6,27)],False,2)
  self.L([(21,5),(21,24),(25,24)],1);self.R((9,9,18,18),False,1)
  if smile:self.D(11,11,1);self.D(16,11,1);self.L([(11,15),(12,16),(15,16),(16,15)],1)
  self.R((9,21,11,22));self.R((14,21,18,22));self.L([(6,24),(21,24)],1)
  if feet:self.L([(10,26),(10,28),(7,28)],2);self.L([(17,26),(17,28),(20,28)],2)

def phone(c):c.phone(5,3,.94)
def messages(c):c.bubble();[c.D(x,13,2) for x in (10,15,20)]
def facetime(c):c.R((5,8,19,23),False);c.P([(19,13),(26,8),(26,23),(19,18)],False,2);c.D(9,12,2)
def safari(c):c.circle(15,15,10,2);c.P([(20,8),(17,17),(10,23),(13,14)],True);c.D(15,15,1,BG)
def mail(c):c.R((4,8,27,24),False);c.L([(5,10),(15,18),(26,10)],2);c.L([(5,23),(11,18)],1);c.L([(26,23),(20,18)],1)
def calendar(c):c.R((5,7,26,26),False);c.L([(5,12),(26,12)],2);c.R((10,4,11,9));c.R((20,4,21,9));c.T('31',9,14,2)
def clock(c):c.circle(15,15,11);c.L([(15,8),(15,15),(21,18)],2);c.D(14,14,3);[c.D(x,y,1) for x,y in [(15,6),(25,15),(15,25),(6,15)]]
def photos(c):c.R((5,6,26,25),False);c.E((9,9,13,13));c.P([(7,23),(14,15),(18,20),(21,15),(24,23)],True)
def camera(c):c.P([(5,10),(10,10),(12,7),(19,7),(21,10),(26,10),(26,24),(5,24)],False,2);c.circle(15,17,5,2);c.D(22,12,2)
def settings(c):
 p=[]
 for i in range(32):
  ang=2*math.pi*i/32-math.pi/2;rad=11 if i%4 in (0,1) else 8.5;p.append((round(15.5+rad*math.cos(ang)),round(15.5+rad*math.sin(ang))))
 c.P(p,True);c.E((11,11,20,20),True,ink=BG);c.circle(15,15,3,1)
def app_store(c):c.bag();c.L([(15,14),(15,21)],2);c.L([(11,18),(15,22),(19,18)],2)
def files(c):c.P([(4,8),(13,8),(16,11),(27,11),(27,24),(4,24)],False,2);c.L([(4,14),(27,14)],1)
def contacts(c):c.R((5,5,26,26),False);c.E((9,9,15,15));c.P([(8,22),(8,18),(11,16),(14,16),(17,18),(17,22)]);c.L([(19,11),(23,11)],1);c.L([(19,16),(23,16)],1);c.L([(19,21),(23,21)],1)
def reminders(c):
 for y in (8,15,22):c.R((5,y-2,9,y+2),False,1);c.L([(6,y),(7,y+1),(10,y-2)],1);c.L([(13,y),(26,y)],2)
def notes(c):c.R((7,5,25,27),False);c.L([(7,11),(25,11)],2);[c.L([(10,y),(21,y)],1) for y in (15,19,23)];c.R((10,3,11,7));c.R((19,3,20,7))
def maps(c):c.P([(4,12),(10,8),(16,11),(22,8),(27,11),(27,25),(22,22),(16,25),(10,22),(4,25)],False,1);c.L([(10,8),(10,22)],1);c.L([(22,8),(22,22)],1);c.P([(11,7),(14,4),(18,4),(21,7),(21,12),(16,18),(11,12)]);c.E((14,7,18,11),True,ink=BG)
def weather(c):c.E((7,5,17,15),False,2);[c.L(p,1) for p in [[(12,2),(12,3)],[(3,10),(5,10)],[(19,5),(21,3)],[(5,5),(3,3)]]];c.P([(5,23),(5,19),(8,16),(12,16),(15,12),(19,12),(22,15),(25,15),(27,18),(27,23)],True)
def music(c):c.R((15,6,17,22));c.R((23,5,25,19));c.P([(15,6),(25,4),(25,9),(15,11)]);c.E((8,20,17,26));c.E((19,17,25,23))
def podcasts(c):c.circle(15,15,11,1);c.circle(15,15,8,1);c.R((12,8,18,17));c.P([(11,18),(19,18),(18,24),(12,24)]);c.L([(15,24),(15,27)],2)
def health(c):c.heart(5,7);c.L([(6,16),(11,16),(13,12),(16,20),(18,16),(25,16)],2,BG)
def watch(c):c.P([(11,3),(20,3),(21,9),(10,9)]);c.P([(10,22),(21,22),(20,28),(11,28)]);c.R((8,8,23,23),False,2);c.R((24,12,25,16));c.L([(15,11),(15,15),(19,18)],2)
def wallet(c):c.R((4,9,26,25),False);c.L([(6,6),(23,6),(26,9)],2);c.R((19,14,28,21),False);c.D(22,17,2)
def shortcuts(c):c.P([(15,4),(26,11),(15,18),(4,11)],False,2);c.P([(15,14),(26,21),(15,28),(4,21)],False,2);c.L([(15,11),(15,20)],1)
def calculator(c):c.R((6,4,25,28),False);c.R((9,7,22,12),True);[c.R((x,y,x+3,y+3)) for x in (9,15,21) for y in (15,21)]
def finder(c):c.window();c.R((8,14,14,21),False,1);c.circle(19,18,3,1);c.L([(21,20),(25,24)],2)
def terminal(c):c.window();c.L([(8,15),(13,19),(8,23)],2);c.L([(16,23),(23,23)],2)
def telegram(c):c.P([(4,12),(27,5),(21,26),(14,19),(9,22),(10,16)],False,2);c.L([(10,16),(23,8),(14,19)],1)
def whatsapp(c):c.bubble(4,5,27,24);c.phone(9,8,.50)
def discord(c):c.bubble(4,6,27,23);c.P([(9,14),(12,11),(20,11),(23,14),(24,20),(20,20),(18,18),(14,18),(12,20),(8,20)],True);c.R((11,14,15,16),ink=BG);c.R((12,13,14,17),ink=BG);c.D(19,14,2,BG);c.D(21,16,1,BG)
def google(c):c.magnify(13,13,8);c.T('G',10,9,2)
def yandex(c):c.magnify(13,13,8);c.T('Я',10,9,2)
def wb(c):c.bag();c.T('WB',9,15,2)
def chatgpt(c):c.computer(smile=True);c.D(3,8,2);c.D(27,8,2)
def island(c):c.P([(8,8),(23,8),(27,12),(27,19),(23,23),(8,23),(4,19),(4,12)],False,2);c.R((9,12,18,14));c.D(22,12,3);c.L([(9,18),(12,16),(15,19),(18,15),(22,18)],1)
def system_care(c):c.P([(15,4),(26,8),(25,19),(21,25),(15,28),(9,25),(5,19),(4,8)],False,2);c.check(9,15)
def health_studio(c):c.heart(5,6);c.R((13,10,18,19),ink=BG);c.R((11,12,20,17),ink=BG);c.L([(8,24),(24,24)],1)
def studio(c):c.window(4,5,27,23);c.P([(11,12),(11,19),(18,15)]);c.L([(12,26),(19,26)],2);c.L([(15,23),(15,26)],2);c.D(22,14,2)
def companion(c):c.computer(feet=True,smile=True)
def maintenance(c):
 c.P([(17,5),(21,4),(25,7),(21,11),(22,13),(26,9),(27,13),(24,17),(20,18),(12,26),(8,27),(6,24),(7,21),(16,13),(16,9)])
 c.D(9,22,2,BG)
def browser(c):c.circle(15,15,11,2);c.E((10,5,20,25),False,1);c.L([(5,15),(25,15)],1);c.L([(6,10),(24,10)],1);c.L([(6,20),(24,20)],1)
def books(c):c.P([(5,6),(10,6),(15,9),(20,6),(26,6),(26,24),(20,24),(15,27),(10,24),(5,24)],False,2);c.L([(15,9),(15,27)],2);c.L([(8,12),(12,14)],1);c.L([(19,14),(23,12)],1)
def tv(c):c.R((4,7,27,23),False);c.P([(13,12),(13,18),(19,15)]);c.L([(11,26),(21,26)],2)
def fitness(c):c.R((5,14,8,18));c.R((8,10,11,22));c.R((12,15,19,17));c.R((20,10,23,22));c.R((24,14,27,18))
def games(c):c.P([(9,9),(22,9),(27,15),(27,23),(23,25),(18,20),(13,20),(8,25),(4,23),(4,15)],False,2);c.R((8,14,14,16));c.R((10,12,12,18));c.D(21,13,2);c.D(23,16,2)
def downloads(c):c.L([(15,4),(15,20)],3);c.L([(8,14),(15,21),(22,14)],2);c.P([(5,21),(5,26),(26,26),(26,21)],False,2)
def cloud(c):c.P([(5,24),(3,21),(3,16),(6,13),(10,13),(13,8),(18,7),(23,11),(25,14),(28,16),(28,21),(25,24)],False,2);c.L([(10,19),(21,19)],2)
def security(c):c.P([(15,4),(26,8),(25,19),(21,25),(15,28),(9,25),(5,19),(4,8)],False,2);c.R((11,14,20,21),False);c.L([(13,14),(13,11),(15,9),(18,9),(19,11),(19,14)],1)
def work(c):c.R((4,9,27,25),False);c.R((11,5,20,10),False);c.L([(4,16),(27,16)],2);c.R((13,14,18,18),True)
def document(c):c.P([(8,4),(19,4),(25,10),(25,27),(8,27)],False,2);c.L([(19,4),(19,10),(25,10)],1);[c.L([(11,y),(21,y)],1) for y in (15,19,23)]
def generic(c):c.window(5,5,26,26);[c.R((x,y,x+3,y+3)) for x in (9,18) for y in (13,20)]
def folders(c):c.P([(3,8),(11,8),(14,11),(25,11),(25,24),(3,24)],False,2);c.L([(8,6),(15,6),(18,9),(28,9),(28,22)],1)
def passwords(c):c.R((8,13,23,26),False);c.L([(11,13),(11,8),(14,5),(18,5),(21,8),(21,13)],2);c.E((14,17,17,20));c.R((15,19,16,23))
def search(c):c.magnify(13,13,8)
def calculator_alt(c):c.R((7,5,25,26),False);c.L([(11,11),(21,11)],2);c.L([(11,17),(15,17)],2);c.L([(13,15),(13,19)],2);c.L([(18,17),(22,17)],2);c.L([(11,23),(22,23)],2)

# slug, localized display name, app mapping/description, platform, category, designer function
APPS=[
('phone','Телефон','Phone','iPhone','Система',phone),('messages','Сообщения','Messages','iPhone / Mac','Система',messages),('facetime','FaceTime','FaceTime','iPhone / Mac','Система',facetime),('safari','Safari','Safari','iPhone / Mac','Система',safari),('mail','Почта','Mail','iPhone / Mac','Система',mail),('calendar','Календарь','Calendar','iPhone / Mac','Система',calendar),('clock','Часы','Clock','iPhone / Mac','Система',clock),('photos','Фото','Photos; generic framed landscape','iPhone / Mac','Система',photos),('camera','Камера','Camera','iPhone','Система',camera),('settings','Настройки','Settings / System Settings','iPhone / Mac','Система',settings),('app-store','App Store','App Store','iPhone / Mac','Система',app_store),('files','Файлы','Files','iPhone','Система',files),('contacts','Контакты','Contacts','iPhone / Mac','Система',contacts),('reminders','Напоминания','Reminders','iPhone / Mac','Система',reminders),('notes','Заметки','Notes','iPhone / Mac','Система',notes),('maps','Карты','Maps','iPhone / Mac','Система',maps),('weather','Погода','Weather','iPhone / Mac','Система',weather),('music','Музыка','Music','iPhone / Mac','Система',music),('podcasts','Подкасты','Podcasts','iPhone / Mac','Система',podcasts),('health','Здоровье','Apple Health; generic heart','iPhone','Система',health),('watch','Watch','Watch','iPhone','Система',watch),('wallet','Wallet','Wallet','iPhone','Система',wallet),('shortcuts','Команды','Shortcuts','iPhone / Mac','Система',shortcuts),('calculator','Калькулятор','Calculator','iPhone / Mac','Система',calculator),('finder','Finder','Finder / generic file explorer','Mac','Mac',finder),('terminal','Терминал','Terminal','Mac','Mac',terminal),('telegram','Telegram','Generic paper-plane messenger','iPhone / Mac','Связь',telegram),('whatsapp','WhatsApp','Generic phone messenger','iPhone / Mac','Связь',whatsapp),('discord','Discord','Generic gamepad chat','iPhone / Mac','Связь',discord),('google','Google','Generic G search','iPhone / Mac','Связь',google),('yandex','Яндекс','Generic Я search','iPhone / Mac','Связь',yandex),('wb-seller','WB Seller','Seller shopping-bag pictogram','iPhone / Mac','Работа',wb),('chatgpt-bro','ChatGPT / Бро','Generic smiling CRT, not official logo','iPhone / Mac','Работа',chatgpt),('macintosh-island','Macintosh Island','Our Island utility','Mac / icon only','Наши утилиты',island),('macintosh-system-care','System Care','Our System Care utility','Mac / icon only','Наши утилиты',system_care),('macintosh-health','Macintosh Health','Our Health utility','Mac / icon only','Наши утилиты',health_studio),('macintosh-studio','Macintosh Studio','Our Studio utility','Mac / icon only','Наши утилиты',studio),('happy-mac-companion','Happy Mac Companion','Our Companion utility','Mac / icon only','Наши утилиты',companion),('maintenance','Maintenance','Our Maintenance utility','Mac / icon only','Наши утилиты',maintenance),('browser','Браузер','Any browser / Chrome / Firefox','iPhone / Mac','Дополнительно',browser),('books','Книги','Books / reader','iPhone / Mac','Дополнительно',books),('tv','TV / Видео','TV / video','iPhone / Mac','Дополнительно',tv),('fitness','Фитнес','Fitness','iPhone / Mac','Дополнительно',fitness),('games','Игры','Games / Game Center','iPhone / Mac','Дополнительно',games),('downloads','Загрузки','Downloads','iPhone / Mac','Дополнительно',downloads),('cloud','Облако','Cloud storage / iCloud Drive','iPhone / Mac','Дополнительно',cloud),('security','Безопасность','Security / firewall / antivirus','iPhone / Mac','Дополнительно',security),('work','Работа','Work folder','iPhone / Mac','Дополнительно',work),('document','Документы','Documents / Pages / Word','iPhone / Mac','Дополнительно',document),('generic-app','Приложение','Fallback for any unlisted app','iPhone / Mac','Дополнительно',generic),('folders','Папки','Folder stack','iPhone / Mac','Дополнительно',folders),('passwords','Пароли','Passwords / password managers','iPhone / Mac','Дополнительно',passwords),('search','Поиск','Generic search / Spotlight','iPhone / Mac','Дополнительно',search),('finance','Финансы','Generic calculator / finance category','iPhone / Mac','Дополнительно',calculator_alt),]

def mac_alpha(tile):
 # Transparent stepped corners for optional Mac alias icons. The iPhone PNG remains fully opaque.
 rgba=tile.convert('RGBA'); a=Image.new('L',(N,N),255);d=ImageDraw.Draw(a)
 for i,n in enumerate((5,3,2,1,1)):
  if n:
   d.rectangle((0,i,n-1,i),fill=0);d.rectangle((N-n,i,N-1,i),fill=0)
   d.rectangle((0,N-1-i,n-1,N-1-i),fill=0);d.rectangle((N-n,N-1-i,N-1,N-1-i),fill=0)
 rgba.putalpha(a);return rgba

def preview(icons):
 # Typography only outside glyph assets for the index/preview. Safe local system font.
 fontfile='/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf';boldfile='/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf'
 try: title=ImageFont.truetype(boldfile,42);small=ImageFont.truetype(fontfile,22);lab=ImageFont.truetype(fontfile,19);tiny=ImageFont.truetype(fontfile,16)
 except: title=small=lab=tiny=ImageFont.load_default()
 cols=6; cellw=206;cellh=190;W=cols*cellw+40; rows=math.ceil(len(icons)/cols);H=130+rows*cellh+40
 img=Image.new('RGB',(W,H),(24,24,24));d=ImageDraw.Draw(img);d.text((24,18),'MACINTOSH / PIXEL ICONS',font=title,fill=FG);d.text((27,74),f'{len(icons)} оригинальных 1-bit значка  •  iPhone / Mac  •  32px → 1024px',font=small,fill=(178,178,178));
 for i,(slug,label,category,tile) in enumerate(icons):
  x=20+(i%cols)*cellw;y=120+(i//cols)*cellh;thumb=tile.resize((128,128),Image.Resampling.NEAREST);img.paste(thumb,(x+(cellw-128)//2,y));d.text((x+cellw/2,y+138),label,font=lab,fill=FG,anchor='mt');d.text((x+cellw/2,y+162),slug,font=tiny,fill=(153,153,153),anchor='mt')
 img.save(BASE/'Preview.png')
 # Two pages per preview for narrow contexts; preserve index positions.
 for page, subset in enumerate((icons[:27],icons[27:]),1):
  w=1032; ncol=5; cw=200;ch=180; hh=110+math.ceil(len(subset)/ncol)*ch+20;p=Image.new('RGB',(w,hh),(24,24,24));q=ImageDraw.Draw(p);q.text((20,15),f'MACINTOSH / PIXEL {page:02d}',font=title,fill=FG);q.text((20,69),'PIXEL GLYPHS / GRAPHITE + SILVER',font=small,fill=(178,178,178))
  for i,(slug,label,cat,tile) in enumerate(subset):
   x=16+(i%ncol)*cw;y=105+(i//ncol)*ch;p.paste(tile.resize((120,120),Image.Resampling.NEAREST),(x+(cw-120)//2,y));q.text((x+cw/2,y+130),label,font=lab,fill=FG,anchor='mt');q.text((x+cw/2,y+154),slug,font=tiny,fill=(153,153,153),anchor='mt')
  p.save(BASE/f'Preview-{page:02d}.png')

def main():
 for sub in ['iPhone-PNG-1024','Mac-ICNS','Source-Pixel-32']:(BASE/sub).mkdir(exist_ok=True)
 index=[]; icons=[];hashes=set()
 for slug,label,app,platform,category,fn in APPS:
  c=C();fn(c);tile=c.im
  colors=set(tile.getdata());assert colors=={BG,FG},(slug,colors)
  # No glyph may touch canvas edges; foreground occupies useful but not excessive area.
  bbox=Image.eval(tile.convert('L'),lambda v:255 if v>100 else 0).getbbox();assert bbox and bbox[0]>=2 and bbox[1]>=2 and bbox[2]<=30 and bbox[3]<=30,(slug,bbox)
  signature=hashlib.sha256(tile.tobytes()).hexdigest();assert signature not in hashes,slug;hashes.add(signature)
  tile.save(BASE/'Source-Pixel-32'/f'{slug}.png')
  png=BASE/'iPhone-PNG-1024'/f'{slug}.png';tile.resize((OUT,OUT),Image.Resampling.NEAREST).save(png,optimize=True)
  icns=BASE/'Mac-ICNS'/f'{slug}.icns';mac_alpha(tile).resize((OUT,OUT),Image.Resampling.NEAREST).save(icns,format='ICNS')
  with Image.open(png) as v: assert v.size==(1024,1024) and v.mode=='RGB'
  with Image.open(icns) as v: assert v.size==(1024,1024) and v.format=='ICNS';v.load()
  index.append({'slug':slug,'name_ru':label,'application':app,'platform':platform,'category':category,'iphone_png':f'iPhone-PNG-1024/{slug}.png','mac_icns':f'Mac-ICNS/{slug}.icns','source_32px':f'Source-Pixel-32/{slug}.png','sha256_1024':hashlib.sha256(png.read_bytes()).hexdigest()})
  icons.append((slug,label,category,tile))
 with open(BASE/'Index.csv','w',encoding='utf-8-sig',newline='') as f:w=csv.DictWriter(f,fieldnames=list(index[0]));w.writeheader();w.writerows(index)
 (BASE/'Index.json').write_text(json.dumps(index,ensure_ascii=False,indent=2),encoding='utf-8')
 preview(icons)
 print(json.dumps({'count':len(APPS),'unique_glyphs':len(hashes),'png':'RGB 1024×1024 exactly 2 colors, nearest-neighbor','icns':'Pillow validated ICNS 1024×1024','source':'32×32 two-color original glyphs'},ensure_ascii=False,indent=2))
if __name__=='__main__':main()
