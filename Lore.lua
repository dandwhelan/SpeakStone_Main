local addonName, addon = ...

-- Lore (owner 2026-12-05): a voiced story for every zone, area, dungeon and boss, narrated by the storyteller.
--
--   * The words and clip names come from the Lore pack (SpeakStone_Pack_Lore, or the Forever Lore pack), which calls
--     SpeakStone_RegisterLore(packName, data) like a sound pack registers its clips. Its clips are found like every
--     other (addon.FindSound). No Lore pack: only the zones in ZoneLoreData.lua, and nothing is narrated.
--   * Discovery: a zone, area or dungeon is found the first time you enter it, a boss the first time you target it
--     or pull it. Found places are remembered for the account (SpeakStone_MainDB.loreFound, keyed by clip name).
--   * Narration (on by default, one switch each for zones, areas, dungeons and bosses): a place is told once, when
--     it is first found; an area not within a few minutes of the last area story (loreAreaGap). It waits for silence: never over a quest line, a book or another story, and never in combat (a
--     boss pulled before it was targeted is told once the fight is over).
--   * The Lore window (LoreBook.lua) lists everything, found or not, and plays any story again.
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

local function Found()
    if not SpeakStone_MainDB then return {} end
    SpeakStone_MainDB.loreFound = SpeakStone_MainDB.loreFound or {}
    return SpeakStone_MainDB.loreFound
end

function addon.LoreIsFound(entry)
    return entry ~= nil and Found()[entry.clip] == true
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
                    group = z.region ~= "" and z.region or "Other places", children = {} }
    L.zones[#L.zones + 1] = entry
    L.zoneByMap[entry.map] = entry
    if key then L.zoneByName[key] = L.zoneByName[key] or entry end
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
                            parent = zone }
            zone.children[#zone.children + 1] = entry
            L.areas[#L.areas + 1] = entry
            L.areaIn[zone] = L.areaIn[zone] or {}
            L.areaIn[zone][a.key] = entry
            L.byClip[entry.clip] = entry
        end
    end
    for _, d in ipairs(data.dungeons or {}) do
        local entry = { kind = "dungeon", instance = d.instance, title = d.title, text = d.text, clip = d.clip,
                        group = d.tier or "Dungeons and raids", groupOrder = d.tierOrder or 99, children = {} }
        L.dungeons[#L.dungeons + 1] = entry
        L.dungeonByInstance[d.instance] = entry
        local key = Norm(d.title)
        if key then L.dungeonByName[key] = L.dungeonByName[key] or entry end
        L.byClip[entry.clip] = entry
    end
    for _, b in ipairs(data.bosses or {}) do
        local dungeon = L.dungeonByInstance[b.instance]
        local entry = { kind = "boss", instance = b.instance, encounter = b.encounter, title = b.title, text = b.text,
                        clip = b.clip, parent = dungeon }
        if dungeon then dungeon.children[#dungeon.children + 1] = entry end
        L.bosses[#L.bosses + 1] = entry
        if b.encounter then L.bossByEncounter[b.encounter] = entry end
        L.bossByName[b.instance] = L.bossByName[b.instance] or {}
        local key = Norm(b.title)
        if key then L.bossByName[b.instance][key] = entry end
        L.byClip[entry.clip] = entry
    end
    L.packs = (L.packs or 0) + 1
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
    return key and L.zoneByName[key] or nil
end

function addon.LoreAreaFor(zone, subzoneName)
    local key = Norm(subzoneName)
    local areas = zone and L.areaIn[zone]
    return key and areas and areas[key] or nil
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

local LORE_KIND = { zone = "Zone", area = "Area", dungeon = "Dungeon", boss = "Boss" }
local LORE_ICON = {
    zone = "Interface\\Icons\\INV_Misc_Map_01", area = "Interface\\Icons\\INV_Misc_Map02",
    dungeon = "Interface\\Icons\\INV_Misc_Book_09", boss = "Interface\\Icons\\INV_Misc_Bone_HumanSkull_01",
}
local function LoreWhere(entry)
    local where = entry.parent and entry.parent.title or entry.group
    return (LORE_KIND[entry.kind] or "Story") .. (where and where ~= "" and ("  -  " .. where) or "")
end

function addon.LorePlay(entry, notFound)      -- notFound: a test play, not counted as finding it
    local file, path, duration = addon.LoreClip(entry)
    if not path or not addon.ReplaySound then return false end
    if not notFound then Found()[entry.clip] = true end
    addon.ReplaySound({
        questID = entry.clip, textType = "lore", soundFile = file, soundPath = path, duration = duration,
        npcName = NARRATOR, title = entry.title, text = entry.text,
        -- How the speech bar shows it: the place as the name, the kind and where beside it, the kind's icon.
        loreWhere = LoreWhere(entry), portraitIcon = LORE_ICON[entry.kind] or LORE_ICON.zone,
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

-- One switch per kind (owner 2026-12-05: "the option to turn on and off zones and areas"), all on by default.
local SWITCH = { zone = "loreNarrateZones", area = "loreNarrateAreas", dungeon = "loreNarrateDungeons",
                 boss = "loreNarrateBosses" }
local lastAreaAt

local function NarrateOn(entry)
    local db = SpeakStone_MainDB
    if not db or db.loreNarrate == false then return false end
    if db[SWITCH[entry.kind] or ""] == false then return false end
    -- The zone banner, when on, already offers the zone's story with Listen.
    if entry.kind == "zone" and db.zoneLoreBanner == true then return false end
    return true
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
    if Busy() or InCombat() then return end
    local item = table.remove(pending, 1)
    if item.stillHere and not item.stillHere() then return end
    if item.entry.kind == "area" then
        if AreaTooSoon() then return end
        lastAreaAt = GetTime and GetTime() or 0
    end
    addon.LorePlay(item.entry)
end
L.Drain = Drain

-- First time here: remember it, and queue its story if narration is on and a clip is installed.
-- Returns true when the place was new.
function addon.LoreDiscover(entry, stillHere)
    if not entry or addon.LoreIsFound(entry) then return false end
    Found()[entry.clip] = true
    if addon.LoreBookInvalidate then addon.LoreBookInvalidate() end
    if not NarrateOn(entry) or not addon.LoreClip(entry) then return true end
    if entry.kind == "area" and AreaTooSoon() then return true end
    if #pending >= PENDING_MAX then table.remove(pending, 1) end
    pending[#pending + 1] = { entry = entry, stillHere = stillHere, at = GetTime and GetTime() or 0 }
    Drain()
    if pending[1] and not ticker and C_Timer and C_Timer.NewTicker then
        ticker = C_Timer.NewTicker(1, Drain)
    end
    return true
end

local function Text(fn)
    local ok, v = pcall(fn)
    if ok and type(v) == "string" and not (addon.IsSecret and addon.IsSecret(v)) and v ~= "" then return v end
    return nil
end

local function InstanceID()
    if not (IsInInstance and IsInInstance()) or not GetInstanceInfo then return nil end
    local ok, name, instanceType, _, _, _, _, _, instanceID = pcall(GetInstanceInfo)
    if not ok or (instanceType ~= "party" and instanceType ~= "raid") then return nil end
    return instanceID, name
end

local function CurrentZone()
    local ok, mapID = pcall(C_Map.GetBestMapForUnit, "player")
    return addon.LoreZoneFor(ok and mapID or nil, Text(GetZoneText))
end

function addon.LoreCheckPlace()
    local instanceID, instanceName = InstanceID()
    if instanceID then
        local dungeon = addon.LoreDungeonFor(instanceID, instanceName)
        if dungeon then
            addon.LoreDiscover(dungeon, function() return InstanceID() == instanceID end)
        end
        return
    end
    local zone = CurrentZone()
    if not zone then return end
    addon.LoreDiscover(zone, function() return CurrentZone() == zone end)
    local area = addon.LoreAreaFor(zone, Text(GetSubZoneText))
    if area then
        addon.LoreDiscover(area, function() return addon.LoreAreaFor(CurrentZone(), Text(GetSubZoneText)) == area end)
    end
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
        -- The map is not always known on the loading screen's last frame.
        C_Timer.After(3, addon.LoreCheckPlace)
    else
        -- Let the zone settle: crossing a border fires several of these at once.
        C_Timer.After(1, addon.LoreCheckPlace)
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
