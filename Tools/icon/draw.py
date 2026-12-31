# Draws the app icon's layers, for the Mac's and Linux's alike: a green
# screen at BASIC's prompt, and the computer under it. Needs Pillow.
#
#   python3 Tools/icon/draw.py && python3 Tools/icon/linux.py keys
#
# (Apps/MacApple2/Resources/AppIcon.icon/icon.json puts them together, and
# Tools/icon/iconset.swift does when actool can't.)

import os

from PIL import Image, ImageDraw, ImageFilter

os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
OUT = "Apps/MacApple2/Resources/AppIcon.icon/Assets"
N = 1024
K = 3  # drawn at so many times the size, for smooth edges


def rgb(c, a=1.0):
    return tuple(round(255 * v) for v in c) + (round(255 * a),)


class Layer:
    def __init__(self):
        self.image = Image.new("RGBA", (N * K, N * K))

    def shape(self, points, radius, top, bottom=None, glow=0):
        """A box, or a trapezium of four corners, with rounded corners, shaded from the top down."""
        mask = Image.new("L", self.image.size)
        d = ImageDraw.Draw(mask)
        if len(points) == 2:
            (x0, y0), (x1, y1) = points
            d.rounded_rectangle([x0 * K, y0 * K, x1 * K, y1 * K], radius * K, fill=255)
        else:
            # (Drawn smaller, with its outline made thick and round.)
            cx, cy = (sum(p[i] for p in points) / 4 for i in (0, 1))
            inner = [(x + (radius if x < cx else -radius), y + (radius if y < cy else -radius)) for x, y in points]
            d.polygon([(x * K, y * K) for x, y in inner], fill=255)
            for i, (x, y) in enumerate(inner):
                d.ellipse([(x - radius) * K, (y - radius) * K, (x + radius) * K, (y + radius) * K], fill=255)
                d.line([(x * K, y * K), tuple(v * K for v in inner[(i + 1) % 4])], fill=255, width=2 * radius * K)
        box = mask.getbbox()
        bottom = bottom or top
        shade = Image.new("RGBA", (1, box[3] - box[1]))
        for y in range(shade.height):
            t = y / max(1, shade.height - 1)
            shade.putpixel((0, y), rgb([a + (b - a) * t for a, b in zip(top, bottom)]))
        paint = Image.new("RGBA", self.image.size)
        paint.paste(shade.resize((box[2] - box[0], shade.height)), box[:2])
        paint.putalpha(mask)
        if glow:
            halo = Image.new("RGBA", self.image.size, rgb(top))
            halo.putalpha(mask.filter(ImageFilter.GaussianBlur(glow * K)).point(lambda v: v * 6 // 10))
            self.image.alpha_composite(halo)
        self.image.alpha_composite(paint)

    def box(self, x, y, w, h, radius, top, bottom=None, glow=0):
        self.shape([(x, y), (x + w, y + h)], radius, top, bottom, glow)

    def save(self, name):
        os.makedirs(OUT, exist_ok=True)
        self.image.resize((N, N), Image.LANCZOS).save(f"{OUT}/{name}.png", optimize=True)


LIGHT, SHADE = (0.93, 0.89, 0.79), (0.72, 0.66, 0.55)

# The monitor, and BASIC's prompt with the cursor after it, in dots.
s = Layer()
s.box(196, 96, 632, 520, 62, LIGHT, SHADE)
s.box(236, 134, 552, 444, 50, (0.36, 0.33, 0.27), (0.5, 0.46, 0.38))
s.box(250, 148, 524, 416, 42, (0.03, 0.13, 0.07), (0.02, 0.07, 0.04))
P, PHOSPHOR = 44, (0.42, 1.0, 0.56)
for y, row in enumerate(["11111", "00011", "00011", "00011", "00011", "00011", "11111"]):
    first = row.index("1")
    s.box(326 + first * P, 202 + y * P, (5 - first) * P, P + (0 if y == 6 else 1), 0, PHOSPHOR, glow=0)
s.box(326 + 6 * P - 8, 202, 3 * P + 8, 7 * P, 0, PHOSPHOR)
glow = s.image.crop((250 * K, 148 * K, 774 * K, 564 * K))
g = glow.copy()
bright = g.convert("L").point(lambda v: 255 if v > 120 else 0).filter(ImageFilter.GaussianBlur(16 * K)).point(lambda v: v * 4 // 10)
halo = Image.new("RGBA", g.size, rgb(PHOSPHOR))
halo.putalpha(bright)
g.alpha_composite(halo)
s.image.paste(g, (250 * K, 148 * K))
# (The lines of the picture.)
lines = Image.new("RGBA", s.image.size)
d = ImageDraw.Draw(lines)
for y in range(148, 564, 11):
    d.rectangle([250 * K, y * K, 774 * K, (y + 3) * K], fill=(0, 0, 0, 58))
s.image.alpha_composite(lines)
s.save("screen")

# The computer: a wide case that slopes down to its keyboard.
k = Layer()
k.shape([(150, 566), (874, 566), (948, 912), (76, 912)], 44, LIGHT, SHADE)
k.shape([(172, 574), (852, 574), (862, 676), (162, 676)], 30, (0.97, 0.94, 0.86), (0.88, 0.83, 0.72))
k.shape([(150, 700), (874, 700), (912, 888), (112, 888)], 18, (0.3, 0.27, 0.22), (0.4, 0.36, 0.3))
TOP, LOW = (0.42, 0.35, 0.29), (0.25, 0.2, 0.17)


def row(y, h, across, widths):
    x0, x1 = 512 - across / 2, 512 + across / 2
    total = sum(widths)
    gap = 9
    x = x0
    for w in widths:
        wide = (x1 - x0) * w / total
        k.box(x + gap / 2, y + 5, wide - gap, h, 9, tuple(v * 0.42 for v in LOW))
        k.box(x + gap / 2, y, wide - gap, h - 3, 9, TOP, LOW)
        x += wide


row(712, 50, 716, [1] * 11)
row(770, 50, 736, [1.5] + [1] * 9 + [1.5])
row(828, 50, 756, [1.4, 1, 6.2, 1, 1.4])
k.box(796, 612, 40, 14, 7, (0.55, 1.0, 0.62), glow=9)
k.save("keys")
