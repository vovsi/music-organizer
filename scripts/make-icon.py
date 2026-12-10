#!/usr/bin/env python3
"""Draws the app icon and writes Support/AppIcon.icns (needs Pillow, sips, iconutil)."""
import math
import os
import shutil
import subprocess
import sys
import tempfile

from PIL import Image, ImageChops, ImageDraw, ImageFilter

S = 2048  # supersampled canvas, downscaled to 1024
K = S / 1024


def p(x, y):
    return (x * K, y * K)


def ellipse(cx, cy, rx, ry, angle_deg, steps=180):
    a = math.radians(angle_deg)
    pts = []
    for i in range(steps):
        t = 2 * math.pi * i / steps
        x, y = rx * math.cos(t), ry * math.sin(t)
        pts.append(p(cx + x * math.cos(a) - y * math.sin(a), cy + x * math.sin(a) + y * math.cos(a)))
    return pts


def gradient(size, stops):
    """Diagonal gradient (top-left -> bottom-right) through colour stops."""
    small = 256
    img = Image.new("RGB", (small, small))
    px = img.load()
    for y in range(small):
        for x in range(small):
            t = (x + y) / (2 * (small - 1))
            for (t0, c0), (t1, c1) in zip(stops, stops[1:]):
                if t0 <= t <= t1:
                    f = (t - t0) / (t1 - t0)
                    px[x, y] = tuple(round(a + (b - a) * f) for a, b in zip(c0, c1))
                    break
    return img.resize((size, size), Image.BICUBIC)


def note_mask():
    m = Image.new("L", (S, S), 0)
    d = ImageDraw.Draw(m)
    # Note heads.
    d.polygon(ellipse(392, 700, 104, 76, -22), fill=255)
    d.polygon(ellipse(662, 636, 104, 76, -22), fill=255)
    # Stems.
    d.rectangle([p(462, 330), p(494, 670)], fill=255)
    d.rectangle([p(732, 266), p(764, 606)], fill=255)
    # Beam.
    d.polygon([p(462, 318), p(764, 253), p(764, 353), p(462, 418)], fill=255)
    return m


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else "Support/AppIcon.icns"
    body = Image.new("L", (S, S), 0)
    ImageDraw.Draw(body).rounded_rectangle([p(100, 100), p(924, 924)], radius=185 * K, fill=255)

    canvas = Image.new("RGBA", (S, S), (0, 0, 0, 0))

    # Soft drop shadow under the body.
    sh = body.filter(ImageFilter.GaussianBlur(18 * K))
    shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    shadow.putalpha(sh.point(lambda v: v * 0.35))
    canvas.alpha_composite(shadow, (0, int(12 * K)))

    bg = gradient(S, [(0.0, (88, 72, 255)), (0.5, (196, 64, 222)), (1.0, (255, 120, 92))]).convert("RGBA")
    bg.putalpha(body)
    canvas.alpha_composite(bg)

    # Glossy top highlight.
    hl = Image.new("L", (S, S), 0)
    ImageDraw.Draw(hl).ellipse([p(-120, -620), p(1144, 470)], fill=255)
    hl = ImageChops.multiply(hl.filter(ImageFilter.GaussianBlur(60 * K)), body)
    gloss = Image.new("RGBA", (S, S), (255, 255, 255, 0))
    gloss.putalpha(hl.point(lambda v: v * 0.16))
    canvas.alpha_composite(gloss)

    # Sorted "list" lines behind the note.
    lines = Image.new("L", (S, S), 0)
    ld = ImageDraw.Draw(lines)
    for i, x1 in enumerate([420, 380, 330]):
        y = 330 + i * 90
        ld.rounded_rectangle([p(220, y), p(x1, y + 44)], radius=22 * K, fill=255)
    lay = Image.new("RGBA", (S, S), (255, 255, 255, 0))
    lay.putalpha(lines.point(lambda v: v * 0.38))
    canvas.alpha_composite(lay)

    # Music note with a soft shadow.
    nm = note_mask()
    nsh = Image.new("RGBA", (S, S), (40, 0, 80, 0))
    nsh.putalpha(nm.filter(ImageFilter.GaussianBlur(16 * K)).point(lambda v: v * 0.45))
    canvas.alpha_composite(nsh, (0, int(14 * K)))
    note = Image.new("RGBA", (S, S), (255, 255, 255, 0))
    note.putalpha(nm)
    canvas.alpha_composite(note)

    icon = canvas.resize((1024, 1024), Image.LANCZOS)

    tmp = tempfile.mkdtemp()
    try:
        master = os.path.join(tmp, "icon.png")
        icon.save(master)
        iconset = os.path.join(tmp, "AppIcon.iconset")
        os.mkdir(iconset)
        for size in (16, 32, 128, 256, 512):
            for scale in (1, 2):
                name = f"icon_{size}x{size}{'@2x' if scale == 2 else ''}.png"
                px = size * scale
                subprocess.run(["sips", "-z", str(px), str(px), master, "--out", os.path.join(iconset, name)],
                               check=True, capture_output=True)
        subprocess.run(["iconutil", "-c", "icns", iconset, "-o", out], check=True)
        icon.save(os.path.splitext(out)[0] + ".png")
    finally:
        shutil.rmtree(tmp)
    print(f"Wrote {out}")


if __name__ == "__main__":
    main()
