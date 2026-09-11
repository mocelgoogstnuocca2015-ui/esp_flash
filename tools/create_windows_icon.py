#!/usr/bin/env python3
"""Create a multi-size Windows .ico from a square PNG source."""

from __future__ import annotations

import argparse
from pathlib import Path

from PIL import Image


ICON_SIZES = (16, 20, 24, 32, 40, 48, 64, 128, 256)


def fit_icon(source: Image.Image, size: int, padding_ratio: float) -> Image.Image:
    canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    padding = max(0, round(size * padding_ratio))
    target_size = max(1, size - padding * 2)
    image = source.copy()
    image.thumbnail((target_size, target_size), Image.Resampling.LANCZOS)
    x = (size - image.width) // 2
    y = (size - image.height) // 2
    canvas.alpha_composite(image, (x, y))
    return canvas


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", required=True, help="Source PNG with alpha.")
    parser.add_argument("--out", required=True, help="Output .ico path.")
    parser.add_argument(
        "--preview-dir",
        help="Optional directory for per-size PNG previews.",
    )
    parser.add_argument(
        "--padding-ratio",
        type=float,
        default=0.06,
        help="Padding ratio around the icon subject. Default: 0.06",
    )
    args = parser.parse_args()

    source_path = Path(args.input)
    out_path = Path(args.out)
    if not source_path.exists():
        raise SystemExit(f"Input image not found: {source_path}")

    source = Image.open(source_path).convert("RGBA")
    side = max(source.size)
    square = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    square.alpha_composite(source, ((side - source.width) // 2, (side - source.height) // 2))

    icons = [fit_icon(square, size, args.padding_ratio) for size in ICON_SIZES]
    out_path.parent.mkdir(parents=True, exist_ok=True)
    icons[-1].save(out_path, format="ICO", sizes=[(size, size) for size in ICON_SIZES])

    if args.preview_dir:
        preview_dir = Path(args.preview_dir)
        preview_dir.mkdir(parents=True, exist_ok=True)
        for size, icon in zip(ICON_SIZES, icons):
            icon.save(preview_dir / f"app_icon_{size}.png")

    print(f"Wrote {out_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
