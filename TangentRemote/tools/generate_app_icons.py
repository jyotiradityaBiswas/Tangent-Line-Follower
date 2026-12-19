"""Generate launcher icons from AppIcon.svg.

Requires:
    python -m pip install resvg-py pillow

Run from anywhere:
    python tools/generate_app_icons.py
"""

from __future__ import annotations

import io
from pathlib import Path

import resvg_py
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "AppIcon.svg"

ANDROID_ICON_SIZES = {
    "mdpi": 48,
    "hdpi": 72,
    "xhdpi": 96,
    "xxhdpi": 144,
    "xxxhdpi": 192,
}
ANDROID_FOREGROUND_SIZES = {
    "mdpi": 108,
    "hdpi": 162,
    "xhdpi": 216,
    "xxhdpi": 324,
    "xxxhdpi": 432,
}
WINDOWS_ICO_SIZES = [(16, 16), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)]
ADAPTIVE_FOREGROUND_SCALE = 0.62


def render_svg(size: int) -> Image.Image:
    png_bytes = resvg_py.svg_to_bytes(svg_path=str(SOURCE), width=size, height=size)
    image = Image.open(io.BytesIO(png_bytes)).convert("RGBA")
    if image.size != (size, size):
        image = image.resize((size, size), Image.Resampling.LANCZOS)
    return image


def render_adaptive_foreground(size: int) -> Image.Image:
    inner = max(1, round(size * ADAPTIVE_FOREGROUND_SCALE))
    artwork = render_svg(inner)
    canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    offset = (size - inner) // 2
    canvas.alpha_composite(artwork, (offset, offset))
    return canvas


def main() -> None:
    if not SOURCE.is_file():
        raise SystemExit(f"Missing icon source: {SOURCE}")

    for density, size in ANDROID_ICON_SIZES.items():
        target = ROOT / "android" / "app" / "src" / "main" / "res" / f"mipmap-{density}"
        target.mkdir(parents=True, exist_ok=True)
        launcher = render_svg(size)
        launcher.save(target / "ic_launcher.png", format="PNG")
        launcher.save(target / "ic_launcher_round.png", format="PNG")

    for density, size in ANDROID_FOREGROUND_SIZES.items():
        target = ROOT / "android" / "app" / "src" / "main" / "res" / f"mipmap-{density}"
        target.mkdir(parents=True, exist_ok=True)
        render_adaptive_foreground(size).save(
            target / "ic_launcher_foreground.png", format="PNG"
        )

    windows_target = ROOT / "windows" / "runner" / "resources" / "app_icon.ico"
    windows_target.parent.mkdir(parents=True, exist_ok=True)
    render_svg(256).save(
        windows_target,
        format="ICO",
        sizes=WINDOWS_ICO_SIZES,
    )

    print("Generated Android launcher icons and Windows app icon from AppIcon.svg")


if __name__ == "__main__":
    main()
