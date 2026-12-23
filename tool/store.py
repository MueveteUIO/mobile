# /// script
# requires-python = ">=3.12"
# dependencies = ["pillow>=12", "shapely>=2.1"]
# ///
"""Draws the store pictures from docs/capturas.

    uv run tool/store.py             write the files
    uv run tool/store.py preview.png only a contact sheet

The screenshots are one long poster cut in pieces: a bus line runs through all
of them and stops under each title, in the order of a trip.
"""

import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

from brand import BLUE, RED, ROOT, SUN, WHITE, shapes

OUT = Path("android/fastlane/metadata/android/es-419/images")
# Screenshot, title, and how much of its top is left out (0-1): at least the
# status bar, which the rounded corners would cut.
BAR = 0.022
SHOTS = [
    ("inicio", "Di a\ndónde vas", 0.24),
    ("rutas", "Compara tiempo\ny pasaje", BAR),
    ("viaje", "Te avisa dónde\nbajarte", BAR),
    ("alcance", "Mira hasta\ndónde llegas", BAR),
    ("linea", "198 líneas\ncon su horario", BAR),
    ("planes", "Sabe a qué\nhora sales", BAR),
]
W, H = 1080, 1920
MARGIN = 96
LINE_Y, LINE_W = 470, 22
PHONE_W, PHONE_Y, PHONE_R = W - 2 * MARGIN, 590, 56
SS = 2


def font(name, size):
    return ImageFont.truetype(ROOT / f"assets/fonts/{name}.ttf", size)


def line(draw, points, width, color):
    """Round ends and corners, as on a transit map."""
    draw.line(points, fill=color, width=width)
    r = width / 2
    for x, y in points:
        draw.ellipse((x - r, y - r, x + r, y + r), fill=color)


def poster():
    n = len(SHOTS)
    img = Image.new("RGB", (W * n, H), BLUE)
    # The line, drawn larger and reduced so its slopes come out smooth.
    band = Image.new("RGB", (W * n * SS, 260 * SS), BLUE)
    draw = ImageDraw.Draw(band)
    y0, rise = 190, 110
    points = [(MARGIN, y0)]
    for i in range(1, n):
        x = i * W
        # It climbs and comes down across each cut, like the Pichincha.
        points += [(x - 150, y0), (x - 150 + rise, y0 - rise), (x - 40, y0 - rise), (x - 40 + rise, y0)]
    points.append((W * n, y0))
    line(draw, [(x * SS, y * SS) for x, y in points], LINE_W * SS, WHITE)
    for i in range(n):
        x = i * W + MARGIN + 24
        for r, c in ((34, WHITE), (18, RED)):
            draw.ellipse([v * SS for v in (x - r, y0 - r, x + r, y0 + r)], fill=c)
    img.paste(band.resize((W * n, 260), Image.LANCZOS), (0, LINE_Y - y0))

    draw = ImageDraw.Draw(img)
    title = font("BarlowCondensed-Bold", 148)
    for i, (name, text, skip) in enumerate(SHOTS):
        x = i * W + MARGIN
        draw.multiline_text((x, 84), text, font=title, fill=WHITE, spacing=6)
        shot = Image.open(ROOT / f"docs/capturas/{name}.webp").convert("RGB")
        shot = shot.crop((0, round(shot.height * skip), *shot.size))
        shot = shot.resize((PHONE_W, round(shot.height * PHONE_W / shot.width)), Image.LANCZOS)
        mask = Image.new("L", (shot.width * SS, shot.height * SS), 0)
        ImageDraw.Draw(mask).rounded_rectangle((0, 0, *mask.size), PHONE_R * SS, fill=255)
        img.paste(shot, (x, PHONE_Y), mask.resize(shot.size, Image.LANCZOS))
    return img


def feature():
    """1024 x 500. Play may cover the middle with a button and trims the edges."""
    w, h = 1024 * SS, 500 * SS
    img = Image.new("RGB", (w, h), BLUE)
    draw = ImageDraw.Draw(img)
    k, dx, dy = 7.0 * SS, 380 * SS, -112 * SS
    for name, g, color in shapes():
        for part in getattr(g, "geoms", [g]):
            draw.polygon([(x * k + dx, y * k + dy) for x, y in part.exterior.coords], fill=color)
            for hole in part.interiors:
                draw.polygon([(x * k + dx, y * k + dy) for x, y in hole.coords], fill=BLUE)
    draw.text((72 * SS, 118 * SS), "MuéveteUIO", font=font("BarlowCondensed-ExtraBold", 104 * SS), fill=WHITE)
    draw.multiline_text(
        (76 * SS, 248 * SS), "Quito en bus,\nde puerta a puerta", font=font("BarlowCondensed-Medium", 44 * SS), fill=SUN,
        spacing=6 * SS,
    )
    return img.resize((1024, 500), Image.LANCZOS)


def main():
    out = ROOT / OUT
    (out / "phoneScreenshots").mkdir(parents=True, exist_ok=True)
    long = poster()
    for i, (name, *_) in enumerate(SHOTS):
        piece = long.crop((i * W, 0, (i + 1) * W, H))
        piece.save(out / f"phoneScreenshots/{i + 1}_{name}.png", optimize=True)
    feature().save(out / "featureGraphic.png", optimize=True)
    Image.open(ROOT / "docs/brand/icon_play_store_512.png").save(out / "icon.png", optimize=True)


def preview(target):
    long = poster()
    long = long.resize((long.width // 3, long.height // 3), Image.LANCZOS)
    sheet = Image.new("RGB", (long.width, long.height + 520), "#DDDDDD")
    for i in range(len(SHOTS)):
        x = i * W // 3
        sheet.paste(long.crop((x, 0, x + W // 3 - 8, long.height)), (x, 0))
    sheet.paste(feature(), (0, long.height + 10))
    sheet.save(target)


if __name__ == "__main__":
    preview(sys.argv[1]) if len(sys.argv) > 1 else main()
