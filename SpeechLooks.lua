local addonName, addon = ...

-- The speech bar's drawn looks (speechBar = "scroll", "keystone", ...; owner, 2026-12-29: "a vast variety of different
-- speech bar interfaces that they can pick"). Each is only data: SpeechFrame.lua lays every one of them out the same way.
--
--   w                     the bar's width; its height follows the lines shown (never under minH)
--   left, right           from its edges to the text
--   face                  the round picture: size, corner of the bar it hangs from, x, y
--   nameTop, nameLeft, nameRight, nameBottom   the speaker's name, from the top (or the bottom: a signature)
--   subTop                the quest's name; unset, it follows under the name. subInline: beside the name instead
--   titleBar              name and quest side by side, centred in a title bar whose middle is this far down
--   clear                 the text starts no higher than this
--   timeRow, timeLeft, timeRight, timeGap, textBottom   the progress line and its times, and the text's end, from the bottom
--   art                   one picture in three parts: a top and a bottom that keep their shape, a middle that stretches;
--                         or build: a function that makes the whole frame (SpeechGameArt.lua)
--   tag                   a label behind the name, as wide as the name
--   lines                 how many lines show unless the player picked; shrink: fewer for a line that needs fewer
--
-- The pictures and their sizes come from tools/build_speech_looks.py.
--
-- The looks made of the game's own art add themselves to this table: SpeechGameArt.lua.

local ART = "Interface\\AddOns\\" .. addonName .. "\\Art\\"
local LOOKS = ART .. "Looks\\"

-- Latin letters only, so a Russian, Korean or Chinese client keeps the game's fonts, as does one that cannot load the
-- files yet (new files need a full client restart).
local CRIMSON = { key = "_scroll_text", path = ART .. "Scroll\\CrimsonPro-Medium.ttf" }
local CRIMSON_ITALIC = { key = "_scroll_italic", path = ART .. "Scroll\\CrimsonPro-MediumItalic.ttf" }
local ALEGREYA = { key = "_look_alegreya", path = LOOKS .. "AlegreyaSans-Medium.ttf" }
local ALEGREYA_ITALIC = { key = "_look_alegreya_italic", path = LOOKS .. "AlegreyaSans-MediumItalic.ttf" }
local BALOO = { key = "_look_baloo", path = LOOKS .. "Baloo2-SemiBold.ttf" }
local LEXEND = { key = "_look_lexend", path = "Interface\\AddOns\\" .. addonName .. "\\Fonts\\Lexend-Regular.ttf" }

local function Title(name)
    return { key = "_look_" .. name, path = LOOKS .. name .. ".ttf" }
end

addon.SpeechLooks = {
    scroll = {
        label = "Scroll", tooltip = "A parchment scroll between gold rods: words darken as they are read.",
        w = 560, left = 34, right = 34,
        face = { size = 50, at = "TOPRIGHT", x = -34, y = -21 },
        nameTop = 24, nameLeft = 34, nameRight = 96, clear = 75,
        timeRow = 29, timeLeft = 34, timeRight = 34, timeGap = 38, textBottom = 42,
        nameSize = 23, subSize = 14, timeSize = 14, textUp = 3,
        fonts = { title = { key = "_scroll_title", path = ART .. "Scroll\\IMFeENsc28P.ttf" },
            text = CRIMSON, italic = CRIMSON_ITALIC },
        ink = {
            text = { 0.13, 0.09, 0.05 }, title = { 0.13, 0.09, 0.05 }, sub = { 0.63, 0.11, 0.09 },
            narr = { 0.62, 0.22, 0.17 }, quiet = { 0.42, 0.33, 0.2 },
            live = { 0.63, 0.11, 0.09 }, ring = { 0.62, 0.45, 0.18 }, track = { 0.42, 0.33, 0.2, 0.3 },
        },
        unread = "|cff8a7650", narrUnread = "|cffbd8270",
    },
    keystone = {
        label = "Keystone", tooltip = "Pale marble with a gold rim, the speaker set in the arch on top.",
        w = 500, left = 44, right = 44, centre = true,
        face = { size = 62, at = "TOP", x = 0, y = -8 },
        nameTop = 74, nameLeft = 44, nameRight = 44, clear = 96,
        timeRow = 33, timeLeft = 44, timeRight = 44, timeGap = 38, textBottom = 47,
        nameSize = 23, subSize = 16, subFont = "text", timeSize = 13, textUp = 3,
        art = { file = LOOKS .. "Keystone.tga", h = 140, top = 86, bottom = 46, u = 875 / 1024, v = 245 / 256 },
        fonts = { title = Title("CormorantSC-Bold"), text = CRIMSON, italic = CRIMSON_ITALIC },
        ink = {
            text = { 0.17, 0.11, 0.04 }, title = { 0.35, 0.23, 0.06 }, sub = { 0.54, 0.37, 0.12 },
            narr = { 0.55, 0.25, 0.12 }, quiet = { 0.48, 0.38, 0.2 },
            live = { 0.71, 0.54, 0.23 }, ring = { 0.79, 0.6, 0.24 }, track = { 0.55, 0.45, 0.25, 0.35 },
        },
        unread = "|cff8d8064", narrUnread = "|cffb89070",
    },
    banner = {
        label = "War banner", tooltip = "A tall red war banner hanging from a pole. Narrow, so it shows more lines.",
        w = 280, left = 40, right = 40, centre = true, lines = 6, shrink = true,
        face = { size = 60, at = "TOP", x = 0, y = -38 },
        nameTop = 116, nameLeft = 34, nameRight = 34, subLines = 2,
        timeRow = 69, timeLeft = 40, timeRight = 40, timeGap = 30, textBottom = 82,
        nameSize = 19, subSize = 15, subFont = "text", timeSize = 13, textUp = 2,
        art = { file = LOOKS .. "Banner.tga", h = 208, top = 118, bottom = 82, u = 490 / 512, v = 364 / 512 },
        fonts = { title = Title("Metamorphous-Regular"), text = ALEGREYA, italic = ALEGREYA_ITALIC },
        dark = true,
        ink = {
            text = { 1, 1, 1 }, title = { 1, 0.88, 0.63 }, sub = { 0.95, 0.71, 0.54 },
            narr = { 1, 0.8, 0.62 }, quiet = { 0.95, 0.75, 0.62 },
            live = { 1, 0.81, 0.35 }, ring = { 0.23, 0.04, 0.04 }, track = { 0.15, 0.02, 0.03, 0.7 },
        },
        unread = "|cffdf9a90", narrUnread = "|cffcf8f78",
    },
    bubble = {
        label = "Storybook", tooltip = "A comic speech bubble with the speaker beside it.",
        w = 580, left = 124, right = 30, minH = 138,
        face = { size = 78, at = "BOTTOMLEFT", x = 4, y = 6 },
        nameTop = 8, nameLeft = 122, nameRight = 60, subTop = 47, clear = 49,
        timeRow = 35, timeLeft = 124, timeRight = 30, timeGap = 36, textBottom = 46,
        nameSize = 20, subSize = 16, timeSize = 13, textUp = 1,
        art = { file = LOOKS .. "Bubble.tga", h = 140, top = 54, bottom = 78, u = 1015 / 1024, v = 245 / 256 },
        tag = { file = LOOKS .. "BubbleTag.tga", x = -15, y = 7, h = 38, pad = 34, u = 448 / 512, v = 66.5 / 128 },
        fonts = { title = Title("Chewy-Regular"), text = BALOO, italic = BALOO },
        ink = {
            text = { 0.16, 0.1, 0.23 }, title = { 1, 1, 1 }, sub = { 0.54, 0.23, 0.69 },
            narr = { 0.6, 0.25, 0.5 }, quiet = { 0.45, 0.38, 0.55 },
            live = { 1, 0.37, 0.62 }, ring = { 1, 0.99, 0.96 }, halo = { 0.23, 0.14, 0.32, 1 },
            track = { 0.85, 0.79, 0.9, 1 },
        },
        unread = "|cff9186a3", narrUnread = "|cffb990b4",
    },
    card = {
        label = "Hero card", tooltip = "A gold-edged playing card with the speaker on it. Narrow, so it shows more lines.",
        w = 270, left = 26, right = 26, centre = true, lines = 5, shrink = true,
        face = { size = 80, at = "TOP", x = 0, y = -20 },
        nameTop = 109, nameLeft = 26, nameRight = 26, subTop = 146, subLines = 2, clear = 148,
        timeRow = 26, timeLeft = 26, timeRight = 26, timeGap = 30, textBottom = 40,
        nameSize = 19, subSize = 16, timeSize = 13, textUp = 2,
        art = { file = LOOKS .. "Card.tga", h = 192, top = 150, bottom = 34, u = 472.5 / 512, v = 336 / 512 },
        fonts = { title = Title("BerkshireSwash-Regular"), text = ALEGREYA, italic = ALEGREYA_ITALIC },
        dark = true,
        ink = {
            text = { 1, 1, 1 }, title = { 1, 0.95, 0.82 }, sub = { 1, 0.85, 0.54 },
            narr = { 0.85, 0.92, 0.7 }, quiet = { 0.72, 0.82, 0.68 },
            live = { 0.91, 0.75, 0.42 }, ring = { 0.85, 0.65, 0.27 }, track = { 0.03, 0.08, 0.05, 0.75 },
        },
        unread = "|cff8fb090", narrUnread = "|cff7f9c78",
    },
    letter = {
        label = "Letter", tooltip = "A letter signed by the speaker and closed with their wax seal.",
        w = 540, left = 34, right = 40, minH = 176,
        face = { size = 54, at = "BOTTOMRIGHT", x = -41, y = 23 },
        nameBottom = 53, nameLeft = 34, nameRight = 160, subTop = 20, clear = 24,
        timeRow = 38, timeLeft = 34, timeRight = 150, timeGap = 38, textBottom = 95,
        nameSize = 30, subSize = 19, subFont = "text", timeSize = 13, textUp = 3,
        art = { file = LOOKS .. "Letter.tga", h = 176, top = 52, bottom = 116, u = 945 / 1024, v = 308 / 512 },
        fonts = { title = Title("PinyonScript-Regular"), text = CRIMSON, italic = CRIMSON_ITALIC },
        ink = {
            text = { 0.14, 0.1, 0.06 }, title = { 0.16, 0.23, 0.42 }, sub = { 0.35, 0.13, 0.09 },
            narr = { 0.55, 0.22, 0.14 }, quiet = { 0.48, 0.42, 0.3 },
            live = { 0.64, 0.13, 0.11 }, ring = { 0.4, 0.06, 0.05 }, track = { 0.6, 0.52, 0.36, 0.4 },
        },
        unread = "|cff8f836a", narrUnread = "|cffbb8f7c",
    },
    ribbon = {
        label = "Ribbon", tooltip = "The smallest: one line at a time in a slim dark ribbon.",
        w = 560, left = 68, right = 24, lines = 1,
        face = { size = 54, at = "LEFT", x = 0, y = -9 },
        nameTop = 1, nameLeft = 68, nameRight = 24, subInline = true, clear = 28,
        timeRow = 13, timeLeft = 68, timeRight = 24, timeGap = 30, textBottom = 23,
        nameSize = 13, subSize = 13, timeSize = 11, textUp = 0,
        art = { file = LOOKS .. "Ribbon.tga", h = 76, top = 44, bottom = 24, u = 980 / 1024, v = 133 / 256 },
        fonts = { title = LEXEND, text = LEXEND },
        dark = true, headShadow = true,
        ink = {
            text = { 1, 1, 1 }, title = { 1, 0.77, 0.42 }, sub = { 1, 1, 1 },
            narr = { 0.95, 0.82, 0.6 }, quiet = { 0.75, 0.7, 0.64 },
            live = { 1, 0.65, 0.23 }, ring = { 0.79, 0.52, 0.23 }, track = { 1, 1, 1, 0.18 },
        },
        unread = "|cffa39a90", narrUnread = "|cff948468",
    },
}

-- In the order the settings show them.
addon.SpeechLookOrder = { "scroll", "keystone", "banner", "bubble", "card", "letter", "ribbon" }
