# SpeakStone: WoW quest voiceover addon that reads quests aloud

![SpeakStone: a quest line on the speech bar, with the words lit as they are spoken](docs/images/github_hero_1920x1080.jpg)

**SpeakStone is a free quest voiceover addon for World of Warcraft (retail).** It reads quest text, NPC gossip, books and zone lore aloud, in voices similar to the in-game characters, and lights up each word as it is spoken.

**[Download on CurseForge](https://www.curseforge.com/wow/addons/speakstone-retail)** · [All voice packs](https://speakstone.beanw.co.uk/addons) · [SpeakStone for WoW Forever](https://github.com/dandwhelan/SpeakStone_Forever_Main) · [Changelog](CHANGELOG.md)

Unofficial; not affiliated with Blizzard Entertainment.

## What you will hear

| Quest lines | NPC greetings | Book pages | Lore stories |
|:-:|:-:|:-:|:-:|
| 72,000+ | 19,000+ | 3,000+ | 7,700+ |

One character keeps one voice across quests, greetings and books. Stories of zones, towns, dungeons, raids and bosses are told the first time you find them.

## How it works

![You talk to someone, SpeakStone finds the line, you hear it](docs/images/how_it_works_1920x1080.jpg)

1. **This addon is the player.** It holds the settings, the Journal and the text, but no audio.
2. **The voice packs hold the audio.** Each pack is its own addon. Install the ones for what you play; a line whose pack is missing is silent.
3. **When a quest, greeting, book or new place comes up,** SpeakStone looks for its line in your packs and plays it. Nothing else has to run, and your computer's system voice is not used.

## Features

### A speech bar that suits you

![Fifteen new looks for the speech bar](docs/images/fifteen_looks_2560x1440.jpg)

- Fifteen new looks. New players start on Keystone, and an existing bar stays as it is
- Any size, one to six lines, with unroll, unfold, drop-in and pop-up openings
- Words light up as they are spoken
- Pause, Replay, Stop and Report stay out of sight until you point at the bar
- Prefer words only? Subtitles, or subtitles that drift away into the stars

| | |
|---|---|
| ![Any size](docs/images/any_size_1920x1080.jpg) | ![Subtitles in the stars](docs/images/subtitles_in_the_stars_1920x1080.jpg) |
| Any size, one to six lines | Subtitles that drift into the stars |

### Stories for the places you find

![A story card for a dungeon](docs/images/story_card_1920x1080.jpg)

With the Lore pack, a story opens with a painting of the place and then shrinks to your speech bar. You can keep the painting, or see the whole story at once.

### It fits how you play

- **Walk away and keep listening.** The next line waits its turn, and chat replies can queue too
- **Blizzard's own voice acting first,** or mute it and start at once
- **Sound your way.** Voices follow Master, Effects, Music, Ambience or Dialog volume, and can lower the music and ambience while they play
- **Quiet when it matters:** in combat, in dungeons, raids and battlegrounds, or on flight paths
- **Controllers and TV.** Xbox and PlayStation prompts and a TV / Sofa size. On PlayStation the light bar follows the voice, and PlayStation 5 triggers tick as lines start and stop
- **Easy-reading fonts:** Atkinson Hyperlegible, Lexend, Andika and OpenDyslexic
- **Works with Dialogue UI**
- **The Journal:** find and replay every voiced quest, greeting, book and story
- **Fifteen menu themes** and settings you can search

| | |
|---|---|
| ![The setup](docs/images/setup_1920x1080.jpg) | ![Settings](docs/images/settings_1920x1080.jpg) |
| A six-step setup | Settings by what you hear and see |
| ![Menu themes](docs/images/fifteen_themes_2560x1440.jpg) | ![Controller light bar](docs/images/controller_1920x1080.jpg) |
| Fifteen menu themes | The light bar follows the voice |

## Install

1. **SpeakStone** (this addon: no audio)
2. The voice packs for what you play, each its own addon:

| Pack | What it holds |
|---|---|
| [Classic Part 1](https://github.com/dandwhelan/SpeakStone_Pack_Classic_Part1), [Part 2](https://github.com/dandwhelan/SpeakStone_Pack_Classic_Part2), [The Burning Crusade](https://github.com/dandwhelan/SpeakStone_Pack_TheBurningCrusade), [Wrath of the Lich King](https://github.com/dandwhelan/SpeakStone_Pack_WrathoftheLichKing), [Cataclysm Part 1](https://github.com/dandwhelan/SpeakStone_Pack_Cataclysm_Part1), [Part 2](https://github.com/dandwhelan/SpeakStone_Pack_Cataclysm_Part2), [Mists of Pandaria](https://github.com/dandwhelan/SpeakStone_Pack_MistsofPandaria), [Warlords of Draenor](https://github.com/dandwhelan/SpeakStone_Pack_WarlordsofDraenor), [Legion](https://github.com/dandwhelan/SpeakStone_Pack_Legion), [Battle for Azeroth](https://github.com/dandwhelan/SpeakStone_Pack_BattleforAzeroth), [Shadowlands](https://github.com/dandwhelan/SpeakStone_Pack_Shadowlands), [Dragonflight](https://github.com/dandwhelan/SpeakStone_Pack_Dragonflight), [The War Within](https://github.com/dandwhelan/SpeakStone_Pack_TheWarWithin), [Midnight](https://github.com/dandwhelan/SpeakStone_Pack_Midnight) | Quests |
| [Chatter Part 1](https://github.com/dandwhelan/SpeakStone_Pack_Chatter_Part1), [Part 2](https://github.com/dandwhelan/SpeakStone_Pack_Chatter_Part2), [Part 3](https://github.com/dandwhelan/SpeakStone_Pack_Chatter_Part3) | NPC greetings and books |
| [SpeakStone Lore Voices](https://github.com/dandwhelan/SpeakStone_Pack_Lore) | Zone, dungeon and boss stories |

3. Log in and follow the setup.

Playing WoW Forever? Use [SpeakStone Forever](https://github.com/dandwhelan/SpeakStone_Forever_Main) instead.

Keep the addon and the packs on the same release. The Journal's Packs page lists the packs you have, and shows when each one last played.

## Commands

| Command | What it does |
|---|---|
| `/ss` | Settings |
| `/ss welcome` | The setup, step by step |
| `/ss journal` | Every voiced line, to find and replay |
| `/ss lore` | The lore stories |
| `/ss pause`, `/ss replay`, `/ss stop` | Control the voice |
| `/ss find <words>` | Search the settings |
| `/ss report` | Report the line that is playing |
| `/ss export` | Copy the text of lines with no voice yet |
| `/ss help` | All commands |

Minimap button: left-click for settings, right-click for the player menu, middle-click to pause or resume, Shift-click to replay.

## Help fill the gaps

Lines with no voice yet are saved as you play. Copy them with `/ss export` and paste them on [speakstone.beanw.co.uk](https://speakstone.beanw.co.uk), or let the free **SpeakStone Worker** app (Windows and Linux) send them for you. It also keeps your SpeakStone addons up to date. You can **lend your voice** on the website too: a person listens to every take, and you can withdraw at any time.

## Common questions

**Is there a WoW addon that reads quests aloud?**
Yes, this one. SpeakStone reads quest text, NPC gossip, books and lore aloud, for free.

**Which game versions does it work with?**
Retail. WoW Forever has [its own addon](https://github.com/dandwhelan/SpeakStone_Forever_Main).

**Does it use my computer's text to speech voice?**
No. The lines are audio files in the voice packs, so no other program has to run.

**Does it help with dyslexia or tired eyes?**
It can. It reads aloud, highlights each word as it is spoken, and has big text and easy-reading fonts.

**Are all quests voiced?**
Not every one yet. New lines arrive with the voice pack updates.

**Does it work in other languages?**
The voices are in English. NPC greetings and books are also recognised when the game is in German, French, Spanish, Italian, Portuguese, Russian, Korean or Chinese.

## Releases

A pushed `vX.Y.Z` tag packages the addon for CurseForge and Wago (`.github/workflows/release.yml`). Code pushed here is copied to SpeakStone Forever as a pull request (`sync-forever.yml`).

---

Pictures show SpeakStone's own windows over the game's loading screen paintings. World of Warcraft and its characters, text and art belong to Blizzard Entertainment.

Unofficial; not affiliated with Blizzard Entertainment.
