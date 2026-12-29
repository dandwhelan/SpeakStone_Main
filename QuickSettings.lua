local addonName, addon = ...

-- How SpeakStone behaves, said as one sentence whose changeable parts are buttons:
--   "Read quests, greetings and books aloud as soon as they open, show the words in the speech bar,
--    mute Blizzard's own voices and keep reading in fights."
-- The settings window's Home page and the first-run page both use it, so a player meets the same words twice
-- and nothing on the first page is new later.
--
-- Also here, because the settings window, the sentence, the first-run page and the minimap menu all need them:
--   addon.SettingModes  choices that pack several saved options into one (where the words appear, combat, ...)
--   addon.ApplyQuickPreset  the "Start from" presets (Tutorial.lua's profiles plus TV / Sofa)
--   addon.PlaySampleLine    a voiced line from an installed pack, to hear the voices
--   UIK.PopupMenu           a small menu that opens beside a button (the sentence's words, the minimap button)

local UIK = addon.UIK

local function DB()
    SpeakStone_MainDB = SpeakStone_MainDB or {}
    return SpeakStone_MainDB
end

local function Notify(key)
    if addon.SpeechSettingChanged then addon.SpeechSettingChanged(key) end
end

local function RefreshAll()
    if addon.RefreshSettingChecks then pcall(addon.RefreshSettingChecks) end
    if addon.RefreshPlayLabels then pcall(addon.RefreshPlayLabels) end
end

-- --------------------------------------------------------------------------
-- Modes: one choice over several saved options
-- --------------------------------------------------------------------------

local Modes = {}
addon.SettingModes = Modes

-- What appears when you walk away from the window: "bar", "floating", "subtitles" or "none".
-- Floating is the speech bar drawn see-through (speechBar = "float", SpeechFrame.lua).
function Modes.WalkAway()
    local db = DB()
    if db.showSubtitles then return "subtitles" end
    if db.showSpeechFrame ~= false then return db.speechBar == "float" and "floating" or "bar" end
    return "none"
end

function Modes.SetWalkAway(mode)
    local db = DB()
    if mode == "bar" or mode == "floating" then
        db.showSubtitles = false
        db.showSpeechFrame = true
        local was = db.speechBar
        if mode == "floating" and was ~= "float" then
            -- Kept, so going back to the speech bar gives the one the player had.
            db.speechBarBeforeFloat = was
            db.speechBar = "float"
            Notify("speechBar")
        elseif mode == "bar" and was == "float" then
            local before = db.speechBarBeforeFloat
            db.speechBar = (before == "large" or addon.SpeechLooks[before]) and before or "small"
            Notify("speechBar")
        end
    elseif mode == "subtitles" then
        db.showSubtitles = true
    else
        db.showSubtitles = false
        db.showSpeechFrame = false
    end
    Notify("showSubtitles")
    Notify("showSpeechFrame")
end

-- The speech bar's size: "compact", "full" or "tv".
function Modes.BarLayout()
    local db = DB()
    if db.speechTVAlways then return "tv" end
    if db.speechCompact then return "compact" end
    return "full"
end

function Modes.SetBarLayout(mode)
    local db = DB()
    if mode == "compact" then
        db.speechCompact, db.speechFitText, db.speechTVAlways, db.speechAutoScroll = true, false, false, true
    elseif mode == "tv" then
        db.speechCompact, db.speechFitText, db.speechTVAlways, db.speechAutoScroll = true, false, true, true
    else
        db.speechCompact, db.speechFitText, db.speechTVAlways = false, true, false
    end
    Notify("speechCompact")
    Notify("speechFitText")
    Notify("speechTVAlways")
end

-- A line that would start during a fight: "play", "wait" (hold it until the fight ends) or "skip".
function Modes.Combat()
    local db = DB()
    if db.pauseAutoPlayInCombat then return "skip" end
    if db.waitForCombatEnd then return "wait" end
    return "play"
end

function Modes.SetCombat(mode)
    local db = DB()
    db.pauseAutoPlayInCombat = (mode == "skip")
    db.waitForCombatEnd = (mode == "wait")
    Notify("waitForCombatEnd")
end

-- Vendors and trainers with nothing else to say: "read" the greeting and open, open "silent", or "off".
function Modes.Service()
    local db = DB()
    if db.skipServiceGossip == false then return "off" end
    return db.serviceGossipRead == false and "silent" or "read"
end

function Modes.SetService(mode)
    local db = DB()
    db.skipServiceGossip = mode ~= "off"
    db.serviceGossipRead = mode ~= "silent"
    Notify("skipServiceGossip")
end

-- The speech bar and subtitle box fade and glide at one of four speeds, or not at all.
Modes.ANIM_SPEEDS = { max = 3, fast = 1.6, normal = 1, slow = 0.6 }

function Modes.Anim()
    local db = DB()
    if db.speechAnimate == false then return "off" end
    local v = tonumber(db.speechAnimSpeed) or 1
    local best, gap = "normal", math.huge
    for key, speed in pairs(Modes.ANIM_SPEEDS) do
        if math.abs(speed - v) < gap then best, gap = key, math.abs(speed - v) end
    end
    return best
end

function Modes.SetAnim(mode)
    local db = DB()
    db.speechAnimate = mode ~= "off"
    if Modes.ANIM_SPEEDS[mode] then db.speechAnimSpeed = Modes.ANIM_SPEEDS[mode] end
    Notify("speechAnimate")
end

-- "auto": lines start as their window opens; "manual": only from a Play button or the key.
function Modes.Reading()
    return DB().autoPlayEnabled and "auto" or "manual"
end

function Modes.SetReading(mode)
    DB().autoPlayEnabled = (mode == "auto")
    Notify("autoPlayEnabled")
end

-- Blizzard's own voice lines: "mute" them so SpeakStone starts at once, or "wait" for them to finish.
function Modes.Blizzard()
    return DB().muteGossip and "mute" or "wait"
end

function Modes.SetBlizzard(mode)
    DB().muteGossip = (mode == "mute")
    Notify("muteGossip")
end

-- What is read on its own while Reading is "auto".
Modes.KINDS = {
    { key = "autoPlayQuests", word = "quests", label = "Quests",
      tip = "Quest descriptions, progress and completion text." },
    { key = "autoPlayGossip", word = "greetings", label = "NPC greetings",
      tip = "What an NPC says when you first talk to them." },
    { key = "autoPlayItemText", word = "books", label = "Books, letters and plaques",
      tip = "Tomes, scrolls, letters and dungeon plaques." },
}

-- "a", "a and b", "a, b and c"; `none` (or "nothing") for an empty list.
function addon.JoinWords(list, none)
    if #list == 0 then return none or "nothing" end
    if #list == 1 then return list[1] end
    return table.concat(list, ", ", 1, #list - 1) .. " and " .. list[#list]
end

function Modes.KindsText()
    local on = {}
    for _, kind in ipairs(Modes.KINDS) do
        if DB()[kind.key] then on[#on + 1] = kind.word end
    end
    return addon.JoinWords(on)
end

-- --------------------------------------------------------------------------
-- Quick presets ("Start from")
-- --------------------------------------------------------------------------

addon.QUICK_PRESETS = {
    { key = "full", label = "Full", tip = "Quests, greetings and books read aloud. Blizzard's own voices muted." },
    { key = "story", label = "Story only", tip = "Quests and books read; passing NPC greetings stay quiet." },
    { key = "blizzard", label = "Blizzard first", tip = "Blizzard's own voice lines play; SpeakStone voices the rest." },
    { key = "manual", label = "Manual", tip = "Nothing starts on its own: press Read Quest, a Play button or F6." },
    { key = "tv", label = "TV / Sofa", tip = "Big gliding text, quests accepted and queued for you, the bar out of the way in fights." },
}

-- Playing from the sofa, for the preset, the Controller & TV page and the setup alike: the TV size with its own text,
-- quests taken and queued, the bar out of the way in fights. pad: a controller is in hand, so its prompts too.
function addon.ApplySofa(pad)
    local db = DB()
    if pad and addon.SetControllerLayout and not (db.controllerLayout == "XBOX" or db.controllerLayout == "PS") then
        addon.SetControllerLayout((addon.ControllerDetect and addon.ControllerDetect()) or "XBOX")
    end
    addon.UseTVSize(true)
    db.speechTVSize, db.speechTVScale, db.speechTVTextSize = nil, nil, nil
    db.speechCompact = true
    db.speechFitText = false
    db.speechCombat = "hide"
    db.speechHideOnTaxi = false
    db.controllerRumble = true
    db.controllerShowLegend = true
    db.autoAcceptQuests = true
    db.queueQuestSpeech = true
    db.showSpeechFrame = true
    db.showSubtitles = false
    Notify("showSubtitles")
    Notify("speechCompact")
    Notify("queueQuestSpeech")
end

-- The TV size while a controller is in use. The small bar and Floating have none (owner 2026-12-05), so they make way
-- for the large bar, and come back with the next preset that is not the sofa's.
function addon.UseTVSize(on)
    local db = DB()
    if on and not addon.SpeechLooks[db.speechBar] and db.speechBar ~= "large" then
        db.speechBarBeforeTV = db.speechBar
        db.speechBar = "large"
        Notify("speechBar")
    end
    db.speechTVOnPad = on and true or false
    db.speechAutoScroll = true
    if on and addon.SpeechFrameResetPosition then addon.SpeechFrameResetPosition() end
    Notify("speechTVOnPad")
end

function addon.ApplyQuickPreset(key)
    local db = DB()
    if addon.ApplyProfile then addon.ApplyProfile(key == "tv" and "full" or key) end
    if key == "tv" then
        addon.ApplySofa()
        db.speechTVAlways = true
        db.profile = "tv"
        Notify("speechTVAlways")
    elseif db.speechBarBeforeTV then
        if db.speechBar == "large" then
            db.speechBar = db.speechBarBeforeTV
            Notify("speechBar")
        end
        db.speechBarBeforeTV = nil
    end
    RefreshAll()
end

-- --------------------------------------------------------------------------
-- A voiced line to listen to
-- --------------------------------------------------------------------------

local sample
-- Plays a line from an installed voice pack (a different one each time where it can). False when no pack is in.
function addon.PlaySampleLine()
    if sample and sample.Stop then pcall(sample.Stop, sample) end
    sample = nil
    local files, packs = {}, {}
    for packName, soundLengths in pairs(addon.soundSources or {}) do
        if packName ~= addonName and type(soundLengths) == "table" then
            for file in pairs(soundLengths) do
                files[#files + 1] = file
                packs[#packs + 1] = packName
                if #files >= 400 then break end
            end
        end
        if #files >= 400 then break end
    end
    if #files == 0 or not addon.PlayClip then return false end
    -- Quest descriptions first: they are the longest and most typical lines.
    local pick
    for _ = 1, 12 do
        local i = math.random(#files)
        if files[i]:find("_description") then pick = i break end
        pick = pick or i
    end
    sample = addon.PlayClip("Interface\\AddOns\\" .. packs[pick] .. "\\Sounds\\" .. files[pick], addon.VoiceChannel())
    return sample ~= nil
end

function addon.StopSampleLine()
    if sample and sample.Stop then pcall(sample.Stop, sample) end
    sample = nil
end

-- --------------------------------------------------------------------------
-- Pop-up menu
-- --------------------------------------------------------------------------
-- items (a list, or a function returning one, re-read when a keepOpen row is clicked):
--   { label, onClick, checked = true/false/nil, hint = "right-hand note", tip, disabled, keepOpen }
--   { header = "Group name" }    { divider = true }
-- opts: title, subtitle (drawn at the top), point = { "TOPRIGHT", anchor, "BOTTOMLEFT", x, y }.
-- One menu exists at a time; opening it again from the same button closes it.

local popup
local ROW_H, HEAD_H, DIV_H = 22, 20, 9

local function PaintPopup()
    if not popup then return end
    local ui = addon.MenuTheme().ui
    popup.bg:SetColorTexture(ui.box.bg[1], ui.box.bg[2], ui.box.bg[3], 0.98)
    popup.border:SetColor(ui.edge[1], ui.edge[2], ui.edge[3], 1)
end

local function BuildPopup()
    popup = CreateFrame("Frame", "SpeakStonePopupMenu", UIParent)
    popup:SetFrameStrata("TOOLTIP")
    popup:SetToplevel(true)
    popup:SetClampedToScreen(true)
    popup:EnableMouse(true)
    popup:Hide()
    popup.bg = popup:CreateTexture(nil, "BACKGROUND")
    popup.bg:SetAllPoints()
    popup.border = UIK.MakeBorder(popup)
    popup.title = popup:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    popup.title.ssRole = false
    popup.title:SetPoint("TOPLEFT", popup, "TOPLEFT", 10, -8)
    popup.subtitle = popup:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    popup.subtitle.ssRole = false
    popup.subtitle:SetPoint("TOPLEFT", popup.title, "BOTTOMLEFT", 0, -3)
    popup.subtitle:SetJustifyH("LEFT")
    popup.rows = {}
    tinsert(UISpecialFrames, "SpeakStonePopupMenu")
    -- A click anywhere else closes it (as UIK.Dropdown's list does).
    popup:SetScript("OnUpdate", function(self)
        if IsMouseButtonDown and (IsMouseButtonDown("LeftButton") or IsMouseButtonDown("RightButton"))
            and not self:IsMouseOver() and not (self.anchor and self.anchor.IsMouseOver and self.anchor:IsMouseOver()) then
            self:Hide()
        end
    end)
    popup:SetScript("OnHide", function(self)
        if UIK.openMenu == self then UIK.openMenu = nil end
    end)
    if addon.ThemeRegister then addon.ThemeRegister(PaintPopup) end
end

local function PopupRow(i)
    local row = popup.rows[i]
    if row then return row end
    row = CreateFrame("Button", nil, popup)
    row.hover = row:CreateTexture(nil, "HIGHLIGHT")
    row.hover:SetAllPoints()
    row.check = row:CreateTexture(nil, "ARTWORK")
    row.check:SetSize(14, 14)
    row.check:SetPoint("LEFT", row, "LEFT", 8, 0)
    row.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.text.ssRole = false
    row.text:SetPoint("LEFT", row, "LEFT", 26, 0)
    row.text:SetJustifyH("LEFT")
    row.text:SetWordWrap(false)   -- a label held to the room left ends in "..." on its one line
    row.hint = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.hint.ssRole = false
    row.hint:SetPoint("RIGHT", row, "RIGHT", -10, 0)
    row.line = row:CreateTexture(nil, "ARTWORK")
    row.line:SetHeight(1)
    row.line:SetPoint("LEFT", row, "LEFT", 8, 0)
    row.line:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    popup.rows[i] = row
    return row
end

local function FillPopup()
    local ui = addon.MenuTheme().ui
    local items = type(popup.source) == "function" and popup.source() or popup.source or {}
    local opts = popup.opts or {}
    popup.title:SetText(opts.title or "")
    popup.title:SetShown(opts.title ~= nil)
    popup.title:SetTextColor(ui.title[1], ui.title[2], ui.title[3])
    popup.subtitle:SetText(opts.subtitle or "")
    popup.subtitle:SetShown(opts.subtitle ~= nil)
    popup.subtitle:SetTextColor(ui.dim[1], ui.dim[2], ui.dim[3])
    addon.ThemeShadow(popup.title)
    addon.ThemeShadow(popup.subtitle)
    -- The theme's typeface goes on before anything is measured.
    addon.MenuType(popup.title)
    addon.MenuType(popup.subtitle)

    local width = math.max(opts.width or 200, (opts.title and popup.title:GetStringWidth() + 24) or 0)
    local top = 4
    if opts.title then top = top + 18 end
    if opts.subtitle then
        popup.subtitle:SetWidth(math.max(width - 20, 180))
        top = top + popup.subtitle:GetStringHeight() + 6
    end
    local y = top
    local labelled = {}
    for i, item in ipairs(items) do
        local row = PopupRow(i)
        row:Show()
        row.text:SetWidth(0)   -- measured at its own width; held back below only if the menu cannot grow to it
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", popup, "TOPLEFT", 3, -y)
        row:SetPoint("TOPRIGHT", popup, "TOPRIGHT", -3, -y)
        row.check:Hide()
        addon.MenuType(row.hint)
        row.hint:SetText(item.hint or "")
        row.line:SetShown(item.divider == true)
        row.line:SetColorTexture(ui.divider[1], ui.divider[2], ui.divider[3], ui.divider[4] or 1)
        row.hover:SetColorTexture(ui.hover[1], ui.hover[2], ui.hover[3], ui.hover[4] or 0.1)
        row:SetScript("OnEnter", nil)
        row:SetScript("OnLeave", nil)
        if item.divider then
            row:SetHeight(DIV_H)
            row.text:SetText("")
            row:EnableMouse(false)
            y = y + DIV_H
        elseif item.header then
            row:SetHeight(HEAD_H)
            row.text:SetFontObject("GameFontNormalSmall")
            addon.MenuType(row.text)
            row.text:SetText(item.header)
            row.text:SetPoint("LEFT", row, "LEFT", 10, -2)
            row.text:SetTextColor(ui.accent[1], ui.accent[2], ui.accent[3])
            row:EnableMouse(false)
            y = y + HEAD_H
        else
            row:SetHeight(ROW_H)
            row:EnableMouse(true)
            row.text:SetFontObject("GameFontHighlight")
            addon.MenuType(row.text)
            row.text:SetPoint("LEFT", row, "LEFT", 26, 0)
            row.text:SetText(item.label or "")
            local ink = item.disabled and ui.off or ui.text
            row.text:SetTextColor(ink[1], ink[2], ink[3])
            row.hint:SetTextColor(ui.dim[1], ui.dim[2], ui.dim[3])
            if item.checked then
                row.check:Show()
                row.check:SetVertexColor(ui.accent[1], ui.accent[2], ui.accent[3])
            end
            row:SetScript("OnClick", function()
                if item.disabled then return end
                if item.keepOpen then
                    if item.onClick then item.onClick() end
                    FillPopup()
                else
                    popup:Hide()
                    if item.onClick then item.onClick() end
                end
            end)
            if item.tip then
                row:SetScript("OnEnter", function(self)
                    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                    GameTooltip:AddLine(item.label or "", 1, 0.82, 0)
                    GameTooltip:AddLine(item.tip, 1, 1, 1, true)
                    GameTooltip:Show()
                end)
                row:SetScript("OnLeave", function() GameTooltip:Hide() end)
            end
            row.ssTextW = row.text:GetStringWidth()
            row.ssHintW = item.hint and (row.hint:GetStringWidth() + 12) or 0
            labelled[#labelled + 1] = row
            local need = 26 + row.ssTextW + 24 + row.ssHintW
            if need > width then width = need end
            y = y + ROW_H
        end
        addon.ThemeShadow(row.text)
        addon.ThemeShadow(row.hint)
    end
    for i = #items + 1, #popup.rows do
        popup.rows[i]:Hide()
    end
    width = math.min(width, 420)
    -- A label too long for the widest menu stops short of its hint instead of running under it and past the edge
    -- (32 full-width CJK characters are about 390 px: Fable review, 2026-12-07).
    for _, row in ipairs(labelled) do
        local room = width - 6 - 26 - 10 - row.ssHintW
        if row.ssTextW > room then row.text:SetWidth(math.max(20, room)) end
    end
    popup:SetSize(width, y + 4)
end

function UIK.PopupMenu(anchor, items, opts)
    if not popup then BuildPopup() end
    if popup:IsShown() and popup.anchor == anchor then
        popup:Hide()
        return nil
    end
    popup.anchor, popup.source, popup.opts = anchor, items, opts or {}
    PaintPopup()
    FillPopup()
    popup:ClearAllPoints()
    local p = popup.opts.point
    if p then
        popup:SetPoint(p[1], p[2] or anchor, p[3], p[4] or 0, p[5] or 0)
    else
        popup:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
    end
    popup:Show()
    UIK.openMenu = popup  -- the controller (Gamepad.lua) steps into the open menu
    return popup
end

function UIK.ClosePopupMenu()
    if popup then popup:Hide() end
end

-- --------------------------------------------------------------------------
-- The sentence
-- --------------------------------------------------------------------------

local SHOW_PHRASE = {
    bar = "show the words in the speech bar",
    floating = "show the words floating over the world",
    subtitles = "show the words as subtitles",
    none = "show no words on screen",
}
local BLIZZARD_PHRASE = {
    mute = "mute Blizzard's own voices",
    wait = "let Blizzard's voices finish first",
}
local COMBAT_PHRASE = {
    play = "keep reading in fights",
    wait = "wait for fights to end",
    skip = "stay quiet in fights",
}

-- Each changeable word: its menu. `changed` runs after any choice (the sentence redraws and tells its owner).
local function KindsMenu()
    local items = { { header = "Read these on their own" } }
    for _, kind in ipairs(Modes.KINDS) do
        items[#items + 1] = {
            label = kind.label, tip = kind.tip, keepOpen = true,
            checked = DB()[kind.key] and true or false,
            onClick = function()
                DB()[kind.key] = not DB()[kind.key]
                Notify(kind.key)
            end,
        }
    end
    return items
end

local function ChoiceMenu(current, choices, set)
    local items = {}
    for _, c in ipairs(choices) do
        items[#items + 1] = { label = c[2], tip = c[3], checked = current == c[1], onClick = function() set(c[1]) end }
    end
    return items
end

local function Tokens()
    local auto = Modes.Reading() == "auto"
    local t = {}
    t[#t + 1] = { text = "Read" }
    if auto then
        t[#t + 1] = { word = "kinds", text = Modes.KindsText(), menu = KindsMenu,
                      title = "What is read on its own" }
    else
        t[#t + 1] = { text = "lines" }
    end
    t[#t + 1] = { text = "aloud" }
    t[#t + 1] = { word = "timing", text = auto and "as soon as they open" or "only when I press Play",
                  title = "When a line starts",
                  menu = function()
                      return ChoiceMenu(Modes.Reading(), {
                          { "auto", "As soon as the window opens", "Quest, greeting and book windows start reading by themselves." },
                          { "manual", "Only when I press Play", "Nothing starts on its own: Read Quest, a Play button or F6 starts a line." },
                      }, Modes.SetReading)
                  end }
    t[#t + 1] = { text = ",", glue = true }
    t[#t + 1] = { word = "show", text = SHOW_PHRASE[Modes.WalkAway()], title = "When you walk away",
                  menu = function()
                      return ChoiceMenu(Modes.WalkAway(), {
                          { "bar", "In the speech bar", "The speaker's face and name with the words, and Pause and Replay when you point at it." },
                          { "floating", "Floating over the world", "See-through: the name and the words with no panel. Its buttons show when you point at it." },
                          { "subtitles", "As subtitles", "Only the words, centred like a film's." },
                          { "none", "Nowhere: sound alone", "Nothing is drawn; the voice still plays." },
                      }, Modes.SetWalkAway)
                  end }
    t[#t + 1] = { text = ",", glue = true }
    t[#t + 1] = { word = "blizzard", text = BLIZZARD_PHRASE[Modes.Blizzard()], title = "Blizzard's own voice lines",
                  menu = function()
                      return ChoiceMenu(Modes.Blizzard(), {
                          { "mute", "Mute them, start at once", "The game's own greeting and quest voices are silenced while SpeakStone reads." },
                          { "wait", "Let them finish, then read", "SpeakStone waits for the game's own line before it starts (Sound page: how long)." },
                      }, Modes.SetBlizzard)
                  end }
    t[#t + 1] = { text = "and" }
    t[#t + 1] = { word = "combat", text = COMBAT_PHRASE[Modes.Combat()], title = "A line that starts in a fight",
                  menu = function()
                      return ChoiceMenu(Modes.Combat(), {
                          { "play", "Keep reading", "Lines start as usual during combat." },
                          { "wait", "Wait for the fight to end", "A quest line is held until combat is over, then read." },
                          { "skip", "Stay quiet", "Nothing starts by itself in combat; a Play button still works." },
                      }, Modes.SetCombat)
                  end }
    t[#t + 1] = { text = ".", glue = true }
    return t
end
addon.SentenceTokens = Tokens

-- The sentence as plain text (for tests and tooltips).
function addon.SentenceText()
    local out = ""
    for i, tok in ipairs(Tokens()) do
        if i > 1 and not tok.glue then out = out .. " " end
        out = out .. tok.text
    end
    return out
end

-- The clickable phrases use the theme's accent, the colour of the rest of the add-on, underlined; the text around
-- them says "underlined text", never a colour (owner 2026-12-06: "gold" read as brown on parchment).
-- addon.Sentence(parent, width [, fontObject]) -> frame with :Refresh(), .height and .onChange (set by the owner).
function addon.Sentence(parent, width, fontObject)
    local s = CreateFrame("Frame", nil, parent)
    s:SetSize(width, 30)
    s.pieces = {}
    s.height = 30
    local font = fontObject or "GameFontHighlightLarge"
    local LINE, SPACE, PAD = 26, 5, 5

    local function Piece(i)
        local p = s.pieces[i]
        if p then return p end
        p = CreateFrame("Button", nil, s)
        p.bg = p:CreateTexture(nil, "BACKGROUND")
        p.bg:SetPoint("TOPLEFT", 0, -1)
        p.bg:SetPoint("BOTTOMRIGHT", 0, 3)
        p.under = p:CreateTexture(nil, "ARTWORK")
        p.under:SetHeight(2)
        p.under:SetPoint("BOTTOMLEFT", 0, 3)
        p.under:SetPoint("BOTTOMRIGHT", 0, 3)
        p.label = p:CreateFontString(nil, "OVERLAY", font)
        p.label.ssRole = false
        p.label:SetPoint("LEFT", p, "LEFT", 0, 1)
        p:SetScript("OnEnter", function(self)
            self.over = true
            s:PaintPiece(self)
            if self.tok and self.tok.title then
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:AddLine(self.tok.title, 1, 0.82, 0)
                GameTooltip:AddLine("Click to change.", 1, 1, 1)
                GameTooltip:Show()
            end
        end)
        p:SetScript("OnLeave", function(self)
            self.over = false
            s:PaintPiece(self)
            GameTooltip:Hide()
        end)
        p:SetScript("OnClick", function(self)
            local tok = self.tok
            if not (tok and tok.menu) then return end
            GameTooltip:Hide()
            UIK.PopupMenu(self, function()
                -- Re-read the menu each fill so a keepOpen row shows its new tick.
                local items = tok.menu()
                for _, item in ipairs(items) do
                    local click = item.onClick
                    if click then
                        item.onClick = function()
                            click()
                            RefreshAll()
                            s:Refresh()
                            if s.onChange then s.onChange() end
                        end
                    end
                end
                return items
            end, { title = tok.title, point = { "TOPLEFT", self, "BOTTOMLEFT", -4, -2 } })
        end)
        s.pieces[i] = p
        return p
    end

    function s:PaintPiece(p)
        local ui = addon.MenuTheme().ui
        if p.tok and p.tok.word then
            local fill = p.over and ui.hover or ui.inset
            p.bg:SetColorTexture(fill[1], fill[2], fill[3], p.over and math.max(fill[4] or 0.2, 0.2) or (fill[4] or 0.6))
            p.bg:Show()
            p.under:SetColorTexture(ui.accent[1], ui.accent[2], ui.accent[3], 1)
            p.under:Show()
            p.label:SetTextColor(ui.accent[1], ui.accent[2], ui.accent[3])
        else
            p.bg:Hide()
            p.under:Hide()
            p.label:SetTextColor(ui.text[1], ui.text[2], ui.text[3])
        end
        addon.ThemeShadow(p.label)
    end

    function s:Refresh()
        local tokens = Tokens()
        local x, y = 0, 0
        for i, tok in ipairs(tokens) do
            local p = Piece(i)
            p.tok = tok
            p:Show()
            p.label:ClearAllPoints()
            p.label:SetPoint("LEFT", p, "LEFT", tok.word and PAD or 0, 1)
            addon.MenuType(p.label)
            p.label:SetText(tok.text)
            p:EnableMouse(tok.word ~= nil)
            local w = math.ceil(p.label:GetStringWidth()) + (tok.word and PAD * 2 or 0)
            p:SetSize(w, LINE)
            local gap = (x == 0 or tok.glue) and 0 or SPACE
            -- Punctuation stays on the line of the word before it.
            if not tok.glue and x > 0 and x + gap + w > width then
                x, y, gap = 0, y + LINE + 4, 0
            end
            p:ClearAllPoints()
            p:SetPoint("TOPLEFT", s, "TOPLEFT", x + gap, -y)
            x = x + gap + w
            self:PaintPiece(p)
        end
        for i = #tokens + 1, #self.pieces do
            self.pieces[i]:Hide()
        end
        self.height = y + LINE
        self:SetHeight(self.height)
    end

    if addon.ThemeRegister then
        addon.ThemeRegister(function() s:Refresh() end)     -- a theme's typeface has its own widths
    end
    s:SetScript("OnShow", function(self) self:Refresh() end)
    s:Refresh()
    return s
end

-- --------------------------------------------------------------------------
-- The minimap button's menu (right-click): what is playing, and the few things a player reaches for mid-quest
-- --------------------------------------------------------------------------

-- At most `max` characters, the last two given to "...". Counts characters, not bytes, and never cuts inside one:
-- names come in the client's language, and a cut through a UTF-8 character draws a broken glyph.
local function Shorten(text, max)
    local chars, keep = 0, 0
    for i = 1, #text do
        local b = text:byte(i)
        if b < 128 or b >= 192 then      -- the first byte of a character
            chars = chars + 1
            if chars == max - 1 then keep = i - 1 end
        end
    end
    if chars <= max then return text end
    return text:sub(1, keep) .. "..."
end
addon.ShortenText = Shorten

local function ShortTitle(sd)
    local title = sd and (sd.title or sd.npcName)
    if not title or title == "" then return nil end
    return Shorten(title, 38)
end

local function PlayerMenuSubtitle()
    local paused = addon.PausedSound and addon.PausedSound()
    local cur = addon.activeSound
    if paused then
        return "Paused: " .. (ShortTitle(paused) or "a line")
    elseif cur and cur.isPlaying and not cur.preview then
        return "Now playing: " .. (ShortTitle(cur) or "a line")
    end
    return "Nothing playing"
end

local RECENT_IN_MENU = 5

-- The newest lines played (quests, greetings, books), each opening in the Journal with its words and Play buttons.
local function RecentItems(items)
    items[#items + 1] = { header = "Recently played" }
    local keys = DB().recentClips or {}
    local shown = 0
    for _, key in ipairs(keys) do
        if shown >= RECENT_IN_MENU then break end
        local name, kind
        if addon.JournalKeyLabel then name, kind = addon.JournalKeyLabel(key) end
        if name then
            shown = shown + 1
            items[#items + 1] = { label = Shorten(name, 34), hint = kind,
                tip = "Opens it in the Journal: its words, and Play for each part.",
                onClick = function() addon.OpenJournalAt(key, "recent") end }
        end
    end
    if shown == 0 then
        items[#items + 1] = { label = "Nothing played yet", disabled = true }
    elseif #keys > shown and addon.OpenJournalAt then
        items[#items + 1] = { label = "All recently played", hint = (#keys - shown) .. " more",
            onClick = function() addon.OpenJournalAt(nil, "recent") end }
    end
end

local function PlayerMenuItems()
    local db = DB() or {}
    local paused = addon.PausedSound and addon.PausedSound()
    local cur = addon.activeSound
    local playing = cur and cur.isPlaying and not cur.preview
    local last = paused or cur or addon.lastPlayedSound
    local waiting = addon.speechQueue and #addon.speechQueue or 0
    local reportable = addon.GetReportableSound and addon.GetReportableSound()
    local items = {
        { header = "Playback" },
        { label = "Replay the last line", hint = "Shift-click",
          disabled = not (last and last.soundPath and not last.preview),
          onClick = function() addon.ReplayLastLine() end },
        { label = paused and "Resume" or "Pause", hint = "Middle-click",
          disabled = not (paused or playing),
          onClick = function() addon.TogglePause() end },
        { label = "Stop", disabled = not (paused or playing or waiting > 0),
          tip = "Stops the line and forgets any quests waiting their turn.",
          onClick = function() addon.StopEverything() end },
        { label = "Skip to the next quest", hint = waiting > 0 and (waiting .. " waiting") or nil,
          disabled = waiting == 0 or not addon.PlayNextQueued,
          onClick = function() addon.PlayNextQueued() end },   -- it stops the line playing itself
        { divider = true },
    }
    RecentItems(items)
    local rest = {
        { divider = true },
        { header = "Quick switches" },
        { label = "Read automatically", keepOpen = true, checked = db.autoPlayEnabled and true or false,
          tip = "Quests, greetings and books start reading as their window opens.",
          onClick = function()
              Modes.SetReading(Modes.Reading() == "auto" and "manual" or "auto")
              RefreshAll()
          end },
        { label = "Mute Blizzard's own voices", keepOpen = true, checked = db.muteGossip and true or false,
          tip = "The game's own greeting and quest voices are silenced while SpeakStone reads.",
          onClick = function()
              Modes.SetBlizzard(Modes.Blizzard() == "mute" and "wait" or "mute")
              RefreshAll()
          end },
        { divider = true },
        { label = "Open the Journal", tip = "Every voiced quest, greeting, book and place.",
          onClick = function() if addon.OpenAudioLibrary then addon.OpenAudioLibrary() end end },
        { label = "Open Settings", hint = "Left-click",
          onClick = function() if addon.OpenSettings then addon:OpenSettings() end end },
        { label = "Report this line", disabled = reportable == nil,
          tip = "Wrong voice, wrong words, a mispronounced name: tell us about the line playing.",
          onClick = function()
              if addon.OpenReportMenu then addon.OpenReportMenu(UIParent, reportable) end
          end },
    }
    for _, item in ipairs(rest) do items[#items + 1] = item end
    return items
end
addon.PlayerMenuItems = PlayerMenuItems

-- anchor: the minimap button (or any frame). The menu opens beside it, on the side with room.
function addon.ShowPlayerMenu(anchor)
    anchor = anchor or UIParent
    local point
    local x = anchor.GetCenter and anchor:GetCenter()
    local half = UIParent.GetWidth and (UIParent:GetWidth() / 2)
    if type(x) == "number" and type(half) == "number" and x > half then
        point = { "TOPRIGHT", anchor, "BOTTOMLEFT", 0, 0 }
    else
        point = { "TOPLEFT", anchor, "BOTTOMRIGHT", 0, 0 }
    end
    return UIK.PopupMenu(anchor, PlayerMenuItems,
        { title = "SpeakStone", subtitle = PlayerMenuSubtitle(), width = 240, point = point })
end
