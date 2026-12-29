local addonName, addon = ...

-- First-start setup and premade settings profiles.
-- Since 2026-12-06 one page does it (owner liked the settings redesign ideas: "make sure it's not a direct clone"):
--   1. Welcome       -- how SpeakStone will read, as one sentence with words to click (QuickSettings.lua), a sample
--                       line to hear, and the voice-pack check. A new install starts on the recommended defaults.
--   1b. TV & Controller -- inserted ONLY when WoW's controller support is on (or from the page's link)
--   2. Ready to play -- three tips + the capture card
-- The old Voice & Display and While-you-play pages are gone: the sentence holds their main choices, and the rest
-- is in /ss. Existing players who saw an older version get a short What's New run instead.

-- 7 (2026-12-08): the speech bar page, so a player from before is asked once about the smaller bar.
local TUTORIAL_VERSION = 7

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

local function DialogueUIInstalled()
    return (C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("DialogueUI")) or _G.DUIQuestFrame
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
    db.syncDialogueText = DialogueUIInstalled() and true or false
    -- Incorporate TV / controller defaults automatically when controller support is on.
    db.speechTVOnPad = true
    db.speechTVSize = nil
    db.speechTVTextSize = nil
    db.controllerRumble = true
    db.controllerShowLegend = true
    if PadOn() then
        db.speechCombat = "hide"
    end
    if addon.SpeechSettingChanged then
        for _, key in ipairs({ "showSubtitles", "showSpeechFrame", "speechCompact", "speechFitText",
                               "speechTVOnPad", "subtitleHighlight", "queueQuestSpeech",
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
            if not part.installed then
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
                testHandle = addon.PlayClip and addon.PlayClip("Interface\\AddOns\\" .. packName .. "\\Sounds\\" .. file, "Dialog")
                return true
            end
        end
    end
    return false
end

-- --------------------------------------------------------------------------
-- Window layout
-- --------------------------------------------------------------------------
local WIDTH, HEIGHT = 640, 520
local CONTENT = WIDTH - 60
local frame, pages, pageIndex
local order, pageByName
local ShowPage
local KBM_ORDER = { "welcome", "speechbar", "done" }
local PAD_ORDER = { "welcome", "speechbar", "controller", "done" }
local SHORT_ORDER = { "whatsnew", "speechbar", "done" }
local STEP_TITLES = {
    welcome = "Welcome",
    speechbar = "Speech bar",
    controller = "TV & Controller",
    done = "Ready to play",
    whatsnew = "What's new",
}

local function Gold() return addon.Theme().titleCode end
local function Good() return addon.Theme().light and "|cff1b6b2a" or "|cff4cd97b" end
local function Bad() return addon.Theme().light and "|cffa02b20" or "|cffff6b5e" end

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
    after:SetText("Everything else (sizes, fonts, timing, the controller) is in |cffffd100/ss|r, and so is this sentence.")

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
        for i, name in ipairs(PAD_ORDER) do
            if name == "controller" then ShowPage(i) end
        end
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
local function ApplyTVSize(on)
    local db = DB()
    -- The TV size is the large bar's (the small one ignores it, owner 2026-12-05).
    if on and db.speechBar ~= "scroll" then
        db.speechBar = "large"
        if addon.SpeechSettingChanged then addon.SpeechSettingChanged("speechBar") end
    end
    db.speechTVOnPad = on and true or false
    db.speechAutoScroll = true
    if on and addon.SpeechFrameResetPosition then addon.SpeechFrameResetPosition() end
    if addon.SpeechSettingChanged then
        addon.SpeechSettingChanged("speechTVOnPad")
        addon.SpeechSettingChanged("speechSize")
        addon.SpeechSettingChanged("speechTextSize")
    end
end

local function BuildController()
    local page = NewPage("controller")
    local title = Title(page, "Playing with a controller or on a TV?")
    local hint = Body(page, title, "Pick your prompts below. Every setting here also lives in /ss under TV & More.", 6)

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

    page.big = addon.UIK.Check(page, "TV / Sofa size on controller: big gliding text at top of screen")
    page.big:SetPoint("TOPLEFT", choices[1], "BOTTOMLEFT", 0, -46)
    page.big:SetHitRectInsets(0, -(page.big.text:GetStringWidth() + 6), 0, 0)
    page.big:SetScript("OnClick", function(self) ApplyTVSize(self:GetChecked()) end)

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

    local rec = addon.UIK.Button(page, "Apply recommended TV / Sofa settings", 280, 28, function()
        local db = DB()
        if not (db.controllerLayout == "XBOX" or db.controllerLayout == "PS") and addon.SetControllerLayout then
            addon.SetControllerLayout((addon.ControllerDetect and addon.ControllerDetect()) or "XBOX")
        end
        ApplyTVSize(true)
        db.speechCompact = true
        db.speechFitText = false
        db.speechAutoScroll = true
        db.speechCombat = "hide"
        db.speechHideOnTaxi = false
        db.controllerRumble = true
        db.controllerShowLegend = true
        db.autoAcceptQuests = true
        db.queueQuestSpeech = true
        db.showSpeechFrame = true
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
    guide:SetSelected(true)

    local settings = addon.UIK.Button(page, "Open Settings", 140, 28, function()
        if addon.ShowSettings then addon:ShowSettings() end
    end)
    settings:SetPoint("LEFT", guide, "RIGHT", 8, 0)

    page:SetScript("OnShow", function()
        local g = Gold()
        local lead = addon.SentenceText and (Good() .. addon.SentenceText() .. "|r\n\n")
            or ("Profile: " .. Good() .. (ProfileName(DB().profile) or "Custom") .. "|r\n\n")
        body:SetText(lead
            .. "Talk to any quest giver to hear SpeakStone in action. Three quick things to know:\n\n"
            .. "  - " .. g .. "/ss|r opens Settings. " .. g .. "Right-click the minimap icon|r for Pause, Replay, "
            .. "Stop and the " .. g .. "Journal|r of every voiced line.\n"
            .. "  - " .. g .. "F6|r plays the current quest; right-click the speech bar to resize or lock it.\n"
            .. "  - Something sound wrong? Click the faint " .. ALERT .. " sign on the speech bar or Dialogue UI.")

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
-- Step: the speech bar, small or large (owner 2026-12-08: "smaller speech bar should be the new default, give
-- users on next login or on the tutorial, the option to pick which speech bar they want"; he approved the mock-up,
-- docs/speech_bar_picker_20261208.png, "Yes, build it"). A new install sees it after the welcome, on the small bar;
-- a player from before sees it once with What's New, with their own bar picked and marked, so going on without a
-- click keeps it. A click switches the bar at once and shows the real one on screen.
-- --------------------------------------------------------------------------
local BAR_SHAPES = {   -- the speech bar's real sizes (SpeechFrame.lua LayoutSizes)
    small = { w = 580, h = 132, head = 60, lines = 3 },
    large = { w = 720, h = 146, head = 84, lines = 4 },
}
-- 0.52 (was 0.66) since the Floating card joined them (2026-12-19), so the three fit the page.
local BAR_PREVIEW_SCALE = 0.52
local BAR_SAMPLE = "This is the speech bar. It shows who is talking and the words they say, lit as they are read, "
    .. "so you can follow along or catch a line you missed. Drag it anywhere, and point at it to pause, stop or "
    .. "replay."

local function Hex(c)
    local function B(v) return math.floor((tonumber(v) or 1) * 255 + 0.5) end
    return string.format("|cff%02x%02x%02x", B(c[1]), B(c[2]), B(c[3]))
end

local function Round(frame, layer, sub, size)
    local t = frame:CreateTexture(nil, layer, nil, sub)
    t:SetSize(size, size)
    local m = frame:CreateMaskTexture()
    m:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    m:SetAllPoints(t)
    t:AddMaskTexture(m)
    return t
end

-- A still picture of the speech bar at its real size, scaled down: what each choice gives.
local function MiniBar(parent, key)
    local shape = BAR_SHAPES[key]
    local bar = CreateFrame("Frame", nil, parent)
    bar:SetSize(shape.w, shape.h)
    bar:SetScale(BAR_PREVIEW_SCALE)
    bar.back = bar:CreateTexture(nil, "BACKGROUND")
    bar.back:SetAllPoints()
    bar.edge = addon.UIK.MakeBorder(bar)
    bar.ring = Round(bar, "BORDER", 0, shape.head)
    bar.ring:SetPoint("LEFT", bar, "LEFT", 12, 0)
    bar.face = Round(bar, "ARTWORK", 0, shape.head - 6)
    bar.face:SetPoint("CENTER", bar.ring)
    bar.face:SetTexture("Interface\\AddOns\\" .. addonName .. "\\cs_icon.tga")
    local left = 12 + shape.head + 14
    bar.name = bar:CreateFontString(nil, "ARTWORK", key == "small" and "GameFontNormal" or "GameFontNormalLarge")
    bar.name:SetPoint("TOPLEFT", left, -10)
    bar.name:SetText("SpeakStone")
    bar.kind = bar:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    bar.kind:SetPoint("BOTTOMLEFT", bar.name, "BOTTOMRIGHT", 10, 1)
    bar.kind:SetText("A sample line")
    bar.time = bar:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    bar.time:SetPoint("TOPRIGHT", -14, -12)
    bar.time:SetText("0:04 / 0:12")
    -- Pause and stop, drawn as the bar draws them: two bars and a square.
    bar.icons = {}
    local function Icon(w, h, x)
        local t = bar:CreateTexture(nil, "ARTWORK")
        t:SetSize(w, h)
        t:SetPoint("RIGHT", bar.time, "LEFT", x, 0)
        bar.icons[#bar.icons + 1] = t
    end
    Icon(9, 9, -12)
    Icon(3, 10, -30)
    Icon(3, 10, -36)
    bar.text = bar:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    bar.text:SetPoint("TOPLEFT", bar.name, "BOTTOMLEFT", 0, -8)
    bar.text:SetWidth(shape.w - left - 14)
    bar.text:SetJustifyH("LEFT")
    bar.text:SetJustifyV("TOP")
    bar.text:SetSpacing(3)
    if bar.text.SetMaxLines then bar.text:SetMaxLines(shape.lines) end
    bar.track = bar:CreateTexture(nil, "ARTWORK")
    bar.track:SetPoint("BOTTOMLEFT", left, 10)
    bar.track:SetPoint("BOTTOMRIGHT", -14, 10)
    bar.track:SetHeight(2)
    bar.fill = bar:CreateTexture(nil, "OVERLAY")
    bar.fill:SetPoint("TOPLEFT", bar.track)
    bar.fill:SetSize((shape.w - left - 14) * 0.38, 2)
    function bar.Paint()
        local theme = addon.Theme()
        local b = theme.back or { 0, 0, 0, 0.9 }
        bar.back:SetColorTexture(b[1], b[2], b[3], math.max(b[4] or 1, 0.9))
        local line = theme.line or { 1, 1, 1, 0.4 }
        bar.edge:SetColor(line[1], line[2], line[3], 1)
        bar.ring:SetColorTexture(theme.accent[1], theme.accent[2], theme.accent[3], 1)
        bar.name:SetTextColor(theme.title[1], theme.title[2], theme.title[3])
        bar.kind:SetTextColor(theme.sub[1], theme.sub[2], theme.sub[3])
        bar.time:SetTextColor(theme.sub[1], theme.sub[2], theme.sub[3])
        -- The buttons and time are drawn only when the player keeps them always in view (speechButtons).
        local buttons = DB().speechButtons == "always"
        bar.time:SetShown(buttons)
        for _, t in ipairs(bar.icons) do
            t:SetColorTexture(theme.text[1], theme.text[2], theme.text[3], 0.75)
            t:SetShown(buttons)
        end
        local t = theme.text
        bar.text:SetTextColor(t[1], t[2], t[3])
        bar.text:SetText((BAR_SAMPLE:gsub("lit as they are read", Hex(theme.accent) .. "%0|r")))
        local tr = theme.track or { 1, 1, 1, 0.12 }
        bar.track:SetColorTexture(tr[1], tr[2], tr[3], math.max(tr[4] or 1, 0.35))
        bar.fill:SetColorTexture(t[1], t[2], t[3], 0.9)
    end
    return bar
end

local function BuildSpeechBar()
    local page = NewPage("speechbar")
    local title = Title(page, "Your speech bar")
    local body = Body(page, title, "", 8)
    local cards = {}

    local function Choose(key)
        DB().speechBar = key
        if addon.SpeechSettingChanged then addon.SpeechSettingChanged("speechBar") end
        if addon.RefreshSettingChecks then addon.RefreshSettingChecks() end
        for _, card in ipairs(cards) do card.Refresh() end
        -- The real bar too, so the choice is seen at its true size.
        if addon.SpeechFrameShowPreview then addon.SpeechFrameShowPreview() end
    end

    -- The bar picked now, as one of the cards' keys.
    local function Mine()
        local bar = DB().speechBar
        return (bar == "large" or bar == "float" or bar == "scroll") and bar or "small"
    end

    -- A card with no shape in BAR_SHAPES (Floating, Scroll) is the label and its line alone, half the page wide: the
    -- two share a row. Its line makes way for the "What you have now" tag.
    local function Card(key, label, about, anchor)
        local shape = BAR_SHAPES[key]
        local card = CreateFrame("Button", nil, page)
        card:SetSize(shape and CONTENT or (CONTENT - 10) / 2, shape and (34 + math.ceil(shape.h * BAR_PREVIEW_SCALE)) or 34)
        card:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -10)
        card.key = key
        card.back = card:CreateTexture(nil, "BACKGROUND")
        card.back:SetAllPoints()
        card.edge = addon.UIK.MakeBorder(card)
        card.dotRing = Round(card, "ARTWORK", 0, 14)
        card.dotRing:SetPoint("TOPLEFT", 10, -9)
        card.dotHole = Round(card, "ARTWORK", 1, 10)
        card.dotHole:SetPoint("CENTER", card.dotRing)
        card.dot = Round(card, "ARTWORK", 2, 6)
        card.dot:SetPoint("CENTER", card.dotRing)
        card.label = Text(card, "GameFontNormalLarge")
        card.label:SetPoint("LEFT", card.dotRing, "RIGHT", 8, 0)
        card.label:SetText(label)
        card.tag = Text(card, "GameFontHighlightSmall")
        card.tag:SetPoint("LEFT", card.label, "RIGHT", 10, 0)
        card.about = Text(card, "GameFontHighlightSmall")
        card.about:SetPoint("LEFT", card.tag, "RIGHT", 10, 0)
        card.about:SetText(about)
        -- The mini bar is scaled, so its offsets are in its own units.
        if shape then
            card.bar = MiniBar(card, key)
            card.bar:SetPoint("TOPLEFT", card, "TOPLEFT", 10 / BAR_PREVIEW_SCALE, -28 / BAR_PREVIEW_SCALE)
        end
        card:SetScript("OnClick", function() Choose(key) end)
        function card.Refresh()
            local theme = addon.Theme()
            local on = Mine() == key
            local c = theme.card or { 0, 0, 0, 0.3 }
            card.back:SetColorTexture(c[1], c[2], c[3], on and math.min((c[4] or 0.3) * 2, 0.9) or (c[4] or 0.3))
            local a, l = theme.accent, theme.line or { 1, 1, 1, 0.3 }
            if on then card.edge:SetColor(a[1], a[2], a[3], 1) else card.edge:SetColor(l[1], l[2], l[3], 0.5) end
            card.dotRing:SetColorTexture(theme.sub[1], theme.sub[2], theme.sub[3], 1)
            local p = theme.ui and theme.ui.panel or { 0.1, 0.1, 0.1, 1 }
            card.dotHole:SetColorTexture(p[1], p[2], p[3], 1)
            card.dot:SetColorTexture(a[1], a[2], a[3], 1)
            card.dot:SetShown(on)
            if not shape then card.about:SetShown((card.tag:GetText() or "") == "") end
            card.label:SetTextColor(theme.title[1], theme.title[2], theme.title[3])
            card.about:SetTextColor(theme.sub[1], theme.sub[2], theme.sub[3])
            if card.bar then card.bar.Paint() end
        end
        cards[#cards + 1] = card
        return card
    end

    local small = Card("small", "Small", "Three lines that roll with the voice.", body)
    local large = Card("large", "Large", "A bigger head and more text, for reading along.", small)
    local floating = Card("float", "Floating", "The words over the world, no panel.", large)
    local paper = Card("scroll", "Scroll", "Parchment, with a waveform.", large)
    paper:ClearAllPoints()
    paper:SetPoint("LEFT", floating, "RIGHT", 10, 0)

    local listen = addon.UIK.Button(page, "Hear a sample line", 160, 26, function()
        local play = addon.PlaySampleLine or PlayTestClip
        if not play() then
            print("|cff33ff99SpeakStone:|r no voice pack is installed yet, so there is nothing to play.")
        end
    end)
    listen:SetPoint("TOPLEFT", floating, "BOTTOMLEFT", 0, -12)
    local where = Text(page, "GameFontHighlightSmall", CONTENT - 176)
    where:SetPoint("LEFT", listen, "RIGHT", 14, 0)
    where:SetText("Change it any time in |cffffd100/ss|r > Speech bar.")

    page:SetScript("OnShow", function()
        -- A player from before (the What's New run) is asked about the new bar, their own marked; a new one just picks.
        local returning = order and order.names and order.names[1] == "whatsnew"
        local mine = Mine()
        title:SetText(returning and "A smaller speech bar" or "Your speech bar")
        body:SetText(returning
            and "SpeakStone now has a smaller speech bar, and new players start on it. Click the one you want; going on without a click keeps the one you have."
            or "It shows who is talking and the words while they speak. Click one; it changes at once.")
        local tagCode = addon.Theme().subCode or "|cff9d9d9d"
        small.tag:SetText(tagCode .. (returning and (mine == "small" and "What you have now" or "New") or "Recommended") .. "|r")
        large.tag:SetText(returning and mine == "large" and (tagCode .. "What you have now|r") or "")
        floating.tag:SetText(returning and mine == "float" and (tagCode .. "What you have now|r") or "")
        paper.tag:SetText(returning and mine == "scroll" and (tagCode .. "What you have now|r") or "")
        for _, card in ipairs(cards) do card.Refresh() end
    end)
    page:SetScript("OnHide", function()
        if addon.SpeechFrameHidePreview then addon.SpeechFrameHidePreview() end
    end)
    page.Refresh = function() for _, card in ipairs(cards) do card.Refresh() end end
end

-- Short What's New page for returning players
local function BuildWhatsNew()
    local page = NewPage("whatsnew")
    local title = Title(page, "New in SpeakStone")
    local body = Body(page, title, "", 12)
    local full = addon.UIK.Button(page, "Show me the new setup page", 210, 26, function()
        SetOrder(PadOn() and PAD_ORDER or KBM_ORDER)
        ShowPage(1)
    end)
    full:SetPoint("TOPLEFT", body, "BOTTOMLEFT", 0, -18)
    page:SetScript("OnShow", function()
        local g = Gold()
        body:SetText(g .. "A smaller speech bar|r: three lines that roll with the voice. Pick it or keep yours on the next page.\n\n"
            .. g .. "A new Settings window|r: pages down the side and a search box that finds any setting. "
            .. "Its first page says how SpeakStone reads in one sentence: click a phrase to change it.\n\n"
            .. g .. "The Journal|r (was the Guide): quests, greetings, books and the Lore book's places in one window. "
            .. "\"Play as one story\" reads a zone's quests one after another.\n\n"
            .. g .. "Right-click the minimap icon|r for Pause, Replay, Stop, two quick switches and Report. "
            .. "Shift-click replays the last line; middle-click pauses.\n\n"
            .. g .. "/ss help|r lists the new commands: /ss pause, /ss replay, /ss stop, /ss find <words>.")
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
    frame.next:SetText(index == #order and "Finish" or "Next")
    local name = order.names[index]
    frame.step:SetText(string.format("Step %d of %d  \194\183  %s", index, #order, STEP_TITLES[name] or ""))
    if frame.nav then frame.nav.Reset() end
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
        local layout = DB().controllerLayout
        local pad = layout == "XBOX" or layout == "PS"
            or (layout == nil and addon.ControllerDetect and addon.ControllerDetect() ~= nil)
        local padScale = pad and 1.25 or 1
        self:SetScale(math.min(padScale, (UIParent:GetHeight() - 20) / HEIGHT))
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

    pages, pageByName = {}, {}
    BuildWelcome()
    BuildSpeechBar()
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
    local names = whatsNew and SHORT_ORDER or (PadOn() and PAD_ORDER or KBM_ORDER)
    SetOrder(names)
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
