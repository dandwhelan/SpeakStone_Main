local _, addon = ...

-- The speech bar's look: a drop-down on the settings' On screen page that opens a list of every look with a picture
-- beside it (owner, 2026-12-29: "cluttered interface, might be better with a drop down and interactive images for each
-- showing it when mouse over"). The picture is the bar itself, borrowed from its place (SpeechFrame.lua SpeechFrameDock),
-- so it moves, lights the words and looks exactly as it will. Pointing at a look shows it; a click picks it.

local UIK = addon.UIK

local PLAIN = {
    { key = "small", label = "Small", tooltip = "A small panel in your theme's colours. The default." },
    { key = "large", label = "Large", tooltip = "A bigger panel that can show the whole passage or a TV size." },
}
local SAMPLES = { { "quest", "Quest" }, { "gossip", "Gossip" }, { "directions", "Directions" }, { "lore", "Lore" },
    { "boss", "Boss" }, { "delve", "Delve" } }
local LIST_W, ROW, HEAD, PAD = 158, 23, 20, 12
-- The height the picture asks for its window: enough for the tallest look at a readable size.
local STAGE_H = 316

local function Picked()
    local bar = SpeakStone_MainDB.speechBar
    if bar == "large" or addon.SpeechLooks[bar] then return bar end
    return "small"
end

local function Describe(key)
    for _, look in ipairs(PLAIN) do
        if look.key == key then return look end
    end
    return addon.SpeechLooks[key]
end

-- Every look under its heading, in the order they are listed.
local function Groups()
    local drawn, art = {}, {}
    for _, key in ipairs(addon.SpeechLookOrder) do
        local look = addon.SpeechLooks[key]
        local list = look.cards and art or drawn
        list[#list + 1] = { key = key, label = look.label }
    end
    return { { "Plain", PLAIN }, { "Drawn", drawn }, { "World of Warcraft art", art } }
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

    local panel
    local over                  -- the look pointed at
    local sample = "quest"      -- the kind of line on show

    local function Name()
        drop.label:SetText(Describe(Picked()).label)
    end

    local function ShowChoice()
        Name()
        if not panel then return end
        local key = over or Picked()
        local look = Describe(key)
        panel.name:SetText(look.label)
        panel.about:SetText(look.tooltip or "")
        for _, row in ipairs(panel.rows) do row:SetSelected(row.key == Picked()) end
        for _, button in ipairs(panel.samples) do button:SetSelected(button.key == sample) end
    end

    -- The bar back to its own place. Also when the page, the window or the whole interface goes away.
    local function Close()
        over = nil
        if addon.SpeechFrameDocked() then addon.SpeechFrameDock(nil) end
        addon.SpeechFrameTry(nil)
        ShowChoice()
    end

    -- Keeps the picture true: a real line takes the bar back at any moment, and the picture returns after it.
    local function Follow()
        local _, now = addon.SpeechFrameGet()
        local real = now and not now.preview or addon.activeSound and addon.activeSound.isPlaying
        panel.busy:SetShown(real and true or false)
        if not real then
            addon.SpeechFrameDock(panel.stage)
            if not now or now.sample ~= sample or now.startedAt and GetTime() - now.startedAt > (now.duration or 24) then
                addon.SpeechFrameHidePreview()
                addon.SpeechSample(sample, true)
            end
        end
        addon.SpeechFrameTry(over)      -- on the bar in its own place while a line is read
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

        panel.rows, panel.samples = {}, {}
        local y = -8
        for _, group in ipairs(Groups()) do
            local head = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
            head:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD + 2, y - 4)
            head:SetText(group[1])
            y = y - HEAD
            for _, look in ipairs(group[2]) do
                local row = UIK.Button(panel, look.label, LIST_W, ROW - 2, function()
                    onPick(look.key)
                    ShowChoice()
                end)
                row:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, y)
                row.label:ClearAllPoints()
                row.label:SetPoint("LEFT", row, "LEFT", 8, 0)
                row.noPressShift = true
                row.quiet = true
                row.Paint()
                row.key = look.key
                row:HookScript("OnEnter", function() over = look.key; ShowChoice(); Follow() end)
                row:HookScript("OnLeave", function()
                    if over == look.key then over = nil end
                    ShowChoice()                                -- the bar itself follows on the next tick
                end)
                panel.rows[#panel.rows + 1] = row
                y = y - ROW
            end
            y = y - 5
        end

        local right = PAD + LIST_W + 14
        panel.name = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
        panel.name:SetPoint("TOPLEFT", panel, "TOPLEFT", right, -12)
        panel.done = UIK.Button(panel, "Done", 70, 22, function() panel:Hide() end)
        panel.done:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -PAD, -8)
        panel.about = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        panel.about:SetPoint("TOPLEFT", panel, "TOPLEFT", right, -36)
        panel.about:SetPoint("RIGHT", panel, "RIGHT", -PAD, 0)
        panel.about:SetHeight(28)
        panel.about:SetJustifyH("LEFT")
        panel.about:SetJustifyV("TOP")

        local stage = CreateFrame("Frame", nil, panel)
        stage:SetPoint("TOPLEFT", panel, "TOPLEFT", right, -68)
        stage:SetPoint("RIGHT", panel, "RIGHT", -PAD, 0)
        stage:SetHeight(STAGE_H)
        stage.bg = stage:CreateTexture(nil, "BACKGROUND")
        stage.bg:SetAllPoints()
        stage.bg:SetColorTexture(0.20, 0.25, 0.22, 1)          -- a mid grey-green, as the world behind the bar would be
        stage.border = UIK.MakeBorder(stage)
        panel.stage = stage
        panel.busy = stage:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        panel.busy:SetPoint("LEFT", stage, "LEFT", 20, 0)
        panel.busy:SetPoint("RIGHT", stage, "RIGHT", -20, 0)
        panel.busy:SetText("A line is being read. Point at a look and the bar in the game changes.")

        local each = 3
        for i, kind in ipairs(SAMPLES) do
            local w = 112
            local button = UIK.Button(panel, kind[2], w, 22, function()
                sample = kind[1]
                ShowChoice()
                Follow()
            end)
            button:SetPoint("TOPLEFT", stage, "BOTTOMLEFT", (i - 1) % each * (w + 6), -26 - math.floor((i - 1) / each) * 26)
            button.key = kind[1]
            panel.samples[i] = button
        end
        panel.kinds = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
        panel.kinds:SetPoint("TOPLEFT", stage, "BOTTOMLEFT", 2, -8)
        panel.kinds:SetText("See it with another kind of line:")

        local function Paint()
            local ui = addon.MenuTheme().ui
            panel.bg:SetColorTexture(ui.panel[1], ui.panel[2], ui.panel[3], 1)
            panel.border:SetColor(ui.edge[1], ui.edge[2], ui.edge[3], 1)
            stage.border:SetColor(ui.edge[1], ui.edge[2], ui.edge[3], 1)
            if addon.ThemeRecolour then addon.ThemeRecolour(panel) end
        end
        addon.ThemeRegister(Paint)

        local wait = 0
        panel:SetScript("OnUpdate", function(_, elapsed)
            wait = wait - elapsed
            if wait > 0 then return end
            wait = 0.1
            Follow()
        end)
        panel:SetScript("OnShow", function()
            Paint()
            ShowChoice()
            Follow()
            UIK.openMenu = panel        -- the controller (Gamepad.lua) steps into the open list
        end)
        panel:SetScript("OnHide", function()
            panel:Hide()                -- closed with the window: not open again when that is
            Close()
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
