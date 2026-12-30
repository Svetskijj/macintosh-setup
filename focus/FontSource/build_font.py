import json,struct,hashlib,math
from pathlib import Path
from collections import OrderedDict
BASE=Path(__file__).parent
G=json.loads((BASE/'glyphs.json').read_text())
UPM=1024; PX=96; ADV=768
p=lambda fmt,*a:struct.pack('>'+fmt,*a)
def checksum(data):
 data+=b'\0'*((-len(data))%4)
 return sum(struct.unpack('>'+str(len(data)//4)+'I',data))&0xffffffff
def grid(ch):
 s=G[ch];seen={ch}
 while s.startswith('@'):
  k=s[1:];assert k not in seen;seen.add(k);s=G[k]
 if not s:return []
 offset=0 if s.startswith('^') else 1
 lines=s.lstrip('^').split('/')
 w=max(map(len,lines));assert w<=7 and len(lines)+offset<=10 and all(len(x)==w and set(x)<={'0','1'} for x in lines),(ch,lines)
 return [(offset+i,row) for i,row in enumerate(lines)]
def make_glyph(g):
 if not g:return b'',(0,0,0,0),0,0
 w=len(g[0][1]); x0=(ADV-w*PX)//2
 contours=[]
 for r,row in g:
  x=0
  while x<w:
   if row[x]=='0':x+=1;continue
   start=x
   while x<w and row[x]=='1':x+=1
   l=x0+start*PX;right=x0+x*PX;bot=(7-r)*PX;top=bot+PX
   contours.append([(l,bot),(l,top),(right,top),(right,bot)]) # clockwise
 if not contours:return b'',(0,0,0,0),0,0
 points=[pt for c in contours for pt in c]
 bbox=(min(x for x,y in points),min(y for x,y in points),max(x for x,y in points),max(y for x,y in points))
 data=p('hhhhh',len(contours),*bbox)+b''.join(p('H',4*(i+1)-1) for i in range(len(contours)))+p('H',0)+bytes([1]*len(points))
 for axis in (0,1):
  prior=0
  for pt in points:
   data+=p('h',pt[axis]-prior);prior=pt[axis]
 return data,bbox,len(points),len(contours)
chars=sorted(G,key=ord);cmap={ord(ch):i+1 for i,ch in enumerate(chars)}
bad=[(1,'11111'),(2,'10001'),(3,'10101'),(4,'10101'),(5,'10101'),(6,'10001'),(7,'11111')]
data=[];boxes=[];maxpoints=maxcontours=0;offsets=[0];glyf=b''
for ch in [None]+chars:
 g=bad if ch is None else grid(ch); raw,bbox,points,contours=make_glyph(g);raw+=b'\0'*((-len(raw))%4)
 glyf+=raw;offsets.append(len(glyf));boxes.append(bbox);maxpoints=max(maxpoints,points);maxcontours=max(maxcontours,contours)
n=len(boxes);xMin=min(b[0] for b in boxes);yMin=min(b[1] for b in boxes);xMax=max(b[2] for b in boxes);yMax=max(b[3] for b in boxes)
tables={}
tables['glyf']=glyf
tables['loca']=b''.join(p('I',v) for v in offsets)
tables['hmtx']=b''.join(p('Hh',ADV,b[0]) for b in boxes)
tables['head']=p('IIIII',0x00010000,0x00010000,0,0x5F0F3CF5,0)[:16]+p('HHqqhhhhHHhhh',3,UPM,3850070400,3850070400,xMin,yMin,xMax,yMax,0,10,2,1,0)
assert len(tables['head'])==54
tables['hhea']=p('IhhhHhhhhhhhhhhhH',0x10000,832,-192,0,ADV,min(b[0] for b in boxes),min(ADV-b[2] for b in boxes),xMax,1,0,0,0,0,0,0,0,n)
assert len(tables['hhea'])==36
tables['maxp']=p('I'+'H'*14,0x10000,n,maxpoints,maxcontours,0,0,2,0,0,0,0,0,0,0,0)
assert len(tables['maxp'])==32
# cmap format 4 segments: contiguous char/glyph sequence merged.
segs=[]
for code,gid in cmap.items():
 delta=(gid-code)&65535
 if segs and code==segs[-1][1]+1 and delta==segs[-1][2]:segs[-1]=(segs[-1][0],code,delta)
 else:segs.append((code,code,delta))
segs.append((65535,65535,1));s=len(segs);sel=2**int(math.log2(s))
fmt=p('HHHHHHH',4,16+8*s,0,2*s,2*sel,int(math.log2(sel)),2*s-2*sel)
fmt+=b''.join(p('H',z[1]) for z in segs)+p('H',0)+b''.join(p('H',z[0]) for z in segs)+b''.join(p('H',z[2]) for z in segs)+b'\0\0'*s
tables['cmap']=p('HHHHIHHI',0,2,0,3,20,3,1,20)+fmt
family='Graphite Pixel Display';post='GraphitePixelDisplay-Regular'
names={0:'Original pixel glyph designs, 2026 Graphite Pixel Display contributors. MIT License.',1:family,2:'Regular',3:'GraphitePixelDisplay-Regular-1.0',4:family+' Regular',5:'Version 1.000',6:post,8:'Independent custom type design',13:'MIT License; use, embed, modify and redistribute with license notice. Not an Apple font.'}
strings=b'';records=[]
for nid,v in sorted(names.items()):
 raw=v.encode('utf-16-be');records.append(p('HHHHHH',3,1,0x409,nid,len(raw),len(strings)));strings+=raw
tables['name']=p('HHH',0,len(records),6+12*len(records))+b''.join(records)+strings
# OS/2 version 4, explicit installable embedding fsType 0, Latin + Cyrillic and punctuation ranges.
os2=p('HhHHH',4,ADV,400,5,0)
os2+=p('hhhhhhhhhhh',384,461,0,72,384,461,0,288,48,288,0)
os2+=bytes([2,0,6,9,0,0,0,0,0,0])
os2+=p('IIII',0x80000201,0x100,0,0) # Basic Latin, Cyrillic, general punctuation/other symbols
os2+=b'GPXD'+p('HHHhhhHHIIhhHHH',0x40,min(cmap),max(cmap),832,-192,0,864,192,1,0,480,672,0,32,1)
assert len(os2)==96,len(os2)
tables['OS/2']=os2
tables['post']=p('IihhIIIII',0x30000,0,-96,48,1,0,0,0,0)
assert len(tables['post'])==32
tags=sorted(tables);count=len(tags);sel=2**int(math.log2(count));head=p('IHHHH',0x10000,count,16*sel,int(math.log2(sel)),16*count-16*sel)
directory=b'';body=b'';offset=12+16*count;headOffset=None
for tag in tags:
 a=tables[tag];directory+=p('4sIII',tag.encode('ascii'),checksum(a),offset,len(a))
 if tag=='head':headOffset=offset
 a+=b'\0'*((-len(a))%4);body+=a;offset+=len(a)
font=bytearray(head+directory+body)
adjust=(0xB1B0AFBA-checksum(font))&0xffffffff
font[headOffset+8:headOffset+12]=p('I',adjust)
assert checksum(font)==0xB1B0AFBA
out=BASE/'GraphitePixelDisplay-Regular.ttf';out.write_bytes(font)
print(len(chars),'mapped characters;',len(font),'bytes;',hashlib.sha256(font).hexdigest())
