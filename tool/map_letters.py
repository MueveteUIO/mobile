# /// script
# requires-python = ">=3.12"
# dependencies = ["fonttools>=4.60", "numpy>=2.3"]
# ///
"""Draws the letters and pictograms of the map: assets/map/letras and
assets/map/signos.

    uv run tool/map_letters.py [flutter folder]

The map engine cannot read a font file. It wants each letter as a small picture
of distances to its edge (SDF), so it can draw it at any size and angle and with
a halo: https://github.com/mapbox/sdf-glyph-foundry. These come from the app's
own typefaces, so the city is written in the same hand as the screens, and the
pictograms are the ones the search uses (Material Icons, Apache 2.0).
"""

import json
import re
import shutil
import struct
import sys
import zlib
from pathlib import Path

import numpy as np
from fontTools.pens.basePen import BasePen
from fontTools.ttLib import TTFont

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "assets" / "map"
EM, BUFFER, RADIUS, CUTOFF = 24, 3, 8, 0.25  # what the engine's shaders expect
# From the line the engine writes on to the middle of a capital letter.
ASCENT = 25

# Each typeface, and who writes its numbers: like on the screens, never with the
# slashed zero of Atkinson.
FONTS = {
    "AtkinsonHyperlegible-Regular": "BarlowCondensed-Medium", "AtkinsonHyperlegible-Bold": "BarlowCondensed-SemiBold",
    "BarlowCondensed-Medium": "BarlowCondensed-Medium", "BarlowCondensed-SemiBold": "BarlowCondensed-SemiBold",
}
# Spanish and Quechua names, foreign ones and typographic marks.
RANGES = [(0, 255), (256, 511), (8192, 8447)]

SIGNS = {
    "airport": "flight_rounded", "attraction": "photo_camera_rounded", "church": "church_rounded",
    "clinic": "medical_services_rounded", "college": "school_rounded", "embassy": "flag_rounded",
    "hospital": "local_hospital_rounded", "mall": "local_mall_rounded", "market": "storefront_rounded",
    "museum": "museum_rounded", "park": "park_rounded", "peak": "landscape_rounded", "plaza": "nature_people_rounded",
    "school": "menu_book_rounded", "stadium": "stadium_rounded", "terminal": "directions_bus_rounded",
    "theatre": "theater_comedy_rounded", "town_hall": "account_balance_rounded", "viewpoint": "visibility_rounded",
}
SIGN = 15  # dp


class Edges(BasePen):
    """The outline of a glyph as straight pieces."""

    def __init__(self, glyphs):
        super().__init__(glyphs)
        self.out = []

    def _moveTo(self, p):
        self.first = p

    def _lineTo(self, p):
        self.out.append((self._getCurrentPoint(), p))

    def _curveToOne(self, b, c, d):
        a = self._getCurrentPoint()
        last = a
        for i in range(1, 13):
            t, u = i / 12, 1 - i / 12
            p = tuple(u**3 * a[k] + 3 * u * u * t * b[k] + 3 * u * t * t * c[k] + t**3 * d[k] for k in (0, 1))
            self.out.append((last, p))
            last = p

    def _closePath(self):
        if self._getCurrentPoint() != self.first:
            self.out.append((self._getCurrentPoint(), self.first))


def picture(edges, left, top, width, height):
    """Distances to the outline, one byte per pixel; y goes up in [edges]."""
    x = left - BUFFER + np.arange(width + 2 * BUFFER) + 0.5
    y = top + BUFFER - np.arange(height + 2 * BUFFER) - 0.5
    px, py = (g.reshape(-1, 1) for g in np.meshgrid(x, y))
    e = np.array(edges, float)
    ax, ay, bx, by = e[:, 0, 0], e[:, 0, 1], e[:, 1, 0], e[:, 1, 1]
    dx, dy = bx - ax, by - ay
    t = np.clip(((px - ax) * dx + (py - ay) * dy) / np.maximum(dx * dx + dy * dy, 1e-12), 0, 1)
    far = np.sqrt(((px - ax - t * dx) ** 2 + (py - ay - t * dy) ** 2).min(1))
    side = (px - ax) * dy - (py - ay) * dx
    turns = ((ay <= py) & (by > py) & (side < 0)).sum(1) - ((ay > py) & (by <= py) & (side > 0)).sum(1)
    far = np.where(turns != 0, -far, far)
    return np.clip(np.round(255 * (1 - far / RADIUS - CUTOFF)), 0, 255).astype(np.uint8)


def outline(glyphs, name, scale):
    pen = Edges(glyphs)
    glyphs[name].draw(pen)
    return [((a[0] * scale, a[1] * scale), (b[0] * scale, b[1] * scale)) for a, b in pen.out if a != b]


def box(edges):
    xs, ys = [p[0] for e in edges for p in e], [p[1] for e in edges for p in e]
    left, top = int(np.floor(min(xs))), int(np.ceil(max(ys)))
    return left, top, int(np.ceil(max(xs))) - left, top - int(np.floor(min(ys)))


def varint(n):
    out = bytearray()
    while n > 127:
        out.append(n & 127 | 128)
        n >>= 7
    return bytes(out) + bytes([n])


def number(field, n):
    return varint(field << 3) + varint(n)


def signed(field, n):
    return number(field, n << 1 if n >= 0 else (-n << 1) - 1)


def data(field, body):
    return varint(field << 3 | 2) + varint(len(body)) + body


def opened(name):
    font = TTFont(ROOT / "assets" / "fonts" / f"{name}.ttf")
    return font.getGlyphSet(), font.getBestCmap(), EM / font["head"].unitsPerEm


def letters(name, numbers):
    """The pictures of a font, 256 characters to a file."""
    words, digits = opened(name), opened(numbers)
    for first, last in RANGES:
        body = data(1, name.encode()) + data(2, f"{first}-{last}".encode())
        for code in range(first, last + 1):
            glyphs, cmap, scale = digits if chr(code) in "0123456789" else words
            if code not in cmap or code < 32:
                continue
            g = number(1, code)
            edges = outline(glyphs, cmap[code], scale)
            left, top, width, height = box(edges) if edges else (0, ASCENT, 0, 0)
            if edges:
                g += data(2, picture(edges, left, top, width, height).tobytes())
            g += number(3, width) + number(4, height) + signed(5, left) + signed(6, top - ASCENT)
            body += data(3, g + number(7, round(glyphs[cmap[code]].width * scale)))
        file = OUT / "letras" / name / f"{first}-{last}.pbf"
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_bytes(data(1, body))


def badge(ratio):
    """The plate of a line's name: it stretches, its corners do not."""
    w, h, r = 20 * ratio, 16 * ratio, 4 * ratio
    corners = ((w - r, h - r, 0), (r, h - r, 90), (r, r, 180), (w - r, r, 270))
    pts = [
        (x + r * np.cos(np.radians(a + d)), y + r * np.sin(np.radians(a + d)))
        for x, y, a in corners for d in range(0, 91, 9)
    ]
    return list(zip(pts, [*pts[1:], pts[0]])), (0, h, w, h)


def png(pixels):
    h, w = pixels.shape
    rgba = np.zeros((h, w, 4), np.uint8)
    rgba[..., 3] = pixels
    rows = b"".join(b"\0" + r.tobytes() for r in rgba)
    out = b"\x89PNG\r\n\x1a\n"
    for kind, body in ((b"IHDR", struct.pack(">2I5B", w, h, 8, 6, 0, 0, 0)), (b"IDAT", zlib.compress(rows, 9)), (b"IEND", b"")):
        out += struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))
    return out


def signs(flutter):
    """The pictograms, all in one picture, at the two densities the engine asks."""
    codes = (flutter / "packages/flutter/lib/src/material/icons.dart").read_text(encoding="utf-8")
    font = TTFont(next((flutter / "bin/cache/artifacts/material_fonts").glob("[Mm]aterial[Ii]cons-*.otf")))
    glyphs, cmap = font.getGlyphSet(), font.getBestCmap()
    for ratio, suffix in ((1, ""), (2, "@2x")):
        scale = SIGN * ratio / font["head"].unitsPerEm
        cells = {"plate": badge(ratio)}
        for sign, icon in SIGNS.items():
            code = int(re.search(rf"IconData {icon} = IconData\((0x\w+)", codes)[1], 16)
            edges = outline(glyphs, cmap[code], scale)
            cells[sign] = edges, box(edges)
        index, x = {}, 0
        tall = max(b[3] for _, b in cells.values()) + 2 * BUFFER
        sheet = np.zeros((tall, sum(b[2] + 2 * BUFFER for _, b in cells.values())), np.uint8)
        for sign, (edges, (left, top, w, h)) in cells.items():
            size = w + 2 * BUFFER, h + 2 * BUFFER
            sheet[: size[1], x : x + size[0]] = picture(edges, left, top, w, h).reshape(size[1], size[0])
            index[sign] = {"x": x, "y": 0, "width": size[0], "height": size[1], "pixelRatio": ratio, "sdf": True}
            if sign == "plate":
                index[sign] |= {
                    "stretchX": [[8 * ratio + BUFFER, 12 * ratio + BUFFER]],
                    "stretchY": [[6 * ratio + BUFFER, 10 * ratio + BUFFER]],
                    "content": [4 * ratio + BUFFER, 1 * ratio + BUFFER, 16 * ratio + BUFFER, 15 * ratio + BUFFER],
                }
            x += size[0]
        (OUT / f"signos{suffix}.png").write_bytes(png(sheet))
        (OUT / f"signos{suffix}.json").write_text(json.dumps(index, separators=(",", ":")) + "\n", encoding="utf-8", newline="\n")


def main(flutter):
    shutil.rmtree(OUT / "letras", ignore_errors=True)
    for name, numbers in FONTS.items():
        letters(name, numbers)
    signs(flutter)
    files = [f for f in OUT.rglob("*") if f.suffix != ".pmtiles" and f.is_file()]
    print(f"{len(files)} archivos, {sum(f.stat().st_size for f in files) / 1024:.0f} KB")


if __name__ == "__main__":
    main(Path(sys.argv[1]) if len(sys.argv) > 1 else Path(shutil.which("flutter")).resolve().parents[1])
