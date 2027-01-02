local addonName, addon = ...

-- SpeakStone's own window parts: a window, buttons, tick boxes, sliders and
-- dividers drawn from flat colour and one-pixel borders, in the colours of the
-- chosen theme (Theme.lua). They replace the Blizzard templates the settings
-- window used (BasicFrameTemplateWithInset, UIPanelButtonTemplate,
-- SettingsCheckBoxTemplate, OptionsSliderTemplate), which cannot be given
-- another look without fighting their own art.
--
-- Everything made here is repainted when the theme changes. Where Dialogue UI
-- is installed too: a window's picture and frame are its theme's (MenuThemes.lua).

local UIK = {}
addon.UIK = UIK

local widgets = {}      -- widget -> function that paints it from the current theme

local function UI()
    return addon.MenuTheme().ui
end

local function Track(widget, paint)
    widgets[widget] = paint
    paint()
end

-- Enable and Disable repaint the widget (their scripts are not on every
-- widget type, so the methods themselves are wrapped).
local function RepaintOnEnable(widget, paint)
    local enable, disable = widget.Enable, widget.Disable
    function widget:Enable() enable(self); paint() end
    function widget:Disable() disable(self); paint() end
end

local function RepaintAll()
    for _, paint in pairs(widgets) do
        local ok, err = pcall(paint)
        if not ok then
            geterrorhandler()(err)
        end
    end
end
if addon.ThemeRegister then
    addon.ThemeRegister(RepaintAll)
end

-- Text this file paints itself: the theme walker must leave it alone.
local function Own(fontString)
    fontString.ssRole = false
    return fontString
end

local function MakeBorder(frame, layer)
    local border = {}
    for _, side in ipairs({ "top", "bottom", "left", "right" }) do
        border[side] = frame:CreateTexture(nil, layer or "BORDER")
    end
    border.top:SetPoint("TOPLEFT")
    border.top:SetPoint("TOPRIGHT")
    border.top:SetHeight(1)
    border.bottom:SetPoint("BOTTOMLEFT")
    border.bottom:SetPoint("BOTTOMRIGHT")
    border.bottom:SetHeight(1)
    border.left:SetPoint("TOPLEFT")
    border.left:SetPoint("BOTTOMLEFT")
    border.left:SetWidth(1)
    border.right:SetPoint("TOPRIGHT")
    border.right:SetPoint("BOTTOMRIGHT")
    border.right:SetWidth(1)
    function border:SetColor(r, g, b, a)
        for _, side in ipairs({ "top", "bottom", "left", "right" }) do
            self[side]:SetColorTexture(r, g, b, a or 1)
        end
    end
    function border:SetThickness(n)
        self.top:SetHeight(n)
        self.bottom:SetHeight(n)
        self.left:SetWidth(n)
        self.right:SetWidth(n)
    end
    function border:SetShown(shown)
        for _, side in ipairs({ "top", "bottom", "left", "right" }) do
            self[side]:SetShown(shown)
        end
    end
    return border
end
UIK.MakeBorder = MakeBorder

-- --------------------------------------------------------------------------
-- Button
-- --------------------------------------------------------------------------

-- A colour with a soft light from above, or flat where the theme is.
local function Fill(texture, c, flat, alpha)
    alpha = alpha or c[4] or 1
    if not (texture.SetGradient and CreateColor) then
        texture:SetColorTexture(c[1], c[2], c[3], alpha)
        return
    end
    local up, down = flat and 1 or 1.22, flat and 1 or 0.8
    texture:SetColorTexture(1, 1, 1, 1)
    texture:SetGradient("VERTICAL", CreateColor(c[1] * down, c[2] * down, c[3] * down, alpha),
        CreateColor(math.min(1, c[1] * up), math.min(1, c[2] * up), math.min(1, c[3] * up), alpha))
end

local function Between(a, b, k)
    return { a[1] + (b[1] - a[1]) * k, a[2] + (b[2] - a[2]) * k, a[3] + (b[3] - a[3]) * k,
        (a[4] or 1) + ((b[4] or 1) - (a[4] or 1)) * k }
end

-- widget.heat: 0 at rest, 1 under the mouse, eased between the two (Effects.lua).
local function Warm(widget, paint)
    local function To(want, time)
        return function()
            local from = widget.heat or 0
            widget.over = want == 1
            addon.Ease(widget, "heat", time, function(k)
                widget.heat = from + (want - from) * k
                paint()
            end)
        end
    end
    widget:SetScript("OnEnter", To(1, 0.12))
    widget:SetScript("OnLeave", To(0, 0.25))
end

-- button.quiet: an entry in a list: only its words until it is pointed at or chosen.
-- A theme with hues (MenuThemes.lua) gives every button the next of them: its words are in it, and it fills with it under
-- the mouse and when chosen.
local made = 0
function UIK.Button(parent, text, width, height, onClick)
    local button = CreateFrame("Button", nil, parent)
    made = made + 1
    local turn = made
    button:SetSize(width, height or 22)
    button.bg = button:CreateTexture(nil, "BACKGROUND")
    button.bg:SetAllPoints()
    button.border = MakeBorder(button)
    button.label = Own(button:CreateFontString(nil, "OVERLAY", "GameFontNormal"))
    button.label:SetPoint("CENTER", 0, 0)
    button.label:SetText(text or "")

    local function Paint()
        local ui = UI()
        local style = ui.button
        local hue = style.hues and style.hues[turn % #style.hues + 1]
        local ink = hue or style.text
        local fill
        if not button:IsEnabled() then
            fill, ink = style.off, style.textOff
        elseif button.selected then
            fill, ink = hue or style.selected, style.textSel
        elseif hue and not button.quiet then
            local heat = button.heat or 0
            fill, ink = Between(style.bg, hue, heat), heat > 0.4 and style.textSel or hue
        else
            fill = Between(style.bg, style.hover, button.heat or 0)
        end
        local quiet = button.quiet and not button.selected and button:IsEnabled()
        if quiet then
            local hover = ui.hover
            Fill(button.bg, hover, true, (hover[4] or 0.1) * (button.heat or 0))
            ink = hue or ui.text
        else
            Fill(button.bg, fill, ui.flat)
        end
        local edge = button.selected and (ui.ring or ui.accent) or style.edge
        button.border:SetThickness(ui.ring and button.selected and 2 or 1)
        button.border:SetColor(edge[1], edge[2], edge[3], quiet and 0 or 1)
        button.label:SetTextColor(ink[1], ink[2], ink[3])
        addon.MenuType(button.label)
        addon.ThemeShadow(button.label)
    end
    button.Paint = Paint

    Warm(button, Paint)
    RepaintOnEnable(button, Paint)
    -- A click answers with a short gleam.
    local gleam = button:CreateTexture(nil, "BORDER")
    gleam:SetAllPoints()
    gleam:SetColorTexture(1, 1, 1, 1)
    gleam:SetAlpha(0)
    button:HookScript("OnMouseDown", function()
        if button:IsEnabled() and addon.MotionOn() then
            addon.Ease(button, "gleam", 0.35, function(k) gleam:SetAlpha(0.28 * (1 - k)) end)
        end
        if not button.noPressShift then button.label:SetPoint("CENTER", 0, -1) end
    end)
    button:HookScript("OnMouseUp", function()
        if not button.noPressShift then button.label:SetPoint("CENTER", 0, 0) end
    end)

    function button:SetText(value)
        self.label:SetText(value or "")
    end
    function button:GetText()
        return self.label:GetText()
    end
    -- A tab or a chosen option: lit, and not meant to be clicked again.
    function button:SetSelected(selected)
        self.selected = selected and true or false
        Paint()
    end

    if onClick then
        button:SetScript("OnClick", onClick)
    end
    Track(button, Paint)
    return button
end

-- --------------------------------------------------------------------------
-- Card
-- --------------------------------------------------------------------------

-- A framed, clickable box: the settings' tiles and style cards, and the setup's What's new. The theme walker colours its text.
function UIK.Card(parent, w, h, onClick)
    local card = CreateFrame("Button", nil, parent)
    card:SetSize(w, h)
    card.bg = card:CreateTexture(nil, "BACKGROUND")
    card.bg:SetAllPoints()
    card.border = UIK.MakeBorder(card)
    card.hl = card:CreateTexture(nil, "HIGHLIGHT")
    card.hl:SetAllPoints()
    card.heat = 0
    local function Warm(want, time)
        return function(self)
            local from = self.heat
            addon.Ease(self, "heat", time, function(k)
                self.heat = from + (want - from) * k
                self:Paint()
            end)
        end
    end
    card:SetScript("OnEnter", Warm(1, 0.12))
    card:SetScript("OnLeave", Warm(0, 0.25))
    card.title = card:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    card.title:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -8)
    card.title:SetWidth(w - 20)
    card.title:SetJustifyH("LEFT")
    card.text = card:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    card.text:SetPoint("TOPLEFT", card.title, "BOTTOMLEFT", 0, -4)
    card.text:SetWidth(w - 20)
    card.text:SetJustifyH("LEFT")
    card.text:SetJustifyV("TOP")
    function card:Paint()
        local ui = addon.MenuTheme().ui
        local fill = self.ssSelected and ui.select or ui.inset
        self.bg:SetColorTexture(fill[1], fill[2], fill[3], fill[4] or 1)
        local a, b, k = ui.divider, ui.accent, self.ssSelected and 1 or self.heat
        self.border:SetColor(a[1] + (b[1] - a[1]) * k, a[2] + (b[2] - a[2]) * k, a[3] + (b[3] - a[3]) * k, 1)
        self.hl:SetColorTexture(ui.hover[1], ui.hover[2], ui.hover[3], ui.hover[4] or 0.1)
    end
    function card:SetSelected(on)
        self.ssSelected = on and true or false
        self:Paint()
    end
    card:SetScript("OnClick", onClick)
    addon.ThemeRegister(function() card:Paint() end)
    card:Paint()
    return card
end

-- --------------------------------------------------------------------------
-- Tick box
-- --------------------------------------------------------------------------

function UIK.Check(parent, labelText, fontObject)
    local check = CreateFrame("CheckButton", nil, parent)
    check:SetSize(20, 20)
    check.bg = check:CreateTexture(nil, "BACKGROUND")
    check.bg:SetAllPoints()
    check.border = MakeBorder(check)
    local tick = check:CreateTexture(nil, "ARTWORK")
    tick:SetPoint("TOPLEFT", 5, -5)
    tick:SetPoint("BOTTOMRIGHT", -5, 5)
    check:SetCheckedTexture(tick)
    check.tick = tick
    check.text = Own(check:CreateFontString(nil, "ARTWORK", fontObject or "GameFontNormal"))
    check.text:SetPoint("LEFT", check, "RIGHT", 6, 0)
    check.text:SetText(labelText or "")

    local function Paint()
        local ui = UI()
        local box = ui.box
        local enabled = check:IsEnabled()
        check.bg:SetColorTexture(box.bg[1], box.bg[2], box.bg[3], 1)
        local edge = enabled and Between(box.edge, ui.accent, check.heat or 0) or ui.off
        check.border:SetColor(edge[1], edge[2], edge[3], 1)
        local tickColour = enabled and box.tick or ui.off
        tick:SetColorTexture(tickColour[1], tickColour[2], tickColour[3], 1)
        local ink = enabled and ui.title or ui.off
        check.text:SetTextColor(ink[1], ink[2], ink[3])
        addon.ThemeShadow(check.text)
    end
    check.Paint = Paint
    Warm(check, Paint)
    -- The tick grows from the middle of its box as it is put in.
    check:SetScript("PostClick", function(self)
        if not self:GetChecked() then return end
        addon.Ease(self, "tick", 0.18, function(k)
            local inset = 10 - 5 * k
            tick:SetPoint("TOPLEFT", inset, -inset)
            tick:SetPoint("BOTTOMRIGHT", -inset, inset)
        end)
    end)
    RepaintOnEnable(check, Paint)
    Track(check, Paint)
    return check
end

-- --------------------------------------------------------------------------
-- Slider
-- --------------------------------------------------------------------------

-- A horizontal slider with its caption above and its end labels below.
function UIK.Slider(parent, width)
    local slider = CreateFrame("Slider", nil, parent)
    slider:SetOrientation("HORIZONTAL")
    slider:SetSize(width, 16)
    slider.track = slider:CreateTexture(nil, "BACKGROUND")
    slider.track:SetPoint("LEFT")
    slider.track:SetPoint("RIGHT")
    slider.track:SetHeight(4)
    local thumb = slider:CreateTexture(nil, "ARTWORK")
    thumb:SetSize(10, 18)
    slider:SetThumbTexture(thumb)
    slider.thumb = thumb
    -- The part up to the knob is lit.
    slider.fill = slider:CreateTexture(nil, "BORDER")
    slider.fill:SetPoint("LEFT")
    slider.fill:SetPoint("RIGHT", thumb, "CENTER")
    slider.fill:SetHeight(4)
    slider.caption = Own(slider:CreateFontString(nil, "OVERLAY", "GameFontHighlight"))
    slider.caption:SetPoint("BOTTOM", slider, "TOP", 0, 4)
    slider.low = Own(slider:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall"))
    slider.low:SetPoint("TOPLEFT", slider, "BOTTOMLEFT", 0, -2)
    slider.high = Own(slider:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall"))
    slider.high:SetPoint("TOPRIGHT", slider, "BOTTOMRIGHT", 0, -2)
    slider.text = slider.caption

    local function Paint()
        local ui = UI()
        local enabled = slider:IsEnabled()
        local track = enabled and ui.divider or ui.off
        slider.track:SetColorTexture(track[1], track[2], track[3], 1)
        local knob = enabled and ui.accent or ui.off
        thumb:SetColorTexture(knob[1], knob[2], knob[3], 1)
        slider.fill:SetColorTexture(knob[1], knob[2], knob[3], 0.75)
        local ink = enabled and ui.text or ui.off
        slider.caption:SetTextColor(ink[1], ink[2], ink[3])
        slider.low:SetTextColor(ui.dim[1], ui.dim[2], ui.dim[3])
        slider.high:SetTextColor(ui.dim[1], ui.dim[2], ui.dim[3])
        addon.ThemeShadow(slider.caption)
        addon.ThemeShadow(slider.low)
        addon.ThemeShadow(slider.high)
    end
    RepaintOnEnable(slider, Paint)
    Track(slider, Paint)
    return slider
end

-- --------------------------------------------------------------------------
-- Divider
-- --------------------------------------------------------------------------

function UIK.Divider(parent)
    local line = parent:CreateTexture(nil, "ARTWORK")
    line:SetHeight(1)
    Track(line, function()
        local colour = UI().divider
        line:SetColorTexture(colour[1], colour[2], colour[3], colour[4] or 1)
    end)
    return line
end

-- --------------------------------------------------------------------------
-- Window
-- --------------------------------------------------------------------------

function UIK.Window(name, width, height, title)
    local window = CreateFrame("Frame", name, UIParent)
    window:SetSize(width, height)
    window:SetPoint("CENTER")
    window:SetFrameStrata("DIALOG")
    window:SetToplevel(true)
    window:SetMovable(true)
    window:EnableMouse(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", window.StartMoving)
    window:SetScript("OnDragStop", window.StopMovingOrSizing)
    window:SetClampedToScreen(true)
    window:Hide()

    window.TitleText = window:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    window.TitleText.ssBar = "title"
    window.TitleText:SetPoint("TOP", window, "TOP", 0, -10)
    window.TitleText:SetText(title or "")
    window.titleLine = UIK.Divider(window)
    window.titleLine:SetPoint("TOPLEFT", window, "TOPLEFT", 14, -32)
    window.titleLine:SetPoint("TOPRIGHT", window, "TOPRIGHT", -14, -32)     -- where a skin's flow runs too (MenuThemes.lua)

    window.close = UIK.Button(window, "X", 22, 22, function() window:Hide() end)
    window.close:SetPoint("TOPRIGHT", window, "TOPRIGHT", -8, -6)

    local function Paint()
        local ui = UI()
        addon.MenuSkin(window)
        local ink = ui.bar or ui.title
        window.titleLine:SetShown(not ui.bar and not addon.MenuTheme().skin.flow)
        window.TitleText:SetTextColor(ink[1], ink[2], ink[3])
        addon.ThemeShadow(window.TitleText)
        if addon.ThemeRecolour then
            addon.ThemeRecolour(window)
        end
    end
    window.Paint = Paint
    Track(window, Paint)
    window:HookScript("OnShow", Paint)
    -- The missing-packs window gives way to any other of ours (PackReminder.lua).
    window:HookScript("OnShow", function() if addon.PackReminderYield then addon.PackReminderYield(window) end end)
    addon.WindowEffects(window)
    UIK.windows = UIK.windows or {}
    UIK.windows[#UIK.windows + 1] = window
    return window
end

-- --------------------------------------------------------------------------
-- Vertical scroll bar (a slider whose value 0 is the top)
-- --------------------------------------------------------------------------

function UIK.VScroll(parent, height)
    local bar = CreateFrame("Slider", nil, parent)
    bar:SetOrientation("VERTICAL")
    bar:SetSize(12, height)
    bar:SetValueStep(1)
    bar:SetObeyStepOnDrag(true)
    bar:SetMinMaxValues(0, 0)
    bar.track = bar:CreateTexture(nil, "BACKGROUND")
    bar.track:SetPoint("TOP")
    bar.track:SetPoint("BOTTOM")
    bar.track:SetWidth(4)
    local thumb = bar:CreateTexture(nil, "ARTWORK")
    thumb:SetSize(12, 44)
    bar:SetThumbTexture(thumb)
    local function Paint()
        local ui = UI()
        bar.track:SetColorTexture(ui.divider[1], ui.divider[2], ui.divider[3], 0.6)
        thumb:SetColorTexture(ui.accent[1], ui.accent[2], ui.accent[3], 0.9)
    end
    Track(bar, Paint)
    return bar
end

-- --------------------------------------------------------------------------
-- Text box with a hint shown while it is empty
-- --------------------------------------------------------------------------

function UIK.EditBox(parent, width, hint)
    local box = CreateFrame("EditBox", nil, parent)
    box:SetSize(width, 24)
    box:SetAutoFocus(false)
    box:SetFontObject("ChatFontNormal")
    box:SetTextInsets(8, 8, 0, 0)
    box.bg = box:CreateTexture(nil, "BACKGROUND")
    box.bg:SetAllPoints()
    box.border = MakeBorder(box)
    box.hint = Own(box:CreateFontString(nil, "OVERLAY", "GameFontDisable"))
    box.hint:SetPoint("LEFT", 8, 0)
    box.hint:SetText(hint or "")
    local function ShowHint()
        box.hint:SetShown(box:GetText() == "" and not box:HasFocus())
    end
    box:HookScript("OnEditFocusGained", ShowHint)
    box:HookScript("OnEditFocusLost", ShowHint)
    box:HookScript("OnTextChanged", ShowHint)
    function box:SetHint(text)
        self.hint:SetText(text or "")
    end
    local function Paint()
        local ui = UI()
        box.bg:SetColorTexture(ui.box.bg[1], ui.box.bg[2], ui.box.bg[3], 1)
        box.border:SetColor(ui.box.edge[1], ui.box.edge[2], ui.box.edge[3], 1)
        box:SetTextColor(ui.text[1], ui.text[2], ui.text[3])
        addon.MenuType(box)
        addon.MenuType(box.hint)
        box.hint:SetTextColor(ui.dim[1], ui.dim[2], ui.dim[3])
        addon.ThemeShadow(box.hint)
        ShowHint()
    end
    Track(box, Paint)
    return box
end

-- --------------------------------------------------------------------------
-- Drop-down: a button showing the choice, and a list under it
-- --------------------------------------------------------------------------
-- getItems() returns { { key, label, font = path or nil, disabled = bool, tip = text }, ... }; each row
-- is drawn in its own font when it has one, so the list is a specimen of what it offers.
-- onSelect(key) runs when a row is chosen. SetChoice(key, label) names the current one. An item with `radio` set (true
-- or false) gets the game's round mark in front of it, filled for true.

function UIK.Dropdown(parent, width, getItems, onSelect)
    local drop = UIK.Button(parent, "", width, 26)
    drop.noPressShift = true
    drop.label:ClearAllPoints()
    drop.label:SetPoint("LEFT", drop, "LEFT", 10, 0)
    drop.label:SetPoint("RIGHT", drop, "RIGHT", -24, 0)
    drop.label:SetJustifyH("LEFT")
    drop.arrow = Own(drop:CreateFontString(nil, "OVERLAY", "GameFontNormal"))
    drop.arrow:SetPoint("RIGHT", drop, "RIGHT", -8, 0)
    drop.arrow:SetText("v")

    local menu = CreateFrame("Frame", nil, UIParent)
    menu:SetFrameStrata("TOOLTIP")
    menu:SetToplevel(true)
    menu:EnableMouse(true)
    menu:Hide()
    menu.bg = menu:CreateTexture(nil, "BACKGROUND")
    menu.bg:SetAllPoints()
    menu.border = MakeBorder(menu)
    menu.rows = {}

    local ROW = 26
    local function PaintMenu()
        local ui = UI()
        menu.bg:SetColorTexture(ui.box.bg[1], ui.box.bg[2], ui.box.bg[3], 1)
        menu.border:SetColor(ui.edge[1], ui.edge[2], ui.edge[3], 1)
        local ink = ui.button.text
        drop.arrow:SetTextColor(ink[1], ink[2], ink[3])
    end
    Track(menu, PaintMenu)

    local function Fill()
        local items = getItems() or {}
        menu:SetSize(width, #items * ROW + 6)
        for i, item in ipairs(items) do
            local row = menu.rows[i]
            if not row then
                row = CreateFrame("Button", nil, menu)
                row:SetHeight(ROW)
                row:SetPoint("TOPLEFT", menu, "TOPLEFT", 3, -3 - (i - 1) * ROW)
                row:SetPoint("TOPRIGHT", menu, "TOPRIGHT", -3, -3 - (i - 1) * ROW)
                row.hover = row:CreateTexture(nil, "HIGHLIGHT")
                row.hover:SetAllPoints()
                row.text = Own(row:CreateFontString(nil, "OVERLAY", "GameFontNormal"))
                row.text:SetPoint("LEFT", row, "LEFT", 8, 0)
                row.text:SetPoint("RIGHT", row, "RIGHT", -8, 0)
                row.text:SetJustifyH("LEFT")
                menu.rows[i] = row
            end
            local ui = UI()
            row:Show()
            row.hover:SetColorTexture(ui.hover[1], ui.hover[2], ui.hover[3], ui.hover[4])
            if item.font then
                row.text.ssType = nil
                pcall(row.text.SetFont, row.text, item.font, 16, "")
            else
                addon.MenuFont(row.text, "GameFontNormal")
            end
            if item.radio ~= nil and not row.mark then
                row.mark = row:CreateTexture(nil, "ARTWORK")
                row.mark:SetSize(16, 16)
                row.mark:SetPoint("LEFT", row, "LEFT", 6, 0)
                row.mark:SetTexture("Interface\\Buttons\\UI-RadioButton")
            end
            if row.mark then
                row.mark:SetShown(item.radio ~= nil)
                -- The picture holds the empty ring, then the filled one.
                row.mark:SetTexCoord(item.radio and 0.25 or 0, item.radio and 0.5 or 0.25, 0, 1)
            end
            row.text:SetPoint("LEFT", row, "LEFT", item.radio ~= nil and 28 or 8, 0)
            row.text:SetText(item.label .. (item.disabled and "  (not available)" or ""))
            local ink = item.disabled and ui.off or ui.text
            row.text:SetTextColor(ink[1], ink[2], ink[3])
            addon.ThemeShadow(row.text)
            row:SetScript("OnClick", function()
                if item.disabled then return end
                menu:Hide()
                if onSelect then onSelect(item.key) end
            end)
            row:SetScript("OnEnter", function(self)
                if item.tip then
                    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                    GameTooltip:AddLine(item.label, 1, 0.82, 0)
                    GameTooltip:AddLine(item.tip, 1, 1, 1, true)
                    GameTooltip:Show()
                end
            end)
            row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        end
        for i = #items + 1, #menu.rows do
            menu.rows[i]:Hide()
        end
    end

    drop:SetScript("OnClick", function()
        if menu:IsShown() then
            menu:Hide()
            return
        end
        Fill()
        menu:ClearAllPoints()
        menu:SetPoint("TOPLEFT", drop, "BOTTOMLEFT", 0, -2)
        menu:Show()
        UIK.openMenu = menu  -- the controller (Gamepad.lua) steps into the open list
    end)
    -- A click anywhere else closes it.
    menu:SetScript("OnUpdate", function(self)
        if IsMouseButtonDown and (IsMouseButtonDown("LeftButton") or IsMouseButtonDown("RightButton"))
            and not self:IsMouseOver() and not drop:IsMouseOver() then
            self:Hide()
        end
    end)
    drop:HookScript("OnHide", function() menu:Hide() end)

    function drop:SetChoice(key, label, font)
        self.key = key
        self.label.ssOwnType = font ~= nil      -- a font's name stands in that font
        if font then
            self.label.ssType = nil
            pcall(self.label.SetFont, self.label, font, 14, "")
        else
            addon.MenuFont(self.label, "GameFontNormal")
        end
        self.label:SetText(label or "")
        self.Paint()
    end
    return drop
end

-- One choice out of a short list, as the game's own settings show it: the drop-down with an arrow either side that steps
-- to the one before or after. options = { { value, label, tooltip }, ... }. Returns a frame with Refresh().
function UIK.Stepper(parent, width, options, getVal, setVal)
    local ARROW, GAP = 24, 4
    local box = CreateFrame("Frame", nil, parent)
    box:SetSize(width, 24)
    local function Current()
        local value = getVal()
        for i, opt in ipairs(options) do
            if opt.value == value then return i end
        end
        return 1
    end
    local function Pick(value)
        setVal(value)
        box:Refresh()
    end
    local function Step(by)
        local opt = options[Current() + by]
        if opt then Pick(opt.value) end
    end
    box.back = UIK.Button(box, "<", ARROW, 24, function() Step(-1) end)
    box.back:SetPoint("LEFT", box, "LEFT", 0, 0)
    box.forward = UIK.Button(box, ">", ARROW, 24, function() Step(1) end)
    box.forward:SetPoint("RIGHT", box, "RIGHT", 0, 0)
    box.drop = UIK.Dropdown(box, width - 2 * (ARROW + GAP), function()
        local items, now = {}, Current()
        for i, opt in ipairs(options) do
            items[i] = { key = opt.value, label = opt.label, tip = opt.tooltip, radio = i == now }
        end
        return items
    end, Pick)
    box.drop:SetHeight(24)
    box.drop:SetPoint("LEFT", box.back, "RIGHT", GAP, 0)
    function box:Refresh()
        local i = Current()
        self.drop:SetChoice(options[i].value, options[i].label)
        if i > 1 then self.back:Enable() else self.back:Disable() end
        if i < #options then self.forward:Enable() else self.forward:Disable() end
    end
    box:Refresh()
    return box
end

-- --------------------------------------------------------------------------
-- Shared rows: the menu themes, the bar's theme, the reading font with its preview
-- --------------------------------------------------------------------------

-- A small window in a theme's own skin, as the menu would look in it: title, page list, words and buttons.
local MINI = 0.2
local function MiniWindow(parent, theme, width, height)
    local mini = CreateFrame("Frame", nil, parent)
    mini:SetScale(MINI)
    mini:SetSize(width / MINI, height / MINI)
    mini:SetPoint("CENTER")
    mini:SetFrameLevel(parent:GetFrameLevel() + 3)
    addon.MenuSkin(mini, theme)
    local ui = theme.ui
    local W, H = width / MINI, height / MINI
    local function Bar(x, y, w, h, c, a)
        local t = mini:CreateTexture(nil, "ARTWORK")
        t:SetPoint("TOPLEFT", mini, "TOPLEFT", x, -y)
        t:SetSize(w, h)
        t:SetColorTexture(c[1], c[2], c[3], a or c[4] or 1)
    end
    local ink, hues = ui.bar or ui.title, ui.button.hues
    Bar(22, 8, 150, 16, ink)
    for i = 0, 4 do
        if i == 1 then Bar(18, 62 + i * 46, W * 0.26, 34, ui.button.selected) end
        Bar(32, 72 + i * 46, W * (0.12 + 0.03 * (i % 3)), 13, i == 1 and ui.button.textSel or hues and hues[i + 1] or ui.text)
    end
    local x = W * 0.26 + 52
    Bar(x, 64, W * 0.3, 20, ui.title)
    for i = 0, 2 do Bar(x, 108 + i * 30, W - x - 40 - i * 34, 11, ui.text, 0.75) end
    Bar(x, H - 84, W * 0.22, 40, ui.button.bg)
    Bar(x + 24, H - 70, W * 0.22 - 48, 12, ui.button.text)
    Bar(x + W * 0.22 + 18, H - 84, W * 0.22, 40, ui.button.selected)
    Bar(x + W * 0.22 + 42, H - 70, W * 0.22 - 48, 12, ui.button.textSel)
    return mini
end

-- Every menu theme of a group ("game" or "own") as a small window with its name; a click wears it at once.
function UIK.ThemeGrid(parent, width, group)
    local COLS, GAP = 5, 10
    local w = math.floor((width - (COLS - 1) * GAP) / COLS)
    local h = math.floor(w * 0.7)
    local step = h + 34
    local grid = CreateFrame("Frame", nil, parent)
    local tiles = {}
    local function Paint()
        local ui = UI()
        for _, tile in ipairs(tiles) do
            local on = tile.theme == addon.MenuTheme()
            local c = on and ui.accent or ui.text
            tile.name:SetTextColor(c[1], c[2], c[3])
            addon.ThemeShadow(tile.name)
            addon.MenuType(tile.name)
            tile.ring:SetColor(ui.accent[1], ui.accent[2], ui.accent[3], on and 1 or tile.over and 0.6 * (tile.heat or 1) or 0)
            tile.ring2:SetColor(ui.accent[1], ui.accent[2], ui.accent[3], on and 1 or 0)
        end
    end
    for _, theme in ipairs(addon.MenuThemes) do
        if not group or theme.group == group then
            local i = #tiles
            local tile = CreateFrame("Button", nil, grid)
            tile:SetSize(w, h + 20)
            tile:SetPoint("TOPLEFT", grid, "TOPLEFT", (i % COLS) * (w + GAP), -math.floor(i / COLS) * step)
            tile.theme = theme
            tile.pane = CreateFrame("Frame", nil, tile)
            tile.pane:SetPoint("TOPLEFT")
            tile.pane:SetSize(w, h)
            tile.ring = MakeBorder(tile.pane, "OVERLAY")
            local outer = CreateFrame("Frame", nil, tile)
            outer:SetPoint("TOPLEFT", tile.pane, "TOPLEFT", -1, 1)
            outer:SetPoint("BOTTOMRIGHT", tile.pane, "BOTTOMRIGHT", 1, -1)
            tile.ring2 = MakeBorder(outer, "OVERLAY")
            tile.name = Own(tile:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"))
            tile.name:SetPoint("TOP", tile.pane, "BOTTOM", 0, -4)
            tile.name:SetText(theme.label)
            tile:SetScript("OnClick", function()
                if theme == addon.MenuTheme() then return end
                addon.SetMenuTheme(theme.key)
                -- The windows come up in it, rather than jump to it.
                for _, window in ipairs(UIK.windows or {}) do
                    if window:IsVisible() then
                        addon.Ease(window, "come", 0.4, function(k) window:SetAlpha(0.35 + 0.65 * k) end)
                    end
                end
            end)
            tile:SetScript("OnEnter", function(self)
                self.over = true
                addon.Ease(self, "heat", 0.15, function(k) self.heat = k; Paint() end)
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:AddLine(theme.label, 1, 0.82, 0)
                GameTooltip:AddLine(theme.about, 1, 1, 1, true)
                GameTooltip:Show()
            end)
            tile:SetScript("OnLeave", function(self) self.over = false; Paint(); GameTooltip:Hide() end)
            tiles[#tiles + 1] = tile
        end
    end
    grid.height = math.ceil(#tiles / COLS) * step
    grid:SetSize(width, grid.height)
    -- The small windows are made the first time the page is looked at, not when the settings open.
    grid:SetScript("OnShow", function()
        for _, tile in ipairs(tiles) do
            if not tile.mini then tile.mini = MiniWindow(tile.pane, tile.theme, w - 10, h - 10) end
        end
        Paint()
    end)
    if grid:IsVisible() then grid:GetScript("OnShow")(grid) end
    Track(grid, Paint)
    return grid
end

-- way: "open" or "close"; option: the saved choice; bar: for the speech bar and the subtitles (Effects.lua).
-- onPick runs after a choice.
function UIK.EffectDropdown(parent, width, way, option, bar, onPick)
    local function Items() return addon.EffectChoices(way, bar) end
    local drop
    local function Show()
        local items = Items()
        local now = items[1]
        for _, item in ipairs(items) do
            if item.key == SpeakStone_MainDB[option] then now = item end
        end
        local label = now.label
        if now.key == "look" then
            -- What it comes to on the look worn now, so it need not be guessed.
            local fx = addon.BarEffect(way, SpeakStone_MainDB.showSubtitles ~= true and SpeakStone_MainDB.speechBar or nil)
            for _, item in ipairs(items) do
                if item.key == fx then label = "Suits the look: " .. (fx == "fly" and "Fly out" or item.label) end
            end
        end
        drop:SetChoice(now.key, label)
    end
    drop = UIK.Dropdown(parent, width, Items, function(key)
        SpeakStone_MainDB[option] = key
        Show()
        if onPick then onPick(key) end
    end)
    drop:HookScript("OnShow", Show)
    drop.Refresh = Show
    Show()
    return drop
end

-- The theme of the plain speech bars and the subtitles: the menu's, or one of its own.
function UIK.BarThemeDropdown(parent, width)
    local function Items()
        local items = { { key = "menu", label = "Same as the settings window" } }
        for _, theme in ipairs(addon.MenuThemes) do
            items[#items + 1] = { key = theme.key, label = theme.label, tip = theme.about }
        end
        return items
    end
    local drop
    local function Show()
        local key = SpeakStone_MainDB.uiTheme
        if addon.ThemeFollowsDialogueUI() then
            drop:SetChoice(nil, "Dialogue UI's")
        elseif key == "menu" then
            drop:SetChoice("menu", "Same as the settings window")
        else
            local theme = addon.Theme()
            drop:SetChoice(theme.key, theme.label)
        end
    end
    drop = UIK.Dropdown(parent, width, Items, function(key) addon.SetTheme(key); Show() end)
    drop:HookScript("OnShow", Show)
    addon.ThemeRegister(Show)
    Show()
    return drop
end

-- A drop-down of the reading fonts, each row drawn in its own letters. Changing it tells the addon.
function UIK.FontDropdown(parent, width)
    local function Items()
        local items = {}
        for _, entry in ipairs(addon.Fonts or {}) do
            local usable = addon.FontUsable and addon.FontUsable(entry)
            items[#items + 1] = {
                key = entry.key, label = entry.label,
                font = usable and addon.FontFile(entry),
                disabled = not usable,
                tip = usable and (entry.credit or "The game's own font.") or "This copy of the game could not load this font file.",
            }
        end
        return items
    end
    local drop
    local function Show()
        local entry = addon.FontEntry(SpeakStone_MainDB.readingFont or "default")
        if not (entry and addon.FontUsable(entry)) then entry = addon.FontEntry("default") end
        drop:SetChoice(entry.key, entry.label, addon.FontFile(entry))
    end
    drop = UIK.Dropdown(parent, width, Items, function(key)
        SpeakStone_MainDB.readingFont = key
        Show()
        if addon.SpeechSettingChanged then addon.SpeechSettingChanged("readingFont") end
    end)
    drop:SetScript("OnShow", Show)
    Show()
    return drop
end

-- What the reading font, its size and the subtitle colours look like together, as the bar draws them.
function UIK.FontPreview(parent, width, height)
    local box = CreateFrame("Frame", nil, parent)
    box:SetSize(width, height or 64)
    box.bg = box:CreateTexture(nil, "BACKGROUND")
    box.bg:SetAllPoints()
    box.border = MakeBorder(box)
    box.text = Own(box:CreateFontString(nil, "OVERLAY", "GameFontHighlight"))
    box.text.ssOwnType = true
    box.text:SetPoint("TOPLEFT", box, "TOPLEFT", 12, -8)
    box.text:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -12, 8)
    box.text:SetJustifyH("LEFT")
    box.text:SetJustifyV("MIDDLE")
    box.text:SetWordWrap(true)
    local function Refresh()
        local colours = addon.SubtitleColours and addon.SubtitleColours() or { text = { 1, 1, 1 } }
        local theme = addon.Theme()
        local back = colours.back or theme.ui.inset
        box.bg:SetColorTexture(back[1], back[2], back[3], colours.back and 0.94 or 1)
        box.border:SetColor(theme.ui.edge[1], theme.ui.edge[2], theme.ui.edge[3], 0.8)
        local size = math.min(tonumber(SpeakStone_MainDB.subtitleFontSize) or 18, 24)
        if not (addon.ApplyReadingFont and addon.ApplyReadingFont(box.text, size, "")) then
            box.text:SetFont((GameFontHighlight:GetFont()), size, "")
        end
        local code = addon.HighlightCode and addon.HighlightCode(colours.light) or "|cfff0c94a"
        box.text:SetText("The quick brown fox " .. code .. "jumps|r over the lazy dog.\nBdpq 69 Il1 O0 -- 1234567890")
        local ink = colours.text or theme.text
        box.text:SetTextColor(ink[1], ink[2], ink[3])
        box.text:SetShadowColor(0, 0, 0, colours.light and 0 or 1)
    end
    box:SetScript("OnShow", Refresh)
    addon.ThemeRegister(Refresh)
    box.Refresh = Refresh
    -- Any settings change that affects it (SpeechSettingChanged) refreshes every preview that exists.
    UIK.previews = UIK.previews or {}
    UIK.previews[#UIK.previews + 1] = Refresh
    addon.FontPreviewRefresh = function()
        for _, refresh in ipairs(UIK.previews) do pcall(refresh) end
    end
    Refresh()
    return box
end

-- --------------------------------------------------------------------------
-- A box holding an address to copy: themed, and read-only in effect
-- --------------------------------------------------------------------------

function UIK.CopyBox(parent, url, width)
    local box = UIK.EditBox(parent, width, "")
    -- The plain game font, no outline or shadow: the chat font's outline read as bold.
    addon.MenuFont(box, (GameFontHighlight:GetFont()), 13, "")
    if box.SetShadowColor then box:SetShadowColor(0, 0, 0, 0) end
    box.url = url
    box:SetText(url)
    box:SetCursorPosition(0)
    box:SetScript("OnTextChanged", function(self, userInput)
        if userInput then
            self:SetText(self.url)
            self:HighlightText()
        end
    end)
    box:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    function box:SetURL(value)
        self.url = value
        self:SetText(value)
    end
    return box
end

-- --------------------------------------------------------------------------
-- A small animated sample of how the words can be shown
-- --------------------------------------------------------------------------
-- style "bar": the subtitle bar (typed words, the word being read lit, in the player's colours);
-- "window": a quest window's text on paper; "head": a talking head's text, the word lit as it plays.
-- It follows the type-out and highlight settings and the reading font, and loops while it is on screen.

local SAMPLE = "The spirits here are restless, and dey ain't too happy about dat."

function UIK.WordPreview(parent, width, height, style)
    local box = CreateFrame("Frame", nil, parent)
    box:SetSize(width, height)
    box.bg = box:CreateTexture(nil, "BACKGROUND")
    box.bg:SetAllPoints()
    box.border = MakeBorder(box)
    box.name = Own(box:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"))
    box.name:SetPoint("TOPLEFT", box, "TOPLEFT", 10, -6)
    box.text = Own(box:CreateFontString(nil, "OVERLAY", "GameFontHighlight"))
    box.text.ssOwnType, box.name.ssOwnType = true, true
    box.text:SetPoint("TOPLEFT", box.name, "BOTTOMLEFT", 0, -3)
    box.text:SetPoint("RIGHT", box, "RIGHT", -10, 0)
    box.text:SetJustifyH("LEFT")
    box.text:SetJustifyV("TOP")
    box.text:SetWordWrap(true)
    local words, times, started
    local LENGTH = 7

    local function Paint()
        local theme = addon.Theme()
        local ink, edge, back, nameInk
        if style == "bar" then
            local c = addon.SubtitleColours and addon.SubtitleColours() or { text = theme.text, name = theme.title }
            back = c.back or { 0.05, 0.05, 0.07 }
            ink, nameInk, edge = c.text, c.name or theme.title, theme.line
            box.light = c.light
        elseif style == "window" then
            back, ink, nameInk, edge = { 0.83, 0.73, 0.55 }, { 0.2, 0.12, 0.06 }, { 0.27, 0.13, 0.05 }, { 0.35, 0.2, 0.1 }
            box.light = true
        elseif style == "box" then
            back, ink, nameInk, edge = theme.back, theme.text, theme.title, theme.line
            box.light = theme.light
        else
            back, ink, nameInk, edge = { 0.04, 0.06, 0.09 }, { 1, 1, 1 }, { 0.94, 0.82, 0.48 }, { 0.5, 0.45, 0.3 }
            box.light = false
        end
        box.bg:SetColorTexture(back[1], back[2], back[3], back[4] or (style == "bar" and 0.95 or 1))
        box.border:SetColor(edge[1], edge[2], edge[3], 0.9)
        box.name:SetTextColor(nameInk[1], nameInk[2], nameInk[3])
        box.text:SetTextColor(ink[1], ink[2], ink[3])
        local shadow = box.light and 0 or 1
        box.text:SetShadowColor(0, 0, 0, shadow)
        box.name:SetShadowColor(0, 0, 0, shadow)
        if style == "bar" and addon.ApplyReadingFont and addon.ApplyReadingFont(box.text, 14, "") then
            -- the player's reading font
        else
            box.text:SetFontObject("GameFontHighlight")
        end
        box.name:SetText(style == "window" and "Quest window" or (style == "head" and "Talking head" or (style == "box" and "Kinduru   You Remind Me of the Bird" or "Kinduru")))
    end

    local lastPreviewSig
    box:SetScript("OnShow", function()
        started = GetTime()
        lastPreviewSig = nil
        if addon.SubtitleWords and not words then
            words = addon.SubtitleWords(SAMPLE)
            times = addon.SubtitleWordTimes(words, LENGTH)
        end
        Paint()
    end)
    box:SetScript("OnUpdate", function()
        if not words or not started then return end
        local elapsed = (GetTime() - started) % (LENGTH + 2.5)
        local index = elapsed >= LENGTH and #words or addon.SubtitleWordAt(times, elapsed + 0.12)
        local db = SpeakStone_MainDB or {}
        local typeOut = style ~= "head" and style ~= "box" and db.subtitleTypeOut ~= false
        local highlight = db.subtitleHighlight ~= false and elapsed < LENGTH
        if elapsed >= LENGTH then index = #words end
        local code = addon.HighlightCode and addon.HighlightCode(box.light) or "|cfff0c94a"
        local sig = index .. ":" .. tostring(typeOut) .. tostring(highlight) .. code
        if sig == lastPreviewSig then return end
        lastPreviewSig = sig
        box.text:SetText(addon.SubtitleRender(words, index, typeOut, highlight, code))
    end)
    addon.ThemeRegister(function() if box:IsShown() then Paint() end end)
    UIK.previews = UIK.previews or {}
    UIK.previews[#UIK.previews + 1] = function() if box:IsShown() then Paint() end end
    addon.FontPreviewRefresh = function()
        for _, refresh in ipairs(UIK.previews) do pcall(refresh) end
    end
    box.Paint = Paint
    return box
end

-- --------------------------------------------------------------------------
-- A row of colour swatches for one setting, the last one opening the game's colour picker
-- --------------------------------------------------------------------------
-- list: { { key, label, rgb }, ... }; option: the saved setting (the picked colour is kept in option .. "Custom");
-- tip = { text for the default swatch, text for the others }.

function UIK.SwatchRow(parent, title, option, list, default, tip, labelWidth)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(600, 24)
    local label = Own(row:CreateFontString(nil, "ARTWORK", "GameFontHighlight"))
    label:SetPoint("LEFT", row, "LEFT", 0, 0)
    label:SetText(title)
    row.label = label
    local function Ink()
        local ui = UI()
        label:SetTextColor(ui.text[1], ui.text[2], ui.text[3])
        addon.ThemeShadow(label)
    end
    Track(label, Ink)
    local swatches = {}
    local function Paint()
        local chosen = SpeakStone_MainDB[option] or default
        for _, swatch in ipairs(swatches) do
            swatch.ring:SetShown(swatch.key == chosen)
        end
    end
    local function Notify()
        if addon.SpeechSettingChanged then addon.SpeechSettingChanged(option) end
    end
    local entries = {}
    for _, colour in ipairs(list or {}) do entries[#entries + 1] = colour end
    entries[#entries + 1] = { key = "custom", label = "Pick your own colour", rgb = { 0.5, 0.5, 0.5 }, custom = true }
    for i, colour in ipairs(entries) do
        local swatch = CreateFrame("Button", nil, row)
        swatch:SetSize(20, 20)
        swatch:SetPoint("LEFT", row, "LEFT", (labelWidth or 150) + (i - 1) * 28, 0)
        swatch.key = colour.key
        swatch.ring = swatch:CreateTexture(nil, "BACKGROUND")
        swatch.ring:SetPoint("TOPLEFT", -2, 2)
        swatch.ring:SetPoint("BOTTOMRIGHT", 2, -2)
        swatch.ring:SetColorTexture(1, 1, 1, 1)
        swatch.fill = swatch:CreateTexture(nil, "ARTWORK")
        swatch.fill:SetAllPoints()
        swatch.fill:SetColorTexture(colour.rgb[1], colour.rgb[2], colour.rgb[3], 1)
        if colour.key == default or colour.custom then
            local mark = Own(swatch:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"))
            mark:SetPoint("CENTER")
            mark:SetText(colour.custom and "+" or "A")
            mark:SetTextColor(0.1, 0.1, 0.1)
            mark:SetShadowColor(0, 0, 0, 0)
            swatch.mark = mark
        end
        if colour.custom then
            local function ShowCustom()
                local c = addon.CustomColour and addon.CustomColour(option)
                if c then
                    swatch.fill:SetColorTexture(c[1], c[2], c[3], 1)
                    swatch.mark:SetText("")
                else
                    swatch.fill:SetColorTexture(0.5, 0.5, 0.5, 1)
                    swatch.mark:SetText("+")
                end
            end
            ShowCustom()
            swatch:SetScript("OnClick", function()
                if not SpeakStone_MainDB then return end
                local saved = addon.CustomColour and addon.CustomColour(option) or { 0.9, 0.9, 0.9 }
                local before = { choice = SpeakStone_MainDB[option], custom = SpeakStone_MainDB[option .. "Custom"] }
                if ColorPickerFrame and ColorPickerFrame.SetupColorPickerAndShow then
                    local prevStrata = ColorPickerFrame.GetFrameStrata and ColorPickerFrame:GetFrameStrata()
                    local function RestoreStrata()
                        if prevStrata then
                            pcall(ColorPickerFrame.SetFrameStrata, ColorPickerFrame, prevStrata)
                            prevStrata = nil
                        end
                    end
                    pcall(ColorPickerFrame.SetFrameStrata, ColorPickerFrame, "FULLSCREEN_DIALOG")
                    ColorPickerFrame:SetupColorPickerAndShow({
                        r = saved[1], g = saved[2], b = saved[3], hasOpacity = false,
                        swatchFunc = function()
                            local r, g, b = ColorPickerFrame:GetColorRGB()
                            SpeakStone_MainDB[option .. "Custom"] = { r, g, b }
                            SpeakStone_MainDB[option] = "custom"
                            ShowCustom()
                            Paint()
                            Notify()
                        end,
                        cancelFunc = function()
                            RestoreStrata()
                            SpeakStone_MainDB[option] = before.choice
                            SpeakStone_MainDB[option .. "Custom"] = before.custom
                            ShowCustom()
                            Paint()
                            Notify()
                        end,
                    })
                    if prevStrata then
                        if not UIK.colorPickerStrataWatcher then
                            UIK.colorPickerStrataWatcher = CreateFrame("Frame", nil, ColorPickerFrame)
                            UIK.colorPickerStrataWatcher:SetScript("OnHide", function(self)
                                if self.restore then
                                    local fn = self.restore
                                    self.restore = nil
                                    fn()
                                end
                            end)
                        end
                        UIK.colorPickerStrataWatcher.restore = RestoreStrata
                    end
                else
                    print("|cff33ff99SpeakStone:|r the colour picker is not available on this client.")
                end
            end)
        else
            swatch:SetScript("OnClick", function()
                SpeakStone_MainDB[option] = colour.key
                Paint()
                Notify()
            end)
        end
        local body = colour.custom and "Choose any colour with the colour picker. Click again to change it."
            or (colour.key == default and tip[1] or tip[2])
        swatch:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(colour.label, 1, 0.82, 0)
            if body then GameTooltip:AddLine(body, 1, 1, 1, true) end
            GameTooltip:Show()
        end)
        swatch:SetScript("OnLeave", function() GameTooltip:Hide() end)
        swatches[#swatches + 1] = swatch
    end
    row:SetScript("OnShow", Paint)
    Paint()
    return row
end

-- --------------------------------------------------------------------------
-- A story on a storybook page: its words, with a drop capital when asked for
-- --------------------------------------------------------------------------
-- The Journal's lore pages (LoreBook.lua) and the first page of a book (QuestAudioLibraryUI.lua). A font string
-- cannot wrap its lines around a big first letter, so the text is three strings: the capital, the lines beside it
-- (lead) and everything under it (rest), cut at the word where the lead is full. Give it a frame of its own (a
-- scroll child): the strings sit at that frame's top left corner.
--   story:Set(plain, dropCap)   the text. dropCap asks for the capital; only text that opens with a capital letter
--                               and has no colour codes gets one
--   story:SetLit(text)          the same words with colour codes in them (the read-along's lit word): each string
--                               shows its part
--   story.fs                    stands in for one font string where the read-along wants one (SetText only)
--   story.height                how tall the text is, after Set
local CAP_FONT, CAP_SIZE, CAP_LINES = "Fonts\\MORPHEUS.TTF", 46, 3

-- A text with colour codes ("|cAARRGGBB ... |r", never nested) as runs of plain text, each with its code.
local function LitRuns(text)
    local runs, pos, i, code = {}, 0, 1, nil
    local n = #text
    while i <= n do
        local two = text:sub(i, i + 1)
        if two == "|c" then
            code = text:sub(i, i + 9)
            i = i + 10
        elseif two == "|r" then
            code = nil
            i = i + 2
        else
            local j = text:find("|", i + 1, true) or (n + 1)
            runs[#runs + 1] = { from = pos + 1, to = pos + (j - i), text = text:sub(i, j - 1), code = code }
            pos = pos + (j - i)
            i = j
        end
    end
    return runs
end

-- The part of those runs between two positions of the plain text, each piece's colour code reopened and closed.
local function LitPiece(runs, first, last)
    local out = {}
    for _, run in ipairs(runs) do
        local a, b = math.max(first, run.from), math.min(last, run.to)
        if a <= b then
            local piece = run.text:sub(a - run.from + 1, b - run.from + 1)
            out[#out + 1] = run.code and (run.code .. piece .. "|r") or piece
        end
    end
    return table.concat(out)
end
function UIK.LitPiece(text, first, last)
    return LitPiece(LitRuns(text), first, last)
end

function UIK.StoryText(parent, width, fontObject, spacing)
    local story = { width = width, height = 0, capLen = 0, leadEnd = 0, restStart = 1, plain = "", from = 1 }
    local gap = spacing or 0
    local function Words()
        local fs = Own(parent:CreateFontString(nil, "OVERLAY", fontObject or "QuestFont"))
        fs:SetJustifyH("LEFT")
        fs:SetJustifyV("TOP")
        fs:SetWordWrap(true)
        if spacing then fs:SetSpacing(spacing) end
        return fs
    end
    story.lead, story.rest = Words(), Words()
    story.cap = Own(parent:CreateFontString(nil, "OVERLAY", fontObject or "QuestFont"))
    story.cap:SetFont(CAP_FONT, CAP_SIZE, "")
    -- A client without that font keeps the story's own, large.
    local path = story.cap:GetFont()
    if type(path) ~= "string" or not path:upper():find("MORPHEUS", 1, true) then
        local own = story.lead:GetFont()
        if type(own) == "string" then story.cap:SetFont(own, CAP_SIZE - 8, "") end
    end
    story.cap:Hide()
    story.lead:Hide()

    function story:SetInk(r, g, b, capR, capG, capB)
        self.lead:SetTextColor(r, g, b)
        self.rest:SetTextColor(r, g, b)
        self.cap:SetTextColor(capR or r, capG or g, capB or b)
    end

    local function Plain()
        story.capLen, story.leadEnd, story.restStart = 0, story.from - 1, story.from
        story.cap:Hide()
        story.lead:SetText("")
        story.lead:Hide()
        story.rest:ClearAllPoints()
        story.rest:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
        story.rest:SetWidth(story.width)
        story.rest:SetText(story.from > 1 and story.plain:sub(story.from) or story.plain)
        story.height = story.rest:GetStringHeight() or 0
    end

    -- `from`: where the words shown start (a book's page that opens with the book's own name shows it in the
    -- heading only). The whole text stays `plain`, so the read-along's places still count from its first letter.
    function story:Set(plain, dropCap, from)
        plain = plain or ""
        self.plain = plain
        from = math.max(1, math.min(tonumber(from) or 1, #plain + 1))
        self.from = from
        if not (dropCap and plain:find("^%u[%l ]", from) and not plain:find("|", 1, true)) then
            return Plain()
        end
        self.cap:SetText(plain:sub(from, from))
        local capW = math.ceil(self.cap:GetStringWidth() or 0) + 6
        local leadW = self.width - capW
        if leadW < 80 then return Plain() end
        self.lead:SetWidth(leadW)
        -- How tall the lines beside the capital are, then the most words of the first paragraph that fit in them.
        self.lead:SetText(("A\n"):rep(CAP_LINES - 1) .. "A")
        local limit = (self.lead:GetStringHeight() or 0) + 1
        local paraEnd = (plain:find("\n", from, true) or (#plain + 1)) - 1
        local reach = math.min(paraEnd, from + 599)
        local cuts = {}
        for pos in plain:sub(from, reach):gmatch("() ") do
            if pos > 2 then cuts[#cuts + 1] = from + pos - 2 end
        end
        if reach == paraEnd then cuts[#cuts + 1] = paraEnd end
        if #cuts == 0 then return Plain() end
        local lo, hi = 1, #cuts
        while lo < hi do
            local mid = math.floor((lo + hi + 1) / 2)
            self.lead:SetText(plain:sub(from + 1, cuts[mid]))
            if (self.lead:GetStringHeight() or 0) <= limit then lo = mid else hi = mid - 1 end
        end
        self.capLen, self.leadEnd = 1, cuts[lo]
        self.restStart = plain:find("%S", self.leadEnd + 1) or (#plain + 1)
        self.lead:SetText(plain:sub(from + 1, self.leadEnd))
        self.rest:SetText(plain:sub(self.restStart))
        self.cap:ClearAllPoints()
        self.cap:SetPoint("TOPLEFT", parent, "TOPLEFT", -1, 3)
        self.cap:Show()
        self.lead:ClearAllPoints()
        self.lead:SetPoint("TOPLEFT", parent, "TOPLEFT", capW, 0)
        self.lead:Show()
        -- Under the capital: the lead's lines when it is full, the capital's own height when the paragraph is short.
        local block = math.max(self.lead:GetStringHeight() or 0, limit - 1)
        -- The rest carries on a line lower, or after a line's gap when the lead ended its paragraph.
        local between = plain:sub(self.leadEnd + 1, self.restStart - 1)
        local skip = between:find("\n", 1, true) and (limit - 1) / CAP_LINES or gap
        self.rest:ClearAllPoints()
        self.rest:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -(block + skip))
        self.rest:SetWidth(self.width)
        local restH = self.restStart <= #plain and (self.rest:GetStringHeight() or 0) or 0
        self.height = block + (restH > 0 and (skip + restH) or 0)
    end

    function story:SetLit(text)
        if self.capLen == 0 and self.from == 1 then
            self.rest:SetText(text)
            return
        end
        local runs = LitRuns(text)
        if self.capLen == 0 then
            self.rest:SetText(LitPiece(runs, self.from, #self.plain))
            return
        end
        self.lead:SetText(LitPiece(runs, self.from + 1, self.leadEnd))
        self.rest:SetText(LitPiece(runs, self.restStart, #self.plain))
    end
    story.fs = { SetText = function(_, text) story:SetLit(text or "") end }
    return story
end

-- Guide grid while a HUD frame is dragged (player request on CurseForge, 2026-12-21: "a guide line that appears
-- when moving HUD elements around to help center them on the screen"; owner, same day: a 4 x 3 grid, 4 wide and 3
-- down, with thicker lines; then a thickness, a colour and your own grid numbers in Settings > Advanced). Lines
-- split the screen into dragGridCols across and dragGridRows down, plus the screen's centre lines (one pixel thicker
-- and stronger). A line turns lit when the frame's centre is within GUIDE_SNAP of it, and a frame dropped there
-- snaps onto it (hold Shift while dropping to place it freely). Nothing exists until the first drag or preview, and
-- the OnUpdate runs only while the grid is shown. Calls are pcall'd: a guide must never stop a drag.
local GUIDE_SNAP = 16
local GRID_DEFAULTS = { cols = 4, rows = 3, width = 2, colour = "white" }
local GRID_MIN, GRID_MAX = 1, 12
local GRID_WIDTH_MIN, GRID_WIDTH_MAX = 1, 6
local CENTRE_ALPHA, GRID_ALPHA = 0.6, 0.35
local GUIDE_GOLD = { 1, 0.82, 0 }
local guides
local dragTarget, previewUntil   -- the frame being dragged; when a preview ends (kept off the frame)

addon.GridColours = {
    { key = "white", label = "White", rgb = { 1, 1, 1 } },
    { key = "gold", label = "Gold", rgb = { 1, 0.82, 0 } },
    { key = "cyan", label = "Cyan", rgb = { 0.2, 0.9, 1 } },
    { key = "green", label = "Green", rgb = { 0.3, 1, 0.4 } },
    { key = "red", label = "Red", rgb = { 1, 0.25, 0.25 } },
    { key = "magenta", label = "Magenta", rgb = { 1, 0.3, 1 } },
    { key = "black", label = "Black", rgb = { 0, 0, 0 } },
}

local function Whole(v, lo, hi, default)
    v = tonumber(v)
    if not v then return default end
    return math.max(lo, math.min(hi, math.floor(v + 0.5)))
end

-- The grid as the player set it: columns, rows, line width, colour {r, g, b} and the lit colour.
function UIK.GridSettings()
    local db = SpeakStone_MainDB or {}
    local cols = Whole(db.dragGridCols, GRID_MIN, GRID_MAX, GRID_DEFAULTS.cols)
    local rows = Whole(db.dragGridRows, GRID_MIN, GRID_MAX, GRID_DEFAULTS.rows)
    local width = Whole(db.dragGridWidth, GRID_WIDTH_MIN, GRID_WIDTH_MAX, GRID_DEFAULTS.width)
    local key = db.dragGridColour or GRID_DEFAULTS.colour
    local rgb
    if key == "custom" and addon.CustomColour then rgb = addon.CustomColour("dragGridColour") end
    if not rgb then
        for _, c in ipairs(addon.GridColours) do
            if c.key == key then rgb = c.rgb end
        end
    end
    rgb = rgb or addon.GridColours[1].rgb
    -- Lit is gold, or white when the grid itself is gold-ish (it would not show).
    local lit = GUIDE_GOLD
    if rgb[1] > 0.8 and rgb[2] > 0.6 and rgb[3] < 0.4 then lit = { 1, 1, 1 } end
    return cols, rows, width, rgb, lit
end

-- Where the lines are, as offsets from the screen's centre in UIParent units: across (vertical lines) and up/down.
-- The centre comes first in each list.
local function GuideLines(cols, rows)
    local w, h = UIParent:GetWidth(), UIParent:GetHeight()
    local xs, ys = { 0 }, { 0 }
    for k = 1, cols - 1 do
        local x = (k / cols - 0.5) * w
        if math.abs(x) > 0.5 then xs[#xs + 1] = x end
    end
    for k = 1, rows - 1 do
        local y = (k / rows - 0.5) * h
        if math.abs(y) > 0.5 then ys[#ys + 1] = y end
    end
    return xs, ys
end

-- The frame's centre minus the screen's, in UIParent units (the frame may have its own scale).
local function CentreOffset(target)
    local fx, fy = target:GetCenter()
    if not fx then return nil end
    local ratio = target:GetEffectiveScale() / UIParent:GetEffectiveScale()
    return fx * ratio - UIParent:GetWidth() / 2, fy * ratio - UIParent:GetHeight() / 2
end

-- The line nearest d within GUIDE_SNAP, or nil.
local function Nearest(list, d)
    local best, bestGap
    for _, v in ipairs(list) do
        local gap = math.abs(d - v)
        if gap < GUIDE_SNAP and (not bestGap or gap < bestGap) then best, bestGap = v, gap end
    end
    return best
end

local function Paint(line, lit)
    local c = lit and guides.lit or guides.rgb
    line:SetColorTexture(c[1], c[2], c[3], lit and 0.95 or line.alpha)
end

-- Lines are kept and reused across drags (a texture cannot be freed).
local function Line(i, vertical, at, width, alpha)
    local line = guides.pool[i]
    if not line then
        line = guides:CreateTexture(nil, "OVERLAY")
        guides.pool[i] = line
    end
    line.vertical, line.at, line.alpha = vertical, at, alpha
    line:ClearAllPoints()
    if vertical then
        line:SetPoint("TOP", guides, "TOP", at, 0)
        line:SetPoint("BOTTOM", guides, "BOTTOM", at, 0)
        line:SetWidth(width)
    else
        line:SetPoint("LEFT", guides, "LEFT", 0, at)
        line:SetPoint("RIGHT", guides, "RIGHT", 0, at)
        line:SetHeight(width)
    end
    line:Show()
    guides.lines[#guides.lines + 1] = line
end

-- (Re)laid at each drag start or preview, so a changed setting, screen size or UI scale is picked up.
local function LayGuides()
    if not guides then
        guides = CreateFrame("Frame", nil, UIParent)
        guides:SetAllPoints(UIParent)
        guides:SetFrameStrata("BACKGROUND")
        guides:EnableMouse(false)
        guides.pool, guides.lines = {}, {}
        guides:SetScript("OnUpdate", function(self)
            if previewUntil and GetTime and GetTime() >= previewUntil then
                previewUntil = nil
                self:Hide()
                return
            end
            local target = dragTarget
            if not target then return end
            local dx, dy = CentreOffset(target)
            local nx = dx and Nearest(self.xs, dx)
            local ny = dy and Nearest(self.ys, dy)
            for _, line in ipairs(self.lines) do
                Paint(line, line.at == (line.vertical and nx or ny))
            end
        end)
    end
    for _, line in ipairs(guides.pool) do line:Hide() end
    guides.lines = {}
    local cols, rows, width, rgb, lit = UIK.GridSettings()
    guides.rgb, guides.lit = rgb, lit
    guides.xs, guides.ys = GuideLines(cols, rows)
    local n = 0
    for i, x in ipairs(guides.xs) do
        n = n + 1
        Line(n, true, x, i == 1 and width + 1 or width, i == 1 and CENTRE_ALPHA or GRID_ALPHA)
    end
    for i, y in ipairs(guides.ys) do
        n = n + 1
        Line(n, false, y, i == 1 and width + 1 or width, i == 1 and CENTRE_ALPHA or GRID_ALPHA)
    end
    for _, line in ipairs(guides.lines) do Paint(line, false) end
end

-- Off in Settings > Advanced ("Guide grid when moving"): no grid and no snap.
local function GridOn()
    return not (SpeakStone_MainDB and SpeakStone_MainDB.dragGrid == false)
end

-- Call from OnDragStart, after StartMoving.
function UIK.DragGuidesStart(target)
    if not GridOn() then return end
    pcall(function()
        LayGuides()
        dragTarget, previewUntil = target, nil
        guides:Show()
    end)
end

-- Shows the grid for a few seconds as it is set (Settings > Advanced), unless a drag is on.
function UIK.PreviewDragGrid(seconds)
    if not GridOn() then
        if guides and not dragTarget then guides:Hide() end
        return
    end
    pcall(function()
        if dragTarget then return end
        LayGuides()
        previewUntil = GetTime and (GetTime() + (seconds or 3)) or nil
        guides:Show()
    end)
end

-- Call from OnDragStop, after StopMovingOrSizing and before the position is saved: hides the grid and snaps the
-- frame's centre onto a line it was dropped near.
function UIK.DragGuidesStop(target)
    pcall(function()
        if not guides then return end
        local dragging = dragTarget ~= nil
        guides:Hide()
        dragTarget, previewUntil = nil, nil
        if not dragging or not GridOn() then return end
        if IsShiftKeyDown and IsShiftKeyDown() then return end
        local dx, dy = CentreOffset(target)
        if not dx then return end
        local nx, ny = Nearest(guides.xs, dx), Nearest(guides.ys, dy)
        local sx = nx and (dx - nx) or 0
        local sy = ny and (dy - ny) or 0
        if sx == 0 and sy == 0 then return end
        local point, rel, relPoint, x, y = target:GetPoint(1)
        if not point then return end
        -- Offsets are in the frame's own units.
        local ratio = UIParent:GetEffectiveScale() / target:GetEffectiveScale()
        target:ClearAllPoints()
        target:SetPoint(point, rel or UIParent, relPoint or point, (x or 0) - sx * ratio, (y or 0) - sy * ratio)
    end)
end
