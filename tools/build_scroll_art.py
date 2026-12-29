"""Draw the Scroll speech bar's textures into Art/Scroll (needs Pillow and numpy).

  Paper.tga  512x256  parchment, darker toward its edges, a shadow under each rod
  Rod.tga      8x32   the gold rod's shading, stretched across
  Knob.tga    64x64   the rod's round end
  Wave.tga     8x64   one white capsule, tinted and stretched to each bar of the waveform

The two fonts beside them are Crimson Pro Medium (cut from the variable font with fonttools varLib.instancer,
wght=500) and IM FELL English SC, both SIL OFL 1.1.
"""
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter

OUT = Path(__file__).resolve().parent.parent / "Art" / "Scroll"


def save(rgba, name):
    Image.fromarray(np.clip(rgba + 0.5, 0, 255).astype("uint8"), "RGBA").save(OUT / name)


def ramp(t, stops):
    xs = [s[0] for s in stops]
    return np.stack([np.interp(t, xs, [s[1][c] for s in stops]) for c in range(3)], axis=-1)


def paper(w=512, h=256):
    rng = np.random.default_rng(7)
    y, x = np.mgrid[0:h, 0:w]
    u, v = (x + 0.5) / w, (y + 0.5) / h
    side = np.minimum(u, 1 - u) * w
    end = np.minimum(v, 1 - v) * h
    shade = 1 - 0.20 * np.exp(-side / 22) - 0.30 * np.exp(-np.maximum(end - 8, 0) / 7)
    # Broad mottling and a fine grain, so it does not read as a flat fill.
    blotch = Image.fromarray(rng.integers(0, 256, (h, w)).astype("uint8")).filter(ImageFilter.GaussianBlur(18))
    blotch = np.asarray(blotch, dtype=float)
    shade += (blotch - blotch.mean()) / (blotch.std() + 1e-6) * 0.010
    shade += rng.normal(0, 0.006, (h, w))
    rgb = np.array([237, 222, 179])[None, None, :] * shade[..., None]
    save(np.dstack([rgb, np.full((h, w), 255.0)]), "Paper.tga")


ROD = [(0, (92, 64, 20)), (0.12, (150, 112, 45)), (0.36, (243, 216, 142)), (0.55, (205, 162, 76)),
       (0.85, (122, 86, 28)), (1, (66, 43, 12))]


def rod(w=8, h=32):
    rgb = np.repeat(ramp((np.arange(h) + 0.5) / h, ROD)[:, None, :], w, axis=1)
    save(np.dstack([rgb, np.full((h, w), 255.0)]), "Rod.tga")


def knob(n=64):
    y, x = np.mgrid[0:n, 0:n]
    c = (n - 1) / 2
    r = np.hypot(x - c, y - c) / (n / 2)
    rgb = ramp((y + 0.5) / n, ROD)
    hole = np.clip((0.60 - r) * n / 4 + 0.5, 0, 1)[..., None]
    rgb = rgb * (1 - hole) + np.array([74, 47, 16]) * hole
    alpha = np.clip((0.97 - r) * n / 2 + 0.5, 0, 1) * 255
    save(np.dstack([rgb, alpha]), "Knob.tga")


def wave(w=8, h=64):
    y, x = np.mgrid[0:h, 0:w]
    rad = w / 2
    dy = np.maximum(np.abs(y + 0.5 - h / 2) - (h / 2 - rad), 0)
    alpha = np.clip(rad - np.hypot(x + 0.5 - rad, dy) + 0.5, 0, 1) * 255
    save(np.dstack([np.full((h, w, 3), 255.0), alpha]), "Wave.tga")


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    paper()
    rod()
    knob()
    wave()
