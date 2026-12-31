local addonName, addon = ...

-- First-start setup and premade settings profiles.
-- One step for each thing a player is likely to want their own way (owner, 2026-12-29: "can the tutorial be improved ...
-- as there are loads of settings that can be customised"), each shown as it will look, and a button that skips to the end:
--   1. Welcome        -- how SpeakStone will read, as one sentence with words to click (QuickSettings.lua), a sample
--                        line to hear, and the voice-pack check. A new install starts on the recommended defaults.
--   2. Speech bar     -- every look in a list, the real bar beside it (SpeechPicker.lua)
--   3. Make it yours  -- size, text, lines, buttons, opening and closing, and a few habits, on the real bar
--   4. Sound          -- which of the game's volume sliders the voices follow and how high it is, Blizzard's voices, music
--   4b. TV & Controller -- inserted ONLY when WoW's controller support is on (or from the welcome page's button)
--   5. Menu theme     -- the look of these windows
--   6. Ready to play  -- how to get to it all again + the capture card
-- Players who saw an older version get the What's New run at their first login instead: what is new in one short list, then
-- the same steps (owner, 2026-12-29: "mention all the new features and in a setup window take them through them to set").
-- One button to press on each page: twelve cards that each led to a step were "confusing... lots of buttons doing the same
-- thing and looks overwhelming" (owner, the same day). The rarer choices are in the settings alone.

-- 9 (2026-12-29, for 7.0.0): the What's New run with every new feature, and the Sound step. 6.5.3 was 7; 8 was never released.
local TUTORIAL_VERSION = 9

local CURSEFORGE_URL = "https://www.curseforge.com/members/dandwhelan/projects"
local WEBSITE_URL = "https://speakstone.beanw.co.uk"

local PROFILES = {
    {
        key = "full",
        name = "Full narration",
        recommended = true,
        description = "Quests, NPC greetings and books read aloud. Blizzard's own lines silenced.",
        settings = {
            autoPlayEnabled = true, autoPlayQuests = true, autoPlayGossip = true, autoPlayItemText = true,
            autoPlayInQuestMap = false, muteGossip = true, yieldToNPCVoice = true,
            stopDialogueOnClose = false, showDebugMessages = false, harvestEnabled = true,
            autoPlayDelay = 1.0,
            showSpeechFrame = true, speechCompact = true, speechFitText = false, speechTVAlways = false,
            speechAutoScroll = true, queueQuestSpeech = true,
            showSubtitles = false, subtitleHighlight = true, fadeOtherParagraphs = true,
        },
    },
    {
        key = "story",
        name = "Story only",
        description = "Quests and books are read; passing NPC greetings stay quiet.",
        settings = {
            autoPlayEnabled = true, autoPlayQuests = true, autoPlayGossip = false, autoPlayItemText = true,
            autoPlayInQuestMap = false, muteGossip = true, yieldToNPCVoice = true,
            stopDialogueOnClose = false, showDebugMessages = false, harvestEnabled = true,
            autoPlayDelay = 1.0,
            showSpeechFrame = true, speechCompact = true, speechFitText = false, speechTVAlways = false,
            speechAutoScroll = true, queueQuestSpeech = true,
            showSubtitles = false, subtitleHighlight = true, fadeOtherParagraphs = true,
        },
    },
    {
        key = "blizzard",
        name = "Blizzard first",
        description = "Blizzard's own voice acting plays where it exists; SpeakStone fills the rest.",
        settings = {
            autoPlayEnabled = true, autoPlayQuests = true, autoPlayGossip = true, autoPlayItemText = true,
            autoPlayInQuestMap = false, muteGossip = false, yieldToNPCVoice = true,
            stopDialogueOnClose = false, showDebugMessages = false, harvestEnabled = true,
            autoPlayDelay = 1.5,
            showSpeechFrame = true, speechCompact = true, speechFitText = false, speechTVAlways = false,
            speechAutoScroll = true, queueQuestSpeech = true,
            showSubtitles = false, subtitleHighlight = true, fadeOtherParagraphs = true,
        },
    },
    {
        key = "manual",
        name = "Manual",
        description = "Nothing plays on its own. Press Read Quest or F6 when you want a quest read.",
        settings = {
            autoPlayEnabled = false, autoPlayQuests = true, autoPlayGossip = true, autoPlayItemText = true,
            autoPlayInQuestMap = false, muteGossip = true, yieldToNPCVoice = true,
            stopDialogueOnClose = true, showDebugMessages = false, harvestEnabled = false,
            showQuestButton = true, autoPlayDelay = 1.0,
            showSpeechFrame = false, speechCompact = true, speechFitText = false, speechTVAlways = false,
            speechAutoScroll = true, queueQuestSpeech = false,
            showSubtitles = false,
        },
    },
    {
        key = "subtitles",
        name = "Read along",
        description = "Full narration with subtitles typing out over the world.",
        settings = {
            autoPlayEnabled = true, autoPlayQuests = true, autoPlayGossip = true, autoPlayItemText = true,
            autoPlayInQuestMap = false, muteGossip = true, yieldToNPCVoice = true,
            stopDialogueOnClose = false, showDebugMessages = false, harvestEnabled = true,
            autoPlayDelay = 1.0,
            showSpeechFrame = true, speechCompact = true, speechFitText = false, speechTVAlways = false,
            speechAutoScroll = true, queueQuestSpeech = true,
            showSubtitles = true, subtitleTypeOut = true, subtitleHighlight = true,
        },
    },
    {
        key = "helper",
        name = "Helper / tester",
        description = "Full narration plus debug messages in chat and text capture on.",
        settings = {
            autoPlayEnabled = true, autoPlayQuests = true, autoPlayGossip = true, autoPlayItemText = true,
            autoPlayInQuestMap = true, muteGossip = true, yieldToNPCVoice = true,
            stopDialogueOnClose = false, showDebugMessages = true, harvestEnabled = true,
            autoPlayDelay = 1.0,
            showSpeechFrame = true, speechCompact = true, speechFitText = false, speechTVAlways = false,
            speechAutoScroll = true, queueQuestSpeech = true,
            showSubtitles = false,
        },
    },
}
addon.PROFILES = PROFILES

local function DB()
    return SpeakStone_MainDB
end

local function PadOn()
    return C_GamePad and C_GamePad.IsEnabled and C_GamePad.IsEnabled()
end

-- Whoever picked a controller's buttons plays on one too, also with the game's own support off (a tool that turns the
-- controller into keys): the owner's setup showed PlayStation buttons and left out the controller step, 2026-12-29.
local function PadPlayer()
    local layout = DB().controllerLayout
    return PadOn() or addon.padActive or layout == "XBOX" or layout == "PS"
end


local function ApplyProfile(key)
    local db = DB()
    if not db then return end
    for _, profile in ipairs(PROFILES) do
        if profile.key == key then
            for option, value in pairs(profile.settings) do
                db[option] = value
            end
            db.profile = key
            if addon.SpeechSettingChanged then
                for _, option in ipairs({ "speechCompact", "speechFitText", "speechTVAlways", "queueQuestSpeech",
                                          "speechSize", "showSubtitles", "subtitleTypeOut", "subtitleHighlight" }) do
                    addon.SpeechSettingChanged(option)
                end
            end
            if addon.UpdateMinimapButtonVisibility then addon.UpdateMinimapButtonVisibility() end
            if addon.UpdateQuestButtonVisibility then addon.UpdateQuestButtonVisibility() end
            if addon.RefreshSettingChecks then addon.RefreshSettingChecks() end
            print("|cff33ff99SpeakStone:|r profile set to " .. profile.name .. ". Fine-tune any time with /ss.")
            return true
        end
    end
end
addon.ApplyProfile = ApplyProfile

local function ApplyDefaults()
    ApplyProfile("full")
    local db = DB()
    db.showSubtitles = false
    db.showSpeechFrame = true
    db.speechCompact = true
    db.speechFitText = false
    db.speechTVAlways = false
    db.speechAutoScroll = true
    db.subtitleHighlight = true
    db.subtitleTypeOut = true
    db.fadeOtherParagraphs = true
    db.speechHideOnTaxi = false
    db.talkingHeadHighlight = not addon.IS_FOREVER
    db.queueQuestSpeech = true
    db.syncDialogueText = addon.DialogueUIThere() and true or false
    -- Incorporate TV / controller defaults automatically when controller support is on.
    db.speechTVOnPad = true
    -- The bar small with ordinary text, on a controller too (owner, 2026-12-29: "make sure these settings are defaults").
    -- New installs and a reset only; the TV / Sofa preset still brings its large bar and text (addon.ApplySofa).
    db.speechSize = "small"
    db.speechTVSize = "small"
    db.speechTVScale = nil
    db.speechTVTextSize = "normal"
    db.controllerRumble = true
    db.controllerShowLegend = true
    if PadOn() then
        db.speechCombat = "hide"
    end
    if addon.SpeechSettingChanged then
        for _, key in ipairs({ "showSubtitles", "showSpeechFrame", "speechCompact", "speechFitText",
                               "speechTVOnPad", "speechSize", "subtitleHighlight", "queueQuestSpeech",
                               "talkingHeadHighlight", "syncDialogueText" }) do
            addon.SpeechSettingChanged(key)
        end
    end
    if addon.RefreshSettingChecks then addon.RefreshSettingChecks() end
end
addon.ApplyTutorialDefaults = ApplyDefaults
local defaultsApplied = false

local function MissingPackNames()
    if not (addon.GuidePackRows and addon.GetInstalledAudioSummary) then return nil end
    local packs = addon.GetInstalledAudioSummary()
    local rows, have, total = addon.GuidePackRows(packs)
    local missing = {}
    for _, row in ipairs(rows) do
        for _, part in ipairs(row.parts) do
            if not part.installed and not part.off then
                missing[#missing + 1] = row.label .. (part.label and (" " .. part.label) or "")
                    .. (row.optional and " (optional)" or "")
            end
        end
    end
    return missing, have, total
end

local function ProfileName(key)
    for _, profile in ipairs(PROFILES) do
        if profile.key == key then return profile.name end
    end
end

-- Test clip playback
local testHandle
local function PlayTestClip()
    if testHandle then
        testHandle:Stop()
        testHandle = nil
    end
    for packName, soundLengths in pairs(addon.soundSources or {}) do
        if packName ~= addonName and type(soundLengths) == "table" then
            for file in pairs(soundLengths) do -- luacheck: ignore 512 (the first clip found will do)
                -- addon.PlayClip: the file may be stored in chunks (ClipChunks.lua).
                testHandle = addon.PlayClip and addon.PlayClip("Interface\\AddOns\\" .. packName .. "\\Sounds\\" .. file,
                    addon.VoiceChannel())
                return true
            end
        end
    end
    return false
end

-- --------------------------------------------------------------------------
-- Window layout
-- --------------------------------------------------------------------------
local WIDTH, HEIGHT = 760, 656        -- room for the list of looks
local CONTENT = WIDTH - 60
local frame, pages, pageIndex
local order, pageByName
local ShowPage
local KBM_ORDER = { "welcome", "speechbar", "yours", "sound", "theme", "done" }
local PAD_ORDER = { "welcome", "speechbar", "yours", "sound", "controller", "theme", "done" }
local NEW_ORDER = { "whatsnew", "speechbar", "yours", "sound", "theme", "done" }
local NEW_PAD_ORDER = { "whatsnew", "speechbar", "yours", "sound", "controller", "theme", "done" }
local STEP_TITLES = {
    welcome = "Welcome",
    speechbar = "Speech bar",
    yours = "Make it yours",
    sound = "Sound",
    theme = "Menu theme",
    controller = "TV & Controller",
    done = "Ready to play",
    whatsnew = "What's new",
}

local function Gold() return addon.MenuTheme().titleCode end
local function Good() return addon.MenuTheme().light and "|cff1b6b2a" or "|cff4cd97b" end
local function Bad() return addon.MenuTheme().light and "|cffa02b20" or "|cffff6b5e" end

local function Text(parent, template, width)
    local fs = parent:CreateFontString(nil, "ARTWORK", template or "GameFontHighlight")
    fs:SetJustifyH("LEFT")
    fs:SetJustifyV("TOP")
    if width then fs:SetWidth(width) end
    return fs
end

local function Title(page, text)
    local title = Text(page, "GameFontNormalHuge", CONTENT)
    title:SetPoint("TOPLEFT", 0, 0)
    title:SetText(text)
    return title
end

local function Body(page, anchor, text, gap)
    local body = Text(page, "GameFontHighlight", CONTENT)
    body:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -(gap or 10))
    body:SetSpacing(3)
    body:SetText(text)
    return body
end

local function Check(page, anchor, key, label, tip, gap, onChange)
    local check = addon.UIK.Check(page, label)
    check:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -(gap or 8))
    check:SetHitRectInsets(0, -(check.text:GetStringWidth() + 6), 0, 0)
    function check.Refresh()
        check:SetChecked(DB()[key] and true or false)
    end
    check:SetScript("OnClick", function(self)
        DB()[key] = self:GetChecked() and true or false
        if onChange then onChange(DB()[key]) end
        if addon.SpeechSettingChanged then addon.SpeechSettingChanged(key) end
        if addon.RefreshSettingChecks then addon.RefreshSettingChecks() end
    end)
    if tip then
        check:HookScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(label, 1, 0.82, 0)
            GameTooltip:AddLine(tip, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        check:HookScript("OnLeave", function() GameTooltip:Hide() end)
    end
    return check
end

local function NewPage(name)
    local page = CreateFrame("Frame", nil, frame)
    page:SetPoint("TOPLEFT", 30, -72)
    page:SetPoint("BOTTOMRIGHT", -30, 56)
    page:Hide()
    table.insert(pages, page)
    pageByName[name] = #pages
    return page
end

local function SetOrder(names)
    order = {}
    for _, name in ipairs(names) do
        table.insert(order, pageByName[name])
    end
    order.names = names
end

local function StepOf(name)
    for i, step in ipairs(order.names) do
        if step == name then return i end
    end
end

-- --------------------------------------------------------------------------
-- Step 1: Welcome -- the sentence, a sample line, the voice packs
-- --------------------------------------------------------------------------
local function BuildWelcome()
    local page = NewPage("welcome")
    local title = Title(page, "Welcome to SpeakStone")
    local body = Body(page, title, "", 8)

    local lead = Text(page, "GameFontNormal", CONTENT)
    lead:SetPoint("TOPLEFT", body, "BOTTOMLEFT", 0, -16)
    lead:SetText("This is how SpeakStone will read. Click any underlined text to change it:")

    local sentence
    if addon.Sentence then
        sentence = addon.Sentence(page, CONTENT, "GameFontHighlightLarge")
        sentence:SetPoint("TOPLEFT", lead, "BOTTOMLEFT", 0, -8)
    end

    local after = Text(page, "GameFontHighlightSmall", CONTENT)
    after:SetPoint("TOPLEFT", sentence or lead, "BOTTOMLEFT", 0, -8)
    local function After()
        after:SetText("The next steps are the speech bar, how it sounds, and a theme. All of it can be changed later in "
            .. Gold() .. "/ss|r.")
    end
    After()
    addon.ThemeRegister(After)

    local listen = addon.UIK.Button(page, "Hear a sample line", 160, 26, function()
        local play = addon.PlaySampleLine or PlayTestClip
        if not play() then
            print("|cff33ff99SpeakStone:|r no voice pack is installed yet, so there is nothing to play.")
        end
    end)
    listen:SetPoint("TOPLEFT", after, "BOTTOMLEFT", 0, -18)

    local status = Text(page, "GameFontHighlight", CONTENT - 176)
    status:SetPoint("LEFT", listen, "RIGHT", 14, 0)
    status:SetSpacing(2)

    -- CurseForge box: only shown when voice packs are missing
    local linkLabel = Text(page, "GameFontNormalSmall")
    linkLabel:SetPoint("TOPLEFT", listen, "BOTTOMLEFT", 0, -16)
    linkLabel:SetText("Get voice packs on CurseForge (Ctrl+C to copy):")
    local box = addon.UIK.CopyBox(page, CURSEFORGE_URL, CONTENT - 12)
    box:SetPoint("TOPLEFT", linkLabel, "BOTTOMLEFT", 0, -4)

    local padLink = addon.UIK.Button(page, "Playing on a controller or TV?", 220, 26, function()
        SetOrder(PAD_ORDER)
        ShowPage(StepOf("controller"))
    end)
    padLink:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 0, 4)

    local function Place()
        if not sentence then return end
        sentence:Refresh()
    end
    if sentence then sentence.onChange = Place end

    page:SetScript("OnShow", function()
        -- A new install starts on the recommended setup, so the sentence shows it and a change made here sticks
        -- (the window's OnHide would otherwise apply the defaults over it).
        local db = DB()
        if addon.isFreshInstall and not db.profile and not defaultsApplied then
            ApplyDefaults()
            defaultsApplied = true
        end
        body:SetText("Voices for quests, NPC greetings and books, similar to the in-game characters. "
            .. "Unofficial; not affiliated with Blizzard Entertainment.")
        Place()

        local showLink = false
        if addon.HasAnyAudioPack and addon.HasAnyAudioPack() then
            local missing, have, total = MissingPackNames()
            if missing and #missing > 0 then
                status:SetText(Good() .. "Voice packs found" .. (have and total and (": " .. have .. " of " .. total) or "") .. ".|r "
                    .. Bad() .. "Missing: " .. table.concat(missing, ", ") .. ".|r")
                showLink = true
            else
                status:SetText(Good() .. "All voice packs installed.|r Listen to check your volume.")
            end
            listen:Enable()
        else
            status:SetText(Bad() .. "No voice packs installed yet.|r SpeakStone needs them to have anything to play."
                .. (addon.AUDIO_PACK_EXTRA_NOTE or ""))
            listen:Disable()
            showLink = true
        end
        linkLabel:SetShown(showLink)
        box:SetShown(showLink)
        padLink:SetShown(not PadOn())

        db.audioPackPromptShown = true
        db.audioPack3BooksPromptShown = true
    end)
    page.Refresh = Place
end

-- --------------------------------------------------------------------------
-- Step 1b (conditional): TV & Controller
-- --------------------------------------------------------------------------
local function BuildController()
    local page = NewPage("controller")
    local title = Title(page, "Playing with a controller or on a TV?")
    local hint = Body(page, title, "Pick your prompts below. All of this is also in /ss > Controller & TV.", 6)

    local choices = {}
    local function Refresh()
        local layout = addon.ControllerLayout and addon.ControllerLayout()
        for _, b in ipairs(choices) do b:SetSelected(b.key == layout) end
        page.gameSupport:SetShown(not PadOn())
        page.big:SetChecked(DB().speechTVOnPad and true or false)
        page.combat:SetChecked(DB().speechCombat == "hide")
        page.taxi:SetChecked(DB().speechHideOnTaxi == true)
        page.rumble:SetChecked(DB().controllerRumble ~= false)
        page.legend:SetChecked(DB().controllerShowLegend ~= false)
        for _, check in ipairs(page.ps) do
            check:SetShown(layout == "PS")
            check.Refresh()
        end
    end
    page.Refresh = Refresh

    local x = 0
    for _, opt in ipairs({ { "XBOX", "Xbox" }, { "PS", "PlayStation" }, { "KBM", "Keyboard & Mouse" } }) do
        local b = addon.UIK.Button(page, opt[2], 180, 30, function()
            if addon.SetControllerLayout then addon.SetControllerLayout(opt[1]) end
            Refresh()
        end)
        b:SetPoint("TOPLEFT", hint, "BOTTOMLEFT", x, -14)
        b.key = opt[1]
        choices[#choices + 1] = b
        x = x + 190
    end

    page.gameSupport = addon.UIK.Button(page, "Turn on WoW's controller support", 260, 24, function()
        if SetCVar then SetCVar("GamePadEnable", "1") end
        print("|cff33ff99SpeakStone:|r controller support turned on. If the pad does nothing yet, /reload.")
        C_Timer.After(0.5, Refresh)
    end)
    page.gameSupport:SetPoint("TOPLEFT", choices[1], "BOTTOMLEFT", 0, -10)

    page.big = addon.UIK.Check(page, "TV size on a controller: the large bar with big gliding text")
    page.big:SetPoint("TOPLEFT", choices[1], "BOTTOMLEFT", 0, -46)
    page.big:SetHitRectInsets(0, -(page.big.text:GetStringWidth() + 6), 0, 0)
    page.big:SetScript("OnClick", function(self) addon.UseTVSize(self:GetChecked()) end)

    page.combat = addon.UIK.Check(page, "Hide the speech bar in combat (the voice carries on)")
    page.combat:SetPoint("TOPLEFT", page.big, "BOTTOMLEFT", 0, -8)
    page.combat:SetHitRectInsets(0, -(page.combat.text:GetStringWidth() + 6), 0, 0)
    page.combat:SetScript("OnClick", function(self) DB().speechCombat = self:GetChecked() and "hide" or "show" end)

    page.taxi = addon.UIK.Check(page, "Hide the speech bar on flight paths")
    page.taxi:SetPoint("TOPLEFT", page.combat, "BOTTOMLEFT", 0, -8)
    page.taxi:SetHitRectInsets(0, -(page.taxi.text:GetStringWidth() + 6), 0, 0)
    page.taxi:SetScript("OnClick", function(self) DB().speechHideOnTaxi = self:GetChecked() and true or false end)

    page.rumble = addon.UIK.Check(page, "Rumble when a quest is queued or the next one starts")
    page.rumble:SetPoint("TOPLEFT", page.taxi, "BOTTOMLEFT", 0, -8)
    page.rumble:SetHitRectInsets(0, -(page.rumble.text:GetStringWidth() + 6), 0, 0)
    page.rumble:SetScript("OnClick", function(self)
        DB().controllerRumble = self:GetChecked() and true or false
        if self:GetChecked() and addon.Rumble then addon.Rumble("queue") end
    end)

    page.legend = addon.UIK.Check(page, "Show which button does what under the speech bar")
    page.legend:SetPoint("TOPLEFT", page.rumble, "BOTTOMLEFT", 0, -8)
    page.legend:SetHitRectInsets(0, -(page.legend.text:GetStringWidth() + 6), 0, 0)
    page.legend:SetScript("OnClick", function(self) DB().controllerShowLegend = self:GetChecked() and true or false end)

    -- Only a PlayStation controller has these two.
    page.ps = {}
    page.ps[1] = Check(page, page.legend, "controllerLight", "The light bar follows the voice",
        "It pulses while a line is read: gold for quests, green for greetings, blue for books, purple for lore. Dim white while paused.", 8,
        function(on) if addon.ControllerLightChanged then addon.ControllerLightChanged(on) end end)
    page.ps[2] = Check(page, page.ps[1], "controllerTriggers", "Feel it in the triggers",
        "PlayStation 5: R2 ticks when a quest queues or the next one starts, L2 when you go back, both when you stop the voice.", 8,
        function(on) if on and addon.Rumble then addon.Rumble("stop", true) end end)

    local rec = addon.UIK.Button(page, "Apply recommended TV / Sofa settings", 280, 28, function()
        addon.ApplySofa(true)
        Refresh()
        if addon.RefreshSettingChecks then addon.RefreshSettingChecks() end
        print("|cff33ff99SpeakStone:|r TV / Sofa controller settings on.")
    end)
    rec:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 0, 4)
    rec:SetSelected(true)

    page:SetScript("OnShow", Refresh)
    addon.ThemeRegister(function() if page:IsShown() then Refresh() end end)
end

-- --------------------------------------------------------------------------
-- Step 2: Ready to play
-- --------------------------------------------------------------------------
-- The faint report sign, drawn inline in the tips.
local ALERT = "|TInterface\\DialogFrame\\UI-Dialog-Icon-AlertNew:14:14|t"

local function BuildDone()
    local page = NewPage("done")
    local title = Title(page, "You're all set!")
    local body = Body(page, title, "", 10)

    local growHead = Text(page, "GameFontNormal", CONTENT)
    growHead:SetPoint("TOPLEFT", body, "BOTTOMLEFT", 0, -18)
    growHead:SetText("Help fill the gaps (optional)")

    local grow = Text(page, "GameFontHighlightSmall", CONTENT)
    grow:SetPoint("TOPLEFT", growHead, "BOTTOMLEFT", 0, -4)
    grow:SetSpacing(3)

    local capture = Check(page, grow, "harvestEnabled", "Capture missing text as I play",
        "Records unvoiced quests, greetings and books (your character name is scrubbed).", 10,
        function() if addon.RefreshSettingsStatus then addon.RefreshSettingsStatus() end end)

    local export = addon.UIK.Button(page, "Export captured text", 170, 26, function()
        if addon.ShowHarvestExport then addon.ShowHarvestExport() end
    end)
    export:SetPoint("TOPLEFT", capture, "BOTTOMLEFT", 0, -10)

    local box = addon.UIK.CopyBox(page, WEBSITE_URL, CONTENT - 186)
    box:SetPoint("LEFT", export, "RIGHT", 14, 0)

    local guide = addon.UIK.Button(page, "Open the Journal", 170, 28, function()
        if addon.OpenAudioLibrary then addon.OpenAudioLibrary() end
    end)
    guide:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 0, 4)

    local settings = addon.UIK.Button(page, "Open Settings", 140, 28, function()
        if addon.ShowSettings then addon:ShowSettings() end
    end)
    settings:SetPoint("LEFT", guide, "RIGHT", 8, 0)
    local again = Text(page, "GameFontHighlightSmall")
    again:SetPoint("LEFT", settings, "RIGHT", 14, 0)
    local function Again() again:SetText("This setup again: " .. Gold() .. "/ss welcome|r") end
    Again()
    addon.ThemeRegister(Again)

    page:SetScript("OnShow", function()
        local g = Gold()
        local lead = addon.SentenceText and (Good() .. addon.SentenceText() .. "|r\n\n")
            or ("Profile: " .. Good() .. (ProfileName(DB().profile) or "Custom") .. "|r\n\n")
        body:SetText(lead
            .. "Talk to any quest giver to hear SpeakStone in action. Good to know:\n\n"
            .. "  - " .. g .. "/ss|r opens Settings. Type a word in its search box to find any setting.\n"
            .. "  - " .. g .. "Point at the speech bar|r for Pause, Replay and Stop. " .. g .. "Right-click|r it for its look and size, or drag it anywhere.\n"
            .. "  - " .. g .. "Right-click the minimap icon|r for what is playing, the last lines you heard and the Journal.\n"
            .. "  - " .. g .. "F6|r reads the quest you have open.\n"
            .. "  - Something sound wrong? Click the " .. ALERT .. " beside the speech bar, or on Dialogue UI.")

        local waiting = 0
        if addon.HarvestCounts then
            local q, _, _, _, l, i = addon.HarvestCounts()
            waiting = (q or 0) + (l or 0) + (i or 0)
        end
        grow:SetText("Unvoiced quests, greetings, books and your " .. ALERT .. " reports are saved automatically"
            .. (waiting > 0 and (" (" .. Good() .. waiting .. " ready now|r)") or "")
            .. ". Export and paste them on the website — new lines are usually voiced by the next day.")
        capture.Refresh()
    end)
end

-- --------------------------------------------------------------------------
-- Step: the speech bar. Every look in a list with the real bar beside it. A new install starts on Keystone; a player from
-- before finds their own picked and marked, so going on without a click keeps it.
-- --------------------------------------------------------------------------

-- A player from before, on the What's New run.
local function Returning()
    return order and order.names and order.names[1] == "whatsnew"
end

local function BuildSpeechBar()
    local page = NewPage("speechbar")
    local title = Title(page, "Pick your speech bar")
    local body = Body(page, title, "", 6)
    local had       -- the look a returning player came with

    local panel = CreateFrame("Frame", nil, page)
    panel:SetPoint("TOPLEFT", page, "TOPLEFT", -12, -50)
    panel:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 12, 0)
    local list = addon.UIK.LookList(panel, {
        top = 0, row = 19, stageH = 316, all = true,
        note = function(key)
            if key == had then return "What you have now" end
            return key == "keystone" and "Recommended" or ""
        end,
        onPick = function(key, sub)
            local db = DB()
            if sub then
                db.subtitleStyle = sub
                addon.SettingModes.SetWalkAway("subtitles")
            else
                db.speechBar = key
                -- Picking a look is asking for the bar, whatever the sentence said.
                db.showSpeechFrame, db.showSubtitles = true, false
            end
            for _, option in ipairs({ "speechBar", "subtitleStyle", "showSpeechFrame", "showSubtitles" }) do
                if addon.SpeechSettingChanged then addon.SpeechSettingChanged(option) end
            end
            if addon.RefreshSettingChecks then addon.RefreshSettingChecks() end
            page.Refresh()
        end,
    })

    local function Refresh()
        body:SetText(addon.SettingModes.WalkAway() == "none"
            and "You chose sound alone. Go on to keep that, or click a look to see the words as well."
            or "It shows who is talking and the words as they are read. Point at a look to see it, click to have it.")
        list.Refresh()
    end
    page:SetScript("OnShow", function()
        had = Returning() and (had or addon.UIK.PickedLook(true)) or nil
        Refresh()
    end)
    page.Refresh = Refresh
end

-- --------------------------------------------------------------------------
-- Step: make it yours -- the bar's size, words and buttons, how it comes and goes, and a few habits, on the real bar,
-- or on the subtitles where they are what was picked
-- --------------------------------------------------------------------------
local SUBTITLE_TEXT = { small = 15, normal = 18, large = 22, xlarge = 28 }

local function BuildYours()
    local page = NewPage("yours")
    local title = Title(page, "Make it yours")
    local body = Body(page, title, "", 6)
    local function Sub()
        return DB().showSubtitles == true
    end
    local STAGE_H, LEFT, RIGHT, PICK_X, PICK_W = 270, 0, 366, 114, 220
    local refresh = {}

    local stage = addon.UIK.BarStage(page, true)
    stage:SetPoint("TOPLEFT", body, "BOTTOMLEFT", 0, -10)
    stage:SetSize(CONTENT, STAGE_H)
    -- The picture has no room for the real size, only for how the sizes compare (owner, 2026-12-29).
    local inGame = addon.UIK.Button(page, "See it in the game", 150, 24, function() stage.InGame() end)
    inGame:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, 0)
    page.inGame, page.stage = inGame, stage

    -- One line for each choice, with < and >: they were rows of buttons, 17 on this page.
    page.picks = {}
    local function Place(widget, text, column, row)
        local y = -STAGE_H - 14 - (row - 1) * 34
        local label = Text(page, "GameFontHighlight")
        label:SetPoint("LEFT", stage, "TOPLEFT", column, y - 12)
        label:SetText(text)
        widget:SetPoint("TOPLEFT", stage, "TOPLEFT", column + PICK_X, y)
        return label
    end
    -- options: a list, or a function that gives it for what is shown now; none for a choice that does not apply.
    local function Pick(text, column, row, options, get, set)
        local list = {}
        local function Fill()
            local now = type(options) == "function" and options() or options
            wipe(list)
            for n, choice in ipairs(now) do list[n] = { value = choice[1], label = choice[2] } end
        end
        Fill()
        if not list[1] then list[1] = { value = 0, label = "" } end
        local pick = addon.UIK.Stepper(page, PICK_W, list, get, function(value)
            set(value)
            page.Refresh()
            if addon.RefreshSettingChecks then addon.RefreshSettingChecks() end
        end)
        local label = Place(pick, text, column, row)
        pick.options, page.picks[text] = list, pick
        refresh[#refresh + 1] = function()
            Fill()
            pick:SetShown(#list > 0)
            label:SetShown(#list > 0)
            if #list > 0 then pick:Refresh() end
        end
    end
    local function Save(option)
        return function(value)
            DB()[option] = value
            addon.SpeechSettingChanged(option)
        end
    end

    Pick("Size", LEFT, 1, { { 0.6, "Tiny" }, { 0.8, "Small" }, { 1, "Normal" }, { 1.25, "Big" }, { 1.5, "Huge" } },
        function() return math.floor((Sub() and addon.SubtitleScale() or addon.SpeechFrameScale()) * 100 + 0.5) / 100 end,
        function(value)
            if Sub() then addon.SubtitleSetScale(value) else addon.SpeechFrameSetScale(value) end
            if stage.out then stage.InGame() end        -- out there now: a while longer
        end)
    Pick("Text", RIGHT, 1, { { "small", "Small" }, { "normal", "Normal" }, { "large", "Large" }, { "xlarge", "Extra large" } },
        function()
            if not Sub() then return addon.SpeechFrameTextSize() end
            for key, size in pairs(SUBTITLE_TEXT) do
                if size == addon.SubtitleFontSize() then return key end
            end
        end,
        function(value)
            if not Sub() then return addon.SpeechFrameSetTextSize(value) end
            DB().subtitleFontSize = SUBTITLE_TEXT[value]
            addon.SubtitleSettingChanged("subtitleFontSize")
        end)

    -- How it comes and goes: a choice plays both on the bar above.
    local open = addon.UIK.EffectDropdown(page, PICK_W, "open", "speechOpenFx", true, stage.Replay)
    Place(open, "Opens", LEFT, 2)
    local close = addon.UIK.EffectDropdown(page, PICK_W, "close", "speechCloseFx", true, stage.Replay)
    Place(close, "Closes", RIGHT, 2)
    refresh[#refresh + 1] = open.Refresh
    refresh[#refresh + 1] = close.Refresh

    Pick("Lines at a time", LEFT, 3, function()
            local lines = {}
            for n = 1, Sub() and (addon.SubtitlesCrawl() and 0 or 4) or 6 do lines[n] = { n, tostring(n) } end
            return lines
        end,
        function() return (Sub() and addon.SubtitleRows or addon.SpeechFrameLines)() end,
        function(value) Save(Sub() and "subtitleRows" or "speechLines")(value) end)
    Pick("Buttons", RIGHT, 3, function()
            return Sub() and {} or { { "hover", "When I point" }, { "always", "Always" } }
        end,
        function() return DB().speechButtons == "always" and "always" or "hover" end, Save("speechButtons"))

    local checks = {}
    for i, spec in ipairs({
        { "speechWhileOpen", "Show it while the quest window is open", "It normally waits until the window closes, as that shows the words already.",
          sub = "subtitlesWhileOpen" },
        { "queueGossipReplies", "Chat replies wait their turn", "Click through an NPC's chat as fast as you like: each reply is read in turn." },
    }) do
        local check = Check(page, body, spec[1], spec[2], spec[3], 8)
        check:ClearAllPoints()
        check:SetPoint("TOPLEFT", stage, "TOPLEFT", i == 1 and LEFT or RIGHT, -STAGE_H - 14 - 3 * 34 - 4)
        checks[#checks + 1] = check
        if spec.sub then
            -- The subtitles have a setting of their own for it, in the same place.
            local twin = Check(page, body, spec.sub, spec[2], spec[3], 8)
            twin:ClearAllPoints()
            twin:SetPoint("CENTER", check)
            checks[#checks + 1] = twin
            refresh[#refresh + 1] = function()
                check:SetShown(not Sub())
                twin:SetShown(Sub())
            end
        end
    end

    function page.Refresh()
        stage.sub = Sub() and (DB().subtitleStyle or "bar") or nil
        body:SetText((Sub() and "The words below change" or "The bar below changes")
            .. " as you choose. It is all set to something sensible already.")
        for _, fn in ipairs(refresh) do fn() end
        for _, check in ipairs(checks) do check.Refresh() end
    end
    page:SetScript("OnShow", page.Refresh)
end

-- --------------------------------------------------------------------------
-- Step: the theme of SpeakStone's own windows
-- --------------------------------------------------------------------------
local function BuildTheme()
    local page = NewPage("theme")
    local title = Title(page, "A theme for the menus")
    local body = Body(page, title, "The look of this window, the settings and the Journal. Click one to wear it.", 6)
    local grid = addon.UIK.ThemeGrid(page, CONTENT)
    grid:SetPoint("TOPLEFT", body, "BOTTOMLEFT", 0, -14)
end

-- --------------------------------------------------------------------------
-- Step: the sound -- how loud, Blizzard's own voices, music
-- --------------------------------------------------------------------------
local VOLUMES = { { value = "Master", label = "Master" }, { value = "SFX", label = "Effects" }, { value = "Music", label = "Music" },
    { value = "Ambience", label = "Ambience" }, { value = "Dialog", label = "Dialog" } }
local LOWER = { { value = 0.3, label = "A little" }, { value = 0.5, label = "By half" }, { value = 0.7, label = "By most of it" },
    { value = 1, label = "All the way" } }

local function BuildSound()
    local page = NewPage("sound")
    local title = Title(page, "How it sounds")
    local body = Body(page, title, "WoW has no volume for add-ons, so the voices follow one of the game's own sliders.", 6)

    local function Label(text)
        local label = Text(page, "GameFontHighlight")
        label:SetText(text)
        return label
    end
    local function Pick(options, option, get)
        return addon.UIK.Stepper(page, 230, options, get, function(value)
            DB()[option] = value
            addon.SpeechSettingChanged(option)
            if addon.RefreshSettingChecks then addon.RefreshSettingChecks() end
            page.Refresh()
        end)
    end

    local X = 150
    local followLabel = Label("The voices follow")
    followLabel:SetPoint("TOPLEFT", body, "BOTTOMLEFT", 0, -26)
    local follow = Pick(VOLUMES, "voiceChannel", function() return DB().voiceChannel or "Master" end)
    follow:SetPoint("LEFT", followLabel, "LEFT", X, 0)

    -- The game's own slider, the same one as in its options.
    local slider = addon.UIK.Slider(page, 330)
    slider:SetPoint("TOPLEFT", followLabel, "BOTTOMLEFT", 0, -46)
    slider:SetMinMaxValues(0, 1)
    slider:SetValueStep(0.05)
    slider:SetObeyStepOnDrag(true)
    slider.low:SetText("0%")
    slider.high:SetText("100%")
    local filling
    local function Slider() return addon.VOICE_SLIDERS[addon.VoiceChannel()] end
    local function Caption(value)
        slider.caption:SetText(string.format("The game's %s: %d%%", Slider().name, math.floor(value * 100 + 0.5)))
    end
    slider:SetScript("OnValueChanged", function(_, value)
        Caption(value)
        if not filling then SetCVar(Slider().level, value) end
    end)
    local hear = addon.UIK.Button(page, "Hear a line", 120, 26, function()
        if not (addon.PlaySampleLine or PlayTestClip)() then
            print("|cff33ff99SpeakStone:|r nothing could be played. Check that a voice pack is installed and the game's sound is on.")
        end
    end)
    hear:SetPoint("LEFT", slider, "RIGHT", 24, 0)

    -- Said only when the voices do not follow what was picked.
    local note = Text(page, "GameFontHighlightSmall", CONTENT)
    note:SetSpacing(2)

    local mute = Check(page, body, "muteGossip", "Mute Blizzard's own voice lines and start at once",
        "Off: SpeakStone waits for Blizzard's own line first.", 0, function() page.Refresh() end)
    -- Dialog needs it (addon.VoiceChannel).
    local stop = Check(page, body, "stopDialogueOnClose", "Stop reading when the window closes",
        "Off: the voice carries on while you walk away.", 0, function(on)
            if on then addon.WarnAcceptAndStop() end
            page.Refresh()
        end)
    local duck = Check(page, body, "duckOtherSounds", "Lower music and ambience while a line is read",
        "The game's music and ambience, so the words are easy to follow.", 0, function() page.Refresh() end)
    local lower = Pick(LOWER, "duckAmount", function()
        local amount = tonumber(DB().duckAmount) or 0.7
        for _, choice in ipairs(LOWER) do
            if math.abs(choice.value - amount) < 0.05 then return choice.value end
        end
        return 0.7
    end)
    -- Only where Spoken is installed (SpokenBridge.lua).
    local spoken = Check(page, body, "playThroughSpoken", "Play SpeakStone's lines in Spoken's player",
        "They join Spoken's narrator and queue, beside its own. Off: SpeakStone plays them itself.", 0, function() page.Refresh() end)
    page.slider, page.hear, page.follow, page.lower, page.stop, page.note = slider, hear, follow, lower, stop, note

    function page.Refresh()
        local db = DB()
        follow:Refresh()
        local level = tonumber(GetCVar(Slider().level)) or 1
        filling = true
        slider:SetValue(level)
        filling = false
        Caption(level)
        lower:Refresh()
        for _, check in ipairs({ mute, stop, duck, spoken }) do check.Refresh() end

        -- What applies, one under the other.
        local viaSpoken = addon.SpokenBridge and addon.SpokenBridge.Enabled()
        local other = viaSpoken or (db.voiceChannel or "Master") ~= addon.VoiceChannel()
        local below, gap = slider, 40
        local function Next(widget, shown, x)
            widget:SetShown(shown and true or false)
            if not shown then return end
            widget:ClearAllPoints()
            widget:SetPoint("TOPLEFT", below, "BOTTOMLEFT", x or 0, -gap)
            below, gap = widget, 12
        end
        if other then note:SetText(addon.VoiceVolumeNote(viaSpoken, true)) gap = 26 end
        Next(note, other)
        if other then gap = 20 end
        Next(mute, true)
        Next(stop, db.voiceChannel == "Dialog")
        Next(duck, true)
        local tick = below
        Next(lower, db.duckOtherSounds == true, 26)
        if db.duckOtherSounds == true then
            spoken:ClearAllPoints()
            spoken:SetPoint("TOPLEFT", tick, "BOTTOMLEFT", 0, -48)
        else
            Next(spoken, true)
        end
        spoken:SetShown(addon.SpokenBridge ~= nil and not addon.IS_FOREVER and type(rawget(_G, "Spoken")) == "table")
    end
    page:SetScript("OnShow", page.Refresh)
end

-- --------------------------------------------------------------------------
-- What's new, for a player from before: one line for each step to come, and nothing on it to click
-- --------------------------------------------------------------------------
local NEWS = {
    { "INV_Scroll_03", "Fifteen new speech bars", (addon.IS_FOREVER and "Each has matching story and boss cards." or "Each has matching story, boss and delve cards.")
        .. " Or words that drift into space." },
    { "INV_Misc_Gear_01", "Make it yours", "Any size, as many lines as you like, and it can unroll, drop in or pop up." },
    { "Ability_Warrior_BattleShout", "Your volume, your choice", "Pick which of the game's sliders the voices follow." },
    { "INV_Gizmo_02", "On a PlayStation controller", "The light bar follows the voice, and the triggers tick as lines start.", pad = true },
    { "INV_Misc_Book_09", "Fifteen menu themes", "For windows like this one: Horde, Alliance, Terminal, Arcade and more." },
}

local function BuildWhatsNew()
    local page = NewPage("whatsnew")
    local title = Title(page, "SpeakStone 7")
    title:SetJustifyH("CENTER")
    local name = Text(page, "GameFontNormalLarge", CONTENT)
    name:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
    name:SetJustifyH("CENTER")
    name:SetText("INTERFACE LEVELING UP PATCH")

    local ICON, LEFT = 40, 56
    page.rows = {}
    for i, news in ipairs(NEWS) do
        local row = CreateFrame("Frame", nil, page)
        row:SetSize(CONTENT - 2 * LEFT, ICON)
        -- The icon in a dark mount with the theme's own line round it (owner, 2026-12-29: "put edging around those icons").
        local mount = CreateFrame("Frame", nil, row)
        mount:SetSize(ICON + 6, ICON + 6)
        mount:SetPoint("LEFT", row, "LEFT", -3, 0)
        mount.back = mount:CreateTexture(nil, "BACKGROUND")
        mount.back:SetAllPoints()
        mount.back:SetColorTexture(0.05, 0.04, 0.03, 1)
        mount.border = addon.UIK.MakeBorder(mount)
        mount.border:SetThickness(2)
        row.mount = mount
        row.icon = mount:CreateTexture(nil, "ARTWORK")
        row.icon:SetPoint("TOPLEFT", 3, -3)
        row.icon:SetPoint("BOTTOMRIGHT", -3, 3)
        row.icon:SetTexture("Interface\\Icons\\" .. news[1])
        row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        row.title = Text(row, "GameFontNormalLarge")
        row.title:SetPoint("TOPLEFT", row, "TOPLEFT", ICON + 16, 0)
        row.title:SetText(news[2])
        row.text = Text(row, "GameFontHighlight", CONTENT - 2 * LEFT - ICON - 16)
        row.text:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -4)
        row.text:SetText(news[3])
        row.pad = news.pad
        page.rows[i] = row
    end

    local foot = Text(page, "GameFontHighlight", CONTENT)
    foot:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 0, 14)
    foot:SetJustifyH("CENTER")
    local function Foot()
        local edge = addon.MenuTheme().ui.accent
        for _, row in ipairs(page.rows) do row.mount.border:SetColor(edge[1], edge[2], edge[3], 1) end
        foot:SetText("Your speech bar stays as it is until you pick another. The full list: " .. Gold() .. "/ss whatsnew|r")
    end
    Foot()
    addon.ThemeRegister(Foot)
    page.foot = foot

    page:SetScript("OnShow", function()
        local shown = {}
        for _, row in ipairs(page.rows) do
            local on = not row.pad or StepOf("controller") ~= nil
            row:SetShown(on)
            if on then shown[#shown + 1] = row end
        end
        local step = #shown > 4 and 74 or 88
        for i, row in ipairs(shown) do
            row:SetPoint("TOPLEFT", page, "TOPLEFT", LEFT, -84 - (i - 1) * step)
        end
    end)
end

-- --------------------------------------------------------------------------
-- Navigation & Window builder
-- --------------------------------------------------------------------------
function ShowPage(index)
    pageIndex = index
    local shown = order[index]
    for i, page in ipairs(pages) do
        page:SetShown(i == shown)
    end
    frame.back:SetShown(index > 1)
    local name = order.names[index]
    local news = name == "whatsnew"
    frame.next:SetText(index == #order and "Finish" or news and "Set it up" or "Next")
    frame.skip:SetShown(index < #order)
    frame.skip:SetText(news and "Not now" or "Skip to the end")
    frame.step:SetText(string.format("Step %d of %d  \194\183  %s", index, #order, STEP_TITLES[name] or ""))
    -- The page comes up from a little below, the dots follow.
    local page = pages[shown]
    addon.Ease(frame, "page", 0.28, function(k)
        page:SetAlpha(k)
        page:SetPoint("TOPLEFT", 30, -72 - 12 * (1 - k))
        page:SetPoint("BOTTOMRIGHT", -30, 56 - 12 * (1 - k))
    end)
    frame.PaintDots()
    if frame.nav then frame.nav.Reset() end
end

-- Half the screen's height on any monitor, whatever the game's UI scale is (owner, 2026-12-29: "it's huge for me and I
-- have a big monitor": it grew by a quarter on a controller, to 70% of it; and again on the TV preset, "seems big"). Never
-- under one pixel a unit, where small print stops being readable.
local function SetupScale()
    local tall = UIParent:GetHeight()
    local scale = tall * 0.5 / HEIGHT
    local pixels = GetPhysicalScreenSize and select(2, GetPhysicalScreenSize()) or 0
    if pixels > 0 then scale = math.max(scale, tall / pixels) end
    return math.min(scale, (tall - 20) / HEIGHT)
end

local function Build()
    frame = addon.UIK.Window("SpeakStoneTutorialFrame", WIDTH, HEIGHT, "SpeakStone Setup")
    tinsert(UISpecialFrames, "SpeakStoneTutorialFrame")

    frame.step = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    frame.step:SetPoint("TOPLEFT", 30, -44)

    frame:HookScript("OnShow", function() addon.PlaceTutorial() end)

    function addon.PlaceTutorial()
        local self = frame
        if not self:IsShown() then return end
        self:SetScale(SetupScale())
        local settings = SpeakStoneSettingsFrame
        self:ClearAllPoints()
        if not (settings and settings:IsShown() and settings:GetLeft()) then
            self:SetPoint("CENTER")
        else
            local gap, w = 12, self:GetWidth()
            local screen = UIParent:GetWidth()
            if settings:GetLeft() - gap >= w then
                self:SetPoint("RIGHT", settings, "LEFT", -gap, 0)
            elseif screen - settings:GetRight() - gap >= w then
                self:SetPoint("LEFT", settings, "RIGHT", gap, 0)
            else
                local start = math.max(0, (screen - (w + gap + settings:GetWidth())) / 2)
                local _, y = settings:GetCenter()
                settings:ClearAllPoints()
                settings:SetPoint("LEFT", UIParent, "BOTTOMLEFT", start + w + gap, y)
                self:SetPoint("RIGHT", settings, "LEFT", -gap, 0)
            end
        end
        self:Raise()
    end

    frame:HookScript("OnHide", function()
        if DB() and UIParent:IsShown() then DB().tutorialVersion = TUTORIAL_VERSION end
        if testHandle then testHandle:Stop() testHandle = nil end
        if DB() and not DB().profile and addon.isFreshInstall then ApplyDefaults() end
    end)

    frame.back = addon.UIK.Button(frame, "Back", 100, 28, function() ShowPage(pageIndex - 1) end)
    frame.back:SetPoint("BOTTOMLEFT", 24, 16)
    frame.next = addon.UIK.Button(frame, "Next", 120, 28, function()
        if pageIndex == #order then frame:Hide() else ShowPage(pageIndex + 1) end
    end)
    frame.next:SetPoint("BOTTOMRIGHT", -24, 16)
    frame.next:SetSelected(true)
    frame.skip = addon.UIK.Button(frame, "Skip to the end", 130, 28, function()
        if order.names[pageIndex] == "whatsnew" then frame:Hide() else ShowPage(#order) end
    end)
    frame.skip:SetPoint("RIGHT", frame.next, "LEFT", -8, 0)
    -- One button stands out, the way on; these two are only words until they are pointed at.
    frame.back.quiet, frame.skip.quiet = true, true
    frame.back.Paint()
    frame.skip.Paint()

    -- One dot for each step, the steps done and the one on show lit.
    frame.dots = {}
    function frame.PaintDots()
        local ui = addon.MenuTheme().ui
        for i = 1, math.max(#order, #frame.dots) do
            local dot = frame.dots[i]
            if not dot then
                dot = frame:CreateTexture(nil, "ARTWORK")
                dot:SetHeight(4)
                frame.dots[i] = dot
            end
            dot:SetShown(i <= #order)
            dot:SetWidth(28)
            dot:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -30 - (#order - i) * 34, -50)
            local c = i <= pageIndex and ui.accent or ui.divider
            dot:SetColorTexture(c[1], c[2], c[3], i == pageIndex and 1 or i < pageIndex and 0.6 or 0.5)
        end
    end
    addon.ThemeRegister(function() if frame:IsShown() then frame.PaintDots() end end)

    pages, pageByName = {}, {}
    BuildWelcome()
    BuildSpeechBar()
    BuildYours()
    BuildSound()
    BuildTheme()
    BuildController()
    BuildDone()
    BuildWhatsNew()
    SetOrder(KBM_ORDER)

    if addon.GamepadNav then
        frame.nav = addon.GamepadNav(frame, {
            start = function() return frame.next end,
            back = function() if pageIndex > 1 then ShowPage(pageIndex - 1) else frame:Hide() end end,
            prev = function() if pageIndex > 1 then ShowPage(pageIndex - 1) end end,
            next = function() if pageIndex == #order then frame:Hide() else ShowPage(pageIndex + 1) end end,
            close = function() frame:Hide() end,
            -- On the buttons' own row, between Back and Skip.
            placeLegend = function(legend)
                legend:SetPoint("CENTER", frame, "BOTTOMLEFT", (24 + 100 + WIDTH - 24 - 120 - 8 - 130) / 2, 30)
            end,
            onLayout = function()
                addon.PlaceTutorial()
                local page = pages[order[pageIndex]]
                if page and page.Refresh then page.Refresh() end
            end,
        })
    end
end

function addon.ShowTutorial(page, whatsNew)
    if not DB() then return end
    if not frame then Build() end
    pageIndex = 1
    if whatsNew then
        SetOrder(PadPlayer() and NEW_PAD_ORDER or NEW_ORDER)
    else
        SetOrder(PadPlayer() and PAD_ORDER or KBM_ORDER)
    end
    defaultsApplied = false
    frame:Show()
    addon.PlaceTutorial()
    ShowPage(page or 1)
end

function addon.MaybeShowTutorial()
    local db = DB()
    local seen = db and db.tutorialVersion or 0
    if not db or seen >= TUTORIAL_VERSION then return false end
    addon.ShowTutorial(1, seen >= 1)
    return true
end
