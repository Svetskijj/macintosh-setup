#!/usr/bin/env python3
"""Original pixel Focus target icon, deterministic standard-library only."""
from pathlib import Path
import zlib, struct, json, shutil
root=Path(__file__).resolve().parent
grid=[[(24,24,26) for _ in range(32)] for _ in range(32)]
def rect(x,y,w,h,c):
 for j in range(y,y+h):
  for i in range(x,x+w): grid[j][i]=c
g=(68,68,71);w=(242,242,242);d=(24,24,26)
# graphite inset and four corner brackets
rect(3,3,26,1,g);rect(3,28,26,1,g);rect(3,3,1,26,g);rect(28,3,1,26,g)
for x,y,sx,sy in [(6,6,1,1),(25,6,-1,1),(6,25,1,-1),(25,25,-1,-1)]:
 for n in range(6):
  rect(x+n*sx,y,1,2 if sy==1 else 1,w);rect(x,y+n*sy,2 if sx==1 else 1,1,w)
# center circle in 1-bit pixel staircase, with clear central check mark
ring=["..######..",".##....##.","##......##","#........#","#........#","#........#","#........#","##......##",".##....##.","..######.."]
for j,row in enumerate(ring):
 for i,c in enumerate(row):
  if c=="#":rect(11+i,11+j,1,1,w)
for x,y in [(13,16),(14,17),(15,18),(16,17),(17,16),(18,15)]:
 rect(x,y,1,1,w)
def png(path,size):
 out=bytearray()
 for y in range(size):
  out.append(0)
  for x in range(size):out.extend(grid[min(31,y*32//size)][min(31,x*32//size)])
 def chunk(tag,data):return struct.pack(">I",len(data))+tag+data+struct.pack(">I",zlib.crc32(tag+data)&0xffffffff)
 path.write_bytes(b"\x89PNG\r\n\x1a\n"+chunk(b"IHDR",struct.pack(">IIBBBBB",size,size,8,2,0,0,0))+chunk(b"IDAT",zlib.compress(bytes(out),9))+chunk(b"IEND",b""))
png(root/"Assets"/"FocusIcon.png",1024)
for folder,idiom in [("Phone","universal"),("Watch","universal"),("Mac","mac")]:
 d=root/folder/"Assets.xcassets"/"AppIcon.appiconset";d.mkdir(parents=True,exist_ok=True)
 (d.parent/"Contents.json").write_text(json.dumps({"info":{"author":"xcode","version":1}}))
 if folder=="Phone":
  rows=[{"filename":"Icon-1024.png","idiom":"universal","platform":"ios","size":"1024x1024"}];png(d/"Icon-1024.png",1024)
 elif folder=="Watch":
  rows=[{"filename":"Icon-1024.png","idiom":"universal","platform":"watchos","size":"1024x1024"}];png(d/"Icon-1024.png",1024)
 else:
  rows=[]
  for size in (16,32,128,256,512):
   for scale in (1,2):
    name=f"Icon-{size}-{scale}.png";png(d/name,size*scale);rows.append({"filename":name,"idiom":"mac","size":f"{size}x{size}","scale":f"{scale}x"})
 (d/"Contents.json").write_text(json.dumps({"images":rows,"info":{"author":"xcode","version":1}},indent=2))
