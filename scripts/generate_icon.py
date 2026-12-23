#!/usr/bin/env python3
"""Generate the 1024x1024 Reloc app icon.

Requires Pillow (pip install pillow). Run from anywhere:
    python scripts/generate_icon.py
"""

import math
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

SIZE = 1024
SCALE = 3  # supersample, then downscale for clean anti-aliased edges

PIN_CENTER = (512, 458)
PIN_RADIUS = 150
PIN_TIP_Y = 812
PIN_HOLE_RADIUS = 58


def mix(a: int, b: int, t: float) -> int:
    return round(a + (b - a) * t)


def build_background(size: int) -> Image.Image:
    """Diagonal gradient from deep navy to vivid blue."""
    small = 256
    top = (11, 23, 58)      # #0B173A
    bottom = (37, 99, 235)  # #2563EB
    gradient = Image.new("RGB", (small, small))
    pixels = gradient.load()
    for y in range(small):
        for x in range(small):
            t = (x + y) / (2 * (small - 1))
            t = t * t * (3 - 2 * t)  # smoothstep
            pixels[x, y] = (
                mix(top[0], bottom[0], t),
                mix(top[1], bottom[1], t),
                mix(top[2], bottom[2], t),
            )
    return gradient.resize((size, size), Image.LANCZOS).convert("RGBA")


def build_pin_mask(size: int) -> Image.Image:
    cx, cy = PIN_CENTER[0] * SCALE, PIN_CENTER[1] * SCALE
    radius = PIN_RADIUS * SCALE
    tip_y = PIN_TIP_Y * SCALE
    mask = Image.new("L", (size, size), 0)
    draw = ImageDraw.Draw(mask)

    # Round head of the pin.
    draw.ellipse([cx - radius, cy - radius, cx + radius, cy + radius], fill=255)

    # Tail: the two tangent lines from the tip to the head circle.
    distance = tip_y - cy
    angle = math.acos(max(-1.0, min(1.0, radius / distance)))
    tangent_x = radius * math.sin(angle)
    tangent_y = radius * math.cos(angle)
    draw.polygon(
        [(cx - tangent_x, cy + tangent_y), (cx + tangent_x, cy + tangent_y), (cx, tip_y)],
        fill=255,
    )

    # Punch the centre hole so the gradient shows through.
    hole = PIN_HOLE_RADIUS * SCALE
    hole_cy = cy - 6 * SCALE
    draw.ellipse([cx - hole, hole_cy - hole, cx + hole, hole_cy + hole], fill=0)
    return mask


def main() -> None:
    size = SIZE * SCALE
    background = build_background(size)

    # Radar rings and small orbit dots behind the pin.
    overlay = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    draw = ImageDraw.Draw(overlay)
    cx, cy = PIN_CENTER[0] * SCALE, PIN_CENTER[1] * SCALE
    for radius, alpha, width in [(205, 58, 5), (292, 40, 4), (382, 26, 4)]:
        rr = radius * SCALE
        draw.ellipse(
            [cx - rr, cy - rr, cx + rr, cy + rr],
            outline=(255, 255, 255, alpha),
            width=width * SCALE,
        )
    dots = [
        (-38, 205, 9, 235),
        (142, 292, 7, 180),
        (58, 382, 8, 130),
        (-150, 382, 6, 120),
    ]
    for angle_deg, radius, dot_radius, alpha in dots:
        angle = math.radians(angle_deg)
        dx = cx + math.cos(angle) * radius * SCALE
        dy = cy + math.sin(angle) * radius * SCALE
        dr = dot_radius * SCALE
        draw.ellipse([dx - dr, dy - dr, dx + dr, dy + dr], fill=(255, 255, 255, alpha))
    image = Image.alpha_composite(background, overlay)

    # Soft drop shadow under the pin.
    mask = build_pin_mask(size)
    blurred = mask.filter(ImageFilter.GaussianBlur(radius=26 * SCALE))
    shadow = Image.new("RGBA", (size, size), (4, 10, 30, 0))
    shadow.putalpha(blurred.point(lambda value: int(value * 0.45)))
    shifted = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    shifted.paste(shadow, (0, 22 * SCALE))
    image = Image.alpha_composite(image, shifted)

    # White pin body.
    pin = Image.new("RGBA", (size, size), (255, 255, 255, 0))
    pin.putalpha(mask)
    image = Image.alpha_composite(image, pin)

    final = image.convert("RGB").resize((SIZE, SIZE), Image.LANCZOS)
    output = (
        Path(__file__).resolve().parent.parent
        / "Reloc"
        / "Assets.xcassets"
        / "AppIcon.appiconset"
        / "AppIcon.png"
    )
    output.parent.mkdir(parents=True, exist_ok=True)
    final.save(output, "PNG", optimize=True)
    print(f"Wrote {output} ({final.size[0]}x{final.size[1]})")


if __name__ == "__main__":
    main()
