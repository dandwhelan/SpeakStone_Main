local addonName, addon = ...

-- The Space crawl: subtitles as big yellow words that drift up and away into the distance, like the start of a space
-- film (owner, 2026-12-29). A style of the subtitles (subtitleStyle = "crawl"): Subtitles.lua owns the box, its place,
-- its menu and when it shows; this draws the words in it.
--
-- The game cannot tilt text, so every word stands on its own: smaller, higher and closer to the middle the further its
-- line has gone. Height and width shrink together, so both edges of the text run straight to one vanishing point.
-- The line being read stays near the front, and the crawl goes as fast as the voice.

local YELLOW = { 1, 0.91, 0.12 }
local ASIDE = { 0.8, 0.73, 0.24 }       -- narrated <stage directions>
local HORIZON = 164                     -- how high the vanishing point is, in the box's units; the lower, the faster
                                        -- the words shrink: four lines behind the voice they are tiny (owner, 2026-12-29)
local WIDTH = 700                       -- the box, where the screen has the room
local FRONT = 50                        -- the words at the front, at the usual subtitle text size; the line being read
local USUAL = 18                        -- is about 36 (owner, 2026-12-29: 34 at the front was too small, 84 "massive")
local PITCH = 1.3                       -- from one line to the next, against the size of the words
local READ_AT = 0.35                    -- lines from the front to the one being read, as it begins
local RUN_UP = 1.4                      -- lines it starts below that, and rolls in from
local CATCH_UP = 1.5                    -- how quickly it closes on the voice, a second
local LEAD = 0.12                       -- as the subtitles' own (Subtitles.lua)
local WORDS_A_SECOND = 2.6              -- for a clip whose length is not known
local ART = "Interface\\AddOns\\" .. addonName .. "\\Art\\Crawl\\"
local NOT_LATIN = { ruRU = true, koKR = true, zhCN = true, zhTW = true }
local FACE = { key = "_crawl", path = ART .. "LibreFranklin-SemiBold.ttf" }
local UTF8_CHAR = "[%z\1-\127\194-\244][\128-\191]*"

addon.CRAWL_HEIGHT = 180
-- The sky stands out past the box: this far at each side, above and below.
addon.CRAWL_SKY = { side = 90, top = 36, foot = 72 }
function addon.CrawlWidth()
    return math.min(WIDTH, UIParent:GetWidth() - 40)
end

local crawl

local function DB()
    return SpeakStone_MainDB or {}
end

-- The player's reading font if they picked one; else a plain bold face, where it has the letters.
local function FacePath()
    local own = addon.ReadingFontPath()
    if own then return own end
    if not NOT_LATIN[GetLocale()] and addon.FontUsable(FACE) then return FACE.path end
    return (GameFontHighlight:GetFont())
end

local function Dress(fs)
    fs:SetFont(crawl.path, crawl.size, DB().subtitleCrawlStars == false and "OUTLINE" or "")
    fs:SetShadowColor(0, 0, 0, 1)
    fs:SetShadowOffset(1, -1)
end

-- --------------------------------------------------------------------------
-- The lines
-- --------------------------------------------------------------------------

local function Width(text)
    crawl.measure:SetText(text)
    return crawl.measure:GetStringWidth() or 0
end

-- A word too long for a line: written smaller, or in parts that fit where words are written without spaces (Chinese).
local function Parts(text)
    local width, column = Width(text), crawl.column
    if width <= column then return { { text = text, w = width, k = 1 } } end
    if not text:find("[\227-\237]") then return { { text = text, w = column, k = column / width } } end
    local chars, parts = {}, {}
    for ch in text:gmatch(UTF8_CHAR) do chars[#chars + 1] = ch end
    local each = math.max(1, math.floor(#chars * column / width * 0.95))
    for i = 1, #chars, each do
        local part = table.concat(chars, "", i, math.min(#chars, i + each - 1))
        parts[#parts + 1] = { text = part, w = Width(part), k = 1 }
    end
    return parts
end

-- pieces: { text, w, k (its own size), word, aside }. Each line reaches both edges or near them, but for a passage's last and the heading.
local function Fold(pieces, centred)
    local space = Width("n n") - Width("nn")
    local line, width, column, tight = {}, 0, crawl.column, space * 0.65
    local function Close(last)
        if #line == 0 then return end
        local total = 0
        for _, piece in ipairs(line) do total = total + piece.w end
        local gap = space
        if #line > 1 and not centred and (not last or total + space * (#line - 1) > column) then
            -- A few long words are not pulled right across: they stand in the middle, a little short of the edges.
            gap = math.min((column - total) / (#line - 1), space * 2)
        end
        local x = -(total + gap * (#line - 1)) / 2
        for _, piece in ipairs(line) do
            piece.x = x
            x = x + piece.w + gap
        end
        crawl.lines[#crawl.lines + 1] = { pieces = line, first = line[1].word }
        line, width = {}, 0
    end
    for _, piece in ipairs(pieces) do
        -- A word that fits with the gaps drawn in a little stays: a line short of one has very wide gaps at this size.
        if #line > 0 and width + tight + piece.w > column then Close(false) end
        width = width + (#line > 0 and tight or 0) + piece.w
        line[#line + 1] = piece
    end
    Close(true)
end

-- The quest's name in capitals, as the film has its title; only where that is safe to do byte by byte.
local function Capitals(text)
    return text:find("[\128-\255]") and text or text:upper()
end

local function Release(line)
    if not line.shown then return end
    for _, piece in ipairs(line.pieces) do
        piece.fs:Hide()
        crawl.free[#crawl.free + 1] = piece.fs
        piece.fs = nil
    end
    line.shown = false
end

local function Layout()
    local now = crawl.now
    for _, line in ipairs(crawl.lines) do Release(line) end
    crawl.lines = {}
    crawl.path = FacePath()
    -- The text size setting counts for less than on the bar: from 14 to 36 is far too much at this size.
    crawl.size = math.floor(FRONT * (addon.SubtitleFontSize() / USUAL) ^ 0.6 + 0.5)
    crawl.column = addon.CrawlWidth() - 48
    crawl.shrink = crawl.size * PITCH / HORIZON
    Dress(crawl.measure)
    for _, fs in ipairs(crawl.free) do Dress(fs) end

    for _, head in ipairs({ now.name or "", now.title and Capitals(now.title) or "" }) do
        local pieces = {}
        for word in head:gmatch("%S+") do
            for _, piece in ipairs(Parts(word)) do pieces[#pieces + 1] = piece end
        end
        Fold(pieces, true)
    end
    if #crawl.lines > 0 then crawl.lines[#crawl.lines + 1] = { pieces = {} } end
    crawl.from = #crawl.lines + 1

    local pieces, aside = {}, false
    for i, raw in ipairs(now.words) do
        local text, inAside
        text, inAside, aside = addon.SubtitleStageWord(raw, aside)
        for _, piece in ipairs(Parts(text)) do
            piece.word, piece.aside = i, inAside
            pieces[#pieces + 1] = piece
        end
    end
    Fold(pieces, false)
end

-- --------------------------------------------------------------------------
-- Where it is
-- --------------------------------------------------------------------------

-- The line being read and how far through it the voice is, as one number; past the last line once the voice is done.
local function Reading(elapsed)
    local lines, times, length = crawl.lines, crawl.times, crawl.length
    if #lines < crawl.from then return crawl.from end
    if elapsed >= length then
        local pace = (#lines - crawl.from + 1) / math.max(1, length)
        return #lines + 1 + (elapsed - length) * math.max(0.3, math.min(0.8, pace))
    end
    local at = crawl.from
    for n = crawl.from, #lines do
        if (times[lines[n].first] or 0) > elapsed then break end
        at = n
    end
    local start = times[lines[at].first] or 0
    local stop = lines[at + 1] and times[lines[at + 1].first] or length
    -- One word may fill several lines (Chinese): they share its time.
    if stop <= start then return at end
    return at + math.max(0, math.min(1, (elapsed - start) / (stop - start)))
end

-- The colour of the word being read: the player's, or white, as gold would not show on yellow.
local function LitColour()
    if (DB().highlightColour or "auto") == "auto" then return 1, 1, 1 end
    local r, g, b = addon.HighlightCode(false):match("|cff(%x%x)(%x%x)(%x%x)")
    if not r then return 1, 1, 1 end
    return tonumber(r, 16) / 255, tonumber(g, 16) / 255, tonumber(b, 16) / 255
end

local function Show(line)
    for _, piece in ipairs(line.pieces) do
        local fs = table.remove(crawl.free)
        if not fs then
            fs = crawl:CreateFontString(nil, "OVERLAY")
            fs:SetJustifyH("LEFT")
            fs:SetJustifyV("BOTTOM")
            fs:SetWordWrap(false)
            Dress(fs)
        end
        fs:SetText(piece.text)
        fs:Show()
        piece.fs, piece.lit = fs, nil
    end
    line.shown = true
end

local function Step(_, dt)
    local now = crawl.now
    if not now then return end
    local sd = now.sd
    local elapsed = 0
    if not sd.waitingReason then
        elapsed = now.pausedAt or math.max(0, GetTime() - (sd.startedAt or crawl.began))
    end
    -- Aimed ahead by as long as it takes to catch up, or it would always trail the voice.
    local target = Reading(sd.waitingReason and 0 or elapsed + 1 / CATCH_UP)
    -- Just begun, or a sample starting over.
    if not crawl.pos or target < crawl.pos - 1.5 then crawl.pos = target - RUN_UP end
    crawl.pos = crawl.pos + (target - crawl.pos) * math.min(1, dt * CATCH_UP)

    local index, span = 0, nil
    if DB().subtitleHighlight ~= false and not sd.waitingReason and elapsed < crawl.length then
        index = addon.SubtitleWordAt(crawl.times, elapsed + LEAD)
        span = addon.SubtitleSpan(now.starts, index, now.words, false)
    end
    local r, g, b = LitColour()
    for n, line in ipairs(crawl.lines) do
        local away = crawl.pos - n + READ_AT
        local size = math.exp(-crawl.shrink * away)
        local y = HORIZON * (1 - size)
        -- In as it comes up to the front, out once it is too small to read.
        local alpha = math.max(0, math.min(1, (away + 0.6) / 0.9)) * math.max(0, math.min(1, (size - 0.05) / 0.14))
        if alpha <= 0 then
            Release(line)
        else
            if not line.shown then Show(line) end
            for _, piece in ipairs(line.pieces) do
                local fs = piece.fs
                if fs.SetTextScale then
                    fs:SetTextScale(size * piece.k)
                else
                    fs:SetFont(crawl.path, math.max(6, math.floor(crawl.size * size * piece.k * 2 + 0.5) / 2), "")
                end
                fs:SetPoint("BOTTOMLEFT", crawl, "BOTTOM", piece.x * size, y)
                fs:SetAlpha(alpha)
                local lit = index > 0 and piece.word ~= nil and (span and piece.word >= span[1] and piece.word <= span[2]
                    or not span and (piece.word == index or piece.word == index - 1)) or false
                if piece.lit ~= lit then
                    piece.lit = lit
                    local c = piece.aside and ASIDE or YELLOW
                    if lit then fs:SetTextColor(r, g, b) else fs:SetTextColor(c[1], c[2], c[3]) end
                end
            end
        end
    end
end

-- --------------------------------------------------------------------------
-- For Subtitles.lua
-- --------------------------------------------------------------------------

function addon.CrawlBuild(parent)
    crawl = CreateFrame("Frame", nil, parent)
    crawl:SetAllPoints()
    crawl:Hide()
    crawl.lines, crawl.free = {}, {}
    crawl.stars = crawl:CreateTexture(nil, "BACKGROUND")
    crawl.stars:SetTexture(ART .. "Stars.tga")
    local sky = addon.CRAWL_SKY
    crawl.stars:SetPoint("TOPLEFT", -sky.side, sky.top)
    crawl.stars:SetPoint("BOTTOMRIGHT", sky.side, -sky.foot)
    crawl.measure = crawl:CreateFontString(nil, "OVERLAY")
    crawl.measure:SetWordWrap(false)
    crawl.measure:SetPoint("TOP", crawl, "BOTTOM", 0, -80)
    crawl.measure:SetAlpha(0)
    crawl:SetScript("OnUpdate", Step)
    return crawl
end

-- now: what Subtitles.lua is showing { sd, words, times, starts, pausedAt }, with the speaker and the title.
function addon.CrawlLine(now, name, title)
    local same = crawl.now and crawl.now.sd == now.sd
    now.name, now.title = name, title
    crawl.now = now
    crawl.length = tonumber(now.sd.duration) or 0
    crawl.times = now.times
    if crawl.length <= 0 then
        crawl.length = #now.words / WORDS_A_SECOND
        crawl.times = addon.SubtitleWordTimes(now.words, crawl.length)
    end
    if not same then
        crawl.pos, crawl.began = nil, GetTime()
    end
    Layout()
    Step(crawl, 0)
end

-- A font, a size, a colour or the sky changed.
function addon.CrawlRestyle()
    if not crawl then return end
    crawl.stars:SetShown(DB().subtitleCrawlStars ~= false)
    if crawl.now then
        Layout()
        Step(crawl, 0)
    end
end
