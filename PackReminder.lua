-- The window that names the SpeakStone packs a player does not have (owner, 2027-01-02: "remind people of add-on packs
-- that they are missing ... an option on the window to say OK, and then another option to say don't show me again").
-- Retail and WoW Forever alike; each names its own packs only.
--   OK (the X, Escape, or opening another SpeakStone window): it may come back, at the earliest a day later.
--   Don't show me again: kept away until a new pack is out. An add-on cannot look online, so the packs there are ship in
--   the base add-on (addon.EXPECTED_PACK_FAMILIES, SpeakStone_Main_Settings.lua). The button saves the names that list
--   held; only a pack that is not among them, and that the player lacks, brings the window back. A new version of a
--   pack keeps its name, so it never does.
-- Saved: packReminderAt (when it last came up), packReminderKnown (the names, nil until the button is pressed).
-- Asked at login by PackPrompts.lua, after the older one-off messages and never at the same login as one of them.
local addonName, addon = ...

local WIDTH = 560
local EDGE = 30
local AGAIN_AFTER = 24 * 60 * 60        -- OK: not before a day has passed; every /reload counts as a login
local RETRY, TRIES = 10, 30             -- a fight or another window in the way: look again every 10 s, for 5 minutes
local CURSEFORGE_URL = "https://www.curseforge.com/members/dandwhelan/projects"

local frame, waiting

local function DB() return SpeakStone_MainDB end

-- --------------------------------------------------------------------------
-- Which packs are missing
-- --------------------------------------------------------------------------

-- On this PC in any state: playing, switched off in the AddOns list, or held back by the game as out of date (the day of
-- a game patch). Only a pack the game does not have at all is missing.
local function Installed(pack)
    if addon.soundSources and addon.soundSources[pack] then return true end
    local info = C_AddOns and C_AddOns.GetAddOnInfo
    if not info then return false end
    local ok, name, _, _, loadable, reason = pcall(info, pack)
    if not ok or name == nil then return false end
    return loadable == true or (reason ~= nil and reason ~= "MISSING")
end

-- What a pack holds, and its name without "SpeakStone" in front.
local function Describe(pack, short)
    if short:find("Lore$") then return "stories", "Lore" end
    local part = short:match("_Part(%d+)$")
    part = part and (" Part " .. part) or ""
    if short:find("^Chatter") then return "greetings", "Chatter" .. part end
    local name = addon.GuideExpansionOf and addon.GuideExpansionOf(pack) or short:gsub("_Part%d+$", ""):gsub("_", " ")
    return "quests", name .. part
end

-- Every pack of the game being played: { pack = folder, kind, label }, in the list's order.
local function PackList()
    local prefix = addon.IS_FOREVER and "SpeakStone_Forever_" or "SpeakStone_Pack_"
    local list = {}
    for _, family in ipairs(addon.EXPECTED_PACK_FAMILIES or {}) do
        if family.prefix == prefix then
            for _, shorts in ipairs({ family.packs, family.optional or {} }) do
                for _, short in ipairs(shorts) do
                    local kind, label = Describe(prefix .. short, short)
                    list[#list + 1] = { pack = prefix .. short, kind = kind, label = label }
                end
            end
        end
    end
    return list
end

-- The ones this player lacks. isNew: came out after "Don't show me again" was pressed.
function addon.MissingPackList()
    local known = DB() and DB().packReminderKnown
    local missing = {}
    for _, row in ipairs(PackList()) do
        if not Installed(row.pack) then
            row.isNew = type(known) == "table" and not known[row.pack]
            missing[#missing + 1] = row
        end
    end
    return missing
end

-- --------------------------------------------------------------------------
-- The window
-- --------------------------------------------------------------------------
-- Books: in Chatter for retail, in Audio Pack 3 for Forever.
local KINDS = {
    { "new", "New" },
    { "quests", addon.IS_FOREVER and "Quests and books" or "Quests" },
    { "greetings", addon.IS_FOREVER and "Greetings" or "Greetings and books" },
    { "stories", "Stories (optional)" },
}

-- The list as the window shows it, one line for each kind of pack, and whether one of them is new.
function addon.PackReminderText(missing)
    local byKind, lines = {}, {}
    for _, row in ipairs(missing) do
        local kind = row.isNew and "new" or row.kind
        byKind[kind] = byKind[kind] or {}
        table.insert(byKind[kind], row.label)
    end
    for _, kind in ipairs(KINDS) do
        local names = byKind[kind[1]]
        if names then
            lines[#lines + 1] = addon.MenuTheme().titleCode .. kind[2] .. ":|r " .. table.concat(names, ", ")
        end
    end
    return table.concat(lines, "\n"), byKind.new ~= nil
end

-- The text, and the window as tall as its text needs.
local function Fill()
    local list, isNew = addon.PackReminderText(frame.missing)
    frame.head:SetText(isNew and "A new SpeakStone pack is out" or "You are missing some SpeakStone packs")
    frame.lead:SetText("These packs are not installed, so their lines stay silent:")
    frame.list:SetText(list)
    frame.get:SetText("Download them from CurseForge, or wherever you get your add-ons. This is the CurseForge page "
        .. "(click it, then Ctrl+C to copy):")
    frame.foot:SetText("\"Don't show me again\" keeps this away until a new SpeakStone pack comes out. "
        .. "What is missing is always listed in /ss > Voice packs.\n"
        .. "Unofficial; not affiliated with Blizzard Entertainment.")
    local height = 46 + 10 + 14 + 14 + 6 + 28 + 14 + 16 + 28 + 16
    for _, text in ipairs({ frame.head, frame.lead, frame.list, frame.get, frame.foot }) do
        height = height + text:GetStringHeight()
    end
    frame:SetHeight(math.ceil(height))
end

local function DontShowAgain()
    local db = DB()
    if not frame.preview and db then
        db.packReminderKnown = {}
        for _, row in ipairs(PackList()) do db.packReminderKnown[row.pack] = true end
        -- The older one-off messages name packs too: none of them comes after this.
        db.audioPackPromptShown, db.audioPack3BooksPromptShown, db.lorePackNewsShown = true, true, true
    end
    frame:Hide()
end

local function Build()
    frame = addon.UIK.Window("SpeakStonePackReminderFrame", WIDTH, 320, "SpeakStone voice packs")
    tinsert(UISpecialFrames, "SpeakStonePackReminderFrame")

    local function Text(template, above, gap)
        local text = frame:CreateFontString(nil, "ARTWORK", template)
        text:SetWidth(WIDTH - 2 * EDGE)
        text:SetJustifyH("LEFT")
        text:SetJustifyV("TOP")
        text:SetSpacing(3)
        if above then
            text:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -gap)
        else
            text:SetPoint("TOPLEFT", frame, "TOPLEFT", EDGE, -46)
        end
        return text
    end
    frame.head = Text("GameFontNormalLarge")
    frame.lead = Text("GameFontHighlight", frame.head, 10)
    frame.list = Text("GameFontHighlight", frame.lead, 14)
    frame.get = Text("GameFontHighlight", frame.list, 14)
    frame.link = addon.UIK.CopyBox(frame, CURSEFORGE_URL, WIDTH - 2 * EDGE - 12)
    frame.link:SetPoint("TOPLEFT", frame.get, "BOTTOMLEFT", 6, -6)
    frame.foot = Text("GameFontDisableSmall")
    frame.foot:ClearAllPoints()
    frame.foot:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", EDGE, 16 + 28 + 16)

    frame.ok = addon.UIK.Button(frame, "OK", 120, 28, function() frame:Hide() end)
    frame.ok:SetPoint("BOTTOMRIGHT", -24, 16)
    frame.ok:SetSelected(true)
    frame.never = addon.UIK.Button(frame, "Don't show me again", 170, 28, DontShowAgain)
    frame.never:SetPoint("BOTTOMLEFT", 24, 16)

    addon.ThemeRegister(function() if frame:IsShown() then Fill() end end)
    if addon.GamepadNav then
        frame.nav = addon.GamepadNav(frame, {
            start = function() return frame.ok end,
            back = function() frame:Hide() end,
            close = function() frame:Hide() end,
            placeLegend = function(legend)
                legend:SetPoint("CENTER", frame, "BOTTOMLEFT", (24 + 170 + WIDTH - 24 - 120) / 2, 30)
            end,
        })
    end
end

local function Open(missing, preview)
    if not frame then Build() end
    frame.missing, frame.preview = missing, preview
    -- Painted first (a theme has its own font), then sized, then shown: the opening effect takes the window's size.
    frame.Paint()
    Fill()
    frame:Show()
end

function addon.PackReminderShown()
    return frame ~= nil and frame:IsShown()
end

-- Another SpeakStone window opens (UIKit.lua): this one gives way, as if OK was pressed.
function addon.PackReminderYield(window)
    if window ~= frame and addon.PackReminderShown() then frame:Hide() end
end

-- /ss packs preview: the window as a player without Lore and Chatter sees it. Its buttons save nothing.
function addon.PreviewPackReminder()
    local sample = {}
    for _, row in ipairs(PackList()) do
        if row.kind ~= "quests" then sample[#sample + 1] = row end
    end
    Open(sample, true)
end

-- --------------------------------------------------------------------------
-- When it comes up
-- --------------------------------------------------------------------------

-- A fight, a hidden interface (a film, a loading screen), one of our windows or any of the game's pop-up questions.
local function Busy()
    if InCombatLockdown() or not UIParent:IsShown() then return true end
    for _, window in ipairs(addon.UIK.windows or {}) do
        if window ~= frame and window:IsShown() then return true end
    end
    for i = 1, 4 do
        local popup = _G["StaticPopup" .. i]
        if popup and popup:IsShown() then return true end
    end
    return false
end

-- The packs to name now, or nil: none missing, asked less than a day ago, or nothing new since "Don't show me again".
local function Due()
    local db = DB()
    if not db then return nil end
    local missing = addon.MissingPackList()
    if #missing == 0 then return nil end
    if type(db.packReminderKnown) == "table" then
        local anyNew = false
        for _, row in ipairs(missing) do anyNew = anyNew or row.isNew end
        if not anyNew then return nil end
    end
    local last, now = tonumber(db.packReminderAt), time()
    -- A time ahead of the clock (the clock was put back) holds nothing up.
    if last and last <= now and now - last < AGAIN_AFTER then return nil end
    return missing
end

-- True when it came up, or will as soon as nothing is in its way.
function addon.MaybeShowPackReminder(try)
    if waiting and not try then return true end
    waiting = false
    local missing = Due()
    if not missing then return false end
    if Busy() then
        try = (try or 0) + 1
        if try > TRIES then return false end
        waiting = true
        C_Timer.After(RETRY, function() addon.MaybeShowPackReminder(try) end)
        return true
    end
    DB().packReminderAt = time()
    Open(missing)
    return true
end
