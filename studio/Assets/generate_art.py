"""Generate original neutral 1-bit-inspired illustrations; no external assets."""
from PIL import Image, ImageDraw
from pathlib import Path
import math
OUT=Path(__file__).parent
INK=17
PAPER=235
GRAY=163

def frame(d,rect,fill=PAPER,width=2):
    d.rectangle(rect,fill=fill,outline=INK,width=width)
def glyph(d,x,y,kind,scale=3):
    patterns=[
        ["01110","10001","10101","10001","01110"],
        ["00100","01110","11111","01110","00100"],
        ["10001","01010","00100","01010","10001"],
        ["11111","10001","10101","10001","11111"],
        ["01010","11111","01010","11111","01010"],
        ["10000","11000","11100","11110","11111"],
        ["01110","10001","10001","10001","01110"],
        ["00100","00100","11111","00100","00100"],
    ]
    p=patterns[kind%len(patterns)]
    for row,line in enumerate(p):
        for col,b in enumerate(line):
            if b=="1":
                d.rectangle((x+col*scale,y+row*scale,x+(col+1)*scale-1,y+(row+1)*scale-1),fill=INK)

def window(d,x,y,w,h,kind):
    frame(d,(x,y,x+w,y+h),width=2)
    d.rectangle((x,y,x+w,y+8),fill=GRAY,outline=INK,width=1)
    d.rectangle((x+4,y+2,x+8,y+6),fill=PAPER,outline=INK)
    for k in range(3):
        d.line((x+15,y+2+2*k,x+w-5,y+2+2*k),fill=INK,width=1)
    glyph(d,x+w//2-10,y+18,kind,4)
    for j in range(3):
        d.line((x+10,y+h-14+3*j,x+w-10-j*7,y+h-14+3*j),fill=INK,width=1)

def art(name,kind):
    # Draw at logical pixels; nearest-neighbor enlargement preserves the pixel grid.
    w,h=(96,192) if kind==0 else (128,86)
    im=Image.new("L",(w,h),PAPER); d=ImageDraw.Draw(im)
    if kind==0:
        im=Image.new("L",(w,h),188);d=ImageDraw.Draw(im)
        for y in range(0,h,2):
            for x in range((y//2)%2,w,4): d.point((x,y),fill=128)
        for n in range(7):
            y=11+n*25
            x=9 if n%2==0 else 56
            glyph(d,x,y,n,5)
            frame(d,(x-3,y-3,x+27,y+27),fill=None,width=1)
    elif kind==1:
        for i in range(4):
            for j in range(6):
                glyph(d,5+j*21,4+i*21,i*6+j,3)
    elif kind==2:
        for i,(x,y) in enumerate([(6,7),(28,24),(58,3)]): window(d,x,y,61,51,i+2)
    elif kind==3:
        frame(d,(7,5,120,80))
        for x in range(12,104,6): d.line((x,15,x,74),fill=GRAY)
        for y in range(15,76,6): d.line((12,y,111,y),fill=GRAY)
        for i in range(8): glyph(d,16+(i%4)*24,20+(i//4)*29,3+i,3)
    elif kind==4:
        for y in range(1,86,3):
            for x in range((y//3)%2,128,3): d.point((x,y),fill=130)
        window(d,22,17,84,54,4)
    else:
        frame(d,(13,7,115,78))
        for i in range(5):
            y=17+i*12
            d.line((23,y,99,y),fill=INK,width=2)
            x=30+(i*19)%58
            frame(d,(x,y-4,x+7,y+4),width=1)
        glyph(d,104,11,7,1)
    up=8 if kind==0 else 4
    im.resize((w*up,h*up),Image.Resampling.NEAREST).convert("RGB").save(OUT/name,optimize=True)
for k,name in enumerate(["RetroPattern.png","PixelTiles.png","WindowGrid.png","DrawingBoard.png","WelcomeDesk.png","SettingsGrid.png"]):
    art(name,k)
