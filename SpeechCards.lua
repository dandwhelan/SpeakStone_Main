local addonName, addon = ...

-- What the looks made of the game's own art need besides their pictures (owner, 2026-12-29: "do lore, gossip,
-- directions and delves in this same style"): which card a line gets, the arrow to the place a guard sends you to, and
-- samples of every card, so they can all be seen without hunting for a guard or a delve.
--
-- Directions: a guard's answer comes with a flag on the map (DYNAMIC_GOSSIP_POI_UPDATED). The game says which place and
-- where, not which answer it belongs to, so a gossip line made within MARK_WINDOW of the flag is taken to be that answer.

local MARK_WINDOW = 2
local ARRIVED = 12                     -- yards: near enough to stop pointing
addon.SPEECH_WAY_LINGER = 90           -- how long directions stay up after the voice, unless the player gets there first
local DELVE = 208                      -- a delve's difficulty

local function Plain(value, kind)
    if value == nil or addon.IsSecret and addon.IsSecret(value) then return nil end
    return type(value) == kind and value or nil
end

-- --------------------------------------------------------------------------
-- Where the player and the flag are
-- --------------------------------------------------------------------------

-- A map position in the world: its continent and how far north and west, in yards.
local function World(map, position)
    local continent, at = C_Map.GetWorldPosFromMapPos(map, position)
    local north, west = at and Plain(at.x, "number"), at and Plain(at.y, "number")
    if not (Plain(continent, "number") and north and west) then return nil end
    return continent, north, west
end

local function Player()
    local map = Plain(C_Map.GetBestMapForUnit("player"), "number")
    local position = map and C_Map.GetPlayerMapPosition(map, "player")
    if not position then return nil end
    return World(map, position)
end

local mark      -- the last flag: { at = GetTime(), name, continent, north, west }

local function ReadMark()
    local map = Plain(C_Map.GetBestMapForUnit("player"), "number")
    -- The flag can be on the city's map or the zone's round it.
    for _ = 1, 4 do
        if not map or map == 0 then return nil end
        local id = Plain(C_GossipInfo.GetPoiForUiMapID(map), "number")
        local info = id and C_GossipInfo.GetPoiInfo(map, id)
        if info and info.position then
            local continent, north, west = World(map, info.position)
            if continent then
                return { at = GetTime(), name = Plain(info.name, "string"), continent = continent, north = north, west = west }
            end
        end
        local up = C_Map.GetMapInfo(map)
        map = up and Plain(up.parentMapID, "number")
    end
    return nil
end

local watcher = CreateFrame("Frame")
-- Registered by hand: a client without the event raises an error for its name.
local watching = C_GossipInfo and C_GossipInfo.GetPoiForUiMapID and C_Map and C_Map.GetWorldPosFromMapPos
    and pcall(watcher.RegisterEvent, watcher, "DYNAMIC_GOSSIP_POI_UPDATED")
if watching then
    watcher:SetScript("OnEvent", function()
        local ok, found = pcall(ReadMark)
        if ok and found then
            mark = found
            if addon.SpeechCardChanged then addon.SpeechCardChanged() end
        end
    end)
end

-- The place a gossip line sends the player to, kept on the line once known; nil for any other line.
local function Way(sd)
    if sd.way == nil and mark and sd.textType == "gossip" and sd.madeAt and math.abs(sd.madeAt - mark.at) <= MARK_WINDOW then
        sd.way = mark
    end
    return sd.way
end

-- --------------------------------------------------------------------------
-- Which card
-- --------------------------------------------------------------------------

-- A story says whether it is a delve's; any other line is one when it is heard inside a delve.
local function Deep(sd)
    if sd.textType == "lore" then return sd.loreDelve == true end
    if sd.deep == nil then
        sd.deep = false
        if GetInstanceInfo then
            local ok, _, _, difficulty = pcall(GetInstanceInfo)
            sd.deep = ok and Plain(difficulty, "number") == DELVE
        end
    end
    return sd.deep
end

-- How a story of a place or a boss comes (storyCard; owner, 2026-12-29: "lore takes up too much space ... it's defaulted
-- to show everything"): "small", the same bar as any other line, with the place in the speaker's place; "picture", a
-- card with its big picture, the player's own number of lines at a time; "full", that card with the whole story;
-- "open", the default (his pick of the four): the picture for a few seconds, then small (SpeechFrame.lua, FoldDue).
addon.LoreCardSizes = {
    { value = "open", label = "Picture, then small", w = 140, tooltip = "Opens with the place's painting, then shrinks to the same bar as any other line. In a fight it is small from the start." },
    { value = "small", label = "Small", tooltip = "The same bar as any other line, at your size and lines, with the place's picture where the speaker goes." },
    { value = "picture", label = "Picture", tooltip = "A bigger card with the place's painting, at your size and lines." },
    { value = "full", label = "Everything", w = 88, tooltip = "The painting and every line of the story at once. The biggest." },
}

function addon.LoreCardSize()
    local size = SpeakStone_MainDB and SpeakStone_MainDB.storyCard
    return (size == "small" or size == "picture" or size == "full") and size or "open"
end

-- Which of the three it is at the moment. One with no big picture has nothing to open with.
function addon.LoreCardNow(sd)
    local size = addon.LoreCardSize()
    if size ~= "open" then return size end
    return (sd.loreSmall or not (sd.loreBanner or type(sd.lorePlate) == "table")) and "small" or "picture"
end

function addon.LoreCardSetSize(size)
    SpeakStone_MainDB.storyCard = size
    if addon.SpeechSettingChanged then addon.SpeechSettingChanged("storyCard") end
end

-- In the bar's own menu, while a story is on it.
function addon.LoreCardMenu(root)
    local menu = root:CreateButton("Story card")
    for _, size in ipairs(addon.LoreCardSizes) do
        menu:CreateRadio(size.label, function() return addon.LoreCardSize() == size.value end,
            function() addon.LoreCardSetSize(size.value) end)
    end
end

-- Somebody or something to show in the ring: a speaker always, a story its own round picture or its boss.
function addon.SpeechCardFace(sd)
    if sd.textType ~= "lore" then return true end
    if addon.LoreCardNow(sd) == "small" then return sd.loreFace ~= nil end
    return sd.portraitArt ~= nil or type(sd.lorePlate) == "table" and sd.lorePlate.medal ~= nil
end

-- The card's kind (false for the plain bar), whether it has a face, whether it is a delve's. lore: SpeechFrame.lua's LoreMode.
-- The drawn looks have cards for stories only: no arrow for directions, no dark paper in a delve.
function addon.SpeechCardFor(sd, lore, look)
    if not sd then return false, true, false end
    if look.stories then return lore or false, addon.SpeechCardFace(sd), false end
    return lore or Way(sd) and "way" or false, addon.SpeechCardFace(sd), Deep(sd)
end

-- --------------------------------------------------------------------------
-- The compass
-- --------------------------------------------------------------------------

local compass

local function Turn(way)
    local facing = GetPlayerFacing and Plain(GetPlayerFacing(), "number")
    local continent, north, west = Player()
    if not (facing and continent) or continent ~= way.continent then return nil end
    local dn, dw = way.north - north, way.west - west
    -- Both angles run from north, anticlockwise, as SetRotation turns.
    return math.atan2(dw, dn) - facing, math.sqrt(dn * dn + dw * dw)
end

local function Point(self, elapsed)
    self.wait = (self.wait or 0) - elapsed
    if self.wait > 0 then return end
    self.wait = 0.03
    local way = self.way
    if not way then return end
    local ok, angle, yards = pcall(Turn, way)
    if not ok then angle = nil end
    -- Nowhere to measure from (an instance, another continent): a sample keeps its look, a real one shows no arrow.
    if not angle and way.sample then angle, yards = 0.7, 120 end
    self:SetAlpha(angle and 1 or 0)
    if angle then self.arrow:SetRotation(angle) end
    way.here = yards ~= nil and yards < ARRIVED and not way.sample
    local text = not yards and "" or way.here and "Here" or string.format("%d yd", math.floor(yards + 0.5))
    if text ~= self.shownText then
        self.shownText = text
        self.yards:SetText(text)
    end
end

local function BuildCompass(frame)
    local c = CreateFrame("Frame", nil, frame)
    c:SetSize(56, 56)
    c.disc = c:CreateTexture(nil, "BACKGROUND")
    c.disc:SetSize(50, 50)
    c.disc:SetPoint("CENTER")
    c.disc:SetColorTexture(0.05, 0.04, 0.03, 0.85)
    local mask = c:CreateMaskTexture()
    mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(c.disc)
    c.disc:AddMaskTexture(mask)
    c.rings = {}
    c.arrow = c:CreateTexture(nil, "OVERLAY")
    c.arrow:SetTexture("Interface\\Minimap\\MiniMap-QuestArrow")
    c.arrow:SetSize(60, 60)          -- turning shrinks it to 71% (SetRotation)
    c.arrow:SetPoint("CENTER")
    c.yards = c:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    c.yards:SetPoint("TOP", c, "BOTTOM", 0, -5)
    c:SetScript("OnUpdate", Point)
    return c
end

-- Show the arrow for a line's place on a look that has room for one, or put it away.
function addon.SpeechCompass(frame, look, way)
    local spot = look and way and look.compass
    if not spot then
        if compass then compass:Hide() end
        return
    end
    compass = compass or BuildCompass(frame)
    for _, ring in pairs(compass.rings) do ring:Hide() end
    local ring = compass.rings[look.ringArt]
    if not ring then
        ring = addon.SpeechRing(compass, look.ringArt, 48, "ARTWORK")
        ring:SetPoint("CENTER", compass, "CENTER", 0, ring.lift)
        compass.rings[look.ringArt] = ring
    end
    ring:Show()
    compass:ClearAllPoints()
    compass:SetPoint("CENTER", frame, "TOPRIGHT", -spot.x, -spot.y)
    compass.yards:SetTextColor(unpack(look.ink.text))
    compass.yards:SetShadowColor(0, 0, 0, look.dark and 1 or 0)
    compass.way, compass.wait, compass.shownText = way, 0, nil
    compass:Show()
    Point(compass, 0)
end

-- --------------------------------------------------------------------------
-- Samples
-- --------------------------------------------------------------------------

-- A spot 70 yards ahead and to the side of the player, so the arrow can be watched turning.
local function NearbyPlace()
    local way = { sample = true, name = "The inn" }
    if C_Map and C_Map.GetWorldPosFromMapPos then
        local ok, continent, north, west = pcall(Player)
        if ok and continent then way.continent, way.north, way.west = continent, north + 60, west + 40 end
    end
    return way
end

-- A story's pictures as Lore.lua gives them to the real ones.
local function Pictures(sd, entry)
    local ring, coords, wide, aspect, centre = addon.LoreArtFor(entry)
    local plate = addon.LorePlateFor(entry)
    if plate then ring, coords, wide = nil, nil, nil end
    sd.loreBanner, sd.loreBannerAspect, sd.loreBannerCentre = wide, aspect, centre
    if not wide then sd.portraitArt, sd.portraitCoords = ring, coords end
    sd.lorePlate = plate
    sd.loreFace, sd.loreFaceCoords = addon.LoreFaceFor(entry)
    return sd
end

local DEADMINES = { kind = "dungeon", clip = "lore_dungeon_36" }
local FUNGAL = { kind = "dungeon", clip = "lore_dungeon_2664" }

local SAMPLES = {
    quest = function()
        return { textType = "description", npcName = "Captain Aldren", title = "Smoke on the Ridge",
            text = "You came at a good hour. <The captain lowers his spyglass.> The watch fires on the ridge went out last "
                .. "night, and the men I sent up have not come back down.\n\nTake the high road past the old mill. If the "
                .. "beacon still stands, light it. If it does not, bring me word of who put it out." }
    end,
    gossip = function()
        return { textType = "gossip", npcName = "Innkeeper Marda",
            text = "Come in, come in, and mind the step. There's stew on the fire and a dry bed upstairs, and if anyone "
                .. "asks, you never saw the gnome in the cellar." }
    end,
    directions = function()
        return { textType = "gossip", npcName = "City Guard", way = NearbyPlace(),
            text = "The inn? Straight on past the fountain, then up the steps. There's a lantern over the door." }
    end,
    lore = function()
        return Pictures({ textType = "lore", title = "The Deadmines", loreWhere = "Dungeon  -  Westfall",
            text = "Beneath Moonbrook runs a mine that was dug for gold and kept for secrets. The Defias Brotherhood moved in "
                .. "when the ore ran thin, and behind the last door, in a cavern the sea had hollowed out, they built a ship." },
            DEADMINES)
    end,
    boss = function()
        return Pictures({ textType = "lore", title = "Edwin VanCleef", loreWhere = "Boss  -  The Deadmines",
            text = "He was a master of the Stonemasons' Guild, and he rebuilt Stormwind with his own hands. When the nobles "
                .. "would not pay for the work, the riots took his friends and the city shut its gates on the rest.\n\nHe "
                .. "led them to Westfall and gave them red masks and a new trade." },
            { kind = "boss", clip = "lore_boss_36_edwin_vancleef", parent = { clip = "lore_dungeon_36" } })
    end,
    delve = function()
        return Pictures({ textType = "lore", title = "Fungal Folly", loreWhere = "Delve", loreDelve = true,
            text = "Under the Isle of Dorn the mushrooms have grown tall enough to stand beneath, and something has taught "
                .. "them to grow in rows. The lights between the stems are not all lanterns.\n\nThe ones who came to study "
                .. "them set up camp by the entrance. Their kettle is still there." }, FUNGAL)
    end,
}
addon.SpeechSampleOrder = { "quest", "gossip", "directions", "lore", "boss", "delve" }

-- A sample's line (its key, as in SpeechSampleOrder), as if it had just begun.
function addon.SpeechSampleLine(key)
    local sd = SAMPLES[key]()
    sd.preview, sd.sample, sd.isPlaying = true, key, true
    sd.duration, sd.startedAt = 24, GetTime()
    if sd.textType ~= "lore" then sd.portraitUnit = "player" end      -- the player's own face in the ring
    return sd
end

-- Show a sample on the speech bar; the one on show again takes it down, unless `keep`.
function addon.SpeechSample(key, keep)
    if not SAMPLES[key] or not addon.SpeechFrameShowSample then return end
    local _, now = addon.SpeechFrameGet()
    if now and now.sample == key then
        if not keep then addon.SpeechFrameHidePreview() end
        return
    end
    addon.SpeechFrameShowSample(addon.SpeechSampleLine(key))
end
