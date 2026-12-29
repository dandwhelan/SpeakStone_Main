local _, addon = ...

-- The speech bar's look: a drop-down on the settings' Speech bar page that opens a list of every look with a picture
-- beside it (owner, 2026-12-29: "cluttered interface, might be better with a drop down and interactive images for each
-- showing it when mouse over"). The picture is the bar itself, borrowed from its place (SpeechFrame.lua SpeechFrameDock),
-- so it moves, lights the words and looks exactly as it will. Pointing at a look shows it; a click picks it.
-- The first-time setup (Tutorial.lua) shows the same list on its Speech bar page, and the bar on its own (UIK.BarStage)
-- where its size, lines and buttons are picked.

local UIK = addon.UIK

local PLAIN = {
    { key = "small", label = "Small", tooltip = "A small panel in your theme's colours. The default." },
    { key = "large", label = "Large", tooltip = "A bigger panel that can show the whole passage or a TV size." },
}
-- Floating stands beside the speech bar on the settings' cards; the setup, which has no cards, lists it with the plain ones.
local FLOATING = { key = "float", label = "Floating", tooltip = "Just the name and the words over the world, with no panel." }
local SAMPLES = { { "quest", "Quest" }, { "gossip", "Gossip" }, { "directions", "Directions" }, { "lore", "Lore" },
    { "boss", "Boss" }, { "delve", "Delve" } }
local LIST_W, HEAD, PAD = 158, 20, 12

local function Picked()
    local bar = SpeakStone_MainDB.speechBar
    if bar == "large" or bar == "float" or addon.SpeechLooks[bar] then return bar end
    return "small"
end

local function Describe(key)
    for _, look in ipairs(PLAIN) do
        if look.key == key then return look end
    end
    return key == "float" and FLOATING or addon.SpeechLooks[key]
end
addon.SpeechLookName = function() return Describe(Picked()).label end

-- Every look under its heading, in the order they are listed.
local function Groups(floating)
    local drawn, art = {}, {}
    for _, key in ipairs(addon.SpeechLookOrder) do
        local look = addon.SpeechLooks[key]
        local list = look.cards and art or drawn
        list[#list + 1] = { key = key, label = look.label }
    end
    local plain = floating and { PLAIN[1], PLAIN[2], FLOATING } or PLAIN
    return { { "Plain", plain }, { "Drawn", drawn }, { "World of Warcraft art", art } }
end

-- A frame the real bar stands in while it is on show, reading a made-up line. stage.sample: the kind of line;
-- stage.try: a look to wear that is not picked. trueSize: as small as the player has it, not as big as it fits.
function UIK.BarStage(parent, trueSize)
    local stage = CreateFrame("Frame", nil, parent)
    stage.trueSize = trueSize
    stage.sample = "quest"
    stage.bg = stage:CreateTexture(nil, "BACKGROUND")
    stage.bg:SetAllPoints()
    stage.bg:SetColorTexture(0.20, 0.25, 0.22, 1)          -- a mid grey-green, as the world behind the bar would be
    stage.border = UIK.MakeBorder(stage)
    stage.busy = stage:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    stage.busy:SetPoint("LEFT", stage, "LEFT", 20, 0)
    stage.busy:SetPoint("RIGHT", stage, "RIGHT", -20, 0)
    stage.busy:SetText("A line is being read. Your changes show on the bar in the game.")
    stage.busy.ssRole = false

    -- Goes and comes back, so its closing and opening are seen.
    function stage.Replay()
        if addon.SpeechFrameDocked() ~= stage or stage.busy:IsShown() then return end
        addon.SpeechFrameHidePreview()
        stage.hold = GetTime() + 0.9
    end

    -- Keeps the picture true: a real line takes the bar back at any moment, and the picture returns after it.
    function stage.Follow()
        local _, now = addon.SpeechFrameGet()
        local real = now and not now.preview or addon.activeSound and addon.activeSound.isPlaying
        local host = addon.SpeechFrameDocked()
        stage.busy:SetShown(real and true or false)
        if not real and stage.hold then
            if GetTime() < stage.hold then return end
            stage.hold = nil
        end
        if not real then
            if host and host ~= stage and host:IsVisible() then return end      -- another window has the bar
            addon.SpeechFrameDock(stage)
            if not now or now.sample ~= stage.sample or now.startedAt and GetTime() - now.startedAt > (now.duration or 24) then
                addon.SpeechFrameHidePreview()
                addon.SpeechSample(stage.sample, true)
            end
        end
        addon.SpeechFrameTry(stage.try)      -- on the bar in its own place while a line is read
    end

    -- The bar back to its own place. Also when the page, the window or the whole interface goes away.
    local function Leave()
        stage.try, stage.hold = nil, nil
        if addon.SpeechFrameDocked() == stage then addon.SpeechFrameDock(nil) end
        addon.SpeechFrameTry(nil)
    end

    local function Paint()
        local edge = addon.MenuTheme().ui.edge
        stage.border:SetColor(edge[1], edge[2], edge[3], 1)
    end
    addon.ThemeRegister(Paint)
    Paint()

    local wait = 0
    stage:SetScript("OnUpdate", function(_, elapsed)
        wait = wait - elapsed
        if wait > 0 then return end
        wait = 0.1
        stage.Follow()
    end)
    stage:SetScript("OnShow", stage.Follow)
    stage:SetScript("OnHide", Leave)
    return stage
end

-- Every look in a list down the left of `panel`, the one pointed at (or picked) shown on its right.
-- opts: onPick(key); row = a row's height; stageH = the picture's height; floating = list Floating too;
-- note(key) = words after the look's name.
function UIK.LookList(panel, opts)
    local list = { rows = {}, samples = {} }
    local over                  -- the look pointed at
    local ROW = opts.row or 23
    local y = opts.top or -8

    local right = PAD + LIST_W + 14
    local name = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    name:SetPoint("TOPLEFT", panel, "TOPLEFT", right, y - 4)
    local note = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    note:SetPoint("LEFT", name, "RIGHT", 10, 0)
    local about = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    about:SetPoint("TOPLEFT", panel, "TOPLEFT", right, y - 28)
    about:SetPoint("RIGHT", panel, "RIGHT", -PAD, 0)
    about:SetHeight(28)
    about:SetJustifyH("LEFT")
    about:SetJustifyV("TOP")

    local stage = UIK.BarStage(panel)
    stage:SetPoint("TOPLEFT", panel, "TOPLEFT", right, y - 60)
    stage:SetPoint("RIGHT", panel, "RIGHT", -PAD, 0)
    stage:SetHeight(opts.stageH)
    list.stage = stage

    function list.Refresh()
        local key = over or Picked()
        local look = Describe(key)
        name:SetText(look.label)
        note:SetText(opts.note and opts.note(key) or "")
        about:SetText(look.tooltip or "")
        for _, row in ipairs(list.rows) do row:SetSelected(row.key == Picked()) end
        for _, button in ipairs(list.samples) do button:SetSelected(button.key == stage.sample) end
    end

    for _, group in ipairs(Groups(opts.floating)) do
        local head = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
        head:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD + 2, y - 4)
        head:SetText(group[1])
        y = y - HEAD
        for _, look in ipairs(group[2]) do
            local row = UIK.Button(panel, look.label, LIST_W, ROW - 2, function()
                opts.onPick(look.key)
                list.Refresh()
            end)
            row:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, y)
            row.label:ClearAllPoints()
            row.label:SetPoint("LEFT", row, "LEFT", 8, 0)
            row.noPressShift = true
            row.quiet = true
            row.Paint()
            row.key = look.key
            row:HookScript("OnEnter", function()
                over, stage.try = look.key, look.key
                list.Refresh()
                stage.Follow()
            end)
            row:HookScript("OnLeave", function()
                if over == look.key then over, stage.try = nil, nil end
                list.Refresh()                              -- the bar itself follows on the next tick
            end)
            list.rows[#list.rows + 1] = row
            y = y - ROW
        end
        y = y - 5
    end

    local kinds = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    kinds:SetPoint("TOPLEFT", stage, "BOTTOMLEFT", 2, -8)
    kinds:SetText("See it with another kind of line:")
    local each = 3
    for i, kind in ipairs(SAMPLES) do
        local w = 112
        local button = UIK.Button(panel, kind[2], w, 22, function()
            stage.sample = kind[1]
            list.Refresh()
            stage.Follow()
        end)
        button:SetPoint("TOPLEFT", stage, "BOTTOMLEFT", (i - 1) % each * (w + 6), -26 - math.floor((i - 1) / each) * 26)
        button.key = kind[1]
        list.samples[i] = button
    end
    panel:HookScript("OnHide", function() over = nil end)
    return list
end

-- window: the settings window, which the open list covers from `left` to its right edge.
-- onPick(key): a look was clicked.
function UIK.LookPicker(parent, width, window, left, onPick)
    local drop = UIK.Button(parent, "", width, 26)
    drop.noPressShift = true
    drop.label:ClearAllPoints()
    drop.label:SetPoint("LEFT", drop, "LEFT", 10, 0)
    drop.label:SetPoint("RIGHT", drop, "RIGHT", -24, 0)
    drop.label:SetJustifyH("LEFT")
    drop.arrow = drop:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    drop.arrow:SetPoint("RIGHT", drop, "RIGHT", -8, 0)
    drop.arrow:SetText("v")

    local panel, list
    local function ShowChoice()
        drop.label:SetText(addon.SpeechLookName())
        if list then list.Refresh() end
    end

    local function Build()
        panel = CreateFrame("Frame", nil, window)
        panel:SetPoint("TOPLEFT", window, "TOPLEFT", left, -40)
        panel:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -10, 28)
        panel:SetFrameLevel(window:GetFrameLevel() + 60)       -- over the page
        panel:EnableMouse(true)
        panel:EnableMouseWheel(true)
        panel:SetScript("OnMouseWheel", function() end)        -- the page behind stays put
        panel:Hide()
        panel.bg = panel:CreateTexture(nil, "BACKGROUND")
        panel.bg:SetAllPoints()
        panel.border = UIK.MakeBorder(panel)
        list = UIK.LookList(panel, {
            stageH = 316,       -- enough for the tallest look at a readable size
            onPick = function(key) onPick(key); ShowChoice() end,
        })
        panel.done = UIK.Button(panel, "Done", 70, 22, function() panel:Hide() end)
        panel.done:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -PAD, -8)

        local function Paint()
            local ui = addon.MenuTheme().ui
            panel.bg:SetColorTexture(ui.panel[1], ui.panel[2], ui.panel[3], 1)
            panel.border:SetColor(ui.edge[1], ui.edge[2], ui.edge[3], 1)
            if addon.ThemeRecolour then addon.ThemeRecolour(panel) end
        end
        addon.ThemeRegister(Paint)
        panel:SetScript("OnShow", function()
            Paint()
            ShowChoice()
            UIK.openMenu = panel        -- the controller (Gamepad.lua) steps into the open list
        end)
        panel:HookScript("OnHide", function()
            panel:Hide()                -- closed with the window: not open again when that is
            ShowChoice()
        end)
    end

    drop:SetScript("OnClick", function()
        if not panel then Build() end
        panel:SetShown(not panel:IsShown())
    end)
    drop:HookScript("OnHide", function() if panel then panel:Hide() end end)
    drop.Refresh = ShowChoice
    function drop:Panel() return panel end
    ShowChoice()
    return drop
end
