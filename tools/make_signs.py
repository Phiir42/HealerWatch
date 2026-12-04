"""Draws the two signs the addon shows: HealerWatch/stop.tga (red octagon with
STOP on it) and HealerWatch/check.tga (green disc with a check mark).

    python tools/make_signs.py   # needs Pillow and a bold font (Arial Bold on Windows)

The word STOP is part of the picture, centred on its inked outline, so it does
not depend on the game's font or on how a font sits on its line.
"""
import math, os, sys
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "HealerWatch")
N, S = 128, 8          # texture size, and how many times larger it is drawn
W = N * S
FONTS = [r"C:\Windows\Fonts\arialbd.ttf", "/Library/Fonts/Arial Bold.ttf",
         "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", "DejaVuSans-Bold.ttf"]


def font(size):
    for f in FONTS:
        try:
            return ImageFont.truetype(f, size)
        except OSError:
            pass
    sys.exit("no bold font found")


def octagon(c, r):
    return [(c + r * math.cos(math.radians(22.5 + 45 * i)), c + r * math.sin(math.radians(22.5 + 45 * i)))
            for i in range(8)]


def save(im, name):
    # 32-bit uncompressed TGA, as the game expects
    im.resize((N, N), Image.LANCZOS).save(os.path.join(OUT, name), compression=None)


def stop():
    im = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    c = W / 2
    d.polygon(octagon(c, W * 0.49), fill=(40, 0, 0, 255))
    d.polygon(octagon(c, W * 0.47), fill=(255, 255, 255, 255))
    d.polygon(octagon(c, W * 0.42), fill=(214, 24, 24, 255))
    # STOP, 64% of the sign's width, centred on the ink itself
    size = 100
    f = font(size)
    l, t, r, b = d.textbbox((0, 0), "STOP", font=f)
    f = font(int(size * W * 0.64 / (r - l)))
    l, t, r, b = d.textbbox((0, 0), "STOP", font=f)
    d.text((c - (l + r) / 2, c - (t + b) / 2), "STOP", font=f, fill=(255, 255, 255, 255))
    save(im, "stop.tga")


def check():
    im = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.ellipse([W * 0.03, W * 0.03, W * 0.97, W * 0.97], fill=(0, 50, 10, 255))
    d.ellipse([W * 0.05, W * 0.05, W * 0.95, W * 0.95], fill=(255, 255, 255, 255))
    d.ellipse([W * 0.10, W * 0.10, W * 0.90, W * 0.90], fill=(34, 177, 60, 255))
    # the check mark, drawn on its own layer and then placed so that its centre
    # of weight is the centre of the disc. Centring its outline box instead
    # leaves it looking low, because the long arm and the short one do not weigh
    # the same.
    mark = Image.new("L", (W, W), 0)
    m = ImageDraw.Draw(mark)
    pts = [(0.27 * W, 0.52 * W), (0.44 * W, 0.69 * W), (0.74 * W, 0.33 * W)]
    lw = int(W * 0.11)
    m.line(pts, fill=255, width=lw, joint="curve")
    for x, y in pts:
        m.ellipse([x - lw / 2, y - lw / 2, x + lw / 2, y + lw / 2], fill=255)
    small = mark.resize((N, N), Image.BOX)  # enough to find the centre of weight
    total = sx = sy = 0
    for i, v in enumerate(small.tobytes()):
        total += v
        sx += v * (i % N + 0.5)
        sy += v * (i // N + 0.5)
    dx = round((N / 2 - sx / total) * S)
    dy = round((N / 2 - sy / total) * S)
    white = Image.new("RGBA", (W, W), (255, 255, 255, 255))
    im.paste(white, (dx, dy), mark)
    save(im, "check.tga")


stop()
check()
print("wrote HealerWatch/stop.tga, HealerWatch/check.tga")
