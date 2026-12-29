local addonName, addon = ...

-- The Journal's rail: its sections, a column inside the window's left edge (owner 2026-12-08: one window, "Build
-- 1 + 2 mix"; before that the rail hung outside whichever of two windows was open, the Journal or the Lore book).
-- Three groups: what is voiced, the lore stories, and the player's own lists. Places and Dungeons are the lore
-- sections (LoreBook.lua draws them); every other section is the browser's own (QuestAudioLibraryUI.lua). Under the
-- sections, how many lore stories have been found.

local SECTIONS = {
    { key = "quests",     label = "Quests",     group = "Voices",
      tip = "Every voiced quest, by expansion, zone, quest giver or title." },
    { key = "gossip",     label = "Greetings",  group = "Voices", tip = "What NPCs say when you talk to them." },
    { key = "books",      label = "Books",      group = "Voices", tip = "Books, letters and plaques, page by page." },
    { key = "places",     label = "Places",     group = "Lore",
      tip = "The stories of zones and their areas (Lore pack). A place's story is yours once you have been there." },
    { key = "dungeons",   label = "Dungeons",   group = "Lore",
      tip = "The stories of dungeons, raids and their bosses (Lore pack)." },
    { key = "favourites", label = "Favourites", group = "Yours", tip = "Lines you starred." },
    { key = "recent",     label = "Recent",     group = "Yours", tip = "Lines you played lately." },
    { key = "packs",      label = "Packs",      group = "Yours", tip = "Which voice packs you have, and which are missing." },
}
addon.JOURNAL_SECTIONS = SECTIONS

local BUTTON_H, GAP, CAPTION_H, GROUP_GAP = 26, 3, 16, 10
local rail

local function Thousands(n)
    local s = tostring(math.floor(n))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (out:gsub("^,", ""))
end

local function Paint()
    if not rail then return end
    local ui = addon.MenuTheme().ui
    local inset, line = ui.inset or ui.panel, ui.divider or ui.edge
    rail.bg:SetColorTexture(inset[1], inset[2], inset[3], (inset[4] or 1) * 0.6)
    rail.line:SetColorTexture(line[1], line[2], line[3], line[4] or 1)
    local journal = addon.JournalWindow and addon.JournalWindow()
    local current = journal and journal.mode or "quests"
    for _, b in ipairs(rail.buttons) do
        b:SetSelected(b.key == current)
    end
    for _, fs in ipairs(rail.captions) do
        fs:SetTextColor(ui.dim[1], ui.dim[2], ui.dim[3])
        if addon.ThemeShadow then addon.ThemeShadow(fs) end
    end
    -- Stories found, of all there are (nothing without lore data).
    local found, total = 0, 0
    if addon.LoreFoundCount then found, total = addon.LoreFoundCount() end
    local meter = total > 0
    rail.meterTitle:SetShown(meter)
    rail.meterText:SetShown(meter)
    rail.meterTrack:SetShown(meter)
    rail.meterFill:SetShown(meter and found > 0)
    if meter then
        rail.meterTitle:SetTextColor(ui.dim[1], ui.dim[2], ui.dim[3])
        rail.meterText:SetTextColor(ui.title[1], ui.title[2], ui.title[3])
        rail.meterText:SetText(Thousands(found) .. " of " .. Thousands(total))
        rail.meterTrack:SetColorTexture(line[1], line[2], line[3], 0.6)
        rail.meterFill:SetColorTexture(ui.accent[1], ui.accent[2], ui.accent[3], 1)
        rail.meterFill:SetWidth(math.max(1, rail.meterWidth * found / total))
        if addon.ThemeShadow then
            addon.ThemeShadow(rail.meterTitle)
            addon.ThemeShadow(rail.meterText)
        end
    end
end
addon.JournalRailRefresh = Paint

-- Go to a section of the Journal, opening the window if it is closed.
function addon.JournalGo(key)
    if not addon.OpenAudioLibrary then return false end
    addon.OpenAudioLibrary(key)
    Paint()
    return true
end

local function Build(window)
    local UIK = addon.UIK
    local area = window.railArea
    local width = (window.RAIL_W or 100) - 4
    rail = CreateFrame("Frame", "SpeakStoneJournalRail", area)
    rail:SetAllPoints(area)
    rail.bg = rail:CreateTexture(nil, "BACKGROUND")
    rail.bg:SetAllPoints()
    rail.line = rail:CreateTexture(nil, "ARTWORK")
    rail.line:SetWidth(1)
    rail.line:SetPoint("TOPRIGHT", rail, "TOPRIGHT", 0, 0)
    rail.line:SetPoint("BOTTOMRIGHT", rail, "BOTTOMRIGHT", 0, 0)
    rail.buttons, rail.captions = {}, {}
    local y, group = -8, nil
    for _, section in ipairs(SECTIONS) do
        if section.group ~= group then
            if group then y = y - GROUP_GAP end
            group = section.group
            local caption = rail:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            caption.ssRole = false
            caption:SetPoint("TOPLEFT", rail, "TOPLEFT", 8, y)
            caption:SetText(group)
            rail.captions[#rail.captions + 1] = caption
            y = y - CAPTION_H
        end
        local b = UIK.Button(rail, section.label, width - 12, BUTTON_H, function() addon.JournalGo(section.key) end)
        b:SetPoint("TOPLEFT", rail, "TOPLEFT", 6, y)
        b.key = section.key
        b:HookScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(window.SECTION_TITLES and window.SECTION_TITLES[section.key] or section.label, 1, 0.82, 0)
            GameTooltip:AddLine(section.tip, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        b:HookScript("OnLeave", function() GameTooltip:Hide() end)
        rail.buttons[#rail.buttons + 1] = b
        y = y - BUTTON_H - GAP
    end
    -- At the rail's foot: how many lore stories have been found.
    rail.meterWidth = width - 16
    rail.meterTrack = rail:CreateTexture(nil, "ARTWORK")
    rail.meterTrack:SetSize(rail.meterWidth, 3)
    rail.meterTrack:SetPoint("BOTTOMLEFT", rail, "BOTTOMLEFT", 8, 10)
    rail.meterFill = rail:CreateTexture(nil, "OVERLAY")
    rail.meterFill:SetHeight(3)
    rail.meterFill:SetPoint("BOTTOMLEFT", rail.meterTrack, "BOTTOMLEFT", 0, 0)
    rail.meterText = rail:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    rail.meterText:SetPoint("BOTTOMLEFT", rail.meterTrack, "TOPLEFT", 0, 5)
    rail.meterTitle = rail:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    rail.meterTitle:SetPoint("BOTTOMLEFT", rail.meterText, "TOPLEFT", 0, 3)
    rail.meterTitle:SetText("Stories found")
    rail.meterText.ssRole, rail.meterTitle.ssRole = false, false
    if addon.ThemeRegister then addon.ThemeRegister(Paint) end
end

-- Called by the Journal window once it is built: the rail goes into its left column and takes over from the tabs.
function addon.JournalRailHook(window)
    if not window or window.ssRailHooked or not window.railArea then return end
    window.ssRailHooked = true
    Build(window)
    if window.UseRail then window:UseRail(true) end
    window:HookScript("OnShow", Paint)
    Paint()
end

-- A window built before this file loaded (not in the game: it is built on first open).
if addon.JournalWindow and addon.JournalWindow() then addon.JournalRailHook(addon.JournalWindow()) end
