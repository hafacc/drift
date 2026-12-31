"""Draw Drift's flat launcher icon and write every file made from it.

The icon is a wall air conditioner on the app's blue, with three streams of air
fanning out below it. Shapes live in the adaptive icon's 108-unit canvas and stay
inside its 66-unit safe circle, so any launcher mask keeps them whole.

Writes, relative to the repository root:

- the Android adaptive icon's background, foreground and monochrome (themed icon)
  layers as vector drawables in ``android/app/src/main/res/drawable``;
- the Play Store icon, ``android/store/icon.png`` (512px, full bleed, Play rounds it
  itself; git-ignored);
- the site's ``icon.svg``, 32px ``favicon.png`` and 180px ``apple-touch-icon.png``.

The monochrome layer uses a few levels of opacity, since a themed icon tints
everything one color and opacity is all that tells the parts apart.

PNGs are rendered with headless Google Chrome. Usage::

    python3 android/tools/makeicon.py
"""

import math
import subprocess
import tempfile
from dataclasses import dataclass
from pathlib import Path
from typing import Literal

ROOT = Path(__file__).resolve().parents[2]
RES = ROOT / "android/app/src/main/res/drawable"
PLAY_ICON = ROOT / "android/store/icon.png"
SITE_STATIC = ROOT / "site/static"
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"

CANVAS = 108
# the part of the canvas a launcher shows, before masking
VISIBLE = 72

BLUE_TOP = "#3D7BEB"
BLUE_BOTTOM = "#2557C9"
WHITE = "#FFFFFF"
LIP = "#D5E1F5"
SLOT = "#24479E"
LED = "#0A7AFF"


@dataclass(frozen=True)
class Shape:
    """One filled or stroked path of a layer."""

    path: str
    color: str
    alpha: float = 1.0
    stroke_width: float | None = None
    fill_rule: Literal["nonzero", "evenodd"] = "nonzero"


def number(value: float) -> str:
    """Format a coordinate without trailing zeros."""
    return f"{value:.2f}".rstrip("0").rstrip(".")


def rounded_rect(
    left: float, top: float, right: float, bottom: float, top_radius: float, bottom_radius: float
) -> str:
    """Path of a rectangle whose top and bottom corners have their own radii."""
    tr, br = top_radius, bottom_radius
    parts = [
        f"M{number(left + tr)},{number(top)}",
        f"H{number(right - tr)}",
        f"A{number(tr)},{number(tr)} 0 0 1 {number(right)},{number(top + tr)}" if tr else "",
        f"V{number(bottom - br)}",
        f"A{number(br)},{number(br)} 0 0 1 {number(right - br)},{number(bottom)}" if br else "",
        f"H{number(left + br)}",
        f"A{number(br)},{number(br)} 0 0 1 {number(left)},{number(bottom - br)}" if br else "",
        f"V{number(top + tr)}",
        f"A{number(tr)},{number(tr)} 0 0 1 {number(left + tr)},{number(top)}" if tr else "",
        "Z",
    ]
    return "".join(parts)


def circle(center_x: float, center_y: float, radius: float) -> str:
    """Path of a circle."""
    return (
        f"M{number(center_x - radius)},{number(center_y)}"
        f"a{number(radius)},{number(radius)} 0 1 0 {number(2 * radius)},0"
        f"a{number(radius)},{number(radius)} 0 1 0 {number(-2 * radius)},0Z"
    )


Point = tuple[float, float]


def split_cubic(points: tuple[Point, Point, Point, Point], at: float) -> tuple[str, str]:
    """Split a cubic Bézier at a parameter into two path strings."""

    def lerp(first: Point, second: Point) -> Point:
        first_x, first_y = first
        second_x, second_y = second
        return (first_x + (second_x - first_x) * at, first_y + (second_y - first_y) * at)

    start, control_a, control_b, end = points
    ab, bc, cd = lerp(start, control_a), lerp(control_a, control_b), lerp(control_b, end)
    abc, bcd = lerp(ab, bc), lerp(bc, cd)
    middle = lerp(abc, bcd)

    def cubic(*curve: Point) -> str:
        (start_x, start_y), *rest = curve
        return f"M{number(start_x)},{number(start_y)}C" + " ".join(
            f"{number(x)},{number(y)}" for x, y in rest
        )

    return cubic(start, ab, abc, middle), cubic(middle, bcd, cd, end)


BODY_LEFT, BODY_RIGHT = 26.5, 81.5
BODY_TOP, BODY_BOTTOM = 32.0, 56.0
BODY_RADIUS = 7.0
LIP_TOP = 48.5
SLOT_PATH = rounded_rect(33, 51.25, 75, 53.75, 1.25, 1.25)
LED_PATH = circle(72.5, 40.5, 1.7)
TOP_FACE = rounded_rect(BODY_LEFT, BODY_TOP, BODY_RIGHT, LIP_TOP, BODY_RADIUS, 0)
LIP_FACE = rounded_rect(BODY_LEFT, LIP_TOP, BODY_RIGHT, BODY_BOTTOM, 0, BODY_RADIUS)

STREAM_WIDTH = 3.6
# where each stream turns from its near part to its fainter far part
STREAM_SPLIT = 0.56
STREAMS: tuple[tuple[Point, Point, Point, Point], ...] = (
    ((41.5, 61.0), (40.0, 67.0), (38.0, 73.0), (36.0, 79.0)),
    ((54.0, 61.0), (54.0, 67.0), (54.0, 73.0), (54.0, 79.0)),
    ((66.5, 61.0), (68.0, 67.0), (70.0, 73.0), (72.0, 79.0)),
)


def stream_shapes(near_opacity: float, far_opacity: float) -> list[Shape]:
    """Each stream drawn whole at the far opacity, then its near part over it.

    Drawing the near part over the whole stream, rather than two dashes end to end, keeps
    their round caps from overlapping into a brighter spot where they meet. The near part's
    own opacity is set so the two stacked come to ``near_opacity``.
    """
    stacked = round(1 - (1 - near_opacity) / (1 - far_opacity), 2)
    shapes: list[Shape] = []
    for stream in STREAMS:
        near, _ = split_cubic(stream, STREAM_SPLIT)
        whole, _ = split_cubic(stream, 1.0)
        shapes.append(Shape(whole, WHITE, far_opacity, STREAM_WIDTH))
        shapes.append(Shape(near, WHITE, stacked, STREAM_WIDTH))
    return shapes


def foreground() -> list[Shape]:
    """The color foreground: the unit and its air."""
    shapes = [
        Shape(TOP_FACE, WHITE),
        Shape(LIP_FACE, LIP),
        Shape(SLOT_PATH, SLOT),
        Shape(LED_PATH, LED),
    ]
    return shapes + stream_shapes(0.85, 0.45)


def monochrome() -> list[Shape]:
    """The themed foreground: one color, told apart by opacity, slot and light cut out."""
    shapes = [
        Shape(TOP_FACE + LED_PATH, WHITE, 1.0, fill_rule="evenodd"),
        Shape(LIP_FACE + SLOT_PATH, WHITE, 0.6, fill_rule="evenodd"),
    ]
    return shapes + stream_shapes(0.75, 0.35)


def vector_drawable(shapes: list[Shape]) -> str:
    """An Android vector drawable of the shapes on the 108-unit canvas."""
    lines = [
        '<?xml version="1.0" encoding="utf-8"?>',
        '<vector xmlns:android="http://schemas.android.com/apk/res/android"',
        f'    android:width="{CANVAS}dp"',
        f'    android:height="{CANVAS}dp"',
        f'    android:viewportWidth="{CANVAS}"',
        f'    android:viewportHeight="{CANVAS}">',
    ]
    for shape in shapes:
        lines.append("    <path")
        if shape.stroke_width is None:
            lines.append(f'        android:fillColor="{shape.color}"')
            if shape.alpha != 1:
                lines.append(f'        android:fillAlpha="{number(shape.alpha)}"')
            if shape.fill_rule == "evenodd":
                lines.append('        android:fillType="evenOdd"')
        else:
            lines.append(f'        android:strokeColor="{shape.color}"')
            if shape.alpha != 1:
                lines.append(f'        android:strokeAlpha="{number(shape.alpha)}"')
            lines.append(f'        android:strokeWidth="{number(shape.stroke_width)}"')
            lines.append('        android:strokeLineCap="round"')
        lines.append(f'        android:pathData="{shape.path}" />')
    lines.append("</vector>")
    return "\n".join(lines) + "\n"


def background_drawable() -> str:
    """The background layer: the app's blue, a shade deeper toward the bottom."""
    return f"""<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    xmlns:aapt="http://schemas.android.com/aapt"
    android:width="{CANVAS}dp"
    android:height="{CANVAS}dp"
    android:viewportWidth="{CANVAS}"
    android:viewportHeight="{CANVAS}">
    <path android:pathData="M0,0h{CANVAS}v{CANVAS}h-{CANVAS}z">
        <aapt:attr name="android:fillColor">
            <gradient
                android:type="linear"
                android:startX="0"
                android:startY="0"
                android:endX="0"
                android:endY="{CANVAS}"
                android:startColor="{BLUE_TOP}"
                android:endColor="{BLUE_BOTTOM}" />
        </aapt:attr>
    </path>
</vector>
"""


def svg_shapes(shapes: list[Shape]) -> str:
    """SVG elements for the shapes, matching their vector drawable."""
    elements: list[str] = []
    for shape in shapes:
        if shape.stroke_width is None:
            rule = ' fill-rule="evenodd"' if shape.fill_rule == "evenodd" else ""
            opacity = f' fill-opacity="{number(shape.alpha)}"' if shape.alpha != 1 else ""
            elements.append(f'<path d="{shape.path}" fill="{shape.color}"{opacity}{rule}/>')
        else:
            opacity = f' stroke-opacity="{number(shape.alpha)}"' if shape.alpha != 1 else ""
            elements.append(
                f'<path d="{shape.path}" fill="none" stroke="{shape.color}"{opacity}'
                f' stroke-width="{number(shape.stroke_width)}" stroke-linecap="round"/>'
            )
    return "".join(elements)


def svg_background() -> str:
    """SVG defs and rectangle for the background layer."""
    return (
        '<defs><linearGradient id="drift-blue" x1="0" y1="0" x2="0" y2="1">'
        f'<stop offset="0" stop-color="{BLUE_TOP}"/><stop offset="1" stop-color="{BLUE_BOTTOM}"/>'
        f'</linearGradient></defs><rect width="{CANVAS}" height="{CANVAS}" fill="url(#drift-blue)"/>'
    )


def squircle(center: float, radius: float, exponent: float = 5, steps: int = 96) -> str:
    """Path of a superellipse, the rounded square most launchers and iOS use."""
    points: list[str] = []
    for step in range(steps):
        angle = 2 * math.pi * step / steps
        cosine, sine = math.cos(angle), math.sin(angle)
        x = center + radius * math.copysign(abs(cosine) ** (2 / exponent), cosine)
        y = center + radius * math.copysign(abs(sine) ** (2 / exponent), sine)
        points.append(f"{number(x)},{number(y)}")
    return "M" + "L".join(points) + "Z"


def icon_svg(mask: Literal["none", "squircle"]) -> str:
    """The full icon as SVG, cropped to what a launcher shows."""
    offset = (CANVAS - VISIBLE) / 2
    body = svg_background() + svg_shapes(foreground())
    if mask == "squircle":
        body = (
            f'<clipPath id="drift-mask"><path d="{squircle(CANVAS / 2, VISIBLE / 2)}"/></clipPath>'
            f'<g clip-path="url(#drift-mask)">{body}</g>'
        )
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{number(offset)} {number(offset)} '
        f'{VISIBLE} {VISIBLE}">{body}</svg>\n'
    )


def render_png(svg: str, size: int, output: Path) -> None:
    """Render an SVG to a square PNG with headless Chrome."""
    with tempfile.TemporaryDirectory() as directory:
        page = Path(directory) / "icon.html"
        page.write_text(
            "<!doctype html><style>html,body{margin:0;background:transparent}"
            f"svg{{display:block;width:{size}px;height:{size}px}}</style>{svg}"
        )
        subprocess.run(
            [
                CHROME,
                "--headless=new",
                "--hide-scrollbars",
                "--default-background-color=00000000",
                f"--window-size={size},{size}",
                f"--screenshot={output}",
                page.as_uri(),
            ],
            check=True,
            capture_output=True,
        )


def main() -> None:
    """Write the drawables, the Play icon and the site icons."""
    (RES / "ic_launcher_background.xml").write_text(background_drawable())
    (RES / "ic_launcher_foreground.xml").write_text(vector_drawable(foreground()))
    (RES / "ic_launcher_monochrome.xml").write_text(vector_drawable(monochrome()))
    PLAY_ICON.parent.mkdir(parents=True, exist_ok=True)
    render_png(icon_svg("none"), 512, PLAY_ICON)
    (SITE_STATIC / "icon.svg").write_text(icon_svg("squircle"))
    render_png(icon_svg("squircle"), 32, SITE_STATIC / "favicon.png")
    render_png(icon_svg("none"), 180, SITE_STATIC / "apple-touch-icon.png")


if __name__ == "__main__":
    main()
