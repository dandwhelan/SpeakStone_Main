local _, addon = ...

-- The speech bar's look: a drop-down on the settings' Speech bar page that opens a list of every look with a picture
-- beside it (owner, 2026-12-29: "cluttered interface, might be better with a drop down and interactive images for each
-- showing it when mouse over"). The picture is the bar itself, borrowed from its place (SpeechFrame.lua SpeechFrameDock),
-- so it moves, lights the words and looks exactly as it will. Pointing at a look shows it; a click picks it.
-- The first-time setup (Tutorial.lua) shows the same list on its Speech bar page, and the bar on its own (UIK.BarStage)
-- where its size, lines and buttons are picked. Since 2027-01-02 the list is also a page of its own in the settings' side menu,
-- "Speech bar looks" (owner: "it looks great, I'd like that on the side menu").

local UIK = addon.UIK

local PLAIN = {
    { key = "small", label = "Small", tooltip = "A small panel in your theme's colours." },
    { key = "large", label = "Large", tooltip = "A bigger panel that can show the whole passage or a TV size." },
}
-- These stand beside the speech bar on the settings' cards; the setup, which has no cards, lists them all (owner,
-- 2026-12-29: the Space crawl "should also be added to the tutorial picker"). sub: a style of the subtitles
-- (Subtitles.lua), not a look of the bar.
local WORDS = {
    { key = "float", label = "Floating", tooltip = "Just the name and the words over the world, with no panel." },
    { key = "subtitles", sub = "bar", label = "Subtitles", tooltip = "The words in a small bar low on the screen, like a film's." },
    { key = "crawl", sub = "crawl", label = "Space crawl",
      tooltip = "Yellow words that drift up and away into the stars, like the start of a space film." },
}
local SAMPLES = { { "quest", "Quest" }, { "gossip", "Gossip" }, { "directions", "Directions" }, { "lore", "Lore" },
    { "boss", "Boss" } }
if not addon.IS_FOREVER then SAMPLES[#SAMPLES + 1] = { "delve", "Delve" } end      -- WoW Forever has no delves
local LIST_W, HEAD, PAD = 158, 20, 12
local IN_GAME = 6            -- seconds the bar stays out of the picture (stage.InGame)

-- all: the subtitles count too, where they are listed.
local function Picked(all)
    if all and SpeakStone_MainDB.showSubtitles then
        return SpeakStone_MainDB.subtitleStyle == "crawl" and "crawl" or "subtitles"
    end
    local bar = SpeakStone_MainDB.speechBar
    if bar == "large" or bar == "float" or addon.SpeechLooks[bar] then return bar end
    return "small"
end

local function Describe(key)
    for _, list in ipairs({ PLAIN, WORDS }) do
        for _, look in ipairs(list) do
            if look.key == key then return look end
        end
    end
    return addon.SpeechLooks[key]
end
addon.SpeechLookName = function() return Describe(Picked()).label end
UIK.PickedLook = Picked

-- A look clicked in a list with the words alone in it: what is shown on screen goes with it, whatever was chosen before.
function UIK.PickLook(key, sub)
    local Modes = addon.SettingModes
    if sub then
        SpeakStone_MainDB.subtitleStyle = sub
        addon.SpeechSettingChanged("subtitleStyle")
        Modes.SetWalkAway("subtitles")
    elseif key == "float" then
        Modes.SetWalkAway("floating")         -- it keeps the bar the player had, to go back to
    else
        SpeakStone_MainDB.speechBar = key
        addon.SpeechSettingChanged("speechBar")
        Modes.SetWalkAway("bar")
    end
    if addon.RefreshSettingChecks then addon.RefreshSettingChecks() end
end

-- Every look under its heading, in the order they are listed.
local function Groups(all)
    local drawn, art = {}, {}
    for _, key in ipairs(addon.SpeechLookOrder) do
        local look = addon.SpeechLooks[key]
        local list = look.cards and art or drawn
        list[#list + 1] = { key = key, label = look.label }
    end
    local groups = { { "Plain", PLAIN }, { "Drawn", drawn }, { "World of Warcraft art", art } }
    if all then table.insert(groups, 2, { "Words only", WORDS }) end
    return groups
end

-- A frame the real bar stands in while it is on show, reading a made-up line. stage.sample: the kind of line;
-- stage.try: a look to wear that is not picked; stage.sub: a style of the subtitles, which stand there instead of the bar.
-- trueSize: every size in proportion, not each as big as it fits; stage.InGame() shows it at its own.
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
    stage.busy.ssRole = false

    -- Out of the picture for a few seconds: at its own place on the screen, as big as it really is, over this window.
    -- Pressed again (or a size picked) meanwhile, it stays longer.
    function stage.InGame()
        if stage.busy:IsShown() and not stage.out then return end       -- a real line has it
        local out = stage.out
        stage.out, stage.hold = GetTime() + IN_GAME, nil
        if stage.sub then
            if not out then addon.PreviewSubtitles() end
        else
            if addon.SpeechFrameDocked() == stage then addon.SpeechFrameDock(nil) end
            addon.SpeechFrameGlimpse(false, stage.sample, IN_GAME + 1)      -- the picture takes it back first
        end
        stage.Follow()
    end

    -- Goes and comes back, so its closing and opening are seen.
    function stage.Replay()
        if stage.busy:IsShown() then return end
        if stage.sub then
            addon.SubtitleHidePreview()
        elseif addon.SpeechFrameDocked() == stage then
            addon.SpeechFrameHidePreview()
        end
        stage.hold = GetTime() + 0.9
    end

    -- Keeps the picture true: a real line takes the bar back at any moment, and the picture returns after it.
    function stage.Follow()
        local _, now = addon.SpeechFrameGet()
        local real = now and not now.preview or addon.activeSound and addon.activeSound.isPlaying
        local host = addon.SpeechFrameDocked()
        if stage.out and (real or GetTime() >= stage.out) then
            stage.out = nil
            if not real then
                addon.SpeechFrameHidePreview()
                addon.SubtitleHidePreview()
                stage.hold = GetTime() + 0.9        -- once it has closed out there
            end
        end
        stage.busy:SetText(stage.out and "It is out in the game, at its real place and size. It comes back here in a moment."
            or "A line is being read. Your changes show on the bar in the game.")
        stage.busy:SetShown((real or stage.out) and true or false)
        if stage.out then return end
        if not real and stage.hold then
            if GetTime() < stage.hold then return end
            stage.hold = nil
        end
        if stage.sub and not real then
            if host == stage then addon.SpeechFrameDock(nil) end
            addon.SubtitleDock(stage, stage.sub, stage.sample)
            return
        end
        addon.SubtitleUndock(stage)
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
        if stage.out then
            addon.SpeechFrameHidePreview()
            addon.SubtitleHidePreview()
        end
        stage.try, stage.hold, stage.out = nil, nil, nil
        if addon.SpeechFrameDocked() == stage then addon.SpeechFrameDock(nil) end
        addon.SpeechFrameTry(nil)
        addon.SubtitleUndock(stage)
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
-- opts: onPick(key, sub); row, head, gap = the height of a row, of a heading, and the room between groups; stageH = the
-- picture's height; all = list the words alone too, which are not looks of the bar (WORDS); note(key) = words after the
-- look's name. list.height is the room it needs.
function UIK.LookList(panel, opts)
    local list = { rows = {}, samples = {} }
    local over                  -- the look pointed at
    local ROW, TITLE, GAP = opts.row or 23, opts.head or HEAD, opts.gap or 5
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
        local picked = Picked(opts.all)
        local key = over or picked
        local look = Describe(key)
        stage.sub, stage.try = look.sub, not look.sub and over or nil
        name:SetText(look.label)
        note:SetText(opts.note and opts.note(key) or "")
        about:SetText(look.tooltip or "")
        -- Sound alone was chosen: none of them is.
        local none = opts.all and addon.SettingModes.WalkAway() == "none"
        for _, row in ipairs(list.rows) do row:SetSelected(row.key == picked and not none) end
        for _, button in ipairs(list.samples) do button:SetSelected(button.key == stage.sample) end
    end

    for _, group in ipairs(Groups(opts.all)) do
        local head = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
        head:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD + 2, y - 4)
        head:SetText(group[1])
        y = y - TITLE
        for _, look in ipairs(group[2]) do
            local row = UIK.Button(panel, look.label, LIST_W, ROW - 2, function()
                opts.onPick(look.key, look.sub)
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
                over = look.key
                list.Refresh()
                stage.Follow()
            end)
            row:HookScript("OnLeave", function()
                if over == look.key then over = nil end
                list.Refresh()                              -- the bar itself follows on the next tick
            end)
            list.rows[#list.rows + 1] = row
            y = y - ROW
        end
        y = y - GAP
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
    -- How much room it takes: the list, or the picture with its buttons.
    list.height = math.max(-y - GAP, 60 + opts.stageH + 26 + math.ceil(#SAMPLES / each) * 26 - (opts.top or -8))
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
