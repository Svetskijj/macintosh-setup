import math,struct,zlib
from pathlib import Path
root=Path(__file__).parent
out=root/'BlackHole.iconset'
out.mkdir(exist_ok=True)
def chunk(tag,b): return struct.pack('>I',len(b))+tag+b+struct.pack('>I',zlib.crc32(tag+b)&0xffffffff)
def px(X,Y):
  x,y=X+0.5,Y+0.5
  border=math.hypot(max(abs(x-32)-18,0),max(abs(y-32)-18,0))
  if border>12: return (0,0,0,0)
  shade=int(29+10*(1-y/64))
  if 11<border<=12: shade=65
  # tiny stars
  stars={(14,12),(48,11),(51,46),(12,42),(43,53),(10,22),(55,29),(25,9),(22,54)}
  if (X,Y) in stars: shade=133
  # angled orbit rings
  dx=x-32;dy=y-32
  theta=-0.3
  u=dx*math.cos(theta)-dy*math.sin(theta)
  v=dx*math.sin(theta)+dy*math.cos(theta)
  rr=math.sqrt((u/25)**2+(v/11)**2)
  if 0.90<rr<1.01: shade=122
  if 0.73<rr<0.82: shade=90
  if 1.07<rr<1.12: shade=60
  r=math.hypot(dx,dy)
  if 15.5<r<=17: shade=100
  if 13.5<r<=15.5: shade=212
  if r<=13.5: shade=4
  if (X,Y) in {(47,23),(46,24),(47,24),(48,24),(47,25)}: shade=255
  return (shade,shade,shade,255)
def png(size,file):
  rows=b''.join(b'\x00'+b''.join(bytes(px(min(63,x*64//size),min(63,y*64//size))) for x in range(size)) for y in range(size))
  file.write_bytes(b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>2I5B',size,size,8,6,0,0,0))+chunk(b'IDAT',zlib.compress(rows,9))+chunk(b'IEND',b''))
for n in (16,32,128,256,512):
  png(n,out/f'icon_{n}x{n}.png');png(n*2,out/f'icon_{n}x{n}@2x.png')
