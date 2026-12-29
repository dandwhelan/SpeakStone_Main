"""Draw the starry sky behind the Space crawl subtitles into Art/Crawl (needs Pillow and numpy).

SubtitleCrawl.lua lays it behind the words. Its edges fade to nothing, so it has no frame. The typeface beside it is
Libre Franklin SemiBold (SIL OFL 1.1), its Latin and Latin Extended parts joined.
"""
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter

OUT = Path(__file__).resolve().parent.parent / "Art" / "Crawl"
W, H = 512, 256
RNG = np.random.default_rng(1977)

k = 3
sky = np.zeros((H * k, W * k, 3))
for count, size, low, high in ((420, 1, 60, 150), (150, 2, 110, 210), (34, 3, 180, 255)):
    for _ in range(count):
        x, y = RNG.integers(0, W * k - size), RNG.integers(0, H * k - size)
        tint = np.array([(1, 1, 1), (.8, .88, 1), (1, .92, .8)][RNG.integers(0, 3)])
        sky[y:y + size, x:x + size] = RNG.integers(low, high) * tint
stars = Image.fromarray(sky.astype(np.uint8))
glow = np.asarray(stars.filter(ImageFilter.GaussianBlur(2.2))).astype(float) * 1.6
rgb = Image.fromarray(np.minimum(255, sky + glow + np.array((3, 4, 9))).astype(np.uint8)).resize((W, H), Image.LANCZOS)

# Solid in the middle, gone well before each edge.
x = np.abs(np.linspace(-1, 1, W))[None, :]
y = np.abs(np.linspace(-1, 1, H))[:, None]
far = (x ** 3.2 + y ** 3.2) ** (1 / 3.2)
t = np.clip((1 - far) / .34, 0, 1)
alpha = (t * t * (3 - 2 * t) * 225).astype(np.uint8)
OUT.mkdir(parents=True, exist_ok=True)
Image.merge("RGBA", (*rgb.split(), Image.fromarray(alpha))).save(OUT / "Stars.tga", compression=None)
