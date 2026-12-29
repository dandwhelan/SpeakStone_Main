"""Draw the speech bar's buttons into Art/Buttons (needs Pillow).

Each is a white shape with a dark outline and a soft shadow on a clear background, so it reads over any scenery. The
add-on tints the white and leaves the outline dark. 64 x 64, shown at about 24.
"""
import math
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter

OUT = Path(__file__).resolve().parent.parent / "Art" / "Buttons"
Z = 8          # drawn this many times larger, then reduced
N = 64 * Z


def poly(d, pts, fill=255):
    d.polygon([(x * Z, y * Z) for x, y in pts], fill=fill)


def box(d, x0, y0, x1, y1, r=2):
    d.rounded_rectangle([x0 * Z, y0 * Z, x1 * Z, y1 * Z], radius=r * Z, fill=255)


def disc(d, x, y, r, fill=255):
    d.ellipse([(x - r) * Z, (y - r) * Z, (x + r) * Z, (y + r) * Z], fill=fill)


def play(d):
    poly(d, [(20, 13), (20, 51), (51, 32)])


def pause(d):
    box(d, 17, 14, 28, 50)
    box(d, 36, 14, 47, 50)


def stop(d):
    box(d, 16, 16, 48, 48, 3)


def nxt(d):
    poly(d, [(14, 14), (14, 50), (41, 32)])
    box(d, 42, 14, 50, 50)


def previous(d):
    poly(d, [(32, 14), (32, 50), (9, 32)])
    poly(d, [(54, 14), (54, 50), (31, 32)])


def replay(d):
    d.arc([14 * Z, 14 * Z, 50 * Z, 50 * Z], -30, 270, fill=255, width=7 * Z)
    poly(d, [(31, 6), (31, 29), (47, 17.5)])


def report(d):
    poly(d, [(32, 9), (55, 52), (9, 52)])
    box(d, 29, 24, 35, 38, 2.5)
    d.rounded_rectangle([29 * Z, 23 * Z, 35 * Z, 39 * Z], radius=3 * Z, fill=0)
    disc(d, 32, 45, 3.2, 0)


def settings(d):
    for k in range(8):
        a = math.radians(45 * k)
        c, s = math.cos(a), math.sin(a)
        pts = [(12, -5.5), (22, -4), (22, 4), (12, 5.5)]
        poly(d, [(32 + x * c - y * s, 32 + x * s + y * c) for x, y in pts])
    disc(d, 32, 32, 16)
    disc(d, 32, 32, 7, 0)


def close(d):
    for sx in (1, -1):
        pts = [(-19, -4), (19, -4), (19, 4), (-19, 4)]
        c = math.sqrt(0.5)
        poly(d, [(32 + (x - sx * y) * c, 32 + (sx * x + y) * c) for x, y in pts])


ICONS = dict(play=play, pause=pause, stop=stop, next=nxt, previous=previous, replay=replay, report=report,
             settings=settings, close=close)


def grow(mask, r):
    """The mask spread by r pixels of the finished icon."""
    small = mask.resize((N // 2, N // 2), Image.BOX)
    for _ in range(int(r * Z / 2)):
        small = small.filter(ImageFilter.MaxFilter(3) if _ % 3 else ImageFilter.GaussianBlur(1))
        small = small.point(lambda v: 255 if v > 64 else 0)
    return small.resize((N, N), Image.BILINEAR)


def build(name, draw):
    shape = Image.new("L", (N, N), 0)
    draw(ImageDraw.Draw(shape))
    edge = ImageChops.lighter(grow(shape, 5), shape)
    shadow = edge.filter(ImageFilter.GaussianBlur(3 * Z)).point(lambda v: int(v * 0.55))
    alpha = ImageChops.lighter(edge, shadow)
    grey = shape.resize((64, 64), Image.LANCZOS)
    a = alpha.resize((64, 64), Image.LANCZOS)
    dark = Image.new("L", (64, 64), 14)
    white = Image.composite(Image.new("L", (64, 64), 255), dark, grey)
    Image.merge("RGBA", (white, white, white, a)).save(OUT / f"{name}.tga")


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    for name, draw in ICONS.items():
        build(name, draw)
