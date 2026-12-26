#!/usr/bin/env python3
"""Original Hadithly+ medal relief, deterministic metal lighting and static fallback."""
import argparse
import math
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "shared/paywall-hero"
FONT = ROOT / "ios/Hadithly/Resources/Fonts/Sora.ttf"
WORDMARK = ROOT / "ios/Hadithly/Resources/Assets.xcassets/HadithlyWordmark.imageset/wordmark.png"
W, H = 960, 480
MARGIN, RADIUS = 8, 24
NOTCH = 35

def face(size, weight):
    f=ImageFont.truetype(str(FONT),size)
    f.set_variation_by_axes([weight])
    return f

def mark(size):
    logo=Image.open(WORDMARK).convert("RGBA")
    logo=logo.resize((size,round(logo.height*size/logo.width)),Image.Resampling.LANCZOS)
    # Wordmark with matching geometric +, not Ahead's brand or logo.
    gap=12
    step=round(logo.height*.77)
    out=Image.new("L",(size+gap+step,logo.height))
    out.paste(logo.getchannel("A"),(0,0))
    d=ImageDraw.Draw(out)
    cx=size+gap+step/2
    cy=logo.height/2
    arm=step*.5
    thick=max(4,round(step*.20))
    d.rounded_rectangle((cx-arm,cy-thick/2,cx+arm,cy+thick/2),radius=thick/7,fill=255)
    d.rounded_rectangle((cx-thick/2,cy-arm,cx+thick/2,cy+arm),radius=thick/7,fill=255)
    return out

def ease(x):
    a=np.clip(x,0,1)
    return a*a*(3-2*a)

def geometry(reverse=False):
    y,x=np.mgrid[:H,:W].astype(np.float32)
    qx=np.abs(x-W/2)-(W/2-MARGIN-RADIUS)
    qy=np.abs(y-H/2)-(H/2-MARGIN-RADIUS)
    signed=np.hypot(np.maximum(qx,0),np.maximum(qy,0))+np.minimum(np.maximum(qx,qy),0)-RADIUS
    signed=np.maximum(signed,np.maximum(NOTCH-np.hypot(x-(MARGIN-12),y-H/2),NOTCH-np.hypot(x-(W-MARGIN+12),y-H/2)))
    mask=ease(.75-signed)
    inside=np.maximum(-signed,0)
    # Rounded metal shoulders. Adding an inset bevel is physically relief,
    # not a second overlaid transparent card.
    height=.17 + .48*ease(inside/15.0)
    height-=.034*np.exp(-((inside-25)/2.5)**2)
    height+=.024*np.exp(-((inside-31)/3.2)**2)
    # Two physical machined shoulders: a glossy rim, recessed seam, and satin face.
    height+=.052*np.exp(-((inside-13)/3.1)**2)
    height-=.028*np.exp(-((inside-19)/2.3)**2)
    engrave=Image.new("L",(W,H))
    # Fine curved fan engraving, original Hadithly geometry. Supersample
    # the relief so its tiny machined strokes stay smooth at device scale.
    if not reverse:
        scale=3
        ornament=Image.new("L",(W*scale,H*scale))
        od=ImageDraw.Draw(ornament)
        for i in range(27):
            outer=37+i*(W-74)/26
            inner=W/2+(outer-W/2)*.76
            for mirror in (False,True):
                pts=[]
                for step in range(33):
                    t=step/32
                    xx=outer+(inner-outer)*t+math.sin(t*math.pi)*(outer-W/2)*.023
                    yy=37+92*t+8*math.sin(t*math.pi)
                    if mirror:
                        yy=H-yy
                    pts.append((round(xx*scale),round(yy*scale)))
                od.line(pts,fill=74,width=round(2.5*scale))
        engrave=ornament.resize((W,H),Image.Resampling.LANCZOS)
    if reverse:
        # Back face is our actual H from the wordmark, not a mirrored front.
        alpha=Image.open(WORDMARK).convert("RGBA").getchannel("A")
        columns=np.asarray(alpha).max(axis=0)>12
        left=int(np.flatnonzero(columns)[0])
        # The H outline in the 420×55 source occupies 55 pixels.
        right=left+round(alpha.height)
        logo=alpha.crop((left,0,right,alpha.height))
        bounds=logo.getbbox()
        if bounds:
            logo=logo.crop(bounds)
        logo=logo.resize((round(225*logo.width/logo.height),225),Image.Resampling.LANCZOS)
    else:
        logo=mark(590)
    # Etched lettering: broader face and subtle chamfer make the inscription
    # readable by its own occlusion + real specular response.
    engrave.paste(255,((W-logo.width)//2,(H-logo.height)//2+3),logo)
    raw=np.asarray(engrave,dtype=np.float32)/255
    relief=np.asarray(engrave.filter(ImageFilter.GaussianBlur(1.55)),dtype=np.float32)/255
    height-=.095*relief
    # Grain is an analytical roughness component in the shader. Keep the
    # 8-bit height map clean to avoid quantization turning into glitter.
    height=np.where(signed<=0,height,0)
    rgba=np.full((H,W,4),255,dtype=np.uint8)
    rgba[:,:,3]=np.round(np.clip(height,0,1)*255).astype(np.uint8)
    Image.fromarray(rgba).save(OUT/("plate-back-height.png" if reverse else "plate-height.png"),optimize=True)
    return height,mask,raw

def metal(height,mask,light=(.18,-.40),reveal=1):
    y,x=np.mgrid[:H,:W].astype(np.float32)
    # Match the exact normalized 8-bit height samples in native shaders.
    ht=np.round(np.clip(height,0,1)*255)/255
    pad=np.pad(ht,2,mode="edge")
    dx=(pad[2:-2,4:]-pad[2:-2,:-4])/4
    dy=(pad[4:,2:-2]-pad[:-4,2:-2])/4
    n=np.stack((-dx*54,-dy*54,np.ones_like(x)),axis=-1)
    n/=np.maximum(np.linalg.norm(n,axis=-1,keepdims=True),1e-6)
    px=2*x/W-1
    py=2*y/H-1
    light_vector=np.stack((light[0]-px*.98, light[1]-py*.72, np.full_like(x,.93)),axis=-1)
    light_vector/=np.linalg.norm(light_vector,axis=-1,keepdims=True)
    # Fixed viewing vector. Only light vector changes.
    half=light_vector.copy()
    half[:,:,2]+=1
    half/=np.linalg.norm(half,axis=-1,keepdims=True)
    ndh=np.maximum(0,(n*half).sum(-1))
    ndl=np.maximum(0,(n*light_vector).sum(-1))
    # Two area-source scales approximate broad studio reflection and tighter
    # specular edge. Gold conductor reflectance remains warm in all positions.
    broad=1.00*np.power(ndh,12)
    gloss=3.20*np.power(ndh,68)
    # A second warm fill bounces off a long, dark studio. Its offset preserves
    # sculpted lettering even when the main key moves away from the plate.
    fillL=np.stack((-light[0]*.38-px*.55, -.65-py*.43, np.full_like(x,.9)),axis=-1)
    fillL/=np.linalg.norm(fillL,axis=-1,keepdims=True)
    fillH=fillL.copy()
    fillH[:,:,2]+=1
    fillH/=np.linalg.norm(fillH,axis=-1,keepdims=True)
    fill=.27*np.power(np.maximum(0,(n*fillH).sum(-1)),14)
    ambient=.045 + .060*np.maximum(n[:,:,2],0)
    shade=.70+.30*np.sin((px-py*.32)*2.4 + .52)
    occlusion=1-.53*ease((.65-ht)/.095)
    grain=.985+.015*np.sin(y*2.8+x*.09)
    intensity=(ambient + (broad+gloss)*ndl + fill)*shade*occlusion*grain
    intensity*= .02+.98*reveal
    # Gold's warmth is retained in the shadows. The brightest reflected
    # studio source approaches champagne, not a flat orange painted surface.
    gold=np.array([1.0,.67,.24],dtype=np.float32)
    champagne=np.array([1.0,.82,.46],dtype=np.float32)
    tint=gold+(champagne-gold)*ease((gloss-.8)/1.9)[:,:,None]
    linear=np.clip(intensity[:,:,None]*tint,0,12)
    color=1-np.exp(-linear*.92)
    color=np.power(np.maximum(color,0),1/2.2)
    result=np.dstack((np.round(color*255).astype(np.uint8),np.round(mask*255).astype(np.uint8)))
    return Image.fromarray(result)

def band():
    # A single exact tile. No seam or phase jump when the strip rolls.
    logo=mark(189)
    w,h=logo.width+52,94
    # Preserve the white wordmark and a slight foil edge; the native hero
    # supplies the selected scene's actual color beneath this transparent tile.
    im=Image.new("RGBA",(w,h),(0,0,0,0))
    d=ImageDraw.Draw(im)
    d.line((0,1,w,1),fill=(255,255,255,45),width=2)
    d.line((0,h-2,w,h-2),fill=(255,255,255,45),width=2)
    ink=Image.new("RGBA",logo.size,(246,247,255,255))
    ink.putalpha(logo)
    im.alpha_composite(ink,(26,(h-logo.height)//2))
    im.save(OUT/"plate-band.png",optimize=True)

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("--proof",type=Path)
    parser.add_argument("--back-only",action="store_true")
    a=parser.parse_args()
    OUT.mkdir(parents=True,exist_ok=True)
    back,mask,_=geometry(reverse=True)
    metal(back,mask).save(OUT/"plate-back-static.png",optimize=True)
    if a.back_only:
        return
    h,m,_=geometry()
    band()
    metal(h,m).save(OUT/"plate-static.png",optimize=True)
    if a.proof:
        a.proof.mkdir(parents=True,exist_ok=True)
        for key,light in [("left",(-.67,-.34)),("neutral",(.18,-.40)),("right",(.66,.28)),("dark",(.18,-.4))]:
            metal(h,m,light,0.04 if key=="dark" else 1).save(a.proof/f"{key}.png")
        # Native shading invariants: all frames use exact same silhouette.
        ims=[Image.open(a.proof/f"{k}.png") for k in ("left","neutral","right","dark")]
        assert all(np.array_equal(np.asarray(im)[:,:,3],np.asarray(ims[0])[:,:,3]) for im in ims)
if __name__=="__main__":
    main()
