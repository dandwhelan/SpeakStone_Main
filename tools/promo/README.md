# Promo videos

`bash make.sh` builds all four videos into `out/`; `bash make.sh trailer` builds one.

- `build_scenes.py`: the edit list. Captions, timings, callout boxes (in screenshot pixels) and which voice clip plays.
- `clean.py`: takes the white caption words off `docs/screenshots` and splits the speech bar into plain and highlighted text.
- `page.html`: the look and the animation. `audio.py`: the music and the mix. `render.js`: frames.
- `node render.js trailer 6.5,29` writes stills at those seconds to `out/`, for a quick look.

New footage: replace the screenshot, then update its box coordinates in `build_scenes.py` (and `SIZE` in `page.html`).
Screenshots with no words written on them need no `patch` in `clean.py`.
