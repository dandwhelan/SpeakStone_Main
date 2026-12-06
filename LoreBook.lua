local addonName, addon = ...

-- The Lore window (owner 2026-12-05): every place and boss with a story, in one window. Text only, no pictures.
--
--   Left: a list with two tabs. Places = regions, their zones, and each zone's areas. Dungeons & bosses = expansions,
--   their dungeons and raids, and each one's bosses. A search box filters both. Counts show found / total.
--   Right: the story of the chosen row, with Play / Stop. A place not found yet keeps its story hidden (and silent)
--   until it is, unless the padlock in the top left corner is unlocked.
-- Data, discovery and playback are in Lore.lua; this file is only the window. Open with /sslore or the Lore button in
-- the settings.

local W, H = 920, 580
local LIST_W, ROW_H, ROWS = 380, 22, 21
local PAGE_X = LIST_W + 52
local PAGE_W = W - PAGE_X - 24
local TELLER = "Told by the narrator"
local HIDDEN = "You have not found this place yet. Travel there to hear its story."
local HIDDEN_BOSS = "You have not met this foe yet. Find it to hear its story."

local book, current, ticker
local tab = "places"
local expanded = {}          -- [group name or entry] = true
local rows, flat, offset = {}, {}, 0
local dirty = true

local function UI() return addon.Theme().ui end
local function DB() return SpeakStone_MainDB or {} end
local function ShowAll() return DB().loreShowUndiscovered == true end
local function Found(e) return addon.LoreIsFound and addon.LoreIsFound(e) end
local function Visible(e) return Found(e) or ShowAll() end

function addon.LoreBookInvalidate()
    dirty = true
    if book and book:IsShown() then addon.LoreBookRefresh() end
end

-- --------------------------------------------------------------------------
-- The list
-- --------------------------------------------------------------------------

local function SortByTitle(a, b) return (a.title or "") < (b.title or "") end

-- Groups of top-level entries for the tab: { { name, entries = {...} }, ... } in display order.
local function Groups()
    local L = addon.Lore or { zones = {}, dungeons = {} }
    local source = tab == "places" and L.zones or L.dungeons
    local byName, list = {}, {}
    for _, e in ipairs(source) do
        local g = byName[e.group]
        if not g then
            g = { name = e.group, order = e.groupOrder or 0, entries = {} }
            byName[e.group] = g
            list[#list + 1] = g
        end
        g.entries[#g.entries + 1] = e
    end
    table.sort(list, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        return a.name < b.name
    end)
    for _, g in ipairs(list) do
        if tab == "places" then table.sort(g.entries, SortByTitle) end
    end
    return list
end

local function CountTree(e)
    local found, total = Found(e) and 1 or 0, 1
    for _, c in ipairs(e.children or {}) do
        total = total + 1
        if Found(c) then found = found + 1 end
    end
    return found, total
end

local function Label(e)
    if Visible(e) then return e.title end
    return e.title .. "  |cff808080(not found)|r"
end

local function Build()
    flat = {}
    local query = book.search:GetText():lower():gsub("^%s+", ""):gsub("%s+$", "")
    local groups = Groups()
    if query ~= "" then
        for _, g in ipairs(groups) do
            for _, e in ipairs(g.entries) do
                if e.title:lower():find(query, 1, true) then
                    flat[#flat + 1] = { entry = e, depth = 0, label = Label(e), note = g.name }
                end
                for _, c in ipairs(e.children or {}) do
                    if c.title:lower():find(query, 1, true) then
                        flat[#flat + 1] = { entry = c, depth = 0, label = Label(c), note = e.title }
                    end
                end
            end
        end
        return
    end
    for _, g in ipairs(groups) do
        local gf, gt = 0, 0
        for _, e in ipairs(g.entries) do
            local f, t = CountTree(e)
            gf, gt = gf + f, gt + t
        end
        local open = expanded[g.name] == true
        flat[#flat + 1] = { group = g.name, depth = 0, open = open, label = g.name, count = gf .. "/" .. gt }
        if open then
            for _, e in ipairs(g.entries) do
                local f, t = CountTree(e)
                local hasKids = e.children and #e.children > 0
                local eOpen = hasKids and expanded[e] == true
                flat[#flat + 1] = { entry = e, depth = 1, open = eOpen, toggle = hasKids, label = Label(e),
                                    count = hasKids and (f .. "/" .. t) or nil }
                if eOpen then
                    for _, c in ipairs(e.children) do
                        flat[#flat + 1] = { entry = c, depth = 2, label = Label(c) }
                    end
                end
            end
        end
    end
end

local function PaintRows()
    local ui = UI()
    local maxOffset = math.max(0, #flat - ROWS)
    if offset > maxOffset then offset = maxOffset end
    book.scroll:SetMinMaxValues(0, maxOffset)
    book.scroll:SetShown(maxOffset > 0)
    for i, row in ipairs(rows) do
        local item = flat[offset + i]
        row.item = item
        if item then
            row:Show()
            local marker = (item.group or item.toggle) and (item.open and "- " or "+ ") or "   "
            row.label:SetPoint("LEFT", row, "LEFT", 6 + item.depth * 16, 0)
            row.label:SetText(marker .. item.label)
            row.count:SetText(item.count or (item.note and ("|cff808080" .. item.note .. "|r")) or "")
            local c = item.group and ui.title or ui.text
            row.label:SetTextColor(c[1], c[2], c[3])
            row.count:SetTextColor(ui.dim[1], ui.dim[2], ui.dim[3])
            local sel = item.entry ~= nil and item.entry == current
            row.sel:SetColorTexture(ui.accent[1], ui.accent[2], ui.accent[3], sel and 0.25 or 0)
        else
            row:Hide()
        end
    end
end

-- --------------------------------------------------------------------------
-- The page
-- --------------------------------------------------------------------------

local KIND = { zone = "Zone", area = "Area", dungeon = "Dungeon", boss = "Boss" }

local function PaintPage()
    local e = current
    local ui = UI()
    book.pageTitle:SetTextColor(ui.title[1], ui.title[2], ui.title[3])
    book.kind:SetTextColor(ui.dim[1], ui.dim[2], ui.dim[3])
    book.teller:SetTextColor(ui.dim[1], ui.dim[2], ui.dim[3])
    book.story:SetTextColor(ui.text[1], ui.text[2], ui.text[3])
    if not e then
        book.pageTitle:SetText("Lore")
        book.kind:SetText("")
        book.story:SetText("Choose a place or a boss on the left.")
        book.play:Hide()
        book.teller:Hide()
        return
    end
    book.pageTitle:SetText(e.title)
    local where = e.parent and e.parent.title or e.group
    book.kind:SetText((KIND[e.kind] or "") .. (where and where ~= "" and ("  -  " .. where) or ""))
    local visible = Visible(e)
    book.story:SetText(visible and (e.text or "") or (e.kind == "boss" and HIDDEN_BOSS or HIDDEN))
    local hasClip = visible and addon.LoreClip(e) ~= nil
    book.play:SetShown(hasClip)
    book.teller:SetShown(hasClip)
    book.play:SetText(addon.LoreIsPlaying(e) and "Stop" or "Play")
end

function addon.LoreBookRefresh()
    if not book then return end
    if dirty then
        Build()
        dirty = false
    end
    local L = addon.Lore
    local found, total = 0, 0
    for _, list in ipairs(L and { L.zones, L.areas, L.dungeons, L.bosses } or {}) do
        for _, e in ipairs(list) do
            total = total + 1
            if Found(e) then found = found + 1 end
        end
    end
    book.total:SetText(("Found %d of %d"):format(found, total))
    book.lock.icon:SetTexture(ShowAll() and "Interface\\Buttons\\LockButton-Unlocked-Up"
        or "Interface\\Buttons\\LockButton-Locked-Up")
    book.tabPlaces:SetAlpha(tab == "places" and 1 or 0.6)
    book.tabDungeons:SetAlpha(tab == "dungeons" and 1 or 0.6)
    PaintRows()
    PaintPage()
    if ticker and not addon.LoreIsPlaying(current) then
        ticker:Cancel()
        ticker = nil
    end
end

local function Select(e)
    current = e
    addon.LoreBookRefresh()
end

local function Click(row)
    local item = row.item
    if not item then return end
    if item.group then
        expanded[item.group] = not expanded[item.group] or nil
        dirty = true
    else
        if item.toggle and current == item.entry then
            expanded[item.entry] = not expanded[item.entry] or nil
            dirty = true
        elseif item.toggle then
            expanded[item.entry] = true
            dirty = true
        end
        current = item.entry
    end
    addon.LoreBookRefresh()
end

local function SetTab(name)
    tab = name
    offset = 0
    dirty = true
    book.scroll:SetValue(0)
    addon.LoreBookRefresh()
end

local function MakeBook()
    local UIK = addon.UIK
    book = UIK.Window("SpeakStoneLoreBook", W, H, "Lore")
    tinsert(UISpecialFrames, "SpeakStoneLoreBook")

    book.tabPlaces = UIK.Button(book, "Places", 110, 24, function() SetTab("places") end)
    book.tabPlaces:SetPoint("TOPLEFT", book, "TOPLEFT", 16, -42)
    book.tabDungeons = UIK.Button(book, "Dungeons & bosses", 150, 24, function() SetTab("dungeons") end)
    book.tabDungeons:SetPoint("LEFT", book.tabPlaces, "RIGHT", 6, 0)
    book.total = book:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    book.total:SetPoint("TOPRIGHT", book, "TOPRIGHT", -40, -48)

    book.search = UIK.EditBox(book, LIST_W - 4, "Search places and bosses...")
    book.search:SetPoint("TOPLEFT", book.tabPlaces, "BOTTOMLEFT", 0, -8)
    book.search:HookScript("OnTextChanged", function()
        offset = 0
        dirty = true
        addon.LoreBookRefresh()
    end)
    book.search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)

    -- Lock / unlock (owner 2026-12-05, in place of a "Show undiscovered" tick box that sat on the story title):
    -- a small padlock in the top left corner. Locked = only what you have found; unlocked = every story, to read
    -- and hear. Same saved setting as before (loreShowUndiscovered = unlocked).
    book.lock = CreateFrame("Button", nil, book)
    book.lock:SetSize(22, 22)
    book.lock:SetPoint("TOPLEFT", book, "TOPLEFT", 14, -10)
    book.lock.icon = book.lock:CreateTexture(nil, "ARTWORK")
    book.lock.icon:SetAllPoints()
    book.lock:SetScript("OnClick", function()
        if SpeakStone_MainDB then SpeakStone_MainDB.loreShowUndiscovered = not ShowAll() end
        dirty = true
        addon.LoreBookRefresh()
        if GameTooltip:IsOwned(book.lock) then book.lock:GetScript("OnEnter")(book.lock) end
    end)
    book.lock:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(ShowAll() and "All lore unlocked" or "Lore locked", 1, 0.82, 0)
        GameTooltip:AddLine(ShowAll() and "Every story can be read and heard. Click to show only the places and "
            .. "bosses you have found." or "Only the places and bosses you have found can be read and heard. Click "
            .. "to unlock every story.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    book.lock:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local top = -108
    for i = 1, ROWS do
        local row = CreateFrame("Button", nil, book)
        row:SetSize(LIST_W - 16, ROW_H)
        row:SetPoint("TOPLEFT", book, "TOPLEFT", 16, top - (i - 1) * ROW_H)
        row.sel = row:CreateTexture(nil, "BACKGROUND")
        row.sel:SetAllPoints()
        row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row.label:SetPoint("LEFT", row, "LEFT", 6, 0)
        row.label:SetPoint("RIGHT", row, "RIGHT", -70, 0)
        row.label:SetJustifyH("LEFT")
        row.label:SetWordWrap(false)
        row.count = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        row.count:SetPoint("RIGHT", row, "RIGHT", -4, 0)
        row.count:SetJustifyH("RIGHT")
        row.label.ssRole = false
        row.count.ssRole = false
        row:SetScript("OnClick", Click)
        rows[i] = row
    end
    book.scroll = UIK.VScroll(book, ROWS * ROW_H)
    book.scroll:SetPoint("TOPLEFT", book, "TOPLEFT", LIST_W + 4, top)
    book.scroll:SetScript("OnValueChanged", function(_, v)
        offset = math.floor(v + 0.5)
        PaintRows()
    end)
    book:EnableMouseWheel(true)
    book:SetScript("OnMouseWheel", function(_, delta)
        local _, maxV = book.scroll:GetMinMaxValues()
        book.scroll:SetValue(math.max(0, math.min(maxV, offset - delta * 3)))
    end)

    book.fold = book:CreateTexture(nil, "BORDER")
    book.fold:SetColorTexture(0, 0, 0, 0.18)
    book.fold:SetSize(2, H - 120)
    book.fold:SetPoint("TOPLEFT", book, "TOPLEFT", PAGE_X - 14, -44)

    book.pageTitle = book:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    book.pageTitle:SetPoint("TOPLEFT", book, "TOPLEFT", PAGE_X, -80)
    book.pageTitle:SetWidth(PAGE_W)
    book.pageTitle:SetJustifyH("LEFT")
    book.kind = book:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    book.kind:SetPoint("TOPLEFT", book.pageTitle, "BOTTOMLEFT", 0, -4)
    book.story = book:CreateFontString(nil, "OVERLAY", "GameFontHighlightMedium")
    book.story:SetPoint("TOPLEFT", book.kind, "BOTTOMLEFT", 0, -16)
    book.story:SetWidth(PAGE_W)
    book.story:SetJustifyH("LEFT")
    book.story:SetSpacing(4)
    for _, fs in ipairs({ book.pageTitle, book.kind, book.story, book.total }) do fs.ssRole = false end
    book.play = UIK.Button(book, "Play", 90, 26, function()
        if not current or not Visible(current) then return end
        if addon.LoreIsPlaying(current) then
            addon.LoreStop()
        elseif addon.LorePlay(current) then
            if ticker then ticker:Cancel() end
            ticker = C_Timer.NewTicker(0.5, addon.LoreBookRefresh)
            dirty = true      -- playing a story counts as finding it
        end
        addon.LoreBookRefresh()
    end)
    book.play:SetPoint("BOTTOMLEFT", book, "BOTTOMLEFT", PAGE_X, 24)
    book.teller = book:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    book.teller:SetPoint("LEFT", book.play, "RIGHT", 10, 0)
    book.teller:SetText(TELLER)
    book.teller.ssRole = false

    book:HookScript("OnHide", function()
        if ticker then
            ticker:Cancel()
            ticker = nil
        end
    end)
    if addon.ThemeRegister then addon.ThemeRegister(function() if book:IsShown() then addon.LoreBookRefresh() end end) end
    -- Places in the Journal: the rail of sections docks to this window too (Journal.lua).
    if addon.JournalRailHook then addon.JournalRailHook(book, "lore") end
end

-- The entry for where the player stands: the area, else the zone, else the dungeon.
local function Here()
    local ok, mapID = pcall(C_Map.GetBestMapForUnit, "player")
    local zone = addon.LoreZoneFor and addon.LoreZoneFor(ok and mapID or nil, GetZoneText and GetZoneText())
    if zone then
        local area = addon.LoreAreaFor(zone, GetSubZoneText and GetSubZoneText())
        return area or zone, "places"
    end
    if IsInInstance and IsInInstance() and GetInstanceInfo then
        local okI, name, _, _, _, _, _, _, instanceID = pcall(GetInstanceInfo)
        local d = okI and addon.LoreDungeonFor and addon.LoreDungeonFor(instanceID, name)
        if d then return d, "dungeons" end
    end
    return nil
end

-- Open at an entry (default: where the player stands), with its group and parent opened.
function addon.LoreBookOpen(entry)
    if not addon.Lore or (#addon.Lore.zones == 0 and #addon.Lore.dungeons == 0) then return false end
    if not book then MakeBook() end
    local where
    if entry then
        where = (entry.kind == "dungeon" or entry.kind == "boss") and "dungeons" or "places"
    else
        entry, where = Here()
    end
    if entry then
        tab = where
        local top = entry.parent or entry
        expanded[top.group or ""] = true
        if entry.parent then expanded[entry.parent] = true end
        current = entry
    end
    dirty = true
    book:Show()
    addon.LoreBookRefresh()
    -- Scroll the chosen row into view.
    for i, item in ipairs(flat) do
        if item.entry == current then
            offset = math.max(0, i - math.floor(ROWS / 2))
            book.scroll:SetValue(offset)
            break
        end
    end
    PaintRows()
    if addon.LoreIsPlaying(current) and not ticker then
        ticker = C_Timer.NewTicker(0.5, addon.LoreBookRefresh)
    end
    return true
end

function addon.LoreBookToggle()
    if book and book:IsShown() then
        book:Hide()
    else
        addon.LoreBookOpen()
    end
end

SLASH_SPEAKSTONELORE1, SLASH_SPEAKSTONELORE2 = "/sslore", "/speakstonelore"
SlashCmdList.SPEAKSTONELORE = function() addon.LoreBookToggle() end
