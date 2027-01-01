#!/usr/bin/env python3
"""
Generates crisp, anti-aliased 1024x1024 iOS App Icons (Light, Dark, Tinted)
for Toilet Hacker using only Python's standard library.
"""

import math
import os
import struct
import zlib

SIZE = 1024


def clamp(v: float, lo: float = 0.0, hi: float = 1.0) -> float:
    return lo if v < lo else (hi if v > hi else v)


def smoothstep(edge0: float, edge1: float, x: float) -> float:
    t = clamp((x - edge0) / (edge1 - edge0))
    return t * t * (3.0 - 2.0 * t)


def sd_segment(px: float, py: float, ax: float, ay: float, bx: float, by: float) -> float:
    pax, pay = px - ax, py - ay
    bax, bay = bx - ax, by - ay
    h = clamp((pax * bax + pay * bay) / (bax * bax + bay * bay))
    dx = pax - bax * h
    dy = pay - bay * h
    return math.hypot(dx, dy)


def y_glyph_alpha(nx: float, ny: float) -> float:
    """Signed-distance field for a clean, modern geometric 'Y' monogram."""
    # Normalized coords in [-1, 1]
    stroke = 0.115
    # Left upper arm: (-0.36, -0.44) -> (0.0, 0.02)
    d1 = sd_segment(nx, ny, -0.35, -0.42, 0.0, 0.02) - stroke
    # Right upper arm: (0.36, -0.44) -> (0.0, 0.02)
    d2 = sd_segment(nx, ny, 0.35, -0.42, 0.0, 0.02) - stroke
    # Stem: (0.0, 0.02) -> (0.0, 0.48)
    d3 = sd_segment(nx, ny, 0.0, 0.02, 0.0, 0.48) - stroke
    d = min(d1, d2, d3)
    # Subtle anti-aliased edge over ~2 pixels
    return 1.0 - smoothstep(-0.004, 0.004, d)


def write_png(path: str, width: int, height: int, rgb_rows: list[bytes]) -> None:
    def chunk(chunk_type: bytes, data: bytes) -> bytes:
        crc = zlib.crc32(chunk_type + data) & 0xFFFFFFFF
        return struct.pack("!I", len(data)) + chunk_type + data + struct.pack("!I", crc)

    raw = b"".join(b"\x00" + row for row in rgb_rows)
    ihdr = struct.pack("!IIBBBBB", width, height, 8, 2, 0, 0, 0)
    png = (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", ihdr)
        + chunk(b"IDAT", zlib.compress(raw, level=6))
        + chunk(b"IEND", b"")
    )
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(png)


def render_icon(
    path: str,
    bg_top: tuple[int, int, int],
    bg_bot: tuple[int, int, int],
    fg: tuple[int, int, int],
    ring_color: tuple[int, int, int] | None = None,
) -> None:
    rows: list[bytes] = []
    inv = 2.0 / (SIZE - 1)

    for y in range(SIZE):
        ny = y * inv - 1.0
        t = y / (SIZE - 1)
        br = bg_top[0] * (1.0 - t) + bg_bot[0] * t
        bg = bg_top[1] * (1.0 - t) + bg_bot[1] * t
        bb = bg_top[2] * (1.0 - t) + bg_bot[2] * t

        row = bytearray(SIZE * 3)
        for x in range(SIZE):
            nx = x * inv - 1.0
            a = y_glyph_alpha(nx, ny)

            r, g, b = br, bg, bb
            if ring_color is not None:
                # Subtle inner editorial hairline frame
                box_d = max(abs(nx) - 0.80, abs(ny) - 0.80)
                ring_a = (1.0 - smoothstep(-0.004, 0.004, abs(box_d) - 0.008)) * 0.14
                r = r * (1.0 - ring_a) + ring_color[0] * ring_a
                g = g * (1.0 - ring_a) + ring_color[1] * ring_a
                b = b * (1.0 - ring_a) + ring_color[2] * ring_a

            r = r * (1.0 - a) + fg[0] * a
            g = g * (1.0 - a) + fg[1] * a
            b = b * (1.0 - a) + fg[2] * a

            idx = x * 3
            row[idx] = int(clamp(r, 0, 255))
            row[idx + 1] = int(clamp(g, 0, 255))
            row[idx + 2] = int(clamp(b, 0, 255))

        rows.append(bytes(row))

    write_png(path, SIZE, SIZE, rows)


def main() -> None:
    out_dir = os.path.join("App", "Assets.xcassets", "AppIcon.appiconset")
    # Light: Warm vibrant HN orange gradient with crisp white geometric Y
    render_icon(
        os.path.join(out_dir, "AppIcon-Light.png"),
        bg_top=(255, 114, 24),
        bg_bot=(234, 88, 12),
        fg=(255, 255, 255),
        ring_color=(255, 255, 255),
    )
    # Dark: Sleek charcoal OLED-friendly surface with luminous orange geometric Y
    render_icon(
        os.path.join(out_dir, "AppIcon-Dark.png"),
        bg_top=(26, 28, 34),
        bg_bot=(14, 15, 18),
        fg=(255, 116, 36),
        ring_color=(255, 116, 36),
    )
    # Tinted: Monochrome crisp light-on-dark for iOS 18+ Tinted Home Screen
    render_icon(
        os.path.join(out_dir, "AppIcon-Tinted.png"),
        bg_top=(24, 24, 26),
        bg_bot=(10, 10, 12),
        fg=(245, 245, 247),
        ring_color=(245, 245, 247),
    )
    print(f"Generated 3 icons in {out_dir}")


if __name__ == "__main__":
    main()
