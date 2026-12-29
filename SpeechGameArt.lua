local addonName, addon = ...

-- The speech bar's looks made of the game's own art (owner, 2026-12-29, after calling the drawn mock-ups a child's game:
-- "use WoW's own art"): the pieces Blizzard builds its windows, warboards and story choices from. Nothing is shipped for
-- them. They are looks like the ones in SpeechLooks.lua, with the name and the quest in a title bar and a gold or silver
-- ring round the speaker, and each has its own cards (owner: "do lore, gossip, directions and delves in this same
-- style"), so one pick looks the same wherever a line comes from:
--
--   plain, ring, wide, plate   a lore story, as SpeechFrame.lua's LoreMode sorts them
--   way                        a guard's directions: an arrow to the place marked on the map (SpeechCards.lua)
--   face = false               nobody to show in the ring: the frame without it
--   deep = true                heard in a delve: the game's dark delve paper with light words
--
-- Every piece is named by its atlas and was checked in both games' own tables (retail 12.1.7, Forever 1.60.1). A client
-- without one draws nothing for it, over a plain page.

local BANNER_H, PLATE_W = 170, 216        -- a story's big picture and framed one, as SpeechFrame.lua draws them
local FACE_X, FACE_Y, FACE_HOLE = 25, -22, 53   -- the ring's middle from the bar's top left, and the picture's width in it

local function Atlas(name)
    return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name) or nil
end

-- A part of an atlas picture w by h, from x0, y0 to x1, y1 in its own pixels, mirrored where asked. The size is given,
-- not asked for: the client answers half of it for art drawn at double size. Such art is listed as "..." in the
-- game's files, but the client only answers to the name without that ending (owner's screenshots, 2026-12-29: the
-- quest window and dark metal had no frame).
local function Part(t, info, w, h, x0, x1, y0, y1, mirrored, upturned)
    local u, v = (info.rightTexCoord - info.leftTexCoord) / w, (info.bottomTexCoord - info.topTexCoord) / h
    local l, r = info.leftTexCoord + x0 * u, info.leftTexCoord + x1 * u
    local a, b = info.topTexCoord + y0 * v, info.topTexCoord + y1 * v
    if mirrored then l, r = r, l end
    if upturned then a, b = b, a end
    t:SetTexCoord(l, r, a, b)
end

local function Picture(parent, layer, sub, info)
    local t = parent:CreateTexture(nil, layer, nil, sub)
    t:SetTexture(info.file or info.filename)
    return t
end

-- --------------------------------------------------------------------------
-- The page behind the words
-- --------------------------------------------------------------------------

-- crop: as much of the picture's height as the bar is tall, so it is never squashed (mid: from its middle, not its top).
local function CropPage(art, spec, info)
    local t = Picture(art, "BACKGROUND", 0, info)
    local rim = spec.rim or 0
    return { t }, function(width, height)
        local wide, tall = spec.w - 2 * rim, spec.h - 2 * rim
        local shown = math.min(height * wide / width, tall)
        local from = rim + (spec.mid and (tall - shown) / 2 or 0)
        Part(t, info, spec.w, spec.h, rim, spec.w - rim, from, from + shown)
    end
end

-- slice: its torn or burnt rim kept in shape, the middle stretched.
local function SlicePage(art, spec, info)
    local list, rim, k = {}, spec.rim, spec.scale or 0.5
    local xs, ys = { 0, rim, spec.w - rim, spec.w }, { 0, rim, spec.h - rim, spec.h }
    for row = 1, 3 do
        for col = 1, 3 do
            local t = Picture(art, "BACKGROUND", 0, info)
            Part(t, info, spec.w, spec.h, xs[col], xs[col + 1], ys[row], ys[row + 1])
            list[#list + 1] = t
        end
    end
    return list, function(width, height, x, y)
        local side = math.min(rim * k, height / 2)
        local lefts, tops = { 0, side, width - side, width }, { 0, side, height - side, height }
        for i, t in ipairs(list) do
            local row, col = math.floor((i - 1) / 3) + 1, (i - 1) % 3 + 1
            t:ClearAllPoints()
            t:SetPoint("TOPLEFT", art, "TOPLEFT", x + lefts[col], y - tops[row])
            t:SetSize(math.max(0.01, lefts[col + 1] - lefts[col]), math.max(0.01, tops[row + 1] - tops[row]))
        end
    end, true
end

-- tile: a whole file repeated.
local function TilePage(art, spec)
    local t = art:CreateTexture(nil, "BACKGROUND")
    t:SetTexture(spec.tile, "REPEAT", "REPEAT")
    if spec.tint then t:SetVertexColor(unpack(spec.tint)) end
    return { t }, function(width, height)
        t:SetTexCoord(0, width / spec.size, 0, height / spec.size)
    end
end

-- One page inside the frame's inset { left, top, right, bottom }: its textures and what lays them out for a size.
local function Page(art, spec, inset)
    local info = not spec.tile and Atlas(spec.crop or spec.slice)
    local list, lay, own
    if spec.tile then
        list, lay = TilePage(art, spec)
    elseif not info then
        local t = art:CreateTexture(nil, "BACKGROUND")
        t:SetColorTexture(unpack(spec.plain))
        list, lay = { t }, function() end
    elseif spec.crop then
        list, lay = CropPage(art, spec, info)
    else
        list, lay, own = SlicePage(art, spec, info)
    end
    if not own then
        list[1]:SetPoint("TOPLEFT", inset[1], -inset[2])
        list[1]:SetPoint("BOTTOMRIGHT", -inset[3], inset[4])
    end
    return {
        Show = function(_, shown) for _, t in ipairs(list) do t:SetShown(shown) end end,
        Lay = function(_, width, height)
            local w, h = width - inset[1] - inset[3], height - inset[2] - inset[4]
            if w > 0 and h > 0 then lay(w, h, inset[1], -inset[2]) end
        end,
    }
end

-- --------------------------------------------------------------------------
-- The border
-- --------------------------------------------------------------------------

local SIDES = {
    { "TOPLEFT", false, false }, { "TOPRIGHT", true, false }, { "BOTTOMLEFT", false, true }, { "BOTTOMRIGHT", true, true },
}

-- Four corners and the strips between them, in the box `out` { left, top, right, bottom } past the bar's edges.
--   set.corner   one corner picture, turned for the other three, or four (TOPLEFT = ...); set.size its size
--   set.edge     the strips' pictures: top, bottom, left, right, each `thick` across
--   set.whole    or: one picture of the whole border, cut `cut` in from its edges
-- On a low bar the corners are cut short where they meet, not squashed or laid over each other.
local function Border(art, set)
    local k, out, corners, strips = set.scale, set.out, {}, {}
    local whole = set.whole and Atlas(set.whole)
    for _, side in ipairs(SIDES) do
        local at, right, low = side[1], side[2], side[3]
        local name = set.corner
        local own = type(name) == "table"
        if own then name = name[at] end
        local info = whole or name and Atlas(name)
        if info then
            local t = Picture(art, "BORDER", 1, info)
            t:SetPoint(at, (right and out[3] or -out[1]), (low and -out[4] or out[2]))
            corners[#corners + 1] = { t = t, info = info, at = at, right = right, low = low, own = own }
        end
    end
    local size = set.cut or set.size
    local cornerAt = {}
    for _, c in ipairs(corners) do cornerAt[c.at] = c.t end
    local function Strip(name, from, fromPoint, to, toPoint, across)
        if not (cornerAt[from] and cornerAt[to]) then return nil end
        local info = whole or Atlas(name)
        if not info then return nil end
        local t = Picture(art, "BORDER", 0, info)
        if not whole then
            t:SetHorizTile(across and info.tilesHorizontally or false)
            t:SetVertTile(not across and info.tilesVertically or false)
            t:SetAtlas(name)
        end
        t:SetPoint(from, cornerAt[from], fromPoint)
        t:SetPoint(to, cornerAt[to], toPoint)
        strips[#strips + 1] = { t = t, across = across }
        return t, info
    end
    local edge, thick = set.edge or {}, set.thick or set.cut
    local top, topInfo = Strip(edge.top, "TOPLEFT", "TOPRIGHT", "TOPRIGHT", "TOPLEFT", true)
    local bottom, bottomInfo = Strip(edge.bottom, "BOTTOMLEFT", "BOTTOMRIGHT", "BOTTOMRIGHT", "BOTTOMLEFT", true)
    local left, leftInfo = Strip(edge.left, "TOPLEFT", "BOTTOMLEFT", "BOTTOMLEFT", "TOPLEFT", false)
    local right, rightInfo = Strip(edge.right, "TOPRIGHT", "BOTTOMRIGHT", "BOTTOMRIGHT", "TOPRIGHT", false)
    if whole then
        local w, h, c = set.w, set.h, set.cut
        if top then Part(top, topInfo, w, h, c, w - c, 0, c) end
        if bottom then Part(bottom, bottomInfo, w, h, c, w - c, h - c, h) end
        if left then Part(left, leftInfo, w, h, 0, c, c, h - c) end
        if right then Part(right, rightInfo, w, h, w - c, w, c, h - c) end
    end
    for _, s in ipairs(strips) do
        if s.across then s.t:SetHeight(thick * k) else s.t:SetWidth(thick * k) end
    end
    return function(_, height)
        local box = height + out[2] + out[4]
        local tall = math.min(size * k, box / 2)
        local px = tall / k
        for _, c in ipairs(corners) do
            c.t:SetSize(size * k, tall)
            if whole then
                local x, y = c.right and set.w - size or 0, c.low and set.h - px or 0
                Part(c.t, c.info, set.w, set.h, x, x + size, y, y + px)
            elseif c.own then
                Part(c.t, c.info, size, size, 0, size, c.low and size - px or 0, c.low and size or px)
            else
                Part(c.t, c.info, size, size, 0, size, 0, px, c.right, c.low)
            end
        end
        for _, s in ipairs(strips) do
            if not s.across then s.t:SetShown(box > 2 * tall + 0.5) end
        end
    end
end

-- --------------------------------------------------------------------------
-- The title plate and the ring
-- --------------------------------------------------------------------------

-- A plate in three parts, its middle stretched; the ends lie over the middle, as some of them fade into it.
local function Plate(art, plate)
    local names = plate.art
    local a, m, b = Atlas(names[1]), Atlas(names[2]), Atlas(names[3])
    if not (a and m and b) then return end
    local k = plate.scale
    local left, middle, right = Picture(art, "ARTWORK", 1, a), Picture(art, "ARTWORK", 0, m), Picture(art, "ARTWORK", 1, b)
    Part(left, a, plate.w, plate.h, 0, plate.w, 0, plate.h)
    Part(middle, m, 128, plate.h, 0, 128, 0, plate.h)
    Part(right, b, plate.w, plate.h, 0, plate.w, 0, plate.h)
    left:SetSize(plate.w * k, plate.h * k)
    right:SetSize(plate.w * k, plate.h * k)
    middle:SetHeight(plate.h * k)
    local under = 60 * k
    middle:SetPoint("LEFT", left, "RIGHT", -under, 0)
    middle:SetPoint("RIGHT", right, "LEFT", under, 0)
    right:SetPoint("RIGHT", art, "TOPRIGHT", -plate.right, -plate.y)
    return left
end

-- A ring round a picture `hole` across: the art's own hole is spec.hole of its width.
local RINGS = {
    gold = { "communities-ring-gold", w = 95, h = 96, hole = 73 },
    brass = { "adventureguide-ring", w = 94, h = 95, hole = 57 },
    silver = { "covenantchoice-celebration-content-ring", w = 128, h = 128, hole = 91, y = -3 },
    bronze = { "majorfaction-celebration-thewarwithin-content-ring", w = 128, h = 128, hole = 91, y = -3 },
}

function addon.SpeechRing(parent, name, hole, layer)
    local spec = RINGS[name] or RINGS.gold
    local info = Atlas(spec[1])
    local t = parent:CreateTexture(nil, layer or "OVERLAY")
    local k = hole / spec.hole
    t:SetSize(spec.w * k, spec.h * k)
    if info then
        t:SetTexture(info.file or info.filename)
        Part(t, info, spec.w, spec.h, 0, spec.w, 0, spec.h)
    end
    t.lift = (spec.y or 0) * k      -- its hole's middle is this far off its own
    return t
end

-- --------------------------------------------------------------------------
-- The whole frame
-- --------------------------------------------------------------------------

-- The delve paper: a wide one with the door drawn on it for a low bar, the tall one for a story.
local DEEP_WIDE = { crop = "delves-scenario-frame", w = 513, h = 168, rim = 24, mid = true, plain = { 0.16, 0.11, 0.06, 1 } }
local DEEP_TALL = { crop = "delves-companion-background", w = 336, h = 460, rim = 26, mid = true, plain = { 0.16, 0.11, 0.06, 1 } }

local function BuildSet(set)
    return function(frame)
        if type(set) == "function" then set = set() end
        local art = CreateFrame("Frame", nil, frame)
        art:SetAllPoints()
        art:SetFrameLevel(frame:GetFrameLevel() - 1)       -- under the bar's own words
        local pages = { set.page and Page(art, set.page, set.inset), Page(art, DEEP_WIDE, set.inset),
            Page(art, DEEP_TALL, set.inset) }
        local border = Border(art, set)
        local plate = set.plate and Plate(art, set.plate)
        local ring
        if set.ring then
            ring = addon.SpeechRing(art, set.ring, FACE_HOLE)
            ring:SetPoint("CENTER", art, "TOPLEFT", FACE_X, FACE_Y + ring.lift)
        end
        local deep, laidW, laidH = false, nil, nil
        local function Lay()
            local width, height = art:GetWidth() or 0, art:GetHeight() or 0
            if width <= 0 or height <= 0 then return end
            local tall = height / width > 0.34
            pages[1]:Show(not deep)
            pages[2]:Show(deep and not tall)
            pages[3]:Show(deep and tall)
            if width == laidW and height == laidH then return end
            laidW, laidH = width, height
            for _, page in ipairs(pages) do page:Lay(width, height) end
            border(width, height)
        end
        art:SetScript("OnSizeChanged", Lay)
        -- For the card on show (SpeechFrame.lua ShowLookArt).
        function art.Arrange(_, look)
            deep = look.deep == true
            local face = look.face.size > 0
            if ring then ring:SetShown(face) end
            if set.Face then set.Face(art, face) end
            if plate then
                plate:ClearAllPoints()
                plate:SetPoint("LEFT", art, "TOPLEFT", face and set.plate.left or set.plate.right, -set.plate.y)
            end
            Lay()
        end
        return art
    end
end

-- --------------------------------------------------------------------------
-- The frames
-- --------------------------------------------------------------------------

-- A frame's strips: its corner and strip pictures share one size and one naming. (The game still lists older names for
-- the warboards', "UI-Frame-Horde-Corner" and "-TileTop", but has no picture under them.)
local function Strips(name)
    return { top = "_" .. name .. "-EdgeTop", bottom = "_" .. name .. "-EdgeBottom",
        left = "!" .. name .. "-EdgeLeft", right = "!" .. name .. "-EdgeRight" }
end

local function Corners(name)
    local list = {}
    for _, side in ipairs(SIDES) do
        list[side[1]] = name .. "-Corner" .. (side[3] and "Bottom" or "Top") .. (side[2] and "Right" or "Left")
    end
    return list
end

local function TitlePlate(name, right)
    return { art = { name .. "-TitleLeft", "_" .. name .. "-TitleMiddle", name .. "-TitleRight" }, w = 202, h = 85,
        scale = 0.4, left = 38, right = right or 16, y = 12 }
end

local PARCHMENT = { 0.84, 0.75, 0.57, 1 }
local function Paper(name)
    return { slice = name .. "-CardParchmentWider", w = 515, h = 438, rim = 60, plain = PARCHMENT }
end

local function Warboard(name, ring)
    local ui = "UI-Frame-" .. name
    return { scale = 0.5, out = { 3, 1, 3, 3 }, inset = { 7, 9, 7, 7 }, corner = name .. "-NineSlice-Corner", size = 166,
        edge = Strips(name .. "-NineSlice"), thick = 30, page = Paper(ui), plate = TitlePlate(ui), ring = ring }
end

local WOOD = Warboard("Neutral", "brass")

-- The player's own side; the wooden frame for a pandaren who has not picked one yet.
local function FactionSet()
    local side = UnitFactionGroup and UnitFactionGroup("player")
    if side == "Horde" then return Warboard("Horde", "brass") end
    if side == "Alliance" then return Warboard("Alliance", "gold") end
    return WOOD
end

local ISLES = { scale = 0.5, out = { 3, 1, 3, 3 }, inset = { 7, 9, 7, 7 }, corner = Corners("Dragonflight-NineSlice"),
    size = 166, edge = Strips("Dragonflight-NineSlice"), thick = 30,
    page = Paper("UI-Frame-Dragonflight"), plate = TitlePlate("UI-Frame-Dragonflight"), ring = "silver" }

local GROVE = { scale = 0.5, out = { 3, 1, 3, 3 }, inset = { 7, 9, 7, 7 }, corner = Corners("NightFae-NineSlice"),
    size = 166, edge = Strips("NightFae-NineSlice"), thick = 30,
    page = { crop = "UI-Frame-NightFae-BackgroundTile", w = 256, h = 256, mid = true, plain = { 0.09, 0.1, 0.18, 1 } },
    plate = TitlePlate("UI-Frame-NightFae", 40), ring = "silver" }

local MIDNIGHT = { scale = 0.5, out = { 3, 1, 3, 3 }, inset = { 4, 6, 4, 4 }, whole = "UI-Frame-Midnight-Border",
    w = 582, h = 580, cut = 100, page = { slice = "UI-Frame-Midnight-CardParchmentWider", w = 515, h = 438, rim = 40,
        plain = { 0.08, 0.08, 0.17, 1 } }, plate = TitlePlate("UI-Frame-Midnight", 10), ring = "silver" }

local EARTHEN = { scale = 0.5, out = { 3, 1, 3, 3 }, inset = { 4, 6, 4, 4 }, whole = "UI-Frame-TheWarWithin-Border-Small",
    w = 352, h = 352, cut = 110, page = { slice = "UI-Frame-TheWarWithin-CardParchmentWider", w = 515, h = 438, rim = 40,
        plain = { 0.2, 0.12, 0.05, 1 } }, plate = TitlePlate("UI-Frame-TheWarWithin", 12), ring = "bronze" }

local DIAMOND = "UI-Frame-DiamondMetal"
local METAL_DARK = { scale = 0.5, out = { 13, 9, 13, 13 }, inset = { 3, 5, 3, 3 }, corner = Corners(DIAMOND),
    size = 128, edge = Strips(DIAMOND), thick = 128,
    page = { tile = "Interface\\FrameGeneral\\UI-Background-Rock", size = 512, tint = { 0.75, 0.75, 0.75 } },
    plate = { art = { DIAMOND .. "-Header-CornerLeft", "_" .. DIAMOND .. "-Header-Tile",
        DIAMOND .. "-Header-CornerRight" }, w = 128, h = 156, scale = 0.27, left = 38, right = 40, y = 12 },
    ring = "silver" }

-- The quest window: the metal frame with its own gold ring, the title on its bar, the offsets the game's own. Without a
-- speaker, the same frame's plain corner.
local METAL = "UI-Frame-Metal-"
local QUEST = { inset = { 1, 20, 2, 3 }, page = { crop = "QuestBG-Parchment", w = 299, h = 407, rim = 16, plain = PARCHMENT } }
local QUEST_CORNERS = {
    { "TOPLEFT", METAL .. "CornerTopLeft", -13, 16, 75 },
    { "TOPRIGHT", METAL .. "CornerTopRight", 4, 16, 75 },
    { "BOTTOMLEFT", METAL .. "CornerBottomLeft", -13, -3, 32 },
    { "BOTTOMRIGHT", METAL .. "CornerBottomRight", 4, -3, 32 },
}
-- atlas, corner it starts at and the point of it, corner it ends at and the point of it.
local QUEST_EDGES = {
    { "_" .. METAL .. "EdgeTop", "TOPLEFT", "TOPRIGHT", "TOPRIGHT", "TOPLEFT", h = 75 },
    { "_" .. METAL .. "EdgeBottom", "BOTTOMLEFT", "BOTTOMRIGHT", "BOTTOMRIGHT", "BOTTOMLEFT", h = 32 },
    { "!" .. METAL .. "EdgeLeft", "TOPLEFT", "BOTTOMLEFT", "BOTTOMLEFT", "TOPLEFT", w = 75 },
    { "!" .. METAL .. "EdgeRight", "TOPRIGHT", "BOTTOMRIGHT", "BOTTOMRIGHT", "TOPRIGHT", w = 75 },
}

-- WoW Forever draws the same frame in larger pieces, and its bottom bar sits higher up in its picture: this much more has
-- to go under the window's edge. Told from the pictures, not from the game: there, the bottom corner is the taller one.
local LOW_METAL = 3
local function LowMetal()
    local top, bottom = Atlas(METAL .. "CornerTopLeft"), Atlas(METAL .. "CornerBottomLeft")
    return top and bottom and (bottom.height or 0) > (top.height or 0) and LOW_METAL or 0
end

-- A corner at the size the game gives it, as its own windows do; at another game's size the title bar moves up and the
-- corners no longer meet the sides (owner, Forever, 2026-12-29). No taller than `tall`, so that the two on one side do not
-- lie over each other on a low bar: what is cut away is plain side.
-- Cut from the file, as every other cut piece here: on a texture that holds an atlas the client counts the cut inside that
-- piece, and drew a corner of the corner, five times too large (owner's screenshot, 2026-12-29).
local gauge
local function MetalCorner(t, name, tall, low)
    local info = Atlas(name)
    if not info then return end
    if not gauge then
        gauge = CreateFrame("Frame")
        gauge:Hide()
        gauge = gauge:CreateTexture()
    end
    gauge:SetAtlas(name, true)
    local wide, own = gauge:GetWidth(), gauge:GetHeight()
    if own > tall + 0.5 then
        t:SetTexture(info.file or info.filename)
        Part(t, info, 1, own, 0, 1, low and own - tall or 0, low and own or tall)
        t:SetSize(wide, tall)
    else
        t:SetAtlas(name, true)
    end
end

local function Metal(art)
    local corner, low = {}, LowMetal()
    for _, c in ipairs(QUEST_CORNERS) do
        local t = art:CreateTexture(nil, "BORDER", nil, 1)
        t:SetSize(c[5], c[5])
        local under = c[1]:find("BOTTOM") ~= nil
        MetalCorner(t, c[2], c[5], under)
        t:SetPoint(c[1], c[3], c[4] - (under and low or 0))
        corner[c[1]] = t
    end
    for _, e in ipairs(QUEST_EDGES) do
        local t, edge = art:CreateTexture(nil, "BORDER"), Atlas(e[1])
        if edge then
            t:SetHorizTile(edge.tilesHorizontally or false)
            t:SetVertTile(edge.tilesVertically or false)
            t:SetAtlas(e[1], true)
        elseif e.h then
            t:SetHeight(e.h)
        else
            t:SetWidth(e.w)
        end
        t:SetPoint(e[2], corner[e[2]], e[3])
        t:SetPoint(e[4], corner[e[4]], e[5])
    end
    return corner
end

local function BuildWindow(frame)
    local corner
    local set = { inset = QUEST.inset, page = QUEST.page, scale = 1, out = { 0, 0, 0, 0 }, size = 1 }
    function set.Face(_, face)
        local name = face and "UI-Frame-PortraitMetal-CornerTopLeft" or METAL .. "CornerTopLeft"
        MetalCorner(corner.TOPLEFT, name, QUEST_CORNERS[1][5])
    end
    local art = BuildSet(set)(frame)
    corner = Metal(art)
    return art
end

-- A frame round one of SpeakStone's own windows (MenuThemes.lua): the metal window's, half as big again so its title bar
-- is as tall as theirs, or the border of one of the sets above, further out than on the bar. Returns what lays it out.
local WINDOW_METAL = 1.5
function addon.GameFrame(art, name)
    local box = CreateFrame("Frame", nil, art)
    box:SetFrameLevel(art:GetFrameLevel())
    box:SetAllPoints()
    if name == "metal" then
        box:SetScale(WINDOW_METAL)
        Metal(box)
        return function() end
    end
    local sets = { steel = METAL_DARK, neutral = WOOD, dragon = ISLES, fae = GROVE, midnight = MIDNIGHT, earthen = EARTHEN,
        horde = Warboard("Horde"), alliance = Warboard("Alliance") }
    local set = setmetatable({}, { __index = sets[name] })
    local out = name == "steel" and 18 or set.whole and 11 or type(set.corner) == "table" and 13 or 9
    set.out = { out, out - 1, out, out }
    return Border(box, set)
end

-- --------------------------------------------------------------------------
-- The looks
-- --------------------------------------------------------------------------

local CLEAR = { 0, 0, 0, 0 }
local GOLD, WHITE = { 1, 0.82, 0 }, { 1, 1, 1 }

-- Dark words on paper; light words on stone, wood or night.
local ON_PAPER = {
    ink = {
        text = { 0.18, 0.12, 0.06 }, title = GOLD, sub = WHITE, narr = { 0.55, 0.2, 0.1 }, quiet = { 0.36, 0.25, 0.12 },
        live = { 0.62, 0.36, 0.06 }, ring = CLEAR, halo = CLEAR, track = { 0.36, 0.25, 0.12, 0.3 },
    },
    unread = "|cff775731", narrUnread = "|cff96532f",
}
local ON_DARK = {
    ink = {
        text = { 1, 0.96, 0.88 }, title = GOLD, sub = WHITE, narr = { 1, 0.8, 0.55 }, quiet = { 0.8, 0.74, 0.64 },
        live = { 1, 0.75, 0.25 }, ring = CLEAR, halo = CLEAR, track = { 1, 1, 1, 0.16 },
    },
    unread = "|cffa09684", narrUnread = "|cffa8875f",
}
local ON_NIGHT = {
    ink = {
        text = { 0.95, 0.96, 1 }, title = GOLD, sub = WHITE, narr = { 0.72, 0.86, 1 }, quiet = { 0.7, 0.74, 0.88 },
        live = { 0.62, 0.74, 1 }, ring = CLEAR, halo = CLEAR, track = { 1, 1, 1, 0.16 },
    },
    unread = "|cff8f95ad", narrUnread = "|cff7f94b4",
}

-- What all eight share: where the words, the times and the title go. `more` is what a look does its own way.
local function GameLook(label, tooltip, build, on, more)
    local look = {
        label = label, tooltip = tooltip, cards = true, w = 540, left = 68, right = 26,
        -- The picture fills the ring's hole; the bar's own ring is clear.
        face = { size = 60, at = "TOPLEFT", x = -5, y = 8 },
        titleBar = 12, nameLeft = 84, nameRight = 44, bareLeft = 44, clear = 37,
        timeRow = 23, timeLeft = 68, timeRight = 26, timeGap = 36, textBottom = 36,
        nameSize = 13, subSize = 13, timeSize = 11, textUp = 0, headShadow = true,
        art = { build = build }, fonts = {},          -- the game's own
        banner = { x = 7, y = 13 }, ringArt = "gold", dark = on ~= ON_PAPER,
        ink = on.ink, unread = on.unread, narrUnread = on.narrUnread,
    }
    for key, value in pairs(more or {}) do look[key] = value end
    return look
end

-- Paper with a burnt rim: the words keep further from it.
local function Torn(more)
    more.w, more.right, more.timeRight, more.clear, more.textBottom, more.timeRow = 556, 40, 38, 39, 39, 26
    return more
end

local LOOKS = {
    window = GameLook("Quest window", "The game's metal window, gold portrait ring and quest parchment.", BuildWindow, ON_PAPER,
        { nameLeft = 60, nameRight = 10, bareLeft = 10, clear = 32, timeRow = 22, textBottom = 35, banner = { x = 2, y = 21 } }),
    wood = GameLook("Wood board", "A notice board: wooden frame, brass title and burnt parchment.", BuildSet(WOOD), ON_PAPER,
        Torn({ ringArt = "brass" })),
    faction = GameLook("My faction", "Your side's warboard: Alliance gold and blue, or Horde iron and red.",
        BuildSet(FactionSet), ON_PAPER, Torn({})),
    metal = GameLook("Dark metal", "Dark stone in the riveted steel of the game's own dialogs.", BuildSet(METAL_DARK), ON_DARK,
        { ringArt = "silver", banner = { x = 3, y = 8 } }),
    isles = GameLook("Dragon Isles", "Carved silver dragons round old parchment.", BuildSet(ISLES), ON_PAPER,
        Torn({ ringArt = "silver" })),
    grove = GameLook("Fae grove", "Night fae branches and blue leaves over midnight wood.", BuildSet(GROVE), ON_NIGHT,
        { ringArt = "silver", nameRight = 66, bareLeft = 66, right = 36, timeRight = 36 }),
    midnight = GameLook("Midnight", "The violet frame of Midnight's own story windows.", BuildSet(MIDNIGHT), ON_NIGHT,
        { ringArt = "silver", right = 36, timeRight = 36, banner = { x = 4, y = 8 } }),
    earthen = GameLook("Earthen", "Khaz Algar's bronze and amber.", BuildSet(EARTHEN), ON_DARK,
        { ringArt = "bronze", banner = { x = 4, y = 8 } }),
}

for _, key in ipairs({ "window", "wood", "faction", "metal", "isles", "grove", "midnight", "earthen" }) do
    addon.SpeechLooks[key] = LOOKS[key]
    addon.SpeechLookOrder[#addon.SpeechLookOrder + 1] = key
end

-- --------------------------------------------------------------------------
-- The cards
-- --------------------------------------------------------------------------

-- The look a line gets: the look itself, or its card, made once from the look and what the card changes.
function addon.SpeechLookCard(look, kind, face, deep)
    if look.stories then return addon.SpeechStoryCard(look, kind, face) end      -- a drawn one (SpeechLooks.lua)
    if not kind and face and not deep then return look end
    look.made = look.made or {}
    local key = (kind or "bar") .. (face and "+face" or "") .. (deep and "+deep" or "")
    local card = look.made[key]
    if card then return card end
    card = { kind = kind, deep = deep or nil }
    if not face then
        card.face = { size = 0, at = "TOPLEFT", x = 0, y = 0 }
        card.left, card.timeLeft = look.timeRight, look.timeRight
        card.nameLeft, card.nameRight = look.bareLeft, look.bareLeft
    end
    if kind == "plain" then
        card.w = 500
    elseif kind == "ring" then
        card.w = 580
    elseif kind == "wide" then
        card.w = 580
        card.clear = look.banner.y + BANNER_H + 12
    elseif kind == "plate" then
        -- The framed picture stands on the right, clear of the ring.
        card.w = 700
        card.plate = { right = look.timeRight, top = look.clear + 3, bottom = look.textBottom + 4 }
        card.right = card.plate.right + PLATE_W + 18
    elseif kind == "way" then
        card.compass = { x = look.timeRight + 34, y = look.clear + 32 }
        card.right = card.compass.x + 48
        card.minH = look.clear + 80 + look.textBottom
    end
    if deep then
        card.dark = true
        card.ink, card.unread, card.narrUnread = ON_DARK.ink, ON_DARK.unread, ON_DARK.narrUnread
    end
    look.made[key] = setmetatable(card, { __index = look })
    return look.made[key]
end
