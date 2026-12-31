local addonName, addon = ...

-- Lore (owner 2026-12-05): a voiced story for every zone, area, dungeon and boss, narrated by the storyteller.
--
--   * The words and clip names come from the Lore pack (SpeakStone_Pack_Lore, or the Forever Lore pack), which calls
--     SpeakStone_RegisterLore(packName, data) like a sound pack registers its clips. Its clips are found like every
--     other (addon.FindSound). No Lore pack: only the zones in ZoneLoreData.lua, and nothing is narrated.
--   * Discovery: a zone, area or dungeon is found the first time you enter it, a boss the first time you target it
--     or pull it. Found places are remembered for the account (SpeakStone_MainDB.loreFound, keyed by clip name), or for each
--     character with lorePerCharacter on (addon.LoreProgress).
--   * Narration (on by default, one switch each for zones, areas, dungeons, raids, delves and bosses): a place is told once, when
--     it is first found; an area not within a few minutes of the last area story (loreAreaGap). It waits for silence: never over a quest line, a book or another story, and never in combat (a
--     boss pulled before it was targeted is told once the fight is over). Play every time (loreRepeat, off by
--     default): a zone, area or dungeon is told again each time you come back to it.
--   * The Journal's Places and Dungeons sections (LoreBook.lua) list everything, found or not, and play any
--     story again.
-- Lookups go by map ID first and by name second: WoW Forever's map IDs differ from retail's, its names do not.

local NARRATOR = "Narrator"
local PENDING_MAX = 4
local PENDING_SECONDS = 120

local L = {
    zones = {}, areas = {}, dungeons = {}, bosses = {},
    zoneByMap = {}, zoneByName = {}, areaIn = {}, dungeonByInstance = {}, dungeonByName = {},
    bossByEncounter = {}, bossByName = {}, byClip = {},
}
addon.Lore = L

-- Lower case, a leading "the " and apostrophes dropped, anything else that is not a letter or digit one space.
-- The pack's keys are made by the same rule (tools/lore/build_lore_pack.py norm()).
local function Norm(s)
    if type(s) ~= "string" or (addon.IsSecret and addon.IsSecret(s)) then return nil end
    s = s:lower():gsub("^%s+", ""):gsub("^the ", ""):gsub("'", ""):gsub("\226\128\153", "")
    s = s:gsub("[^%w]+", " "):gsub("^ +", ""):gsub(" +$", "")
    return s ~= "" and s or nil
end
L.Norm = Norm

-- Other languages (player report ae14943f, 2026-12-11: "lore part didn't show up when i go to a new place" on a
-- non-English client). The game names a place in the player's language (GetZoneText, GetSubZoneText), and Norm()
-- matched only the English titles, so an area story never fired there (zones matched by map ID did). The pack lists
-- each zone's and area's AreaTable IDs (areaIDs, tools/lore/build_lore_pack.py), and C_Map.GetAreaInfo(id) gives the
-- client's own name for one: those names are indexed too, on a non-English client only (an English one keeps exactly
-- the old matching, and spends nothing on it). LocalKey keeps letters outside ASCII, which Norm() turns to spaces
-- (a Russian or Chinese name would be nothing at all).
local function ClientIsEnglish()
    local ok, locale = pcall(function() return GetLocale() end)
    return not ok or type(locale) ~= "string" or locale:sub(1, 2) == "en"
end
L.ClientIsEnglish = ClientIsEnglish

local function LocalKey(s)
    if type(s) ~= "string" or (addon.IsSecret and addon.IsSecret(s)) then return nil end
    s = s:lower():gsub("\226\128\153", ""):gsub("'", ""):gsub("[%s%p%c]+", " "):gsub("^ +", ""):gsub(" +$", "")
    return s ~= "" and s or nil
end
L.LocalKey = LocalKey
L.localZone, L.localAreaIn, L.localDirty = {}, {}, true

-- Builds the client-language indexes once after the packs register (and again if another registers later).
local function LocalNames()
    if not L.localDirty then return end
    L.localDirty = false
    L.localZone, L.localAreaIn = {}, {}
    if ClientIsEnglish() or not (C_Map and C_Map.GetAreaInfo) then return end
    local function Index(entry, into)
        entry.localKeys = {}
        for _, id in ipairs(entry.areaIDs or {}) do
            local ok, name = pcall(C_Map.GetAreaInfo, id)
            local key = ok and LocalKey(name)
            if key then
                entry.localKeys[key] = true
                into[key] = into[key] or entry
            end
        end
    end
    for _, zone in ipairs(L.zones) do
        Index(zone, L.localZone)
    end
    for _, area in ipairs(L.areas) do
        if area.parent then
            L.localAreaIn[area.parent] = L.localAreaIn[area.parent] or {}
            Index(area, L.localAreaIn[area.parent])
        end
    end
end
L.LocalNames = LocalNames

-- Which stories are found ("loreFound") or announced ("zoneLoreHeard"). The account's list, or with lorePerCharacter
-- on (player report 8ca28d64, 2026-12-30; off by default) this character's own, in SpeakStone_LoreCharDB: a character
-- starts with nothing found, so an alt hears every story. The account's list is always written too, so switching the
-- option off again loses nothing.
function addon.LoreProgress(list)
    local db = SpeakStone_MainDB
    if not db then return {} end
    if db.lorePerCharacter == true then
        SpeakStone_LoreCharDB = SpeakStone_LoreCharDB or {}
        db = SpeakStone_LoreCharDB
    end
    db[list] = db[list] or {}
    return db[list]
end

function addon.LoreProgressMark(list, key)
    if not SpeakStone_MainDB then return end
    addon.LoreProgress(list)[key] = true
    SpeakStone_MainDB[list] = SpeakStone_MainDB[list] or {}
    SpeakStone_MainDB[list][key] = true
end

-- /ss forget lore: the list in use only. True when that was this character's own.
function addon.LoreProgressForget()
    local db = SpeakStone_MainDB
    if not db then return false end
    local own = db.lorePerCharacter == true
    if own then
        SpeakStone_LoreCharDB = SpeakStone_LoreCharDB or {}
        db = SpeakStone_LoreCharDB
    end
    db.loreFound, db.zoneLoreHeard = {}, {}
    return own
end

-- Turning lorePerCharacter on would leave this character with nothing found while the shared list has stories: the
-- settings page asks first (owner, 2026-12-31).
function addon.LoreProgressStartsEmpty()
    local shared = SpeakStone_MainDB and SpeakStone_MainDB.loreFound
    local own = SpeakStone_LoreCharDB and SpeakStone_LoreCharDB.loreFound
    return next(shared or {}) ~= nil and next(own or {}) == nil
end

-- Adds the shared list to this character's own; nothing is taken out of either.
function addon.LoreProgressKeepShared()
    if not SpeakStone_MainDB then return end
    SpeakStone_LoreCharDB = SpeakStone_LoreCharDB or {}
    for _, list in ipairs({ "loreFound", "zoneLoreHeard" }) do
        local own = SpeakStone_LoreCharDB[list] or {}
        SpeakStone_LoreCharDB[list] = own
        for key, value in pairs(SpeakStone_MainDB[list] or {}) do own[key] = value end
    end
end

function addon.LoreIsFound(entry)
    return entry ~= nil and addon.LoreProgress("loreFound")[entry.clip] == true
end

-- --------------------------------------------------------------------------
-- Registration
-- --------------------------------------------------------------------------

local function AddZone(z, fromPack)
    local key = Norm(z.title)
    local old = L.zoneByMap[z.map]
    if old then
        if not fromPack then return old end
        -- A pack's zone replaces the built-in stand-in for the same map.
        for i, e in ipairs(L.zones) do
            if e == old then table.remove(L.zones, i) break end
        end
    end
    local entry = { kind = "zone", map = z.map, title = z.title, text = z.text, clip = z.clip or ("zonelore_" .. z.map),
                    group = z.region ~= "" and z.region or "Other places", children = {}, areaIDs = z.areaIDs }
    L.localDirty = true
    L.zones[#L.zones + 1] = entry
    L.zoneByMap[entry.map] = entry
    if key and (not L.zoneByName[key] or L.zoneByName[key] == old) then
        L.zoneByName[key] = entry
    end
    if old and old.clip and old.clip ~= entry.clip and L.byClip[old.clip] == old then
        L.byClip[old.clip] = nil
    end
    L.byClip[entry.clip] = entry
    return entry
end

function SpeakStone_RegisterLore(packName, data)
    if type(packName) ~= "string" or type(data) ~= "table" then return end
    for _, z in ipairs(data.zones or {}) do
        AddZone(z, true)
    end
    for _, a in ipairs(data.areas or {}) do
        local zone = L.zoneByMap[a.map] or L.zoneByName[Norm(a.zone) or ""]
        if zone then
            local entry = { kind = "area", map = a.map, key = a.key, title = a.title, text = a.text, clip = a.clip,
                            parent = zone, areaIDs = a.areaIDs }
            zone.children[#zone.children + 1] = entry
            L.areas[#L.areas + 1] = entry
            L.areaIn[zone] = L.areaIn[zone] or {}
            L.areaIn[zone][a.key] = entry
            L.byClip[entry.clip] = entry
        end
    end
    -- A delve (delve = true; owner 2026-12-08: delves were overlooked) is a dungeon whose instance is its map: a
    -- scenario, found by GetInstanceInfo like a dungeon (InstanceID below) and labelled "Delve". alias: the other maps
    -- of the same delve (the Sinkhole flooded and drained), which share its story and its bosses.
    for _, d in ipairs(data.dungeons or {}) do
        local entry = { kind = "dungeon", instance = d.instance, title = d.title, text = d.text, clip = d.clip,
                        group = d.tier or "Dungeons and raids", groupOrder = d.tierOrder or 99, children = {},
                        delve = d.delve == true or nil, kindLabel = d.delve == true and "Delve" or nil }
        L.dungeons[#L.dungeons + 1] = entry
        L.dungeonByInstance[d.instance] = entry
        L.bossByName[d.instance] = L.bossByName[d.instance] or {}
        for _, id in ipairs(d.alias or {}) do
            L.dungeonByInstance[id] = L.dungeonByInstance[id] or entry
            L.bossByName[id] = L.bossByName[d.instance]
        end
        local key = Norm(d.title)
        if key then L.dungeonByName[key] = L.dungeonByName[key] or entry end
        L.byClip[entry.clip] = entry
    end
    -- encounters: every DungeonEncounter ID of the boss (a delve boss has one per story it ends). A boss met in
    -- several delves has an entry in each, all with one clip: found in one, found in all.
    for _, b in ipairs(data.bosses or {}) do
        local dungeon = L.dungeonByInstance[b.instance]
        local entry = { kind = "boss", instance = b.instance, encounter = b.encounter, title = b.title, text = b.text,
                        clip = b.clip, parent = dungeon }
        if dungeon then dungeon.children[#dungeon.children + 1] = entry end
        L.bosses[#L.bosses + 1] = entry
        if b.encounter then L.bossByEncounter[b.encounter] = entry end
        for _, id in ipairs(b.encounters or {}) do
            L.bossByEncounter[id] = L.bossByEncounter[id] or entry
        end
        L.bossByName[b.instance] = L.bossByName[b.instance] or {}
        local key = Norm(b.title)
        if key then L.bossByName[b.instance][key] = entry end
        L.byClip[entry.clip] = L.byClip[entry.clip] or entry
    end
    L.packs = (L.packs or 0) + 1
    L.localDirty = true
    if addon.LoreBookInvalidate then addon.LoreBookInvalidate() end
end

-- The built-in zones (ZoneLoreData.lua) are places too, so the window has something to show without the pack.
for _, z in ipairs(addon.ZoneLoreData or {}) do
    AddZone({ map = z.map, title = z.title, text = z.text, clip = z.clip, region = "" }, false)
end
if type(_G.SpeakStonePendingLore) == "table" then
    for _, item in ipairs(_G.SpeakStonePendingLore) do
        SpeakStone_RegisterLore(item.name, item.data)
    end
    _G.SpeakStonePendingLore = nil
end

-- --------------------------------------------------------------------------
-- Lookups
-- --------------------------------------------------------------------------

function addon.LoreZoneFor(mapID, zoneName)
    local guard = 0
    while mapID and mapID ~= 0 and guard < 8 do
        if L.zoneByMap[mapID] then return L.zoneByMap[mapID] end
        local ok, info = pcall(C_Map.GetMapInfo, mapID)
        mapID = ok and type(info) == "table" and info.parentMapID or nil
        guard = guard + 1
    end
    local key = Norm(zoneName)
    local zone = key and L.zoneByName[key]
    if zone then return zone end
    LocalNames()
    local localKey = LocalKey(zoneName)
    return localKey and L.localZone[localKey] or nil
end

function addon.LoreAreaFor(zone, subzoneName)
    if not zone then return nil end
    local key = Norm(subzoneName)
    local area = key and L.areaIn[zone] and L.areaIn[zone][key]
    if area then return area end
    LocalNames()
    local localKey = LocalKey(subzoneName)
    return localKey and L.localAreaIn[zone] and L.localAreaIn[zone][localKey] or nil
end

function addon.LoreDungeonFor(instanceID, name)
    return (instanceID and L.dungeonByInstance[instanceID]) or L.dungeonByName[Norm(name) or ""]
end

function addon.LoreBossFor(instanceID, name, encounterID)
    if encounterID and L.bossByEncounter[encounterID] then return L.bossByEncounter[encounterID] end
    local key = Norm(name)
    local names = instanceID and L.bossByName[instanceID]
    return key and names and names[key] or nil
end

-- --------------------------------------------------------------------------
-- Playback
-- --------------------------------------------------------------------------

function addon.LoreClip(entry)
    if not entry or not addon.FindSound then return nil end
    return addon.FindSound({ entry.clip })
end

function addon.LoreIsPlaying(entry)
    local sd = addon.activeSound
    return entry ~= nil and sd ~= nil and sd.textType == "lore" and sd.questID == entry.clip and sd.isPlaying == true
end

function addon.LoreStop()
    local sd = addon.activeSound
    if sd and sd.textType == "lore" and addon.StopCurrentSound then addon.StopCurrentSound() end
end

-- --------------------------------------------------------------------------
-- Pictures (owner 2026-12-07: "I love the big picture, add that too. start with midnight"): the game's own art,
-- named in LoreArt.lua by file ID (tools/lore/build_lore_art.py). A round picture beside the story, cut to its
-- kind, and a big picture across the top of the card where the place has a loading screen of its own; with the big
-- one the round one is left out. An area without art of its own shows its zone's; a boss without a portrait, its
-- dungeon's round picture. WoW Forever has its own table (owner 2026-12-07: "Add to Forever"): only files its client
-- has, checked by the builder, shipped by tools/build_forever_main.py.
-- --------------------------------------------------------------------------

local LORE_CROP = {
    ach = { 0.07, 0.93, 0.07, 0.93 },    -- an achievement picture: its frame cut away
    ej = { 0.03, 0.97, 0.03, 0.97 },     -- the Adventure Guide's painting: its rounded corners
    icon = { 0.078, 0.703, 0.047, 0.672 }, -- a Classic dungeon-finder icon (64x64): its picture sits top left
    boss = { 0.25, 0.75, 0, 1 },         -- a boss portrait: the bust in the middle of the 2:1 picture
}

-- ring, ringCoords, wide, wideAspect, wideCentre -- any of them nil. wideCentre: where the band across the big
-- picture sits (a Legion / Battle for Azeroth screen's logo hangs into its top); nil is the middle.
function addon.LoreArtFor(entry)
    local art = addon.LoreArt
    if not entry or not art then return nil end
    local own = art[entry.clip]
    local parent = entry.parent and art[entry.parent.clip]
    local ring, crop, wide, aspect, centre
    if own and own.r then ring, crop = own.r, own.c end
    if own and own.w then wide, aspect, centre = own.w, own.a, own.y end
    if not ring and parent and parent.r then ring, crop = parent.r, parent.c end
    -- A boss shows its own portrait, not its dungeon's loading screen.
    if not wide and entry.kind == "area" and parent and parent.w then
        wide, aspect, centre = parent.w, parent.a, parent.y
    end
    return ring, ring and (LORE_CROP[crop] or LORE_CROP.ach), wide, wide and aspect, wide and centre
end

-- Storybook plate (owner 2026-12-08: "Boss stories and test it out for main areas like Durotar and Voidstorm, not
-- the minor areas"; idea 3 of docs/lore_art_ideas_20261208.html): a framed picture on the card's left, the story
-- beside it.
--   * A boss: its dungeon's Adventure Guide painting (LoreArt p, cut by addon.LorePlates), with the boss's own
--     portrait set into the corner as a round medallion when it has one.
--   * A dungeon with no loading screen of its own: its painting, no medallion. One with a loading screen keeps the
--     big picture across the top.
--   * A zone, only with the trial switch on (loreZonePlate, off by default): its loading screen cut to the plate's
--     shape (below the logo on a framed Legion / Battle for Azeroth screen), else its whole world map (LoreArt m,
--     drawn from the client's map tiles by the speech bar).
--   * An area: never.
addon.LORE_PLATE_ASPECT = 216 / 184
-- A framed screen's painting below its logo: its band centre (LoreArt y) +/- this, 30% to 84% of the height.
local FRAMED_HALF = 0.27

local function PlateOn()
    return SpeakStone_MainDB ~= nil and SpeakStone_MainDB.loreZonePlate == true
end

-- A painting's plate: its part of the file (the files are square, 512x512) and that part's shape.
local function Painting(fid)
    local box = fid and addon.LorePlates and addon.LorePlates[fid]
    if not box then return nil end
    local w, h = box[2] - box[1], box[4] - box[3]
    if w <= 0 or h <= 0 then return nil end
    return { kind = "painting", file = fid, coords = { box[1], box[2], box[3], box[4] }, aspect = w / h }
end

-- A delve's own picture (LoreArt d): the painting on its entrance screen, one part of an atlas file (texcoords dl, dr,
-- dt, db; da its width / height). Framed, and a living painting (owner 2026-12-09: "isn't this supposed to be a living
-- painting?"; option B): moves = the plate pans and zooms while the story plays, on the card and in the Journal. The
-- art is too small for the big band across the top, so it stays a plate.
local function DelvePicture(art)
    if not (art and art.d and art.dl and art.dr and art.dt and art.db) then return nil end
    return { kind = "picture", file = art.d, coords = { art.dl, art.dr, art.dt, art.db },
             aspect = tonumber(art.da) or 16 / 9, moves = true }
end

-- A loading screen cut to the plate's shape: inside its opaque part (addon.LoreScreens: the newer screens fade out
-- at the top and bottom, each its own amount), below the logo on a framed one, as tall as that allows, centred across;
-- a screen too narrow for that keeps its whole width and loses a little top and bottom instead.
function addon.LoreScreenPlate(fid, aspect, centre)
    local a = tonumber(aspect) or 16 / 9
    local P = addon.LORE_PLATE_ASPECT
    local box = addon.LoreScreens and addon.LoreScreens[fid]
    local l0, r0, t, b = 0, 1, 0, 1
    if type(box) == "table" then l0, r0, t, b = box[1], box[2], box[3], box[4] end
    if centre then
        t = math.max(t, centre - FRAMED_HALF)
        b = math.min(b, centre + FRAMED_HALF)
    end
    local w, u = r0 - l0, P * (b - t) / a
    if u > w then
        local v, mid = w * a / P, (t + b) / 2
        t, b, u = mid - v / 2, mid + v / 2, w
    end
    local l = l0 + (w - u) / 2
    return { kind = "screen", file = fid, coords = { l, l + u, t, b }, aspect = P }
end

-- A zone's whole world map: the client's tiles of its first art layer (row by row), the layer's size and the tiles'.
-- nil when the client has no art for the map.
local function MapPlate(uiMap)
    if not (C_Map and C_Map.GetMapArtLayers and C_Map.GetMapArtLayerTextures) then return nil end
    local ok, layers = pcall(C_Map.GetMapArtLayers, uiMap)
    local layer = ok and type(layers) == "table" and layers[1]
    if type(layer) ~= "table" then return nil end
    local w, h = tonumber(layer.layerWidth) or 0, tonumber(layer.layerHeight) or 0
    local tw, th = tonumber(layer.tileWidth) or 0, tonumber(layer.tileHeight) or 0
    if w <= 0 or h <= 0 or tw <= 0 or th <= 0 then return nil end
    local ok2, files = pcall(C_Map.GetMapArtLayerTextures, uiMap, 1)
    if not ok2 or type(files) ~= "table" or #files < math.ceil(w / tw) * math.ceil(h / th) then return nil end
    return { kind = "map", map = uiMap, files = files, layerWidth = w, layerHeight = h, tileWidth = tw,
             tileHeight = th, aspect = w / h }
end

-- The plate for a story, or nil (the card as before). Its kind, file, coords and aspect; a map plate carries map
-- (the UiMap) instead of a file; medal and medalCoords: the boss's portrait.
function addon.LorePlateFor(entry)
    local art = addon.LoreArt
    if not entry or not art then return nil end
    local own = art[entry.clip]
    if entry.kind == "boss" then
        local parent = entry.parent and art[entry.parent.clip]
        local plate = DelvePicture(parent) or Painting(parent and parent.p)
        if plate and own and own.r then
            plate.medal, plate.medalCoords = own.r, LORE_CROP[own.c] or LORE_CROP.boss
        end
        return plate
    elseif entry.kind == "dungeon" then
        if not own or own.w then return nil end
        return DelvePicture(own) or Painting(own.p)
    elseif entry.kind == "zone" then
        if not own or not PlateOn() then return nil end
        if own.w then return addon.LoreScreenPlate(own.w, own.a, own.y) end
        if own.m then return MapPlate(own.m) end
    end
    return nil
end

-- A story's picture for a small round frame (Spoken's portrait; owner 2026-12-28: "no art?"): file, texcoords. Its round
-- picture, else the middle square of its loading screen or painting. nil when the game has none.
function addon.LoreFaceFor(entry)
    local ring, crop, wide, aspect, centre = addon.LoreArtFor(entry)
    if ring then return ring, crop end
    local plate = wide and addon.LoreScreenPlate(wide, aspect, centre) or addon.LorePlateFor(entry)
    if not (plate and plate.file) then return nil end
    local l, r, t, b = unpack(plate.coords)
    if plate.aspect > 1 then
        local mid, half = (l + r) / 2, (r - l) / plate.aspect / 2
        l, r = mid - half, mid + half
    else
        local mid, half = (t + b) / 2, (b - t) * plate.aspect / 2
        t, b = mid - half, mid + half
    end
    return plate.file, { l, r, t, b }
end

local LORE_KIND = { zone = "Zone", area = "Area", dungeon = "Dungeon", boss = "Boss" }
local function LoreWhere(entry)
    local where = entry.parent and entry.parent.title or entry.group
    return (entry.kindLabel or LORE_KIND[entry.kind] or "Story") .. (where and where ~= "" and ("  -  " .. where) or "")
end

-- When each story was last told this session (GetTime), for Play every time's REPEAT_MINUTES.
local toldAt = {}

function addon.LorePlay(entry, notFound)      -- notFound: a test play, not counted as finding it
    local file, path, duration = addon.LoreClip(entry)
    if not path or not addon.ReplaySound then return false end
    if not notFound then addon.LoreProgressMark("loreFound", entry.clip) end
    toldAt[entry.clip] = GetTime and GetTime() or 0
    local ring, ringCoords, wide, wideAspect, wideCentre = addon.LoreArtFor(entry)
    local plate = addon.LorePlateFor(entry)
    local face, faceCoords = addon.LoreFaceFor(entry)
    if plate then ring, ringCoords, wide = nil, nil, nil end
    addon.ReplaySound({
        questID = entry.clip, textType = "lore", soundFile = file, soundPath = path, duration = duration,
        npcName = NARRATOR, title = entry.title, text = entry.text,
        -- How the speech bar shows it: the place as the name, the kind and where beside it, the whole story on a
        -- card, with the place's own picture when the game has one (owner 2026-12-07: the stock map and skull icons
        -- were "not very good"; no art, no picture).
        loreWhere = LoreWhere(entry),
        loreBanner = wide, loreBannerAspect = wideAspect, loreBannerCentre = wideCentre,
        portraitArt = (not wide) and ring or nil, portraitCoords = (not wide) and ringCoords or nil,
        lorePlate = plate, loreDelve = entry.delve or entry.parent and entry.parent.delve or nil,
        loreFace = face, loreFaceCoords = faceCoords, loreMap = entry.map,      -- for Spoken's window (SpokenBridge.lua)
    })
    return true
end

-- --------------------------------------------------------------------------
-- Discovery and narration
-- --------------------------------------------------------------------------

local pending = {}
local ticker

local function Busy()
    local sd = addon.activeSound
    return sd ~= nil and (sd.isPlaying or sd.nextSoundTimer ~= nil)
end

local function InCombat()
    return (InCombatLockdown and InCombatLockdown()) or (UnitAffectingCombat and UnitAffectingCombat("player"))
end

-- One switch per kind (owner 2026-12-05: "the option to turn on and off zones and areas"), all on by default. Raids and
-- delves are entries of kind "dungeon" with a switch of their own (owner 2026-12-31). The pack marks a delve; the game
-- says which instance is a raid as you enter it (LoreCheckPlace sets entry.raid). Bosses have one switch everywhere.
local SWITCH = { zone = "loreNarrateZones", area = "loreNarrateAreas", dungeon = "loreNarrateDungeons",
                 raid = "loreNarrateRaids", delve = "loreNarrateDelves", boss = "loreNarrateBosses" }
local lastAreaAt

local function SwitchFor(entry)
    if entry.kind == "dungeon" then
        return entry.delve and SWITCH.delve or entry.raid and SWITCH.raid or SWITCH.dungeon
    end
    return SWITCH[entry.kind]
end

local function NarrateOn(entry)
    local db = SpeakStone_MainDB
    if not db or db.loreNarrate == false then return false end
    if db[SwitchFor(entry) or ""] == false then return false end
    return true
end

-- The zone banner (ZoneLore.lua), when on, shows a zone whose story is not told aloud: no clip installed (text only),
-- or Zones switched off (then with Listen). A zone with a story to tell is told, and the speech bar's card shows the
-- place, its picture and the whole story (owner 2026-12-09: "why does it ask me to listen when I go into a new zone?
-- surely it should just play"); until then the banner offered every zone with Listen instead of telling it. It takes
-- its turn in this queue (owner 2026-12-07: "show the main zone first and then the subzones after").
local function BannerFor(entry)
    if entry.kind ~= "zone" or SpeakStone_MainDB == nil or SpeakStone_MainDB.zoneLoreBanner ~= true
        or addon.ZoneLoreShowBanner == nil then
        return false
    end
    return not (NarrateOn(entry) and addon.LoreClip(entry))
end

local function BannerUp()
    return addon.ZoneLoreBannerShown ~= nil and addon.ZoneLoreBannerShown()
end

-- Areas only (owner 2026-12-05: no gap for zones): an area found within loreAreaGap minutes (default 3) of the last
-- area story is found but not told, so walking through a busy zone does not chain story after story. 0 = no gap.
local function AreaTooSoon()
    local gap = tonumber(SpeakStone_MainDB and SpeakStone_MainDB.loreAreaGap) or 3
    local now = GetTime and GetTime() or 0
    return gap > 0 and lastAreaAt ~= nil and now - lastAreaAt < gap * 60
end

local function Drain()
    local now = GetTime and GetTime() or 0
    while pending[1] and now - pending[1].at > PENDING_SECONDS do
        table.remove(pending, 1)
    end
    if not pending[1] then
        if ticker then ticker:Cancel() ticker = nil end
        return
    end
    if Busy() or InCombat() or BannerUp() then return end
    local item = table.remove(pending, 1)
    if item.stillHere and not item.stillHere() then return end
    if item.banner then
        toldAt[item.entry.clip] = now
        addon.ZoneLoreShowBanner(item.entry, function(entry) addon.LorePlay(entry) end)
        return
    end
    if item.entry.kind == "area" then
        if AreaTooSoon() then return end
        lastAreaAt = GetTime and GetTime() or 0
    end
    addon.LorePlay(item.entry)
end
L.Drain = Drain

-- Play every time (owner 2026-12-09: "unless they want to hear it all the time"; loreRepeat, off by default): a place
-- already found is told again when you arrive in it, never while you stay, and not within REPEAT_MINUTES of its last
-- telling, so walking back and forth over a border does not start it again. Places only: a boss is told once.
local REPEAT_MINUTES = 15
L.REPEAT_MINUTES = REPEAT_MINUTES

local function RepeatDue(entry, arrived)
    if not arrived or entry.kind == "boss" then return false end
    if not (SpeakStone_MainDB and SpeakStone_MainDB.loreRepeat == true) then return false end
    local last = toldAt[entry.clip]
    local now = GetTime and GetTime() or 0
    return last == nil or now - last >= REPEAT_MINUTES * 60
end

-- First time here: remember it, and queue its story if narration is on and a clip is installed. arrived: you have just
-- come into the place (LoreCheckPlace), for Play every time. Returns true when the place was new.
function addon.LoreDiscover(entry, stillHere, arrived)
    if not entry then return false end
    local new = not addon.LoreIsFound(entry)
    if not new and not RepeatDue(entry, arrived) then return false end
    if new then
        addon.LoreProgressMark("loreFound", entry.clip)
        if addon.LoreBookInvalidate then addon.LoreBookInvalidate() end
    end
    local banner = BannerFor(entry)
    if not banner and (not NarrateOn(entry) or not addon.LoreClip(entry)) then return new end
    if entry.kind == "area" and AreaTooSoon() then return new end
    for _, item in ipairs(pending) do
        if item.entry == entry then return new end      -- already waiting its turn
    end
    if #pending >= PENDING_MAX then table.remove(pending, 1) end
    pending[#pending + 1] = { entry = entry, stillHere = stillHere, banner = banner, at = GetTime and GetTime() or 0 }
    Drain()
    if pending[1] and not ticker and C_Timer and C_Timer.NewTicker then
        ticker = C_Timer.NewTicker(1, Drain)
    end
    return new
end

local function Text(fn)
    local ok, v = pcall(fn)
    if ok and type(v) == "string" and not (addon.IsSecret and addon.IsSecret(v)) and v ~= "" then return v end
    return nil
end

-- Delves (owner 2026-12-08: "delves were overlooked") are scenarios on the delve difficulty, each on a map of its own:
-- that map ID is the instance, as for a dungeon, and their bosses fire ENCOUNTER_START with DungeonEncounter IDs.
local DELVE_DIFFICULTY = 208

-- The instance you are in, its name, whether it is a delve and whether it is a raid; nil outside a dungeon, raid or
-- delve. Another scenario counts only when the pack names its map.
local function InstanceID()
    if not (IsInInstance and IsInInstance()) or not GetInstanceInfo then return nil end
    -- name, instanceType, difficultyID, difficultyName, maxPlayers, dynamicDifficulty, isDynamic, instanceID
    local ok, name, instanceType, difficultyID, _, _, _, _, instanceID = pcall(GetInstanceInfo)
    if not ok then return nil end
    if instanceType == "party" or instanceType == "raid" then
        return instanceID, name, false, instanceType == "raid"
    end
    if instanceType == "scenario" and instanceID then
        if difficultyID == DELVE_DIFFICULTY then return instanceID, name, true end
        if L.dungeonByInstance[instanceID] then return instanceID, name, false end
    end
    return nil
end
L.InstanceID = InstanceID

-- Every place with a story that you stand in, the outermost first (owner 2026-12-07: "show the main zone first and
-- then the subzones after"): a delve, cave or district with a map of its own (Torment's Rise in the Voidstorm) is
-- told after the zone around it. Until 2026-12-07 only the innermost was found, so walking straight into Torment's
-- Rise told its story and never the Voidstorm's. Continents and worlds (map types 0-2) are left out once a zone is
-- found. No map match (WoW Forever's map IDs): the zone by name.
local function ZoneChain()
    local chain, guard = {}, 0
    local ok, mapID = pcall(C_Map.GetBestMapForUnit, "player")
    mapID = ok and mapID or nil
    while mapID and mapID ~= 0 and guard < 8 do
        local okInfo, info = pcall(C_Map.GetMapInfo, mapID)
        info = okInfo and type(info) == "table" and info or nil
        if chain[1] and info and type(info.mapType) == "number" and info.mapType <= 2 then break end
        local zone = L.zoneByMap[mapID]
        if zone then table.insert(chain, 1, zone) end
        mapID = info and info.parentMapID or nil
        guard = guard + 1
    end
    if not chain[1] then
        local zone = addon.LoreZoneFor(nil, Text(GetZoneText))
        if zone then chain[1] = zone end
    end
    return chain
end

local function InChain(zone)
    for _, z in ipairs(ZoneChain()) do
        if z == zone then return true end
    end
    return false
end

-- The area you stand in, looked for in the innermost place first. An "area" that is one of the places themselves
-- (the area Northshire inside Elwynn Forest while you stand on Northshire's own map) is not told twice.
local function AreaHere(chain)
    local name = Text(GetSubZoneText)
    local key, localKey = Norm(name), LocalKey(name)
    if not key and not localKey then return nil end
    LocalNames()
    for _, zone in ipairs(chain) do
        if (key and Norm(zone.title) == key) or (localKey and zone.localKeys and zone.localKeys[localKey]) then
            return nil
        end
    end
    for i = #chain, 1, -1 do
        local area = addon.LoreAreaFor(chain[i], name)
        if area then return area end
    end
    return nil
end

-- The places you stood in at the last look, for Play every time: a place you are in now and were not then is one you
-- have arrived in. After a /reload you have arrived nowhere (seeding). A look that finds no place at all (the map not
-- known yet, or a map with no story) keeps the last one.
local lastHere, seeding = {}, false
L.Seed = function() seeding = true end

function addon.LoreCheckPlace()
    local nowHere = {}
    local function Arrived(entry)
        nowHere[entry] = true
        return not seeding and not lastHere[entry]
    end
    local function Done()
        if next(nowHere) then lastHere, seeding = nowHere, false end
    end
    local instanceID, instanceName, delve, raid = InstanceID()
    if instanceID then
        local dungeon = addon.LoreDungeonFor(instanceID, instanceName)
        if dungeon then
            dungeon.raid = raid or nil      -- for the Raids switch (SwitchFor)
            addon.LoreDiscover(dungeon, function() return InstanceID() == instanceID end, Arrived(dungeon))
            return Done()
        end
        -- A delve the pack has no story for: its own map's zone story, if any (as before delves had stories).
        if not delve then return Done() end
    end
    local chain = ZoneChain()
    for _, zone in ipairs(chain) do
        addon.LoreDiscover(zone, function() return InChain(zone) end, Arrived(zone))
    end
    local area = AreaHere(chain)
    if area then
        addon.LoreDiscover(area, function() return AreaHere(ZoneChain()) == area end, Arrived(area))
    end
    Done()
end

function addon.LoreCheckTarget()
    local instanceID = InstanceID()
    if not instanceID or InCombat() then return end
    local ok, exists = pcall(UnitExists, "target")
    if not ok or not exists then return end
    local boss = addon.LoreBossFor(instanceID, Text(function() return UnitName("target") end))
    if boss then addon.LoreDiscover(boss) end
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("ZONE_CHANGED_NEW_AREA")
events:RegisterEvent("ZONE_CHANGED")
events:RegisterEvent("ZONE_CHANGED_INDOORS")
events:RegisterEvent("PLAYER_TARGET_CHANGED")
events:RegisterEvent("ENCOUNTER_START")
events:SetScript("OnEvent", function(_, event, encounterID, encounterName)
    if not L.packs then return end           -- no Lore pack: nothing to find or tell
    if event == "PLAYER_TARGET_CHANGED" then
        addon.LoreCheckTarget()
    elseif event == "ENCOUNTER_START" then
        -- Pulled before it was targeted: found now, told once the fight is over (Drain waits out combat).
        local boss = addon.LoreBossFor(InstanceID(), encounterName, encounterID)
        if boss then addon.LoreDiscover(boss) end
    elseif event == "PLAYER_ENTERING_WORLD" then
        -- Its arguments are isInitialLogin, isReloadingUi: a /reload is not arriving anywhere (Play every time).
        if encounterName == true then L.Seed() end
        -- The map is not always known on the loading screen's last frame.
        C_Timer.After(3, addon.LoreCheckPlace)
    else
        -- Let the zone settle: crossing a border fires several of these at once.
        if L.placeTimer then L.placeTimer:Cancel() end
        L.placeTimer = C_Timer.NewTimer(1, function()
            L.placeTimer = nil
            addon.LoreCheckPlace()
        end)
    end
end)

-- --------------------------------------------------------------------------
-- Stories show on the speech bar like every other line (owner 2026-12-05: "share the same speech mechanism ... on the
-- same interface"): the place as the name, what it is and where beside it, the game's icon for the kind of story in
-- the portrait ring. The separate lore bar that came first is gone.
-- --------------------------------------------------------------------------

-- Settings' "Test lore story" (owner 2026-12-05: "see the dialogue that pops up"): the story of where you stand (else
-- the first zone), played on the speech bar without counting it as found. False without a Lore pack.
function addon.LoreTestPlay()
    local okMap, mapID = pcall(C_Map.GetBestMapForUnit, "player")
    local zone = addon.LoreZoneFor(okMap and mapID or nil, GetZoneText and GetZoneText())
    local entry = zone and (addon.LoreAreaFor(zone, GetSubZoneText and GetSubZoneText()) or zone) or L.zones[1]
    if not (entry and L.packs and addon.LoreClip(entry)) then return false end
    addon.LoreStop()
    return addon.LorePlay(entry, true)
end
