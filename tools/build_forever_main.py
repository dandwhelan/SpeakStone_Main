#!/usr/bin/env python3
"""Rebuild SpeakStone_Forever_Main's code from SpeakStone_Main.

    python tools/build_forever_main.py <retail_dir> <forever_dir> [--check]

Copies every code file from retail into Forever and renames the saved
variables (SpeakStone_MainDB -> SpeakStone_ForeverMainDB). Forever keeps its
own game data (quest/gossip/NPC tables), CHANGELOG, README, pkgmeta and .toc
header; only the .toc's Version and file list follow retail. A code file (or
one under Art/ or Libs/) that retail no longer has is removed from Forever.

--check: change nothing, exit 1 if Forever is out of date (for CI).
"""
import filecmp
import os
import re
import shutil
import sys

RETAIL_DB, FOREVER_DB = "SpeakStone_MainDB", "SpeakStone_ForeverMainDB"
RETAIL_TOC, FOREVER_TOC = "SpeakStone_Main.toc", "SpeakStone_Forever_Main.toc"

# Per-game data: generated separately for each game, never copied across.
DATA_FILES = {
    "QuestInfo.lua", "QuestTitles.lua", "QuestTexts.lua", "GossipTexts.lua", "NPCNames.lua",
    "DynamicGossipNPCs.lua", "VoicedLines.lua", "BookTexts.lua", "ZoneLoreData.lua", "SoundLengths.lua",
    # Quest lines with no known speaker: Forever's list is its own (built from Forever's Studio lines by the
    # workspace's tools/build_speaker_gaps.py at release). Copying retail's put 972 retail quest IDs into
    # Forever (sync PR #12, 2026-11-23).
    "SpeakerGaps.lua",
    # Quest givers' creature displays and the Lore pack's picture IDs: each built from its own game's client tables
    # (tools/build_giver_displays.py, tools/lore/build_lore_art.py). Copying retail's put retail's 8,000 givers and
    # retail art IDs into Forever (sync PR #18, 2026-12-11).
    "GiverDisplays.lua", "LoreArt.lua",
    # Gossip clips matched by their words alone: each list names clips in its own game's voice packs. Copying retail's
    # offered Forever 66 clips that none of its packs hold (sync PR #23, 2026-12-31).
    "GossipTextClips.lua",
}
COPY_DIRS = ["Art", "Libs"]
# Not cs_icon.tga: Forever has its own, on an emerald ground (2026-12-31).
COPY_FILES = ["Bindings.xml"]
# Code files only Forever has, which a sync must never remove. None yet.
FOREVER_ONLY = set()


def rename(text):
    # Every reference, including `ForeverMainDB or MainDB`: the same rule as the release builder (the workspace's
    # tools/build_forever_main.py, whose test asserts no SpeakStone_MainDB is left in Forever). Leaving that one
    # form alone made the two builders disagree, so each retail push opened a Forever sync PR (#12, 2026-11-23).
    return re.sub(r"\b%s\b" % RETAIL_DB, FOREVER_DB, text)


def build_toc(retail_toc, forever_toc):
    """Forever's header (interface, title, IDs, SavedVariables), retail's version and file list."""
    head = forever_toc.split("# Libraries", 1)[0]
    version = re.search(r"^## Version:.*$", retail_toc, re.M).group(0)
    head = re.sub(r"^## Version:.*$", version, head, flags=re.M)
    return head + "# Libraries" + retail_toc.split("# Libraries", 1)[1]


def plan(retail, forever):
    """Yield (relative path, new bytes) for every file Forever should hold."""
    for name in sorted(os.listdir(retail)):
        if name.endswith(".lua") and name not in DATA_FILES:
            with open(os.path.join(retail, name), encoding="utf-8") as f:
                yield name, rename(f.read()).encode("utf-8")
    for name in COPY_FILES:
        if os.path.exists(os.path.join(retail, name)):
            with open(os.path.join(retail, name), "rb") as f:
                yield name, f.read()
    for d in COPY_DIRS:
        for root, _, files in os.walk(os.path.join(retail, d)):
            for name in files:
                src = os.path.join(root, name)
                with open(src, "rb") as f:
                    yield os.path.relpath(src, retail), f.read()
    with open(os.path.join(retail, RETAIL_TOC), encoding="utf-8") as f:
        retail_toc = f.read()
    with open(os.path.join(forever, FOREVER_TOC), encoding="utf-8") as f:
        forever_toc = f.read()
    yield FOREVER_TOC, build_toc(retail_toc, forever_toc).encode("utf-8")


def stale(forever, wanted):
    """Files a sync owns in Forever (root .lua code files, everything under COPY_DIRS) that retail no longer has."""
    for name in sorted(os.listdir(forever)):
        if (name.endswith(".lua") and name not in DATA_FILES and name not in FOREVER_ONLY
                and name not in wanted):
            yield name
    for d in COPY_DIRS:
        for root, _, files in os.walk(os.path.join(forever, d)):
            for name in sorted(files):
                rel = os.path.relpath(os.path.join(root, name), forever)
                if rel not in wanted:
                    yield rel


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    check = "--check" in sys.argv
    if len(args) != 2:
        sys.exit(__doc__)
    retail, forever = args
    changed, wanted = [], set()
    for rel, data in plan(retail, forever):
        wanted.add(rel)
        dst = os.path.join(forever, rel)
        if os.path.exists(dst):
            with open(dst, "rb") as f:
                if f.read() == data:
                    continue
        changed.append(rel)
        if not check:
            os.makedirs(os.path.dirname(dst) or ".", exist_ok=True)
            with open(dst, "wb") as f:
                f.write(data)
    removed = list(stale(forever, wanted))
    if not check:
        for rel in removed:
            os.remove(os.path.join(forever, rel))
    for rel in changed:
        print(("out of date: " if check else "updated: ") + rel)
    for rel in removed:
        print(("no longer in retail: " if check else "removed: ") + rel)
    changed += removed
    if check and changed:
        sys.exit(1)
    if not changed:
        print("Forever is up to date.")


if __name__ == "__main__":
    main()
