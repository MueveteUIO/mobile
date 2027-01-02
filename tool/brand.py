# /// script
# requires-python = ">=3.12"
# dependencies = ["pillow>=12", "shapely>=2.1"]
# ///
"""Draws the MuéveteUIO mark and every icon made from it.

    uv run tool/brand.py            write the files
    uv run tool/brand.py preview.png  only a contact sheet

The mark is a route in the 45° geometry of a transit map: it climbs the
Pichincha, passes in front of the sun that the equator cuts in two, and ends at
a stop. Units are the 108 dp canvas of an Android adaptive icon.
"""

import json
import sys
from pathlib import Path

from PIL import Image, ImageDraw
from shapely.geometry import LineString, Point, Polygon, box

ROOT = Path(__file__).resolve().parent.parent
BLUE, WHITE, RED, SUN = "#1C4396", "#FFFFFF", "#B5141B", "#FFD66B"

BASE = 68.5
ROUTE = [(24, BASE), (30, BASE), (43, 55.5), (48.5, 61), (61, 48.5), (76, 63.5)]
STOP = (78, 65.5)
WIDTH, GAP = 7, 2.4
SUN_AT, SUN_R, EQUATOR, EQUATOR_GAP = (57, 46.5), 17, 39.5, 1.1
RING, CENTER = 9, 5.2
DRAW, SPLASH = 620, 800  # ms


def shapes():
    """(name, geometry, color) from back to front, as real cut-outs: the same
    paths work in color, in one ink and on any background."""
    route = LineString(ROUTE)
    ground = Polygon([(0, BASE), *ROUTE[1:-1], (90, 77.5), (108, 108), (0, 108)])
    stop = Point(STOP)
    sun = Point(SUN_AT).buffer(SUN_R, 48)
    sun -= ground.union(route.buffer(WIDTH / 2 + GAP, 24))
    sun -= box(0, EQUATOR - EQUATOR_GAP, 108, EQUATOR + EQUATOR_GAP)
    center = stop.buffer(CENTER, 32)
    line = route.buffer(WIDTH / 2, 24).union(stop.buffer(RING, 32)) - center
    return [("sun", sun, SUN), ("route", line, WHITE), ("stop", center, RED)]


def path(geometry):
    out = []
    for part in getattr(geometry, "geoms", [geometry]):
        for ring in [part.exterior, *part.interiors]:
            points = " ".join(f"{x:.2f},{y:.2f}" for x, y in ring.simplify(0.01).coords[:-1])
            out.append(f"M{points}Z")
    return "".join(out)


def svg(background=True, ink=None, view="0 0 108 108"):
    body = f'<path fill="{BLUE}" d="M0 0h108v108H0z"/>' if background else ""
    for name, g, color in shapes():
        if ink and name == "stop":
            continue  # in one ink the stop is a hole
        body += f'<path fill="{ink or color}" fill-rule="evenodd" d="{path(g)}"/>'
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{view}">{body}</svg>\n'


def vector(ink=None, size=108):
    body = "".join(
        f'        <path android:fillType="evenOdd" android:fillColor="{ink or c}"\n'
        f'            android:pathData="{path(g)}" />\n'
        for name, g, c in shapes()
        if not (ink and name == "stop")
    )
    return (
        '<?xml version="1.0" encoding="utf-8"?>\n'
        "<!-- Written by tool/brand.py. -->\n"
        '<vector xmlns:android="http://schemas.android.com/apk/res/android"\n'
        f'    android:width="{size}dp" android:height="{size}dp"\n'
        '    android:viewportWidth="108" android:viewportHeight="108">\n'
        # Launchers and the splash screen cut a circle of 33 around the center.
        '    <group android:pivotX="54" android:pivotY="54"\n'
        '        android:scaleX="0.88" android:scaleY="0.88">\n'
        f"{body}    </group>\n</vector>\n"
    )


def status_icon():
    """24 dp, one ink and no margin: Android tints it in the status bar."""
    body = "".join(
        f'        <path android:fillType="evenOdd" android:fillColor="#FFFFFF"\n'
        f'            android:pathData="{path(g)}" />\n'
        for name, g, _ in shapes()
        if name != "stop"
    )
    return (
        '<?xml version="1.0" encoding="utf-8"?>\n'
        "<!-- Written by tool/brand.py. -->\n"
        '<vector xmlns:android="http://schemas.android.com/apk/res/android"\n'
        '    android:width="24dp" android:height="24dp"\n'
        '    android:viewportWidth="70" android:viewportHeight="70">\n'
        '    <group android:translateX="-18.75" android:translateY="-17">\n'
        f"{body}    </group>\n</vector>\n"
    )


def splash():
    """The start of the app from Android 12: the route draws itself and ends at
    its stop. Its last frame is the mark."""
    route = "M" + " ".join(f"{x:g},{y:g}" for x, y in ROUTE)
    disc = lambda r: f"M{STOP[0] - r:g},{STOP[1]:g}a{r:g},{r:g} 0 1 0 {2 * r:g},0a{r:g},{r:g} 0 1 0 {-2 * r:g},0Z"  # noqa: E731
    sun = next(g for name, g, _ in shapes() if name == "sun")
    grow = "".join(
        f"""
                <objectAnimator android:propertyName="scale{axis}"
                    android:valueFrom="0" android:valueTo="1" android:valueType="floatType"
                    android:startOffset="{DRAW - 140}" android:duration="{SPLASH - DRAW + 140}"
                    android:interpolator="@android:interpolator/overshoot" />"""
        for axis in "XY"
    )
    return f"""<?xml version="1.0" encoding="utf-8"?>
<!-- Written by tool/brand.py. -->
<animated-vector xmlns:android="http://schemas.android.com/apk/res/android"
    xmlns:aapt="http://schemas.android.com/aapt">
    <aapt:attr name="android:drawable">
        <vector android:width="108dp" android:height="108dp"
            android:viewportWidth="108" android:viewportHeight="108">
            <group android:pivotX="54" android:pivotY="54"
                android:scaleX="0.88" android:scaleY="0.88">
                <path android:fillColor="{SUN}"
                    android:pathData="{path(sun)}" />
                <path android:name="route" android:pathData="{route}"
                    android:strokeColor="{WHITE}" android:strokeWidth="{WIDTH}"
                    android:strokeLineCap="round" android:strokeLineJoin="round"
                    android:trimPathEnd="0" />
                <group android:name="stop" android:pivotX="{STOP[0]}" android:pivotY="{STOP[1]}"
                    android:scaleX="0" android:scaleY="0">
                    <path android:fillColor="{WHITE}" android:pathData="{disc(RING)}" />
                    <path android:fillColor="{RED}" android:pathData="{disc(CENTER)}" />
                </group>
            </group>
        </vector>
    </aapt:attr>
    <target android:name="route">
        <aapt:attr name="android:animation">
            <objectAnimator android:propertyName="trimPathEnd"
                android:valueFrom="0" android:valueTo="1" android:valueType="floatType"
                android:duration="{DRAW}"
                android:interpolator="@android:interpolator/fast_out_slow_in" />
        </aapt:attr>
    </target>
    <target android:name="stop">
        <aapt:attr name="android:animation">
            <set>{grow}
            </set>
        </aapt:attr>
    </target>
</animated-vector>
"""


def dart():
    """The measures the app needs to draw the mark by itself."""
    at = lambda p: f"Offset({p[0]:g}, {p[1]:g})"  # noqa: E731
    points = "".join(f"    {at(p)},\n" for p in ROUTE)
    return f"""// Written by tool/brand.py.
import 'dart:ui';

/// The mark on its canvas of 108.
abstract final class MarkShape {{
  static const route = [
{points}  ];
  static const stop = {at(STOP)};
  static const sun = {at(SUN_AT)};
  static const double width = {WIDTH:g};
  static const double gap = {GAP:g};
  static const double ring = {RING:g};
  static const double center = {CENTER:g};
  static const double sunRadius = {SUN_R:g};
  static const double equator = {EQUATOR:g};
  static const double equatorGap = {EQUATOR_GAP:g};
}}
"""


def raster(size, zoom=1.0, radius=0.0):
    """The icon on blue. [zoom] fills more of a square that nobody will mask."""
    ss = 8 if size < 200 else 4
    n = size * ss
    k = n / 108 * zoom
    img = Image.new("RGB", (n, n), BLUE)
    draw = ImageDraw.Draw(img)
    at = lambda ring: [((x - 54) * k + n / 2, (y - 54) * k + n / 2) for x, y in ring.coords]  # noqa: E731
    for _, g, color in shapes():
        for part in getattr(g, "geoms", [g]):
            draw.polygon(at(part.exterior), fill=color)
            for hole in part.interiors:
                draw.polygon(at(hole), fill=BLUE)
    img = img.resize((size, size), Image.LANCZOS)
    if radius:
        mask = Image.new("L", (n, n), 0)
        ImageDraw.Draw(mask).rounded_rectangle((0, 0, n, n), radius * n, fill=255)
        img.putalpha(mask.resize((size, size), Image.LANCZOS))
    return img


def write(target, content):
    target = ROOT / target
    target.parent.mkdir(parents=True, exist_ok=True)
    if isinstance(content, str):
        target.write_text(content, encoding="utf-8", newline="\n")
    else:
        content.save(target, optimize=True)


def main():
    res = "android/app/src/main/res"
    write("docs/brand/mark.svg", svg())
    write("docs/brand/mark-transparent.svg", svg(background=False, view="20 24 70 56"))
    write("docs/brand/mark-mono.svg", svg(background=False, ink="currentColor", view="20 24 70 56"))
    write("docs/brand/icon_master_1024.png", raster(1024, 1.35))
    write("docs/brand/icon_play_store_512.png", raster(512, 1.35))
    write(f"{res}/drawable/ic_launcher_foreground.xml", vector())
    write(f"{res}/drawable/ic_launcher_monochrome.xml", vector(ink="#FFFFFF"))
    write(f"{res}/drawable/splash_mark.xml", vector(size=240))
    write(f"{res}/drawable/splash_trip.xml", splash())
    write(f"{res}/drawable/ic_stat_trip.xml", status_icon())
    write("lib/core/brand/mark_shape.dart", dart())
    # Launchers before Android 8 do not know adaptive icons.
    for name, f in [("m", 1), ("h", 1.5), ("xh", 2), ("xxh", 3), ("xxxh", 4)]:
        write(f"{res}/mipmap-{name}dpi/ic_launcher.png", raster(int(48 * f), 1.35))
    ios = ROOT / "ios/Runner/Assets.xcassets/AppIcon.appiconset"
    for image in json.loads((ios / "Contents.json").read_text())["images"]:
        side = float(image["size"].split("x")[0]) * int(image["scale"][0])
        write(ios.relative_to(ROOT) / image["filename"], raster(int(side), 1.35))
    # On the same blue as LaunchScreen.storyboard, as the splash of Android.
    launch = "ios/Runner/Assets.xcassets/LaunchImage.imageset/LaunchImage"
    for name, f in [("", 1), ("@2x", 2), ("@3x", 3)]:
        write(f"{launch}{name}.png", raster(240 * f))


def preview(target):
    sheet = Image.new("RGB", (1180, 560), "#DDDDDD")
    x = 24
    for size in (512, 192, 96, 48, 24):
        icon = raster(size, 1.35, 0.22)
        sheet.paste(icon, (x, 24), icon)
        x += size + 24
    sheet.save(target)


if __name__ == "__main__":
    preview(sys.argv[1]) if len(sys.argv) > 1 else main()
