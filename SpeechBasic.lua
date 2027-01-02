local addonName, addon = ...

-- The speech bar as a program on a home computer (owner, 2027-01-02, of Richard Russell's Inverter, written in BBC BASIC:
-- "make an interface based on this bbc basic too ... and speech bar"). Drawn anew, nothing of that program's. What is its
-- way of doing things: a black screen; keys in pastels down the left side, a red frame round the one that is on; "Name =
-- value"; grey for what is not on yet, a pastel once it is; a line of dashes that runs to a round node; an arrow at either
-- side where there is another page. The menu theme "basic" (MenuThemes.lua) goes with it.
--
--   pages      a text longer than the bar turns a page, as on the Teletext look (SpeechTeletext.lua)
--   printing   a page is typed out letter by letter behind a cursor, well ahead of the voice. The words are all there,
--              under black covers that are drawn back
--   the line   green dashes up to the voice, running while it reads, grey ones after it
--
-- Lettering and pictures: tools/build_basic_art.py. Players see "BASIC": the rest of the language's name is the BBC's.

local ART = "Interface\\AddOns\\" .. addonName .. "\\Art\\Basic\\"
local FACE = { key = "_basic", path = ART .. "SpeakStoneBasic.ttf" }
local NARROW = { key = "_basic_narrow", path = ART .. "SpeakStoneBasicNarrow.ttf" }

local WHITE, BLACK, CLEAR = { 1, 1, 1 }, { 0, 0, 0 }, { 0, 0, 0, 0 }
local CYAN, CREAM, PINK = { 0.75, 1, 1 }, { 1, 1, 0.75 }, { 1, 0.75, 1 }
local LILAC, MINT = { 0.75, 0.75, 1 }, { 0.75, 1, 0.75 }
local RED, GREEN, GREY = { 1, 0.25, 0.25 }, { 0, 0.9, 0 }, { 0.42, 0.42, 0.42 }

local SIZE, CELL = 18, 10.8              -- the text's letters: a cell is 0.6 of the size, forty to the row
local KEY_X, KEY_W, KEY_GAP, KEY_MAX = 8, 50, 4, 48
local LEFT, RIGHT = 84, 24               -- of the text: the keys and an arrow before it, an arrow after it
local NAME, SUB = 9, 34                  -- the speaker and the quest, from the top
local FOOT, TIMES = 36, 17               -- from the text's end to the bar's; the times' middle
local DASH = 16

local RATE = 140                         -- letters a second, at the usual speed (speechAnimSpeed): the voice reads some 15
local WAIT = 0.2                         -- the cursor alone, before the first page
local SHARE = 0.3                        -- of a short line's length, at most, for its page to be typed

-- What is under the name, as the program would have it: "Quest = Cutting Teeth", "Page = 2", "Dungeon = Westfall".
local function Setting(sd, title)
    if sd.textType == "item" then return (title:gsub("^Page ", "Page = ")) end
    if sd.textType == "lore" then return (title:gsub("%s+%-%s+", " = ", 1)) end
    return (sd.way and "Place = " or sd.textType == "gossip" and "Topic = " or "Quest = ") .. title
end

local function DB()
    return SpeakStone_ForeverMainDB or SpeakStone_MainDB or {}
end

-- How many letters a word has: in UTF-8 those after the first byte of one do not count.
local function Letters(word)
    return #word:gsub("[\128-\191]", "")
end

-- How many letters there are in each row of a text, broken at its words as the game does it, `cols` to a row.
local function Rows(text, cols)
    local rows = {}
    for paragraph in (text .. "\n"):gmatch("(.-)\n") do
        local n = 0
        for word in paragraph:gmatch("%S+") do
            local size = Letters(word)
            if n > 0 and n + 1 + size > cols then
                rows[#rows + 1], n = n, 0
            end
            n = n + (n > 0 and 1 or 0) + size
        end
        rows[#rows + 1] = n
    end
    return rows
end

-- Where the cursor is with so many letters typed of the rows from `first` to `last`: its row and the letters before it in
-- that row; nil once they are all there.
local function CursorAt(rows, first, last, typed)
    for row = first, last do
        local n = rows[row] or 0
        if typed < n then return row, typed end
        typed = typed - n
    end
    return nil
end

-- Letters a second for a page of so many, in a line so long: a greeting of two seconds is not over before it can be read.
local function Rate(letters, duration)
    return duration and math.max(RATE, letters / math.max(0.3, duration * SHARE)) or RATE
end
addon.BasicParts = { Setting = Setting, Rows = Rows, CursorAt = CursorAt, Rate = Rate }

local function Write(fs, face, size, colour)
    if addon.FontUsable(face) then
        fs:SetFont(face.path, size, "")
    else
        fs:SetFont((GameFontHighlight:GetFont()), size * 0.8, "")        -- until the game has been restarted
    end
    fs:SetShadowColor(0, 0, 0, 0)
    fs:SetTextColor(unpack(colour))
    fs:SetWordWrap(false)
    fs.ssRole = false
end

local function Plain(parent, layer, colour, sub)
    local t = parent:CreateTexture(nil, layer, nil, sub)
    t:SetColorTexture(colour[1], colour[2], colour[3], 1)
    return t
end

-- One of the signs in Icons.tga, from 0; flipped: facing the other way.
local function Sign(t, n, flipped)
    t:SetTexture(ART .. "Icons.tga")
    local a, b = n / 8, (n + 1) / 8
    if flipped then a, b = b, a end
    t:SetTexCoord(a, b, 0, 1)
end

-- --------------------------------------------------------------------------
-- The keys
-- --------------------------------------------------------------------------

local state                              -- "play", "pause" or nil: what the line on show is doing

local KEYS = {
    { label = "Replay", colour = CYAN, tip = "Hear the line again from the start.",
      press = function() addon.SpeechFrameControl("replay") end },
    { label = "Play", colour = CREAM, tip = "Carry on, or hear a line that is over once more.", on = "play",
      press = function()
          if state ~= "play" then addon.SpeechFrameControl(state == "pause" and "pause" or "replay") end
      end },
    { label = "Pause", colour = PINK, tip = "Hold the voice where it is.", on = "pause",
      press = function() if state == "play" then addon.SpeechFrameControl("pause") end end },
    { label = "Skip", colour = LILAC, tip = "On to the next line waiting, or stop if there is none.",
      press = function() addon.SpeechFrameControl(addon.speechQueue and #addon.speechQueue > 0 and "next" or "stop") end },
    { label = "Journal", colour = MINT, tip = "Every voiced quest, greeting, book and place.",
      press = function() if addon.OpenAudioLibrary then addon.OpenAudioLibrary() end end },
}

local function Key(foot, i, spec)
    local key = CreateFrame("Button", nil, foot)
    key.ring = Plain(key, "BACKGROUND", RED)
    key.ring:SetAllPoints()
    key.face = Plain(key, "BORDER", spec.colour)
    key.sign = key:CreateTexture(nil, "ARTWORK")
    Sign(key.sign, i - 1)
    key.sign:SetVertexColor(0, 0, 0, 1)
    key.text = key:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    key.text:SetPoint("BOTTOM", key, "BOTTOM", 0, 3)
    Write(key.text, NARROW, 11, BLACK)
    key.text:SetText(spec.label)
    function key:Light(on)
        if self.lit == on then return end
        self.lit = on
        local inset = on and 3 or 0
        self.ring:SetShown(on)
        self.face:ClearAllPoints()
        self.face:SetPoint("TOPLEFT", inset, -inset)
        self.face:SetPoint("BOTTOMRIGHT", -inset, inset)
    end
    key:Light(false)
    key:SetScript("OnEnter", function(self)
        self.face:SetColorTexture(1, 1, 1, 1)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine(spec.label, 1, 0.82, 0)
        GameTooltip:AddLine(spec.tip, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    key:SetScript("OnLeave", function(self)
        self.face:SetColorTexture(spec.colour[1], spec.colour[2], spec.colour[3], 1)
        GameTooltip:Hide()
    end)
    key:SetScript("OnClick", function()
        if not addon.SpeechFrameDocked() then spec.press() end      -- a picture of the bar has no keys
    end)
    return key
end

-- --------------------------------------------------------------------------
-- The screen
-- --------------------------------------------------------------------------

local function Build(page)
    local bar = page:GetParent()
    local art = CreateFrame("Frame", nil, page)
    art:SetAllPoints()
    -- A grey line round it, or a black screen is lost in a dark place.
    local rim = Plain(art, "BACKGROUND", { 0.6, 0.6, 0.6 }, -2)
    rim:SetPoint("TOPLEFT", -1, 1)
    rim:SetPoint("BOTTOMRIGHT", 1, -1)
    Plain(art, "BACKGROUND", BLACK, -1):SetAllPoints()

    -- On the bar, not the page, as on the Teletext look: what is written waits for an effect to open the page.
    local foot, veil = CreateFrame("Frame", nil, bar), CreateFrame("Frame", nil, bar)
    for _, f in ipairs({ foot, veil }) do f:SetAllPoints(bar) end
    local keys = {}
    for i, spec in ipairs(KEYS) do keys[i] = Key(foot, i, spec) end
    -- As tall as the bar has room for.
    local function LayKeys()
        local room = (foot:GetHeight() or 0) - 2 * KEY_X - (#keys - 1) * KEY_GAP
        local tall = math.max(24, math.min(KEY_MAX, room / #keys))
        for i, key in ipairs(keys) do
            key:SetSize(KEY_W, tall)
            key:ClearAllPoints()
            key:SetPoint("TOPLEFT", foot, "TOPLEFT", KEY_X, -KEY_X - (i - 1) * (tall + KEY_GAP))
            local sign = math.min(24, tall - 15)
            key.sign:SetSize(sign, sign)
            key.sign:ClearAllPoints()
            key.sign:SetPoint("TOP", key, "TOP", 0, -3)
        end
    end
    foot:SetScript("OnSizeChanged", LayKeys)

    local count = foot:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    Write(count, FACE, SIZE, WHITE)
    -- The arrows: the mouse wheel's own way of turning a page.
    local function Arrow(by)
        local arrow = CreateFrame("Button", nil, foot)
        arrow:SetSize(20, 44)
        local sign = arrow:CreateTexture(nil, "ARTWORK")
        sign:SetSize(26, 26)
        sign:SetPoint("CENTER")
        Sign(sign, 5, by < 0)
        local function Paint(c) return function() sign:SetVertexColor(c, c, c, 1) end end
        Paint(0.75)()
        arrow:SetScript("OnEnter", Paint(1))
        arrow:SetScript("OnLeave", Paint(0.75))
        arrow:SetScript("OnClick", function()
            local wheel = bar.scroll and bar.scroll:GetScript("OnMouseWheel")
            if wheel then wheel(bar.scroll, -by) end
        end)
        return arrow
    end
    local back, on = Arrow(-1), Arrow(1)

    -- The line from the speaker's time to the end.
    local function Dashes(colour)
        local t = foot:CreateTexture(nil, "ARTWORK")
        t:SetTexture(ART .. "Dashes.tga", "REPEAT", "REPEAT")
        t:SetVertexColor(colour[1], colour[2], colour[3], 1)
        t:SetHeight(5)
        return t
    end
    local done, rest = Dashes(GREEN), Dashes(GREY)
    local node = foot:CreateTexture(nil, "OVERLAY")
    node:SetTexture(ART .. "Node.tga")
    node:SetSize(12, 12)
    local gone = 0

    local rowCover, pageCover = Plain(veil, "OVERLAY", BLACK), Plain(veil, "OVERLAY", BLACK)
    local cursor = Plain(veil, "OVERLAY", WHITE, 1)

    local headHeight, line, perPage, pages, left, right = SUB, 22, 1, 1, LEFT, RIGHT
    local onPage, cell, size, seconds = 0, CELL, SIZE, nil
    local lengths, askedAt, wait, rate = {}, nil, 0, RATE

    local function Animated()
        return DB().speechAnimate ~= false
    end

    local function Count()
        count:SetText(pages > 1 and (onPage + 1) .. "/" .. pages or "")
        back:SetShown(onPage > 0)
        on:SetShown(onPage + 1 < pages)
    end

    local function PaintLine(elapsed)
        local progress = bar.progress
        local width, at = progress:GetWidth() or 0, progress:GetValue() or 0
        width = math.floor((width - DASH * 0.8) / DASH) * DASH + DASH * 0.8        -- up to the end of a dash
        if width <= 0 then return end
        at = math.max(0, math.min(1, at)) * width
        if state == "play" and Animated() then gone = (gone + elapsed * DASH * 1.5) % DASH end
        done:SetShown(at >= 1)
        done:ClearAllPoints()
        done:SetPoint("LEFT", progress, "LEFT", 0, 0)
        done:SetWidth(math.max(1, at))
        addon.RunDashes(done, at, gone)
        rest:SetShown(width - at >= 1)
        rest:ClearAllPoints()
        rest:SetPoint("LEFT", progress, "LEFT", at, 0)
        rest:SetWidth(math.max(1, width - at))
        addon.RunDashes(rest, width - at, -at)
        node:ClearAllPoints()
        node:SetPoint("CENTER", progress, "LEFT", at, 0)
    end

    local function PaintPage()
        local row, before
        local first = onPage * perPage + 1
        if askedAt then
            local since = (GetTime() - askedAt) * math.max(0.25, math.min(3, tonumber(DB().speechAnimSpeed) or 1))
            row, before = CursorAt(lengths, first, first + perPage - 1, math.floor(math.max(0, since - wait) * rate))
            if not row then askedAt = nil end
            cursor:SetShown(since > wait or since % 0.24 < 0.14)
        end
        if row == art.row and before == art.before then return end
        art.row, art.before = row, before
        -- Nothing typed yet: the words are hidden themselves, for while the bar fades in its covers are see-through too.
        local blank = row == first and before == 0
        bar.scrollChild:SetAlpha(blank and 0 or 1)
        rowCover:SetShown(row ~= nil and not blank)
        pageCover:SetShown(row ~= nil and not blank and row < first + perPage - 1)
        if not row then
            cursor:Hide()
            return
        end
        local x, y = left + before * cell - 1, -headHeight - (row - first) * line
        rowCover:ClearAllPoints()
        rowCover:SetPoint("TOPLEFT", bar, "TOPLEFT", x, y)
        rowCover:SetPoint("TOPRIGHT", bar, "TOPRIGHT", 2 - right, y)
        rowCover:SetHeight(line)
        pageCover:ClearAllPoints()
        pageCover:SetPoint("TOPLEFT", bar, "TOPLEFT", left - 2, y - line)
        pageCover:SetPoint("TOPRIGHT", bar, "TOPRIGHT", 2 - right, y - line)
        pageCover:SetHeight(math.max(1, (first + perPage - 1 - row) * line))
        cursor:SetSize(cell, 3)
        cursor:ClearAllPoints()
        cursor:SetPoint("TOPLEFT", bar, "TOPLEFT", x, y - size)
    end

    -- A page is to be typed: the first of a line, or (turned) another.
    local function Type(turned)
        askedAt = Animated() and GetTime() or nil
        wait = turned and 0 or WAIT
        local letters = 0
        for row = onPage * perPage + 1, (onPage + 1) * perPage do letters = letters + (lengths[row] or 0) end
        rate = Rate(letters, seconds)
        art.row, art.before = false, nil
        PaintPage()
    end

    local function Parts(shown)
        for _, f in ipairs({ foot, veil }) do f:SetShown(shown) end
    end

    art:SetScript("OnUpdate", function(_, elapsed)
        PaintPage()
        PaintLine(elapsed)
    end)
    art:SetScript("OnShow", function() Parts(true); Type(false) end)
    art:SetScript("OnHide", function()
        Parts(false)
        bar.scrollChild:SetAlpha(1)
    end)

    -- For the card on show (SpeechFrame.lua ShowLookArt).
    function art.Arrange(_, look)
        left, right = look.left, look.right
        count:ClearAllPoints()
        count:SetPoint("TOPRIGHT", bar, "TOPRIGHT", -right, -SUB - (look.drop or 0))
        Parts(true)
        LayKeys()
    end

    -- Over and under the bar's own words, each time it is put in its place (SpeechFrame.lua SCROLL.Layers).
    function art.Layers(_, level)
        foot:SetFrameLevel(level + 2)
        for _, key in ipairs(keys) do key:SetFrameLevel(level + 3) end
        back:SetFrameLevel(level + 3)
        on:SetFrameLevel(level + 3)
        veil:SetFrameLevel(level + 8)
    end
    art:Layers(bar:GetFrameLevel())

    -- A line has been laid out (as SpeechTeletext.lua has it).
    function art.Filled(_, sd, from, height, rows, total, letter)
        headHeight, line, perPage, pages = from, height, rows, math.max(1, math.ceil(total / rows))
        size = letter or SIZE
        cell, seconds = size * CELL / SIZE, tonumber(sd.duration)
        local cols = math.max(8, math.floor((bar:GetWidth() - left - right) / cell + 0.01))
        lengths = Rows((bar.plain or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""), cols)
        for i, arrow in ipairs({ back, on }) do
            arrow:ClearAllPoints()
            arrow:SetPoint("CENTER", bar, i == 1 and "TOPLEFT" or "TOPRIGHT", i == 1 and left - 13 or 12 - right, -from - rows * height / 2)
        end
        local new = art.line ~= sd
        if new then art.line, onPage = sd, 0 end
        Count()
        if new then Type(false) else art.row = false; PaintPage() end
    end

    -- Where the voice and the page are (SpeechFrame.lua Refresh).
    function art.Follow(_, _, now, _, paused)
        if now ~= onPage then
            onPage = now
            Count()
            Type(true)
        end
        state = paused and "pause" or art.line and art.line.isPlaying and "play" or nil
        for i, key in ipairs(keys) do key:Light(KEYS[i].on ~= nil and KEYS[i].on == state) end
    end
    return art
end

-- --------------------------------------------------------------------------
-- The look
-- --------------------------------------------------------------------------

local PLATE_W = 216                      -- as SpeechFrame.lua draws a story's framed picture

local look = {
    label = "BASIC", tooltip = "A home computer's screen: pastel keys down the side, words typed out, and a line of dashes that runs with the voice.",
    w = LEFT + 40 * CELL + RIGHT, left = LEFT, right = RIGHT, lines = 5, minH = 206,
    pages = true, lit = "|cffffff00", oneSize = true,
    subText = Setting,
    face = { size = 0, at = "TOPLEFT", x = 0, y = 0 },
    nameTop = NAME, nameLeft = LEFT, nameRight = RIGHT, subTop = SUB, clear = SUB,
    timeRow = TIMES, timeLeft = LEFT, timeRight = RIGHT, timeGap = 48, textBottom = FOOT,
    nameSize = 20, subSize = SIZE, subFont = "text", timeSize = 16, textUp = SIZE - 15, barHeight = 8,
    art = { build = Build },
    fonts = { title = FACE, text = FACE, italic = FACE },
    dark = true, edge = { 0.75, 0.75, 0.75 },
    ink = {
        text = CYAN, title = WHITE, sub = LILAC, narr = PINK, quiet = WHITE,
        live = CLEAR, ring = CLEAR, halo = CLEAR, track = CLEAR,
    },
    unread = "|cff8c8c8c", narrUnread = "|cff8c8c8c",
}
do
    -- A story's picture beside the text, or across it under the name.
    local plate = { w = 752, right = RIGHT + PLATE_W + 16, medal = true, plate = { right = RIGHT, top = 14, bottom = FOOT + 4 } }
    look.stories = { plain = {}, ring = {}, plate = plate, boss = plate,
        wide = { banner = { x = LEFT, right = RIGHT, y = 36, h = 150 }, drop = 158, nameStays = true } }
end
addon.SpeechLooks.basic = look
addon.SpeechLookOrder[#addon.SpeechLookOrder + 1] = "basic"
addon.SpeechLookCards(look)
