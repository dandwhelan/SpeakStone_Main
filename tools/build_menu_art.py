"""Draw the menu themes that are not made of the game's own art into Art/Menu (needs Pillow and numpy).

MenuThemes.lua says how each is shown: Synthwave, Arcade and StainedGlass are pictures behind the window, Terminal a
glow under Scanlines, Gazette a paper repeated across it. Sizes are powers of two, as the game asks.
"""
import math
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

OUT = Path(__file__).resolve().parent.parent / "Art" / "Menu"
RNG = np.random.default_rng(7)


def save(im, name):
    OUT.mkdir(parents=True, exist_ok=True)
    im.save(OUT / f"{name}.tga", compression=None)


def mix(a, b, t):
    return tuple(round(x + (y - x) * t) for x, y in zip(a, b))


def ramp(w, h, *stops):
    ys = np.linspace(0, 1, h)
    cols = [np.interp(ys, [s[0] for s in stops], [s[1][c] for s in stops]) for c in range(3)]
    return Image.fromarray(np.repeat(np.stack(cols, 1)[:, None, :], w, 1).astype(np.uint8), "RGB")


def synthwave(w=1024, h=512):
    k = 2
    W, H = w * k, h * k
    line = int(H * .62)
    im = ramp(W, H, (0, (16, 6, 44)), (.3, (52, 14, 92)), (.52, (142, 26, 120)), (.62, (246, 96, 118)), (1, (246, 96, 118)))
    d = ImageDraw.Draw(im)
    for _ in range(170):
        x, y = RNG.integers(0, W), int(RNG.random() ** 1.6 * line * .75)
        r = RNG.choice([1, 1, 2, 3])
        d.ellipse([x, y, x + r, y + r], fill=mix((120, 90, 190), (255, 255, 255), RNG.random()))
    # The sun, cut by bars that widen towards the horizon, and its glow.
    cx, cy, r = W // 2, int(line - H * .10), int(H * .30)
    glow = Image.new("RGB", (W, H))
    ImageDraw.Draw(glow).ellipse([cx - r, cy - r, cx + r, cy + r], fill=(190, 50, 120))
    im = Image.fromarray(np.minimum(255, np.asarray(im).astype(int) + np.asarray(glow.filter(ImageFilter.GaussianBlur(60))) // 2)
                         .astype(np.uint8))
    sun = ramp(2 * r, 2 * r, (0, (255, 226, 90)), (.5, (255, 130, 90)), (1, (255, 40, 150)))
    mask = Image.new("L", sun.size)
    md = ImageDraw.Draw(mask)
    md.ellipse([0, 0, 2 * r - 1, 2 * r - 1], fill=255)
    for i in range(7):
        y = r * (.86 + i * .165)
        md.rectangle([0, y, 2 * r, y + r * (.02 + i * .012)], fill=0)
    im.paste(sun, (cx - r, cy - r), mask)
    d = ImageDraw.Draw(im)
    # Far hills against the sun, lit along their edge.
    for base, height, fill, edge, seed in ((line, .13, (58, 14, 92), (255, 80, 190), 3), (line, .07, (30, 8, 62), (80, 220, 255), 9)):
        rng = np.random.default_rng(seed)
        xs = np.linspace(0, W, 26)
        far = np.abs(xs - cx) / (W / 2)
        ys = base - H * height * (.15 + far) * (.45 + .55 * rng.random(26))
        pts = list(zip(xs.tolist(), ys.tolist()))
        d.polygon([(0, base), *pts, (W, base)], fill=fill)
        d.line(pts, fill=edge, width=4)
    # The floor: a grid running to the horizon.
    floor = ramp(W, H - line, (0, (70, 12, 104)), (.35, (22, 5, 50)), (1, (12, 3, 32)))
    fd = ImageDraw.Draw(floor)
    fh = H - line
    for i in range(1, 15):
        y = fh * (i / 14) ** 2.3
        fd.line([(0, y), (W, y)], fill=mix((255, 60, 190), (110, 30, 140), .35 + .4 * (i / 14)), width=3)
    for i in range(-40, 41):
        fd.line([(cx + i * 34, 0), (cx + i * 34 * 9, fh)], fill=(206, 50, 176), width=3)
    im.paste(floor, (0, line))
    ImageDraw.Draw(im).line([(0, line), (W, line)], fill=(140, 240, 255), width=5)
    im = im.resize((w, h), Image.LANCZOS)
    soft = im.filter(ImageFilter.GaussianBlur(5))
    save(Image.blend(im, Image.fromarray(np.maximum(np.asarray(im), np.asarray(soft))), .6), "Synthwave")


def arcade(w=1024, h=512, px=4):
    W, H = w // px, h // px
    im = Image.new("RGB", (W, H))
    d = ImageDraw.Draw(im)
    for i, c in enumerate(((14, 12, 44), (18, 14, 54), (24, 18, 68), (34, 22, 84), (46, 28, 102), (62, 34, 120))):
        d.rectangle([0, i * 17, W, H], fill=c)
    for _ in range(90):
        x, y = int(RNG.integers(0, W)), int(RNG.integers(0, 84))
        d.point((x, y), fill=[(150, 150, 210), (190, 160, 80), (80, 150, 190)][int(RNG.integers(0, 3))])
    # Hills in two depths, stepped as an old game would draw them.
    for base, amp, c, s, step in ((104, 16, (34, 60, 116), 2, 3), (111, 9, (28, 104, 112), 5, 2)):
        for x in range(W):
            q = x // step * step
            y = base - round(amp * (math.sin(q / 19 + s) * .5 + math.sin(q / 8.3 + s * 2) * .25 + .35))
            d.line([(x, y), (x, H)], fill=c)
    # A keep on the right, low enough to stay under most pages' words.
    keep, light, roof, lamp = (86, 46, 130), (112, 70, 158), (230, 60, 84), (255, 214, 64)
    d.rectangle([196, 92, 228, 117], fill=keep)
    for x in range(196, 229, 4):
        d.rectangle([x, 90, x + 1, 91], fill=keep)
    for x, top in ((190, 82), (226, 82), (207, 74)):
        d.rectangle([x, top, x + 9, 117], fill=light)
        for k in range(8):
            d.line([(x - 1 + k * .75, top - 1 - k), (x + 10 - k * .75, top - 1 - k)], fill=roof)
        d.line([(x + 4, top - 9), (x + 4, top - 13)], fill=(220, 220, 240))
        d.rectangle([x + 5, top - 13, x + 8, top - 11], fill=lamp)
        d.rectangle([x + 4, top + 5, x + 5, top + 8], fill=lamp)
    d.rectangle([209, 107, 214, 117], fill=(40, 20, 60))
    ground = 118
    d.rectangle([0, ground, W, H], fill=(128, 74, 48))
    for x in range(W):
        d.line([(x, ground), (x, ground + 1 + (x * 7 % 3 == 0))], fill=(76, 200, 84))
    for y in range(ground + 4, H, 3):
        for x in range((y % 2) * 5, W, 10):
            d.rectangle([x, y, x + 1, y], fill=(168, 104, 66))
    # Blocks and coins over the ground.
    for x in (120, 128, 136):
        d.rectangle([x, 98, x + 6, 104], fill=(232, 150, 40))
        d.rectangle([x, 98, x + 6, 98], fill=(255, 220, 110))
        d.rectangle([x + 2, 100, x + 4, 102], fill=(130, 70, 20))
    for x in (148, 156, 164, 172):
        d.rectangle([x, 110, x + 2, 114], fill=lamp)
        d.rectangle([x + 1, 111, x + 1, 113], fill=(255, 245, 190))
    save(im.resize((w, h), Image.NEAREST), "Arcade")


def stained_glass(n=1024):
    """Panes round a dark middle: the middle is where the words go, and MenuThemes.lua shades it further."""
    count = 520
    pts = RNG.random((count, 2)) * n
    for _ in range(3):      # even the panes out
        yy, xx = np.mgrid[0:n:8, 0:n:8]
        near = ((xx[..., None] - pts[:, 0]) ** 2 + (yy[..., None] - pts[:, 1]) ** 2).argmin(-1)
        for i in range(count):
            m = near == i
            if m.any():
                pts[i] = xx[m].mean(), yy[m].mean()
    size = n
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float32)
    first = np.full((size, size), 1e9, np.float32)
    second = first.copy()
    who = np.zeros((size, size), np.int32)
    for i, (px, py) in enumerate(pts):
        d2 = np.sqrt((xx - px) ** 2 + (yy - py) ** 2)
        closer = d2 < first
        second = np.where(closer, first, np.minimum(second, d2))
        who = np.where(closer, i, who)
        first = np.where(closer, d2, first)
    jewels = np.array([(196, 28, 48), (24, 82, 200), (240, 176, 36), (20, 140, 92), (128, 40, 168), (236, 104, 32), (30, 164, 196)], float)
    mid = n / 2
    out = np.zeros((size, size, 3))
    colour = np.zeros((count, 3))
    for i, (px, py) in enumerate(pts):
        a = (math.atan2(py - mid, px - mid) / math.tau + .5) * len(jewels) * 2
        c = jewels[int(a + RNG.random() * 1.6) % len(jewels)]
        colour[i] = c * (.7 + .5 * RNG.random())
    out = colour[who]
    light = 1.18 - .5 * (first / (first + 26))                       # brightest in the middle of a pane
    grain = np.asarray(Image.fromarray((RNG.random((size // 8, size // 8)) * 255).astype(np.uint8)).resize((size, size), Image.BICUBIC)) / 255
    out = out * (light * (.86 + .28 * grain))[..., None]
    lead = np.clip((second - first - 2.2) / 2.2, 0, 1)[..., None]
    out = out * lead + np.array((16, 14, 18)) * (1 - lead)
    save(Image.fromarray(np.clip(out, 0, 255).astype(np.uint8)), "StainedGlass")


def terminal(n=256):
    yy, xx = np.mgrid[0:n, 0:n] / (n - 1) * 2 - 1
    glow = np.clip(1 - (xx ** 2 * .55 + yy ** 2 * .6), 0, 1) ** 1.2
    dither = RNG.random((n, n, 1)) - .5
    save(Image.fromarray(np.clip(np.array((1, 6, 3)) + glow[..., None] * np.array((5, 34, 16)) + dither, 0, 255).astype(np.uint8)), "Terminal")
    a = np.zeros((8, 8, 4), np.uint8)
    a[:, :, 3] = np.array([0, 0, 70, 110] * 2)[:, None]
    save(Image.fromarray(a, "RGBA"), "Scanlines")


def gazette(n=256):
    base = np.array((236, 229, 211), float)
    small = RNG.normal(0, 1, (n, n))
    f = np.fft.fft2(small)
    k = np.hypot(*np.meshgrid(np.fft.fftfreq(n), np.fft.fftfreq(n)))
    cloud = np.real(np.fft.ifft2(f * np.exp(-(k * 26) ** 2)))        # made by Fourier, so it meets itself at the edges
    cloud = cloud / np.abs(cloud).max()
    speck = (RNG.random((n, n)) > .996) * -26.0
    save(Image.fromarray(np.clip(base + (cloud * 9 + small * 1.6 + speck)[..., None], 0, 255).astype(np.uint8)), "Gazette")


if __name__ == "__main__":
    for draw in (synthwave, arcade, stained_glass, terminal, gazette):
        draw()
