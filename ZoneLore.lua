local addonName, addon = ...

-- Zone lore (owner picks 2026-11-01: the zone-entry banner and the Lore tab in the settings).
--
--   * The banner is OFF by default (zoneLoreBanner). When on, crossing into a zone that has a lore piece tells its
--     story when a clip is installed and nothing else is playing (owner 2026-12-09: "surely it should just play"),
--     else shows a slim banner (with Listen when there is a clip); a zone is announced once, ever (zoneLoreHeard in
--     the saved variables), whether the player listens or not. With the Lore pack, Lore.lua decides instead.
--   * The Lore tab (SpeakStone_Main_Settings.lua) lists the zones, heard or new, and plays or stops any of them at any
--     time, banner on or off.
--   * Audio goes through the normal playback path (addon.ReplaySound), so the speech frame and subtitles show it with
--     the narrator's name. The clip is found like every other (addon.FindSound over the installed packs).
-- The pieces are in ZoneLoreData.lua. Loaded after Subtitles/Harvester so ReplaySound and the theme exist.

local BANNER_SECONDS = 12
local MAX_PARENT_HOPS = 8
local NARRATOR = "Narrator"

local byMap
local function Index()
    if byMap then return byMap end
    byMap = {}
    for _, entry in ipairs(addon.ZoneLoreData or {}) do
        byMap[entry.map] = entry
    end
    return byMap
end

local function Heard()
    if addon.LoreProgress then return addon.LoreProgress("zoneLoreHeard") end     -- Lore.lua: account or character
    if not SpeakStone_MainDB then return {} end
    SpeakStone_MainDB.zoneLoreHeard = SpeakStone_MainDB.zoneLoreHeard or {}
    return SpeakStone_MainDB.zoneLoreHeard
end

function addon.ZoneLoreEnabled()
    return SpeakStone_MainDB ~= nil and SpeakStone_MainDB.zoneLoreBanner == true
end

-- The lore entry for a map, or for the nearest parent map that has one (a district or cave inside the zone).
function addon.ZoneLoreEntryFor(mapID)
    -- The Lore pack's zones (Lore.lua) first: every zone, with its clip.
    local fromPack = addon.LoreZoneFor and addon.LoreZoneFor(mapID)
    if fromPack then return fromPack end
    local index = Index()
    local guard = 0
    while mapID and mapID ~= 0 and guard < MAX_PARENT_HOPS do
        if index[mapID] then return index[mapID] end
        local ok, info = pcall(C_Map.GetMapInfo, mapID)
        mapID = ok and type(info) == "table" and info.parentMapID or nil
        guard = guard + 1
    end
    return nil
end

function addon.ZoneLoreHeard(entry)
    return entry ~= nil and Heard()[entry.map] == true
end

function addon.ZoneLoreMarkHeard(entry)
    if not entry then return end
    if addon.LoreProgressMark then
        addon.LoreProgressMark("zoneLoreHeard", entry.map)
    else
        Heard()[entry.map] = true
    end
end

local function ClipBase(entry)
    return entry.clip or ("zonelore_" .. entry.map)
end

-- file, path, duration -- or nil when no installed pack has the clip.
function addon.ZoneLoreClip(entry)
    if not entry or not addon.FindSound then return nil end
    return addon.FindSound({ ClipBase(entry) })
end

-- Every zone for the Lore tab, in table order.
function addon.ZoneLoreList()
    local list = {}
    for _, entry in ipairs(addon.ZoneLoreData or {}) do
        list[#list + 1] = {
            entry = entry, title = entry.title, text = entry.text, placeholder = entry.placeholder,
            heard = addon.ZoneLoreHeard(entry), hasClip = addon.ZoneLoreClip(entry) ~= nil,
        }
    end
    return list
end

function addon.ZoneLoreIsPlaying(entry)
    local sd = addon.activeSound
    return entry ~= nil and sd ~= nil and sd.questID == ClipBase(entry) and sd.isPlaying == true
end

function addon.ZoneLoreStop(entry)
    local sd = addon.activeSound
    if sd and sd.textType == "lore" and (entry == nil or sd.questID == ClipBase(entry)) then
        addon.StopCurrentSound()
    end
end

-- Play (or restart) a zone's clip. Returns false when no clip is installed.
function addon.ZoneLorePlay(entry)
    local file, path, duration = addon.ZoneLoreClip(entry)
    if not path then return false end
    addon.ZoneLoreMarkHeard(entry)
    local face, faceCoords
    if addon.LoreFaceFor then face, faceCoords = addon.LoreFaceFor(entry) end
    addon.ReplaySound({
        questID = ClipBase(entry), textType = "lore",
        soundFile = file, soundPath = path, duration = duration,
        npcName = NARRATOR, title = entry.title, text = entry.text,
        loreFace = face, loreFaceCoords = faceCoords, loreMap = entry.map,
    })
    return true
end

-- --------------------------------------------------------------------------
-- The banner. Built on first use, so a player who never turns it on pays nothing.
-- --------------------------------------------------------------------------

-- Owner 2026-12-07 ("this terrible interface"): the banner sat on top of the game's own zone name and its story ran
-- over the buttons. It now sits below the zone name, grows to fit, shows the opening of the story (Listen tells all
-- of it) and wears the speech bar's paper when Dialogue UI is installed.
local BANNER_WIDTH = 440
local BANNER_PAD = 16
local BANNER_LINES = 4
local BANNER_CHARS = 240
-- The place's big picture across the top (Lore.lua LoreArtFor), when the game has one.
local BANNER_PICTURE = 130

local banner, bannerTimer

local function PaintBanner()
    if not banner then return end
    local theme = addon.Theme()
    local ui = theme.ui
    local art = addon.ThemeSlice and addon.ThemeSlice(banner, "bar")
    banner.back:SetShown(not art)
    banner.border:SetShown(not art)
    banner.back:SetColorTexture(ui.panel[1], ui.panel[2], ui.panel[3], 0.95)
    banner.border:SetColor(ui.edge[1], ui.edge[2], ui.edge[3], 1)
    banner.kicker:SetTextColor(ui.dim[1], ui.dim[2], ui.dim[3])
    banner.title:SetTextColor(ui.title[1], ui.title[2], ui.title[3])
    banner.text:SetTextColor(ui.text[1], ui.text[2], ui.text[3])
    if addon.ThemeShadow then
        addon.ThemeShadow(banner.kicker, addon.Theme())
        addon.ThemeShadow(banner.title, addon.Theme())
        addon.ThemeShadow(banner.text, addon.Theme())
    end
end

function addon.ZoneLoreHideBanner()
    if bannerTimer then
        bannerTimer:Cancel()
        bannerTimer = nil
    end
    if banner then banner:Hide() end
end

function addon.ZoneLoreBannerShown()
    return banner ~= nil and banner:IsShown() == true
end

-- The opening of a story for the banner: whole sentences up to about BANNER_CHARS letters. Many stories open with the
-- place's own name ("Durotar. Red earth ..."), which the banner already shows as its title.
function addon.ZoneLoreOpening(title, text)
    text = text or ""
    if title and title ~= "" and text:sub(1, #title + 2) == title .. ". " then
        text = text:sub(#title + 3)
    end
    if #text <= BANNER_CHARS then return text end
    local cut
    for stop in text:gmatch("()[%.!?][\"']?%s") do
        if stop > BANNER_CHARS then break end
        cut = stop
    end
    return cut and text:sub(1, cut) or text
end

-- Where the banner opens (owner 2026-12-07, of it sitting mid-screen: "this needs to be moveable ... the first time
-- it appears it should be where speechbar normally goes"): where the player last dragged it, else on the speech bar's
-- spot, top to top, so Listen's story comes up where the banner was.
local function PlaceBanner()
    banner:ClearAllPoints()
    local pos = SpeakStone_MainDB and SpeakStone_MainDB.zoneLoreBannerPos
    if type(pos) == "table" and type(pos[1]) == "string" then
        banner:SetPoint(pos[1], UIParent, pos[2] or pos[1], tonumber(pos[3]) or 0, tonumber(pos[4]) or 0)
        return
    end
    local bar = addon.SpeechFrameAnchor and addon.SpeechFrameAnchor()
    if bar then
        banner:SetPoint("TOP", bar, "TOP", 0, 0)
    else
        banner:SetPoint("TOP", UIParent, "TOP", 0, -110)
    end
end

local function StartTimer()
    if bannerTimer then bannerTimer:Cancel() end
    bannerTimer = C_Timer.NewTimer(BANNER_SECONDS, function()
        bannerTimer = nil
        if banner then banner:Hide() end
    end)
end

local function BuildBanner()
    banner = CreateFrame("Frame", "SpeakStoneZoneLoreBanner", UIParent)
    banner:SetSize(BANNER_WIDTH, 120)
    banner:SetFrameStrata("HIGH")
    banner:SetClampedToScreen(true)
    banner:SetMovable(true)
    banner:EnableMouse(true)
    banner:RegisterForDrag("LeftButton")
    -- Dragged: kept up while it moves, and opened there from now on.
    banner:SetScript("OnDragStart", function(self)
        if bannerTimer then bannerTimer:Cancel() bannerTimer = nil end
        self:StartMoving()
        if addon.UIK and addon.UIK.DragGuidesStart then addon.UIK.DragGuidesStart(self) end
    end)
    banner:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        if addon.UIK and addon.UIK.DragGuidesStop then addon.UIK.DragGuidesStop(self) end
        local point, _, relativePoint, x, y = self:GetPoint(1)
        if SpeakStone_MainDB and point then
            SpeakStone_MainDB.zoneLoreBannerPos = { point, relativePoint, x, y }
        end
        StartTimer()
    end)
    banner:Hide()
    banner.back = banner:CreateTexture(nil, "BACKGROUND")
    banner.back:SetAllPoints()
    banner.border = addon.UIK.MakeBorder(banner)
    banner.picture = banner:CreateTexture(nil, "ARTWORK")
    banner.picture:SetPoint("TOPLEFT", 3, -3)
    banner.picture:SetPoint("TOPRIGHT", -3, -3)
    banner.picture:SetHeight(BANNER_PICTURE)
    banner.picture:Hide()
    banner.kicker = banner:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    banner.kicker:SetPoint("TOPLEFT", BANNER_PAD, -12)
    banner.kicker:SetText("Now entering")
    banner.title = banner:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    banner.title:SetPoint("TOPLEFT", banner.kicker, "BOTTOMLEFT", 0, -3)
    banner.title:SetWidth(BANNER_WIDTH - 2 * BANNER_PAD)
    banner.title:SetJustifyH("LEFT")
    banner.title:SetWordWrap(false)
    banner.text = banner:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    banner.text:SetPoint("TOPLEFT", banner.title, "BOTTOMLEFT", 0, -8)
    banner.text:SetWidth(BANNER_WIDTH - 2 * BANNER_PAD)
    banner.text:SetJustifyH("LEFT")
    banner.text:SetJustifyV("TOP")
    banner.text:SetWordWrap(true)
    if banner.text.SetMaxLines then banner.text:SetMaxLines(BANNER_LINES) end
    banner.listen = addon.UIK.Button(banner, "Listen", 90, 24, function()
        local entry, play = banner.entry, banner.onListen
        addon.ZoneLoreHideBanner()
        if entry then (play or addon.ZoneLorePlay)(entry) end
    end)
    -- Under the story, never over it.
    banner.listen:SetPoint("TOPLEFT", banner.text, "BOTTOMLEFT", 0, -12)
    banner.skip = addon.UIK.Button(banner, "Skip", 70, 24, function() addon.ZoneLoreHideBanner() end)
    banner.skip:SetPoint("LEFT", banner.listen, "RIGHT", 6, 0)
    if addon.ThemeRegister then addon.ThemeRegister(PaintBanner) end
    PaintBanner()
end

-- onListen: how Listen tells the story (the Lore pack's addon.LorePlay; the built-in zones' ZoneLorePlay otherwise).
function addon.ZoneLoreShowBanner(entry, onListen)
    if not banner then BuildBanner() end
    banner.entry, banner.onListen = entry, onListen
    PlaceBanner()
    -- The big picture, a band across the loading screen's middle cut to the banner's shape.
    local wide, aspect
    if addon.LoreArtFor then
        local _
        _, _, wide, aspect = addon.LoreArtFor(entry)
    end
    local top = 0
    if wide then
        banner.picture:SetTexture(wide)
        local strip = (BANNER_WIDTH - 6) / BANNER_PICTURE
        local a = tonumber(aspect) or 16 / 9
        if a < strip then
            local v = a / strip
            banner.picture:SetTexCoord(0, 1, (1 - v) / 2, (1 + v) / 2)
        else
            local u = strip / a
            banner.picture:SetTexCoord((1 - u) / 2, (1 + u) / 2, 0, 1)
        end
        top = BANNER_PICTURE + 4
    end
    banner.picture:SetShown(wide ~= nil)
    banner.kicker:ClearAllPoints()
    banner.kicker:SetPoint("TOPLEFT", BANNER_PAD, -12 - top)
    banner.title:SetText(entry.title)
    banner.text:SetText(addon.ZoneLoreOpening(entry.title, entry.text))
    local hasClip = addon.ZoneLoreClip(entry) ~= nil
    banner.listen:SetShown(hasClip)
    banner.skip:ClearAllPoints()
    if hasClip then
        banner.skip:SetPoint("LEFT", banner.listen, "RIGHT", 6, 0)
        banner.skip:SetText("Skip")
    else
        banner.skip:SetPoint("TOPLEFT", banner.text, "BOTTOMLEFT", 0, -12)
        banner.skip:SetText("Close")
    end
    -- As tall as what it holds: kicker, title, story, buttons.
    local h = top + 12 + (banner.kicker:GetStringHeight() or 10) + 3 + (banner.title:GetStringHeight() or 16) + 8
        + (banner.text:GetStringHeight() or 0) + 12 + 24 + 14
    banner:SetHeight(math.floor(h + 0.5))
    banner:Show()
    StartTimer()
end

-- A zone was entered. Banner off (the default), no lore for the zone, or already announced = nothing happens.
-- With the Lore pack installed, Lore.lua shows the banner instead, in its turn: the zone before the stories inside it.
function addon.ZoneLoreOnZone(mapID)
    if not addon.ZoneLoreEnabled() then return false end
    if addon.Lore and addon.Lore.packs then return false end
    local entry = addon.ZoneLoreEntryFor(mapID)
    if not entry or addon.ZoneLoreHeard(entry) then return false end
    addon.ZoneLoreMarkHeard(entry)
    -- A story to tell is told; over a line already playing it is offered with Listen instead.
    local sd = addon.activeSound
    if addon.ZoneLoreClip(entry) and not (sd and sd.isPlaying) then
        addon.ZoneLorePlay(entry)
    else
        addon.ZoneLoreShowBanner(entry)
    end
    return true
end

local function CheckZone()
    if not addon.ZoneLoreEnabled() then return end
    local ok, mapID = pcall(C_Map.GetBestMapForUnit, "player")
    if ok and mapID then addon.ZoneLoreOnZone(mapID) end
end

local events = CreateFrame("Frame")
events:RegisterEvent("ZONE_CHANGED_NEW_AREA")
events:RegisterEvent("PLAYER_ENTERING_WORLD")   -- logging in or reloading inside a zone fires no zone change
events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_ENTERING_WORLD" then
        -- The map is not always known on the loading screen's last frame.
        C_Timer.After(2, CheckZone)
    else
        CheckZone()
    end
end)
