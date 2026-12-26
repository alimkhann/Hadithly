#!/usr/bin/env python3
"""Render original Hadithly cloth jackets and their front-facing cover thumbnails."""
import argparse
import hashlib
import json
import math
from pathlib import Path

import numpy as np
from PIL import Image, ImageColor, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
PACK = ROOT / "shared/book-jackets"
FONT = ROOT / "ios/Hadithly/Resources/Fonts/Sora.ttf"
SIZE = (512, 768)
# Muted dyed-cloth tones and contrasting foil, varied by work not by edition.
PALETTES = {
    "ocher": ("#65502b", "#eeeadf", "#cdad77"),
    "sage": ("#486055", "#f1ebdf", "#c6d0ae"),
    "mint": ("#92a79a", "#21362c", "#536d60"),
    "pine": ("#183e2d", "#e6e5d9", "#89a891"),
    "slate": ("#263e51", "#edf0ec", "#95b5c5"),
    "blue": ("#18355b", "#e8ebef", "#9ab0cc"),
    "midnight": ("#292f43", "#e6e9ec", "#b0bad0"),
    "indigo": ("#3e4064", "#e6e6ed", "#a4a5cc"),
    "wine": ("#542c3b", "#ece3df", "#c5a5b4"),
    "brick": ("#803b36", "#f0e7e0", "#d8a08b"),
    "umber": ("#583b2b", "#f0e8dc", "#d1ab86"),
    "clay": ("#795541", "#f4ede1", "#dfbb97"),
}

def rgb(value):
    return np.array(ImageColor.getrgb(value), dtype=float)

def seed_for(key):
    return int.from_bytes(hashlib.sha256(key.encode()).digest()[:8], "big")

def font(size):
    face = ImageFont.truetype(str(FONT), size)
    face.set_variation_by_axes([650])
    return face

def fitted_title(lines):
    # Existing catalogue covers use bold, tightly set English sans with no logos or overlines.
    # Keep the title large; long exact titles occupy three lines instead of reducing
    # type to miniature sizes.
    for size in range(66, 41, -1):
        face = font(size)
        if max(face.getlength(line) for line in lines) <= 425:
            return face, size
    return font(41), 41

def textile(color, key):
    w, h = SIZE
    rng = np.random.default_rng(seed_for(key))
    yy, xx = np.mgrid[:h, :w]
    warp = rng.normal(0, 1.3, (1, w))
    weft = rng.normal(0, 1.5, (h, 1))
    grain = rng.normal(0, 1.7, (h, w))
    # Warp/weft and staggered crossovers read as cloth, not digital grit.
    warp_pattern = 1.5 * np.sin(xx * math.pi) + 1.05 * np.cos(xx * math.pi / 2)
    cross = 1.3 * np.cos((xx + yy) * math.pi / 2)
    fibers = warp + weft + grain + warp_pattern + cross
    edges = 1.5 * (1 - np.abs(xx / w - .48)) - 1.0 * yy / h
    image = np.clip(rgb(color) + (fibers + edges)[:, :, None], 0, 255).astype("uint8")
    return Image.fromarray(image)

def fold_lines(pattern, key, top):
    # Curves are constrained to a lower composition field, never cross the title.
    seed = seed_for(key)
    phase = ((seed >> 8) % 1000) / 1000
    direction = 1 if seed % 2 else -1
    x = np.linspace(-.04, 1.04, 180)
    t = x if direction == 1 else 1 - x
    curves=[]
    if pattern == "orbit":
        # Offset nested ellipses, never overlap the title. Their open arcs
        # drift across the edge of the jacket, like a book's turning pages.
        angle=np.linspace(0,math.tau,260)
        cx=.68 if direction==1 else .32
        cy=.87
        for i in range(42):
            r=.11+i*.020
            xx=cx+r*np.cos(angle)+.10*r*np.sin(angle)
            yy=cy+r*.56*np.sin(angle)-.10*r*np.cos(angle)
            curves.append(list(zip(xx*SIZE[0],top+yy*(SIZE[1]-top+22))))
        return curves
    for i in range(42):
        n = i / 41
        if pattern == "fold":
            q = (0.55 * np.tanh((t - (.36 + phase * .24)) * (4 + 3 * n))
                + 0.20 * np.sin((t + phase * .22) * math.pi * 2))
            y = .18 + .68*n + q*(.21 - .12*n)
        elif pattern == "arches":
            # Concentric contours with a graceful corner, like nested pages.
            arch = (np.abs(t - (.18 + .25*phase)) ** 2.2)
            y = .09 + .74*n + arch * (.65 - .35*n)
        elif pattern == "ripple":
            wave = np.sin((t * 1.27 + phase * .53 + .18*n) * math.pi*2)
            y = .16 + .73*n + wave * (.13 - .03*n)
        elif pattern == "fan":
            # Separate rays splay toward a distinct low focal point; all are monotonic.
            sweep = (np.sign(t) * np.abs(t) ** (1.5 + phase*1.5) - .35*t)
            y = .12 + .75*n + sweep*(.25 - n*.45)
        elif pattern == "steps":
            # A single rounded fold in the line field, art-directed like nested signatures.
            bend=.36 + .18*phase
            soft=.035
            knee=.5*((t-bend)+np.sqrt((t-bend)**2+soft**2))
            y=.14+.72*n+knee*(.62-.36*n)-.10*t
        elif pattern == "ridge":
            bend=.36 + .25*phase
            peak=np.sqrt((t-bend)**2+.009)
            y=.06+.78*n+peak*(.56-.32*n)
        elif pattern == "river":
            first=np.tanh((t-.20-.12*phase)*7)
            second=np.tanh((t-.70-.10*phase)*6)
            y=.14+.72*n+(.15-.09*n)*first-(.23-.10*n)*second
        elif pattern == "flow":
            wave = np.sin((t * .86 + phase*.52) * math.pi*2)
            y = .15 + .72*n + wave * (.21-.14*n)
        else:
            raise ValueError(pattern)
        # Preserve full bleed instead of cutting curves at a hard lower panel.
        curves.append(list(zip(x*SIZE[0], top + y*(SIZE[1] - top + 22))))
    return curves

def jacket(row):
    key, lines = row["key"], row["titleLines"]
    color, title_color, foil = PALETTES[row["palette"]]
    assert color == row["clothHex"]
    base = textile(color, key)
    # Light touch foil engraving with distinct work-specific curves, no badge or publisher mark.
    f, size = fitted_title(lines)
    y = 67
    step = round(size*1.01)
    title_bottom = y + step*(len(lines)-1) + f.getbbox(lines[-1])[3]
    top = max(315, title_bottom + 35)
    scale = 3
    overlay = Image.new("RGBA", (SIZE[0]*scale, SIZE[1]*scale))
    draw = ImageDraw.Draw(overlay)
    crgb = tuple(int(v) for v in rgb(foil))
    for index, points in enumerate(fold_lines(row["pattern"], key, top)):
        n = index / 41
        opacity = round(92 + 94 * math.sin(math.pi*(.05 + .9*n)))
        draw.line([(round(x*scale),round(y*scale)) for x,y in points], fill=(*crgb,opacity), width=4)
    overlay = overlay.resize(SIZE, Image.Resampling.LANCZOS)
    # Keep even closed orbit contours below the title when their radius grows.
    overlay.paste((0,0,0,0),(0,0,SIZE[0],top-3))
    base = Image.alpha_composite(base.convert("RGBA"),overlay)
    # Printed cloth title; tiny grain shows through the ink rather than faux glossy embossing.
    ink = Image.new("L",SIZE)
    d=ImageDraw.Draw(ink)
    for index, line in enumerate(lines):
        d.text((65,y+index*step),line,fill=255,font=f,anchor="lt",stroke_width=0)
    ink_array=np.array(ink,dtype=np.float32)
    rng=np.random.default_rng(seed_for(key)+17)
    ink_array=(ink_array * np.clip(rng.normal(.955,.016,ink_array.shape),.88,1)).astype("uint8")
    text=Image.new("RGBA",SIZE,tuple(int(v) for v in rgb(title_color))+(255,))
    text.putalpha(Image.fromarray(ink_array))
    base=Image.alpha_composite(base,text).convert("RGB")
    return base

def cover(front, row):
    # One straight-on board, subtly curved cloth-covered spine and tiny
    # fabric bookmark. Avoid double-modelled boards on the texture itself.
    w,h=720,1080
    bx,by,bw,bh=26,15,668,1008
    result=Image.new("RGBA",(w,h))
    color=rgb(PALETTES[row["palette"]][0])
    d=ImageDraw.Draw(result)
    # bookmark falls close to the spine, solid satin, no floating fake shadow
    ribbon=tuple(np.clip(color*.72,0,255).astype(int))+(255,)
    d.polygon([(bx+24,by+bh-8),(bx+43,by+bh-8),(bx+43,1066),(bx+34,1058),(bx+24,1068)],fill=ribbon)
    face=front.resize((bw,bh),Image.Resampling.LANCZOS)
    pixels=np.array(face,dtype=np.float32)
    yy,xx=np.mgrid[:bh,:bw]
    # Spine bulge then stitched hinge, restrained board edge catches.
    light=(.12*np.exp(-((xx-8)/7)**2)-.11*np.exp(-((xx-36)/6)**2)
           +.035*np.exp(-((xx-45)/5)**2)-.045*np.exp(-((xx-(bw-2))/5)**2)
           +.030*np.exp(-((yy-1)/5)**2)-.035*np.exp(-((yy-(bh-2))/5)**2))
    pixels=np.clip(pixels*(1+light[:,:,None])+light[:,:,None]*20,0,255).astype("uint8")
    board=Image.fromarray(pixels).convert("RGBA")
    mask=Image.new("L",(bw*2,bh*2))
    md=ImageDraw.Draw(mask)
    md.rounded_rectangle((0,0,bw*2-1,bh*2-1),radius=7,fill=255)
    board.putalpha(mask.resize((bw,bh),Image.Resampling.LANCZOS))
    result.alpha_composite(board,(bx,by))
    # Indexed RGBA is efficient for this narrow cloth palette and remains
    # natively decodable by both iOS and Android.
    indexed = result.quantize(colors=240,method=Image.Quantize.FASTOCTREE,dither=Image.Dither.NONE)
    palette = bytearray(indexed.palette.palette)
    for i in range(3, len(palette), 4):
        if palette[i] >= 250:
            palette[i] = 255
    indexed.putpalette(bytes(palette), rawmode="RGBA")
    return indexed

def run(args):
    catalog=json.loads((PACK/"catalog.json").read_text())
    entries=[e for e in catalog["generated"] if not args.only or e["key"]==args.only]
    if not entries:
        raise ValueError("Unknown jacket key")
    keys=[e["key"] for e in catalog["existing"]+catalog["generated"]]
    assert len(keys)==len(set(keys))
    aliases=[a for e in catalog["existing"]+catalog["generated"] for a in e["aliases"]]
    assert len(aliases)==len(set(aliases)), "An edition cannot name two artworks."
    for entry in entries:
        front=jacket(entry)
        front.save(PACK/"textures"/(entry["key"]+".jpg"),quality=91,subsampling=0,optimize=True)
        cover(front,entry).save(PACK/"covers"/(entry["key"]+".png"),optimize=True)
        print(entry["key"])
    if args.contact_sheet:
        thumb=Image.new("RGB",(7*180,math.ceil(len(entries)/7)*285),(26,27,27))
        d=ImageDraw.Draw(thumb)
        for i,e in enumerate(entries):
            im=Image.open(PACK/"covers"/(e["key"]+".png")).convert("RGBA")
            im.thumbnail((165,248))
            row,col=divmod(i,7)
            thumb.paste(im,(col*180+(180-im.width)//2,row*285+4),im)
            d.text((col*180+7,row*285+258),e["key"][:25],fill="#d4d0c8")
        thumb.save(args.contact_sheet,quality=92)
if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--only")
    parser.add_argument("--contact-sheet",type=Path)
    run(parser.parse_args())
