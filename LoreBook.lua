local addonName, addon = ...

-- The lore sections of the Journal (owner 2026-12-08: "Build 1 + 2 mix" of the five merge designs,
-- docs/journal_lore_merge_designs_20261208): Places and Dungeons & bosses, drawn inside the Journal window in place
-- of its list and its page. The separate Lore window is gone.
--
--   Left: the search box, Found | Everything, "Where I am", and the tree. Places = regions, their zones, each zone's
--   areas. Dungeons & bosses = expansions, their dungeons and raids, each one's bosses. Counts are found / total.
--   Right: the storybook page of the chosen row: the place's picture as a plate, its name, the story with a drop
--   capital, Play, and "Read on" (this story, then the ones after it in the same zone or dungeon). A place not found
--   yet is an unwritten page: no story, no picture, no Play, until it is found or Everything is chosen (the old
--   padlock's setting, loreShowUndiscovered).
--
-- Data, discovery and the speech bar's lore card are in Lore.lua. QuestAudioLibraryUI.lua gives the frame to draw in
-- (frame.loreHost), plays the clip (frame:PlayLore: read-along, Pause, Stop audio, "Stop the story") and calls
-- LorePanelShow / LorePanelHide. The tree of rows is built when a lore section is shown and dropped when it is left
-- or the Journal closes. Open with /sslore, the rail's Places / Dungeons, or the Lore button in the settings.

-- The host is the Journal's list and page area: 868 x 498 (QuestAudioLibraryUI.lua loreHost).
local LIST_W, ROW_H, ROWS, LIST_TOP = 350, 22, 20, 58
local PAGE_X, PAGE_W, PAGE_H = 376, 492, 498
local MARGIN, FOOT = 24, 46
local PLATE_W, RING, MEDAL = 190, 96, 60
local STORY_W = PAGE_W - 2 * MARGIN - 12
local TELLER = "Told by the narrator"
local HIDDEN = "This page is not written yet. Travel there to hear its story."
local HIDDEN_BOSS = "This page is not written yet. Meet this foe to hear its story."
local EMPTY = "No stories here yet. The SpeakStone Lore pack adds the stories of zones, areas, dungeons, raids and "
    .. "their bosses. It is a free, optional download: /ss > Voice packs has the link."
local CHOOSE = { places = "Choose a place on the left, or press Where I am.",
                 dungeons = "Choose a dungeon, a raid or a boss on the left." }
local TITLES = { places = "Places", dungeons = "Dungeons & bosses" }
local HINTS = { places = "Search zones and areas...", dungeons = "Search dungeons, raids and bosses..." }
-- The page is paper on every theme, as a book's page is (QuestAudioLibraryUI.lua's book view): its own colours.
local PAPER, PAPER_INNER, PAPER_EDGE = { 0.87, 0.79, 0.62 }, { 0.93, 0.87, 0.73 }, { 0.45, 0.32, 0.17 }
local INK, INK_TITLE, INK_DIM = { 0.18, 0.12, 0.05 }, { 0.25, 0.16, 0.06 }, { 0.42, 0.31, 0.17 }
local INK_FAINT, INK_CAP = { 0.58, 0.5, 0.38 }, { 0.5, 0.13, 0.08 }

local panel, journal, current
local tab = "places"
local expanded = {}          -- [group name or entry] = true
local rows, flat, offset = {}, {}, 0
local dirty = true
local counts                 -- { found, total } over every story; nil: count again

local function UI() return addon.Theme().ui end
local function DB() return SpeakStone_MainDB or {} end
local function ShowAll() return DB().loreShowUndiscovered == true end
local function Found(e) return addon.LoreIsFound and addon.LoreIsFound(e) end
local function Visible(e) return Found(e) or ShowAll() end
local function SectionOf(e) return (e.kind == "dungeon" or e.kind == "boss") and "dungeons" or "places" end
local function PlayKey(e) return "l:" .. e.clip end
local function Playing(e) return e ~= nil and journal ~= nil and journal.playKey == PlayKey(e) end
local function Shown() return panel ~= nil and panel:IsShown() end

local function Thousands(n)
    local s = tostring(math.floor(n))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (out:gsub("^,", ""))
end

-- Found and total over every story (the rail's meter and the line under the list).
function addon.LoreFoundCount()
    if not counts then
        local L, found, total = addon.Lore, 0, 0
        for _, list in ipairs(L and { L.zones, L.areas, L.dungeons, L.bosses } or {}) do
            for _, e in ipairs(list) do
                total = total + 1
                if Found(e) then found = found + 1 end
            end
        end
        counts = { found, total }
    end
    return counts[1], counts[2]
end

function addon.LoreBookInvalidate()
    dirty, counts = true, nil
    if Shown() then addon.LoreBookRefresh() end
    if addon.JournalRailRefresh then addon.JournalRailRefresh() end
end

-- Playing a story counts as finding it.
local function MarkFound(e)
    if not SpeakStone_MainDB or Found(e) then return end
    SpeakStone_MainDB.loreFound = SpeakStone_MainDB.loreFound or {}
    SpeakStone_MainDB.loreFound[e.clip] = true
    dirty, counts = true, nil
    if addon.JournalRailRefresh then addon.JournalRailRefresh() end
end

-- --------------------------------------------------------------------------
-- The list
-- --------------------------------------------------------------------------

local function SortByTitle(a, b) return (a.title or "") < (b.title or "") end

-- Groups of top-level entries for the section: { { name, entries = {...} }, ... } in display order.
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
    local query = panel.search:GetText():lower():gsub("^%s+", ""):gsub("%s+$", "")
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
    panel.scroll:SetMinMaxValues(0, maxOffset)
    panel.scroll:SetShown(maxOffset > 0)
    local inset, edge = ui.inset or ui.panel, ui.edge
    panel.list.bg:SetColorTexture(inset[1], inset[2], inset[3], inset[4] or 1)
    panel.list.border:SetColor(edge[1], edge[2], edge[3], 0.6)
    local pick, hover = ui.select or ui.accent, ui.hover or ui.accent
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
            row.sel:SetColorTexture(pick[1], pick[2], pick[3], sel and (pick[4] or 0.3) or 0)
            row.hover:SetColorTexture(hover[1], hover[2], hover[3], hover[4] or 0.15)
            if addon.ThemeShadow then
                addon.ThemeShadow(row.label)
                addon.ThemeShadow(row.count)
            end
        else
            row:Hide()
        end
    end
end

-- The chosen row into view, near the middle of the list.
local function ScrollTo(entry)
    for i, item in ipairs(flat) do
        if item.entry == entry then
            offset = math.max(0, i - math.floor(ROWS / 2))
            panel.scroll:SetValue(offset)
            break
        end
    end
    PaintRows()
end

-- --------------------------------------------------------------------------
-- The page
-- --------------------------------------------------------------------------

local KIND = { zone = "Zone", area = "Area", dungeon = "Dungeon", boss = "Boss" }

-- A story's reading order: the zone or dungeon, then its areas or bosses.
local function Family(e)
    local top = e.parent or e
    local list = { top }
    for _, c in ipairs(top.children or {}) do list[#list + 1] = c end
    return list, top
end

local function Neighbour(e, step)
    for i, x in ipairs((Family(e))) do
        if x == e then return (Family(e))[i + step] end
    end
    return nil
end

-- "Read on": this story and the ones after it in its family that can be read (found, or Everything) and have a clip.
local function ReadOnItems(e)
    local list, top = Family(e)
    local items, from = {}, false
    for _, x in ipairs(list) do
        if x == e then from = true end
        if from and Visible(x) and addon.LoreClip and addon.LoreClip(x) then items[#items + 1] = { lore = x } end
    end
    return items, top
end

-- The page's picture. The plate the speech bar's card uses (a boss on its dungeon's painting with its portrait as a
-- medallion; a dungeon's painting), else the place's big picture cut to the plate's shape (an area shows its
-- zone's), else its round picture. A zone's map plate (the loreZonePlate trial) is drawn from map tiles by the
-- speech bar only: here such a zone keeps its round picture. No art, no picture.
local function PagePicture(e)
    local plate = addon.LorePlateFor and addon.LorePlateFor(e)
    if plate and plate.kind ~= "map" then return plate end
    if not addon.LoreArtFor then return nil end
    local ring, crop, wide, aspect, centre = addon.LoreArtFor(e)
    if wide and addon.LoreScreenPlate then return addon.LoreScreenPlate(wide, aspect, centre) end
    if ring then return { kind = "ring", file = ring, coords = crop } end
    return nil
end

local function Colour(region, c, a)
    region:SetColorTexture(c[1], c[2], c[3], a or 1)
end

-- Draws the picture; returns where the title starts and how tall the picture is.
local function FillPicture(spec)
    local plate, ring = panel.plate, panel.ring
    plate:Hide()
    ring:Hide()
    panel.pictureKind = spec and spec.kind or nil
    panel.motion = nil
    if not spec then return MARGIN, 0 end
    if spec.kind == "ring" then
        ring.picture:SetTexture(spec.file)
        ring.picture:SetTexCoord(unpack(spec.coords or { 0, 1, 0, 1 }))
        Colour(ring.edge, INK_CAP)
        ring.halo:SetColorTexture(0, 0, 0, 0.3)
        ring:Show()
        return MARGIN + RING + 16, RING
    end
    local height = math.floor(PLATE_W / (tonumber(spec.aspect) or addon.LORE_PLATE_ASPECT or 1.17) + 0.5)
    plate:SetSize(PLATE_W, height)
    plate.picture:SetTexture(spec.file)
    plate.picture:SetTexCoord(unpack(spec.coords or { 0, 1, 0, 1 }))
    if (spec.kind == "screen" or spec.moves) and spec.coords then
        -- A loading screen's picture moves while its story plays (MovePicture). Where the run starts comes from
        -- the clip's name, so one place always moves the same way and places vary (as on the speech bar's card).
        local key, h = tostring(current and current.clip or ""), 0
        for i = 1, #key do h = (h * 31 + key:byte(i)) % 1000003 end
        panel.motion = { band = spec.coords, ax = (h % 2 == 0) and 0 or 1,
                         ay = ({ 0.15, 0.5, 0.85 })[math.floor(h / 2) % 3 + 1] }
    end
    -- A loading screen gets a line round it (a painting has its torn frame in the file).
    for _, e in ipairs(plate.edges) do
        Colour(e, PAPER_EDGE)
        e:SetShown(spec.kind ~= "painting")
    end
    local medal = spec.medal
    plate.medal:SetShown(medal ~= nil)
    plate.medalEdge:SetShown(medal ~= nil)
    plate.medalHalo:SetShown(medal ~= nil)
    if medal then
        plate.medal:SetTexture(medal)
        plate.medal:SetTexCoord(unpack(spec.medalCoords or { 0, 1, 0, 1 }))
        Colour(plate.medalEdge, INK_CAP)
        plate.medalHalo:SetColorTexture(0, 0, 0, 0.45)
    end
    plate:Show()
    return MARGIN + PLATE_W + 18, height
end

-- Living painting (owner, 2026-12-08, of a Journal page: "why wasnt this a living portrait?"): what the speech bar's
-- card does with its big picture (SpeechFrame.lua, addon.LoreBannerRect; the setting loreMotion). While the story
-- plays here the view drifts across the loading screen's picture, a slow pan with a gentle zoom out, and comes to
-- rest on the plate's own cut. Still while paused, with nothing playing, and with the setting off. A dungeon's
-- painting has its torn frame in the file, so it stays as it is, as on the card.
local function MovePicture()
    local m = panel and panel.motion
    if not m then return end
    local part = 1
    if DB().loreMotion ~= false and addon.LoreBannerRect and Playing(current) and journal.playStarted
        and (journal.playDuration or 0) > 0 then
        part = math.max(0, math.min(1, (journal:PlayClock() - journal.playStarted) / journal.playDuration))
    end
    if part == m.at then return end
    m.at = part
    if part >= 1 then
        panel.plate.picture:SetTexCoord(unpack(m.band))
    else
        panel.plate.picture:SetTexCoord(addon.LoreBannerRect(m.band, part, m.ax, m.ay))
    end
end

local function Clock(seconds)
    seconds = math.floor((tonumber(seconds) or 0) + 0.5)
    return ("%d:%02d"):format(math.floor(seconds / 60), seconds % 60)
end

local function PaintPage()
    local e = current
    local page = panel.page
    local story = panel.story
    -- On a light theme (Parchment) the window is paper already: the page lies on the same ground as the list and a
    -- quest's page (owner 2026-12-08, of the book page: the pale box "seems weird"). A dark theme keeps the lit page.
    local light = addon.ThemeIsLight ~= nil and addon.ThemeIsLight() == true
    if light then
        local ui = UI()
        local inset, rim = ui.inset or ui.panel, ui.edge
        page.paper:SetColorTexture(inset[1], inset[2], inset[3], inset[4] or 1)
        page.border:SetColor(rim[1], rim[2], rim[3], 0.6)
    else
        Colour(page.paper, PAPER)
        Colour(page.inner, PAPER_INNER)
    end
    page.inner:SetShown(not light)
    page.border:SetShown(light)
    Colour(panel.rule, PAPER_EDGE, 0.45)
    Colour(panel.barTrack, PAPER_EDGE, 0.3)
    Colour(panel.barFill, INK_CAP)
    local visible = e ~= nil and Visible(e)
    local left, pictureH = FillPicture(visible and PagePicture(e) or nil)
    local headW = PAGE_W - left - MARGIN
    panel.title:ClearAllPoints()
    panel.title:SetPoint("TOPLEFT", page, "TOPLEFT", left, -MARGIN)
    panel.title:SetWidth(headW)
    panel.rule:SetWidth(headW)
    panel.barTrack:SetWidth(headW)
    panel.barWidth = headW

    local text
    local dropCap, ink = false, INK_DIM
    local hasClip, length = false, nil
    if not e then
        panel.title:SetText(TITLES[tab] or "Lore")
        panel.kind:SetText("")
        text = #flat == 0 and panel.search:GetText() == "" and EMPTY or CHOOSE[tab]
    else
        panel.title:SetText(e.title)
        local where = e.parent and e.parent.title or e.group
        panel.kind:SetText((e.kindLabel or KIND[e.kind] or "") .. (where and where ~= "" and ("  -  " .. where) or ""))
        if visible then
            text, dropCap, ink = e.text or "", true, INK
            if addon.LoreClip then
                local _, path, duration = addon.LoreClip(e)
                hasClip, length = path ~= nil, duration
            end
        else
            text, ink = e.kind == "boss" and HIDDEN_BOSS or HIDDEN, INK_FAINT
        end
    end
    local titleInk = (e and not visible) and INK_FAINT or INK_TITLE
    panel.title:SetTextColor(titleInk[1], titleInk[2], titleInk[3])
    panel.kind:SetTextColor(INK_DIM[1], INK_DIM[2], INK_DIM[3])
    panel.teller:SetTextColor(INK_DIM[1], INK_DIM[2], INK_DIM[3])

    -- The story: set afresh only when the page turned (a repaint while it is read keeps the lit word).
    local shownKey = (e and e.clip or tab) .. (visible and ":v:" or ":h:") .. text
    if panel.shownKey ~= shownKey then
        panel.shownKey = shownKey
        story:Set(text, dropCap)
        panel.storyScroll:SetVerticalScroll(0)
        panel.storyBar:SetValue(0)
        panel.target = nil
    end
    story:SetInk(ink[1], ink[2], ink[3], INK_CAP[1], INK_CAP[2], INK_CAP[3])
    local playing = Playing(e)
    panel.play:SetShown(hasClip)
    panel.teller:SetShown(hasClip)
    panel.barTrack:SetShown(hasClip)
    panel.barFill:SetShown(hasClip and playing)
    panel.play:SetText(playing and "Stop" or "Play")
    panel.teller:SetText(length and (TELLER .. "\n" .. Clock(length)) or TELLER)

    -- Where the story starts: under the picture or the title block, whichever is taller.
    local headH = math.ceil(panel.title:GetStringHeight() or 20) + 4 + 12 + 9 + (hasClip and 54 or 0)
    local top = MARGIN + math.max(pictureH, headH) + 16
    panel.storyScroll:ClearAllPoints()
    panel.storyScroll:SetPoint("TOPLEFT", page, "TOPLEFT", MARGIN, -top)
    panel.storyScroll:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -(MARGIN + 12), FOOT)
    local viewH = PAGE_H - top - FOOT
    panel.storyChild:SetSize(STORY_W, math.max(10, story.height + 8))
    local range = math.max(0, story.height + 8 - viewH)
    panel.storyRange = range
    panel.storyBar:ClearAllPoints()
    panel.storyBar:SetPoint("TOPRIGHT", page, "TOPRIGHT", -12, -top)
    panel.storyBar:SetHeight(math.max(20, viewH))
    panel.storyBar:SetMinMaxValues(0, range)
    panel.storyBar:SetShown(range > 0)

    -- The read-along (the Journal lights the word being read in whatever readTarget names).
    if journal then
        if e and visible and hasClip and text ~= "" and not text:find("|", 1, true) then
            local key = PlayKey(e)
            if not panel.target or panel.target.key ~= key then
                panel.target = { fs = story.fs, plain = text, key = key, scroll = panel.storyScroll,
                                 child = panel.storyChild, ink = INK, light = true }
            end
            journal.readTarget = panel.target
        else
            journal.readTarget = nil
        end
    end

    -- The foot: the stories before and after this one, and Read on.
    local before, after = e and Neighbour(e, -1) or nil, e and Neighbour(e, 1) or nil
    panel.prev:SetShown(e ~= nil)
    panel.next:SetShown(e ~= nil)
    if before then panel.prev:Enable() else panel.prev:Disable() end
    if after then panel.next:Enable() else panel.next:Disable() end
    panel.prev.other, panel.next.other = before, after
    local reading = journal ~= nil and journal.story ~= nil
    local items = (e and visible) and ReadOnItems(e) or {}
    panel.readOn:SetShown(reading or (hasClip and #items > 1))
    panel.readOn:SetText(reading and "Stop reading" or "Read on")
end

-- For the tests: the page as it is now.
function addon.LorePageNow()
    if not panel then return nil end
    MovePicture()
    return { title = panel.title:GetText(), kind = panel.kind:GetText(), plain = panel.story.plain,
             cap = panel.story.capLen > 0 and panel.story.cap:GetText() or nil,
             lead = panel.story.lead:GetText(), rest = panel.story.rest:GetText(),
             play = panel.play:IsShown(), picture = panel.pictureKind, rows = #flat, tab = tab, entry = current,
             motion = panel.motion and panel.motion.at }
end

function addon.LoreBookRefresh()
    if not Shown() then return end
    if dirty then
        Build()
        dirty = false
    end
    local found, total = addon.LoreFoundCount()
    panel.total:SetText(total > 0 and ("Found %s of %s stories"):format(Thousands(found), Thousands(total)) or "")
    local ui = UI()
    panel.total:SetTextColor(ui.dim[1], ui.dim[2], ui.dim[3])
    if addon.ThemeShadow then addon.ThemeShadow(panel.total) end
    panel.onlyFound:SetSelected(not ShowAll())
    panel.everything:SetSelected(ShowAll())
    PaintRows()
    PaintPage()
end

local function Open(entry)
    local top = entry.parent or entry
    expanded[top.group or ""] = true
    if entry.parent then expanded[entry.parent] = true end
    current = entry
    dirty = true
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

local function Tip(widget, title, body)
    widget:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(type(title) == "function" and title() or title, 1, 0.82, 0)
        local words = type(body) == "function" and body() or body
        if words then GameTooltip:AddLine(words, 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    widget:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

local function Make(host)
    local UIK = addon.UIK
    panel = CreateFrame("Frame", nil, host)
    panel:SetAllPoints(host)

    -- Left: search, the two switches, the tree.
    panel.search = UIK.EditBox(panel, LIST_W, HINTS[tab])
    panel.search:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)
    local searchTimer
    panel.search:HookScript("OnTextChanged", function()
        offset = 0
        dirty = true
        if searchTimer then searchTimer:Cancel() end
        searchTimer = C_Timer.NewTimer(0.15, function()
            searchTimer = nil
            if panel and panel:IsShown() then
                addon.LoreBookRefresh()
            end
        end)
    end)
    panel.search:SetScript("OnEscapePressed", function(self)
        if self:GetText() ~= "" then self:SetText("") else self:ClearFocus() end
    end)
    panel.search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)

    -- Found | Everything (owner 2026-12-05: a padlock on the Lore window; here a switch like the Journal's other
    -- filters). Found = only what you have found; Everything = every story, to read and hear. Same saved setting
    -- as the padlock (loreShowUndiscovered = Everything).
    local function SetAll(all)
        if SpeakStone_MainDB then SpeakStone_MainDB.loreShowUndiscovered = all and true or false end
        dirty = true
        addon.LoreBookRefresh()
    end
    panel.onlyFound = UIK.Button(panel, "Found", 60, 22, function() SetAll(false) end)
    panel.onlyFound:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, -30)
    Tip(panel.onlyFound, "Found", "Only the places and bosses you have found can be read and heard.")
    panel.everything = UIK.Button(panel, "Everything", 84, 22, function() SetAll(true) end)
    panel.everything:SetPoint("LEFT", panel.onlyFound, "RIGHT", 4, 0)
    Tip(panel.everything, "Everything", "Every story can be read and heard, found or not. Playing one counts as finding it.")
    panel.here = UIK.Button(panel, "Where I am", 96, 22, function()
        local entry = Here()
        if not entry then
            print("|cff33ff99SpeakStone:|r there is no story for this place yet.")
            return
        end
        addon.LoreBookOpen(entry)
    end)
    panel.here:SetPoint("TOPRIGHT", panel, "TOPLEFT", LIST_W, -30)
    Tip(panel.here, "Where I am", "Opens the story of the place you are standing in.")

    panel.list = CreateFrame("Frame", nil, panel)
    panel.list:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, -LIST_TOP)
    panel.list:SetSize(LIST_W, ROWS * ROW_H)
    panel.list.bg = panel.list:CreateTexture(nil, "BACKGROUND")
    panel.list.bg:SetAllPoints()
    panel.list.border = UIK.MakeBorder(panel.list)
    for i = 1, ROWS do
        local row = CreateFrame("Button", nil, panel.list)
        row:SetPoint("TOPLEFT", panel.list, "TOPLEFT", 0, -(i - 1) * ROW_H)
        row:SetPoint("TOPRIGHT", panel.list, "TOPRIGHT", 0, -(i - 1) * ROW_H)
        row:SetHeight(ROW_H)
        row.sel = row:CreateTexture(nil, "BACKGROUND")
        row.sel:SetAllPoints()
        row.hover = row:CreateTexture(nil, "HIGHLIGHT")
        row.hover:SetAllPoints()
        row.label = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        row.label:SetPoint("LEFT", row, "LEFT", 6, 0)
        row.label:SetPoint("RIGHT", row, "RIGHT", -70, 0)
        row.label:SetJustifyH("LEFT")
        row.label:SetWordWrap(false)
        row.count = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        row.count:SetPoint("RIGHT", row, "RIGHT", -8, 0)
        row.count:SetJustifyH("RIGHT")
        row.label.ssRole = false
        row.count.ssRole = false
        row:SetScript("OnClick", Click)
        rows[i] = row
    end
    panel.scroll = UIK.VScroll(panel, ROWS * ROW_H)
    panel.scroll:SetPoint("TOPLEFT", panel.list, "TOPRIGHT", 4, 0)
    panel.scroll:SetScript("OnValueChanged", function(_, v)
        offset = math.floor((v or 0) + 0.5)
        PaintRows()
    end)
    local function Wheel(_, delta)
        local _, maxV = panel.scroll:GetMinMaxValues()
        panel.scroll:SetValue(math.max(0, math.min(maxV or 0, offset - delta * 3)))
    end
    panel.list:EnableMouseWheel(true)
    panel.list:SetScript("OnMouseWheel", Wheel)
    for _, row in ipairs(rows) do
        row:EnableMouseWheel(true)
        row:SetScript("OnMouseWheel", Wheel)
    end
    -- Under the list, where the other sections count their rows.
    panel.total = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    panel.total:SetPoint("TOPLEFT", panel, "BOTTOMLEFT", 2, -12)
    panel.total.ssRole = false

    -- Right: the storybook page.
    local page = CreateFrame("Frame", nil, panel)
    page:SetPoint("TOPLEFT", panel, "TOPLEFT", PAGE_X, 0)
    page:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", 0, 0)
    panel.page = page
    page.paper = page:CreateTexture(nil, "BACKGROUND")
    page.paper:SetAllPoints()
    page.inner = page:CreateTexture(nil, "BORDER")
    page.inner:SetPoint("TOPLEFT", 6, -6)
    page.inner:SetPoint("BOTTOMRIGHT", -6, 6)
    page.border = UIK.MakeBorder(page)

    local function Round(parent, layer, sub, size, point, x, y)
        local t = parent:CreateTexture(nil, layer, nil, sub)
        t:SetSize(size, size)
        t:SetPoint("CENTER", parent, point, x, y)
        if parent.CreateMaskTexture then
            local m = parent:CreateMaskTexture()
            m:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            m:SetAllPoints(t)
            t:AddMaskTexture(m)
        end
        return t
    end
    -- The plate: a painting or a loading screen, with the boss's portrait as a medallion in its corner.
    local plate = CreateFrame("Frame", nil, page)
    plate:SetPoint("TOPLEFT", page, "TOPLEFT", MARGIN, -MARGIN)
    plate:SetSize(PLATE_W, PLATE_W)
    plate.picture = plate:CreateTexture(nil, "ARTWORK")
    plate.picture:SetAllPoints(plate)
    -- Drawn between pixels, so the moving picture glides instead of stepping.
    if plate.picture.SetSnapToPixelGrid then plate.picture:SetSnapToPixelGrid(false) end
    if plate.picture.SetTexelSnappingBias then plate.picture:SetTexelSnappingBias(0) end
    plate.edges = {}
    for i, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
        local e = plate:CreateTexture(nil, "OVERLAY")
        if i <= 2 then
            e:SetPoint(side .. "LEFT", plate, side .. "LEFT", -2, i == 1 and 2 or -2)
            e:SetPoint(side .. "RIGHT", plate, side .. "RIGHT", 2, i == 1 and 2 or -2)
            e:SetHeight(2)
        else
            e:SetPoint("TOP" .. side, plate, "TOP" .. side, i == 3 and -2 or 2, 2)
            e:SetPoint("BOTTOM" .. side, plate, "BOTTOM" .. side, i == 3 and -2 or 2, -2)
            e:SetWidth(2)
        end
        plate.edges[i] = e
    end
    plate.medalHalo = Round(plate, "OVERLAY", 0, MEDAL + 6, "BOTTOMRIGHT", -MEDAL / 2 + 4, MEDAL / 2 - 4)
    plate.medalEdge = Round(plate, "OVERLAY", 1, MEDAL, "BOTTOMRIGHT", -MEDAL / 2 + 4, MEDAL / 2 - 4)
    plate.medal = Round(plate, "OVERLAY", 2, MEDAL - 6, "BOTTOMRIGHT", -MEDAL / 2 + 4, MEDAL / 2 - 4)
    plate:Hide()
    panel.plate = plate
    -- The round picture, for a place whose only art is its small one.
    local ring = CreateFrame("Frame", nil, page)
    ring:SetPoint("TOPLEFT", page, "TOPLEFT", MARGIN, -MARGIN)
    ring:SetSize(RING, RING)
    ring.halo = Round(ring, "ARTWORK", 0, RING + 4, "CENTER", 0, 0)
    ring.edge = Round(ring, "ARTWORK", 1, RING, "CENTER", 0, 0)
    ring.picture = Round(ring, "ARTWORK", 2, RING - 6, "CENTER", 0, 0)
    ring:Hide()
    panel.ring = ring

    panel.title = page:CreateFontString(nil, "OVERLAY", "QuestTitleFontBlackShadow")
    panel.title:SetJustifyH("LEFT")
    panel.title:SetJustifyV("TOP")
    panel.title:SetWordWrap(true)
    if panel.title.SetMaxLines then panel.title:SetMaxLines(3) end
    panel.kind = page:CreateFontString(nil, "OVERLAY", "GameFontBlackSmall")
    panel.kind:SetPoint("TOPLEFT", panel.title, "BOTTOMLEFT", 0, -4)
    panel.kind:SetJustifyH("LEFT")
    panel.rule = page:CreateTexture(nil, "ARTWORK")
    panel.rule:SetHeight(1)
    panel.rule:SetPoint("TOPLEFT", panel.kind, "BOTTOMLEFT", 0, -8)
    panel.play = UIK.Button(page, "Play", 84, 26, function()
        local e = current
        if not e or not Visible(e) or not journal then return end
        if Playing(e) then
            journal:StopAudio()
            return
        end
        if journal:PlayLore(e) then MarkFound(e) end
        addon.LoreBookRefresh()
    end)
    panel.play:SetPoint("TOPLEFT", panel.rule, "BOTTOMLEFT", 0, -10)
    panel.teller = page:CreateFontString(nil, "OVERLAY", "GameFontBlackSmall")
    panel.teller:SetPoint("LEFT", panel.play, "RIGHT", 10, 0)
    panel.teller:SetJustifyH("LEFT")
    panel.teller:SetText(TELLER)
    panel.barTrack = page:CreateTexture(nil, "ARTWORK")
    panel.barTrack:SetHeight(3)
    panel.barTrack:SetPoint("TOPLEFT", panel.play, "BOTTOMLEFT", 0, -9)
    panel.barFill = page:CreateTexture(nil, "OVERLAY")
    panel.barFill:SetHeight(3)
    panel.barFill:SetPoint("TOPLEFT", panel.barTrack, "TOPLEFT", 0, 0)
    for _, fs in ipairs({ panel.title, panel.kind, panel.teller }) do fs.ssRole = false end

    -- The story, scrolled by the wheel or the bar; the read-along keeps the word being read in view.
    panel.storyScroll = CreateFrame("ScrollFrame", nil, page)
    panel.storyChild = CreateFrame("Frame", nil, panel.storyScroll)
    panel.storyChild:SetSize(STORY_W, 10)
    panel.storyScroll:SetScrollChild(panel.storyChild)
    panel.story = UIK.StoryText(panel.storyChild, STORY_W, "QuestFont", 3)
    panel.storyBar = UIK.VScroll(page, 100)
    panel.storyBar:SetScript("OnValueChanged", function(_, v)
        panel.storyScroll:SetVerticalScroll(math.max(0, math.min(panel.storyRange or 0, v or 0)))
    end)
    panel.storyScroll:EnableMouseWheel(true)
    panel.storyScroll:SetScript("OnMouseWheel", function(_, delta)
        panel.storyBar:SetValue(math.max(0, math.min(panel.storyRange or 0, (panel.storyBar:GetValue() or 0) - delta * 40)))
    end)

    -- The foot: turn to the story before or after, or read on through them.
    local function Turn(button)
        if button.other then
            Open(button.other)
            addon.LoreBookRefresh()
            ScrollTo(button.other)
        end
    end
    panel.prev = UIK.Button(page, "< Previous", 96, 24, Turn)
    panel.prev:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 16, 14)
    Tip(panel.prev, function() return panel.prev.other and panel.prev.other.title or "The first page" end)
    panel.next = UIK.Button(page, "Next >", 96, 24, Turn)
    panel.next:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -16, 14)
    Tip(panel.next, function() return panel.next.other and panel.next.other.title or "The last page" end)
    panel.readOn = UIK.Button(page, "Read on", 120, 24, function()
        if not journal then return end
        if journal.story then
            journal:StopAudio()
            return
        end
        local items, top = ReadOnItems(current)
        if #items > 0 then journal:PlayStory(items, top.title) end
    end)
    panel.readOn:SetPoint("BOTTOM", page, "BOTTOM", 0, 14)
    Tip(panel.readOn, "Read on", function()
        local top = current and (current.parent or current)
        return "Reads this story, then the ones after it" .. (top and (" in " .. top.title) or "") .. ", page after page."
    end)

    -- The bar under Play fills as the story is read, and the story's scroll bar follows the read-along.
    local acc = 0
    panel:SetScript("OnUpdate", function(_, dt)
        MovePicture()
        acc = acc + (dt or 0)
        if acc < 0.1 then return end
        acc = 0
        local e, part = current, 0
        if Playing(e) and journal.playStarted and (journal.playDuration or 0) > 0 then
            part = math.max(0, math.min(1, (journal:PlayClock() - journal.playStarted) / journal.playDuration))
        end
        panel.barFill:SetWidth(math.max(1, part * (panel.barWidth or 100)))
        if part > 0 and (panel.storyRange or 0) > 0 then
            local at = panel.storyScroll:GetVerticalScroll() or 0
            if math.abs(at - (panel.storyBar:GetValue() or 0)) > 1 then panel.storyBar:SetValue(at) end
        end
    end)
    if addon.ThemeRegister then addon.ThemeRegister(function() if Shown() then addon.LoreBookRefresh() end end) end
end

-- --------------------------------------------------------------------------
-- Shown and hidden by the Journal
-- --------------------------------------------------------------------------

-- The Journal turned to a lore section ("places" or "dungeons"): build its list and show it.
function addon.LorePanelShow(host, section, journalFrame)
    if not host then return end
    if not panel then Make(host) end
    journal = journalFrame or journal
    if section ~= tab then
        tab = section
        offset = 0
        panel.scroll:SetValue(0)
    end
    if current and SectionOf(current) ~= tab then current = nil end
    panel.search:SetHint(HINTS[tab] or "")
    dirty = true
    panel:Show()
    addon.LoreBookRefresh()
end

-- The Journal left the lore sections or closed: the rows are dropped (built again when a section is shown).
function addon.LorePanelHide()
    if not panel then return end
    panel:Hide()
    flat = {}
    dirty = true
    for _, row in ipairs(rows) do row.item = nil end
    if journal and journal.readTarget == panel.target then journal.readTarget = nil end
end

-- The story a "Read on" run has reached (QuestAudioLibraryUI.lua StoryStep): its page, found.
function addon.LoreBookShowEntry(entry)
    if not entry then return end
    MarkFound(entry)
    Open(entry)
    if Shown() then
        addon.LoreBookRefresh()
        ScrollTo(entry)
    end
end

-- Open the Journal at an entry's page (default: where the player stands), with its group and parent opened.
-- False when the Journal is not there, or there is no lore at all.
function addon.LoreBookOpen(entry)
    local where
    if entry then
        where = SectionOf(entry)
    else
        entry, where = Here()
    end
    if entry then Open(entry) end
    where = where or tab
    if not addon.JournalGo or addon.JournalGo(where) == false then return false end
    if not Shown() then return false end
    dirty = true
    addon.LoreBookRefresh()
    if entry then ScrollTo(entry) end
    local L = addon.Lore
    return L ~= nil and (#L.zones > 0 or #L.dungeons > 0)
end

function addon.LoreBookToggle()
    local window = addon.JournalWindow and addon.JournalWindow()
    if window and window:IsShown() and (window.mode == "places" or window.mode == "dungeons") then
        window:Hide()
    else
        addon.LoreBookOpen()
    end
end

SLASH_SPEAKSTONELORE1, SLASH_SPEAKSTONELORE2 = "/sslore", "/speakstonelore"
SlashCmdList.SPEAKSTONELORE = function() addon.LoreBookToggle() end
