local addonName, addon = ...

-- The Journal's rail: one strip of sections down the left side of whichever Journal window is open, so the
-- quest / greeting / book browser (QuestAudioLibraryUI.lua) and the Lore book (LoreBook.lua) read as one place
-- to find anything voiced. Places is the Lore book; every other section is a section of the browser. Switching
-- between the two windows opens the other where the first one was, so the rail does not jump.

local SECTIONS = {
    { key = "quests",     label = "Quests",     tip = "Every voiced quest, by expansion, zone, quest giver or title." },
    { key = "gossip",     label = "Greetings",  tip = "What NPCs say when you talk to them." },
    { key = "books",      label = "Books",      tip = "Books, letters and plaques, page by page." },
    { key = "places",     label = "Places",     tip = "Stories of the zones, areas, dungeons and bosses you have found (Lore pack)." },
    { key = "favourites", label = "Favourites", tip = "Lines you starred." },
    { key = "recent",     label = "Recent",     tip = "Lines you played lately." },
    { key = "packs",      label = "Packs",      tip = "Which voice packs you have, and which are missing." },
}
addon.JOURNAL_SECTIONS = SECTIONS

local BUTTON_W, BUTTON_H, GAP = 92, 30, 4
local rail, host

local function LoreWindow()
    return rawget(_G, "SpeakStoneLoreBook")
end

local function Shown(w)
    return w ~= nil and w:IsShown()
end

-- Where a window's top-left corner is, as a point another window can be put at.
local function TopLeftOf(w)
    local left, top = w:GetLeft(), w:GetTop()
    if not (left and top) then return nil end
    return { "TOPLEFT", UIParent, "BOTTOMLEFT", left, top }
end

local function CurrentKey()
    if host and host == LoreWindow() then return "places" end
    local journal = addon.JournalWindow and addon.JournalWindow()
    return journal and journal.mode or "quests"
end

local function Paint()
    if not rail then return end
    local ui = addon.Theme().ui
    rail.bg:SetColorTexture(ui.panel[1], ui.panel[2], ui.panel[3], ui.panel[4] or 1)
    rail.border:SetColor(ui.edge[1], ui.edge[2], ui.edge[3], 1)
    local current = CurrentKey()
    for _, b in ipairs(rail.buttons) do
        b:SetSelected(b.key == current)
    end
end
addon.JournalRailRefresh = Paint

-- Go to a section: the Lore book for Places, the browser for everything else.
function addon.JournalGo(key)
    local journal = addon.JournalWindow and addon.JournalWindow()
    local lore = LoreWindow()
    if key == "places" then
        local at = Shown(journal) and TopLeftOf(journal) or nil
        if not (addon.LoreBookOpen and addon.LoreBookOpen()) then
            print("|cff33ff99SpeakStone:|r install the Lore pack to read and hear the stories of places.")
            return false
        end
        lore = LoreWindow()
        if at and lore then
            lore:ClearAllPoints()
            lore:SetPoint(unpack(at))
        end
        if Shown(journal) then journal:Hide() end
    else
        local at = Shown(lore) and TopLeftOf(lore) or nil
        if at and addon.EnsureJournalWindow then
            local j = addon.EnsureJournalWindow()
            if not j:IsShown() then j.ssPlaceAt = at end
        end
        if addon.OpenAudioLibrary then addon.OpenAudioLibrary(key) end
        if Shown(lore) then lore:Hide() end
    end
    Paint()
    return true
end

local function Build()
    local UIK = addon.UIK
    rail = CreateFrame("Frame", "SpeakStoneJournalRail", UIParent)
    rail:SetSize(BUTTON_W + 12, #SECTIONS * (BUTTON_H + GAP) + 32)
    rail:SetFrameStrata("DIALOG")
    rail:EnableMouse(true)
    rail:Hide()
    rail.bg = rail:CreateTexture(nil, "BACKGROUND")
    rail.bg:SetAllPoints()
    rail.border = UIK.MakeBorder(rail)
    rail.title = rail:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    rail.title:SetPoint("TOP", rail, "TOP", 0, -8)
    rail.title:SetText("Journal")
    rail.buttons = {}
    for i, section in ipairs(SECTIONS) do
        local b = UIK.Button(rail, section.label, BUTTON_W, BUTTON_H, function() addon.JournalGo(section.key) end)
        b:SetPoint("TOP", rail, "TOP", 0, -24 - (i - 1) * (BUTTON_H + GAP))
        b.key = section.key
        b:HookScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:AddLine(section.label, 1, 0.82, 0)
            GameTooltip:AddLine(section.tip, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        b:HookScript("OnLeave", function() GameTooltip:Hide() end)
        rail.buttons[i] = b
    end
    if addon.ThemeRegister then addon.ThemeRegister(Paint) end
end

local function Attach(window)
    if not rail then Build() end
    host = window
    rail:ClearAllPoints()
    rail:SetPoint("TOPRIGHT", window, "TOPLEFT", -2, -36)
    rail:SetFrameLevel(math.max(1, (window:GetFrameLevel() or 1)))
    rail:Show()
    Paint()
end

local function Detach(window)
    if host ~= window then return end
    host = nil
    local journal = addon.JournalWindow and addon.JournalWindow()
    local lore = LoreWindow()
    if Shown(journal) then
        Attach(journal)
    elseif Shown(lore) then
        Attach(lore)
    elseif rail then
        rail:Hide()
    end
end

-- Called by each Journal window once it is built: kind is "journal" or "lore".
function addon.JournalRailHook(window, kind)
    if not window or window.ssRailHooked then return end
    window.ssRailHooked = true
    window:HookScript("OnShow", function(self) Attach(self) end)
    window:HookScript("OnHide", function(self) Detach(self) end)
    if kind == "journal" and window.UseRail then window:UseRail(true) end
    if window:IsShown() then Attach(window) end
end

-- Windows built before this file loaded (none in the game: both are built on first open).
if addon.JournalWindow and addon.JournalWindow() then addon.JournalRailHook(addon.JournalWindow(), "journal") end
if LoreWindow() then addon.JournalRailHook(LoreWindow(), "lore") end
