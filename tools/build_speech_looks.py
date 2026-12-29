"""Draw the speech bar looks' frames into Art/Looks (needs Pillow, numpy and a Chromium: set CHROMIUM to its path).

Each frame is an SVG at the size the bar has in game, drawn at SCALE times that. SpeechFrame.lua shows it in three parts: the
top and the bottom keep their shape and the middle stretches with the lines shown, so between them nothing may change
from row to row. SpeechLooks.lua holds where the parts meet (art.top, art.bottom) and each picture's share of its file.
"""
import math
import os
import subprocess
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter

OUT = Path(__file__).resolve().parent.parent / "Art" / "Looks"
CHROMIUM = os.environ.get("CHROMIUM", "chromium")
SCALE = 1.75     # five of the seven then fit half the memory they need at 2


def grad(name, *stops, y=(0, 1), units="objectBoundingBox"):
    inner = "".join(f'<stop offset="{o}" stop-color="{c}"/>' for o, c in stops)
    return f'<linearGradient id="{name}" gradientUnits="{units}" x1="0" x2="0" y1="{y[0]}" y2="{y[1]}">{inner}</linearGradient>'


GOLD = ((0, "#fff0b8"), (.5, "#d9a644"), (1, "#7d5418"))
BLUR = '<filter id="b" x="-20%" y="-20%" width="140%" height="140%"><feGaussianBlur stdDeviation="3"/></filter>'


def keystone():
    panel = "M4 72 Q4 40 36 40 H172 Q196 3 250 3 Q304 3 328 40 H464 Q496 40 496 72 V108 Q496 132 472 132 H28 Q4 132 4 108Z"
    # Constant from 86 to 94, the part that stretches.
    body = grad("m", (0, "#fffaf0"), (86 / 140, "#f1e8d3"), (94 / 140, "#f1e8d3"), (1, "#dccfb4"), y=(0, 140), units="userSpaceOnUse")
    rim = grad("r", (0, "#fff0b8"), (.45, "#d9a644"), (86 / 140, "#c08f36"), (94 / 140, "#c08f36"), (1, "#7d5418"), y=(0, 140), units="userSpaceOnUse")
    return 500, 140, f'''<defs>{body}{rim}{BLUR}</defs>
<path d="{panel}" fill="#000" opacity=".4" filter="url(#b)" transform="translate(0 3)"/>
<path d="{panel}" fill="url(#m)" stroke="url(#r)" stroke-width="5"/>
<path d="M176 51 H40 Q15 51 15 76 V104 Q15 121 32 121 H468 Q485 121 485 104 V76 Q485 51 460 51 H324" fill="none" stroke="#b58a3a" stroke-width="1.4"/>
<path d="M176 51 l5 -4 5 4 -5 4z M324 51 l-5 -4 -5 4 5 4z" fill="#b58a3a"/>'''


def banner():
    cloth = "M20 14 H260 V160 L140 200 L20 160Z"
    star = "M58 0 L70 12 L88 8 L92 26 L110 32 L104 50 L116 62 L104 74 L108 92 L90 96 L82 112 L66 106 L52 116 L42 102 L24 106 L20 88 L4 80 L10 62 L0 46 L14 36 L14 18 L34 18 L42 4Z"
    body = grad("c", (0, "#a3201c"), (118 / 208, "#8c1a18"), (126 / 208, "#8c1a18"), (1, "#5c0f12"), y=(0, 208), units="userSpaceOnUse")
    tassel = "".join(f'<path d="M{x} 161 v14" stroke="#e0a93c" stroke-width="2"/><path d="M{x - 4} 175 h8 v12 h-8z" fill="#e0a93c"/>' for x in (24, 256))
    return 280, 208, f'''<defs>{body}{grad("w", (0, "#8a5a30"), (1, "#3f2412"))}{BLUR}</defs>
<path d="{cloth}" fill="#000" opacity=".45" filter="url(#b)" transform="translate(2 3)"/>
<path d="{cloth}" fill="url(#c)"/>
<path d="M66 14 V175 M206 14 V178" stroke="#000" stroke-opacity=".13" stroke-width="14"/>
<path d="M30 14 V152 L140 188 L250 152 V14" fill="none" stroke="#e0a93c" stroke-width="2.5"/>{tassel}
<rect x="10" y="6" width="260" height="15" rx="2" fill="url(#w)"/><path d="M0 13.5 L14 3 V24Z M280 13.5 L266 3 V24Z" fill="#d9b06a"/>
<path d="{star}" fill="#e0a93c" transform="translate(93.2 21.2) scale(.807)"/>'''


def bubble():
    shape = "M134 22 H546 Q576 22 576 52 V100 Q576 128 548 128 H150 Q126 139 88 132 Q112 124 108 104 V52 Q108 22 134 22Z"
    return 580, 140, f'''<defs>{BLUR}</defs>
<path d="{shape}" fill="#2a1a3a" opacity=".4" filter="url(#b)" transform="translate(2 4)"/>
<path d="{shape}" fill="#fffdf6" stroke="#3a2352" stroke-width="4" stroke-linejoin="round"/>'''


def bubble_tag():
    return 256, 38, '<path d="M5 6 L247 2 L252 32 L9 36Z" fill="#ff5f9e" stroke="#3a2352" stroke-width="3.5" stroke-linejoin="round"/>'


def card():
    body = grad("c", (0, "#3d7444"), (150 / 192, "#25492b"), (158 / 192, "#25492b"), (1, "#173020"), y=(0, 192), units="userSpaceOnUse")
    rim = grad("r", (0, "#fff0b8"), (.4, "#d9a644"), (150 / 192, "#a87a2e"), (158 / 192, "#a87a2e"), (1, "#7d5418"), y=(0, 192), units="userSpaceOnUse")
    return 270, 192, f'''<defs>{body}{rim}{grad("rb", (0, "#c8342a"), (1, "#7d1714"))}{BLUR}</defs>
<rect x="10" y="4" width="250" height="182" rx="17" fill="#000" opacity=".5" filter="url(#b)" transform="translate(1 3)"/>
<rect x="10" y="4" width="250" height="182" rx="17" fill="url(#r)"/><rect x="16" y="10" width="238" height="170" rx="12" fill="url(#c)"/>
<path d="M135 16 A48 48 0 0 1 183 64 V112 H87 V64 A48 48 0 0 1 135 16Z" fill="#6f9d58" fill-opacity=".45" stroke="#d9a644" stroke-width="2"/>
<path d="M0 112 H20 V142 H0 L9 127Z M270 112 H250 V142 H270 L261 127Z" fill="#5a0f0d"/>
<path d="M8 106 Q135 97 262 106 V136 Q135 127 8 136Z" fill="url(#rb)" stroke="#e8c06a" stroke-width="1.8"/>'''


def letter():
    seal = "M95 6 C116 0 126 18 144 24 C164 32 166 48 172 68 C184 88 170 108 166 124 C158 146 142 152 126 162 C106 178 86 168 66 164 C42 160 34 142 24 122 C10 104 18 82 20 64 C26 40 42 32 58 22 C72 16 78 8 95 6Z"
    body = grad("p", (0, "#fffdf4"), (52 / 176, "#f8f2e0"), (60 / 176, "#f8f2e0"), (1, "#e6dbbd"), y=(0, 176), units="userSpaceOnUse")
    wax = '<radialGradient id="wx" cx=".35" cy=".3"><stop offset="0" stop-color="#e2483c"/><stop offset="1" stop-color="#7d1010"/></radialGradient>'
    place = 'transform="translate(419 74) scale(.56)"'
    return 540, 176, f'''<defs>{body}{wax}{BLUR}</defs>
<path d="M6 4 H468 L508 44 V154 H6Z" fill="#000" opacity=".45" filter="url(#b)" transform="translate(2 3)"/>
<path d="M6 4 H468 L508 44 V154 H6Z" fill="url(#p)"/><path d="M468 4 V44 H508Z" fill="#d9ccaa"/>
<path d="M6 88 H508" stroke="#d3c6a2" stroke-width="1.5"/><path d="M6 89 H508 V97 H6Z" fill="#d9cda8" opacity=".35"/>
<g {place}><path d="{seal}" fill="#000" opacity=".4" transform="translate(4 7)"/><path d="{seal}" fill="url(#wx)"/>
<circle cx="95" cy="89" r="58" fill="#8f1a15"/><path d="M34 62 Q52 26 90 21" stroke="#ff9a8a" stroke-width="5" fill="none" stroke-linecap="round" opacity=".7"/></g>'''


def ribbon():
    return 560, 76, f'''<defs>{BLUR}</defs>
<rect x="26" y="21" width="530" height="50" rx="20" fill="#000" opacity=".4" filter="url(#b)"/>
<rect x="26" y="20" width="530" height="50" rx="20" fill="#17120e" fill-opacity=".88" stroke="#c9853a" stroke-width="1.3"/>'''


def size(n):
    p = 64
    while p < n:
        p *= 2
    return p


def draw(name, look):
    w, h, body = look()
    pw, ph = math.ceil(w * SCALE), math.ceil(h * SCALE)
    with tempfile.TemporaryDirectory() as tmp:
        page, shot = Path(tmp) / "a.html", Path(tmp) / "a.png"
        page.write_text(f'<body style="margin:0;background:transparent"><svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" '
                        f'viewBox="0 0 {w} {h}" style="display:block">{body}</svg>', encoding="utf-8")
        subprocess.run([CHROMIUM, "--headless", "--no-sandbox", f"--user-data-dir={tmp}/u", "--hide-scrollbars",
                        "--default-background-color=00000000", f"--force-device-scale-factor={SCALE}",
                        f"--window-size={max(w, 600)},{max(h, 400)}", f"--screenshot={shot}", page.as_uri()],
                       check=True, capture_output=True, timeout=60)
        art = Image.open(shot).convert("RGBA").crop((0, 0, pw, ph))
    # The game blends neighbouring pixels: clear ones take the colour beside them, or edges get a dark fringe.
    px = np.asarray(art).astype(float)
    a = px[..., 3:] / 255
    near = [np.asarray(Image.fromarray((c * 255 if c.max() <= 1 else c).astype("uint8")).filter(ImageFilter.GaussianBlur(3)), dtype=float)
            for c in (a[..., 0] * px[..., 0], a[..., 0] * px[..., 1], a[..., 0] * px[..., 2], a[..., 0])]
    weight = np.maximum(near[3], 1) / 255
    rgb = np.where(a > 0, px[..., :3], np.clip(np.dstack(near[:3]) / weight[..., None], 0, 255))
    # The last row and column carry on into the file's unused part.
    full = np.zeros((size(ph), size(pw), 4))
    full[:ph, :pw] = np.dstack([rgb, px[..., 3]])
    if ph < full.shape[0]:
        full[ph, :pw] = full[ph - 1, :pw]
    if pw < full.shape[1]:
        full[:ph, pw] = full[:ph, pw - 1]
    Image.fromarray(full.astype("uint8"), "RGBA").save(OUT / f"{name}.tga")
    return f"{name}: u = {w * SCALE:g} / {full.shape[1]}, v = {h * SCALE:g} / {full.shape[0]}"


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    looks = {"Keystone": keystone, "Banner": banner, "Bubble": bubble, "BubbleTag": bubble_tag, "Card": card, "Letter": letter, "Ribbon": ribbon}
    with ThreadPoolExecutor(3) as pool:
        for line in pool.map(lambda item: draw(*item), looks.items()):
            print(line)
