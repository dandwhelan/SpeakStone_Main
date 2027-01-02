local addonName, addon = ...

-- How SpeakStone's own windows look: the settings, the Journal, the setup (owner, 2026-12-29: "whatever my default add-on
-- menu is, that looks terrible ... make the parchment the default ... themes like that stick with the aesthetics of the
-- game but then also go for some quite original ones ... a terminal ... colourful, all sorts of different options").
--
-- A theme is a palette (as in Theme.lua) and a skin: the picture behind the window and the frame round it. Ten are made
-- of the game's own art, shipped nowhere here and present in both games (retail 12.1.7, Forever 1.60.1); a client
-- without a piece shows the plain colour under it. Six are ours: five drawn by tools/build_menu_art.py into Art/Menu, and
-- BASIC by tools/build_basic_art.py into Art/Basic, with typefaces of their own.
--
-- The menu's theme is menuTheme. The speech bar and subtitles keep their own, uiTheme (Theme.lua), which may be "menu".

local MENU = "Interface\\AddOns\\" .. addonName .. "\\Art\\Menu\\"
local BASIC = "Interface\\AddOns\\" .. addonName .. "\\Art\\Basic\\"

-- --------------------------------------------------------------------------
-- The palettes
-- --------------------------------------------------------------------------

local function RGB(hex, a)
    return { tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255, a }
end

local function Mix(a, b, t, alpha)
    return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t, alpha or 1 }
end

local function Code(c)
    return string.format("|cff%02x%02x%02x", math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5),
        math.floor(c[3] * 255 + 0.5))
end

local BLACK, WHITE = { 0, 0, 0 }, { 1, 1, 1 }

-- c: back, edge, title, text, dim, accent, button, buttonText, lit (a chosen button), litText; optional box, inset,
-- select, voice, edgeSoft, light; hues: a colour for each button in turn, and ring: the frame round a chosen one.
local function Palette(key, c)
    local p = {}
    for name, value in pairs(c) do p[name] = type(value) == "string" and RGB(value) or value end
    local toward = c.light and BLACK or WHITE
    local dead = Mix(p.dim, p.back, 0.28)
    -- Stone, Parchment and Midnight are also the speech bar's, with colours of their own there (Theme.lua).
    local old = addon.Themes[key]
    local theme = { key = key, light = c.light == true }
    theme.title, theme.sub, theme.text, theme.accent = p.title, p.dim, p.text, p.accent
    if old then
        setmetatable(theme, { __index = old })
    else
        theme.back, theme.backEnd = Mix(p.back, BLACK, 0, 0.94), Mix(p.back, BLACK, 0.1, 0.85)
        theme.line = Mix(p.edge, BLACK, 0, 0.6)
        theme.track = c.light and Mix(p.text, BLACK, 0, 0.2) or { 1, 1, 1, 0.14 }
        theme.card = Mix(p.back, toward, 0.08, 0.6)
        theme.border = p.edge
        addon.Themes[key] = theme
    end
    theme.ui = {
        panel = Mix(p.back, BLACK, 0, 1), edge = p.edge, divider = Mix(p.edge, p.back, 0.25, 0.8),
        title = p.title, text = p.text, dim = p.dim, off = dead, accent = p.accent,
        inset = p.inset or Mix(p.back, c.light and WHITE or BLACK, 0.35, 0.55),
        select = p.select or Mix(p.accent, p.back, 0.35, 0.45),
        hover = c.light and { 0.3, 0.17, 0.05, 0.12 } or { 1, 1, 1, 0.09 },
        button = {
            bg = p.button, hover = Mix(p.button, WHITE, 0.14), selected = p.lit, off = Mix(p.button, p.back, 0.7),
            edge = p.buttonEdge or p.edge, text = p.buttonText, textSel = p.litText, textOff = c.light and Mix(p.text, p.back, 0.35) or Mix(p.buttonText, p.back, 0.6),
            hues = p.hues,
        },
        box = { bg = p.box or Mix(p.back, c.light and WHITE or BLACK, 0.45), edge = p.edge, tick = p.accent },
        ring = p.ring,
        flat = c.flat,          -- buttons without the soft light from above
        bar = p.bar,            -- the words on the title bar, where it is not the page they stand on
        barDim = p.barDim,
    }
    theme.titleCode, theme.dimCode, theme.subCode = Code(p.title), Code(p.dim), Code(p.dim)
    theme.voiceCode = Code(p.voice or p.accent)
    return theme
end

-- --------------------------------------------------------------------------
-- The skins
-- --------------------------------------------------------------------------
-- pic      the picture: atlas (the game's) or file (ours), w, h its size, and from = { x0, y0, x1, y1 } the part to use.
--          It covers the window without being squashed; at = { x, y } is what stays when it is cut, 0 to 1.
-- tile     or: a file repeated, `size` across
-- shade    a colour laid over the picture so the words are easy to read
-- over     lines laid over everything (a file repeated)
-- strip    a darker band behind the title
-- frame    a frame of the game's (SpeechGameArt.lua GameFrame), out = how far it stands out
-- rules    or: plain lines round the window, each { out, thick, colour, notch }
-- flow     a line of running dashes under the title, in these colours, with a round node in the middle
-- grow     how far the picture itself stands out past the window, or stays inside its frame
-- type     { text = , title = , scale = , titleScale = }: typefaces

local THEMES = {
    { key = "parchment", label = "Parchment", group = "game", about = "The quest parchment in the game's own metal window.",
      palette = { light = true, back = "d9b983", edge = "6b4522", title = "4a1f08", text = "2b1808", dim = "5e4022",
          accent = "8a3a12", button = "6e4522", buttonText = "f8e6bb", buttonEdge = "3d230d", lit = "c89a52", litText = "2e1504",
          box = "f0dcb0", inset = RGB("fff0cc", 0.38), select = RGB("b0702a", 0.42), voice = "2f2f7a", bar = "ffd100",
          barDim = "c9bfae" },
      skin = { pic = { atlas = "spellbook-background-evergreen-left", w = 806, h = 805, from = { 44, 40, 762, 724 }, at = { 0.5, 0.4 } }, grow = -4,
          frame = "metal" } },
    { key = "stone", label = "Stone", group = "game", about = "Weathered slate in riveted steel.",
      palette = { back = "24272b", edge = "8a7a50", title = "ffd100", text = "f2ecd8", dim = "a9a89e", accent = "f0c25a",
          button = "3b4047", buttonText = "f4dc98", buttonEdge = "6f6750", lit = "7a5f22", litText = "ffffff",
          box = "121416", inset = RGB("0b0d0f", 0.45) },
      skin = { pic = { atlas = "dragonflight-landingpage-background", w = 880, h = 618, from = { 6, 6, 874, 612 } },
          shade = RGB("101316", 0.42), strip = RGB("000000", 0.35), frame = "steel" } },
    { key = "midnight", label = "Midnight", group = "game", about = "The violet frame of Midnight under a starry sky.",
      palette = { back = "0f1234", edge = "7f7fe0", title = "c9c2ff", text = "eef0ff", dim = "a3a9d8", accent = "9f94ff",
          button = "2a2c6e", buttonText = "dcdcff", buttonEdge = "6a6ad0", lit = "6a55d8", litText = "ffffff",
          box = "080a22", inset = RGB("05071c", 0.5), voice = "9be4ff" },
      skin = { pic = { atlas = "talents-background-druid-balance", w = 1612, h = 774, from = { 380, 30, 1320, 744 }, at = { 0.55, 0.2 } },
          shade = RGB("0a0c2a", 0.35), strip = RGB("050618", 0.45), frame = "midnight" } },
    { key = "horde", label = "Horde", group = "game", about = "The Horde's banner behind iron and spikes.",
      palette = { back = "2a0b08", edge = "9a3a22", title = "ffb84d", text = "fbe9da", dim = "c79c88", accent = "ff6a3a",
          button = "6a1710", buttonText = "ffd9a0", buttonEdge = "3a0c08", lit = "c0391c", litText = "ffffff",
          box = "160504", inset = RGB("0e0302", 0.45) },
      skin = { pic = { atlas = "talenttree-horde-background", w = 341, h = 506, from = { 52, 96, 289, 420 }, at = { 0.5, 0.42 } },
          shade = RGB("1c0604", 0.5), strip = RGB("0c0202", 0.5), frame = "horde" } },
    { key = "alliance", label = "Alliance", group = "game", about = "The Alliance's lion on royal blue, framed in gold.",
      palette = { back = "0b1a3a", edge = "c89a3c", title = "ffd76a", text = "eef3ff", dim = "a6b6d8", accent = "ffcf4a",
          button = "1d3f86", buttonText = "ffeab0", buttonEdge = "a07c34", lit = "b8862a", litText = "ffffff",
          box = "061026", inset = RGB("040b1c", 0.45), voice = "8fd0ff" },
      skin = { pic = { atlas = "talenttree-alliance-background", w = 341, h = 506, from = { 52, 80, 289, 420 }, at = { 0.5, 0.42 } },
          shade = RGB("081430", 0.6), strip = RGB("040a1a", 0.5), frame = "alliance" } },
    { key = "tavern", label = "Tavern", group = "game", about = "Oak boards and brass, by the fire.",
      palette = { back = "2b1a0c", edge = "a5723a", title = "ffcf7a", text = "f8e8cf", dim = "c2a27c", accent = "ff9f3a",
          button = "6b3f1b", buttonText = "ffe3ae", buttonEdge = "3a200c", lit = "b06a22", litText = "ffffff",
          box = "160c05", inset = RGB("0c0602", 0.45) },
      skin = { pic = { atlas = "warboard-background", w = 597, h = 502, from = { 8, 8, 589, 494 } }, light = 1.9,
          shade = RGB("2a1405", 0.25), strip = RGB("080401", 0.45), frame = "neutral" } },
    { key = "dream", label = "Emerald Dream", group = "game", about = "The Dream's dark canopy inside fae branches.",
      palette = { back = "05211c", edge = "4fb79a", title = "a8f5cf", text = "e6fff4", dim = "8fc4b0", accent = "5fe0a8",
          button = "11493d", buttonText = "c8ffe4", buttonEdge = "3a8f78", lit = "1f8f68", litText = "ffffff",
          box = "031410", inset = RGB("01100c", 0.45), voice = "a8d8ff" },
      skin = { pic = { atlas = "dragonflight-majorfactions-dream-background", w = 822, h = 580, from = { 6, 6, 816, 574 } }, light = 1.35,
          shade = RGB("03201a", 0.25), strip = RGB("010d0a", 0.5), frame = "fae" } },
    { key = "molten", label = "Molten Core", group = "game", about = "Fire and cracked rock from below.",
      palette = { back = "1f0d06", edge = "c2541a", title = "ffb347", text = "ffeedd", dim = "cf9f80", accent = "ff7a1a",
          button = "5c2008", buttonText = "ffd2a0", buttonEdge = "a8481a", lit = "d4560e", litText = "ffffff",
          box = "0f0502", inset = RGB("080200", 0.5) },
      skin = { pic = { atlas = "talents-background-warlock-destruction", w = 1612, h = 774, from = { 60, 30, 1130, 744 }, at = { 0.7, 0.9 } },
          shade = RGB("160703", 0.38), strip = RGB("080200", 0.5), frame = "steel" } },
    { key = "winter", label = "Northrend", group = "game", about = "Snow on the pines and carved silver.",
      palette = { back = "1b2433", edge = "93a9c4", title = "d8ecff", text = "f1f7ff", dim = "a9bad0", accent = "8fd3ff",
          button = "34496a", buttonText = "e4f1ff", buttonEdge = "7088a8", lit = "4f8fc4", litText = "ffffff",
          box = "0c121c", inset = RGB("080d16", 0.45) },
      skin = { pic = { atlas = "dragonflight-majorfactions-tuskarr-background", w = 820, h = 578, from = { 6, 6, 814, 572 } }, light = 1.25,
          shade = RGB("141d2c", 0.38), strip = RGB("060a12", 0.45), frame = "dragon" } },
    { key = "undermine", label = "Undermine", group = "game", about = "The goblin city's lights, in bronze.",
      palette = { back = "0b1c22", edge = "c08a3e", title = "ffd06a", text = "f3f6ee", dim = "a5b8b4", accent = "3fe0c8",
          button = "17454a", buttonText = "ffe2a4", buttonEdge = "8f6a34", lit = "1f8f8a", litText = "ffffff",
          box = "050f13", inset = RGB("030a0d", 0.5), voice = "7ff0dc" },
      skin = { pic = { atlas = "thewarwithin-majorfactions-rocket-background", w = 820, h = 578, from = { 6, 6, 814, 572 } }, light = 1.5,
          shade = RGB("07161b", 0.32), strip = RGB("02080a", 0.5), frame = "earthen" } },

    { key = "terminal", label = "Terminal", group = "own", about = "Green letters on an old screen.",
      palette = { flat = true, back = "03120a", edge = "2fdc6e", title = "7dffa8", text = "4df088", dim = "2ba75b", accent = "b6ffcb",
          button = "04200f", buttonText = "4df088", buttonEdge = "1f8f49", lit = "39e67a", litText = "02140a",
          box = "010a05", inset = RGB("0a3a1e", 0.35), select = RGB("1f8f49", 0.5), voice = "ffd75e" },
      skin = { pic = { file = "Terminal", w = 256, h = 256 }, over = { file = "Scanlines", size = 16, alpha = 0.55 },
          rules = { { 11, 9, RGB("23241f") }, { 12, 1, RGB("4b4d44") }, { 2, 2, RGB("2fdc6e", 0.8) } },
          type = { text = "VT323-Regular", scale = 1.28 } } },
    { key = "synthwave", label = "Synthwave", group = "own", about = "Neon, a setting sun and a road into it.",
      palette = { flat = true, back = "1a0838", edge = "ff3fb4", title = "ff8bf0", text = "fdeaff", dim = "c79be4", accent = "3df0ff",
          button = "3b1270", buttonText = "8ff6ff", buttonEdge = "d13aa8", lit = "ff3fa4", litText = "ffffff",
          box = "10042a", inset = RGB("0c0322", 0.55), select = RGB("ff3fb4", 0.35), voice = "ffe066" },
      skin = { pic = { file = "Synthwave", w = 1024, h = 512, at = { 0.5, 0.5 } }, shade = RGB("160632", 0.7),
          strip = RGB("0a0220", 0.55), rules = { { 2, 2, RGB("ff3fb4") }, { 5, 1, RGB("3df0ff", 0.9) }, { 9, 4, RGB("ff3fb4", 0.18) } },
          type = { text = "Oxanium-Medium" } } },
    { key = "arcade", label = "Arcade", group = "own", about = "A pixel castle from an eight-bit adventure.",
      palette = { flat = true, back = "1d1450", edge = "ffffff", title = "ffd640", text = "ffffff", dim = "b9b2ee", accent = "58e06a",
          button = "2f63d8", buttonText = "ffffff", buttonEdge = "101040", lit = "e8384f", litText = "ffffff",
          box = "0c0a2c", inset = RGB("0a0830", 0.55), select = RGB("e8384f", 0.5), voice = "60dcff" },
      skin = { pic = { file = "Arcade", w = 1024, h = 512, at = { 1, 1 }, sharp = true }, shade = RGB("120c3c", 0.54),
          strip = RGB("06041c", 0.55), rules = { { 4, 4, RGB("ffffff"), 4 }, { 8, 4, RGB("0a0828"), 8 } },
          type = { text = "Jersey15-Regular", scale = 1.3 } } },
    { key = "glass", label = "Stained glass", group = "own", about = "A cathedral window in every colour.",
      palette = { back = "15121c", edge = "d9a93a", title = "ffd76a", text = "fff8ea", dim = "c4b8cc", accent = "ff8a3a",
          button = "2c4aa8", buttonText = "fff2cc", buttonEdge = "0c0a10", lit = "b8283c", litText = "ffffff",
          box = "0a080e", inset = RGB("08060c", 0.55), select = RGB("b8283c", 0.45), voice = "7fd8ff" },
      skin = { pic = { file = "StainedGlass", w = 1024, h = 1024 }, grow = 20, shade = RGB("100c16", 0.9),
          rules = { { 1, 2, RGB("d9a93a") }, { 22, 3, RGB("141018") }, { 23, 1, RGB("d9a93a") } },
          type = { title = "Metamorphous-Regular", titleScale = 0.9 } } },
    { key = "gazette", label = "Gazette", group = "own", about = "The morning paper, hot off a gnomish press.",
      palette = { light = true, flat = true, back = "ece5d3", edge = "1c1a17", title = "120f0c", text = "221f1a", dim = "5d574c",
          accent = "8f1d1d", button = "e2d9c2", buttonText = "1c1a17", buttonEdge = "3a362f", lit = "1c1a17", litText = "f4eedd",
          box = "f8f4e8", inset = RGB("ffffff", 0.35), select = RGB("8f1d1d", 0.2), voice = "23406e" },
      skin = { tile = { file = "Gazette", size = 256 }, rules = { { 0, 2, RGB("1c1a17") }, { -4, 1, RGB("1c1a17") }, { 10, 10, RGB("d8cfb8") },
              { 11, 1, RGB("1c1a17", 0.8) } },
          type = { text = "IMFePIrm28P", scale = 1.08, title = "UnifrakturMaguntia-Book", titleScale = 1.12 } } },
    -- After Richard Russell's Inverter, a program in BBC BASIC (owner, 2027-01-02: "make an interface based on this bbc
    -- basic too"): a black screen, words and keys in pastels, a red frame round the key that is on, lines of dashes that
    -- run to a node. Drawn anew, nothing of that program's. Players see "BASIC": the rest of the name is the BBC's.
    { key = "basic", label = "BASIC", group = "own", about = "A home computer's screen: black, with pastel keys and a line of running dashes.",
      palette = { flat = true, back = "000000", edge = "9a9a9a", title = "ffffff", text = "e8e8e8", dim = "a4a4a4", accent = "c0ffff",
          button = "101010", buttonText = "c0ffff", buttonEdge = "9a9a9a", lit = "ffffc0", litText = "000000",
          box = "000000", inset = RGB("ffffff", 0.06), select = RGB("c0c0ff", 0.28), voice = "ffffc0", ring = "ff4040",
          hues = { RGB("c0ffff"), RGB("ffffc0"), RGB("ffc0ff"), RGB("c0c0ff"), RGB("c0ffc0"), RGB("ffb8b8") } },
      skin = { flow = { RGB("ffff00"), RGB("5a5aff"), RGB("ff4040"), RGB("00e000") }, rules = { { 2, 2, RGB("c0c0c0"), 4 } },
          type = { text = "SpeakStoneBasicNarrow", scale = 1.02, title = "SpeakStoneBasic", titleScale = 0.95 } } },
}

addon.MenuThemes = {}           -- in the order they are offered
local byKey = {}
for _, spec in ipairs(THEMES) do
    local theme = Palette(spec.key, spec.palette)
    theme.label, theme.about, theme.group, theme.skin = spec.label, spec.about, spec.group, spec.skin
    addon.MenuThemes[#addon.MenuThemes + 1], byKey[spec.key] = theme, theme
end
addon.ThemeOrder = {}
for i, theme in ipairs(addon.MenuThemes) do addon.ThemeOrder[i] = theme.key end

function addon.MenuTheme()
    return byKey[SpeakStone_MainDB and SpeakStone_MainDB.menuTheme] or byKey.parchment
end

function addon.SetMenuTheme(key)
    if not byKey[key] or not SpeakStone_MainDB then return end
    SpeakStone_MainDB.menuTheme = key
    addon.ThemeChanged()
end

-- --------------------------------------------------------------------------
-- The typefaces
-- --------------------------------------------------------------------------
-- Latin letters only: other clients keep the game's fonts, as does one that cannot load a new file yet.

local NOT_LATIN = { ruRU = true, koKR = true, zhCN = true, zhTW = true }
local TITLE_FROM = 15           -- letters this big are a heading

local function Face(name)
    if not name or NOT_LATIN[GetLocale()] or not addon.FontUsable then return nil end
    local folder = name == "Metamorphous-Regular" and "Art\\Looks\\" or name:find("^SpeakStoneBasic") and "Art\\Basic\\"
        or "Art\\Menu\\"
    local entry = { key = "_menu_" .. name, path = "Interface\\AddOns\\" .. addonName .. "\\" .. folder .. name .. ".ttf" }
    return addon.FontUsable(entry) and entry.path or nil
end

local function Same(a, b)
    return a and b and a:lower():gsub("/", "\\") == b:lower():gsub("/", "\\")
end

-- The client needs a moment for a typeface it has not drawn yet. Until then a text still answers with the one before, and
-- words given one while out of sight can come up as nothing at all (owner's screenshots, 2026-12-29: the Terminal's letters
-- staying on in every theme after it, a tick and a button with no words). So a text's own typeface is read once, before any
-- theme's goes on it, and never again; and each text dressed is looked at again a moment later, and as it comes into view.
local SETTLE = { 0.1, 0.6 }
local settling, unseen, due = {}, setmetatable({}, { __mode = "k" }), false

local function Again(fs, last)
    local own = fs.ssType
    if not own then return end
    if not Same(fs:GetFont(), own.now) then fs:SetFont(own.now, own.nowSize, own.flags) end
    if last and not fs:GetFont() then
        own.now, own.nowSize = own.path, own.size       -- it cannot be had: words in the game's typeface, not none
        fs:SetFont(own.path, own.size, own.flags)
    end
    -- Written again, so they are drawn. What is being typed in a box is left alone.
    local box = fs:GetParent()
    if fs:GetObjectType() == "FontString" and not (box and box:GetObjectType() == "EditBox" and box.hint ~= fs) then
        local words = fs:GetText()
        if words then
            fs:SetText("")
            fs:SetText(words)
        end
    end
end

local function Settle()
    due = false
    local wait
    for fs, times in pairs(settling) do
        local more = SETTLE[times + 1]
        pcall(Again, fs, not more)
        settling[fs] = more and times + 1 or nil
        wait = wait or more
    end
    if wait then
        due = true
        C_Timer.After(wait, Settle)
    end
end

local function LookAgain(fs)
    settling[fs] = 1
    if not due then
        due = true
        C_Timer.After(SETTLE[1], Settle)
    end
end

local function Seen(parent)
    local texts = unseen[parent]
    unseen[parent] = {}
    for fs in pairs(texts) do
        pcall(Again, fs)
        LookAgain(fs)
    end
end

local function LookWhenSeen(fs)
    local parent = fs:GetParent()
    if not parent then return end
    if not unseen[parent] then
        unseen[parent] = {}
        parent:HookScript("OnShow", Seen)
    end
    unseen[parent][fs] = true
end

-- A window's text in the menu theme's typeface, or back in its own, which is kept on it (ssType: path, size, flags; now,
-- nowSize = what it wears). Text in the player's reading font is left alone (ssOwnType).
function addon.MenuType(fs, theme)
    if fs.ssOwnType or not fs.GetFont then return end
    local own = fs.ssType
    if not own then
        local path, size, flags = fs:GetFont()
        if not path or not size or size <= 0 then return end
        own = { path = path, size = size, flags = flags or "", now = path, nowSize = size }
        fs.ssType = own
    end
    local spec = (theme or addon.MenuTheme()).skin.type
    local title = spec and spec.title and own.size >= TITLE_FROM
    local face = spec and Face(title and spec.title or spec.text)
    local path, size = own.path, own.size
    if face then path, size = face, size * (title and spec.titleScale or spec.scale or 1) end
    if own.now == path and own.nowSize == size then return end
    own.now, own.nowSize = path, size
    fs:SetFont(path, size, own.flags)
    LookAgain(fs)
    if not fs:IsVisible() then LookWhenSeen(fs) end
end

-- The same for a text its maker puts in another typeface after it was made, which would otherwise be read back from it:
-- one of the game's font objects by its name, or a file with a size and flags.
function addon.MenuFont(fs, font, size, flags)
    if size then
        fs:SetFont(font, size, flags or "")
    else
        fs:SetFontObject(font)
        if _G[font] then font, size, flags = _G[font]:GetFont() end
    end
    fs.ssType = font and size and size > 0 and { path = font, size = size, flags = flags or "", now = font, nowSize = size } or nil
    addon.MenuType(fs)
end

-- --------------------------------------------------------------------------
-- Drawing a skin behind a window
-- --------------------------------------------------------------------------

local function Colour(t, c, alpha)
    t:SetColorTexture(c[1], c[2], c[3], alpha or c[4] or 1)
end

-- Cover the box `w` by `h` with the picture, cutting what does not fit.
local function Cover(t, pic, info, w, h)
    local from = pic.from or { 0, 0, pic.w, pic.h }
    local x0, y0, x1, y1 = from[1], from[2], from[3], from[4]
    local fw, fh = x1 - x0, y1 - y0
    local k = math.min(fw / w, fh / h)
    local cw, ch = w * k, h * k
    local at = pic.at or { 0.5, 0.5 }
    x0, y0 = x0 + (fw - cw) * at[1], y0 + (fh - ch) * at[2]
    local l, r, a, b = 0, 1, 0, 1
    if info then l, r, a, b = info.leftTexCoord, info.rightTexCoord, info.topTexCoord, info.bottomTexCoord end
    local u, v = (r - l) / pic.w, (b - a) / pic.h
    t:SetTexCoord(l + x0 * u, l + (x0 + cw) * u, a + y0 * v, a + (y0 + ch) * v)
end

local function Atlas(name)
    return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name) or nil
end

-- Dashes along a texture `width` wide, moved on by `gone` (in units).
local DASH = 16
function addon.RunDashes(t, width, gone)
    local from = -gone / DASH % 1
    t:SetTexCoord(from, from + width / DASH, 0, 1)
end

-- The line under the title: a stretch of dashes for each colour, all running to the right, and the node over the middle.
local function BuildFlow(art, colours)
    local parts = {}
    for i, colour in ipairs(colours) do
        local t = art:CreateTexture(nil, "BORDER")
        t:SetTexture(BASIC .. "Dashes.tga", "REPEAT", "REPEAT")
        t:SetVertexColor(colour[1], colour[2], colour[3], 1)
        t:SetHeight(4)
        parts[i] = t
    end
    local node = art:CreateTexture(nil, "ARTWORK")
    node:SetTexture(BASIC .. "Node.tga")
    node:SetSize(9, 9)
    node:SetPoint("CENTER", art, "TOP", 0, -32)
    local each, gone = 0, 0
    local function Draw()
        for _, t in ipairs(parts) do addon.RunDashes(t, each, gone) end
    end
    local mover = CreateFrame("Frame", nil, art)
    mover:SetScript("OnUpdate", function(_, elapsed)
        if each <= 0 or not addon.MotionOn() then return end
        gone = (gone + elapsed * DASH) % DASH
        Draw()
    end)
    return function(width)
        each = (width - 28) / #parts
        for i, t in ipairs(parts) do
            t:ClearAllPoints()
            t:SetPoint("LEFT", art, "TOPLEFT", 14 + (i - 1) * each, -32)
            t:SetWidth(each)
        end
        Draw()
    end
end

local function BuildSkin(host, theme)
    local skin = theme.skin
    local art = CreateFrame("Frame", nil, host)
    art:SetAllPoints()
    local inset = math.max(0, -(skin.grow or 0))
    local back = art:CreateTexture(nil, "BACKGROUND", nil, -8)
    back:SetPoint("TOPLEFT", inset, -inset)
    back:SetPoint("BOTTOMRIGHT", -inset, inset)
    Colour(back, theme.ui.panel)
    local pic, info, tile, over, border
    local grow = skin.grow or 0
    if skin.pic then
        info = skin.pic.atlas and Atlas(skin.pic.atlas)
        if info or skin.pic.file then
            pic = art:CreateTexture(nil, "BACKGROUND", nil, -6)
            pic:SetPoint("TOPLEFT", -grow, grow)
            pic:SetPoint("BOTTOMRIGHT", grow, -grow)
            if info then
                pic:SetTexture(info.file or info.filename)
            else
                pic:SetTexture(MENU .. skin.pic.file .. ".tga", nil, nil, skin.pic.sharp and "NEAREST" or nil)
            end
        end
    elseif skin.tile then
        tile = art:CreateTexture(nil, "BACKGROUND", nil, -6)
        tile:SetAllPoints()
        tile:SetTexture(MENU .. skin.tile.file .. ".tga", "REPEAT", "REPEAT")
    end
    if pic and skin.light then
        -- The game's art at its darkest: the same picture once more, added to itself.
        local more = art:CreateTexture(nil, "BACKGROUND", nil, -5)
        more:SetAllPoints(pic)
        more:SetTexture(info.file or info.filename)
        more:SetBlendMode("ADD")
        more:SetAlpha(math.min(1, skin.light - 1))
        art.more = more
    end
    if skin.shade then
        local shade = art:CreateTexture(nil, "BACKGROUND", nil, -4)
        shade:SetAllPoints()
        Colour(shade, skin.shade)
    end
    if skin.strip then
        local strip = art:CreateTexture(nil, "BACKGROUND", nil, -3)
        strip:SetPoint("TOPLEFT")
        strip:SetPoint("TOPRIGHT")
        strip:SetHeight(32)
        Colour(strip, skin.strip)
    end
    for _, rule in ipairs(skin.rules or {}) do
        local out, thick, colour, notch = rule[1], rule[2], rule[3], rule[4] or 0
        for side = 1, 4 do
            local t = art:CreateTexture(nil, "BORDER")
            Colour(t, colour)
            if side == 1 then
                t:SetPoint("TOPLEFT", -out + notch, out)
                t:SetPoint("TOPRIGHT", out - notch, out)
                t:SetHeight(thick)
            elseif side == 2 then
                t:SetPoint("BOTTOMLEFT", -out + notch, -out)
                t:SetPoint("BOTTOMRIGHT", out - notch, -out)
                t:SetHeight(thick)
            else
                local at, x = side == 3 and "LEFT" or "RIGHT", side == 3 and -out or out
                local short = notch > 0 and notch or thick
                t:SetPoint("TOP" .. at, x, out - short)
                t:SetPoint("BOTTOM" .. at, x, -out + short)
                t:SetWidth(thick)
            end
        end
    end
    if skin.over then
        -- Over the words too, so in a frame of its own that the mouse goes through.
        art.top = CreateFrame("Frame", nil, art)
        art.top:SetAllPoints()
        over = art.top:CreateTexture(nil, "OVERLAY")
        over:SetAllPoints()
        over:SetTexture(MENU .. skin.over.file .. ".tga", "REPEAT", "REPEAT")
        over:SetAlpha(skin.over.alpha or 1)
    end
    if skin.frame and addon.GameFrame then border = addon.GameFrame(art, skin.frame) end
    local flow = skin.flow and BuildFlow(art, skin.flow)

    local laidW, laidH
    local function Lay()
        local w, h = art:GetWidth() or 0, art:GetHeight() or 0
        if w <= 0 or h <= 0 or w == laidW and h == laidH then return end
        laidW, laidH = w, h
        if pic then
            Cover(pic, skin.pic, info, w + 2 * grow, h + 2 * grow)
            if art.more then Cover(art.more, skin.pic, info, w, h) end
        end
        if tile then tile:SetTexCoord(0, w / skin.tile.size, 0, h / skin.tile.size) end
        if over then over:SetTexCoord(0, 1, 0, h / skin.over.size) end
        if border then border(w, h) end
        if flow then flow(w) end
    end
    art:SetScript("OnSizeChanged", Lay)
    art.Lay = Lay
    Lay()
    return art
end

-- Dress `host` in a theme (the menu's own unless given). Each skin is made once per window and kept.
function addon.MenuSkin(host, theme)
    theme = theme or addon.MenuTheme()
    host.ssSkins = host.ssSkins or {}
    local art = host.ssSkins[theme.key]
    if not art then
        art = BuildSkin(host, theme)
        host.ssSkins[theme.key] = art
    end
    for key, other in pairs(host.ssSkins) do other:SetShown(key == theme.key) end
    if host.ssPage ~= art then
        if host.ssPage then addon.StopEffect(host) end
        host.ssPage = art          -- what an effect opens (Effects.lua)
    end
    -- One level under the window's own words; the lines of a screen over everything in it.
    if host:GetFrameLevel() < 2 then host:SetFrameLevel(2) end
    art:SetFrameLevel(host:GetFrameLevel() - 1)
    if art.top then art.top:SetFrameLevel(host:GetFrameLevel() + 200) end
    art.Lay()
end
