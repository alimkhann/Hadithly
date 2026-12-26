#!/usr/bin/env python3
"""Adapt the existing authored iOS icon art to Android's 108dp adaptive layer.

A 72dp central square survives the launcher crop; reflected overscan extends
photography without altering the artwork. The combined design intentionally
uses a single image layer so the typography stays registered to the original.
"""
from pathlib import Path

from PIL import Image, ImageOps

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "ios/Hadithly/Resources/Assets.xcassets"
DEST = ROOT / "android/app/src/main/res/drawable-nodpi"
SIZE, CENTER = 432, 288
MARGIN = (SIZE - CENTER) // 2

for name, slug in (
    ("ErgChebbi", "erg_chebbi"),
    ("AlAhsa", "al_ahsa"),
    ("Petra", "petra"),
    ("Sinai", "sinai"),
    ("MusandamCoast", "musandam"),
):
    key = "Hadithly" + name
    artwork = Image.open(SOURCE / (key + ".appiconset") / (key + ".png"))
    artwork = artwork.convert("RGB").resize((CENTER, CENTER), Image.Resampling.LANCZOS)
    horizontal = Image.new("RGB", (SIZE, CENTER))
    horizontal.paste(artwork, (MARGIN, 0))
    horizontal.paste(ImageOps.mirror(artwork.crop((0, 0, MARGIN, CENTER))), (0, 0))
    horizontal.paste(ImageOps.mirror(artwork.crop((CENTER - MARGIN, 0, CENTER, CENTER))), (MARGIN + CENTER, 0))
    layer = Image.new("RGB", (SIZE, SIZE))
    layer.paste(horizontal, (0, MARGIN))
    layer.paste(ImageOps.flip(horizontal.crop((0, 0, SIZE, MARGIN))), (0, 0))
    layer.paste(ImageOps.flip(horizontal.crop((0, CENTER - MARGIN, SIZE, CENTER))), (0, MARGIN + CENTER))
    layer.save(DEST / ("app_icon_" + slug + ".jpg"), quality=93, optimize=True)
