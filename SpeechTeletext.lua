local addonName, addon = ...

-- The speech bar as a page of teletext (owner, 2027-01-01: "one of the audio speech bar styles in teletext ... form, and it
-- loads line at a time"), the news pages British televisions had: seven colours on black, block letters, a page number
-- that rolls round until the page is found, and then the page a row at a time. It is a look like the ones in
-- SpeechLooks.lua; what it does its own way:
--
--   pages       a text longer than the bar turns a page, as teletext's own long stories did, where the others scroll
--   loading     speechTeletextLoad = "page": the page comes in row by row at once, and the words change colour as they are
--               read; "voice": each line comes when the voice reaches it
--   the foot    the four coloured keys of the remote: Replay, Pause, Skip, Journal
--
-- Rows do not "come in": they are all there, under a black cover that is drawn back (Cover). The page being black, nobody
-- sees it. The lettering is our own (tools/build_teletext_font.py). Players see the word "Teletext" only: the BBC's
-- service had a name of its own, and that is theirs.

local ART = "Interface\\AddOns\\" .. addonName .. "\\Art\\Teletext\\"
local FACE = { key = "_teletext", path = ART .. "SpeakStoneTeletext.ttf" }
local TALL = { key = "_teletext_tall", path = ART .. "SpeakStoneTeletextTall.ttf" }

local WHITE, YELLOW, CYAN = { 1, 1, 1 }, { 1, 1, 0 }, { 0, 1, 1 }
local GREEN, RED, BLUE, CLEAR = { 0, 1, 0 }, { 1, 0, 0 }, { 0, 0, 1 }, { 0, 0, 0, 0 }

local SIZE, CELL = 20, 12                -- the letters of the head and foot: a cell is 0.6 of the size, forty to the row
local SIDE = 14
local HEAD = 30                          -- where the page under the head begins
local BAND, BAND_H = 32, 52              -- the blue band with the kind of page and the speaker
local SUB = 90                           -- the quest's name
local FOOT = 48                          -- from the text's end to the bar's: the times, then the keys
local KEYS_Y = 14                        -- the keys' middle, from the bottom
local KEY = 14                           -- their letters, smaller than the text's (owner, 2027-01-02)
local KEY_CELL = KEY * CELL / SIZE

-- At the usual speed (speechAnimSpeed). The voice has begun by then, so it is quicker than it was on a television: as slow
-- as that, in lumps and with letters missing at first, was tried and taken back (owner, 2027-01-02: "too slow").
local SEARCH = 0.5                       -- the page number rolls
local ROW = 0.06                         -- from one row to the next

local DAYS = { "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" }
local MONTHS = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }
local KIND = { gossip = "TALK", item = "BOOK", lore = "STORY" }     -- any other line is a quest's

local function DB()
    return SpeakStone_ForeverMainDB or SpeakStone_MainDB or {}
end

-- A page number of its own for every line, the same each time: 100 to 899, from the number in its clip's name.
local function PageNumber(sd)
    local id = not sd.preview and type(sd.soundFile) == "string" and tonumber(sd.soundFile:match("%d+"))
    return id and 100 + id % 800 or 100
end
addon.TeletextPageNumber = PageNumber

-- The kind of page in block letters: the font's own, one for each capital.
local function BlockLetters(word)
    return (word:gsub("%u", function(c)
        local code = 0xE000 + c:byte()          -- U+E041 to U+E05A, in UTF-8
        return string.char(0xE0 + math.floor(code / 4096), 0x80 + math.floor(code / 64) % 64, 0x80 + code % 64)
    end))
end

-- How far the page has come `t` seconds after it was asked for: how many of its rows are in (0 while searching).
local function RowsIn(t, speed)
    t = t * speed - SEARCH
    return t < 0 and 0 or math.floor(t / ROW) + 1
end

-- Where the cover over the page starts with `n` rows in, from the bar's top; nil once it is all in. The rows are: three of
-- the band, the quest's name (with a story's picture), the lines of text, the times, the keys.
local function CoverTop(n, head, line, rows)
    if n <= 0 then return HEAD end
    if n <= 3 then return BAND + n * BAND_H / 3 end
    if n <= 4 + rows then return head + (n - 4) * line end
    if n == 5 + rows then return head + rows * line + FOOT - 2 * KEYS_Y + 6 end
    return nil
end

-- How many lines of the page on show are in. turned: seconds since it was turned to, or nil for the first one; row: the line
-- being read, counted from the first page's first (nil: not known); all: whatever the voice has reached.
local function LinesIn(rows, page, row, turned, speed, all)
    local n = rows
    if turned then n = math.min(n, math.floor(turned * speed / ROW) + 1) end
    if row and not all and addon.TeletextWithVoice() then n = math.min(n, math.max(0, row + 1 - page * rows)) end
    return n
end
addon.TeletextParts = { RowsIn = RowsIn, CoverTop = CoverTop, LinesIn = LinesIn, BlockLetters = BlockLetters }

local function Write(fs, face, size, colour)
    if addon.FontUsable(face) then
        fs:SetFont(face.path, size, "")
    else
        fs:SetFont((GameFontHighlight:GetFont()), size * 0.75, "")       -- until the game has been restarted
    end
    fs:SetShadowColor(0, 0, 0, 0)
    fs:SetTextColor(unpack(colour))
    fs:SetWordWrap(false)
    fs.ssRole = false
end

-- --------------------------------------------------------------------------
-- The coloured keys
-- --------------------------------------------------------------------------

local function Skip()
    addon.SpeechFrameControl(addon.speechQueue and #addon.speechQueue > 0 and "next" or "stop")
end

local KEYS = {
    { label = "Replay", colour = RED, tip = "Hear the line again from the start.",
      press = function() addon.SpeechFrameControl("replay") end },
    { label = "Pause", colour = GREEN, tip = "Pause the voice, or carry on.",
      press = function() addon.SpeechFrameControl("pause") end },
    { label = "Skip", colour = YELLOW, tip = "On to the next line waiting, or stop if there is none.", press = Skip },
    { label = "Journal", colour = CYAN, tip = "Every voiced quest, greeting, book and place.",
      press = function() if addon.OpenAudioLibrary then addon.OpenAudioLibrary() end end },
}

local function Key(foot, i, spec)
    local key = CreateFrame("Button", nil, foot)
    key:SetSize(#spec.label * KEY_CELL + 4, KEY + 2)
    -- Spread over the row: the first at its left end, the last at its right.
    local last = 40 * CELL - #KEYS[#KEYS].label * KEY_CELL
    key:SetPoint("LEFT", foot, "BOTTOMLEFT", SIDE + (i - 1) * last / (#KEYS - 1) - 2, KEYS_Y)
    local lit = key:CreateTexture(nil, "BACKGROUND")
    lit:SetAllPoints()
    lit:SetColorTexture(spec.colour[1], spec.colour[2], spec.colour[3], 1)
    lit:Hide()
    key.text = key:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    key.text:SetPoint("LEFT", key, "LEFT", 2, 0)
    Write(key.text, FACE, KEY, spec.colour)
    key.text:SetText(spec.label)
    -- Pointed at, the colours change places, as teletext marked a word.
    key:SetScript("OnEnter", function(self)
        lit:Show()
        self.text:SetTextColor(0, 0, 0)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(self.text:GetText() or spec.label, 1, 0.82, 0)
        GameTooltip:AddLine(spec.tip, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    key:SetScript("OnLeave", function(self)
        lit:Hide()
        self.text:SetTextColor(unpack(spec.colour))
        GameTooltip:Hide()
    end)
    key:SetScript("OnClick", function()
        if not addon.SpeechFrameDocked() then spec.press() end      -- a picture of the bar has no keys
    end)
    return key
end

-- --------------------------------------------------------------------------
-- The page
-- --------------------------------------------------------------------------

local function Cover(veil)
    local t = veil:CreateTexture(nil, "OVERLAY")
    t:SetColorTexture(0, 0, 0, 1)
    t:Hide()
    return t
end

local function Build(page)
    local bar = page:GetParent()
    local art = CreateFrame("Frame", nil, page)
    art:SetAllPoints()
    -- A thin grey line round it, or a black page is lost in a dark place.
    local rim = art:CreateTexture(nil, "BACKGROUND", nil, -2)
    rim:SetPoint("TOPLEFT", -1, 1)
    rim:SetPoint("BOTTOMRIGHT", 1, -1)
    rim:SetColorTexture(0.27, 0.27, 0.27, 1)
    local back = art:CreateTexture(nil, "BACKGROUND", nil, -1)
    back:SetAllPoints()
    back:SetColorTexture(0, 0, 0, 1)

    -- On the bar, not the page: what is written waits for an effect to open the page (Effects.lua), as the words do. Under
    -- the bar's own words; over them, the covers.
    local head, foot, veil = CreateFrame("Frame", nil, bar), CreateFrame("Frame", nil, bar), CreateFrame("Frame", nil, bar)
    for _, f in ipairs({ head, foot, veil }) do f:SetAllPoints(bar) end
    local function Text(column, colour)
        local fs = head:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        fs:SetPoint("TOPLEFT", head, "TOPLEFT", SIDE + column * CELL, -8)
        Write(fs, FACE, SIZE, colour)
        return fs
    end
    local asked, service, rolling, today = Text(0, WHITE), Text(5, YELLOW), Text(16, WHITE), Text(20, WHITE)
    service:SetText("SPEAKSTONE")
    local clock = Text(0, YELLOW)
    clock:ClearAllPoints()
    clock:SetPoint("TOPLEFT", head, "TOPRIGHT", -SIDE - 8 * CELL, -8)
    local band = head:CreateTexture(nil, "BACKGROUND")
    band:SetPoint("TOPLEFT", head, "TOPLEFT", 1, -BAND)
    band:SetPoint("TOPRIGHT", head, "TOPRIGHT", -1, -BAND)
    band:SetHeight(BAND_H)
    band:SetColorTexture(BLUE[1], BLUE[2], BLUE[3], 1)
    local kind = head:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    kind:SetPoint("LEFT", head, "TOPLEFT", SIDE, -BAND - BAND_H / 2 - 3)
    Write(kind, FACE, 56, WHITE)
    local count = head:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    Write(count, FACE, SIZE, WHITE)
    local keys = {}
    for i, spec in ipairs(KEYS) do keys[i] = Key(foot, i, spec) end
    local pageCover, textCover = Cover(veil), Cover(veil)

    local number, headHeight, line, rows, pages, left, right = 100, SUB, 24, 1, 1, SIDE, SIDE
    local onPage, turnedAt, spoken, shownAll = 0, nil, nil, false
    local wait = 0

    local function Speed()
        return math.max(0.25, math.min(3, tonumber(DB().speechAnimSpeed) or 1))
    end

    local function Count()
        count:SetText(pages > 1 and (onPage + 1) .. "/" .. pages or "")
    end

    local function Paint()
        local now, speed = GetTime(), Speed()
        local n = art.askedAt and RowsIn(now - art.askedAt, speed)
        local top = n and CoverTop(n, headHeight, line, rows)
        if not top then art.askedAt = nil end
        if top ~= art.coverTop then
            art.coverTop = top
            pageCover:SetShown(top ~= nil)
            if top then
                pageCover:ClearAllPoints()
                pageCover:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, -top)
                pageCover:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 0, 0)
            end
        end
        -- The number rolls up to the page's own, green until it is there.
        local searching = n == 0
        local at = number
        if searching then
            at = number - math.ceil((1 - (now - art.askedAt) * speed / SEARCH) * 24)
            if at < 100 then at = at + 800 end
        end
        if at ~= art.number or searching ~= art.searching then
            art.number, art.searching = at, searching
            rolling:SetText(tostring(at))
            rolling:SetTextColor(unpack(searching and GREEN or WHITE))
        end
        local shown = LinesIn(rows, onPage, spoken, turnedAt and now - turnedAt, speed, shownAll)
        if turnedAt and (now - turnedAt) * speed > ROW * rows then turnedAt = nil end
        if shown ~= art.linesIn then
            art.linesIn = shown
            textCover:SetShown(shown < rows)
            if shown < rows then
                textCover:ClearAllPoints()
                textCover:SetPoint("TOPLEFT", bar, "TOPLEFT", left - 2, -headHeight - shown * line)
                textCover:SetPoint("TOPRIGHT", bar, "TOPRIGHT", 2 - right, -headHeight - shown * line)
                textCover:SetHeight((rows - shown) * line)
            end
        end
    end

    local function Ask()
        art.askedAt = DB().speechAnimate ~= false and GetTime() or nil
        turnedAt = nil
        Paint()
    end

    local function Parts(shown)
        for _, f in ipairs({ head, foot, veil }) do f:SetShown(shown) end
    end

    art:SetScript("OnUpdate", function(_, elapsed)
        Paint()
        wait = wait - elapsed
        if wait > 0 then return end
        wait = 0.2
        local t = date("*t")
        clock:SetText(string.format("%02d:%02d/%02d", t.hour, t.min, t.sec))
        today:SetText(string.format("%s %02d %s", DAYS[t.wday], t.day, MONTHS[t.month]))
    end)
    -- Each time the bar comes up the page is asked for again.
    art:SetScript("OnShow", function() Parts(true); Ask() end)
    art:SetScript("OnHide", function() Parts(false) end)

    -- For the card on show (SpeechFrame.lua ShowLookArt).
    function art.Arrange(_, look)
        left, right = look.left, look.right
        count:ClearAllPoints()
        count:SetPoint("TOPRIGHT", bar, "TOPRIGHT", -right, -SUB - (look.drop or 0))
        Parts(true)
    end

    -- Over and under the bar's own words, each time it is put in its place (SpeechFrame.lua SCROLL.Layers).
    function art.Layers(_, level)
        head:SetFrameLevel(level - 1)
        foot:SetFrameLevel(level + 2)
        for _, key in ipairs(keys) do key:SetFrameLevel(level + 3) end
        veil:SetFrameLevel(level + 8)
    end
    art:Layers(bar:GetFrameLevel())

    -- A line has been laid out: its text begins `from` down, `perPage` lines of `height` at a time, `total` in all.
    function art.Filled(_, sd, from, height, perPage, total)
        headHeight, line, rows, pages = from, height, perPage, math.max(1, math.ceil(total / perPage))
        number = PageNumber(sd)
        asked:SetText("P" .. number)
        local word = sd.loreDelve and "DELVE" or KIND[sd.textType or ""] or "QUEST"
        kind:SetText(addon.FontUsable(FACE) and BlockLetters(word) or word)
        art.coverTop, art.linesIn = false, nil         -- the covers' places have changed
        local new = art.line ~= sd
        if new then art.line, onPage, spoken = sd, 0, nil end
        Count()
        if new then Ask() else Paint() end
    end

    -- Where the voice and the page are (SpeechFrame.lua Refresh): row as LinesIn has it, all: the player turned the page.
    function art.Follow(_, row, page, all, paused)
        spoken, shownAll = row, all
        if page ~= onPage then
            onPage = page
            turnedAt = DB().speechAnimate ~= false and GetTime() or nil
            Count()
        end
        local label = paused and "Resume" or "Pause"
        if keys[2].label ~= label then
            keys[2].label = label
            keys[2].text:SetText(label)
            keys[2]:SetWidth(#label * KEY_CELL + 4)
        end
        Paint()
    end
    return art
end

-- --------------------------------------------------------------------------
-- The look
-- --------------------------------------------------------------------------

local NOBODY = { size = 0, at = "TOPLEFT", x = 0, y = 0 }
local PLATE_W = 216                      -- as SpeechFrame.lua draws a story's framed picture

local look = {
    label = "Teletext", tooltip = "A page from an old British television: block letters in seven colours, loading a row at a time.",
    w = 2 * SIDE + 40 * CELL, left = SIDE, right = SIDE, lines = 4,
    pages = true, byVoice = true, lit = "|cffffff00", oneSize = true,
    face = NOBODY,
    nameTop = BAND + BAND_H / 2 - 18, nameLeft = 180, nameRight = SIDE, subTop = SUB, clear = SUB,
    timeRow = 34, timeLeft = SIDE, timeRight = SIDE, timeGap = 46, textBottom = FOOT,
    nameSize = 2 * SIZE, subSize = SIZE, subFont = "text", timeSize = 16, textUp = SIZE - 15,
    barArt = ART .. "Blocks.tga", barHeight = 8,
    art = { build = Build },
    fonts = { title = TALL, text = FACE, italic = FACE },
    dark = true, edge = CYAN,
    ink = {
        text = WHITE, title = YELLOW, sub = CYAN, narr = GREEN, quiet = WHITE,
        live = GREEN, ring = CLEAR, halo = CLEAR, track = BLUE,
    },
    unread = "|cff00ffff", narrUnread = "|cff00ffff",
}
do
    -- A story's picture under the band, or beside the text.
    local plate = { w = 720, right = SIDE + PLATE_W + 16, medal = true, plate = { right = SIDE, top = 94, bottom = FOOT + 4 } }
    look.stories = { plain = {}, ring = {}, plate = plate, boss = plate,
        wide = { banner = { x = SIDE, y = 92, h = 150 }, drop = 158, nameStays = true } }
end
addon.SpeechLooks.teletext = look
addon.SpeechLookOrder[#addon.SpeechLookOrder + 1] = "teletext"
addon.SpeechLookCards(look)
