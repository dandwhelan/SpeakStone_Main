local addonName, addon = ...

-- The speech frame: who is talking, what they are saying, and pause / stop /
-- replay, for narration that carries on after its window has closed -- the
-- player walked away, or the quest was auto-accepted (owner, 2026-10-05).
-- The cinematic-bar layout from docs/npc-speech-frame-mockups.html. The
-- text is shown whole, scrolled with the mouse wheel; following the voice
-- line by line is for later.
--
-- Driven by three notices from the playback code in SpeakStone_Main.lua --
-- "start", "finish" and "stop" -- and by the clip's own soundData, which
-- carries the text, title and NPC captured at play time.
--
-- Two limits are the client's:
-- * Nothing reports where a clip is. The timer is worked out from when it
--   started (soundData.startedAt) and its length (SoundLengths).
-- * PlaySoundFile has no pause and cannot start part-way into a file. Pause
--   stops the clip; Resume plays it again from the top, or, for a long clip
--   its pack stores in chunks (ClipChunks.lua), from the chunk it paused in.

local SIZES = {
    { key = "small", label = "Small", scale = 0.8 },
    { key = "medium", label = "Medium", scale = 1.0 },
    { key = "large", label = "Large", scale = 1.25 },
    { key = "xlarge", label = "Extra large", scale = 1.5 },
}

-- A little bigger than the first cut (660 x 130, 72 portrait; owner, 2026-11-12: "a little bit bigger").
local WIDTH, HEIGHT = 720, 146
local PORTRAIT = 84
local TEXT_LINES = 4
-- Text size and how many lines show at once (owner, 2026-11-18: for a television across the room, bigger text,
-- three or four lines at a time, gliding up as it is read). Points added to the reading font's size.
-- Small and Medium added 2026-11-25 (owner: "add small and medium text options").
local TEXT_SIZES = {
    { key = "small", label = "Small", add = -3 },
    { key = "medium", label = "Medium", add = -2 },
    { key = "normal", label = "Normal", add = 0 },
    { key = "large", label = "Large", add = 3 },
    -- The TV / controller default (owner, 2026-11-19: "a little under Extra large"). Listed so it can be picked
    -- again: until 2026-11-28 it was only the unset value, and once another size was picked it was gone for good.
    { key = "tv", label = "Larger (TV default)", add = 5 },
    { key = "xlarge", label = "Extra large", add = 7 },
}
-- TV / controller size keeps its own choices (speechTVSize, speechTVTextSize), so picking a size from the
-- menu while a controller is in use changes what is on screen. Until 2026-11-25 TV mode forced 1.25 and +5
-- and the menu wrote the mouse-and-keyboard keys instead: every pick looked like it did nothing.
local TV_SIZE_DEFAULT = "large"        -- scale 1.25
local TV_TEXT_DEFAULT = "tv"           -- +5, a little under "Extra large"
local BASE_LINE = 15      -- the normal font's row height: HEIGHT was laid out for TEXT_LINES of these
local SCROLL_EASE = 5     -- how fast the text glides to where it should be (higher = snappier)
-- "Show all the text": the most lines the frame grows to before it scrolls.
local MAX_FIT_LINES = 24
-- How long the frame stays up after a line ends on its own.
local LINGER_SECONDS = 2
local UPDATE_INTERVAL = 0.1
-- Top of the screen by default: out of the way of action bars and the controller's on-screen hints, and
-- reachable for controller players who cannot drag it (owner, 2026-11-17).
local DEFAULT_POINT = { "TOP", "TOP", 0, -110 }

local PREVIEW_TEXT = "This is the SpeakStone speech bar. It appears when you walk away from a quest giver while "
    .. "narration is still going, or when a quest is auto-accepted, so you can read along and pause or stop the "
    .. "voice. Point at it or click it for its buttons. Drag it where you want it. Right-click it, or use the gear, to change its size, lock it in place or "
    .. "reset its position. Scroll with the mouse wheel when a quest has more text than fits. Close it with the X "
    .. "or Stop when you are done."

-- --------------------------------------------------------------------------
-- State
-- --------------------------------------------------------------------------

local frame, driver
local current          -- the soundData on show
local paused = false
local pausedElapsed = 0
local lingerUntil = nil
local pausing = false  -- our own Pause is the one calling StopCurrentSound
local loreLayout = false     -- false: the bar; else a lore card's kind, "plain", "ring", "wide" or "plate"

local function DB()
    return SpeakStone_ForeverMainDB or SpeakStone_MainDB or {}
end

local function Readable(value)
    if type(value) ~= "string" then
        return nil
    end
    -- Secret check must come before any comparison: `value == ""` on a secret string taints/errors.
    if addon.IsSecret and addon.IsSecret(value) then
        return nil
    end
    if value == "" then
        return nil
    end
    return value
end

-- TV / Sofa size: bigger bar, large text, gliding lines. Active whenever
-- "TV / Sofa" layout is chosen (speechTVAlways) or automatically while a
-- controller is in use (speechTVOnPad).
-- The small bar (speechBar, the trial until 2026-12-08) ignores the TV sizes altogether (owner 2026-12-05): the ordinary size and text size apply.
local function TVNow()
    if DB().speechBar == "small" or DB().speechBar == "float" then return false end
    return DB().speechTVAlways == true or (DB().speechTVOnPad and addon.padActive)
end

-- The saved-variable keys the bar's size and text size read right now: the TV ones while TV size is in force.
local function SizeKeyName()
    return TVNow() and "speechTVSize" or "speechSize"
end

local function TextKeyName()
    return TVNow() and "speechTVTextSize" or "speechTextSize"
end

local function CurrentSizeKey()
    if TVNow() then return DB().speechTVSize or TV_SIZE_DEFAULT end
    return DB().speechSize or "medium"
end

local function CurrentTextKey()
    if TVNow() then return DB().speechTVTextSize or TV_TEXT_DEFAULT end
    return DB().speechTextSize or "normal"
end

local function SizeScale()
    -- The small bar is never scaled up (owner 2026-12-05: "probably getting overwritten by larging things":
    -- the TV size's 1.25 made the 580 trial bar as big as the normal one).
    if DB().speechBar == "small" then
        local key = CurrentSizeKey()
        for _, size in ipairs(SIZES) do
            if size.key == key then return math.min(size.scale, 1) end
        end
        return 1
    end
    local key = CurrentSizeKey()
    for _, size in ipairs(SIZES) do
        if size.key == key then
            return size.scale
        end
    end
    return 1
end

local function TextAdd()
    local key = CurrentTextKey()
    for _, size in ipairs(TEXT_SIZES) do
        if size.key == key then
            -- The small bar keeps normal-size text at most (see SizeScale).
            return DB().speechBar == "small" and math.min(size.add, 0) or size.add
        end
    end
    return 0
end

-- Compact (owner, 2026-11-18; four lines and a smooth roll, 2026-11-19): four lines that scroll with the voice, whatever "grow to show all the
-- text" says, so a big box of quest text doesn't sit in the middle of the screen while walking around.
-- Always on with a controller; mouse and keyboard players can pick it (speechCompact).
local function Compact()
    return addon.padActive or DB().speechTVAlways == true or DB().speechCompact == true
end

-- The player's "Lines at a time" pick wins in compact and on a controller too (until 2026-11-25 those forced 4
-- and the menu's 3 did nothing).
-- The small bar (owner 2026-12-05, "I need to test it first"; the default since 2026-12-08, speechBar = "small"): 580 wide, a 60 px head, three lines, never grown
-- to fit the text. Switched on and off live (ApplyLayout); until 2026-12-05 it was read once at build time and the
-- player's 4 lines put the height straight back, so it looked like the big bar.
local function Trial()
    return DB().speechBar == "small"
end

-- Floating (speechBar = "float"; asked for on CurseForge, 2026-12-19): no panel and no buttons, just the header and the
-- words over the world, centred, on a soft shade (speechFloatShade) that keeps them readable. The buttons fade in while
-- the mouse is on it (FloatChrome). Three lines that roll with the voice, like the small bar; a lore story shows whole,
-- as text only (no banner, plate or ring), its own round picture as the header's icon when it has one.
local function Floating()
    return DB().speechBar == "float"
end
addon.SpeechFrameFloating = Floating

-- The buttons, the X and the time (speechButtons): out of sight until the mouse is on the bar or it is clicked, on every
-- look (owner, 2026-12-29: they "ruin immersion"), or "always" there. See FloatChrome.
local function ButtonsAlways()
    return DB().speechButtons == "always"
end

-- Scroll (speechBar = "scroll"; owner, 2026-12-29, from the trailer): a parchment between two gold rods, whatever the
-- theme. The name in old-style small capitals, the quest under it in red, then three lines that darken as they are
-- read with the spoken word in red, and a waveform. The speaker's round picture sits at the top right; a progress line
-- with the clip's times, and "+N" for the lines waiting, along the bottom (owner, 2026-12-29). The buttons take the
-- waveform's place while they show, or stand beside a shorter one when they always do (ButtonsAlways). A lore story keeps its own card, picture and all (ScrollLook is off for it).
local function ScrollStyle()
    return DB().speechBar == "scroll"
end

local function ScrollLook()
    return ScrollStyle() and not loreLayout
end

-- Its measures and colours, in one table: this file is close to Lua's limit of 200 locals.
local SCROLL = {
    ART = "Interface\\AddOns\\" .. addonName .. "\\Art\\Scroll\\",
    W = 560, SIDE = 34,                     -- the bar's width; from its edge to the text
    ROD_H = 15, ROD_KNOB = 17, PAPER_INSET = 12,
    NAME_TOP = 24,
    PORTRAIT = 50, PORTRAIT_TOP = 21,       -- the round picture, and how far down it starts
    TIME_ROW = 29,                          -- the middle of the progress line and its times, from the bottom
    WAVE_H = 40, WAVE_GAP = 6, WAVE_BOTTOM = 40,        -- the waveform: its height, the gap above, how far up it sits
    WAVE_BAR = 3, WAVE_PITCH = 7, WAVE_STEP = 0.09,     -- a bar's width, bar to bar, the seconds each one stands for
    WAVE_AHEAD = 3, WAVE_LIVE = 3,          -- bars not spoken yet at the right, and the newest spoken ones in red
    BUTTONS_W = 224,                        -- the room the buttons take beside the waveform when they always show
    INK = {
        text = { 0.13, 0.09, 0.05 }, title = { 0.13, 0.09, 0.05 }, sub = { 0.63, 0.11, 0.09 },
        narr = { 0.62, 0.22, 0.17 }, quiet = { 0.42, 0.33, 0.2 }, wave = { 0.63, 0.52, 0.33 },
        live = { 0.63, 0.11, 0.09 }, ring = { 0.62, 0.45, 0.18 }, track = { 0.42, 0.33, 0.2, 0.3 },
    },
    UNREAD = "|cff8a7650", NARR_UNREAD = "|cffbd8270",
    NOT_LATIN = { ruRU = true, koKR = true, zhCN = true, zhTW = true },
}

-- The scroll's own typefaces (Art/Scroll, SIL OFL 1.1). They hold Latin letters only, so a Russian, Korean or Chinese
-- client keeps the game's fonts, as does one that cannot load the files yet (new files need a full client restart).
SCROLL.FONTS = {
    title = { key = "_scroll_title", path = SCROLL.ART .. "IMFeENsc28P.ttf" },
    text = { key = "_scroll_text", path = SCROLL.ART .. "CrimsonPro-Medium.ttf" },
    italic = { key = "_scroll_italic", path = SCROLL.ART .. "CrimsonPro-MediumItalic.ttf" },
}

local function ScrollFont(which)
    if SCROLL.NOT_LATIN[GetLocale()] or not addon.FontUsable then return nil end
    local entry = SCROLL.FONTS[which]
    return addon.FontUsable(entry) and entry.path or nil
end

local function Lines()
    if Trial() or Floating() or ScrollLook() then return 3 end
    local n = tonumber(DB().speechLines)
    return (n == 3 or n == 4) and n or TEXT_LINES
end

-- In combat the bar can stay, fade back or get out of the way; the voice carries on either way.
local function CombatMode()
    local mode = DB().speechCombat
    return (mode == "fade" or mode == "hide") and mode or "show"
end

-- On a flight path, or a cutscene playing: the bar steps aside (the voice carries on).
local function SteppedAside()
    if DB().speechHideOnTaxi == true and UnitOnTaxi and UnitOnTaxi("player") then
        return true
    end
    if (InCinematic and InCinematic()) or (CinematicFrame and CinematicFrame:IsShown())
        or (MovieFrame and MovieFrame:IsShown()) then
        return true
    end
    return false
end

-- The soft edges (owner, 2026-11-19). Each edge is a stack of thin strips in the paper's colour, solid at the
-- edge and clear toward the middle: a gradient that needs no client gradient API (SetGradient drew a flat band
-- in game). Over Dialogue UI's paper the colour is that art's own (measured in game, tinted like the frame);
-- over the flat band it is the theme's background.
local FADE_MAX = 0.95
local COMBAT_FADE_ALPHA = 0.6
local FADE_STRIPS = 10
local PAPER = { 0.80, 0.655, 0.46 }

local function FadeColour(theme, art)
    if art then
        local t = theme.tint or { 1, 1, 1 }
        return { PAPER[1] * t[1], PAPER[2] * t[2], PAPER[3] * t[3] }
    end
    return theme.back or { 0, 0, 0 }
end

local function PaintFades(theme, art)
    if not frame or not frame.fades then return end
    local c = FadeColour(theme, art)
    for _, edge in ipairs({ frame.fades.top, frame.fades.bottom }) do
        for i, strip in ipairs(edge.strips) do
            -- Strip 1 sits at the edge. Eased, so the text dissolves rather than meeting a line.
            local a = FADE_MAX * ((FADE_STRIPS - i + 0.5) / FADE_STRIPS) ^ 1.6
            strip:SetColorTexture(c[1], c[2], c[3], a)
        end
    end
end

-- Lay an edge's strips out over `height`, from its outer edge inward.
local function PlaceStrips(edge, height, fromTop)
    if edge.placed == height then return end
    edge.placed = height
    edge:SetHeight(height)
    local h = height / FADE_STRIPS
    for i, strip in ipairs(edge.strips) do
        strip:ClearAllPoints()
        strip:SetHeight(h)
        if fromTop then
            strip:SetPoint("TOPLEFT", edge, "TOPLEFT", 0, -(i - 1) * h)
            strip:SetPoint("TOPRIGHT", edge, "TOPRIGHT", 0, -(i - 1) * h)
        else
            strip:SetPoint("BOTTOMLEFT", edge, "BOTTOMLEFT", 0, (i - 1) * h)
            strip:SetPoint("BOTTOMRIGHT", edge, "BOTTOMRIGHT", 0, (i - 1) * h)
        end
    end
end

-- Each edge shows only while text is hidden past it, coming in over the first line of scrolling.
local function UpdateFades(scroll)
    local fades = frame and frame.fades
    if not fades then return end
    local line = frame.lineHeight or 15
    local range = scroll:GetVerticalScrollRange() or 0
    -- Faded for combat the paper is see-through, and the edges (paper-coloured strips over the text) stood out
    -- as solid bands across it (owner's screenshot, 2026-11-23): no edges then.
    -- The small bar has no soft edges: its lines always show whole (LayoutSegments), owner 2026-12-06.
    -- Floating has no paper for the strips to blend into: no edges.
    if range <= 0 or frame.combatFaded or Trial() or Floating() or ScrollLook() then
        fades.top:SetAlpha(0)
        fades.bottom:SetAlpha(0)
        return
    end
    local height = math.floor(line * 1.2 + 0.5)
    PlaceStrips(fades.top, height, true)
    PlaceStrips(fades.bottom, height, false)
    local now = scroll:GetVerticalScroll() or 0
    fades.top:SetAlpha(math.max(0, math.min(1, now / line)))
    fades.bottom:SetAlpha(math.max(0, math.min(1, (range - now) / line)))
end

-- Narrator parts (owner, 2026-11-19 / 2026-11-22): <...> stage directions are laid out as their own blocks,
-- indented, wrapped in *...*, a size smaller, in the theme's quieter ink, and in the bundled italic font when
-- the client can load it (requires a full client restart after install; falls back to the reading/game font).
local NARR_INDENT = 14

local function Segments(plain)
    local segs = {}
    if not plain:find("|", 1, true) then
        local para, pa, inDirection = 0, 1, false
        while pa <= #plain do
            local s, e = plain:find("\n[ \t]*\n", pa)
            local pb = s and (s - 1) or #plain
            para = para + 1
            local run
            for rs, re in plain:sub(pa, pb):gmatch("()%S+()") do
                local ts, te = rs + pa - 1, re + pa - 2
                local word = plain:sub(ts, te)
                if word:sub(1, 1) == "<" then inDirection = true end
                local narr = inDirection
                if inDirection and word:sub(-1) == ">" then inDirection = false end
                if run and run.narr == narr then
                    run.b = te
                else
                    run = { a = ts, b = te, narr = narr, para = para }
                    segs[#segs + 1] = run
                end
            end
            pa = e and (e + 1) or (#plain + 1)
        end
    end
    if #segs == 0 then
        segs[1] = { a = 1, b = #plain, para = 1 }
    end
    for _, seg in ipairs(segs) do
        seg.da, seg.db = seg.a, seg.b
        if seg.narr then
            if plain:sub(seg.da, seg.da) == "<" then seg.da = seg.da + 1 end
            if plain:sub(seg.db, seg.db) == ">" then seg.db = seg.db - 1 end
        end
    end
    return segs
end
addon.SpeechSegments = Segments   -- for the tests

-- A stage direction as shown: *...*, or (...) on the scroll.
local function NarrText(str)
    if ScrollLook() then return "(" .. str .. ")" end
    return "*" .. str .. "*"
end

-- One block's text, the marked words wrapped in the highlight colour; dimCode dims the whole block.
local function SegText(plain, seg, marks, code, dimCode)
    local out, from = {}, seg.da
    for _, t in ipairs(marks or {}) do
        local s, e = math.max(t.s, seg.da), math.min(t.e, seg.db)
        if s <= e and s >= from then
            out[#out + 1] = plain:sub(from, s - 1)
            out[#out + 1] = code .. plain:sub(s, e) .. "|r"
            from = e + 1
        end
    end
    out[#out + 1] = plain:sub(from, seg.db)
    local str = table.concat(out)
    if seg.narr and str ~= "" then
        str = NarrText(str)
    end
    if dimCode and str ~= "" then
        str = dimCode .. str .. "|r"
    end
    return str
end

local function PlainSegTexts()
    local texts = {}
    for i, seg in ipairs(frame.segs) do
        local s = frame.plain:sub(seg.da, seg.db)
        if seg.narr and s ~= "" then
            s = NarrText(s)
        end
        texts[i] = s
    end
    return texts
end

-- The scroll's read-along: what has been read in dark ink, the word being read in the highlight colour (red unless the
-- player picked another), the rest in faded ink. "Fade other paragraphs" off keeps the unread words dark too.
-- at: the spoken word's token, or nil before the first word.
local function ScrollSegTexts(at)
    local plain, lit = frame.plain, addon.HighlightCode(true)
    local fade = addon.FadeCode(true) ~= nil
    local from, to = at and at.s or 1, at and at.e or 0
    local texts = {}
    for i, seg in ipairs(frame.segs) do
        local unread = fade and (seg.narr and SCROLL.NARR_UNREAD or SCROLL.UNREAD) or nil
        -- Read, being read, not read yet: each cut to this block.
        local read = plain:sub(seg.da, math.min(seg.db, from - 1))
        local word = to >= from and plain:sub(math.max(seg.da, from), math.min(seg.db, to)) or ""
        local rest = plain:sub(math.max(seg.da, to + 1), seg.db)
        if seg.narr and seg.db >= seg.da then
            if read ~= "" then read = "(" .. read
            elseif word ~= "" then word = "(" .. word
            else rest = "(" .. rest end
            if rest ~= "" then rest = rest .. ")"
            elseif word ~= "" then word = word .. ")"
            else read = read .. ")" end
        end
        if word ~= "" then word = lit .. word .. "|r" end
        if rest ~= "" and unread then rest = unread .. rest .. "|r" end
        texts[i] = read .. word .. rest
    end
    return texts
end

-- The read-along texts: the word being read (and the one before, or its span) lit, other paragraphs dimmed
-- when the player has that on -- what addon.LitText does for one string, per block. Also notes where the word
-- sits (spokenY) for the auto-scroll.
local function LitSegTexts(index, span)
    local plain, tokens, spoken = frame.plain, frame.readTokens, frame.readSpoken
    -- Floating words sit on the world, never on the light theme's paper: the dark-text colours would vanish.
    local light = addon.ThemeIsLight() and not Floating()
    local code, dimCode = addon.HighlightCode(light), addon.FadeCode(light)
    if Floating() then
        -- Over bright scenery (owner, 2026-12-20: the red and grey words were hard to read): Deep red, made for the
        -- light theme's paper, lifted to a red that reads on the world, and the other paragraphs faded less.
        if code == "|cffb01e1e" then code = "|cffff5a4a" end
        if dimCode then dimCode = "|cffb4b4b4" end
    end
    local marks = {}
    for k = span and span[1] or math.max(1, index - 1), span and span[2] or index do
        if spoken[k] then marks[#marks + 1] = tokens[spoken[k]] end
    end
    local cur = spoken[index] and tokens[spoken[index]]
    local curPara
    frame.spokenY = nil
    if cur then
        for _, seg in ipairs(frame.segs) do
            if cur.s >= seg.a and cur.s <= seg.b then
                curPara = seg.para
                local frac = (cur.s - seg.da) / math.max(1, seg.db - seg.da + 1)
                frame.spokenY = (seg.top or 0) + math.max(0, frac) * (seg.h or 0)
                break
            end
        end
    end
    if ScrollLook() then
        return ScrollSegTexts(cur)
    end
    local texts = {}
    for i, seg in ipairs(frame.segs) do
        if #marks == 0 then
            local s = plain:sub(seg.da, seg.db)
            if seg.narr and s ~= "" then
                s = NarrText(s)
            end
            texts[i] = s
        else
            local dim = (dimCode and curPara and seg.para ~= curPara) and dimCode or nil
            texts[i] = SegText(plain, seg, marks, code, dim)
        end
    end
    return texts
end

-- Put the blocks in the scroll child, one font string each, stacked; returns the height they take.
local function LayoutSegments(texts)
    local child, width = frame.scrollChild, frame.textWidth or 1
    local line = frame.lineHeight or 15
    -- The small bar lays every block on whole lines, with no gap between paragraphs (owner 2026-12-06: its
    -- top and bottom "the fading stuff" looked wrong). Its three lines then always show whole: the 0.6-line paragraph
    -- gaps had put the whole-line scroll steps between lines, a line cut in half at each edge under the fades.
    local grid = Trial() or Floating() or ScrollLook()
    local float = Floating()
    local y = 0
    for i, seg in ipairs(frame.segs) do
        local fs = frame.segFS[i]
        if not fs then
            fs = child:CreateFontString(nil, "ARTWORK")
            fs:SetJustifyH("LEFT")
            fs:SetJustifyV("TOP")
            fs:SetWordWrap(true)
            frame.segFS[i] = fs
        end
        local indent = (seg.narr and not float) and NARR_INDENT or 0
        fs:SetJustifyH(float and "CENTER" or "LEFT")
        fs:SetFontObject(seg.narr and frame.narrFont or frame.textFont)
        fs:ClearAllPoints()
        fs:SetPoint("TOPLEFT", child, "TOPLEFT", indent, -y)
        fs:SetWidth(width - indent)
        fs:SetText(texts[i])
        fs:Show()
        seg.top = y
        seg.h = math.max(1, fs:GetStringHeight() or 1)
        if grid then
            -- n lines measure n * line less one spacing; a smaller narration font rounds up to whole lines.
            y = y + math.max(1, math.ceil((seg.h + (frame.textSpacing or 2)) / line - 0.25)) * line
        else
            y = y + seg.h
            local nextSeg = frame.segs[i + 1]
            if nextSeg then
                y = y + ((nextSeg.para ~= seg.para) and math.floor(line * 0.6 + 0.5) or 3)
            end
        end
    end
    for i = #frame.segs + 1, #frame.segFS do
        frame.segFS[i]:SetText("")
        frame.segFS[i]:Hide()
    end
    return math.max(1, y)
end

-- New colours only (read-along): the words keep their places, so nothing moves.
local function SetSegTexts(texts)
    for i = 1, #frame.segs do
        frame.segFS[i]:SetText(texts[i])
    end
end

local function InFight()
    return (InCombatLockdown and InCombatLockdown()) or (UnitAffectingCombat and UnitAffectingCombat("player"))
end

local function Duration(sd)
    local duration = tonumber(sd.duration)
    if duration and duration > 0 then
        return duration
    end
    return nil
end

local function Elapsed(sd)
    if paused then
        return pausedElapsed
    end
    if not sd.startedAt then
        return 0
    end
    local elapsed = math.max(0, GetTime() - sd.startedAt)
    if sd.preview then
        elapsed = elapsed % sd.duration
    end
    return elapsed
end

local function Clock(seconds)
    seconds = math.max(0, math.floor(seconds))
    return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end

-- Whether the window the narration came from is still on screen, in which
-- case that window is already showing the text.
local function Shown(f)
    return f and f.IsShown and f:IsShown()
end

local function SourceWindowOpen(sd)
    if sd.preview or sd.textType == "lore" then
        return false          -- a story has no window of its own
    end
    if Shown(_G.ImmersionFrame) or Shown(_G.DUIQuestFrame) then
        return true
    end
    if sd.textType == "item" then
        return Shown(ItemTextFrame) or Shown(_G.DUIBookFrame)
    elseif sd.textType == "gossip" then
        return Shown(GossipFrame)
    end
    return Shown(QuestFrame) or (QuestMapFrame and QuestMapFrame:IsVisible())
end
addon.SourceWindowOpen = SourceWindowOpen

-- --------------------------------------------------------------------------
-- The frame
-- --------------------------------------------------------------------------

local function SavePosition()
    local point, _, relativePoint, x, y = frame:GetPoint(1)
    local scale = frame:GetScale()
    -- Stored in UIParent units, so changing the size keeps it in place.
    local db = DB()
    db.speechFramePos = { point, relativePoint, x * scale, y * scale }
end

local function ApplyPosition()
    local pos = DB().speechFramePos or DEFAULT_POINT
    local scale = SizeScale()
    frame:SetScale(scale)
    frame:ClearAllPoints()
    frame:SetPoint(pos[1], UIParent, pos[2], pos[3] / scale, pos[4] / scale)
end

-- The bar's controls are bare glyphs, not labelled buttons (owner, 2026-11-12: the buttons were "way too big" and
-- too close together; "a bit more translucent and literally just icons"). Each is drawn in the theme's ink, faint
-- until the mouse is on it, with a tooltip saying what it does.
-- The glyphs are drawn here from flat colour shapes -- the usual media symbols: play, pause bars, stop square,
-- back-to-start (bar + left triangle) for Replay, skip (right triangle + bar) for Next -- so they look the same in
-- every client and theme. The game's stopwatch art was tried first and showed as boxed buttons that did not read
-- (owner's screenshot, 2026-11-12: "the icons are hard to understand").
local ICON_SIZE = 18
local ICON_GAP = 12
local ICON_FAINT = 0.45

local iconButtons = {}

local function InkIcon(button)
    local theme = addon.Theme and addon.Theme()
    local ink = ScrollLook() and SCROLL.INK.text or theme and theme.text or { 1, 1, 1 }
    for _, tex in ipairs(button.inked) do
        tex:SetColorTexture(ink[1], ink[2], ink[3], 1)
    end
end

-- A rectangle centred x across from the button's middle.
local function Rect(button, parts, width, height, x)
    local tex = button:CreateTexture(nil, "ARTWORK")
    tex:SetSize(width, height)
    tex:SetPoint("CENTER", button, "CENTER", x or 0, 0)
    button.inked[#button.inked + 1] = tex
    parts[#parts + 1] = tex
    return tex
end

-- A triangle as stacked one-pixel rows (each a little taller than its step, so no gaps at odd UI scales). Its flat
-- side stands at edgeX from the button's middle; it points "right" or "left" from there.
local function Triangle(button, parts, pointing, height, width, edgeX)
    local half = height / 2
    for row = 0, height - 1 do
        local mid = half - row - 0.5
        local w = math.max(1, width * (1 - math.abs(mid) / half))
        local tex = button:CreateTexture(nil, "ARTWORK")
        tex:SetSize(w, 1.5)
        if pointing == "right" then
            tex:SetPoint("LEFT", button, "CENTER", edgeX, mid)
        else
            tex:SetPoint("RIGHT", button, "CENTER", edgeX, mid)
        end
        button.inked[#button.inked + 1] = tex
        parts[#parts + 1] = tex
    end
end

local GLYPHS = {
    play = function(b, p) Triangle(b, p, "right", 12, 10, -4) end,
    pause = function(b, p) Rect(b, p, 3, 11, -3); Rect(b, p, 3, 11, 3) end,
    stop = function(b, p) Rect(b, p, 10, 10, 0) end,
    -- A circular arrow (owner 2026-12-05: the old bar-and-triangle and Previous's double triangle looked like "2
    -- buttons to go rewind"). Drawn from flat ink like the other glyphs: the game's refresh art, scaled and tinted,
    -- came out blurry ("less blurry and crisper"). A 300-degree ring of short strokes, open at the top right, with an
    -- arrowhead at its top end pointing on clockwise.
    replay = function(b, p)
        local r, step = 5.5, 25
        for k = 0, 11 do
            local a = math.rad(15 - step * k)
            local tex = b:CreateTexture(nil, "ARTWORK")
            tex:SetSize(3.2, 2)
            tex:SetPoint("CENTER", b, "CENTER", r * math.cos(a), r * math.sin(a))
            if tex.SetRotation then tex:SetRotation(a + math.pi / 2) end
            b.inked[#b.inked + 1] = tex
            p[#p + 1] = tex
        end
        local hx, hy = r * math.cos(math.rad(75)), r * math.sin(math.rad(75))
        for row = 0, 7 do
            local mid = 4 - row - 0.5
            local tex = b:CreateTexture(nil, "ARTWORK")
            tex:SetSize(math.max(1, 5 * (1 - math.abs(mid) / 4)), 1.5)
            tex:SetPoint("LEFT", b, "CENTER", hx - 0.6, hy + mid)
            b.inked[#b.inked + 1] = tex
            p[#p + 1] = tex
        end
    end,
    next = function(b, p) Triangle(b, p, "right", 11, 9, -6); Rect(b, p, 2, 11, 5) end,
    -- Two left triangles (rewind), so it does not read as Replay's back-to-start.
    previous = function(b, p) Triangle(b, p, "left", 11, 7, 0); Triangle(b, p, "left", 11, 7, 7) end,
}
addon.SpeechFrameGlyphs = GLYPHS

local function IconButton(parent, glyph, onClick, tooltip)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(ICON_SIZE, ICON_SIZE)
    button.inked = {}
    button.glyphParts = {}
    -- Shows one glyph, drawing it the first time.
    function button:SetGlyph(name)
        if self.glyph == name then return end
        self.glyph = name
        if not self.glyphParts[name] and GLYPHS[name] then
            local parts = {}
            GLYPHS[name](self, parts)
            self.glyphParts[name] = parts
            InkIcon(self)
        end
        for key, parts in pairs(self.glyphParts) do
            for _, tex in ipairs(parts) do
                tex:SetShown(key == name)
            end
        end
    end
    if glyph then
        button:SetGlyph(glyph)
    end
    button:SetAlpha(ICON_FAINT)
    button:SetScript("OnEnter", function(self)
        self:SetAlpha(1)
        if self.tooltip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(self.tooltip, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    button:SetScript("OnLeave", function(self)
        self:SetAlpha(ICON_FAINT)
        GameTooltip:Hide()
    end)
    button:SetScript("OnClick", onClick)
    button.tooltip = tooltip
    iconButtons[#iconButtons + 1] = button
    return button
end

-- What the line is, in the bottom left corner, faint (owner, 2026-11-12): the game's own quest marks, so a player
-- reads them at a glance -- ! a new quest, grey ? one still in progress, gold ? one being handed in -- a speech bubble
-- for gossip and an open book for books. The preview shows the ! as a sample; zone lore shows nothing.
-- 0.75: with no label the mark carries the meaning alone, and the grey ? all but vanished on parchment at 0.6
-- (owner's screenshot, 2026-11-12).
local KIND_FAINT = 0.75
local KINDS = {
    description = { tex = "Interface\\GossipFrame\\AvailableQuestIcon", tip = "New quest" },
    progress = { tex = "Interface\\GossipFrame\\ActiveQuestIcon", grey = true, tip = "Quest in progress" },
    completion = { tex = "Interface\\GossipFrame\\ActiveQuestIcon", tip = "Quest complete" },
    gossip = { tex = "Interface\\GossipFrame\\GossipGossipIcon", tip = "Gossip" },
    item = { tex = "Interface\\GossipFrame\\TrainerGossipIcon", tip = "Book" },
}
addon.SpeechFrameKinds = KINDS

local Pause, Resume, StopNarration, Replay, Dismiss, OpenMenu
-- The moving head only where it has room (and never on the scroll, whose picture is a circle): Floating's small picture is always the round still one (owner,
-- 2026-12-20: the model there "looks crap. It's just a square"; a PlayerModel cannot be masked round).
local function Head3D()
    return DB().speechPortrait3D == true and not Floating() and not ScrollStyle()
end

local CaptureModel   -- defined with the moving head, used by SpeechFrameCapturePortrait above it

-- Lore stories (owner 2026-12-07, of an area story rolling past two lines at a time: "show it in a square with all
-- the text readable and not in the scrolling form ... if we can't get art, don't show a little picture"): a
-- narrower card with no picture and the whole story on show at once (up to MAX_FIT_LINES), whatever the compact,
-- trial and lines settings say. With the game's own art for the place (Lore.lua LoreArtFor; owner 2026-12-07: "I love
-- the big picture"): its loading-screen painting across the top of the card ("wide", sd.loreBanner), else its round
-- picture where the head goes ("ring", sd.portraitArt).
local LORE_WIDTH = { plain = 480, ring = 580, wide = 560, plate = 700 }
local BANNER_H = 170
-- Storybook plate (owner 2026-12-08, idea 3; Lore.lua LorePlateFor): a framed picture on the card's left, the text
-- right of it, the card at least as tall as the plate. The boss's portrait as a medallion in the plate's corner.
local PLATE_W, PLATE_LEFT, PLATE_TOP, MEDAL = 216, 12, 12, 68

local function LoreCard(sd)
    return sd ~= nil and sd.textType == "lore"
end

local function LoreMode(sd)
    if not LoreCard(sd) or Floating() then return false end
    if type(sd.lorePlate) == "table" then return "plate" end
    if sd.loreBanner then return "wide" end
    if sd.portraitArt then return "ring" end
    return "plain"
end

-- No round picture: a story without art, or one with the big picture on top or the plate beside it instead.
local function NoPicture(sd)
    if Floating() and LoreCard(sd) then return not sd.portraitArt end
    local mode = LoreMode(sd)
    return mode == "plain" or mode == "wide" or mode == "plate"
end

-- How far the header, buttons and head sit below the top: the big picture's height on a "wide" card.
local function TopInset()
    return loreLayout == "wide" and BANNER_H + 4 or 0
end

-- FLOAT_ICON: the round still picture beside the name (30 lines its middle up with the name's).
local FLOAT_W, FLOAT_H, FLOAT_ICON, FLOAT_SIDE = 600, 133, 30, 16

local function LayoutSizes()
    if Floating() then return FLOAT_W, FLOAT_H, FLOAT_ICON end
    if loreLayout then return LORE_WIDTH[loreLayout] or 480, 146, loreLayout == "ring" and 84 or 0 end
    if ScrollStyle() then return SCROLL.W, 208, SCROLL.PORTRAIT end
    if Trial() then return 580, 132, 60 end
    return 720, 146, 84
end

-- Where the picture starts, and where the name and text start right of it (no picture: near the left edge).
local function PortraitLeft()
    if loreLayout == "plate" then return PLATE_LEFT + PLATE_W + 1 end
    return PORTRAIT > 0 and 12 or 2
end

local function TextLeft()
    if Floating() then return FLOAT_SIDE end
    if ScrollLook() then return SCROLL.SIDE end
    return PortraitLeft() + math.max(PORTRAIT, 1) + 14
end

-- From the text's right end to the bar's.
local function TextRight()
    return ScrollLook() and SCROLL.SIDE or 16
end

-- --------------------------------------------------------------------------
-- The scroll: its parchment, rods and waveform
-- --------------------------------------------------------------------------

local function BuildScroll()
    local art = CreateFrame("Frame", nil, frame)
    art:SetAllPoints()
    -- One level under the bar's own words, as ThemeSlice lays its paper.
    if frame:GetFrameLevel() < 2 then frame:SetFrameLevel(2) end
    art:SetFrameLevel(frame:GetFrameLevel() - 1)
    frame.scrollArt = art
    art.paper = art:CreateTexture(nil, "BACKGROUND")
    art.paper:SetTexture(SCROLL.ART .. "Paper.tga")
    art.paper:SetPoint("TOPLEFT", art, "TOPLEFT", SCROLL.PAPER_INSET, -SCROLL.ROD_H / 2)
    art.paper:SetPoint("BOTTOMRIGHT", art, "BOTTOMRIGHT", -SCROLL.PAPER_INSET, SCROLL.ROD_H / 2)
    for _, side in ipairs({ "TOP", "BOTTOM" }) do
        local rod = art:CreateTexture(nil, "ARTWORK")
        rod:SetTexture(SCROLL.ART .. "Rod.tga")
        rod:SetPoint(side .. "LEFT", art, side .. "LEFT", SCROLL.ROD_KNOB / 2, 0)
        rod:SetPoint(side .. "RIGHT", art, side .. "RIGHT", -SCROLL.ROD_KNOB / 2, 0)
        rod:SetHeight(SCROLL.ROD_H)
        for _, along in ipairs({ "LEFT", "RIGHT" }) do
            local knob = art:CreateTexture(nil, "OVERLAY")
            knob:SetTexture(SCROLL.ART .. "Knob.tga")
            knob:SetSize(SCROLL.ROD_KNOB, SCROLL.ROD_KNOB)
            knob:SetPoint(along, rod, along, along == "LEFT" and -SCROLL.ROD_KNOB / 2 or SCROLL.ROD_KNOB / 2, 0)
        end
    end
    -- One capsule a bar, oldest at the left; a quiet one is a dot.
    local wave = CreateFrame("Frame", nil, frame)
    wave:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", SCROLL.SIDE, SCROLL.WAVE_BOTTOM)
    wave:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -SCROLL.SIDE, SCROLL.WAVE_BOTTOM)
    wave:SetHeight(SCROLL.WAVE_H)
    wave.bars = {}
    for i = 1, math.floor((SCROLL.W - 2 * SCROLL.SIDE) / SCROLL.WAVE_PITCH) do
        local bar = wave:CreateTexture(nil, "ARTWORK")
        bar:SetTexture(SCROLL.ART .. "Wave.tga")
        bar:SetSize(SCROLL.WAVE_BAR, SCROLL.WAVE_BAR)
        bar:SetPoint("CENTER", wave, "LEFT", (i - 0.5) * SCROLL.WAVE_PITCH, 0)
        wave.bars[i] = bar
    end
    -- Every frame, not the bar's own 0.1 s tick: the bars step along every SCROLL.WAVE_STEP seconds.
    wave:SetScript("OnUpdate", function() addon.SpeechFrameWave() end)
    frame.wave = wave
end

-- How loud the voice is at `t` seconds, 0 to 1. The game gives add-ons no sound levels, so this is worked out from when
-- each word is spoken (the same timing the read-along uses): up and down through each word, quiet at its end and
-- through the pause after a comma or a sentence. The same line always draws the same wave.
function addon.SpeechWaveLevel(words, times, duration, t)
    if not (words and times and duration) or t < 0 or t >= duration then return 0 end
    local i = addon.SubtitleWordAt(times, t)
    local word = words[i]
    if not word then return 0 end
    local pause = word:find("[%.!%?][\"')%]>]*$") and 8 or word:find("[,;:][\"')>]*$") and 4 or 0
    local spoken = ((times[i + 1] or duration) - times[i]) * (#word + 2) / (#word + 2 + pause)
    local through = (t - times[i]) / math.max(spoken, 0.01)
    if through >= 1 then return 0 end
    local vary = math.sin(t * 91.7 + #word * 12.9) * 43758.5453
    return math.sin(math.pi * through) ^ 0.5 * (0.4 + 0.6 * (vary - math.floor(vary)))
end

function addon.SpeechFrameWave()
    local wave, sd = frame and frame.wave, current
    if not wave or not sd or frame.filledFor ~= sd then return end
    local now = math.floor(Elapsed(sd) / SCROLL.WAVE_STEP)
    local count = #wave.bars
    if ButtonsAlways() then count = count - math.ceil(SCROLL.BUTTONS_W / SCROLL.WAVE_PITCH) end
    if wave.now == now and wave.count == count then return end
    wave.now, wave.count = now, count
    for i, bar in ipairs(wave.bars) do
        bar:SetShown(i <= count)
        local slot = now - (count - SCROLL.WAVE_AHEAD - i)      -- the newest spoken bar stands SCROLL.WAVE_AHEAD from the right
        local level = 0
        if slot <= now and slot >= 0 then
            level = wave.levels[slot]
            if not level then
                level = addon.SpeechWaveLevel(wave.words, wave.times, wave.duration, slot * SCROLL.WAVE_STEP)
                wave.levels[slot] = level
            end
        end
        bar:SetHeight(math.max(SCROLL.WAVE_BAR, level * SCROLL.WAVE_H))
        local c = slot > now - SCROLL.WAVE_LIVE and SCROLL.INK.live or SCROLL.INK.wave
        bar:SetVertexColor(c[1], c[2], c[3])
    end
end

-- A new line's words and timing for the waveform; no length known: a flat line of dots.
local function FillWave(sd)
    local wave = frame.wave
    if not (wave and ScrollLook()) then return end
    wave.now, wave.levels, wave.words, wave.times, wave.duration = nil, {}, nil, nil, Duration(sd)
    if wave.duration and addon.ReadTokens then
        local _, _, words = addon.ReadTokens(frame.plain,
            addon.ClipNarrated and addon.ClipNarrated(sd.soundFile, frame.plain))
        wave.words, wave.times = words, addon.SubtitleTiming(words, wave.duration, sd.soundFile)
    end
end

-- Width, head size and where the head and the line-kind mark sit, for the big bar, the trial one or a lore card.
local function ApplyLayout()
    WIDTH, HEIGHT, PORTRAIT = LayoutSizes()
    local p = math.max(PORTRAIT, 1)
    frame:SetWidth(WIDTH)
    frame.portraitArea:SetSize(p, p)
    frame.portraitArea:ClearAllPoints()
    frame.portraitArea:SetPoint("TOPLEFT", frame, "TOPLEFT", PortraitLeft(), -(HEIGHT - p) / 2 - TopInset())
    frame.ringHalo:SetSize(p + 4, p + 4)
    frame.ring:SetSize(math.max(p - 2, 1), math.max(p - 2, 1))
    frame.portrait:SetSize(math.max(p - 6, 1), math.max(p - 6, 1))
    frame.kind:ClearAllPoints()
    frame.kind:SetPoint("RIGHT", frame.progress, "LEFT", -(14 + PORTRAIT - 16), 0)
    -- The buttons and the X under the big picture, not over it.
    frame.close:ClearAllPoints()
    frame.close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -10, -10 - TopInset())
    frame.controls:ClearAllPoints()
    frame.controls:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -36, -8 - TopInset())
    -- Floating: the buttons sit under the words, out of their way, and show only while the mouse is on the bar
    -- (FloatChrome). The text runs the bar's whole width, centred; the progress line is short and centred under it.
    local float = Floating()
    if float then
        frame.close:ClearAllPoints()
        frame.close:SetPoint("TOPRIGHT", frame, "BOTTOMRIGHT", -FLOAT_SIDE, -6)
        frame.controls:ClearAllPoints()
        frame.controls:SetPoint("TOPRIGHT", frame, "BOTTOMRIGHT", -FLOAT_SIDE - 26, -4)
    end
    frame.scroll:ClearAllPoints()
    if float then
        -- Below the picture, not just below the name: the picture hangs lower than the name, and the words' top
        -- line ran over its face (owner, 2026-12-20). FloatHeader puts the picture at 6 from the top.
        frame.scroll:SetPoint("TOP", frame, "TOP", 0, -(6 + FLOAT_ICON + 4))
        frame.scroll:SetPoint("LEFT", frame, "LEFT", FLOAT_SIDE, 0)
    else
        frame.scroll:SetPoint("TOPLEFT", frame.name, "BOTTOMLEFT", 0, -6)
    end
    frame.scroll:SetPoint("RIGHT", frame, "RIGHT", -TextRight(), 0)
    -- The scroll: the buttons and the X lie along the bottom, where the waveform is until the mouse comes (FloatChrome).
    local paper = ScrollLook()
    if paper and not frame.scrollArt then BuildScroll() end
    if frame.scrollArt then
        frame.scrollArt:SetShown(paper)
        frame.wave:SetShown(paper)
    end
    -- The scroll's times stand at the ends of its progress line, always in view, so the buttons' own one goes.
    frame.progress:SetHeight(paper and 3 or 2)
    frame.timeNow:SetShown(paper)
    frame.timeAll:SetShown(paper)
    frame.controls.time:SetShown(not paper)
    frame.controls.star:ClearAllPoints()
    frame.controls.star:SetPoint("RIGHT", paper and frame.controls.gear or frame.controls.time, "LEFT", -8, 0)
    if paper then
        local middle = SCROLL.WAVE_BOTTOM + SCROLL.WAVE_H / 2
        frame.close:ClearAllPoints()
        frame.close:SetPoint("RIGHT", frame, "BOTTOMRIGHT", -SCROLL.SIDE, middle)
        frame.controls:ClearAllPoints()
        frame.controls:SetPoint("RIGHT", frame, "BOTTOMRIGHT", -SCROLL.SIDE - 26, middle)
    end
    frame.progress:ClearAllPoints()
    if float then
        frame.progress:SetPoint("TOP", frame.scroll, "BOTTOM", 0, -6)
        frame.progress:SetWidth(math.floor(WIDTH * 0.42))
    elseif paper then
        frame.timeNow:ClearAllPoints()
        frame.timeNow:SetPoint("LEFT", frame, "BOTTOMLEFT", SCROLL.SIDE, SCROLL.TIME_ROW)
        -- A fixed start, not the time's own end: that shifts as its digits change.
        frame.progress:SetPoint("LEFT", frame, "BOTTOMLEFT", SCROLL.SIDE + 38, SCROLL.TIME_ROW)
        frame.progress:SetPoint("RIGHT", frame.timeAll, "LEFT", -8, 0)
    else
        -- 8 below the text, not 4: at 4 the line ran through the last line's descenders ("p", "y"; owner's
        -- screenshot of a lore story, 2026-12-20). The bar had the room under the line to spare.
        frame.progress:SetPoint("TOPLEFT", frame.scroll, "BOTTOMLEFT", 0, -8)
        frame.progress:SetPoint("RIGHT", frame.scroll, "RIGHT", 0, 0)
    end
    frame.shade:SetShown(float)
    frame.queueTag:Hide()
    frame.queueCount = nil
    frame.chromeAlpha = nil          -- FloatChrome sets it afresh for this look
    if loreLayout == "wide" and not frame.loreBanner then
        local tex = frame:CreateTexture(nil, "ARTWORK")
        tex:SetPoint("TOPLEFT", frame, "TOPLEFT", 3, -3)
        tex:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -3, -3)
        tex:SetHeight(BANNER_H)
        frame.loreBanner = tex
        local line = frame:CreateTexture(nil, "ARTWORK")
        line:SetPoint("TOPLEFT", tex, "BOTTOMLEFT", 0, 0)
        line:SetPoint("TOPRIGHT", tex, "BOTTOMRIGHT", 0, 0)
        line:SetHeight(1)
        frame.loreBannerLine = line
        -- Moves the living painting every frame (the bar's own tick is 0.1 s, too coarse for a slow pan).
        frame.loreMover = CreateFrame("Frame", nil, frame)
        frame.loreMover:SetScript("OnUpdate", function() addon.SpeechFrameMoveBanner() end)
    end
    if frame.loreBanner then
        frame.loreBanner:SetShown(loreLayout == "wide")
        frame.loreBannerLine:SetShown(loreLayout == "wide")
    end
    if loreLayout == "plate" and not frame.lorePlate then
        local plate = CreateFrame("Frame", nil, frame)
        plate:SetPoint("TOPLEFT", frame, "TOPLEFT", PLATE_LEFT, -PLATE_TOP)
        plate:SetSize(PLATE_W, PLATE_W)
        frame.lorePlate = plate
        plate.picture = plate:CreateTexture(nil, "ARTWORK")
        plate.picture:SetAllPoints(plate)
        plate.tiles = {}
        -- A screen or a map gets a frame in the theme's line (a painting has its torn frame in the file).
        plate.edges = {}
        for i, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
            local e = plate:CreateTexture(nil, "OVERLAY")
            if i <= 2 then
                e:SetPoint(side .. "LEFT", plate, side .. "LEFT", -2, i == 1 and 2 or -2)
                e:SetPoint(side .. "RIGHT", plate, side .. "RIGHT", 2, i == 1 and 2 or -2)
                e:SetHeight(2)
            else
                e:SetPoint("TOP" .. side, plate, "TOP" .. side, i == 3 and -2 or 2, 2)
                e:SetPoint("BOTTOM" .. side, plate, "BOTTOM" .. side, i == 3 and -2 or 2, -2)
                e:SetWidth(2)
            end
            plate.edges[i] = e
        end
        -- The boss's portrait: a round medallion in the plate's lower right corner, ringed in the theme's accent.
        local function Round(layer, sub, size)
            local t = plate:CreateTexture(nil, layer, nil, sub)
            t:SetSize(size, size)
            t:SetPoint("CENTER", plate, "BOTTOMRIGHT", -MEDAL / 2 + 4, MEDAL / 2 - 4)
            local m = plate:CreateMaskTexture()
            m:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            m:SetAllPoints(t)
            t:AddMaskTexture(m)
            return t
        end
        plate.medalHalo = Round("OVERLAY", 0, MEDAL + 6)
        plate.medalRing = Round("OVERLAY", 1, MEDAL)
        plate.medal = Round("OVERLAY", 2, MEDAL - 6)
    end
    if frame.lorePlate then
        frame.lorePlate:SetShown(loreLayout == "plate")
    end
    -- A plate that moves (a delve's painting) needs the same every-frame mover as the big picture.
    if loreLayout == "plate" and not frame.loreMover then
        frame.loreMover = CreateFrame("Frame", nil, frame)
        frame.loreMover:SetScript("OnUpdate", function() addon.SpeechFrameMoveBanner() end)
    end
    if frame.loreMover then
        frame.loreMover:SetShown(loreLayout == "wide" or loreLayout == "plate")
    end
    frame.filledFor = nil
end

-- Living painting (owner 2026-12-08: "1Living painting first", idea 1 of docs/lore_art_ideas_20261208.html): while
-- the story plays, the view drifts across the painting, a slow pan with a gentle zoom out, eased in and out, and
-- comes to rest exactly on the band (the last frame is the static band). It starts as a smaller window INSIDE the
-- band, so nothing above the band's top ever shows (a framed screen's logo stays out) and the whole run stays inside
-- the picture. It follows the clip: still while paused, the band at once with no clip length or with the motion
-- switched off (loreMotion).
local LORE_ZOOM = 1.25

-- The view at `progress` (0 = start, 1 = the band) of a run from a window 1 / LORE_ZOOM the band's size, placed at
-- (ax, ay) inside it (0 = left / top edge, 1 = right / bottom edge). Returns left, right, top, bottom.
function addon.LoreBannerRect(band, progress, ax, ay)
    local p = math.max(0, math.min(1, tonumber(progress) or 1))
    if p >= 1 then return band[1], band[2], band[3], band[4] end
    local e = p * p * (3 - 2 * p)
    local bw, bh = band[2] - band[1], band[4] - band[3]
    local w0, h0 = bw / LORE_ZOOM, bh / LORE_ZOOM
    local l0, t0 = band[1] + (bw - w0) * (ax or 0.5), band[3] + (bh - h0) * (ay or 0.5)
    local l, t = l0 + (band[1] - l0) * e, t0 + (band[3] - t0) * e
    local w, h = w0 + (bw - w0) * e, h0 + (bh - h0) * e
    return l, l + w, t, t + h
end

-- Where a story's run starts: from the clip's name, so one place always moves the same way and places vary.
local function BannerAnchor(sd)
    local key, h = tostring(sd.soundFile or sd.questID or sd.title or ""), 0
    for i = 1, #key do h = (h * 31 + key:byte(i)) % 1000003 end
    return (h % 2 == 0) and 0 or 1, ({ 0.15, 0.5, 0.85 })[math.floor(h / 2) % 3 + 1]
end

local function BannerProgress(sd)
    local duration = Duration(sd)
    if DB().loreMotion == false or not duration then return 1 end
    return Elapsed(sd) / duration
end

function addon.SpeechFrameMoveBanner()
    if loreLayout == "plate" then
        -- A living plate (a delve's painting, owner 2026-12-09): the same run as the big picture, inside its cut.
        local plate, cut, now = frame and frame.lorePlate, frame and frame.plateBand, current
        if plate and cut and now and frame.plateBandFor == now then
            plate.picture:SetTexCoord(addon.LoreBannerRect(cut, BannerProgress(now), frame.plateAnchorX,
                frame.plateAnchorY))
        end
        return
    end
    local tex, band, sd = frame and frame.loreBanner, frame and frame.loreBand, current
    if loreLayout ~= "wide" or not tex or not band or not sd or frame.loreBandFor ~= sd then return end
    tex:SetTexCoord(addon.LoreBannerRect(band, BannerProgress(sd), frame.loreAnchorX, frame.loreAnchorY))
end

-- The big picture: the loading screen's painting, a band across it cut to the card's shape. The band sits in the
-- middle unless the art says where (loreBannerCentre: a Legion / Battle for Azeroth screen, whose logo hangs into
-- the top of the painting).
local function FillBanner(sd)
    local tex = frame.loreBanner
    if loreLayout ~= "wide" or not tex then return end
    tex:SetTexture(sd.loreBanner)
    local strip = (WIDTH - 6) / BANNER_H
    local aspect = tonumber(sd.loreBannerAspect) or 16 / 9
    if aspect < strip then
        local v = aspect / strip
        local top = (tonumber(sd.loreBannerCentre) or 0.5) - v / 2
        top = math.max(0, math.min(1 - v, top))
        frame.loreBand = { 0, 1, top, top + v }
    else
        local u = strip / aspect
        frame.loreBand = { (1 - u) / 2, (1 + u) / 2, 0, 1 }
    end
    frame.loreBandFor = sd
    frame.loreAnchorX, frame.loreAnchorY = BannerAnchor(sd)
    addon.SpeechFrameMoveBanner()
    local line = addon.Theme().line
    frame.loreBannerLine:SetColorTexture(line[1], line[2], line[3], line[4] or 1)
end

-- A texture drawn between pixels (a map's tiles meet without seams; a scaled painting keeps its edge).
local function Unsnapped(t)
    if t.SetSnapToPixelGrid then t:SetSnapToPixelGrid(false) end
    if t.SetTexelSnappingBias then t:SetTexelSnappingBias(0) end
end

-- The plate: its picture cut to the plate (a painting's part of its file, a loading screen's crop) or a zone's whole
-- world map laid out tile by tile, each edge tile cut to the part the map uses. Its height follows its shape.
local function FillPlate(sd)
    local plate, spec = frame.lorePlate, sd.lorePlate
    if loreLayout ~= "plate" or not plate or type(spec) ~= "table" then return end
    local height = math.floor(PLATE_W / (tonumber(spec.aspect) or addon.LORE_PLATE_ASPECT or 1.17) + 0.5)
    plate:SetSize(PLATE_W, height)
    frame.plateHeight = height
    frame.plateTiles = nil
    frame.plateBand = nil
    for _, t in ipairs(plate.tiles) do t:Hide() end
    if spec.kind == "map" then
        plate.picture:Hide()
        local scale = PLATE_W / spec.layerWidth
        local cols = math.ceil(spec.layerWidth / spec.tileWidth)
        local rows = math.ceil(spec.layerHeight / spec.tileHeight)
        local placed = {}
        for row = 1, rows do
            for col = 1, cols do
                local i = (row - 1) * cols + col
                local t = plate.tiles[i]
                if not t then
                    t = plate:CreateTexture(nil, "ARTWORK")
                    Unsnapped(t)
                    plate.tiles[i] = t
                end
                local usedW = math.min(spec.tileWidth, spec.layerWidth - (col - 1) * spec.tileWidth)
                local usedH = math.min(spec.tileHeight, spec.layerHeight - (row - 1) * spec.tileHeight)
                t:SetTexture(spec.files[i])
                t:SetTexCoord(0, usedW / spec.tileWidth, 0, usedH / spec.tileHeight)
                t:ClearAllPoints()
                local x, y = (col - 1) * spec.tileWidth * scale, (row - 1) * spec.tileHeight * scale
                t:SetPoint("TOPLEFT", plate, "TOPLEFT", x, -y)
                t:SetSize(usedW * scale, usedH * scale)
                t:Show()
                placed[#placed + 1] = { x = x, y = y, w = usedW * scale, h = usedH * scale }
            end
        end
        frame.plateTiles = placed
    else
        plate.picture:SetTexture(spec.file)
        plate.picture:SetTexCoord(unpack(spec.coords))
        Unsnapped(plate.picture)
        plate.picture:Show()
        if spec.moves then
            frame.plateBand, frame.plateBandFor = spec.coords, sd
            frame.plateAnchorX, frame.plateAnchorY = BannerAnchor(sd)
            addon.SpeechFrameMoveBanner()
        end
    end
    local theme = addon.Theme()
    local framed = spec.kind ~= "painting"
    for _, e in ipairs(plate.edges) do
        e:SetColorTexture(theme.line[1], theme.line[2], theme.line[3], 1)
        e:SetShown(framed)
    end
    local medal = spec.medal
    frame.plateFramed, frame.plateMedal = framed, medal ~= nil
    plate.medal:SetShown(medal ~= nil)
    plate.medalRing:SetShown(medal ~= nil)
    plate.medalHalo:SetShown(medal ~= nil)
    if medal then
        plate.medal:SetTexture(medal)
        plate.medal:SetTexCoord(unpack(spec.medalCoords or { 0, 1, 0, 1 }))
        plate.medalRing:SetColorTexture(theme.accent[1], theme.accent[2], theme.accent[3], 1)
        plate.medalHalo:SetColorTexture(0, 0, 0, 0.45)
    end
end

-- For the tests: the plate as laid out (its size, picture, tiles and medallion), or nil.
function addon.SpeechFramePlateNow()
    local plate = frame and frame.lorePlate
    if loreLayout ~= "plate" or not plate then return nil end
    return { width = PLATE_W, height = frame.plateHeight, left = PLATE_LEFT, top = PLATE_TOP,
             tiles = frame.plateTiles, medal = frame.plateMedal, textLeft = TextLeft(), framed = frame.plateFramed,
             moving = frame.plateBand ~= nil }
end

-- For the tests: the layout in force.
function addon.SpeechFrameLayoutNow()
    return WIDTH, PORTRAIT, loreLayout, TopInset()
end

local function Build()
    if frame then
        return
    end

    WIDTH, HEIGHT, PORTRAIT = LayoutSizes()
    frame = CreateFrame("Frame", "SpeakStoneSpeechFrame", UIParent)
    frame:SetSize(WIDTH, HEIGHT)
    frame:SetFrameStrata("MEDIUM")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self)
        if not DB().speechFrameLocked then
            self:StartMoving()
            if addon.UIK and addon.UIK.DragGuidesStart then addon.UIK.DragGuidesStart(self) end
        end
    end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        if addon.UIK and addon.UIK.DragGuidesStop then addon.UIK.DragGuidesStop(self) end
        SavePosition()
    end)
    frame:SetScript("OnMouseUp", function(self, button)
        if button == "RightButton" then
            OpenMenu(self)
        elseif button == "LeftButton" then
            self.clickedAt = GetTime()       -- a click brings the buttons up too (FloatChrome)
        end
    end)
    frame:Hide()

    -- Floating's soft shade (Art/FloatShade.tga: white, solid in the middle, feathered to clear at its edges; tinted
    -- black and set to speechFloatShade). It reaches past the bar so the feather falls outside the words.
    frame.shade = frame:CreateTexture(nil, "BACKGROUND", nil, -2)
    frame.shade:SetTexture("Interface\\AddOns\\" .. addonName .. "\\Art\\FloatShade.tga")
    frame.shade:SetPoint("TOPLEFT", frame, "TOPLEFT", -48, 20)
    frame.shade:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 48, -20)
    frame.shade:Hide()
    -- The buttons and the X live in one holder, so Floating can fade them in and out together.
    frame.chrome = CreateFrame("Frame", nil, frame)
    frame.chrome:SetAllPoints()

    -- A dark band fading out to the right, gold hairlines top and bottom.
    local band = frame:CreateTexture(nil, "BACKGROUND")
    band:SetAllPoints()
    frame.band = band
    local lineTop = frame:CreateTexture(nil, "BORDER")
    lineTop:SetPoint("TOPLEFT")
    lineTop:SetPoint("TOPRIGHT")
    lineTop:SetHeight(1)
    local lineBottom = frame:CreateTexture(nil, "BORDER")
    lineBottom:SetPoint("BOTTOMLEFT")
    lineBottom:SetPoint("BOTTOMRIGHT")
    lineBottom:SetHeight(1)
    frame.lineTop, frame.lineBottom = lineTop, lineBottom

    -- The portrait's square: pinned to the top (same spot as centred at the
    -- base height), so the text below stays inside the frame when "show all
    -- the text" grows it. Everything the portrait draws sits in it.
    frame.portraitArea = CreateFrame("Frame", nil, frame)
    frame.portraitArea:SetSize(PORTRAIT, PORTRAIT)
    frame.portraitArea:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -(HEIGHT - PORTRAIT) / 2)

    -- The still picture (speechPortrait3D off, or no model to show): the
    -- game draws it on black, which cannot be taken out, so it sits a little
    -- inside a thin ring in the theme's colour with a soft halo round that
    -- (owner, 2026-11-07).
    local function Disc(layer, sub, size)
        local t = frame:CreateTexture(nil, layer, nil, sub)
        t:SetSize(size, size)
        t:SetPoint("CENTER", frame.portraitArea, "CENTER")
        local m = frame:CreateMaskTexture()
        m:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        m:SetAllPoints(t)
        t:AddMaskTexture(m)
        return t, m
    end
    frame.ringHalo = Disc("BORDER", 0, PORTRAIT + 4)
    frame.ring = Disc("BORDER", 1, PORTRAIT - 2)
    local mask
    frame.portrait, mask = Disc("ARTWORK", 0, PORTRAIT - 6)
    frame.portraitMask = mask

    -- The moving head (speechPortrait3D, the default): the NPC's own model,
    -- framed on its face, nothing behind it, so the bar shows through; it
    -- talks sentence by sentence with the voice (UpdateTalk).
    -- frame.model is the one on screen: frame.baseModel, or a line's own captured model (CaptureModel).
    frame.NewModel = function()
        local m = CreateFrame("PlayerModel", nil, frame.portraitArea)
        m:SetAllPoints(frame.portraitArea)
        m:Hide()
        -- Some animations play once: a talk that ends mid-sentence starts again.
        m:SetScript("OnAnimFinished", function(self)
            if self.talkAnim then
                self:SetAnimation(self.talkAnim)
            end
        end)
        -- The camera is set again once the model has loaded: set before that, the
        -- game frames the whole body (owner, 2026-11-07: "zoom in on the face").
        m:SetScript("OnModelLoaded", function(self)
            if frame.ApplyFace then frame.ApplyFace(self) end
        end)
        return m
    end
    frame.baseModel = frame.NewModel()
    frame.model = frame.baseModel

    -- Close: a bare X in the theme's ink, faint like the other icons (was a boxed "X" button, and before that
    -- Blizzard's red-and-gold one).
    frame.close = IconButton(frame.chrome, nil, function() Dismiss() end, "Stop the voice and close.")
    frame.close:SetSize(14, 14)
    frame.close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -10, -10)
    local crossParts = {}
    for _, angle in ipairs({ 45, -45 }) do
        -- 3 px, to match the weight of the solid play / pause / stop shapes.
        local bar = Rect(frame.close, crossParts, 15, 3, 0)
        if bar.SetRotation then bar:SetRotation(math.rad(angle)) end
    end
    InkIcon(frame.close)

    -- Controls, right to left from the close button.
    local controls = CreateFrame("Frame", nil, frame.chrome)
    controls:SetSize(1, ICON_SIZE)
    controls:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -36, -8)
    frame.controls = controls
    controls.gear = CreateFrame("Button", nil, controls)
    controls.gear:SetSize(18, 18)
    controls.gear:SetPoint("RIGHT", controls, "RIGHT", 0, 0)
    controls.gear:SetNormalTexture("Interface\\WorldMap\\Gear_64Grey")
    controls.gear:SetHighlightTexture("Interface\\WorldMap\\Gear_64Grey", "ADD")
    controls.gear:SetScript("OnClick", function(self) OpenMenu(self) end)
    -- Faint and grey like the other icons until the mouse is on it (owner, 2026-11-12: "a little more
    -- translucent and faded").
    local function QuietGear(self, on)
        local tex = self:GetNormalTexture()
        if tex then tex:SetDesaturated(not on) end
        self:SetAlpha(on and 1 or ICON_FAINT * 0.8)
    end
    QuietGear(controls.gear, false)
    controls.gear:SetScript("OnEnter", function(self)
        QuietGear(self, true)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Size and position", 1, 1, 1)
        GameTooltip:AddLine("Also right-click the frame.", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    controls.gear:SetScript("OnLeave", function(self)
        QuietGear(self, false)
        GameTooltip:Hide()
    end)
    controls.time = controls:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    controls.time:SetPoint("RIGHT", controls.gear, "LEFT", -8, 0)
    -- Report: a faded warning sign that opens the report menu for the line
    -- being read (owner, 2026-11-07: in place of the favourite star, which
    -- the Guide still has). The same sign as the flag on Dialogue UI's window.
    controls.star = CreateFrame("Button", nil, controls)
    controls.star:SetSize(16, 16)
    controls.star:SetPoint("RIGHT", controls.time, "LEFT", -8, 0)
    controls.star:SetNormalTexture("Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew")
    -- Grey and faint until the mouse is on it, so it does not stand out (owner, 2026-11-07).
    local function Quiet(self, on)
        local tex = self:GetNormalTexture()
        if tex then tex:SetDesaturated(not on) end
        self:SetAlpha(on and 1 or 0.3)
    end
    Quiet(controls.star, false)
    controls.star:SetScript("OnClick", function(self)
        if current and addon.OpenReportMenu then
            addon.OpenReportMenu(self, current)
        end
    end)
    controls.star:SetScript("OnEnter", function(self)
        Quiet(self, true)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Report this voice line", 1, 0.82, 0)
        GameTooltip:AddLine("Wrong voice, audio glitch, pronunciation, text that doesn't match: click to pick what is wrong. It goes into your capture export.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    controls.star:SetScript("OnLeave", function(self)
        Quiet(self, false)
        GameTooltip:Hide()
    end)
    -- Icons, spaced apart (owner, 2026-11-12), in the old order: Next, Pause, Stop, Replay.
    controls.replay = IconButton(controls, "replay", function() Replay() end, "Replay: hear the line again from the start.")
    controls.replay:SetPoint("RIGHT", controls.star, "LEFT", -ICON_GAP, 0)
    controls.stop = IconButton(controls, "stop", function() StopNarration() end, "Stop the narration and close.")
    controls.stop:SetPoint("RIGHT", controls.replay, "LEFT", -ICON_GAP, 0)
    controls.pause = IconButton(controls, "pause", function()
        if paused then Resume() else Pause() end
    end)
    controls.pause:SetPoint("RIGHT", controls.stop, "LEFT", -ICON_GAP, 0)
    controls.next = IconButton(controls, "next", function()
        paused = false
        lingerUntil = nil
        if addon.PlayNextQueued then addon.PlayNextQueued() end
    end, "Next: skip to the next queued quest.")
    controls.next:SetPoint("RIGHT", controls.pause, "LEFT", -ICON_GAP, 0)
    controls.next:Hide()
    -- Previous (2026-11-23 prototype): the queued line before this one, from the top. Placed left of Next, or of
    -- Pause when nothing is left to skip to (Tick moves it).
    controls.previous = IconButton(controls, "previous", function()
        paused = false
        lingerUntil = nil
        if addon.PlayPreviousQueued then addon.PlayPreviousQueued() end
    end, "Previous: hear the queued line before this one again.")
    controls.previous:SetPoint("RIGHT", controls.pause, "LEFT", -ICON_GAP, 0)
    controls.previous:Hide()
    -- No Report button here any more: the warning sign beside Replay does the same (owner, 2026-11-07: "we have
    -- two"). showReportButton now only puts one on Blizzard's quest window.

    frame.name = frame:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    -- Placed on the buttons' row by PlaceHeader once a line is filled; this is where it sits before that.
    frame.name:SetPoint("LEFT", frame.portraitArea, "RIGHT", 14, 0)
    frame.name:SetPoint("TOP", frame, "TOP", 0, -32)
    frame.name:SetJustifyH("LEFT")
    frame.name:SetWordWrap(false)
    -- The quest title (or a book's page) on its own, smaller and in the theme's quieter colour, sitting on the
    -- name's baseline: one string in two colours at one size made the NPC and the quest hard to tell apart
    -- (owner, 2026-11-12). It takes what width the name leaves and is cut short first.
    frame.subtitle = frame:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    frame.subtitle:SetPoint("BOTTOMLEFT", frame.name, "BOTTOMRIGHT", 10, 1)
    frame.subtitle:SetPoint("RIGHT", frame, "RIGHT", -16, 0)
    frame.subtitle:SetJustifyH("LEFT")
    frame.subtitle:SetWordWrap(false)
    -- Floating only: how many lines wait behind this one ("+1"), at the header's end (the buttons' time is hidden).
    frame.queueTag = frame:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    frame.queueTag:SetWordWrap(false)
    frame.queueTag:Hide()
    -- The scroll only: how far in the clip is, and how long it is, at the ends of the progress line.
    frame.timeNow = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    frame.timeAll = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    frame.timeNow:Hide()
    frame.timeAll:Hide()
    -- Hovering the header shows the name and title whole when the buttons' row shortened them. Motion only, so a
    -- click or drag on the header still reaches the bar (moving it, right-click menu).
    local headerHit = CreateFrame("Frame", nil, frame)
    headerHit:SetPoint("TOPLEFT", frame.name, "TOPLEFT", 0, 3)
    headerHit:SetPoint("BOTTOMRIGHT", frame.subtitle, "BOTTOMRIGHT", 0, -3)
    if headerHit.SetMouseMotionEnabled and headerHit.SetMouseClickEnabled then
        headerHit:SetMouseClickEnabled(false)
        headerHit:SetMouseMotionEnabled(true)
    end
    local function Cut(fs)
        return fs.IsTruncated and fs:IsTruncated() == true
    end
    headerHit:SetScript("OnEnter", function(self)
        if not (Cut(frame.name) or Cut(frame.subtitle)) then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(frame.name:GetText() or "", 1, 0.82, 0)
        local sub = frame.subtitle:GetText()
        if sub and sub ~= "" then GameTooltip:AddLine(sub, 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    headerHit:SetScript("OnLeave", function() GameTooltip:Hide() end)
    frame.headerHit = headerHit

    -- The text, whole, in a mouse-wheel scroll area TEXT_LINES tall.
    local textFont = CreateFont("SpeakStoneSpeechTextFont")
    textFont:CopyFontObject(GameFontHighlight)
    frame.textFont = textFont
    local lineHeight = 13 + 2

    local scroll = CreateFrame("ScrollFrame", nil, frame)
    scroll:SetPoint("TOPLEFT", frame.name, "BOTTOMLEFT", 0, -6)
    scroll:SetPoint("RIGHT", frame, "RIGHT", -16, 0)
    scroll:SetHeight(lineHeight * TEXT_LINES)
    frame.lineHeight = lineHeight
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        -- A manual scroll pauses the auto-scroll for a few seconds.
        frame.manualScrollUntil = GetTime() + 4
        local target = (frame.scrollTarget or self:GetVerticalScroll()) - delta * frame.lineHeight * 2
        frame.scrollTarget = math.max(0, math.min(target, self:GetVerticalScrollRange()))
    end)
    -- Every frame, glide toward scrollTarget instead of jumping there: the text rolls up smoothly as it is read.
    scroll:SetScript("OnUpdate", function(self, elapsed)
        local now = self:GetVerticalScroll()
        local range = self:GetVerticalScrollRange()
        if now ~= self.ssLastFadeScroll or range ~= self.ssLastFadeRange or frame.combatFaded ~= self.ssLastCombatFaded then
            self.ssLastFadeScroll = now
            self.ssLastFadeRange = range
            self.ssLastCombatFaded = frame.combatFaded
            UpdateFades(self)
        end
        local target = frame.scrollTarget
        if not target then return end
        local diff = target - now
        if math.abs(diff) < 0.3 then
            if diff ~= 0 then self:SetVerticalScroll(target) end
            return
        end
        self:SetVerticalScroll(now + diff * math.min(1, elapsed * SCROLL_EASE))
    end)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(1, 1)
    scroll:SetScrollChild(child)
    frame.scroll = scroll
    frame.scrollChild = child

    -- Soft top and bottom edges (owner, 2026-11-19: "the top and bottom slightly fade with the text being
    -- read in the middle"). A frame above the scroll area holds two strips in the bar's own colour, see-through
    -- toward the middle; each shows only while there is text hidden past its edge (UpdateFades).
    local fades = CreateFrame("Frame", nil, frame)
    fades:SetAllPoints(scroll)
    if fades.SetFrameLevel and scroll.GetFrameLevel then
        fades:SetFrameLevel(scroll:GetFrameLevel() + 5)
    end
    for _, key in ipairs({ "top", "bottom" }) do
        local edge = CreateFrame("Frame", nil, fades)
        edge:SetPoint(key == "top" and "TOPLEFT" or "BOTTOMLEFT")
        edge:SetPoint(key == "top" and "TOPRIGHT" or "BOTTOMRIGHT")
        edge:SetHeight(1)
        edge:SetAlpha(0)
        edge.strips = {}
        for i = 1, FADE_STRIPS do
            edge.strips[i] = edge:CreateTexture(nil, "OVERLAY")
        end
        fades[key] = edge
    end
    frame.fades = fades

    frame.text = child:CreateFontString(nil, "ARTWORK")
    frame.text:SetFontObject(textFont)
    frame.text:SetPoint("TOPLEFT")
    frame.text:SetJustifyH("LEFT")
    frame.text:SetJustifyV("TOP")
    frame.text:SetWordWrap(true)
    frame.segFS = { frame.text }
    -- Narrator parts: a size smaller, in the quieter ink (SpeechFrameApplyFont / SpeechFramePaint).
    local narrFont = CreateFont("SpeakStoneSpeechNarratorFont")
    narrFont:CopyFontObject(textFont)
    frame.narrFont = narrFont

    frame.measure = frame:CreateFontString(nil, "ARTWORK")
    frame.measure:SetFontObject(textFont)
    frame.measure:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    frame.measure:SetAlpha(0)
    frame.measure:Hide()
    frame.measure.ssRole = false
    addon.SpeechFrameApplyFont()

    frame.progress = CreateFrame("StatusBar", nil, frame)
    frame.progress:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    frame.progress:SetHeight(2)
    frame.progress:SetMinMaxValues(0, 1)
    frame.progress:SetPoint("TOPLEFT", scroll, "BOTTOMLEFT", 0, -8)
    frame.progress:SetPoint("RIGHT", scroll, "RIGHT", 0, 0)
    frame.track = frame.progress:CreateTexture(nil, "BACKGROUND")
    frame.track:SetAllPoints()

    -- What kind of line this is: the mark alone, faint in the bottom left corner under the portrait (KINDS;
    -- owner, 2026-11-12: moved from the bottom right, then "remove the text and just use the icons"). What it
    -- means is in its tooltip.
    frame.kind = CreateFrame("Frame", nil, frame)
    frame.kind:SetSize(16, 16)
    -- On the progress bar's row (it sat ~10 px below it), at the frame's left edge like the portrait.
    frame.kind:SetPoint("RIGHT", frame.progress, "LEFT", -(14 + PORTRAIT - 16), 0)
    frame.kind:SetAlpha(KIND_FAINT)
    frame.kind:EnableMouse(true)
    frame.kind.icon = frame.kind:CreateTexture(nil, "ARTWORK")
    frame.kind.icon:SetAllPoints()
    frame.kind:SetScript("OnEnter", function(self)
        self:SetAlpha(1)
        if self.tip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(self.tip, 1, 1, 1)
            GameTooltip:Show()
        end
    end)
    frame.kind:SetScript("OnLeave", function(self)
        self:SetAlpha(KIND_FAINT)
        GameTooltip:Hide()
    end)
    frame.kind:Hide()

    if Floating() or ScrollStyle() then ApplyLayout() end
    ApplyPosition()
    addon.SpeechFramePaint()
end

-- The reading font (Fonts.lua) on the text, and the row height measured from it.
function addon.SpeechFrameApplyFont()
    if not frame or not frame.textFont then
        return
    end
    local add = TextAdd()
    -- Floating: a thin dark outline round every letter, so the words read on any scenery (owner, 2026-12-20).
    local flags = Floating() and "OUTLINE" or ""
    -- The scroll is read at a size up, in its own typeface unless the player picked a reading font.
    local paper = ScrollLook()
    if paper then add = add + 2 end
    local custom = addon.ApplyReadingFont and addon.ApplyReadingFont(frame.textFont, 12 + add, flags)
    local serif = paper and not custom and ScrollFont("text")
    if serif then
        -- Crimson Pro is drawn small for its size: 3 points more match the other fonts.
        add = add + 3
        frame.textFont:SetFont(serif, 13 + add, flags)
    elseif not custom then
        frame.textFont:SetFont((GameFontHighlight:GetFont()), 13 + add, flags)
    end
    local spacing = (custom or paper) and 4 or 2
    frame.textFont:SetSpacing(spacing)
    frame.textSpacing = spacing
    if frame.narrFont then
        local serifItalic = serif and ScrollFont("italic")
        local italic = serifItalic or (addon.NarratorItalicFontPath and addon.NarratorItalicFontPath())
        if italic then
            frame.narrFont:SetFont(italic, 12 + add - (serifItalic and 0 or 1), flags)
        else
            local smaller = addon.ApplyReadingFont and addon.ApplyReadingFont(frame.narrFont, 12 + add - 2, flags)
            if not smaller then
                frame.narrFont:SetFont((GameFontHighlight:GetFont()), 13 + add - 2, flags)
            end
        end
        frame.narrFont:SetSpacing(spacing)
    end
    -- The header keeps its game fonts and sizes; Floating outlines them too, and the bar gets the plain ones back.
    -- SetFont only, never SetFontObject: that would also reset the colour, shadow and justification set elsewhere.
    for _, fs in ipairs({ frame.name, frame.subtitle, frame.queueTag }) do
        if fs then
            if not fs.ssBaseFont then
                local path, size = fs:GetFont()
                fs.ssBaseFont = path and { path, size } or false
            end
            if fs.ssBaseFont then
                local path, size = fs.ssBaseFont[1], fs.ssBaseFont[2]
                if paper and fs == frame.queueTag then
                    path, size = ScrollFont("text") or path, 14
                elseif paper then
                    path = ScrollFont("title") or path
                    size = (fs == frame.name and 23 or 14) + math.floor(TextAdd() / 2)
                end
                fs:SetFont(path, size, flags)
            end
        end
    end
    if paper then
        local path = ScrollFont("text") or (GameFontHighlight:GetFont())
        frame.timeNow:SetFont(path, 14, "")
        frame.timeAll:SetFont(path, 14, "")
    end
    frame.measure:Show()
    frame.measure:SetText("A")
    local one = frame.measure:GetStringHeight() or 0
    frame.measure:SetText("A\nA")
    local two = frame.measure:GetStringHeight() or 0
    frame.measure:SetText("")
    frame.measure:Hide()
    frame.lineHeight = (two - one > 4) and (two - one) or ((custom and 12 or 13) + add + spacing)
    frame.scroll:SetHeight(frame.lineHeight * Lines())
    frame.filledFor = nil
end

-- Colours and background from the chosen theme (Theme.lua).
function addon.SpeechFramePaint()
    if not frame then
        return
    end
    local theme = addon.Theme()
    local float = Floating()
    local paper = ScrollLook()
    local bare = float or paper      -- no panel of the theme's
    local art = not bare and addon.ThemeSlice(frame, "bar")
    if bare and frame.ssSlice then frame.ssSlice:Hide() end
    frame.band:SetShown(not art and not bare)
    frame.lineTop:SetShown(not bare)
    frame.lineBottom:SetShown(not bare)
    addon.ThemeBackground(frame.band, true)
    frame.lineTop:SetColorTexture(theme.line[1], theme.line[2], theme.line[3], theme.line[4])
    frame.lineBottom:SetColorTexture(theme.line[1], theme.line[2], theme.line[3], theme.line[4] * 0.6)
    frame.name:SetTextColor(unpack(theme.title))
    frame.textFont:SetTextColor(unpack(theme.text))
    -- The game's drop shadow behind dark ink on paper reads as bold: off on the light theme.
    frame.textFont:SetShadowColor(0, 0, 0, theme.light and 0 or 1)
    frame.textFont:SetShadowOffset(theme.light and 0 or 1, theme.light and 0 or -1)
    if frame.narrFont then
        frame.narrFont:SetTextColor(unpack(theme.sub))
        frame.narrFont:SetShadowColor(0, 0, 0, theme.light and 0 or 1)
        frame.narrFont:SetShadowOffset(theme.light and 0 or 1, theme.light and 0 or -1)
    end
    addon.ThemeShadow(frame.name)
    addon.ThemeShadow(frame.subtitle)
    frame.subtitle:SetTextColor(unpack(theme.sub))
    addon.ThemeShadow(frame.controls.time)
    frame.controls.time:SetTextColor(unpack(theme.sub))
    frame.progress:SetStatusBarColor(theme.accent[1], theme.accent[2], theme.accent[3], 0.9)
    frame.track:SetColorTexture(unpack(theme.track))
    -- The still picture's thin ring and its soft halo, in the theme's accent.
    frame.ring:SetColorTexture(theme.accent[1], theme.accent[2], theme.accent[3], 1)
    frame.ringHalo:SetColorTexture(theme.accent[1], theme.accent[2], theme.accent[3], 0.25)
    for _, button in ipairs(iconButtons) do
        InkIcon(button)
    end
    PaintFades(theme, art)
    if float then
        -- Over the world, whatever the theme: light words with a firm shadow on the shade. The light theme's dark
        -- ink is for its paper, and Floating has none.
        frame.shade:SetVertexColor(0, 0, 0)
        frame.shade:SetAlpha(addon.SpeechFloatShade())
        local sub = { 0.86, 0.82, 0.72 }
        if theme.light then frame.name:SetTextColor(1, 0.82, 0) end
        frame.textFont:SetTextColor(1, 1, 1)
        for _, fs in ipairs({ frame.textFont, frame.narrFont, frame.name, frame.subtitle, frame.queueTag }) do
            if fs then
                fs:SetShadowColor(0, 0, 0, 1)
                fs:SetShadowOffset(1, -1)
            end
        end
        if frame.narrFont then frame.narrFont:SetTextColor(sub[1], sub[2], sub[3]) end
        frame.subtitle:SetTextColor(sub[1], sub[2], sub[3])
        frame.queueTag:SetTextColor(sub[1], sub[2], sub[3])
    end
    if paper then
        -- Ink on parchment, whatever the theme, with no drop shadow.
        local ink = SCROLL.INK
        frame.textFont:SetTextColor(unpack(ink.text))
        frame.narrFont:SetTextColor(unpack(ink.narr))
        frame.name:SetTextColor(unpack(ink.title))
        frame.subtitle:SetTextColor(unpack(ink.sub))
        frame.queueTag:SetTextColor(unpack(ink.quiet))
        frame.timeNow:SetTextColor(unpack(ink.quiet))
        frame.timeAll:SetTextColor(unpack(ink.quiet))
        frame.progress:SetStatusBarColor(unpack(ink.live))
        frame.track:SetColorTexture(unpack(ink.track))
        frame.ring:SetColorTexture(unpack(ink.ring))
        frame.ringHalo:SetColorTexture(ink.ring[1], ink.ring[2], ink.ring[3], 0.35)
        for _, fs in ipairs({ frame.textFont, frame.narrFont, frame.name, frame.subtitle, frame.queueTag,
            frame.timeNow, frame.timeAll }) do
            fs:SetShadowColor(0, 0, 0, 0)
            fs:SetShadowOffset(0, 0)
        end
        if frame.wave then frame.wave.now = nil end
    end
    frame.filledFor = nil         -- the header carries the theme's colour for the title
end

-- Floating's shade, 0 (clear) to 1; 0.4 unless the player set it.
function addon.SpeechFloatShade()
    local v = tonumber(DB().speechFloatShade)
    if not v then return 0.4 end
    return math.max(0, math.min(1, v))
end
if addon.ThemeRegister then
    addon.ThemeRegister(function() addon.SpeechFramePaint() end)
end

-- A queued quest line starts after the player may have walked away, when
-- "npc" no longer exists. Its portrait is rendered into a texture of its own
-- at queue time (the NPC is still there) and swapped in when it plays.
local function HideCapturedPortraits()
    for _, tex in ipairs(frame.captured or {}) do
        tex:Hide()
    end
end

-- The unit showing a line's speaker right now, or nil: the quest window's NPC, else the same NPC targeted, under the
-- mouse or on a nameplate (addon.UnitWithGUID).
local function SpeakerUnit(sd)
    if not (sd and sd.npcGUID) then
        return nil
    end
    if addon.UnitWithGUID then
        return addon.UnitWithGUID(sd.npcGUID)
    end
    local ok, same = pcall(function() return UnitExists("npc") and UnitGUID("npc") == sd.npcGUID end)
    return ok and same and "npc" or nil
end

local function LineStillHeld(owner)
    if owner == addon.activeSound or owner == current then return true end
    if addon.pausedSound and addon.pausedSound.sd == owner then return true end
    for _, list in ipairs({ addon.speechQueue or {}, addon.speechHistory or {} }) do
        for _, sd in ipairs(list) do
            if sd == owner then return true end
        end
    end
    return false
end

function addon.SpeechFrameCapturePortrait(sd)
    if not sd or not sd.npcGUID or sd.portraitTex then
        return
    end
    -- The quest window's NPC, or the same NPC targeted or on a nameplate (a quest opened from the tracker).
    local unit = SpeakerUnit(sd)
    if not unit then
        return
    end
    Build()
    frame.captured = frame.captured or {}
    local tex
    for _, t in ipairs(frame.captured) do
        -- Not one a line in the history or the paused line still shows (Previous / Resume bring those back).
        if not t.owner or not LineStillHeld(t.owner) then
            tex = t
            break
        end
    end
    if not tex then
        tex = frame:CreateTexture(nil, "ARTWORK")
        tex:SetAllPoints(frame.portrait)
        tex:AddMaskTexture(frame.portraitMask)
        table.insert(frame.captured, tex)
    end
    if tex.owner then
        tex.owner.portraitTex = nil
    end
    -- The moving head too, while the NPC is still here to load it from.
    CaptureModel(sd)
    tex:Hide()
    if pcall(SetPortraitTexture, tex, unit) then
        tex.owner = sd
        sd.portraitTex = tex
    end
end

-- --------------------------------------------------------------------------
-- The moving head (speechPortrait3D, on by default; owner, 2026-11-07)
-- --------------------------------------------------------------------------
-- The NPC's model in a PlayerModel: SetUnit("npc") while it is still the one
-- the player is talking to (its exact look), else SetCreature by the ID in its
-- GUID (the speech frame mostly shows after the player has walked away).
-- Nothing to load (books, narrator lines, game objects) or a model that never
-- arrives: the still picture instead.
-- One talk for every sentence: the question (65) and exclamation (64) talks
-- wave the arms about, and with the camera on the face the plain talk reads as
-- the mouth and head moving (owner, 2026-11-07: "just see its face moving").
local TALK, STAND = 60, 0
local MODEL_GRACE = 1.0        -- seconds a model gets to load before the still picture takes over
local SENTENCE_REST = 0.3      -- seconds still at the end of each sentence but the last
-- The face framing: the portrait zoom (SetPortraitZoom(1), as 3D unit-frame portraits do), which aims at the model's
-- own face whatever its height, at its natural distance, with nothing moved. Tried and dropped on 2026-11-07 (owner's
-- screenshots): a fixed up/down offset in model units (right for one NPC's height, wrong for the next), a closer
-- default distance of 0.8 (cut off the top of the head), and SetCamera(0) (it framed the middle of the whole body).
-- speechHeadZoom scales the distance (1 = natural, under 1 = closer); /ss face <zoom> tunes it live. The default,
-- 1.35, is the owner's pick in game (2026-11-07: 1.1 first, then the crown was cut off on Gornek; 1.35 frames the
-- whole head). A screen-space shift down (SetViewTranslation) was tried for that and did nothing in game: removed.
local HEAD_ZOOM = 1.35

local function ApplyFace(m)
    pcall(m.SetPosition, m, 0, 0, 0)
    pcall(m.SetPortraitZoom, m, 1)
    pcall(m.SetCamDistanceScale, m, tonumber(DB().speechHeadZoom) or HEAD_ZOOM)
end
-- The tutorial's moving-head example frames the player's head the same way, so it looks as it will in play.
addon.ApplySpeakerFace = ApplyFace

-- /ss face [zoom]: how close the head is; shown on the head on screen now.
function addon.SpeechFrameFace(zoom)
    local db = DB()
    if zoom then db.speechHeadZoom = zoom end
    if frame and frame.model and frame.model:IsShown() then
        ApplyFace(frame.model)
    end
    return tonumber(db.speechHeadZoom) or HEAD_ZOOM
end

-- A line's own model, loaded from the NPC while the player is still talking to it (SetUnit: its exact look) and kept
-- for when the line plays later -- queued, replayed, or reached with Previous. Without it the bar fell back to
-- SetCreature(ID), which for some NPCs gives a different look every time: Chana (female Amani troll, one display)
-- showed as a red-haired male troll, then a yellow-haired one (owner's screenshots, 2026-11-23).
-- A model is reused once its line is gone from the current, queued and heard lines.
function CaptureModel(sd)
    if not (frame and sd and sd.npcGUID) or sd.preview or sd.textType == "item" or not Head3D() then
        return nil
    end
    if sd.modelFrame and sd.modelFrame.owner == sd then
        return sd.modelFrame
    end
    local unit = SpeakerUnit(sd)
    if not unit then
        return nil
    end
    frame.lineModels = frame.lineModels or {}
    local m
    for _, candidate in ipairs(frame.lineModels) do
        if not candidate.owner or not LineStillHeld(candidate.owner) then
            m = candidate
            break
        end
    end
    if not m then
        m = frame.NewModel()
        table.insert(frame.lineModels, m)
    end
    if m.owner and m.owner.modelFrame == m then
        m.owner.modelFrame = nil
    end
    if not pcall(function() m:ClearModel(); m:SetUnit(unit) end) then
        return nil
    end
    m:Hide()
    m.owner = sd
    sd.modelFrame = m
    return m
end
addon.SpeechFrameCaptureModel = CaptureModel

local function ShowModel(sd)
    -- The preview (/ss frame) shows the player's own head, so /ss face can be tried anywhere.
    -- Only when chosen: the still picture is the default (owner, 2026-11-07).
    if not (frame.baseModel and sd and (sd.npcGUID or sd.npcID or sd.preview)) or sd.textType == "item"
        or not Head3D() then
        return false
    end
    -- The line's own model when it has one (or can take one now); the shared one otherwise.
    local own = CaptureModel(sd)
    -- /ssdebug: which creature the head comes from, and how (a follower or a troll standing nearby being the
    -- quest window's "npc" would show here as an ID that is not the speaker's).
    if addon.DebugPrint and not sd.preview then
        local id = addon.CreatureIDFromGUID and sd.npcGUID and addon.CreatureIDFromGUID(sd.npcGUID) or sd.npcID
        addon.DebugPrint(("SpeakStone head: %s, creature %s, %s"):format(tostring(sd.npcName), tostring(id),
            own and "captured from the NPC" or (SpeakerUnit(sd) and "from the NPC now"
                or (sd.npcGUID and "rebuilt from the creature ID"
                    or ("the quest giver, display " .. tostring(SpeakStone_GiverDisplay
                        and sd.npcName and SpeakStone_GiverDisplay[sd.npcName]))))))
    end
    for _, other in ipairs(frame.lineModels or {}) do
        if other ~= own then other:Hide() end
    end
    frame.baseModel:Hide()
    if own then
        frame.model = own
        frame.ApplyFace = ApplyFace
        ApplyFace(own)
        own.talkAnim, own.plan, own.planFor, own.current = nil, nil, nil, nil
        own.shownAt = GetTime()
        own:Show()
        return true
    end
    local m = frame.baseModel
    frame.model = m
    local shown = false
    pcall(function()
        m:ClearModel()
        if sd.preview then
            m:SetUnit("player")
            shown = true
        elseif SpeakerUnit(sd) then
            m:SetUnit(SpeakerUnit(sd))
            shown = true
        elseif sd.npcGUID then
            -- An NPC the player met (so the client has it cached), gone now: rebuilt from the ID in its GUID.
            local id = addon.CreatureIDFromGUID and addon.CreatureIDFromGUID(sd.npcGUID)
            if id and m.SetCreature then
                m:SetCreature(id)
                shown = true
            end
        else
            -- sd.npcID: a quest opened from the tracker, voiced by its giver (addon.QuestSpeaker), who is not nearby.
            -- By display ID (GiverDisplays.lua), never SetCreature: for a creature the client has not cached that
            -- showed another NPC's head (owner, 2026-12-08: Scrollmaster Ruma, a tortollan, as a blood elf).
            -- No display known: the still picture.
            local display = SpeakStone_GiverDisplay and sd.npcName and tonumber(SpeakStone_GiverDisplay[sd.npcName])
            if display and m.SetDisplayInfo then
                m:SetDisplayInfo(display)
                shown = true
            end
        end
    end)
    if not shown then
        return false
    end
    frame.ApplyFace = ApplyFace
    ApplyFace(m)
    m.talkAnim, m.plan, m.planFor, m.current = nil, nil, nil, nil
    m.shownAt = GetTime()
    m:Show()
    return true
end

-- When each sentence of the line is spoken (the pack's sentence timings when it
-- has them, the word estimate otherwise). A sentence that is a stage direction
-- the narrator reads leaves the NPC still.
function addon.SpeechTalkPlan(text, duration, soundFile)
    if not (addon.SubtitleWords and addon.SubtitleTiming and duration and duration > 0) then
        return nil
    end
    local narrated = addon.ClipNarrated and addon.ClipNarrated(soundFile, text)
    local words = addon.SubtitleWords(text or "", narrated)
    if #words == 0 then
        return nil
    end
    local times, starts = addon.SubtitleTiming(words, duration, soundFile)
    starts = starts or addon.SubtitleSentences(words)
    local plan = {}
    for s, first in ipairs(starts) do
        local nextFirst = starts[s + 1]
        plan[#plan + 1] = {
            from = times[first] or 0,
            to = nextFirst and times[nextFirst] or duration,
            anim = TALK,
            quiet = narrated and words[first]:sub(1, 1) == "<",
            -- The breath between sentences: the head stops for it, so it follows the voice line by line.
            rest = nextFirst and SENTENCE_REST or 0,
        }
    end
    return plan
end

-- The talk to play at `elapsed` seconds into the line: an animation ID, or STAND.
function addon.SpeechTalkAt(plan, elapsed)
    for _, p in ipairs(plan or {}) do
        if elapsed >= p.from and elapsed < p.to then
            if p.quiet or elapsed >= p.to - p.rest then
                return STAND
            end
            return p.anim
        end
    end
    return STAND
end

local function UpdateTalk(sd, elapsed, duration, playing)
    local m = frame.model
    if not (m and m:IsShown()) then
        return
    end
    -- A model that never loaded (an NPC the client has no data for): the still picture.
    if m.GetModelFileID and GetTime() - (m.shownAt or 0) > MODEL_GRACE then
        local ok, file = pcall(m.GetModelFileID, m)
        if ok and (not file or file == 0) then
            m:Hide()
            if frame.ShowStill then frame.ShowStill(sd) end
            return
        end
    end
    if not m.SetAnimation then
        return
    end
    if m.planFor ~= sd then
        m.plan, m.planFor = addon.SpeechTalkPlan(sd.text, duration, sd.soundFile), sd
    end
    local want = (playing and m.plan) and addon.SpeechTalkAt(m.plan, elapsed) or STAND
    if want ~= m.current then
        m.current = want
        m.talkAnim = want ~= STAND and want or nil
        pcall(m.SetAnimation, m, want)
    end
end

-- A lore story with no art of its own: no picture at all (owner 2026-12-07).
local function HidePicture()
    HideCapturedPortraits()
    frame.model:Hide()
    for _, other in ipairs(frame.lineModels or {}) do
        other:Hide()
    end
    frame.portrait:Hide()
    frame.ring:Hide()
    frame.ringHalo:Hide()
end

local function ShowStill(sd)
    if NoPicture(sd) then
        HidePicture()
        return
    end
    frame.portrait:SetTexCoord(0, 1, 0, 1)
    frame.ring:Show()
    frame.ringHalo:Show()
    HideCapturedPortraits()
    frame.portrait:Show()
    if sd.portraitTex and sd.portraitTex.owner == sd then
        frame.portrait:Hide()
        sd.portraitTex:Show()
        return
    end
    local done = false
    local unit = SpeakerUnit(sd)
    if unit then
        pcall(function()
            SetPortraitTexture(frame.portrait, unit)
            done = true
        end)
    end
    if not done then
        frame.portrait:SetTexture(sd.portraitArt or sd.portraitIcon
            or (sd.textType == "item" and "Interface\\Icons\\INV_Misc_Book_09" or "Interface\\Icons\\INV_Misc_Note_01"))
        -- A lore picture cut to its kind (Lore.lua LORE_CROP): an achievement's frame away, a boss's bust.
        if sd.portraitArt and type(sd.portraitCoords) == "table" then
            frame.portrait:SetTexCoord(unpack(sd.portraitCoords))
        end
    end
end

-- The moving head when there is one to show, else the still picture in its ring.
local function SetPortrait(sd)
    frame.ShowStill = ShowStill
    if NoPicture(sd) then
        HidePicture()
        return
    end
    if ShowModel(sd) then
        HideCapturedPortraits()
        frame.portrait:Hide()
        frame.ring:Hide()
        frame.ringHalo:Hide()
        return
    end
    frame.model:Hide()
    for _, other in ipairs(frame.lineModels or {}) do
        other:Hide()
    end
    ShowStill(sd)
end

-- The setting changed: show the clip on screen the new way.
function addon.SpeechFrameRefreshPortrait()
    if frame and current then
        SetPortrait(current)
    end
end

-- Who is speaking, and the quest (a book: its title, then the page), shown apart.
local function HeaderParts(sd)
    local name = Readable(sd.npcName)
    local title = Readable(sd.title)
    if sd.textType == "item" then
        name, title = title or "Book", sd.page and ("Page " .. sd.page) or nil
    end
    if sd.textType == "lore" then
        name, title = title or "Lore", Readable(sd.loreWhere)
    end
    name = name or title or "SpeakStone"
    if title == name then
        title = nil
    end
    return name, title
end
addon.SpeechFrameHeaderParts = HeaderParts

-- The report sign (it took the favourite star's place and name): shown for a
-- real clip, hidden for the preview, which has nothing to report.
function addon.SpeechFrameRefreshStar()
    if not frame or not frame.controls.star then return end
    frame.controls.star:SetShown(current ~= nil and not current.preview and current.soundFile ~= nil)
end

-- Set further down with the animation code: the bar's height, eased to when it is showing.
local SetBarHeight

-- The header row (owner 2026-12-05, "tighten it"; 2026-12-06, of the empty row beside the buttons: "make use of the
-- top line with text, such a waste"): the name and title always sit on the buttons' row and the bar is a row
-- shorter. When they do not fit beside the buttons (a long quest title) the name keeps up to 60% of the room and the
-- title is shortened with "..."; hovering the header shows both whole. Until 2026-12-06 a long header kept its own
-- row under the buttons instead.
local HEADER_ROW = 23

local function LeftmostControl()
    local c = frame.controls
    if c.previous:IsShown() then return c.previous end
    if c.next:IsShown() then return c.next end
    return c.pause
end

local function Unbounded(fs)
    if fs.GetUnboundedStringWidth then
        local ok, w = pcall(fs.GetUnboundedStringWidth, fs)
        if ok and type(w) == "number" then return w end
    end
    return fs:GetStringWidth() or 0
end

-- Whether the header fits on the buttons' row, and how far in from the right the buttons start.
local function HeaderFits()
    local left, right = LeftmostControl():GetLeft(), frame:GetRight()
    if type(left) ~= "number" or type(right) ~= "number" then return false end
    local inset = right - left + 10
    local room = WIDTH - inset - TextLeft()
    local need = Unbounded(frame.name) + (frame.subtitle:GetText() ~= "" and (10 + Unbounded(frame.subtitle)) or 0)
    return need <= room, inset
end

local function PlaceHeader(inline, inset)
    frame.headerInline = inline
    frame.headerInset = inline and inset or nil
    frame.name:ClearAllPoints()
    frame.name:SetPoint("LEFT", frame.portraitArea, "RIGHT", 14, 0)
    frame.name:SetPoint("TOP", frame, "TOP", 0, (inline and -9 or -32) - TopInset())
    frame.subtitle:ClearAllPoints()
    frame.subtitle:SetPoint("BOTTOMLEFT", frame.name, "BOTTOMRIGHT", 10, 1)
    frame.subtitle:SetPoint("RIGHT", frame, "RIGHT", -(inline and inset or 16), 0)
    -- The head stays centred on the shorter bar.
    frame.portraitArea:ClearAllPoints()
    frame.portraitArea:SetPoint("TOPLEFT", frame, "TOPLEFT", PortraitLeft(),
        -(HEIGHT - (inline and HEADER_ROW or 0) - math.max(PORTRAIT, 1)) / 2 - TopInset())
end

-- Floating's header, centred over the words: the small picture, the name, then "•  title" and "•  +N" in the quieter
-- colour. The name keeps at most 60% of the row when there is a title, as on the bar.
local function FloatHeader()
    frame.headerInline, frame.headerInset = true, nil
    frame.name:SetWidth(0)
    local nameW = Unbounded(frame.name)
    local hasTitle = (frame.subtitle:GetText() or "") ~= ""
    local subW = hasTitle and Unbounded(frame.subtitle) or 0
    local queued = frame.queueTag:IsShown()
    local qW = queued and Unbounded(frame.queueTag) or 0
    local iconW = (current and not NoPicture(current)) and (FLOAT_ICON + 8) or 0
    local room = WIDTH - 2 * FLOAT_SIDE - iconW - (hasTitle and 10 or 0) - (queued and (10 + qW) or 0)
    nameW = math.max(40, math.min(nameW + 2, room * (hasTitle and 0.6 or 1)))
    subW = hasTitle and math.max(1, math.min(subW + 2, room - nameW)) or 0
    local total = iconW + nameW + (hasTitle and (10 + subW) or 0) + (queued and (10 + qW) or 0)
    local x = math.floor((WIDTH - total) / 2 + 0.5)
    frame.portraitArea:ClearAllPoints()
    frame.portraitArea:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -6)
    frame.name:ClearAllPoints()
    frame.name:SetPoint("TOPLEFT", frame, "TOPLEFT", x + iconW, -10)
    frame.name:SetWidth(nameW)
    frame.subtitle:ClearAllPoints()
    frame.subtitle:SetPoint("BOTTOMLEFT", frame.name, "BOTTOMRIGHT", 10, 1)
    frame.subtitle:SetWidth(math.max(subW, 1))
    frame.queueTag:ClearAllPoints()
    frame.queueTag:SetPoint("BOTTOMLEFT", hasTitle and frame.subtitle or frame.name, "BOTTOMRIGHT", 10, hasTitle and 0 or 1)
end

-- The scroll's header: the name, the quest under it, the text under both, the round picture at the top
-- right; "+N" (lines waiting) at the bottom right, after the clip's length.
local function ScrollHeader()
    frame.headerInline, frame.headerInset = true, nil
    local side, hasTitle = SCROLL.SIDE, (frame.subtitle:GetText() or "") ~= ""
    local width = WIDTH - 2 * side - SCROLL.PORTRAIT - 12
    frame.portraitArea:ClearAllPoints()
    frame.portraitArea:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -side, -SCROLL.PORTRAIT_TOP)
    frame.name:ClearAllPoints()
    frame.name:SetPoint("TOPLEFT", frame, "TOPLEFT", side, -SCROLL.NAME_TOP)
    frame.name:SetWidth(width)
    frame.subtitle:ClearAllPoints()
    frame.subtitle:SetPoint("TOPLEFT", frame.name, "BOTTOMLEFT", 0, -1)
    frame.subtitle:SetWidth(width)
    frame.queueTag:ClearAllPoints()
    frame.queueTag:SetPoint("RIGHT", frame, "BOTTOMRIGHT", -side, SCROLL.TIME_ROW)
    frame.timeAll:ClearAllPoints()
    if frame.queueTag:IsShown() then
        frame.timeAll:SetPoint("RIGHT", frame.queueTag, "LEFT", -12, 0)
    else
        frame.timeAll:SetPoint("RIGHT", frame, "BOTTOMRIGHT", -side, SCROLL.TIME_ROW)
    end
    -- The text starts under the picture as well as under the header.
    frame.headHeight = math.max(SCROLL.PORTRAIT_TOP + SCROLL.PORTRAIT + 4, SCROLL.NAME_TOP + (frame.name:GetStringHeight() or 23)
        + (hasTitle and 1 + (frame.subtitle:GetStringHeight() or 14) or 0) + 8)
    frame.scroll:ClearAllPoints()
    frame.scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", side, -frame.headHeight)
    frame.scroll:SetPoint("RIGHT", frame, "RIGHT", -side, 0)
end

-- The name's width and the header's place for the room the buttons leave. The name keeps at most 60% of the row
-- when there is a title, so a long name still leaves the quest some room.
local function FitHeader()
    if Floating() then
        FloatHeader()
        return
    end
    if ScrollLook() then
        ScrollHeader()
        return
    end
    -- Unbounded before measuring: GetStringWidth is capped by the width the last line set, so a long name after a
    -- short one ("Bob", then "Archmage Khadgar") came out as "Ar...".
    frame.name:SetWidth(0)
    local hasTitle = (frame.subtitle:GetText() or "") ~= ""
    local row = WIDTH - TextLeft() - 16
    local natural = frame.name:GetStringWidth() or 0
    frame.name:SetWidth(natural > 0 and math.min(natural + 2, row * (hasTitle and 0.6 or 1)) or row * 0.6)
    -- On the buttons' row whenever the row can be measured (inset is nil only before the bar has been laid out). A
    -- lore card is narrow: a header that does not fit beside its buttons gets its own row, whole, under them.
    local fits, inset = HeaderFits()
    local inline = inset ~= nil and (fits or not loreLayout)
    if fits then
        frame.name:SetWidth(natural + 2)
    elseif inline then
        local room = WIDTH - inset - TextLeft()
        frame.name:SetWidth(math.max(40, math.min(natural + 2, room * (hasTitle and 0.6 or 1))))
    end
    PlaceHeader(inline, inset)
end

-- Text and header, once per clip.
local function Fill(sd)
    -- A lore card or the bar, laid out before anything is measured.
    if LoreMode(sd) ~= loreLayout then
        loreLayout = LoreMode(sd)
        ApplyLayout()
        if ScrollStyle() then
            -- Between the parchment and a story's card, which is drawn in the theme.
            addon.SpeechFramePaint()
            addon.SpeechFrameApplyFont()
        end
    end
    FillBanner(sd)
    FillPlate(sd)
    local name, title = HeaderParts(sd)
    frame.name:SetWidth(0)
    frame.name:SetText(name)
    if title and Floating() then title = "\226\128\162  " .. title end   -- "•  title"
    frame.subtitle:SetText(title or "")
    FitHeader()
    local text = Readable(sd.text)
    if text then
        text = text:gsub("\r", ""):gsub("\n%s*\n+", "\n\n")
    else
        text = "|cff9d9d9d(No text for this line.)|r"
    end
    -- The text area's width as laid out; the layout's own sum when the client has not caught up with a width change
    -- (a lore card after a quest line, or back).
    local width = frame.scroll:GetWidth()
    local expected = WIDTH - TextLeft() - TextRight()
    if not width or width <= 0 or math.abs(width - expected) > 4 then
        width = expected
    end
    frame.textWidth = width
    frame.plain, frame.litIndex, frame.readKey, frame.spokenY = text, nil, nil, nil
    frame.segs = Segments(text)
    FillWave(sd)
    local textHeight = LayoutSegments(PlainSegTexts())
    frame.textHeight = textHeight
    -- Fixed lines, or grown to fit the whole text (capped); never grown when compact. A lore story always shows whole.
    local lines = Lines()
    if LoreCard(sd) or (DB().speechFitText and not Compact() and not Trial() and not Floating()
        and not ScrollLook()) then
        lines = math.max(lines, math.min(MAX_FIT_LINES, math.ceil(textHeight / frame.lineHeight)))
    end
    local scrollHeight = frame.lineHeight * lines
    frame.scroll:SetHeight(scrollHeight)
    -- Room under the text, when it does not all fit, so the last sentence can roll up to the middle like the
    -- rest instead of stopping at the bottom edge (owner, 2026-11-19).
    local pad = 0
    if textHeight > scrollHeight then
        pad = math.max(0, math.floor(scrollHeight / 2 - frame.lineHeight / 2 + 0.5))
        -- Whole lines on the small bar, so the last scroll step also lands on a line.
        if Trial() or Floating() or ScrollLook() then pad = frame.lineHeight * math.floor(lines / 2) end
    end
    frame.scrollChild:SetSize(width, textHeight + pad)
    -- Never shorter than the portrait needs.
    local saved = frame.headerInline and HEADER_ROW or 0
    if ScrollLook() then
        SetBarHeight(frame.headHeight + scrollHeight + SCROLL.WAVE_GAP + SCROLL.WAVE_H + SCROLL.WAVE_BOTTOM)
    else
        SetBarHeight(math.max(HEIGHT - BASE_LINE - saved, PORTRAIT + 24,
            HEIGHT + scrollHeight - BASE_LINE * TEXT_LINES - saved,
            loreLayout == "plate" and (frame.plateHeight or 0) + 2 * PLATE_TOP or 0) + TopInset())
    end
    frame.scroll:SetVerticalScroll(0)
    frame.scrollTarget = 0
    frame.filledFor = sd
    addon.SpeechFrameRefreshStar()
    local kind = KINDS[sd.preview and "description" or sd.textType or ""]
    if kind and not Floating() and not ScrollLook() then
        frame.kind.icon:SetTexture(kind.tex)
        frame.kind.icon:SetDesaturated(kind.grey == true)
        frame.kind.tip = kind.tip
        frame.kind:Show()
    else
        frame.kind:Hide()
    end
end

local function Refresh()
    local sd = current
    if frame.filledFor ~= sd then
        Fill(sd)
    end
    local elapsed = Elapsed(sd)
    local duration = Duration(sd)
    -- The moving head talks while the voice does, sentence by sentence; still when paused or done.
    UpdateTalk(sd, elapsed, duration, duration ~= nil and not paused and sd.isPlaying == true)
    -- Read along: the word being spoken lit in the text, when the player has that on.
    if frame.plain and addon.ReadTokens then
        -- Paused, the scroll keeps its place: its unread words are faded, and darkening them all would look finished.
        local reading = not paused and sd.isPlaying or paused and ScrollLook()
        local playing = duration and reading and (DB().subtitleHighlight ~= false)
            and not frame.plain:find("|", 1, true)
        if playing then
            if frame.readPlain ~= frame.plain or frame.readDuration ~= duration then
                frame.readPlain = frame.plain
                frame.readDuration = duration
                frame.readTokens, frame.readSpoken, frame.readWords = addon.ReadTokens(frame.plain,
                    addon.ClipNarrated and addon.ClipNarrated(sd.soundFile, frame.plain))
                frame.readTimes, frame.readStarts = addon.SubtitleTiming(frame.readWords, duration, sd.soundFile)
                frame.litIndex = nil
            end
            local index = elapsed >= duration and 0 or addon.SubtitleWordAt(frame.readTimes, elapsed + 0.12)
            local span = addon.SubtitleSpan(frame.readStarts, index, frame.readWords, true)
            local litKey = index .. (span and (":" .. span[1]) or "")
            if frame.litIndex ~= litKey then
                frame.litIndex = litKey
                -- Also notes where the spoken word sits (spokenY), so the auto-scroll below follows the
                -- voice's real pace (sentence timings) instead of assuming words spread evenly over the clip.
                SetSegTexts(LitSegTexts(index, span))
            end
        elseif frame.litIndex then
            frame.litIndex = nil
            frame.spokenY = nil
            SetSegTexts(PlainSegTexts())
        end
    end
    if duration then
        local fraction = math.min(1, elapsed / duration)
        frame.progress:SetValue(fraction)
        -- Auto-scroll: keep the line being spoken (estimated from how far
        -- through the clip we are) in the middle of the text area.
        local range = frame.scroll:GetVerticalScrollRange()
        if range > 0 and not paused and DB().speechAutoScroll ~= false and GetTime() >= (frame.manualScrollUntil or 0) then
            -- The spoken line sits in the middle, between the soft top and bottom edges (owner, 2026-11-19);
            -- the OnUpdate above glides there. The read-along word's place in the text when there is one,
            -- else how far through the clip we are.
            local y = frame.spokenY or fraction * (frame.textHeight or frame.scrollChild:GetHeight())
            local target = y - frame.scroll:GetHeight() / 2 + (frame.lineHeight or 0) / 2
            -- Whole lines only, so no line is shown cut in half at the top or bottom -- except in compact
            -- mode, where the text rolls up continuously with the voice instead of stepping a line at a time
            -- (owner, 2026-11-19: "make it scroll through smoothly").
            if not Compact() or ScrollLook() then
                local step = frame.lineHeight or 1
                target = math.floor(target / step + 0.5) * step
            end
            frame.scrollTarget = math.max(0, math.min(target, range))
        end
    else
        frame.progress:SetValue(0)
    end
    local total = addon.queueTotal or 0
    local queuePos = (total > 1 and not sd.preview) and (addon.queuePos or 1) or 0
    local clockSec = math.floor(duration and math.min(elapsed, duration) or elapsed)
    local durSec = duration and math.floor(duration) or -1
    if frame.lastClockSec ~= clockSec or frame.lastDurSec ~= durSec or frame.lastQueuePos ~= queuePos or frame.lastQueueTotal ~= total then
        frame.lastClockSec = clockSec
        frame.lastDurSec = durSec
        frame.lastQueuePos = queuePos
        frame.lastQueueTotal = total
        local tStr = duration and (Clock(math.min(elapsed, duration)) .. " / " .. Clock(duration)) or Clock(elapsed)
        if queuePos > 0 then
            tStr = queuePos .. "/" .. total .. "   " .. tStr
        end
        frame.controls.time:SetText(tStr)
        frame.timeNow:SetText(Clock(clockSec))
        frame.timeAll:SetText(duration and Clock(duration) or "")
    end
    frame.controls.pause:SetGlyph(paused and "play" or "pause")
    if sd.chunked == nil then
        sd.chunked = (addon.ClipChunkStarts and addon.ClipChunkStarts(sd.soundPath)) ~= nil
    end
    if sd.chunked then
        frame.controls.pause.tooltip = paused and "Resume: picks up at the start of the part it was paused in."
            or "Pause the narration. Resume picks up at the start of the part it was paused in."
    else
        frame.controls.pause.tooltip = paused and "Resume: the game cannot pick a clip up part-way, so the line starts again."
            or "Pause the narration. The game cannot pick a clip up part-way, so Resume starts the line again."
    end
    local showNext = not sd.preview and addon.speechQueue and #addon.speechQueue > 0
    frame.controls.next:SetShown(showNext)
    local prev = frame.controls.previous
    prev:SetShown(not sd.preview and addon.speechHistory and #addon.speechHistory > 0)
    local anchor = showNext and frame.controls.next or frame.controls.pause
    if prev.anchor ~= anchor then
        prev.anchor = anchor
        prev:ClearAllPoints()
        prev:SetPoint("RIGHT", anchor, "LEFT", -ICON_GAP, 0)
    end
    -- Floating: the lines waiting behind this one at the header's end ("+1"), the header centred again when it changes.
    -- The scroll shows them at its bottom right.
    if Floating() or ScrollLook() then
        local waiting = (not sd.preview and addon.speechQueue and #addon.speechQueue) or 0
        if frame.queueCount ~= waiting then
            frame.queueCount = waiting
            frame.queueTag:SetText(waiting > 0 and ((Floating() and "\226\128\162  +" or "+") .. waiting) or "")
            frame.queueTag:SetShown(waiting > 0)
            FitHeader()
        end
        return
    end
    -- Next or Previous turning up moves the buttons' left edge: fit the header to the room now left. A header placed
    -- before the bar could be measured (its own row) is filled again once, onto the buttons' row.
    local fits, inset = HeaderFits()
    if inset then
        if not frame.headerInline and (fits or not loreLayout) then
            frame.filledFor = nil
        elseif frame.headerInline and math.abs(inset - (frame.headerInset or 0)) > 0.5 then
            FitHeader()
        end
    end
end

local function ShouldShow(sd)
    if not sd then
        return false
    end
    if sd.preview then
        return true
    end
    if not DB().showSpeechFrame or sd.frameDismissed then
        return false
    end
    -- The subtitles take over the job of showing the text.
    if addon.SubtitlesEnabled and addon.SubtitlesEnabled() then
        return false
    end
    -- No longer hidden behind a Blizzard talking head (owner, 2026-11-23: it hid the bar while the quest line kept
    -- playing, "shouldn't it stay on?"): the line being read stays on screen with its text.
    if SourceWindowOpen(sd) then
        return false
    end
    if CombatMode() == "hide" and InFight() then
        return false
    end
    if SteppedAside() then
        return false
    end
    if paused then
        return true
    end
    if lingerUntil then
        return frame:IsShown() and GetTime() < lingerUntil
    end
    return sd.isPlaying
end

-- --------------------------------------------------------------------------
-- Animation (speechAnimate, on by default; player request 2026-12-04).
-- The bar fades in while gliding up a few pixels, fades out
-- when it goes, and each new line's words fade in. The fade is a level the
-- combat fade multiplies, so "Fade in combat" still works; the glide is a
-- Translation animation, which moves the bar as drawn and never its saved
-- position.
-- --------------------------------------------------------------------------
-- Fade in .18 s, fade out .2 s, new line .28 s (smoothstep), divided by
-- speechAnimSpeed (0.5 = half speed, 2 = twice as fast; 1 = Normal).
local ANIM_IN, ANIM_OUT, LINE_IN, GLIDE = 0.18, 0.2, 0.28, 12
-- Height ease (SIZE_EASE 10: a tenth of the way per 1/100 s, roughly) and the flight out of the dialogue
-- window (lifted over .1 s, flown over .42 s, landing with a jump of 7 over .4 s).
local SIZE_EASE = 10
local FLY_LIFT, FLY_TIME, FLY_LAND, FLY_GIVE = 0.1, 0.42, 0.4, 7
-- The bar flies from a dialogue window that closed this recently.
local FLY_WINDOW = 0.6
local anim = { level = 1, want = 1, base = 1 }
local animator

local function Animated()
    return DB().speechAnimate ~= false
end

local function AnimSpeed()
    local v = tonumber(DB().speechAnimSpeed) or 1
    return math.max(0.25, math.min(3, v))
end

local function Smooth(t)
    return t * t * (3 - 2 * t)
end

local function ApplyAlpha()
    local alpha = anim.base * Smooth(anim.level)
    frame:SetAlpha(alpha)
    -- A 3D model draws at its own alpha whatever its parent's (owner, 2026-11-23: "the 3D spoken head didn't
    -- fade at all"), so it is set on the model itself.
    local m = frame.model
    if m and m:IsShown() and m.lastAlpha ~= alpha then
        m.lastAlpha = alpha
        pcall(m.SetModelAlpha, m, alpha)
        pcall(m.SetAlpha, m, alpha)
    end
end

local function AnimStep(_, elapsed)
    local busy = false
    if anim.level ~= anim.want then
        local step = elapsed * AnimSpeed() / (anim.want > anim.level and ANIM_IN or ANIM_OUT)
        if anim.want > anim.level then
            anim.level = math.min(anim.want, anim.level + step)
        else
            anim.level = math.max(anim.want, anim.level - step)
        end
        ApplyAlpha()
        if anim.level == 0 and anim.want == 0 then
            frame:Hide()
        end
        busy = anim.level ~= anim.want
    end
    if anim.lineT then
        anim.lineT = anim.lineT + elapsed
        local t = math.min(1, anim.lineT * AnimSpeed() / LINE_IN)
        if frame.scroll then frame.scroll:SetAlpha(Smooth(t)) end
        if t >= 1 then anim.lineT = nil else busy = true end
    end
    local want = anim.heightWant
    if want then
        local height = frame:GetHeight() or want
        height = height + (want - height) * math.min(1, elapsed * SIZE_EASE * AnimSpeed())
        if math.abs(want - height) < 0.5 then
            height, anim.heightWant = want, nil
        else
            busy = true
        end
        frame:SetHeight(height)
    end
    if not busy then
        animator:Hide()
    end
end

local function Animate()
    if not animator then
        animator = CreateFrame("Frame")
        animator:SetScript("OnUpdate", AnimStep)
    end
    animator:Show()
end

local function Glide()
    if not frame.glide then
        local group = frame:CreateAnimationGroup()
        local down = group:CreateAnimation("Translation")
        down:SetOffset(0, -GLIDE)
        down:SetDuration(0.001)
        down:SetOrder(1)
        local up = group:CreateAnimation("Translation")
        up:SetOffset(0, GLIDE)
        up:SetOrder(2)
        if up.SetSmoothing then up:SetSmoothing("OUT") end
        frame.glide, frame.glideUp = group, up
    end
    frame.glideUp:SetDuration((ANIM_IN + 0.06) / AnimSpeed())
    frame.glide:Stop()
    frame.glide:Play()
end

-- The dialogue window the bar flies out of: Dialogue UI's, or Blizzard's quest / gossip frame. Where it was, in
-- screen pixels, as it closed.
local lastWindow   -- { x, y, w, h, at }
local FLY_SOURCES = { "DUIQuestFrame", "QuestFrame", "GossipFrame" }

local function NoteWindow(win)
    local x, y = win:GetCenter()
    local w, h = win:GetSize()
    local scale = win:GetEffectiveScale() or 1
    if x and y and w and h and w > 0 and h > 0 then
        lastWindow = { x = x * scale, y = y * scale, w = w * scale, h = h * scale, at = GetTime() }
    end
end

local flyHooked = {}
local function HookFlySources()
    for _, name in ipairs(FLY_SOURCES) do
        local win = _G[name]
        if win and win.HookScript and not flyHooked[win] then
            flyHooked[win] = true
            win:HookScript("OnHide", function(self)
                pcall(NoteWindow, self)
            end)
        end
    end
end

local flyHookFrame = CreateFrame("Frame")
flyHookFrame:RegisterEvent("PLAYER_LOGIN")
flyHookFrame:RegisterEvent("ADDON_LOADED")
flyHookFrame:SetScript("OnEvent", function()
    HookFlySources()
end)

-- The bar flies from the window that just closed to where it rests: lifted a little, flown, then landing with a
-- small jump, growing from the window's size to its own as it goes. Returns false when there is no such window.
local function Fly()
    local from = lastWindow
    lastWindow = nil
    if not from or GetTime() - from.at > FLY_WINDOW then
        return false
    end
    local x, y = frame:GetCenter()
    local w = frame:GetWidth()
    local scale = frame:GetEffectiveScale() or 1
    if not x or not y or not w or w <= 0 then
        return false
    end
    -- Translations are in the bar's own units.
    local dx, dy = (from.x - x * scale) / scale, (from.y - y * scale) / scale
    local grow = math.max(0.5, math.min(1.6, from.w / (w * scale)))
    local speed = AnimSpeed()
    if frame.fly then
        frame.fly:Stop()
    end
    local group = frame.flyGroup or frame:CreateAnimationGroup()
    frame.flyGroup = group
    if not frame.flyParts then
        local p = {}
        p.at = group:CreateAnimation("Translation")
        p.at:SetOrder(1)
        p.size = group:CreateAnimation("Scale")
        p.size:SetOrder(1)
        p.lift = group:CreateAnimation("Translation")
        p.lift:SetOrder(2)
        p.go = group:CreateAnimation("Translation")
        p.go:SetOrder(3)
        p.shrink = group:CreateAnimation("Scale")
        p.shrink:SetOrder(3)
        p.give = group:CreateAnimation("Translation")
        p.give:SetOrder(4)
        p.settle = group:CreateAnimation("Translation")
        p.settle:SetOrder(5)
        for _, a in pairs(p) do
            if a.SetSmoothing then a:SetSmoothing("IN_OUT") end
        end
        if p.settle.SetSmoothing then p.settle:SetSmoothing("OUT") end
        frame.flyParts = p
    end
    local p = frame.flyParts
    -- Jump to the window, at its size.
    p.at:SetOffset(dx, dy)
    p.at:SetDuration(0.001)
    if p.size.SetScaleFrom then
        p.size:SetScaleFrom(1, 1)
        p.size:SetScaleTo(grow, grow)
    else
        p.size:SetScale(grow, grow)
    end
    p.size:SetDuration(0.001)
    -- Lift, fly home while shrinking to size, and land.
    p.lift:SetOffset(0, 4)
    p.lift:SetDuration(FLY_LIFT / speed)
    p.go:SetOffset(-dx, -dy - 4 - FLY_GIVE)
    p.go:SetDuration(FLY_TIME / speed)
    if p.shrink.SetScaleFrom then
        p.shrink:SetScaleFrom(1, 1)
        p.shrink:SetScaleTo(1 / grow, 1 / grow)
    else
        p.shrink:SetScale(1 / grow, 1 / grow)
    end
    p.shrink:SetDuration(FLY_TIME / speed)
    p.give:SetOffset(0, FLY_GIVE * 2)
    p.give:SetDuration(FLY_LAND * 0.35 / speed)
    p.settle:SetOffset(0, -FLY_GIVE)
    p.settle:SetDuration(FLY_LAND * 0.65 / speed)
    if frame.glide then
        frame.glide:Stop()
    end
    group:Play()
    frame.fly = group
    return true
end

-- The bar's height: eased to while it shows and animates (SIZE_EASE), set at once otherwise.
SetBarHeight = function(height)
    if frame:IsShown() and Animated() and anim.want == 1 then
        if math.abs((frame:GetHeight() or 0) - height) >= 0.5 then
            anim.heightWant = height
            Animate()
        end
        return
    end
    anim.heightWant = nil
    frame:SetHeight(height)
end

-- Show the bar at `base` alpha (the combat fade), fading and gliding in if it was hidden.
local function ShowBar(base)
    anim.base = base or 1
    if not Animated() then
        anim.level, anim.want, anim.lineT = 1, 1, nil
        if frame.scroll then frame.scroll:SetAlpha(1) end
        ApplyAlpha()
        frame:Show()
        return
    end
    if not frame:IsShown() then
        anim.level = 0
        frame:Show()
        HookFlySources()
        local ok, flew = pcall(Fly)
        if not (ok and flew) then
            pcall(Glide)
        end
    end
    if anim.want ~= 1 or anim.level ~= 1 then
        anim.want = 1
        Animate()
    end
    ApplyAlpha()
end

local function HideBar()
    if not frame or not frame:IsShown() then
        return
    end
    if not Animated() then
        anim.level, anim.want = 0, 0
        frame:Hide()
        return
    end
    if anim.want ~= 0 then
        anim.want = 0
        Animate()
    end
end

-- A new line in a bar already showing: its words fade in.
local function FadeLineIn()
    if frame and frame:IsShown() and Animated() and frame.scroll then
        anim.lineT = 0
        frame.scroll:SetAlpha(0)
        Animate()
    end
end

local function Clear()
    current = nil
    paused = false
    lingerUntil = nil
    if frame then
        HideBar()
    end
    if driver then
        driver:Hide()
    end
end

-- The buttons, the X and the time: shown while the mouse is on the bar (Floating: or the row under it), gone
-- CHROME_HOLD seconds after it leaves, and for CLICK_HOLD seconds after a click, eased over a few ticks; or always
-- there (ButtonsAlways). Their room is kept while they are out of sight, so nothing moves when they come. The right-click menu, key bindings and the controller work whatever they show.
local CHROME_HOLD, CLICK_HOLD = 1.5, 5
local function FloatChrome()
    local paper, always = ScrollLook(), ButtonsAlways()
    local now = GetTime()
    if frame:IsShown() and frame:IsMouseOver(4, Floating() and -(ICON_SIZE + 12) or -4, -4, 4) then
        frame.hoverAt = now
    end
    local clicked = frame.clickedAt and now - frame.clickedAt < CLICK_HOLD
    local want = (always or clicked or frame.hoverAt and now - frame.hoverAt < CHROME_HOLD) and 1 or 0
    local a = frame.chromeAlpha or 0
    if a < want then
        a = math.min(want, a + 0.34)
    elseif a > want then
        a = math.max(want, a - 0.2)
    end
    if a ~= frame.chromeAlpha then
        frame.chromeAlpha = a
        frame.chrome:SetAlpha(a)
    end
    if paper then frame.wave:SetAlpha(always and 1 or 1 - a) end      -- the buttons take the waveform's place
end

local function Tick()
    if not current or (lingerUntil and GetTime() >= lingerUntil) then
        Clear()
        return
    end
    if ShouldShow(current) then
        Refresh()
        FloatChrome()
        -- "Fade in combat": 0.6 (was 0.3, owner 2026-11-23: "I don't think it should fade out as much").
        local faded = CombatMode() == "fade" and InFight()
        if faded ~= frame.combatFaded then
            frame.combatFaded = faded
            if frame.scroll then UpdateFades(frame.scroll) end
        end
        ShowBar(faded and COMBAT_FADE_ALPHA or 1)
    else
        HideBar()
    end
end

local function Watch(sd)
    Build()
    current = sd
    if not driver then
        driver = CreateFrame("Frame")
        local acc = 0
        driver:SetScript("OnUpdate", function(_, elapsed)
            acc = acc + elapsed
            if acc >= UPDATE_INTERVAL then
                acc = 0
                Tick()
            end
        end)
    end
    driver:Show()
    Tick()
end

-- --------------------------------------------------------------------------
-- Controls
-- --------------------------------------------------------------------------

function Pause()
    local sd = current
    if not sd or paused then
        return
    end
    if not sd.preview and addon.PauseSound and addon.PauseSound() then
        -- The "pause" notice sets paused and the place (shared with Read Quest and the quest log's buttons).
        return
    end
    pausedElapsed = Elapsed(sd)
    paused = true
    if not sd.preview then
        pausing = true
        addon.StopCurrentSound(true)
        pausing = false
    end
    Tick()
end

function Resume()
    local sd = current
    if not sd or not paused then
        return
    end
    paused = false
    if sd.preview then
        sd.startedAt = GetTime() - pausedElapsed
    elseif addon.PausedSound and addon.PausedSound() == sd then
        addon.ResumeSound()
    else
        -- A chunked clip picks up at the chunk it was paused in; a single-file clip starts over (head of the file).
        addon.ReplaySound(sd, pausedElapsed)
    end
    Tick()
end

function Replay()
    local sd = current
    if not sd then
        return
    end
    paused = false
    lingerUntil = nil
    if sd.preview then
        sd.startedAt = GetTime()
    else
        addon.ReplaySound(sd)
    end
    Tick()
end

function StopNarration()
    local sd = current
    if sd and not sd.preview then
        if sd.textType == "item" and addon.StopBook then
            addon.StopBook()
        elseif addon.activeSound == sd then
            addon.StopCurrentSound()
        end
        -- Stop means stop: the queue goes too.
        if addon.ClearSpeechQueue then addon.ClearSpeechQueue() end
    end
    Clear()
end

-- The X stops the voice and closes the bar, the same as Stop (owner 2026-12-08: clicking X "doesn't stop the
-- audio, it just keeps going"). It used to close the bar and let the line finish, an agent's choice from 2026-10-05.
-- To hide the bar and keep the voice, switch the bar off (Settings) or use the combat / flight-path hiding.
function Dismiss()
    StopNarration()
end

-- Global on purpose: Bindings.xml calls it by name.
function SpeakStone_TogglePause()
    if paused then
        Resume()
        return
    end
    local sd = addon.activeSound
    if sd and (sd.isPlaying or sd.nextSoundTimer) then
        if current ~= sd then
            Watch(sd)
        end
        Pause()
    end
end

-- --------------------------------------------------------------------------
-- Controller hooks (Gamepad.lua)
-- --------------------------------------------------------------------------

function addon.SpeechFrameGet()
    return frame, current
end

function addon.SpeechFrameControl(action)
    if not current then
        if action == "pause" then SpeakStone_TogglePause() end
        return
    end
    if action == "pause" then
        if paused then Resume() else Pause() end
    elseif action == "stop" then
        StopNarration()
    elseif action == "replay" then
        Replay()
    elseif action == "close" then
        Dismiss()
    elseif action == "next" then
        if current.preview or not (addon.speechQueue and #addon.speechQueue > 0) then return end
        paused = false
        lingerUntil = nil
        if addon.PlayNextQueued then addon.PlayNextQueued() end
    elseif action == "previous" then
        if current.preview or not (addon.speechHistory and #addon.speechHistory > 0) then return end
        paused = false
        lingerUntil = nil
        if addon.PlayPreviousQueued then addon.PlayPreviousQueued() end
    end
end

-- Move by (dx, dy) UIParent units; the controller's D-pad. Ignores the lock: a deliberate move.
function addon.SpeechFrameNudge(dx, dy)
    if not frame then return end
    local scale = frame:GetScale()
    local left, top = frame:GetLeft(), frame:GetTop()
    if not left then return end
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left + dx / scale, top + dy / scale)
    SavePosition()
end

-- One size step bigger (+1) or smaller (-1); the controller's shoulder buttons.
function addon.SpeechFrameResize(step)
    local db = DB()
    local index = 2
    local currentKey = CurrentSizeKey()
    for i, size in ipairs(SIZES) do
        if size.key == currentKey then index = i end
    end
    index = math.max(1, math.min(#SIZES, index + step))
    db[SizeKeyName()] = SIZES[index].key
    if frame then ApplyPosition() end
end

function addon.SpeechFrameResetPosition()
    DB().speechFramePos = nil
    if frame then ApplyPosition() end
end

-- /ss frame: a sample line to place and size the frame with.
function addon.SpeechFramePreview()
    if current and current.preview then
        Clear()
        return
    end
    if addon.activeSound and addon.activeSound.isPlaying then
        print("|cff33ff99SpeakStone:|r narration is playing; try again once it has finished.")
        return
    end
    paused = false
    lingerUntil = nil
    Build()
    local sd = {
        preview = true,
        text = PREVIEW_TEXT,
        npcName = "SpeakStone",
        title = "Preview",
        duration = 24,
        startedAt = GetTime(),
    }
    SetPortrait(sd)
    Watch(sd)
end

-- For the tutorial's speech bar page: show the sample (unless it is up
-- already), take it down again, and where the bar's edges are in UIParent
-- units (bottom, top) so the tutorial can keep out of its way.
function addon.SpeechFrameShowPreview()
    if not (current and current.preview) then
        addon.SpeechFramePreview()
    end
    return current ~= nil and current.preview == true
end

function addon.SpeechFrameHidePreview()
    if current and current.preview then
        Clear()
    end
end

function addon.SpeechFramePreviewShown()
    return current ~= nil and current.preview == true
end

function addon.SpeechFrameBounds()
    if not (frame and frame:IsShown() and frame:GetTop()) then
        return nil
    end
    local ratio = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
    return frame:GetBottom() * ratio, frame:GetTop() * ratio
end

-- --------------------------------------------------------------------------
-- Menu
-- --------------------------------------------------------------------------

function OpenMenu(owner)
    Build()
    local db = DB()
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        -- No menu API on this client: step through the sizes instead.
        local index = 1
        local currentKey = CurrentSizeKey()
        for i, size in ipairs(SIZES) do
            if size.key == currentKey then index = i end
        end
        db[SizeKeyName()] = SIZES[index % #SIZES + 1].key
        ApplyPosition()
        return
    end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle("SpeakStone speech bar")
        -- While TV size is in force (controller, or the TV / Sofa layout) these two menus set the TV choices.
        local tvTag = TVNow() and " (controller / TV)" or ""
        local sizeMenu = root:CreateButton("Size" .. tvTag)
        for _, size in ipairs(SIZES) do
            sizeMenu:CreateRadio(size.label,
                function() return CurrentSizeKey() == size.key end,
                function() db[SizeKeyName()] = size.key; ApplyPosition() end)
        end
        local themes = root:CreateButton("Theme")
        for _, key in ipairs(addon.ThemeOrder) do
            themes:CreateRadio(addon.Themes[key].label, function() return addon.Theme().key == key end,
                function() addon.SetTheme(key) end)
        end
        local textMenu = root:CreateButton("Text size" .. tvTag)
        for _, size in ipairs(TEXT_SIZES) do
            textMenu:CreateRadio(size.label,
                function() return CurrentTextKey() == size.key end,
                function() db[TextKeyName()] = size.key; addon.SpeechSettingChanged("speechTextSize") end)
        end
        local linesMenu = root:CreateButton("Lines at a time")
        for _, n in ipairs({ 3, 4 }) do
            linesMenu:CreateRadio(n .. " lines", function() return Lines() == n end,
                function() db.speechLines = n; addon.SpeechSettingChanged("speechLines") end)
        end
        local combatMenu = root:CreateButton("In combat")
        for _, opt in ipairs({ { "show", "Keep showing" }, { "fade", "Fade it back" }, { "hide", "Hide it (the voice carries on)" } }) do
            combatMenu:CreateRadio(opt[2], function() return CombatMode() == opt[1] end,
                function() db.speechCombat = opt[1] end)
        end
        root:CreateCheckbox("Always show the buttons",
            function() return ButtonsAlways() end,
            function()
                db.speechButtons = ButtonsAlways() and "hover" or "always"
                if addon.RefreshSettingChecks then addon.RefreshSettingChecks() end
            end)
        root:CreateCheckbox("Hide on flight paths",
            function() return db.speechHideOnTaxi == true end,
            function() db.speechHideOnTaxi = db.speechHideOnTaxi ~= true end)
        root:CreateCheckbox("TV size while using a controller",
            function() return db.speechTVOnPad end,
            function()
                db.speechTVOnPad = not db.speechTVOnPad
                addon.SpeechSettingChanged("speechTextSize")
                addon.SpeechSettingChanged("speechSize")
            end)
        root:CreateCheckbox("Auto-scroll the text",
            function() return db.speechAutoScroll ~= false end,
            function() db.speechAutoScroll = db.speechAutoScroll == false end)
        root:CreateCheckbox("Show all the text (grow the frame)",
            function() return db.speechFitText end,
            function()
                db.speechFitText = not db.speechFitText
                addon.SpeechSettingChanged("speechFitText")
            end)
        root:CreateCheckbox("Compact: four scrolling lines",
            function() return db.speechCompact == true end,
            function()
                db.speechCompact = not db.speechCompact
                addon.SpeechSettingChanged("speechCompact")
            end)
        root:CreateCheckbox("Queue quests (don't interrupt)",
            function() return db.queueQuestSpeech end,
            function()
                db.queueQuestSpeech = not db.queueQuestSpeech
                addon.SpeechSettingChanged("queueQuestSpeech")
            end)
        root:CreateCheckbox("Lock position",
            function() return db.speechFrameLocked end,
            function() db.speechFrameLocked = not db.speechFrameLocked end)
        root:CreateButton("Reset position (top of the screen)", function()
            db.speechFramePos = nil
            ApplyPosition()
        end)
        if addon.SetControllerLayout then
            local pad = root:CreateButton("Controller")
            for _, opt in ipairs({ { "XBOX", "Xbox" }, { "PS", "PlayStation" }, { "KBM", "None (keyboard and mouse)" } }) do
                pad:CreateRadio(opt[2], function() return addon.ControllerLayout() == opt[1] end,
                    function() addon.SetControllerLayout(opt[1]) end)
            end
            pad:CreateDivider()
            pad:CreateTitle("Button to take the bar")
            for _, b in ipairs({ "PADBACK", "PADLSTICK", "PADRSTICK" }) do
                pad:CreateRadio(addon.ControllerLabel(b), function() return addon.ControllerFocusButton() == b end,
                    function() addon.SetControllerFocusButton(b) end)
            end
        end
        root:CreateDivider()
        if current and not current.preview and addon.OpenReportMenu then
            local reportSub = root:CreateButton("Report this voice line")
            for _, r in ipairs(addon.REPORT_REASONS or {}) do
                reportSub:CreateButton(r.label, function()
                    if addon.HarvestRecordBug and addon.HarvestRecordBug(current, r.key) then
                        print("|cffffd100SpeakStone:|r Reported |cff00ccff" .. tostring(current.soundFile) .. "|r (" .. r.label .. ") -- added to your capture export (/ssharvest export).")
                        if addon.RefreshSettingsStatus then addon.RefreshSettingsStatus() end
                    else
                        print("|cffffd100SpeakStone:|r Already reported |cff00ccff" .. tostring(current.soundFile) .. "|r (" .. r.label .. ").")
                    end
                end)
            end
        end
        root:CreateCheckbox("Auto-accept quests",
            function() return db.autoAcceptQuests end,
            function() db.autoAcceptQuests = not db.autoAcceptQuests end)
        root:CreateButton("SpeakStone settings...", function()
            if addon.ShowSettings then addon:ShowSettings() end
        end)
        root:CreateButton("Turn the speech bar off", function()
            db.showSpeechFrame = false
            print("|cff33ff99SpeakStone:|r speech bar off. Turn it back on in /ss.")
            Clear()
        end)
    end)
end

-- --------------------------------------------------------------------------
-- Notices from the playback code
-- --------------------------------------------------------------------------

-- A speech-frame option changed (the gear menu, /ss, or the game's
-- Options page): apply it to the frame now, not on the next clip.
function addon.SpeechSettingChanged(key)
    if type(key) == "string" and key:find("^dragGrid") and addon.UIK and addon.UIK.PreviewDragGrid then
        addon.UIK.PreviewDragGrid(3)
    end
    if addon.SubtitleSettingChanged then
        addon.SubtitleSettingChanged(key)
    end
    if (key == "readingFont" or key == "speechTextSize" or key == "speechLines" or key == "speechCompact"
        or key == "speechTVAlways" or key == "speechTVOnPad") and addon.SpeechFrameApplyFont then
        addon.SpeechFrameApplyFont()
        if frame then ApplyPosition() end
    end
    if addon.FontPreviewRefresh then
        addon.FontPreviewRefresh()
    end
    if key == "speechBar" and frame then
        ApplyLayout()
        addon.SpeechFramePaint()
        addon.SpeechFrameApplyFont()
        ApplyPosition()
        if frame:IsShown() and current then
            Refresh()
            SetPortrait(current)   -- in or out of Floating: the moving head or the round still picture
        end
    elseif key == "speechFloatShade" and frame then
        addon.SpeechFramePaint()
    elseif key == "speechFitText" and frame then
        frame.filledFor = nil
    elseif key == "showReportButton" then
        if addon.UpdateQuestButtonVisibility then addon.UpdateQuestButtonVisibility() end
        if addon.UpdateMissingVoiceIcons then addon.UpdateMissingVoiceIcons() end
        if frame and frame:IsShown() then Refresh() end
    elseif (key == "speechSize" or key == "speechFramePos") and frame then
        ApplyPosition()
    elseif key == "queueQuestSpeech" and not DB().queueQuestSpeech and addon.ClearSpeechQueue then
        addon.ClearSpeechQueue()
    end
end

-- The bar itself, built (hidden) and placed where the player keeps it if it was not yet: the zone banner opens in the
-- same spot (owner 2026-12-07: "the first time it appears it should be where speechbar normally goes").
function addon.SpeechFrameAnchor()
    Build()
    return frame
end

local function Notify(event, sd)
    for _, name in ipairs({ "QuestTextSyncNotify", "SubtitleNotify" }) do
        if addon[name] then
            -- Dialogue sync has no paused state: a pause is a stop to it, as it always was. Subtitles stay up, frozen.
            local sent = (event == "pause" and name == "QuestTextSyncNotify") and "stop" or event
            local ok, err = pcall(addon[name], sent, sd)
            if not ok then
                geterrorhandler()(err)
            end
        end
    end
    if event == "start" then
        if current and current.preview then
            Clear()
        end
        paused = false
        lingerUntil = nil
        Build()
        -- Only on a fresh clip: a replay after walking away has no NPC to
        -- take the portrait from, and keeps the one it had.
        if frame.portraitFor ~= sd then
            SetPortrait(sd)
            frame.portraitFor = sd
        end
        if current ~= sd then
            FadeLineIn()
        end
        Watch(sd)
    elseif sd ~= current then
        return
    elseif event == "finish" then
        lingerUntil = GetTime() + LINGER_SECONDS
        Tick()
    elseif event == "pause" then
        -- Paused by any button (addon.PauseSound): the bar shows it paused at the same place.
        pausedElapsed = sd.pausedAt or Elapsed(sd)
        paused = true
        Tick()
    elseif event == "stop" then
        if pausing then
            return
        end
        Clear()
    end
end
function addon.SpeechFrameNotify(event, sd)
    if addon.Timed then
        addon.Timed("speech bar " .. tostring(event), Notify, event, sd)
    else
        Notify(event, sd)
    end
end
