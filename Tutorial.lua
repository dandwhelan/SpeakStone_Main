local addonName, addon = ...

-- First-start setup and premade settings profiles.
-- One step for each thing a player is likely to want their own way (owner, 2026-12-29: "can the tutorial be improved ...
-- as there are loads of settings that can be customised"), each shown as it will look, and a button that skips to the end:
--   1. Welcome        -- how SpeakStone will read, as one sentence with words to click (QuickSettings.lua), a sample
--                        line to hear, and the voice-pack check. A new install starts on the recommended defaults.
--   2. Speech bar     -- every look in a list, the real bar beside it (SpeechPicker.lua)
--   3. Make it yours  -- size, text, lines, buttons, opening and closing, and a few habits, on the real bar
--   3b. TV & Controller -- inserted ONLY when WoW's controller support is on (or from the welcome page's button)
--   4. Menu theme     -- the look of these windows
--   5. Ready to play  -- how to get to it all again + the capture card
-- Players who saw an older version get a short What's New run instead: what is new, the looks, the themes.

-- 8 (2026-12-29): the looks, the menu themes and the opening effects, so a player from before is shown them once.
local TUTORIAL_VERSION = 8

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
    db.speechTVSize = nil
    db.speechTVScale = nil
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
local WIDTH, HEIGHT = 760, 600        -- room for the list of looks
local CONTENT = WIDTH - 60
local frame, pages, pageIndex
local order, pageByName
local ShowPage
local KBM_ORDER = { "welcome", "speechbar", "yours", "theme", "done" }
local PAD_ORDER = { "welcome", "speechbar", "yours", "controller", "theme", "done" }
local SHORT_ORDER = { "whatsnew", "speechbar", "yours", "theme", "done" }
local STEP_TITLES = {
    welcome = "Welcome",
    speechbar = "Speech bar",
    yours = "Make it yours",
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
        after:SetText("The next steps are how it looks: the speech bar, its size, and a theme. All of it can be changed later in "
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
    guide:SetSelected(true)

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
-- Step: the speech bar. Every look in a list with the real bar beside it. A new install starts on Small; a player from
-- before finds their own picked and marked, so going on without a click keeps it.
-- --------------------------------------------------------------------------

-- A player from before, on the What's New run.
local function Returning()
    return order and order.names and order.names[1] == "whatsnew"
end

local function BuildSpeechBar()
    local page = NewPage("speechbar")
    local title = Title(page, "Your speech bar")
    local body = Body(page, title, "", 6)
    local had       -- the look a returning player came with

    local panel = CreateFrame("Frame", nil, page)
    panel:SetPoint("TOPLEFT", page, "TOPLEFT", -12, -50)
    panel:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 12, 0)
    local list = addon.UIK.LookList(panel, {
        top = 0, row = 20, stageH = 270, floating = true,
        note = function(key)
            if key == had then return "What you have now" end
            return key == "small" and "Recommended" or ""
        end,
        onPick = function(key)
            local db = DB()
            db.speechBar = key
            -- Picking a look is asking for the bar, whatever the sentence said.
            db.showSpeechFrame, db.showSubtitles = true, false
            for _, option in ipairs({ "speechBar", "showSpeechFrame", "showSubtitles" }) do
                if addon.SpeechSettingChanged then addon.SpeechSettingChanged(option) end
            end
            if addon.RefreshSettingChecks then addon.RefreshSettingChecks() end
            page.Refresh()
        end,
    })

    -- For a player who chose subtitles: which kind.
    local kinds = {}
    for i, style in ipairs(addon.SubtitleStyles) do
        local b = addon.UIK.Button(page, style.label, 100, 20, function()
            DB().subtitleStyle = style.key
            addon.SpeechSettingChanged("subtitleStyle")
            addon.PreviewSubtitles()
            if addon.RefreshSettingChecks then addon.RefreshSettingChecks() end
            page.Refresh()
        end)
        b:SetPoint("BOTTOMRIGHT", page, "TOPRIGHT", (i - #addon.SubtitleStyles) * 104 - 4, -18)
        b.key = style.key
        kinds[#kinds + 1] = b
    end

    local function Refresh()
        local mode = addon.SettingModes.WalkAway()
        for _, b in ipairs(kinds) do
            b:SetShown(mode == "subtitles")
            b:SetSelected((DB().subtitleStyle or "bar") == b.key)
        end
        if mode == "subtitles" or mode == "none" then
            body:SetText("You chose " .. (mode == "subtitles" and "subtitles" or "sound alone")
                .. ". Go on to keep that, or click a look to have the speech bar instead.")
        else
            body:SetText("It shows who is talking and the words as they are read. Point at a look to see it, click to have it.")
        end
        list.Refresh()
    end
    page:SetScript("OnShow", function()
        had = Returning() and (had or DB().speechBar) or nil
        Refresh()
    end)
    page.Refresh = Refresh
end

-- --------------------------------------------------------------------------
-- Step: make it yours -- the bar's size, words and buttons, how it comes and goes, and a few habits, on the real bar
-- --------------------------------------------------------------------------
local function BuildYours()
    local page = NewPage("yours")
    local title = Title(page, "Make it yours")
    local body = Body(page, title, "The bar below changes as you click. Nothing here is needed: it is all set to something sensible.", 6)
    local LEFT = 130
    local refresh = {}

    local stage = addon.UIK.BarStage(page, true)
    stage:SetPoint("TOPLEFT", body, "BOTTOMLEFT", 0, -10)
    stage:SetSize(CONTENT, 164)

    local y = -164 - 10
    local function Label(text, x)
        local label = Text(page, "GameFontHighlight")
        label:SetPoint("LEFT", stage, "TOPLEFT", x or 0, y - 11)
        label:SetText(text)
    end
    local function Row(text, choices, get, set)
        Label(text)
        local x, buttons = LEFT, {}
        for _, choice in ipairs(choices) do
            local w = choice[3] or 70
            local b = addon.UIK.Button(page, choice[2], w, 22, function()
                set(choice[1])
                page.Refresh()
                if addon.RefreshSettingChecks then addon.RefreshSettingChecks() end
            end)
            b:SetPoint("TOPLEFT", stage, "TOPLEFT", x, y)
            b.value = choice[1]
            buttons[#buttons + 1] = b
            x = x + w + 4
        end
        refresh[#refresh + 1] = function()
            local now = get()
            for _, b in ipairs(buttons) do b:SetSelected(b.value == now) end
        end
        y = y - 27
    end
    local function Save(option)
        return function(value)
            DB()[option] = value
            addon.SpeechSettingChanged(option)
        end
    end

    Row("Size", { { 0.6, "Tiny" }, { 0.8, "Small" }, { 1, "Normal" }, { 1.25, "Big" }, { 1.5, "Huge" } },
        function() return math.floor(addon.SpeechFrameScale() * 100 + 0.5) / 100 end,
        function(value) addon.SpeechFrameSetScale(value) end)
    Row("Text", { { "small", "Small" }, { "normal", "Normal" }, { "large", "Large" }, { "xlarge", "Extra large", 92 } },
        addon.SpeechFrameTextSize, addon.SpeechFrameSetTextSize)
    local lines = {}
    for n = 1, 6 do lines[n] = { n, tostring(n), 34 } end
    Row("Lines at a time", lines, addon.SpeechFrameLines, Save("speechLines"))
    Row("Pause and Stop", { { "hover", "When I point at it", 140 }, { "always", "Always", 74 } },
        function() return DB().speechButtons == "always" and "always" or "hover" end, Save("speechButtons"))

    -- How it comes and goes: a choice plays both on the bar above.
    y = y - 2
    Label("Opens")
    local open = addon.UIK.EffectDropdown(page, 210, "open", "speechOpenFx", true, stage.Replay)
    open:SetPoint("TOPLEFT", stage, "TOPLEFT", LEFT, y)
    Label("Closes", LEFT + 232)
    local close = addon.UIK.EffectDropdown(page, 210, "close", "speechCloseFx", true, stage.Replay)
    close:SetPoint("TOPLEFT", stage, "TOPLEFT", LEFT + 290, y)
    refresh[#refresh + 1] = open.Refresh
    refresh[#refresh + 1] = close.Refresh
    y = y - 38

    local checks = {}
    for i, spec in ipairs({
        { "speechWhileOpen", "Show it while the quest window is open too", "It normally waits until the window closes, as that shows the words already." },
        { "autoAcceptQuests", "Accept quests for me (Shift skips)", "Quests are accepted as they open and you hear them on the speech bar." },
        { "pauseAutoPlayInInstances", "Quiet in dungeons, raids and battlegrounds", "Nothing is read on its own inside an instance. Play still works." },
        { "duckOtherSounds", "Lower the game's music while a line is read", "Music and ambience are turned down, then put back." },
    }) do
        local check = Check(page, body, spec[1], spec[2], spec[3], 8, spec[1] == "autoAcceptQuests"
            and function(on) if on then addon.WarnAcceptAndStop() end end or nil)
        check:ClearAllPoints()
        check:SetPoint("TOPLEFT", stage, "TOPLEFT", (i - 1) % 2 * (CONTENT / 2 + 4), y - math.floor((i - 1) / 2) * 27)
        checks[i] = check
    end

    function page.Refresh()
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

-- Short What's New page for returning players
local function BuildWhatsNew()
    local page = NewPage("whatsnew")
    local title = Title(page, "New in SpeakStone")
    local body = Body(page, title, "", 12)
    local full = addon.UIK.Button(page, "Run the whole setup instead", 210, 26, function()
        SetOrder(PadOn() and PAD_ORDER or KBM_ORDER)
        ShowPage(1)
    end)
    full:SetPoint("TOPLEFT", body, "BOTTOMLEFT", 0, -18)
    page:SetScript("OnShow", function()
        local g = Gold()
        body:SetText(g .. "Speech bar looks|r: fifteen new ones, from a parchment scroll to the game's own metal and wood. "
            .. "Any of them can be made smaller, and shows as many lines as you like. Pick one on the next page, or keep yours.\n\n"
            .. g .. "Opening and closing|r: the bar can unroll, unfold, drop in, pop up and more, and go the same way.\n\n"
            .. g .. "Its buttons are out of the way|r: point at the bar, or click it, for Pause, Replay, Stop and Report.\n\n"
            .. g .. "Menu themes|r: these windows now come in parchment, with fourteen more to pick from.\n\n"
            .. g .. "Settings, tidied|r: pages are grouped by what you hear and what you see. "
            .. "Right-click the speech bar for its look, size and place.")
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
    frame.skip:SetShown(index < #order)
    local name = order.names[index]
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
    frame.skip = addon.UIK.Button(frame, "Skip to the end", 130, 28, function() ShowPage(#order) end)
    frame.skip:SetPoint("RIGHT", frame.next, "LEFT", -8, 0)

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
