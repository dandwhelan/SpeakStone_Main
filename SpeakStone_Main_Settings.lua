local addonName, addon = ...
local SpeakStone = {}

EventUtil.ContinueOnAddOnLoaded(addonName, function()
    SpeakStone_MainDB = SpeakStone_MainDB or {}
    if addon.EnsureDB then addon.EnsureDB() end
    SpeakStone:CreateSettings()
end)

local WEBSITE = "speakstone.beanw.co.uk"

local SPEECH_FRAME_INFO = "When you walk away from a quest giver while a line is still being read (or a quest is "
    .. "auto-accepted), a bar shows the NPC, the quest and the text, with Pause, Stop and Replay.\n\n"
    .. "|cffffd100About Pause:|r WoW can only play a sound file from the start. It can't pause one or jump into the "
    .. "middle, so Pause stops the voice. Resume plays a short line again from the beginning; a long line stored "
    .. "in parts picks up at the start of the part it was paused in.\n\n"
    .. "Right-click the bar to change its look, size and place. |cffffd100/ss frame|r shows a sample to place it with."

local GOLD = { 1, 0.82, 0 }

local function AttachTooltip(frame, title, body)
    if not body then return end
    frame:HookScript("OnEnter", function(self)
        local text = type(body) == "function" and body() or body
        if not text or text == "" then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(type(title) == "function" and title() or title, GOLD[1], GOLD[2], GOLD[3])
        GameTooltip:AddLine(text, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    frame:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

local function CreateInfoIcon(parent, title, body)
    local icon = CreateFrame("Button", nil, parent)
    icon:SetSize(16, 16)
    icon:SetNormalTexture("Interface\\common\\help-i")
    icon:SetHighlightTexture("Interface\\common\\help-i", "ADD")
    AttachTooltip(icon, title, body)
    return icon
end

local function OpenAudioLibraryUI(mode)
    if addon.OpenAudioLibrary then
        addon.OpenAudioLibrary(mode)
    else
        print("SpeakStone: the audio library window is not available.")
    end
end

local function ExportHarvest()
    if addon.ShowHarvestExport then
        addon.ShowHarvestExport()
    end
end

StaticPopupDialogs["SPEAKSTONE_CONFIRM_CLEAR_HARVEST"] = {
    text = "Clear everything SpeakStone has captured -- quest text, greetings and books?\n\nThis cannot be undone, and anything not yet submitted is lost.",
    button1 = YES,
    button2 = NO,
    OnAccept = function()
        if SpeakStoneHarvesterDB then
            SpeakStoneHarvesterDB.quests = {}
            SpeakStoneHarvesterDB.gossip = {}
            SpeakStoneHarvesterDB.itemText = {}
        end
        if addon.HarvestWipe then
            addon.HarvestWipe()
            print("SpeakStone: captured text cleared.")
        end
        if addon.RefreshSettingsStatus then addon.RefreshSettingsStatus() end
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

-- "Clear found lore" and /ss forget lore: the list in use, this character's own or the shared one (Lore.lua).
local function ClearFoundLore()
    local own = addon.LoreProgressForget and addon.LoreProgressForget()
    if addon.LoreBookInvalidate then addon.LoreBookInvalidate() end
    print("SpeakStone: forgot every place " .. (own and "this character has" or "you have") .. " found. Their stories are told again as you arrive.")
end

StaticPopupDialogs["SPEAKSTONE_CONFIRM_CLEAR_LORE"] = {
    text = "Clear the lore %s found?\n\nEvery story is locked again in the Journal, and told the next time you find its place. This cannot be undone.",
    button1 = YES,
    button2 = NO,
    OnAccept = ClearFoundLore,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

StaticPopupDialogs["SPEAKSTONE_CONFIRM_RESET"] = {
    text = "Put every SpeakStone setting back to how it was when new?\n\nYour favourites, history and captured text are kept. The interface reloads.",
    button1 = YES,
    button2 = NO,
    OnAccept = function()
        addon.ResetSettings()
        ReloadUI()
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

-- Every pack a complete install has, per family. A name added here brings the missing-packs window back for players who
-- pressed "Don't show me again" (PackReminder.lua), so add a pack only once it is out. optional: the Lore pack, not needed for quests, books or greetings
-- (owner 2026-12-10: "lore isnt essential") but reported as missing, marked optional (owner 2026-12-21: "flag it as
-- missing add-on pack").
local EXPECTED_PACK_FAMILIES = {
    {
        prefix = "SpeakStone_Pack_",
        packs = {
            "Classic_Part1", "Classic_Part2", "TheBurningCrusade",
            "WrathoftheLichKing", "Cataclysm_Part1", "Cataclysm_Part2", "MistsofPandaria",
            "WarlordsofDraenor", "Legion", "BattleforAzeroth", "Shadowlands",
            "Dragonflight", "TheWarWithin", "Midnight", "Chatter_Part1", "Chatter_Part2",
            "Chatter_Part3",
        },
        optional = { "Lore" },
    },
    {
        prefix = "SpeakStone_Forever_",
        packs = { "Audio_Pack1", "Audio_Pack2", "Audio_Pack3", "Chatter" },
        optional = { "Pack_Lore" },
    },
}
addon.EXPECTED_PACK_FAMILIES = EXPECTED_PACK_FAMILIES

local function MissingPacks(installedPacks)
    local installed = {}
    for _, pack in ipairs(installedPacks) do installed[pack.name] = true end
    local best, bestHits = EXPECTED_PACK_FAMILIES[1], -1
    for _, family in ipairs(EXPECTED_PACK_FAMILIES) do
        local hits = 0
        for _, short in ipairs(family.packs) do
            if installed[family.prefix .. short] then hits = hits + 1 end
        end
        if hits > bestHits then best, bestHits = family, hits end
    end
    local missing = {}
    for _, short in ipairs(best.packs) do
        if not installed[best.prefix .. short] and not (addon.PackOff and addon.PackOff(best.prefix .. short)) then
            table.insert(missing, (short:gsub("_", " ")))
        end
    end
    return missing
end

-- The Lore pack is not installed (LorePackInfo / HasLorePack: PackPrompts.lua).
local function LoreMissing()
    return addon.HasLorePack ~= nil and not addon.HasLorePack()
end

-- The state of the voice packs in words: the sidebar button, its tooltip, the line on Home and Voice packs, and
-- whether nothing is missing.
function addon.VoicePackStatus(packs, clips, quests)
    if clips == 0 then
        return "No voice packs", "No voice packs are installed yet. Click to see where to get them.",
            "No voice packs are installed yet, so nothing can be read aloud. Get them below.", false
    end
    local missing = MissingPacks(packs or {})
    local lore = LoreMissing()
    if #missing == 0 and not lore then
        return "All voice packs", string.format("%d clips across %d quests.\nEvery voice pack is installed.", clips, quests),
            string.format("Every voice pack is installed: %d voiced lines across %d quests.", clips, quests), true
    end
    local tip = string.format("%d clips across %d quests.", clips, quests)
    local line = string.format("%d voiced lines across %d quests.", clips, quests)
    if #missing > 0 then
        local names = table.concat(missing, ", ")
        tip = tip .. "\nMissing: " .. names
        line = line .. string.format(" Missing: %s, so %s stay silent.", names, #missing == 1 and "its lines" or "their lines")
    end
    if lore then
        tip = tip .. "\nMissing (optional): Lore, the stories of zones, areas, dungeons and bosses. Click for the link."
        line = line .. " Missing (optional): the Lore pack, the stories of zones, areas, dungeons and bosses."
    end
    local n = #missing + (lore and 1 or 0)
    local pill = #missing == 0 and "Lore pack missing" or (n .. " voice pack" .. (n == 1 and "" or "s") .. " missing")
    return pill, tip, line, false
end

-- What's new (newest first, up to 20 items). Player wording only. WoW Forever has no delves: a line that names them is
-- left out there (owner, 2026-12-31), so keep delves on a line of their own.
local WHATS_NEW = {
    { "7.0.6", "2027-01-02", {
        "A new look, BASIC, like an old home computer. It comes as a menu theme and as a speech bar that types the words out.",
        "All speech bar looks now have a page of their own: /ss > Speech bar looks. Point at a look to see it, click to choose it.",
        "If a SpeakStone voice pack is missing, a window tells you which one. You can turn it off until a new pack comes out.",
        "Teletext: the top of the page no longer goes missing, and the keys at the bottom are smaller.",
        "Greetings that have a small picture in their text are now voiced too.",
        "Retail: 93 new voiced lines, in the Mists of Pandaria and Chatter Part 3 packs. WoW Forever: one line re-recorded, in Audio Pack 3.",
        "If the game was open while you updated, close it fully and start it again." } },
    { "7.0.5", "2027-01-01", {
        "Speech bar: a new look, Teletext. The words come in row by row, like a page on an old television. Pick it in /ss > Speech bar.",
        "With Teletext you choose how the text comes: the page first, or each line with the voice.",
        "Retail: 323 new voiced lines. WoW Forever: 99 new voiced lines.",
        "Scenes and objects that nobody speaks are now read by the narrator, about 540 lines.",
        "Retail: over 50 characters now sound the same as in WoW Forever, and the Stoneborn have new voices.",
        "If the game was open while you updated, close it fully and start it again. Update your voice packs together with this add-on." } },
    { "7.0.4", "2026-12-31", {
        "Raids have their own switch for lore stories, apart from Dungeons. In /ss > Zone lore.",
        "Retail: Delves have their own switch too.",
        "Nothing changes until you pick. If you had Dungeons off, raids stay off as well." } },
    { "7.0.3", "2026-12-31", {
        "Every voice pack has its own icon in the add-on list: a colour for each expansion, and a badge for quests, books, greetings or lore. WoW Forever's are emerald green.",
        "Retail: 100 new voiced lines, most of them greetings.",
        "WoW Forever: 11 new voiced lines, most of them greetings.",
        "Update your voice packs together with this add-on." } },
    { "7.0.2", "2026-12-31", {
        "Lore unlocks: the stories you find can be shared by all your characters, as before, or separate for each one. In /ss > Zone lore.",
        "Going separate, SpeakStone asks whether this character keeps the stories found so far or starts fresh. Your shared list is never deleted.",
        "Clear found lore, on the same page, starts you again from no stories found." } },
    { "7.0.1", "2026-12-30", {
        "Retail: about 780 new voiced lines. Among them 32 books, most from Dalaran's shelves, such as the Journal of Archmage Antonidas and The Fluffy Bunny.",
        "WoW Forever: over 110 new voiced lines, most of them greetings.",
        "About 200 retail and 175 WoW Forever greetings played the words of another line. They now play their own, or stay silent until they have a voice.",
        "A book of one page no longer goes on with a page from another book of the same title.",
        "WoW Forever: about 300 quest lines in the Journal show their words again.",
        "SpeakStone has a new icon. Update your voice packs together with this add-on." } },
    { "7.0.0", "2026-12-29", {
        "Fifteen new looks for the speech bar, from a parchment scroll to the game's own wood, metal and stone. New players start on Keystone; yours stays until you pick another. In /ss > Speech bar.",
        "Zone stories, dungeon bosses and delves come on a card made for the look you picked.",
        "Subtitles can drift away into the stars, like the start of a space film.",
        "The bar can unroll, unfold, drop in or pop up, and go the same way. Its size, its lines and how it opens are all yours to set.",
        "Pause, Replay, Stop and Report stay out of sight until you point at the bar or click it.",
        "Choose which of the game's volume sliders the voices follow. In /ss > Sound.",
        "Fifteen themes for SpeakStone's own windows, and settings grouped by what you hear and what you see. In /ss > Menu theme.",
        "An NPC's chat replies can wait their turn instead of cutting each other off. In /ss > Reading.",
        "PlayStation controllers: the light bar follows the voice, and the triggers tick as lines start and stop.",
        "The Journal's Packs page shows when each voice pack last played, so you can spot the ones you don't need.",
        "The setup shows it all, step by step: /ss welcome." },
        "Interface Leveling Up Patch" },
    { "6.5.3", "2026-12-24", {
        "More than 1,200 NPC greetings that already had a voice but stayed silent now play: greetings written in more than one paragraph.",
        "The same greetings now also play when the game is in German, French, Spanish, Italian, Portuguese, Russian, Korean or Chinese." } },
    { "6.5.2", "2026-12-24", {
        "Kum'isha the Collector has a new voice, the same one on every line, in retail and WoW Forever.",
        "WoW Forever: 16 new voiced lines, and 10 more lines moved to a voice that fits who is speaking.",
        "Retail: Seraphina Bloodheart now greets you, and one line of The Voidspire is in the right voice." } },
    { "6.5.1", "2026-12-23", {
        "Lorewalking: the Lore Keeper of Norgannon in Uldaman is voiced, with 14 new pages, including during the story where the game hides who is speaking.",
        "New voiced lines: over 100 for WoW Forever and a handful for retail.",
        "With Dialogue UI, a talking character's head no longer hangs on the screen behind the window.",
        "Controller: the \"Control the speech bar\" reminder is now off. Turn it back on in /ss > Controller & TV." } },
    { "6.5.0", "2026-12-22", {
        "The biggest voice update in a while: over 18,000 retail lines and 1,500 WoW Forever lines re-recorded, clearer and better acted. Update your voice packs together with this add-on.",
        "Characters keep one voice across their quests, and lines read by the wrong character are now spoken by the right one.",
        "Retail: Burning Crusade quests now live in the Burning Crusade pack. Get it if you play through Outland.",
        "Retail: quests that are no longer in the game have no audio any more. If a quest you can still do has gone silent, please report it." } },
    { "6.4.11", "2026-12-22", {
        "Logging in is a little quicker: the add-on now skips the text it keeps for game languages you don't use.",
        "A quest played from the quest tracker shows its words in your own game language.",
        "If you only have the Lore pack, SpeakStone now tells you where to get the voice packs.",
        "The old \"SpeakStone_TWW_EN\" and \"SpeakStone_TWW_FR\" packs no longer play. If you still use one, install the War Within voice pack instead." } },
    { "6.4.10", "2026-12-21", {
        "The optional Lore pack tells the story of each zone, area, dungeon and boss as you arrive. If you don't have it, /ss > Voice packs now shows it as missing, with the link to get it. Everything else works the same without it.",
        "Chinese, Korean, Russian and French clients: greetings that mention your name, class or race now play.",
        "A book opened during a quest line reads all its pages, and a quest played from the tracker shows its own words." } },
    { "6.4.9", "2026-12-21", {
        "The guide grid for moving the speech bar, subtitles or lore banner can be set up your way: colour, line thickness, columns and rows. In /ss > Advanced, click \"Show grid options\"." } },
    { "6.4.8", "2026-12-21", {
        "Moving the speech bar, subtitles or lore banner shows a guide grid, and the frame snaps to the centre or a grid line. Hold Shift to place it freely; switch the grid off in /ss > Advanced." } },
    { "6.4.7", "2026-12-20", {
        "Game clients in other languages: NPC greetings now play the right line, and books are read aloud. Before, most greetings and every book stayed silent unless the game was in English.",
        "Retail Lore pack: area stories now play in other languages too.",
        "Lines that call you \"boy\" or \"girl\" (and similar words) can now say the right one for your character. New and remade lines first." } },
    { "6.4.6", "2026-12-20", {
        "New way to show lines: Floating. The name and the words float over the world with no panel, on a soft shade you can set from clear to dark; the buttons show when you point at it. Pick it in /ss > On screen.",
        "Speech bar: the progress line no longer touches the last line of text, and the controller hint sits below the bar." } },
    { "6.4.5", "2026-12-19", {
        "The \"Stop all playback\" key (Options > Keybindings > AddOns > SpeakStone) now stops a line even when no text is on screen." } },
    { "6.4.4", "2026-12-18", {
        "With \"Stop reading when the window closes\" on, a vendor, trainer, flight master or bank greeting now stops when you close that window.",
        "\"Stop reading when the window closes\" now explains that a quest accepted for you keeps playing, since the game closes that window itself.",
        "To Go'shek Farm: Alliance players hear Lady Jaina Proudmoore's own words; Horde players still hear Thrall." } },
    { "6.4.0", "2026-12-14", {
        "Smoother play: the speech bar, subtitles, tracker buttons and the Journal only redraw when something changes, and the Journal's search waits until you stop typing.",
        "Fewer errors on the newest game client when a quest, character or book name is hidden by the game.",
        "Safer in combat: the controller and the quest tracker buttons no longer touch the game's own frames during a fight.",
        "With Spoken: pressing Skip there now stops the line here too, instead of moving on to the next one.",
        "New: /ss export opens the window with the quest and book text you have gathered." } },
    { "6.3.2", "2026-12-12", {
        "Playing the game in another language (French, German and others)? Many characters' greetings and the zone stories now play too. Quests already did.",
        "A quest whose text changes as you progress now plays the words you see.",
        "More greetings play: quest givers' greeting windows, and some lines the game shows without a name on record." } },
    { "6.3.0", "2026-12-10", {
        "Delves, old raids and their bosses now have stories to hear when you arrive (with the Lore pack). A zone's story plays as you arrive, with no button to press.",
        "Story cards show the game's own pictures, and the big picture slowly moves while a story plays (Settings > Zone lore turns it off).",
        "New: \"Tell a place's story every time you arrive\" in Settings > Zone lore (off unless you turn it on).",
        "The Journal and the Lore book are one window. Books are one row per name, grouped by kind, length or A to Z.",
        "The speech bar comes in Small and Large (Settings > Speech bar), and its X now stops the voice too.",
        "A quest opened from the tracker shows the quest giver on the speech bar, not your own character.",
        "The Voice packs tab lists the new SpeakStone Lore pack, an optional extra. Choose which stories play in Settings > Zone lore." } },
    { "6.2.1", "2026-12-07", {
        "Right-click the minimap icon to see the lines you played last. Click one to open it in the Journal, with its words and a Play button for each part." } },
    { "6.2.0", "2026-12-06", {
        "A new Settings window: pages down the side, a search box that finds any setting, and a first page that says how SpeakStone reads in one sentence. Click any underlined text in it to change it.",
        "A setting that needs another one switched on stays in view, greyed, with a button that turns the other one on.",
        "The Guide is now the Journal: quests, greetings, books and the Lore book's places in one window, with \"Play as one story\" for a zone's quests.",
        "Right-click the minimap icon for Pause, Replay, Stop, Skip, two quick switches and Report. Shift-click replays the last line; middle-click pauses.",
        "The first-time setup is one page. New commands: /ss pause, /ss replay, /ss stop, /ss find <words>, /ss help.",
        "The speech bar's name and title sit on the button row, leaving more room for the words." } },
    { "6.1.0", "2026-11-22", {
        "Slimmer, cleaner settings window: clickable voice-pack and capture badges in the top bar, four focused tabs, scrollable panels that never overflow, and room reserved for the controller bar.",
        "Compact four-line scrolling speech bar with auto-scroll is now the default.",
        "TV / Sofa and controller settings from the tutorial are now right inside /ss under TV & More, plus a 3-way bar layout picker (Compact, Full passage, TV / Sofa).",
        "Streamlined 4-step setup tutorial (5 steps when a controller is active)." } },
    { "5.0.2", "2026-11-07", {
        "The speech bar shows who is speaking: a picture in a ring in your theme's colour, or a moving 3D head that talks with the voice (choose in the tutorial or /ss, Display).",
        "Report a line where you hear it: a faint warning sign on Dialogue UI's window and on the speech bar. Reports go out with your captured text.",
        "Dialogue UI's play button and R key play SpeakStone's voice, and its own text-to-speech no longer talks over a voiced line.",
        "Reading along keeps better time with lines the narrator reads, and the text not being read is dimmed.",
        "SpeakStone can match Dialogue UI's Brown or Dark theme; the speech bar's buttons follow your theme and stay faint; the subtitles have a close X.",
        "Play buttons show whether autoplay is on (right-click to switch it), and the greeting window has a Play button.",
        "The tutorial has pages for the speaker and for reporting a line, and reminds you to export what you capture." } },
    { "4.0.1", "2026-10-20", {
        "Narration finishes after you close the quest or gossip window when \"Stop narration when the window closes\" is off. It plays at your Master volume, since the game cuts the Dialog volume channel when a window closes.",
        "The Guide names the character you hear giving each quest instead of a different one (Thrall's quests now show Princess Moira Bronzebeard and Greatmother Geyah where they speak).",
        "Eternus shows as a female dragon.",
        "Voice packs: better pronunciation of Primalists, Nozdormu, Murozond, Khadgar, Kel'Thuzad and Runecarver; Jesper has a child's voice; new takes for Archmage Khadgar and Chromie." } },
    { "4.0.0", "2026-10-19", {
        "A complete interface rebuild: three themes (Parchment, Stone, Midnight), a new settings window and a guided tutorial.",
        "The SpeakStone Guide: browse every voiced quest, greeting and book by expansion, zone, NPC or title, read the text and read along as it plays.",
        "A Voice packs tab shows which packs you have and which are missing.",
        "Subtitles and a text box when you walk away, with the word being read lit.",
        "Optional: quest text follows the voice inside Dialogue UI's own window.",
        "Choose subtitle colours, a reading font and text size, helpful for dyslexia and low vision.",
        "WoW Forever has the same new interface, with its own quest texts and packs." } },
    { "3.2.6", "2026-10-18", {
        "NPC greetings play even when the game's text differs slightly from ours (dashes, quote marks, capitals).",
        "Greetings for about 250 more lines are recognised, among them all nine of Orweyna's.",
        "This What's new window." } },
    { "3.2.5", "2026-10-18", {
        "Settings window with tabs: Playback, Sound, Speech frame and Interface.",
        "New options: skip quests you've already heard, stay quiet in combat or in instances, and lower music and ambience while speaking.",
        "A muted-speaker icon beside Read Quest shows when a quest has no voice yet.",
        "Audio Library: Favourites and Recent tabs." } },
    { "3.2.4", "2026-10-14", { "Updated for World of Warcraft 12.1.5." } },
    { "3.2.3", "2026-10-14", {
        "New greetings sent in through the website, among them Lilian Voss and Timothy Cunningham." } },
    { "3.2.2", "2026-10-14", {
        "About 2,300 retail quest lines re-recorded; over 1,200 now spoken by their quest giver instead of the narrator.",
        "Every child, boy or girl, has the same child voice in both games.",
        "WoW Forever: 89 new quest lines." } },
    { "3.2.1", "2026-10-13", {
        "New lines sent in by players for both games, and four re-recorded books.",
        "Titles for 755 more quests and names for 81 more characters in the Audio Library." } },
    { "3.2.0", "2026-10-12", {
        "Place names said properly: the Deadmines, Darkshire, the Burning Steppes, Auchindoun and more.",
        "Greetings that called every player by one class now say \"hero\" or \"traveller\".",
        "About 1,600 lines re-recorded in the same voices." } },
    { "3.1.6", "2026-10-11", {
        "Quest queue: a greeting no longer holds up a quest, and queued lines keep the character's portrait." } },
    { "3.1.5", "2026-10-10", {
        "The Misc voice pack is retired: its lines belong to WoW Forever, where they are already voiced.",
        "Every line plays at the same volume as the game's own voices." } },
    { "3.1.4", "2026-10-09", {
        "WoW Forever: quest titles and character names use Forever's own names, without \"[DEPRECATED]\" tags." } },
    { "3.1.3", "2026-10-08", {
        "Books and quest lines keep reading when you talk to an NPC who has nothing to say.",
        "Greetings with quotation marks find their audio." } },
    { "3.1.2", "2026-10-07", {
        "A book's text stays on the speech bar after you walk away." } },
    { "3.1.1", "2026-10-06", {
        "Tidier settings window, quest queue fixes and a new Subtitles profile.",
        "Far fewer quests show as \"Unknown quest\" in the Audio Library." } },
    { "3.1.0", "2026-10-05", {
        "Speech bar: the text scrolls along with the voice, can grow to show the whole passage, and has an Extra large size.",
        "Quest queue: a second quest waits its turn instead of cutting the first one off." } },
    { "3.0.1", "2026-10-04", {
        "Captured text never includes your character's name.",
        "Gossip reply pages no longer replay the greeting." } },
    { "3.0.0", "2026-10-04", {
        "The big voice update: over 103,000 voiced lines, more than 55,000 of them re-voiced.",
        "Voices checked for every NPC's race and sex; new voices for Earthen, Vulpera, Tuskarr, Centaur and more." } },
}

local whatsNewFrame
function addon.ShowWhatsNew()
    if whatsNewFrame then
        whatsNewFrame:SetShown(not whatsNewFrame:IsShown())
        return
    end
    local f = addon.UIK.Window("SpeakStoneWhatsNewFrame", 500, 460, "What's new in SpeakStone")
    tinsert(UISpecialFrames, "SpeakStoneWhatsNewFrame")

    local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -42)
    scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -32, 12)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(440, 10)
    scroll:SetScrollChild(content)

    local lines = {}
    for _, entry in ipairs(WHATS_NEW) do
        lines[#lines + 1] = addon.MenuTheme().titleCode .. entry[1] .. "|r  " .. addon.MenuTheme().dimCode .. entry[2] .. "|r"
        if entry[4] then lines[#lines + 1] = entry[4] end
        for _, item in ipairs(entry[3]) do
            if not (addon.IS_FOREVER and item:find("[Dd]elve")) then lines[#lines + 1] = "  - " .. item end
        end
        lines[#lines + 1] = " "
    end
    lines[#lines + 1] = addon.MenuTheme().dimCode .. "WoW Forever quest data: Data from ForeverDB.net (https://foreverdb.net).|r"
    lines[#lines + 1] = addon.MenuTheme().dimCode .. "Unofficial; not affiliated with Blizzard Entertainment.|r"
    local text = content:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    text:SetPoint("TOPLEFT", 4, -4)
    text:SetWidth(430)
    text:SetJustifyH("LEFT")
    text:SetSpacing(3)
    text:SetText(table.concat(lines, "\n"))
    content:SetHeight(text:GetStringHeight() + 12)

    whatsNewFrame = f
    f:Show()
end

-- --------------------------------------------------------------------------
-- Settings window: pages down the left with a search box above them, the page on the right.
-- Home says how SpeakStone behaves in one sentence (QuickSettings.lua); each other page holds one kind of setting.
-- A setting that only matters while another switch is on stays in view, greyed, with a button that turns that
-- switch on (one button for a run of them). Settings that belong to one way of showing lines (the speech bar or subtitles) are put away while
-- another is chosen; a search that finds one shows them anyway.
-- --------------------------------------------------------------------------

local FRAME_WIDTH = 800
local FRAME_HEIGHT = 600
local SIDEBAR_WIDTH = 178
local CONTENT_LEFT = 12 + SIDEBAR_WIDTH + 16
local CONTENT_WIDTH = FRAME_WIDTH - CONTENT_LEFT - 30 -- room for the scroll bar on the right
local LABEL_X = 150                                   -- where a row's buttons start after its label

-- group: a small heading above the page in the sidebar, for it and those after it.
local PAGES = {
    { key = "home",     title = "Home",            blurb = "How SpeakStone behaves, in one sentence, and how it is set up now." },
    { key = "reading",  title = "Reading",         blurb = "What is read aloud, and when: on its own, in fights, one quest after another.",
      group = "What you hear" },
    { key = "sound",    title = "Sound",           blurb = "Voice volume, Blizzard's own voices, and music while SpeakStone reads." },
    { key = "lore",     title = "Zone lore",       blurb = "Stories of the places, dungeons and bosses you find (needs the Lore pack)." },
    { key = "screen",   title = "Speech bar",      blurb = "The words on screen when you walk away: a bar, floating, subtitles or nothing.",
      group = "What you see" },
    { key = "barlook",  title = "Speech bar looks", blurb = "Every look, on the real bar. Point at one to see it, click it to have it." },
    { key = "text",     title = "Text & highlight", blurb = "The reading font, the word being read, and the game's own windows." },
    { key = "look",     title = "Menu theme",      blurb = "How SpeakStone's own windows look: these settings, the Journal and the setup." },
    { key = "pad",      title = "Controller & TV", blurb = "Playing from the sofa with a controller.", group = "Everything else" },
    { key = "packs",    title = "Voice packs",     blurb = "Which voice packs are installed, and where to get the rest." },
    { key = "help",     title = "Help & report",   blurb = "Report a line, send in text that has no voice yet, and find help." },
    { key = "advanced", title = "Advanced",        blurb = "The buttons SpeakStone adds to the game, the guide grid, and starting over." },
}
addon.SETTINGS_PAGES = PAGES

local function PageIndex(key)
    for i, page in ipairs(PAGES) do
        if page.key == key then return i end
    end
end

-- Both on: a quest the add-on accepts closes its own window, and that line keeps playing (the player did not walk away),
-- which reads as "Stop reading when the window closes" not working (player report d4c409c6, 2026-12-18; owner asked
-- for a heads-up). Said once per session, when either is turned on while the other is.
function addon.WarnAcceptAndStop()
    local db = SpeakStone_MainDB
    if addon.warnedAcceptAndStop or not (db and db.autoAcceptQuests and db.stopDialogueOnClose) then
        return
    end
    addon.warnedAcceptAndStop = true
    print("|cff33ff99SpeakStone:|r \"Accept quests for me\" and \"Stop reading when the window closes\" are both on. "
        .. "A quest accepted for you closes its window by itself, so its line keeps playing. "
        .. "Turn off accepting if you want closing the window to stop that line too.")
end

local function NotifySetting(key)
    -- Switched on after loading with it off: SpeakStone's card and page in Spoken are made now.
    if key == "playThroughSpoken" and addon.SpokenBridge and addon.SpokenBridge.Register then pcall(addon.SpokenBridge.Register) end
    if addon.SpeechSettingChanged then addon.SpeechSettingChanged(key) end
end

-- Search: every row's words, lower case, against the words typed. Each word typed must appear (in any order).
function addon.SettingsSearchMatches(entries, text)
    local words = {}
    for w in string.lower(text or ""):gmatch("%S+") do words[#words + 1] = w end
    local out = {}
    if #words == 0 then return out end
    local seen = {}
    for _, entry in ipairs(entries) do
        local ok = true
        for _, w in ipairs(words) do
            if not entry.words:find(w, 1, true) then ok = false break end
        end
        local id = entry.label .. "\0" .. tostring(entry.page)
        if ok and not seen[id] then
            seen[id] = true
            out[#out + 1] = entry
        end
    end
    -- Labels that start with the first word typed come first.
    table.sort(out, function(a, b)
        local sa = string.lower(a.label):find(words[1], 1, true) == 1
        local sb = string.lower(b.label):find(words[1], 1, true) == 1
        if sa ~= sb then return sa end
        if a.page ~= b.page then return a.page < b.page end
        return a.order < b.order
    end)
    return out
end

-- --------------------------------------------------------------------------
-- The pages, one function each. CreateWindow sets which page is being built, then calls the page's function
-- with `kit`: the window, its row builders (made inside CreateWindow because they share its search index,
-- scroll area and refresh lists) and two calls about rows a page has put away.
-- --------------------------------------------------------------------------

-- Home page.
local function BuildHomePage(kit)
    local frame, UIK, Modes, refreshers, NewPage = kit.frame, kit.UIK, kit.Modes, kit.refreshers, kit.NewPage
    local MakePageTitle, MakeHeader, MakeNote = kit.MakePageTitle, kit.MakeHeader, kit.MakeNote
    local MakeButtonRow, MakeCard, Index, FinishPage = kit.MakeButtonRow, kit.MakeCard, kit.Index, kit.FinishPage
    local RelayoutActive, GoToPage = kit.RelayoutActive, kit.GoToPage

    local p = NewPage()
    local rTitle = MakePageTitle(p)
    local hSentence = MakeHeader(p, "Your SpeakStone, in one sentence")

    local rSentence = CreateFrame("Frame", nil, p)
    rSentence:SetSize(CONTENT_WIDTH, 60)
    rSentence.height = 60
    local sentence = addon.Sentence and addon.Sentence(rSentence, CONTENT_WIDTH - 8)
    if sentence then
        sentence:SetPoint("TOPLEFT", rSentence, "TOPLEFT", 2, -4)
        sentence.onChange = function()
            addon.RefreshSettingChecks()
            RelayoutActive()
        end
        function rSentence:Fit() self.height = (sentence.height or 50) + 12 end
        refreshers[#refreshers + 1] = function() sentence:Refresh() end
    end

    local rSample = MakeButtonRow(p, {
        { label = "Hear a sample line", w = 150, selected = true, keywords = "test voice listen",
          tooltip = "Plays a line from one of your voice packs.",
          onClick = function()
              if not (addon.PlaySampleLine and addon.PlaySampleLine()) then
                  print("|cff33ff99SpeakStone:|r no voice pack is installed yet, so there is nothing to play. See Voice packs.")
              end
          end },
        { label = "Run the setup again", w = 160, onClick = function()
              if addon.ShowTutorial then addon.ShowTutorial(1) end
          end, tooltip = "The first-time setup, step by step: what is read, the speech bar, the theme. It starts from what you have now. Also /ss welcome.",
          keywords = "tutorial welcome first-time wizard" },
    }, "Click underlined text to change it.")

    -- "Start from": a preset rewrites the sentence.
    local rPresets = CreateFrame("Frame", nil, p)
    rPresets:SetSize(CONTENT_WIDTH, 28)
    local startLbl = rPresets:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    startLbl:SetPoint("LEFT", rPresets, "LEFT", 2, 0)
    startLbl:SetText("Start from:")
    local chips, x = {}, 90
    for _, preset in ipairs(addon.QUICK_PRESETS or {}) do
        local w = math.max(56, #preset.label * 7 + 20)
        local chip = UIK.Button(rPresets, preset.label, w, 22, function()
            addon.ApplyQuickPreset(preset.key)
            addon.RefreshSettingChecks()
            RelayoutActive()
        end)
        chip:SetPoint("LEFT", rPresets, "LEFT", x, 0)
        chip.presetKey = preset.key
        AttachTooltip(chip, preset.label, preset.tip)
        chips[#chips + 1] = chip
        x = x + w + 6
    end
    refreshers[#refreshers + 1] = function()
        for _, chip in ipairs(chips) do chip:SetSelected(SpeakStone_MainDB.profile == chip.presetKey) end
    end
    Index(rPresets, "Start from a preset", "profile full story blizzard manual tv sofa quick")
    rPresets.height = 30

    local hCover = MakeHeader(p, "As it is set up now")
    local rTiles = CreateFrame("Frame", nil, p)
    local tileW = math.floor((CONTENT_WIDTH - 3 * 10) / 4)
    local TILE_H = 86
    rTiles:SetSize(CONTENT_WIDTH, TILE_H * 2 + 8)
    rTiles.height = TILE_H * 2 + 14
    local function Said(key)
        if not SpeakStone_MainDB.autoPlayEnabled then return "Read when you press Play" end
        return SpeakStone_MainDB[key] and "Read as the window opens" or "Not read on their own"
    end
    local TILES = {
        { title = "Quests", page = "reading", status = function()
            return Said("autoPlayQuests") .. "\n" .. (SpeakStone_MainDB.queueQuestSpeech and "Queued one after another" or "A new quest cuts in")
        end },
        { title = "Greetings", page = "reading", status = function()
            local service = ({ read = "Vendors: greeting, then shop", silent = "Vendors open at once", off = "Vendors: the usual chat" })[Modes.Service()]
            return Said("autoPlayGossip") .. "\n" .. service
        end },
        { title = "Books & letters", page = "reading", status = function()
            return Said("autoPlayItemText") .. "\nPage by page"
        end },
        { title = "Zone lore", page = "lore", status = function()
            return (SpeakStone_MainDB.zoneLoreBanner and "Banner as you arrive" or "No banner")
                .. "\n" .. (SpeakStone_MainDB.loreNarrateZones
                    and (SpeakStone_MainDB.loreRepeat and "Stories on every visit" or "Stories read aloud")
                    or "Stories not read")
        end },
        { title = "Speech bar", page = "screen", status = function()
            local mode = Modes.WalkAway()
            if mode == "subtitles" then return "Subtitles instead" end
            if mode == "none" then return "Nothing on screen" end
            return "Look: " .. addon.SpeechLookName() .. "\nSize: "
                .. string.format("%d%%", math.floor(addon.SpeechFrameScale() * 100 + 0.5))
        end },
        { title = "Text & highlight", page = "text", status = function()
            local font = addon.FontEntry and addon.FontEntry(SpeakStone_MainDB.readingFont)
            return (font and font.label or "The game's font")
                .. (SpeakStone_MainDB.subtitleHighlight and "\nWords light up as read" or "\nWords not lit")
        end },
        { title = "Menu theme", page = "look", status = function() return addon.MenuTheme().label end },
        { title = "Sound", page = "sound", status = function()
            return (SpeakStone_MainDB.muteGossip and "Blizzard's voices muted" or "Blizzard's voices first")
                .. (SpeakStone_MainDB.duckOtherSounds and "\nMusic lowered" or "")
        end },
    }
    local tiles = {}
    for i, spec in ipairs(TILES) do
        local tile = MakeCard(rTiles, tileW, TILE_H, GoToPage(spec.page))
        tile:SetPoint("TOPLEFT", rTiles, "TOPLEFT", (i - 1) % 4 * (tileW + 10), -math.floor((i - 1) / 4) * (TILE_H + 8))
        tile.title:SetText(spec.title)
        tile.link = tile:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
        tile.link:SetPoint("BOTTOMLEFT", tile, "BOTTOMLEFT", 10, 7)
        tile.link:SetText("Change >")
        tile.spec = spec
        tiles[i] = tile
    end
    refreshers[#refreshers + 1] = function()
        for _, tile in ipairs(tiles) do tile.text:SetText(tile.spec.status()) end
    end

    local rPacksLine = MakeNote(p, "", "GameFontHighlight")
    rPacksLine.text:SetWidth(CONTENT_WIDTH - 120)
    local packsBtn = UIK.Button(rPacksLine, "Voice packs", 100, 22, GoToPage("packs"))
    packsBtn:SetPoint("TOPRIGHT", rPacksLine, "TOPRIGHT", -2, 0)
    frame.homePacksLine = rPacksLine
    function rPacksLine:Fit()
        self.height = math.max(28, math.ceil(self.text:GetStringHeight() or 14) + 12)
    end

    FinishPage({
        rTitle, hSentence, rSentence, rSample, rPresets, 12,
        hCover, rTiles, rPacksLine,
    })
end

-- Reading page.
local function BuildReadingPage(kit)
    local Modes = kit.Modes
    local NewPage, MakePageTitle, MakeHeader, FinishPage = kit.NewPage, kit.MakePageTitle, kit.MakeHeader, kit.FinishPage
    local MakeCheckPair, MakeNeedsRow, MakeSegmentRow = kit.MakeCheckPair, kit.MakeNeedsRow, kit.MakeSegmentRow
    local RelayoutActive, NEEDS_AUTO = kit.RelayoutActive, kit.NEEDS_AUTO

    local p = NewPage()
    local rTitle = MakePageTitle(p)
    local hAuto = MakeHeader(p, "Read on its own")
    local rAuto = MakeCheckPair(p, {
        option = "autoPlayEnabled",
        label = "Read automatically when a window opens",
        tooltip = "Start reading as soon as quest, greeting or book text appears. Off: only Read Quest, a Play button or F6 starts a line.",
        onChange = RelayoutActive,
        keywords = "autoplay auto play manual",
    }, nil)
    local rKQ = MakeNeedsRow(p, { option = "autoPlayQuests", label = "Quests", indent = true, needs = NEEDS_AUTO,
        tooltip = "Quest descriptions, progress and completion text." })
    local rKG = MakeNeedsRow(p, { option = "autoPlayGossip", label = "NPC greetings", indent = true, needs = NEEDS_AUTO, follows = true,
        tooltip = "What an NPC says when you first talk to them.", keywords = "gossip" })
    local rKB = MakeNeedsRow(p, { option = "autoPlayItemText", label = "Books, letters and plaques", indent = true, needs = NEEDS_AUTO, follows = true,
        tooltip = "Tomes, scrolls, letters and dungeon plaques.", keywords = "item text pages" })
    local rKM = MakeNeedsRow(p, { option = "autoPlayInQuestMap", label = "From the quest log on the map", indent = true, needs = NEEDS_AUTO, follows = true,
        tooltip = "Read a quest when you pick it in the world map's quest list." })
    local rKS = MakeNeedsRow(p, { option = "skipHeardQuests", label = "Skip quests I have already heard", indent = true, needs = NEEDS_AUTO, follows = true,
        tooltip = "Lines you have heard once are not read again on their own.", onChange = RelayoutActive })
    local rForget = kit.MakeButtonRow(p, {
        { label = "Forget the quests I have heard", w = 220, keywords = "reset heard skip",
          tooltip = "They are read on their own again. Also /ss forget.",
          onClick = function()
              if SpeakStone_MainDB.heardQuests then wipe(SpeakStone_MainDB.heardQuests) end
              print("SpeakStone: forgot which quests you have heard. They will be read on their own again.")
          end },
    })

    local rService = MakeSegmentRow(p, "Vendors & trainers", {
        { value = "read",   label = "Greet, then open", w = 128, tooltip = "An NPC with no quests and only a shop, trainer, bank or flight master: its greeting is read and the window opens at once. Hold Shift to see the chat." },
        { value = "silent", label = "Open at once",     w = 104, tooltip = "The same, without reading the greeting." },
        { value = "off",    label = "Usual chat",       w = 90,  tooltip = "Show the chat window as usual." },
    }, Modes.Service, Modes.SetService, nil, nil, "shop merchant flight master bank service gossip skip greetings")

    local hFight = MakeHeader(p, "Fights and dungeons")
    local rCombat = MakeSegmentRow(p, "A line in combat", {
        { value = "play", label = "Keep reading",        w = 104, tooltip = "Lines start as usual during combat." },
        { value = "wait", label = "Wait for the end",    w = 124, tooltip = "A quest line is held until the fight is over, then read." },
        { value = "skip", label = "Stay quiet",          w = 92,  tooltip = "Nothing starts by itself in combat; Read Quest and Play still work." },
    }, Modes.Combat, Modes.SetCombat, nil, nil, "fight combat timing")
    local rInst = MakeCheckPair(p, { option = "pauseAutoPlayInInstances", label = "Quiet in dungeons, raids and battlegrounds",
        tooltip = "Nothing is read on its own inside an instance. Play still works.", keywords = "instance bg" }, nil)

    local hQuests = MakeHeader(p, "One line after another")
    local rQ1 = MakeCheckPair(p,
        { option = "queueQuestSpeech", label = "Queue quests instead of cutting in",
          tooltip = "Talking to another quest giver while a line plays puts it in a queue (1/2 and Next on the speech bar)." },
        { option = "autoAcceptQuests", label = "Accept quests for me (Shift skips)",
          tooltip = "Quests are accepted as they open and you hear them on the speech bar.", keywords = "auto accept",
          onChange = function(on) if on then addon.WarnAcceptAndStop() end end })
    local rQ2 = MakeCheckPair(p,
        { option = "stopDialogueOnClose", label = "Stop reading when the window closes",
          tooltip = "Closing the quest or greeting window, or walking away, stops the line.\n\n"
              .. "With \"Accept quests for me\" on, a new quest's window closes by itself as it is accepted: "
              .. "that line keeps playing, since you did not walk away.",
          onChange = function(on) if on then addon.WarnAcceptAndStop() end end },
        { option = "queueGossipReplies", label = "Queue chat replies instead of cutting in",
          tooltip = "Picking an option before an NPC has finished: the reply waits its turn (1/2 and Next on the speech bar). "
              .. "Only within the same chat; talking to someone else still cuts in.",
          keywords = "gossip greeting lorewalking option" })

    FinishPage({
        rTitle, hAuto, rAuto, rKQ, rKG, rKB, rKM, rKS,
        { frame = rForget, when = function() return SpeakStone_MainDB.skipHeardQuests end, reveal = true },
        4, rService,
        12, hFight, rCombat, rInst,
        12, hQuests, rQ1, rQ2,
    })
end

-- Speech bar page (key "screen", its name until 2026-12-29).
local function BuildScreenPage(kit)
    local UIK, Modes, refreshers, NewPage = kit.UIK, kit.Modes, kit.refreshers, kit.NewPage
    local MakePageTitle, MakeHeader, MakeNote = kit.MakePageTitle, kit.MakeHeader, kit.MakeNote
    local MakeCheckPair, MakeSegmentRow, MakeSliderRow = kit.MakeCheckPair, kit.MakeSegmentRow, kit.MakeSliderRow
    local MakeButtonRow, MakeCard, Index, FinishPage = kit.MakeButtonRow, kit.MakeCard, kit.Index, kit.FinishPage
    local RelayoutActive, ClearReveal = kit.RelayoutActive, kit.ClearReveal

    local p = NewPage()
    local rTitle = MakePageTitle(p)
    local hStyle = MakeHeader(p, "How should lines appear when you walk away?", SPEECH_FRAME_INFO)

    local rCards = CreateFrame("Frame", nil, p)
    -- Four across (Floating added 2026-12-19, asked for on CurseForge): a little taller for the narrower cards.
    local cardW = math.floor((CONTENT_WIDTH - 3 * 10) / 4)
    local cardH = 72
    rCards:SetSize(CONTENT_WIDTH, cardH)
    rCards.height = cardH + 6
    local STYLES = {
        { key = "bar", title = "Speech bar", text = "The speaker, the quest and the words, in a panel." },
        { key = "floating", title = "Floating", text = "Just the name and words over the world. No panel." },
        { key = "subtitles", title = "Subtitles", text = "Only the words, centred like a film's." },
        { key = "none", title = "Sound alone", text = "You hear it; nothing is drawn." },
    }
    local cards = {}
    for i, style in ipairs(STYLES) do
        local card = MakeCard(rCards, cardW, cardH, function()
            Modes.SetWalkAway(style.key)
            ClearReveal()
            addon.RefreshSettingChecks()
            RelayoutActive()
        end)
        card:SetPoint("TOPLEFT", rCards, "TOPLEFT", (i - 1) * (cardW + 10), 0)
        card.title:SetText(style.title)
        card.text:SetText(style.text)
        card.styleKey = style.key
        cards[i] = card
    end
    refreshers[#refreshers + 1] = function()
        local cur = Modes.WalkAway()
        for _, card in ipairs(cards) do card:SetSelected(card.styleKey == cur) end
    end
    Index(rCards, "Show on screen: speech bar, floating, subtitles or sound alone",
        "audio only walk away display floating transparent see-through hud")

    local rPreview = MakeButtonRow(p, {
        { label = "Preview", w = 90, tooltip = "Shows a sample of the chosen style in the game.",
          onClick = function()
              local mode = Modes.WalkAway()
              if mode == "subtitles" then
                  if addon.PreviewSubtitles then addon.PreviewSubtitles() end
              elseif mode == "bar" or mode == "floating" then
                  if addon.SpeechFramePreview then addon.SpeechFramePreview() end
              else
                  print("|cff33ff99SpeakStone:|r Sound alone is chosen, so nothing is drawn.")
              end
          end },
    }, "Settings for another style are put away until you pick it.")

    local isBar = function() return Modes.WalkAway() == "bar" end
    local isSub = function() return Modes.WalkAway() == "subtitles" end
    local isNone = function() return Modes.WalkAway() == "none" end
    local isFloat = function() return Modes.WalkAway() == "floating" end
    local isCrawl = function() return isSub() and addon.SubtitlesCrawl() end
    local isSubBar = function() return isSub() and not addon.SubtitlesCrawl() end
    local isBarOrFloat = function() return isBar() or isFloat() end
    -- What only the two plain bars have: the drawn looks bring their own shape and picture.
    local isPlain = function() return isBar() and not addon.SpeechLooks[SpeakStone_MainDB.speechBar] end
    local hasColours = function() return isPlain() or isFloat() or isSubBar() end
    local isLarge = function() return isPlain() and SpeakStone_MainDB.speechBar == "large" end

    -- Floating (the speech bar drawn see-through): how dark the soft shade behind the words is.
    local hFloat = MakeHeader(p, "Floating")
    local rFloatShade = MakeSliderRow(p, {
        option = "speechFloatShade", title = "Shade behind the words", min = 0, max = 1, step = 0.05, default = 0.4,
        low = "Clear", high = "Dark",
        describe = function(v)
            v = math.floor(v * 100 + 0.5)
            return v == 0 and "Clear: the words alone, over the world" or (v .. "% shade")
        end,
        tooltip = "A soft dark glow behind the floating words, so they stay readable over snow, sunlight and spell effects. All the way left for none.",
        keywords = "floating transparent see-through shade background opacity",
    })

    -- Speech bar
    local hBar = MakeHeader(p, "Speech bar")
    local rLayout = MakeSegmentRow(p, "Text shown", {
        { value = "compact", label = "Compact", w = 90, tooltip = "A few lines that scroll with the voice (Lines at a time, below), so the bar stays out of the way." },
        { value = "full",    label = "Whole passage",     w = 112, tooltip = "Grows taller to show the whole passage at once." },
        { value = "tv",      label = "TV / Sofa",         w = 92,  tooltip = "A larger bar and big gliding text for reading from across the room." },
    }, Modes.BarLayout, Modes.SetBarLayout, nil, nil, "size layout compact full")
    local lineChoices = {}
    for n = 1, 6 do
        lineChoices[n] = { value = n, label = tostring(n), w = 34, tooltip = n == 1 and "One line at a time, rolling with the voice."
            or n .. " lines at a time, rolling with the voice." }
    end
    local rLines = MakeSegmentRow(p, "Lines at a time", lineChoices,
        function() return addon.SpeechFrameLines() end,
        function(v)
            SpeakStone_MainDB.speechLines = v
            NotifySetting("speechLines")
            addon.SpeechFrameGlimpse()
        end, "How many lines of text the bar shows. Fewer makes it shorter, down to the height of the speaker's picture. A story card set to Everything, and the large bar set to Whole passage, still show everything.",
        nil, "bar rows height smaller taller text one two three four five six")
    local rPortrait = MakeSegmentRow(p, "Speaker portrait", {
        { value = false, label = "Picture in a ring", w = 130, tooltip = "A still picture in a ring of your theme's colour." },
        { value = true,  label = "Moving 3D head",    w = 122, tooltip = "The NPC's own model, talking along with the voice." },
    }, function() return SpeakStone_MainDB.speechPortrait3D == true end,
       function(v)
           SpeakStone_MainDB.speechPortrait3D = v
           if addon.SpeechFrameRefreshPortrait then addon.SpeechFrameRefreshPortrait() end
       end, nil, nil, "face model 2d 3d")
    local hButtons = MakeHeader(p, "Its buttons")
    local rBarButtons = MakeSegmentRow(p, "Show them", {
        { value = "hover",  label = "On hover or click", w = 132, tooltip = "Pause, stop, replay, report and the rest stay out of sight until you point at the bar or click it. They stand beside it." },
        { value = "always", label = "Always",            w = 80,  tooltip = "The buttons always stand beside the bar." },
    }, function() return SpeakStone_MainDB.speechButtons == "always" and "always" or "hover" end,
       function(v)
           SpeakStone_MainDB.speechButtons = v
           NotifySetting("speechButtons")
       end, nil, nil, "buttons pause play stop replay report hide show controls immersion mouse")
    local rButtonAlpha = MakeSliderRow(p, {
        option = "speechButtonAlpha", title = "Button transparency", min = 0.1, max = 1, step = 0.05, default = 0.25,
        low = "See-through", high = "Solid",
        describe = function(v)
            v = math.floor(v * 100 + 0.5)
            return "Buttons: " .. (v >= 100 and "solid" or (v .. "% solid"))
        end,
        tooltip = "How see-through the buttons beside the speech bar are. The one you point at is always solid.",
        keywords = "transparent opacity fade buttons see-through alpha",
    })
    local hWhen = MakeHeader(p, "When it shows")
    local rBarCombat = MakeSegmentRow(p, "In combat", {
        { value = "show", label = "Show", w = 70, tooltip = "The speech bar stays as it is during combat." },
        { value = "fade", label = "Fade", w = 70, tooltip = "The speech bar fades back during combat." },
        { value = "hide", label = "Hide", w = 70, tooltip = "The speech bar hides in combat; the voice keeps playing." },
    }, function()
        local m = SpeakStone_MainDB.speechCombat
        return (m == "fade" or m == "hide") and m or "show"
    end, function(v)
        SpeakStone_MainDB.speechCombat = v
        NotifySetting("speechCombat")
    end, nil, nil, "bar fight hide fade")
    local rBarShows = MakeCheckPair(p,
        { option = "speechWhileOpen", label = "Also while the quest window is open",
          tooltip = "The bar normally waits until the quest window or quest log closes, as that window already shows the words. "
            .. "Tick this to have it up from the first word.", keywords = "autoplay not showing missing" },
        { option = "speechHideOnTaxi", label = "Step aside on flight paths", tooltip = "The bar hides while you fly; the voice keeps playing.", keywords = "taxi hide" })
    local rBarScroll = MakeCheckPair(p,
        { option = "speechAutoScroll", label = "Scroll with the voice", tooltip = "The text rolls along so the line being read stays in view. Off: the mouse wheel moves it." }, nil)
    local hPlace = MakeHeader(p, "Its place")
    local rBarLock = MakeCheckPair(p,
        { option = "speechFrameLocked", label = "Lock the bar in place", tooltip = "The bar can't be dragged by accident.", keywords = "move drag" }, nil)
    local rBarPlace = MakeButtonRow(p, {
        { label = "Put it back", w = 110, keywords = "reset position move default lost",
          tooltip = "Back to its own place, at the top of the screen.",
          onClick = function() addon.SpeechFrameResetPosition(); addon.SpeechFrameGlimpse() end },
    }, "Drag the bar to move it. The guide grid is on the Advanced page.")
    -- Small / Large (owner 2026-12-08; it was the trial switch until then; Keystone is the default since 2026-12-29).
    local function PickBar(v)
        SpeakStone_MainDB.speechBar = v
        NotifySetting("speechBar")
    end
    -- The look: one drop-down with a live picture of each (SpeechPicker.lua).
    local rBarLook = CreateFrame("Frame", nil, p)
    rBarLook:SetSize(CONTENT_WIDTH, 32)
    rBarLook.height = 36
    local lookLabel = rBarLook:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    lookLabel:SetPoint("LEFT", rBarLook, "LEFT", 2, 0)
    lookLabel:SetText("Look")
    local lookDrop = UIK.LookPicker(rBarLook, 230, kit.frame, CONTENT_LEFT - 6, function(v)
        PickBar(v)
        addon.RefreshSettingChecks()
        RelayoutActive()
    end)
    lookDrop:SetPoint("LEFT", rBarLook, "LEFT", LABEL_X, 0)
    local lookNote = rBarLook:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    lookNote:SetPoint("LEFT", lookDrop, "RIGHT", 10, 0)
    lookNote:SetText("Point at a look to see it.")
    refreshers[#refreshers + 1] = lookDrop.Refresh
    do
        local words = { "speech bar look style small large parchment scroll warcraft art sample gossip directions lore boss delve" }
        for _, key in ipairs(addon.SpeechLookOrder) do words[#words + 1] = addon.SpeechLooks[key].label end
        Index(rBarLook, "Look of the speech bar", table.concat(words, " "))
    end
    local rTeletext = MakeSegmentRow(p, "The text comes", addon.TeletextLoads,
        function() return addon.TeletextWithVoice() and "voice" or "page" end,
        function(v)
            SpeakStone_MainDB.speechTeletextLoad = v
            NotifySetting("speechTeletextLoad")
            addon.SpeechFrameGlimpse(true, nil, 6)
        end, "How the Teletext look brings in its words.", nil, "teletext load line row page animation television")
    -- On every look (owner, 2026-12-29: "all options need a way to make smaller").
    local textSizes = {}
    for _, size in ipairs(addon.SpeechTextSizes) do
        local short = ({ tv = "Larger", xlarge = "Extra large" })[size.key] or size.label
        textSizes[#textSizes + 1] = { value = size.key, label = short, w = ({ small = 54, medium = 66, xlarge = 88 })[size.key] or 62,
            tooltip = size.key == "tv" and "The size used on a TV." or nil }
    end
    local rBarText = MakeSegmentRow(p, "Text size", textSizes, addon.SpeechFrameTextSize, function(v)
        addon.SpeechFrameSetTextSize(v)
        addon.SpeechFrameGlimpse()
    end, "The size of the words on the bar. The font is on the Text & highlight page.", nil, "font bigger smaller words")
    local rBarScale = MakeSliderRow(p, {
        title = "Size of the bar", min = 0.4, max = 1.5, step = 0.05,
        get = function() return addon.SpeechFrameScale() end,
        set = function(v) addon.SpeechFrameSetScale(v) end,
        low = "Smaller", high = "Bigger",
        describe = function(v) return string.format("Size of the bar: %d%%", math.floor(v * 100 + 0.5)) end,
        tooltip = "Makes the whole bar smaller or bigger, whichever look you use. The bar shows itself while you change it.",
        keywords = "scale small smaller big bigger shrink",
    })

    -- Their colours, for what is drawn in them: the drawn looks bring their own.
    local rColours = CreateFrame("Frame", nil, p)
    rColours:SetSize(CONTENT_WIDTH, 32)
    rColours.height = 34
    local coloursLabel = rColours:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    coloursLabel:SetPoint("LEFT", rColours, "LEFT", 2, 0)
    coloursLabel:SetText("Colours")
    UIK.BarThemeDropdown(rColours, 230):SetPoint("LEFT", rColours, "LEFT", LABEL_X, 0)
    Index(rColours, "Colours of the speech bar and subtitles", "theme parchment stone midnight dark light")
    local rFollow = MakeCheckPair(p,
        { option = "followDialogueUITheme", label = "Match Dialogue UI's colours", tooltip = "The speech bar and subtitles follow Dialogue UI's Brown or Dark theme. The menu keeps its own.",
          onChange = function() if addon.ThemeFollowChanged then addon.ThemeFollowChanged() end end, keywords = "theme" }, nil)

    -- How it comes and goes (Effects.lua; owner, 2026-12-29).
    local isDrawn = function() return not isNone() end
    local function ShowFx()
        if isSub() then
            if addon.PreviewSubtitles then addon.PreviewSubtitles() end
        elseif not isNone() then
            addon.SpeechFrameGlimpse(true)
        end
    end
    local hFx = MakeHeader(p, "Opening and closing")
    local function FxRow(way, option, label, keywords)
        local row = CreateFrame("Frame", nil, p)
        row:SetSize(CONTENT_WIDTH, 32)
        row.height = 34
        local text = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        text:SetPoint("LEFT", row, "LEFT", 2, 0)
        text:SetText(label)
        local drop = UIK.EffectDropdown(row, 230, way, option, true, ShowFx)
        drop:SetPoint("LEFT", row, "LEFT", LABEL_X, 0)
        refreshers[#refreshers + 1] = drop.Refresh
        local words = { keywords }
        for _, item in ipairs(addon.EffectChoices(way, true)) do words[#words + 1] = item.label end
        Index(row, label .. " with", table.concat(words, " ") .. " animation effect")
        return row, drop
    end
    local rOpenFx, openDrop = FxRow("open", "speechOpenFx", "Opens", "appear show")
    local rCloseFx = FxRow("close", "speechCloseFx", "Closes", "disappear hide")
    local showFx = UIK.Button(rOpenFx, "Show me", 90, 22, ShowFx)
    showFx:SetPoint("LEFT", openDrop, "RIGHT", 10, 0)
    AttachTooltip(showFx, "Show me", "Opens and closes it once, as it will look in the game.")
    local rAnimSpeed = MakeSegmentRow(p, "How fast", {
        { value = "max",    label = "Max",    w = 54, tooltip = "The fastest." },
        { value = "fast",   label = "Fast",   w = 54, tooltip = "Quicker than usual." },
        { value = "normal", label = "Normal", w = 64, tooltip = "The usual speed." },
        { value = "slow",   label = "Slow",   w = 54, tooltip = "Gentler and slower." },
        { value = "off",    label = "Off",    w = 48, tooltip = "It appears and goes at once, with no movement." },
    }, Modes.Anim, function(v) Modes.SetAnim(v); ShowFx() end, nil, nil, "animation box fade glide speed none")

    -- Subtitles
    local hSub = MakeHeader(p, "Subtitles")
    local styles = {}
    for i, style in ipairs(addon.SubtitleStyles) do
        styles[i] = { value = style.key, label = style.label, w = 104, tooltip = style.tip }
    end
    local rSubStyle = MakeSegmentRow(p, "Style", styles,
        function() return addon.SubtitlesCrawl() and "crawl" or "bar" end, function(v)
        SpeakStone_MainDB.subtitleStyle = v
        NotifySetting("subtitleStyle")
        RelayoutActive()
        -- A line being read changes to it by itself.
        if not (addon.activeSound and addon.activeSound.isPlaying) then addon.PreviewSubtitles() end
    end, nil, nil, "subtitles space crawl film star yellow scroll perspective")
    local rSubStars = MakeCheckPair(p,
        { option = "subtitleCrawlStars", label = "Starry sky behind the words", indent = true,
          tooltip = "A patch of night sky with soft edges. Off: the words alone, with a dark outline, over the world." }, nil)
    local subRows = {}
    for n = 1, 4 do subRows[n] = { value = n, label = tostring(n), w = 34 } end
    local rSubRows = MakeSegmentRow(p, "Lines at a time", subRows, function() return addon.SubtitleRows() end, function(v)
        SpeakStone_MainDB.subtitleRows = v
        NotifySetting("subtitleRows")
    end, "How many lines of subtitles show at once.", nil, "subtitles rows")
    local rSubChecks1 = MakeCheckPair(p,
        { option = "subtitleTypeOut", label = "Type the words out", tooltip = "Words appear as the voice reaches them." }, nil)
    local rSubChecks2 = MakeCheckPair(p,
        { option = "subtitlesWhileOpen", label = "Also while the quest window is open", tooltip = "Subtitles show over the world even while the quest window is open." },
        { option = "subtitleLocked", label = "Lock subtitles in place", tooltip = "Clicks pass through them to the game.", keywords = "move drag" })
    local rSubPlace = MakeButtonRow(p, {
        { label = "Put them back", w = 120, keywords = "reset position subtitles move default lost",
          tooltip = "Back to their own place and size.", onClick = function() addon.SubtitleResetPosition() end },
    }, "Drag the subtitles to move them. Ctrl and the mouse wheel size them.")
    local rSubPreview = CreateFrame("Frame", nil, p)
    rSubPreview:SetSize(CONTENT_WIDTH, 70)
    local fbox = UIK.FontPreview(rSubPreview, CONTENT_WIDTH - 8, 62)
    fbox:SetPoint("TOPLEFT", 2, 0)
    rSubPreview.height = 74
    local rFontSize = MakeSliderRow(p, {
        option = "subtitleFontSize", default = 18, min = 14, max = 36, step = 2, low = "14", high = "36",
        describe = function(v) return string.format("Subtitle text size: %d", v) end,
        title = "Subtitle text size",
        tooltip = "Size of the subtitle words over the world.",
        keywords = "font big large",
    })
    local function MakeSwatchWrap(title, option, list, default, tip, keywords)
        local wrap = CreateFrame("Frame", nil, p)
        wrap:SetSize(CONTENT_WIDTH, 28)
        local sw = UIK.SwatchRow(wrap, title, option, list, default, tip, LABEL_X)
        sw:SetPoint("TOPLEFT", 2, -2)
        Index(wrap, title, keywords)
        wrap.height = 30
        return wrap
    end
    local rSubBack = MakeSwatchWrap("Subtitle background", "subtitleBack", addon.SubtitleBackColours, "theme", {
        "The theme's own background.",
        "Soft cream, yellow, blue or green with dark text can be easier on the eyes." }, "colour color dyslexia")
    local rSubText = MakeSwatchWrap("Subtitle text", "subtitleText", addon.SubtitleTextColours, "theme", {
        "The theme's own text colour.",
        "Dark text on a light background, or light text on a dark one." }, "colour color")

    -- Sound alone
    local rAudioNote = MakeNote(p, "Sound alone: nothing is drawn when you walk away, so the speech bar and subtitle settings are put away. They come back when you pick another style.")

    FinishPage({
        rTitle, hStyle, rCards, rPreview, 10,
        { frame = hBar,        when = isBar, reveal = true },
        { frame = rBarLook,    when = isBar, reveal = true },
        { frame = rTeletext,   when = function() return isBar() and SpeakStone_MainDB.speechBar == "teletext" end, reveal = true },
        { frame = hFloat,      when = isFloat, reveal = true },
        { frame = hSub,        when = isSub, reveal = true },
        { frame = rColours,    when = hasColours, reveal = true },
        { frame = rFollow,     when = function() return hasColours() and addon.DialogueUIThere() end, reveal = true },
        { frame = rFloatShade, when = isFloat, reveal = true },
        { frame = rBarScale,   when = isBarOrFloat, reveal = true },
        { frame = rBarText,    when = isBarOrFloat, reveal = true },
        { frame = rLayout,     when = isLarge, reveal = true },
        { frame = rLines,      when = isBarOrFloat, reveal = true },
        { frame = rPortrait,   when = isPlain, reveal = true },
        { frame = rBarScroll,  when = isBarOrFloat, reveal = true },
        { frame = rSubStyle,   when = isSub, reveal = true },
        { frame = rSubStars,   when = isCrawl, reveal = true },
        { frame = rSubPreview, when = isSubBar, reveal = true },
        { frame = rFontSize,   when = isSub, reveal = true },
        { frame = rSubRows,    when = isSubBar, reveal = true },
        { frame = rSubBack,    when = isSubBar, reveal = true },
        { frame = rSubText,    when = isSubBar, reveal = true },
        { frame = rSubChecks1, when = isSubBar, reveal = true },
        { frame = rSubChecks2, when = isSub, reveal = true },
        { frame = rSubPlace,   when = isSub, reveal = true },
        { frame = hFx,         when = isDrawn, reveal = true, gap = 10 },
        { frame = rOpenFx,     when = isDrawn, reveal = true },
        { frame = rCloseFx,    when = isDrawn, reveal = true },
        { frame = rAnimSpeed,  when = isDrawn, reveal = true },
        { frame = hButtons,    when = isBarOrFloat, reveal = true, gap = 10 },
        { frame = rBarButtons, when = isBarOrFloat, reveal = true },
        { frame = rButtonAlpha, when = isBarOrFloat, reveal = true },
        { frame = hWhen,       when = isBarOrFloat, reveal = true, gap = 4 },
        { frame = rBarCombat,  when = isBarOrFloat, reveal = true },
        { frame = rBarShows,   when = isBarOrFloat, reveal = true },
        { frame = hPlace,      when = isBarOrFloat, reveal = true, gap = 10 },
        { frame = rBarLock,    when = isBarOrFloat, reveal = true },
        { frame = rBarPlace,   when = isBarOrFloat, reveal = true },
        { frame = rAudioNote,  when = isNone },
    })
end

-- Speech bar looks page: every look in a list with the real bar beside it, as the "Look" drop-down opens (SpeechPicker.lua).
-- Owner, 2027-01-02: "can we have a tab to show the speech bar look interface ... I'd like that on the side menu".
local function BuildBarLookPage(kit)
    local UIK = kit.UIK
    local p = kit.NewPage()
    local rTitle = kit.MakePageTitle(p)
    local rLooks = CreateFrame("Frame", nil, p)
    local panel = CreateFrame("Frame", nil, rLooks)
    panel:SetPoint("TOPLEFT", rLooks, "TOPLEFT", -12, 0)          -- the list keeps a margin of its own
    panel:SetPoint("BOTTOMRIGHT", rLooks, "BOTTOMRIGHT", 12, 0)
    local list = UIK.LookList(panel, {
        top = 0, row = 17, head = 18, gap = 4, stageH = 316, all = true,      -- the whole list, with no scrolling
        onPick = UIK.PickLook,
    })
    rLooks.height = list.height
    rLooks:SetSize(CONTENT_WIDTH, rLooks.height)
    kit.refreshers[#kit.refreshers + 1] = list.Refresh
    kit.frame.barLooks = list
    local words = { "look style small large floating subtitles space crawl parchment scroll warcraft art sample preview" }
    for _, key in ipairs(addon.SpeechLookOrder) do words[#words + 1] = addon.SpeechLooks[key].label end
    kit.Index(rTitle, "Every look of the speech bar", table.concat(words, " "))
    kit.FinishPage({ rTitle, rLooks })
end

-- Text & highlight page.
local function BuildTextPage(kit)
    local UIK = kit.UIK
    local NewPage, MakePageTitle, MakeHeader, FinishPage = kit.NewPage, kit.MakePageTitle, kit.MakeHeader, kit.FinishPage
    local MakeCheckPair, MakeButtonRow, Index = kit.MakeCheckPair, kit.MakeButtonRow, kit.Index

    local p = NewPage()
    local rTitle = MakePageTitle(p)
    local hFont = MakeHeader(p, "The words", "Used by the speech bar, the subtitles and the Journal.")
    local rFont = CreateFrame("Frame", nil, p)
    rFont:SetSize(CONTENT_WIDTH, 32)
    if addon.FontEntry and UIK.FontDropdown then
        local lbl = rFont:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        lbl:SetPoint("LEFT", 2, 0)
        lbl:SetText("Reading font")
        local drop = UIK.FontDropdown(rFont, 260)
        drop:SetPoint("LEFT", lbl, "LEFT", LABEL_X, 0)
    end
    Index(rFont, "Reading font", "typeface dyslexia text")
    rFont.height = 34
    local rPreview = CreateFrame("Frame", nil, p)
    rPreview:SetSize(CONTENT_WIDTH, 70)
    UIK.FontPreview(rPreview, CONTENT_WIDTH - 8, 62):SetPoint("TOPLEFT", 2, 0)
    rPreview.height = 74
    local rSize = MakeButtonRow(p, {
        { label = "Text size", w = 110, tooltip = "The bar's text size, and the subtitles', are with them on the Speech bar page.",
          keywords = "bigger smaller font", onClick = kit.GoToPage("screen") },
    }, "On the Speech bar page, for the bar or the subtitles.")

    local hWord = MakeHeader(p, "The word being read",
        "In the speech bar, subtitles, the Journal, Dialogue UI and Blizzard's talking heads.")
    local rWord = MakeCheckPair(p,
        { option = "subtitleHighlight", label = "Light the word being read", tooltip = "The word being read is drawn in the highlight colour, on the speech bar and the subtitles.", keywords = "highlight karaoke" },
        { option = "fadeOtherParagraphs", label = "Dim text not being read", tooltip = "Paragraphs not being read are drawn fainter, so your eye stays on the spoken line." })
    local rHighlight = CreateFrame("Frame", nil, p)
    rHighlight:SetSize(CONTENT_WIDTH, 28)
    local sw = UIK.SwatchRow(rHighlight, "Highlight colour", "highlightColour", addon.HighlightColours, "auto", {
        "Gold, or deep red on light paper.",
        "Colour of the word being read in the speech bar, subtitles, Dialogue UI and talking heads. Gold turns deep red on light paper." }, LABEL_X)
    sw:SetPoint("TOPLEFT", 2, -2)
    Index(rHighlight, "Highlight colour", "color word being read")
    rHighlight.height = 30

    local hOther = MakeHeader(p, "In the game's windows")
    local rOther = MakeCheckPair(p,
        { option = "syncDialogueText", label = "Reveal text in Dialogue UI", tooltip = "With the Dialogue UI add-on installed, quest text follows the voice word by word." },
        { option = "talkingHeadHighlight", label = "Light words in talking heads", tooltip = "The word being read is lit on Blizzard's talking head." })
    local rType = MakeCheckPair(p,
        { option = "typeOutLetters", label = "Type text letter by letter", tooltip = "Typed-out text (subtitles, Dialogue UI) appears a letter at a time instead of a word at a time." },
        nil)
    local rPreviews = MakeButtonRow(p, {
        { label = "Preview Dialogue UI", w = 146, onClick = function() if addon.PreviewWindow then addon.PreviewWindow("dialogue") end end },
        { label = "Preview talking head", w = 150, onClick = function() if addon.PreviewWindow then addon.PreviewWindow("talkinghead") end end },
    })

    FinishPage({ rTitle, hFont, rFont, 2, rPreview, rSize, 12, hWord, rWord, rHighlight, 12, hOther, rOther, rType, rPreviews })
end

-- Menu theme page.
local function BuildLookPage(kit)
    local UIK = kit.UIK
    local NewPage, MakePageTitle, MakeHeader, FinishPage = kit.NewPage, kit.MakePageTitle, kit.MakeHeader, kit.FinishPage
    local Index = kit.Index

    local p = NewPage()
    local rTitle = MakePageTitle(p)
    -- Every theme as a small window (owner, 2026-12-29: "all sorts of different options").
    local hTheme = MakeHeader(p, "From the game")
    local rGame = UIK.ThemeGrid(p, CONTENT_WIDTH - 4, "game")
    local hOwn = MakeHeader(p, "Something different")
    local rOwn = UIK.ThemeGrid(p, CONTENT_WIDTH - 4, "own")
    for _, grid in ipairs({ { rGame, "game" }, { rOwn, "own" } }) do
        local words = { "dark light colour skin style background" }
        for _, theme in ipairs(addon.MenuThemes) do
            if theme.group == grid[2] then words[#words + 1] = theme.label .. " " .. theme.about end
        end
        Index(grid[1], "Menu theme", table.concat(words, " "))
    end
    local hMove = MakeHeader(p, "Movement")
    local rOpen = CreateFrame("Frame", nil, p)
    rOpen:SetSize(CONTENT_WIDTH, 32)
    rOpen.height = 34
    local label = rOpen:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    label:SetPoint("LEFT", rOpen, "LEFT", 2, 0)
    label:SetText("Windows open")
    local drop = UIK.EffectDropdown(rOpen, 230, "open", "menuOpenFx", false, function()
        if addon.MotionOn() then kit.frame.PlayOpening() end
    end)
    drop:SetPoint("LEFT", rOpen, "LEFT", LABEL_X, 0)
    kit.refreshers[#kit.refreshers + 1] = drop.Refresh
    Index(rOpen, "Windows open with", "animation effect fade glide opening closing")
    local rMotion = kit.MakeCheckPair(p, { option = "menuMotion", label = "Smooth movement in these windows",
        tooltip = "Windows open and close with an effect, pages slide in, and buttons warm up under the mouse. Off: everything changes at once.",
        keywords = "animation motion reduce" }, nil)
    FinishPage({ rTitle, hTheme, 2, rGame, hOwn, 2, rOwn, hMove, rOpen, rMotion })
end

-- The game's volume sliders the voices can follow: its name in the game's options, and its on/off switch.
local VOICE_SLIDERS = {
    Master = { name = "Master Volume", switch = "Sound_EnableAllSound", level = "Sound_MasterVolume" },
    SFX = { name = "Effects", switch = "Sound_EnableSFX", level = "Sound_SFXVolume" },
    Music = { name = "Music", switch = "Sound_EnableMusic", level = "Sound_MusicVolume" },
    Ambience = { name = "Ambience", switch = "Sound_EnableAmbience", level = "Sound_AmbienceVolume" },
    Dialog = { name = "Dialog", switch = "Sound_EnableDialog", level = "Sound_DialogVolume" },
}
addon.VOICE_SLIDERS = VOICE_SLIDERS

-- Which slider sets the voices' volume right now, and why it is not the chosen one when it isn't.
-- setup: said on the setup's Sound page (Tutorial.lua), which has the switches it names on the page itself.
local function VoiceVolumeNote(viaSpoken, setup)
    if viaSpoken then
        return "Lines play through Spoken's player at the moment, so Spoken decides their volume, not this choice."
    end
    local slider = VOICE_SLIDERS[addon.VoiceChannel()]
    local text = setup and "It is the same slider as in the game's own options: Esc > Options > Audio."
        or "WoW has no separate volume for add-ons. The voices follow the game's " .. slider.name
            .. " slider: Esc > Options > Audio."
    if SpeakStone_MainDB.voiceChannel == "Dialog" and addon.VoiceChannel() ~= "Dialog" then
        local steps = {}
        if SpeakStone_MainDB.muteGossip then
            steps[#steps + 1] = "turn off \"Mute Blizzard's own voice lines\" below"
        end
        if not SpeakStone_MainDB.stopDialogueOnClose then
            steps[#steps + 1] = "turn on \"Stop reading when the window closes\" " .. (setup and "below" or "on the Reading page")
        end
        text = text .. " To use Dialog, " .. table.concat(steps, " and ") .. "."
    end
    if SpeakStone_MainDB.duckOtherSounds and (slider.name == "Music" or slider.name == "Ambience") then
        text = text .. " \"Lower music and ambience\" below leaves that slider alone, so the voices don't get quieter too."
    end
    if GetCVar(slider.switch) == "0" then
        text = text .. " That sound is switched off in the game's options, so you won't hear the voices."
    end
    return text
end
addon.VoiceVolumeNote = VoiceVolumeNote

-- Sound page.
local function BuildSoundPage(kit)
    local NewPage, MakePageTitle, MakeHeader, FinishPage = kit.NewPage, kit.MakePageTitle, kit.MakeHeader, kit.FinishPage
    local MakeCheckPair, MakeSliderRow, RelayoutActive = kit.MakeCheckPair, kit.MakeSliderRow, kit.RelayoutActive

    local p = NewPage()
    local rTitle = MakePageTitle(p)

    local muted = function() return SpeakStone_MainDB.muteGossip and true or false end
    local unmuted = function() return not muted() end
    -- Spoken (rusty-key/spoken-wow) installed on retail: SpokenBridge.lua hands lines to its player.
    local showSpoken = function() return addon.SpokenBridge ~= nil and not addon.IS_FOREVER and type(rawget(_G, "Spoken")) == "table" end

    local hVoice = MakeHeader(p, "SpeakStone's voices")
    local rVoice = kit.MakeStepperRow(p, "Volume follows", {
        { value = "Master", label = "Master Volume", tooltip = "The game's Master Volume slider." },
        { value = "SFX", label = "Effects Volume",
          tooltip = "The game's Effects slider. The game's other sound effects get louder and quieter with it." },
        { value = "Music", label = "Music Volume",
          tooltip = "The game's Music slider. The game's music gets louder and quieter with it." },
        { value = "Ambience", label = "Ambience Volume",
          tooltip = "The game's Ambience slider: wind, birds, crowds. They get louder and quieter with it." },
        { value = "Dialog", label = "Dialog Volume",
          tooltip = "The game's Dialog slider, shared with Blizzard's own voices. The game cuts these lines off when the quest window closes, so it needs \"Stop reading when the window closes\" on and Blizzard's voices not muted." },
    }, function() return SpeakStone_MainDB.voiceChannel end, function(value)
        SpeakStone_MainDB.voiceChannel = value
        NotifySetting("voiceChannel")
    end, "Which of the game's volume sliders sets how loud SpeakStone is. A change applies from the next line.", {
        label = "Hear a line", w = 96, tooltip = "Plays a line from one of your voice packs.",
        onClick = function()
            if not addon.PlaySampleLine() then
                print("|cff33ff99SpeakStone:|r nothing could be played. Check that a voice pack is installed and the game's sound is on.")
            end
        end,
    }, "volume loud quiet slider channel voice master effects sfx dialog")
    local rVoiceNote = kit.MakeNote(p, "")
    -- The note depends on settings changed here, on the Reading page and in the game's options: read again at each layout.
    local fitNote = rVoiceNote.Fit
    function rVoiceNote:Fit()
        self.text:SetText(VoiceVolumeNote(addon.SpokenBridge and addon.SpokenBridge.Enabled()))
        fitNote(self)
    end

    local hBlizz = MakeHeader(p, "Blizzard's own voice lines")
    local rMute = MakeCheckPair(p, {
        option = "muteGossip",
        label = "Mute Blizzard's own voice lines and start at once",
        tooltip = "On: the game's Dialog channel is muted while SpeakStone reads, so it starts right away. Off: SpeakStone waits for Blizzard's own line first.",
        onChange = RelayoutActive,
        keywords = "silence dialog channel",
    }, nil)
    -- One or the other, as the switch above stands.
    local rMuteClick = MakeCheckPair(p, { option = "muteGreetingOnClick", label = "Silence their greeting from the first click", indent = true,
        tooltip = "Mutes Blizzard's voice as you right-click an NPC that SpeakStone voices, so their own greeting never starts under ours." }, nil)
    local rDelay = MakeSliderRow(p, {
        option = "autoPlayDelay", default = 1.0, min = 0, max = 6, step = 0.5, low = "0s", high = "6s",
        describe = function(v) return string.format("Wait before reading: %.1fs", v) end,
        title = "Wait before reading",
        tooltip = "How long to give Blizzard's own voice line before SpeakStone starts. Used while Blizzard's voices are not muted.",
        keywords = "delay pause",
    })

    local hMusic = MakeHeader(p, "Music and ambience")
    local rDuck = MakeCheckPair(p, {
        option = "duckOtherSounds",
        label = "Lower music and ambience while a line is read",
        tooltip = "Game music and ambience are turned down while a line is read, then put back.",
        onChange = RelayoutActive,
        keywords = "duck volume quieter",
    }, nil)
    local rDuckAmount = MakeSliderRow(p, {
        option = "duckAmount", default = 0.7, min = 0.1, max = 1.0, step = 0.1, low = "10%", high = "100%",
        describe = function(v) return string.format("Lower them by: %d%%", math.floor(v * 100 + 0.5)) end,
        title = "Lower music and ambience by",
        tooltip = "100% silences music and ambience while a line is read.",
        keywords = "duck volume",
        needs = {
            on = function() return SpeakStone_MainDB.duckOtherSounds and true or false end,
            label = "Turn on Lower music", w = 160,
            turnOn = function()
                SpeakStone_MainDB.duckOtherSounds = true
                NotifySetting("duckOtherSounds")
            end,
        },
    })

    local hSpoken = MakeHeader(p, "Spoken")
    local rSpoken = MakeCheckPair(p, {
        option = "playThroughSpoken",
        label = "Play through Spoken's player",
        tooltip = "Spoken is installed: SpeakStone's lines play in Spoken's narrator and queue, beside its own. Off: SpeakStone plays them itself.",
        onChange = RelayoutActive,
    }, nil)

    FinishPage({
        rTitle, hVoice, rVoice, rVoiceNote, 12, hBlizz, rMute,
        { frame = rMuteClick, when = muted, reveal = true }, { frame = rDelay, when = unmuted, reveal = true },
        12, hMusic, rDuck, rDuckAmount,
        12,
        { frame = hSpoken, when = showSpoken },
        { frame = rSpoken, when = showSpoken },
    })
end

-- Zone lore page.
local function BuildLorePage(kit)
    local NewPage, MakePageTitle, MakeHeader = kit.NewPage, kit.MakePageTitle, kit.MakeHeader
    local MakeCheck, MakeCheckPair, MakeSliderRow = kit.MakeCheck, kit.MakeCheckPair, kit.MakeSliderRow
    local MakeButtonRow, LoreMissingRows, FinishPage = kit.MakeButtonRow, kit.LoreMissingRows, kit.FinishPage
    local MakeSegmentRow = kit.MakeSegmentRow

    local p = NewPage()
    local rTitle = MakePageTitle(p)
    local loreHead, loreNote, loreLink = LoreMissingRows(p)
    local hLore = MakeHeader(p, "Stories read as you arrive",
        "Voiced stories of zones, areas, dungeons, raids and bosses (Lore pack), told the first time you find each place.")
    local rLoreBanner = MakeCheckPair(p, { option = "zoneLoreBanner", label = "A banner for a zone with no story to read",
        tooltip = "For a zone whose story is not read aloud (no clip installed, or Zones switched off above): shows its name and the opening of its story as you enter it, with Listen when there is a clip. A zone with a story to read is read, on the speech bar." }, nil)
    local rLoreRepeat = MakeCheckPair(p, { option = "loreRepeat", label = "Tell a place's story every time you arrive",
        tooltip = "Every place is told again each time you come back to it, not just the first time; never the same place twice within 15 minutes, and not after a /reload. Bosses are told once. Off: each story plays once, and the Journal plays any of them again.",
        keywords = "repeat again every visit" }, nil)
    local function SetLorePerCharacter(v)
        SpeakStone_MainDB.lorePerCharacter = v
        if addon.LoreBookInvalidate then addon.LoreBookInvalidate() end
        addon.RefreshSettingChecks()
        kit.RelayoutActive()
    end
    -- Asked when a character with no list of its own goes to Separate. Cancel or Escape: stays Shared.
    StaticPopupDialogs["SPEAKSTONE_LORE_SEPARATE"] = {
        text = "Separate lore for each character\n\nEvery character gets its own list and starts with no stories found. Your other characters will start fresh too.\n\nKeep the stories found so far on this character, or start it fresh as well?\n\nNothing is deleted: the shared list comes back if you switch back to Shared.",
        button1 = "Keep stories",
        button2 = CANCEL,
        button3 = "Start fresh",
        OnAccept = function()
            addon.LoreProgressKeepShared()
            SetLorePerCharacter(true)
        end,
        OnAlt = function() SetLorePerCharacter(true) end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3,
    }
    local rLoreChar = MakeSegmentRow(p, "Lore unlocks", {
        { value = false, label = "Shared by all characters", w = 170,
          tooltip = "A story one character finds is found for all of them." },
        { value = true, label = "Separate for each character", w = 186,
          tooltip = "Every character starts with no story found, and is told each one the first time it gets there. The Journal shows what this character has found. You can keep the stories found so far. The shared list is never deleted: switch back and it returns." },
    }, function() return SpeakStone_MainDB.lorePerCharacter == true end, function(v)
        if v and SpeakStone_MainDB.lorePerCharacter ~= true and addon.LoreProgressStartsEmpty and addon.LoreProgressStartsEmpty() then
            StaticPopup_Show("SPEAKSTONE_LORE_SEPARATE")
        else
            SetLorePerCharacter(v)
        end
    end, "Whose found stories count: the whole account's, or each character's own.", nil,
        "per character alt alts account shared heard found unlock")
    local rLoreClear = MakeButtonRow(p, {
        { label = "Clear found lore", w = 140, keywords = "reset forget start again fresh lore stories",
          tooltip = "Start again with no story found: this character's list with Separate, the shared list with Shared. Also /ss forget lore.",
          onClick = function()
              StaticPopup_Show("SPEAKSTONE_CONFIRM_CLEAR_LORE",
                  SpeakStone_MainDB.lorePerCharacter == true and "this character has" or "all your characters have")
          end },
    })
    -- Only with Separate: for an alt that would rather not start from nothing.
    local rLoreKeep = MakeButtonRow(p, {
        { label = "Add the shared stories to this character", w = 280, keywords = "keep save copy lore stories unlock alt",
          tooltip = "Everything any of your characters has found counts as found on this one too. Its own stories stay.",
          onClick = function()
              addon.LoreProgressKeepShared()
              if addon.LoreBookInvalidate then addon.LoreBookInvalidate() end
              print("SpeakStone: this character now has every story your characters have found.")
          end },
    })
    local rLoreNarrate = CreateFrame("Frame", nil, p)
    local loreChecks = {
        { "loreNarrateZones", "Zones", "With the Lore pack: a zone's story the first time you enter it." },
        { "loreNarrateAreas", "Areas", "With the Lore pack: a town, camp or landmark's story the first time you walk into it." },
        { "loreNarrateDungeons", "Dungeons", "With the Lore pack: a dungeon's story the first time you enter it." },
        { "loreNarrateRaids", "Raids", "With the Lore pack: a raid's story the first time you enter it." },
        { "loreNarrateBosses", "Bosses", "With the Lore pack: a boss's story the first time you target it out of combat (or after the fight, if you pull it first), wherever you meet it." },
    }
    -- WoW Forever has no delves.
    if not addon.IS_FOREVER then
        table.insert(loreChecks, 5, { "loreNarrateDelves", "Delves", "With the Lore pack: a delve's story the first time you enter it." })
    end
    local readLabel = rLoreNarrate:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    readLabel:SetPoint("TOPLEFT", rLoreNarrate, "TOPLEFT", 2, -7)
    readLabel:SetText("Stories of")
    -- Three to a line: the places you walk through and dungeons, then raids, delves and bosses.
    for i, spec in ipairs(loreChecks) do
        local c = MakeCheck(rLoreNarrate, spec[1], spec[2], spec[3], nil, 90, "story read aloud")
        c:SetPoint("TOPLEFT", 100 + ((i - 1) % 3) * 114, -4 - math.floor((i - 1) / 3) * 26)
    end
    rLoreNarrate:SetSize(CONTENT_WIDTH, 54)
    rLoreNarrate.height = 56
    local rLoreGap = MakeSliderRow(p, {
        option = "loreAreaGap", min = 0, max = 10, step = 1, default = 3, low = "None", high = "10 min",
        title = "Gap between area stories",
        tooltip = "After an area's story, areas you find within this time are remembered but not told, so a busy zone does not chain one story after another. Zones, dungeons and bosses have no gap. Every story can still be played from the Journal.",
        describe = function(v) return v == 0 and "Gap between area stories: none" or ("Gap between area stories: " .. v .. " min") end,
    })
    local hPictures = MakeHeader(p, "Pictures and banners")
    local rLoreCard = MakeSegmentRow(p, "Story card", addon.LoreCardSizes, addon.LoreCardSize, addon.LoreCardSetSize,
        "How much of the screen a story takes when it is read to you.", nil,
        "lore zone dungeon boss size smaller bigger picture painting whole text compact")
    local rLoreMotion = MakeCheckPair(p, { option = "loreMotion", label = "Living painting: the picture drifts while a story plays",
        tooltip = "A story's big picture pans and zooms slowly while it is told, and settles on its usual view at the end. Off: the picture stays still." }, nil)
    local rLorePlate = MakeCheckPair(p, { option = "loreZonePlate", label = "Trial: a zone's picture as a framed plate beside its story",
        tooltip = "A zone's story shows its loading screen, or its world map, in a frame on the left of the card with the story beside it, instead of the picture across the top. Areas are unchanged. Boss and dungeon stories have their plate either way." }, nil)
    local hBook = MakeHeader(p, "Every story")
    local rLoreBtns = MakeButtonRow(p, {
        { label = "Open the lore stories", w = 160, onClick = function() if addon.LoreBookOpen then addon.LoreBookOpen() end end,
          tooltip = "Every place and boss you have found, with its story: the Journal's Places and Dungeons sections. Also /sslore." },
        { label = "Test a lore story", w = 140, tooltip = "Plays the story of where you stand on the speech bar, as it comes up when you find a place. Not counted as found. Needs the Lore pack.",
          onClick = function()
              if addon.LoreTestPlay and not addon.LoreTestPlay() then
                  print("|cffd4a017SpeakStone|r: install the Lore pack to hear the stories.")
              end
          end },
    })
    FinishPage({ rTitle, loreHead, loreNote, loreLink, hLore, rLoreNarrate, rLoreRepeat, rLoreChar, rLoreClear,
        { frame = rLoreKeep, when = function() return SpeakStone_MainDB.lorePerCharacter == true end, reveal = true }, rLoreGap,
        6, hPictures, rLoreCard, rLoreBanner, rLoreMotion, rLorePlate, 12, hBook, rLoreBtns })
end

-- Controller & TV page.
local function BuildPadPage(kit)
    local NewPage, MakePageTitle, MakeHeader = kit.NewPage, kit.MakePageTitle, kit.MakeHeader
    local MakeCheckPair, MakeSegmentRow = kit.MakeCheckPair, kit.MakeSegmentRow
    local MakeButtonRow, FinishPage = kit.MakeButtonRow, kit.FinishPage

    local p = NewPage()
    local rTitle = MakePageTitle(p)
    local hTV = MakeHeader(p, "Controller",
        "The TV size takes over when you pick up a controller and goes back when you use the mouse.")
    local rPadLayout = MakeSegmentRow(p, "Button prompts", {
        { value = "XBOX", label = "Xbox",             w = 78 },
        { value = "PS",   label = "PlayStation",      w = 104 },
        { value = "KBM",  label = "Keyboard & mouse", w = 136 },
    }, function()
        return (addon.ControllerLayout and addon.ControllerLayout()) or SpeakStone_MainDB.controllerLayout or "KBM"
    end, function(v)
        if addon.SetControllerLayout then
            addon.SetControllerLayout(v)
        else
            SpeakStone_MainDB.controllerLayout = v
        end
    end, nil, nil, "gamepad controller layout")
    local rTVChecks1 = MakeCheckPair(p,
        { option = "speechTVOnPad", label = "TV size while on a controller",
          tooltip = "A bigger bar and large gliding text while you use a controller; back to normal when you move the mouse. The Small bar and Floating have no TV size, so the Large bar takes their place.",
          onChange = function(on)
              addon.UseTVSize(on)
              addon.RefreshSettingChecks()
          end },
        { option = "controllerRumble", label = "Rumble when a quest queues",
          tooltip = "A gentle vibration when a quest queues or the next one starts.",
          onChange = function(on) if on and addon.Rumble then addon.Rumble("queue") end end, keywords = "vibration" })
    local rTVChecks2 = MakeCheckPair(p,
        { option = "controllerShowLegend", label = "Button legend under the bar",
          tooltip = "While you control the speech bar: shows which controller button pauses, skips or stops, under it." },
        { option = "controllerShowPrompt", label = "Remind me which button takes the bar",
          tooltip = "Before you control the bar: a small line under it naming the button that takes it. Needs the button legend on.",
          keywords = "control the speech bar hint prompt reminder" })
    local rTVChecks3 = MakeCheckPair(p,
        { option = "controllerLight", label = "PS: light bar follows the voice",
          tooltip = "PlayStation controllers only. The light bar pulses while a line is read: gold for quests, green for greetings, "
              .. "blue for books, purple for lore. Dim white while paused.",
          onChange = function(on) if addon.ControllerLightChanged then addon.ControllerLightChanged(on) end end,
          keywords = "playstation ps5 dualsense led colour color glow" },
        { option = "controllerTriggers", label = "PS: feel it in the triggers",
          tooltip = "PlayStation 5 controllers only. R2 ticks when a quest queues or the next one starts, L2 when you go back, "
              .. "both when you stop the voice.",
          onChange = function(on) if on and addon.Rumble then addon.Rumble("stop", true) end end,
          keywords = "playstation ps5 dualsense vibration haptic rumble l2 r2" })

    local rFocus = MakeSegmentRow(p, "Takes the bar", {
        { value = "PADBACK",   label = "View / Share", w = 104 },
        { value = "PADLSTICK", label = "Left stick",   w = 88 },
        { value = "PADRSTICK", label = "Right stick",  w = 92 },
    }, function() return addon.ControllerFocusButton and addon.ControllerFocusButton() or "PADBACK" end, function(v)
        if addon.SetControllerFocusButton then addon.SetControllerFocusButton(v) end
    end, "The button that hands you the speech bar while it is up, to pause, skip, replay, stop or move it. The sticks are pressed in.",
        nil, "focus speech bar button controller")

    local hSofa = MakeHeader(p, "From the sofa")
    local rSofa = MakeButtonRow(p, {
        { label = "Set up for TV / Sofa", w = 170, selected = true, keywords = "tv sofa preset couch",
          tooltip = "Controller prompts, TV size on the large bar, rumble, the button legend, quests accepted and queued, the bar out of the way in fights.",
          onClick = function()
              addon.ApplySofa(true)
              addon.RefreshSettingChecks()
              print("|cff33ff99SpeakStone:|r TV / Sofa controller settings applied.")
          end },
    }, "Everything a controller player needs, in one click.")

    FinishPage({ rTitle, hSofa, rSofa, 12, hTV, rPadLayout, rFocus, 4, rTVChecks1, rTVChecks2, rTVChecks3 })
end

-- Voice packs page. Returns its status line, which the window fills in.
local function BuildPacksPage(kit)
    local UIK, NewPage, MakePageTitle, MakeHeader = kit.UIK, kit.NewPage, kit.MakePageTitle, kit.MakeHeader
    local MakeNote, MakeButtonRow = kit.MakeNote, kit.MakeButtonRow
    local LoreMissingRows, Index, FinishPage = kit.LoreMissingRows, kit.Index, kit.FinishPage

    local rPackStatus
    local p = NewPage()
    local rTitle = MakePageTitle(p)
    local hPacks = MakeHeader(p, "Installed")
    rPackStatus = MakeNote(p, "", "GameFontHighlight")
    local rPackBtns = MakeButtonRow(p, {
        { label = "Browse in the Journal", w = 170, onClick = function() OpenAudioLibraryUI("packs") end,
          tooltip = "Every pack, what it holds, and which are missing." },
    })
    local loreHead, loreNote, loreLink = LoreMissingRows(p)
    local hGet = MakeHeader(p, "Get the rest")
    local rGet = MakeNote(p, "Voice packs are separate downloads, one per expansion, from the same place you got SpeakStone, or from the website:")
    local rUrl = CreateFrame("Frame", nil, p)
    rUrl:SetSize(CONTENT_WIDTH, 28)
    local urlBox = UIK.CopyBox(rUrl, "https://" .. WEBSITE, 320)
    urlBox:SetPoint("LEFT", 2, 0)
    Index(rUrl, "Where to get voice packs", "download website install")
    rUrl.height = 30
    FinishPage({ rTitle, hPacks, rPackStatus, rPackBtns, 12, loreHead, loreNote, loreLink, 12, hGet, rGet, rUrl })
    return rPackStatus
end

-- Help & report page. Returns its "captured so far" line, which the window fills in.
local function BuildHelpPage(kit)
    local UIK, NewPage, MakePageTitle, MakeHeader = kit.UIK, kit.NewPage, kit.MakePageTitle, kit.MakeHeader
    local MakeNote, MakeCheckPair, MakeButtonRow = kit.MakeNote, kit.MakeCheckPair, kit.MakeButtonRow
    local Index, FinishPage = kit.Index, kit.FinishPage

    local rCaptureStatus
    local p = NewPage()
    local rTitle = MakePageTitle(p)
    local hReport = MakeHeader(p, "Report a line",
        "A wrong voice, a glitch or words that don't match: report it where you hear it. Reports go out with your captured text.")
    local rReportNow = MakeButtonRow(p, {
        { label = "Report the line playing now", w = 200, keywords = "wrong voice glitch bug",
          onClick = function(self) if addon.OpenReportMenu then addon.OpenReportMenu(self) end end },
    }, "Or the last line you heard. The report signs are on the Advanced page.")
    local hCapture = MakeHeader(p, "Text with no voice yet",
        "When a quest, greeting or book has no voice yet, SpeakStone keeps its words (never your character's name) so you can send them in and they can be voiced.")
    rCaptureStatus = MakeNote(p, "", "GameFontHighlight")
    local rCapture = MakeCheckPair(p, { option = "harvestEnabled", label = "Keep the text of lines with no voice",
        tooltip = "Records quests, greetings and books that have no voice yet; your character's name is removed.",
        keywords = "capture harvest",
        onChange = function() if addon.RefreshSettingsStatus then addon.RefreshSettingsStatus() end end }, nil)
    local rCaptureBtns = MakeButtonRow(p, {
        { label = "Send in captured text", w = 170, selected = true, onClick = ExportHarvest, keywords = "export submit capture",
          tooltip = "Opens the text to copy and paste on the website." },
        { label = "Clear captures", w = 120, onClick = function() StaticPopup_Show("SPEAKSTONE_CONFIRM_CLEAR_HARVEST") end,
          keywords = "wipe delete", tooltip = "Throws away everything captured so far." },
    })

    local hSite = MakeHeader(p, "Website")
    local rComm = CreateFrame("Frame", nil, p)
    rComm:SetSize(CONTENT_WIDTH, 62)
    local copyBox = UIK.CopyBox(rComm, "https://" .. WEBSITE, CONTENT_WIDTH - 12)
    local bw = 130
    for i, spec in ipairs({
        { "Submit text",     "",        "Send in captured text and get voice packs." },
        { "Report an issue", "/report", "Flag a wrong voice or an audio glitch." },
        { "Lend your voice", "/voice",  "Sign up to lend your voice to an NPC." },
    }) do
        local path = spec[2]
        local b = UIK.Button(rComm, spec[1], bw, 22, function()
            copyBox:SetURL("https://" .. WEBSITE .. path)
            copyBox:SetFocus()
            copyBox:HighlightText()
        end)
        b:SetPoint("TOPLEFT", 2 + (i - 1) * (bw + 6), 0)
        AttachTooltip(b, spec[1], spec[3] .. " Puts the address below to copy (Ctrl+C).")
        Index(rComm, spec[1], "website")
    end
    copyBox:SetPoint("TOPLEFT", 2, -30)
    rComm.height = 62

    local hHelp = MakeHeader(p, "Help")
    local rHelpBtns = MakeButtonRow(p, {
        { label = "What's new", w = 110, onClick = function() addon.ShowWhatsNew() end, keywords = "changes changelog" },
        { label = "Run the setup again", w = 160, keywords = "tutorial welcome first-time",
          onClick = function() if addon.ShowTutorial then addon.ShowTutorial(1) end end },
    })
    local rSlash = MakeNote(p, "Typed commands: /ss (this window), /ss journal, /ss stop, /ss replay, /ss pause, /ss report, /ss welcome, and /ss why when a line had no speech bar.")

    FinishPage({
        rTitle, hReport, rReportNow, 12,
        hCapture, rCaptureStatus, rCapture, rCaptureBtns, 12,
        hSite, rComm, 12,
        hHelp, rHelpBtns, 4, rSlash,
    })
    return rCaptureStatus
end

-- Advanced page.
local function BuildAdvancedPage(kit)
    local UIK, NewPage, MakePageTitle, MakeHeader = kit.UIK, kit.NewPage, kit.MakePageTitle, kit.MakeHeader
    local MakeCheckPair, MakeSliderRow, MakeButtonRow = kit.MakeCheckPair, kit.MakeSliderRow, kit.MakeButtonRow
    local Index, FinishPage, RelayoutActive, Revealed = kit.Index, kit.FinishPage, kit.RelayoutActive, kit.Revealed
    local ClearReveal = kit.ClearReveal

    local p = NewPage()
    local rTitle = MakePageTitle(p)
    local hButtons = MakeHeader(p, "Buttons and signs SpeakStone adds")
    local rAdv1 = MakeCheckPair(p,
        { option = "showMinimapButton", label = "Minimap button",
          tooltip = "Left-click opens SpeakStone; right-click opens a menu to pause, replay, stop or skip.",
          onChange = function() if addon.UpdateMinimapButtonVisibility then addon.UpdateMinimapButtonVisibility() end end },
        { option = "showQuestButton", label = "Read Quest button",
          tooltip = "A button at the bottom of the quest and greeting windows.",
          onChange = function() if addon.UpdateQuestButtonVisibility then addon.UpdateQuestButtonVisibility() end end })
    local rAdv2 = MakeCheckPair(p,
        { option = "showKTTrackerButton", label = "Play buttons in the quest tracker",
          tooltip = "A small play button on each quest in the objective tracker (the game's or Kaliel's Tracker). A click queues the quest after the line being read.",
          onChange = function()
              if addon.RefreshKTTracker then addon.RefreshKTTracker() end
              if addon.RefreshObjectiveTracker then addon.RefreshObjectiveTracker() end
          end },
        { option = "showMissingVoiceIcon", label = "Muted speaker: no voice yet",
          tooltip = "A small muted speaker beside Read Quest when a passage has no voice yet.", keywords = "missing icon",
          onChange = function() if addon.UpdateMissingVoiceIcons then addon.UpdateMissingVoiceIcons() end end })
    local rReport1 = MakeCheckPair(p,
        { option = "showReportButton", label = "Report button on the quest window",
          tooltip = "A Report button beside Read Quest on Blizzard's quest window.",
          onChange = function()
              if addon.UpdateQuestButtonVisibility then addon.UpdateQuestButtonVisibility() end
              if addon.UpdateMissingVoiceIcons then addon.UpdateMissingVoiceIcons() end
          end },
        { option = "showDialogueReportFlag", label = "Report flag on Dialogue UI",
          tooltip = "A faint warning flag in the top-right corner of Dialogue UI.",
          onChange = function() if addon.UpdateDialogueReportFlag then addon.UpdateDialogueReportFlag() end end })

    -- The guide grid shown while the speech bar, subtitles or lore banner is dragged (UIKit.lua). Each change
    -- shows the grid for a few seconds so the player sees it.
    local hGrid = MakeHeader(p, "Guide grid when moving")
    local function PreviewGrid() if UIK.PreviewDragGrid then UIK.PreviewDragGrid(3) end end
    local rGridOn = MakeCheckPair(p,
        { option = "dragGrid", label = "Show the grid and snap to it",
          tooltip = "While you drag the speech bar, subtitles or lore banner, a grid shows the screen's centre and the lines you set below, and the frame snaps to a line it is dropped near. Hold Shift while dropping to place it freely.",
          onChange = PreviewGrid }, nil)
    -- The look of the grid is put away until asked for (owner, 2026-12-21: "a bit of a mess"); a search that
    -- finds one of its rows opens it.
    local gridOpen = false
    local function GridShown() return gridOpen or Revealed() end
    local gridMore = UIK.Button(rGridOn, "Show grid options", 150, 22, function()
        gridOpen = not GridShown()
        ClearReveal()
        RelayoutActive()
    end)
    gridMore:SetPoint("RIGHT", rGridOn, "RIGHT", -2, 0)
    AttachTooltip(gridMore, "Grid options", "Colour, line thickness, and how many columns and rows.")
    addon.SettingsGridButton = gridMore      -- for the tests
    function rGridOn:Fit() gridMore:SetText(GridShown() and "Hide grid options" or "Show grid options") end
    local rGridColour = CreateFrame("Frame", nil, p)
    rGridColour:SetSize(CONTENT_WIDTH, 28)
    local gsw = UIK.SwatchRow(rGridColour, "Grid colour", "dragGridColour", addon.GridColours, "white", {
        "White.", "Colour of the grid lines. The line the frame is on turns gold (white on a gold grid)." }, LABEL_X)
    gsw:SetPoint("TOPLEFT", 2, -2)
    Index(rGridColour, "Grid colour", "guide grid colour color lines")
    rGridColour.height = 30
    local function GridSlider(option, title, default, min, max, describe, tooltip, keywords)
        return MakeSliderRow(p, { option = option, title = title, default = default, min = min, max = max, step = 1,
            low = tostring(min), high = tostring(max), describe = describe, tooltip = tooltip, keywords = keywords })
    end
    local rGridWidth = GridSlider("dragGridWidth", "Grid line thickness", 2, 1, 6,
        function(v) return string.format("Line thickness: %d (centre lines %d)", v, v + 1) end,
        "How thick the grid lines are. The centre lines are one step thicker.", "guide grid width thick lines")
    local rGridCols = GridSlider("dragGridCols", "Grid columns", 4, 1, 12,
        function(v) return v == 1 and "Columns: 1 (centre line only)" or string.format("Columns: %d across", v) end,
        "How many columns the grid splits the screen into, left to right.", "guide grid columns across wide")
    local rGridRows = GridSlider("dragGridRows", "Grid rows", 3, 1, 12,
        function(v) return v == 1 and "Rows: 1 (centre line only)" or string.format("Rows: %d down", v) end,
        "How many rows the grid splits the screen into, top to bottom.", "guide grid rows down tall")
    local hHouse = MakeHeader(p, "Housekeeping")
    local rDebug = MakeCheckPair(p, { option = "showDebugMessages", label = "Show debug messages in chat",
        tooltip = "Prints which clip was chosen, and when a line has no voice. For reporting a problem." }, nil)
    local rReset = MakeButtonRow(p, {
        { label = "Put every setting back", w = 180, keywords = "reset default restore start over",
          tooltip = "Every setting as it was when SpeakStone was new. Your favourites, the quests you have heard, the places you have found and your captured text are kept. Asks first.",
          onClick = function() StaticPopup_Show("SPEAKSTONE_CONFIRM_RESET") end },
    }, "Keeps your favourites, history and captured text.")
    FinishPage({ rTitle, hButtons, rAdv1, rAdv2, rReport1, 12, hGrid, rGridOn,
        { frame = rGridColour, when = GridShown }, { frame = rGridWidth, when = GridShown },
        { frame = rGridCols, when = GridShown }, { frame = rGridRows, when = GridShown },
        12, hHouse, rDebug, rReset })
end

function SpeakStone:CreateWindow()
    if addon.settingsWindow then return addon.settingsWindow end
    local UIK = addon.UIK
    local Modes = addon.SettingModes

    local frame = UIK.Window("SpeakStoneSettingsFrame", FRAME_WIDTH, FRAME_HEIGHT, "SpeakStone")
    tinsert(UISpecialFrames, "SpeakStoneSettingsFrame")
    frame.TitleText:ClearAllPoints()
    frame.TitleText:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -9)

    -- Where you are: "SpeakStone  >  Reading".
    local crumb = frame:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    crumb.ssBar = "sub"
    crumb:SetPoint("LEFT", frame.TitleText, "RIGHT", 10, 0)

    local version = C_AddOns and C_AddOns.GetAddOnMetadata
        and C_AddOns.GetAddOnMetadata(addonName, "Version")
    local versionText
    if version then
        versionText = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        versionText.ssBar = "sub"
        versionText:SetPoint("RIGHT", frame.close, "LEFT", -8, 0)
        versionText:SetText("v" .. version)
    end

    local journalBtn = UIK.Button(frame, "Open Journal", 104, 22, function() OpenAudioLibraryUI() end)
    journalBtn:SetPoint("RIGHT", versionText or frame.close, "LEFT", -8, 0)
    journalBtn:SetSelected(true)
    AttachTooltip(journalBtn, "Journal", "Every voiced quest, greeting, book and place, to read and play again. Also /ss journal.")

    -- ----------------------------------------------------------------------
    -- Sidebar: search, pages, and two status buttons at the foot
    -- ----------------------------------------------------------------------
    local search = UIK.EditBox(frame, SIDEBAR_WIDTH, "Search settings")
    search:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -42)

    local navButtons = {}
    local activePage = 1
    local revealPage            -- the page whose put-away rows a search asked to see
    local SelectPage            -- forward declarations
    local pageContents, pageRelayout, pageRows = {}, {}, {}

    local navY = -74
    for i, page in ipairs(PAGES) do
        if page.group then
            local head = frame:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
            head:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, navY - 7)
            head:SetText(page.group)
            navY = navY - 22
        end
        local b = UIK.Button(frame, page.title, SIDEBAR_WIDTH, 24, function()
            if search:GetText() ~= "" then search:SetText("") end
            search:ClearFocus()
            SelectPage(i)
        end)
        b.label:ClearAllPoints()
        b.label:SetPoint("LEFT", b, "LEFT", 12, 0)
        b.label:SetJustifyH("LEFT")
        b.quiet = true
        b.Paint()
        b:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, navY)
        b.navY = navY
        navY = navY - 26
        AttachTooltip(b, page.title, page.blurb)
        navButtons[i] = b
    end

    local sideLine = frame:CreateTexture(nil, "ARTWORK")
    sideLine:SetWidth(1)
    sideLine:SetPoint("TOPLEFT", frame, "TOPLEFT", 12 + SIDEBAR_WIDTH + 8, -42)
    sideLine:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 12 + SIDEBAR_WIDTH + 8, 30)
    local function PaintSideLine()
        local c = addon.MenuTheme().ui.divider
        sideLine:SetColorTexture(c[1], c[2], c[3], c[4] or 1)
    end
    addon.ThemeRegister(PaintSideLine)
    PaintSideLine()

    -- The mark beside the page picked: it slides to the next one.
    local marker = CreateFrame("Frame", nil, frame)
    marker:SetSize(4, 24)
    marker:SetFrameLevel(frame:GetFrameLevel() + 20)
    marker.line = marker:CreateTexture(nil, "OVERLAY")
    marker.line:SetAllPoints()
    addon.ThemeRegister(function()
        local a = addon.MenuTheme().ui.accent
        marker.line:SetColorTexture(a[1], a[2], a[3], 1)
    end)
    local function PlaceMarker(y)
        marker.y = y
        marker:ClearAllPoints()
        marker:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, y)
    end
    local function MoveMarker(y)
        local from = marker.y or y
        local a = addon.MenuTheme().ui.accent
        marker.line:SetColorTexture(a[1], a[2], a[3], 1)
        addon.Ease(marker, "go", 0.22, function(k) PlaceMarker(from + (y - from) * k) end)
    end

    local packsTooltip, capturesTooltip = "", ""
    local packsPill = UIK.Button(frame, "Voice packs...", SIDEBAR_WIDTH, 22, function() SelectPage(PageIndex("packs")) end)
    packsPill:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 12, 58)
    addon.MenuFont(packsPill.label, "GameFontHighlightSmall")
    packsPill.Paint()
    AttachTooltip(packsPill, "Voice packs", function() return packsTooltip end)

    -- Who reads the lines, with Spoken installed: seen at a glance and switched with a click (owner, 2026-12-28).
    local READERS = {
        spoken = { "|cff7dff9bPlaying via Spoken|r",
            "Spoken's player is reading SpeakStone's lines.\nClick to use SpeakStone's own player, from the next line on." },
        speakstone = { "Playing via SpeakStone",
            "SpeakStone's own player is reading its lines.\nClick to play them through Spoken, from the next line on." },
        partoff = { "Playing via SpeakStone",
            "SpeakStone is switched off in Spoken's settings, so it reads its lines itself.\nClick to open Spoken's settings." },
        unusable = { "Playing via SpeakStone",
            "This version of Spoken can't play SpeakStone's lines, so SpeakStone reads them itself." },
    }
    local function Reader() return addon.SpokenBridge and addon.SpokenBridge.Reader and addon.SpokenBridge.Reader() end
    local readerPill = UIK.Button(frame, "", SIDEBAR_WIDTH, 22, function()
        local reader = Reader()
        GameTooltip:Hide()
        if reader == "partoff" and type(Spoken.OpenSettings) == "function" then
            Spoken:OpenSettings()
        elseif reader == "spoken" or reader == "speakstone" then
            SpeakStone_MainDB.playThroughSpoken = reader ~= "spoken"
            NotifySetting("playThroughSpoken")
            addon.RefreshSettingChecks()
        end
    end)
    readerPill:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 12, 84)
    addon.MenuFont(readerPill.label, "GameFontHighlightSmall")
    readerPill.Paint()
    AttachTooltip(readerPill, "Who reads the lines", function() return READERS[Reader() or "speakstone"][2] end)
    local function PaintReader()
        local reader = Reader()
        readerPill:SetShown(reader ~= nil)
        if reader then readerPill:SetText(READERS[reader][1]) end
    end
    addon.settingsReaderPill = readerPill

    local capturesPill = UIK.Button(frame, "0 captures", SIDEBAR_WIDTH, 22, function() SelectPage(PageIndex("help")) end)
    capturesPill:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 12, 32)
    addon.MenuFont(capturesPill.label, "GameFontHighlightSmall")
    capturesPill.Paint()
    AttachTooltip(capturesPill, "Captured text", function() return capturesTooltip end)

    -- ----------------------------------------------------------------------
    -- Content: one scroll child per page, plus one for search results
    -- ----------------------------------------------------------------------
    local scroll = CreateFrame("ScrollFrame", nil, frame)
    scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", CONTENT_LEFT, -42)
    scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -28, 30)
    scroll:EnableMouseWheel(true)

    local scrollBar = UIK.VScroll(frame, FRAME_HEIGHT - 72)
    scrollBar:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -10, -42)
    scrollBar:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -10, 30)

    local scrollRange = 0
    local function SetScroll(y)
        y = math.max(0, math.min(scrollRange, y or 0))
        scroll:SetVerticalScroll(y)
        scrollBar:SetValue(y)
    end
    scrollBar:SetScript("OnValueChanged", function(_, value)
        scroll:SetVerticalScroll(value)
    end)
    -- The wheel glides: each notch moves where it is heading.
    local heading
    scroll:SetScript("OnMouseWheel", function(_, delta)
        local from = scroll:GetVerticalScroll()
        heading = math.max(0, math.min(scrollRange, (heading or from) - delta * 54))
        local to = heading
        addon.Ease(scroll, "go", 0.2, function(k) SetScroll(from + (to - from) * k) end, function() heading = nil end)
    end)

    local function UpdateScrollRange(contentHeight)
        local viewH = scroll:GetHeight()
        if not viewH or viewH <= 0 then viewH = FRAME_HEIGHT - 72 end
        scrollRange = math.max(0, math.ceil((contentHeight or 0) - viewH))
        scrollBar:SetMinMaxValues(0, scrollRange)
        scrollBar:SetShown(scrollRange > 0)
        if scroll:GetVerticalScroll() > scrollRange then
            SetScroll(scrollRange)
        end
    end

    -- ----------------------------------------------------------------------
    -- Builders shared by every page
    -- ----------------------------------------------------------------------
    local allChecks = {}
    local refreshers = {}
    local index = {}            -- search entries: { label, words, page, section, row, order }
    local buildingPage, currentSection = 1, nil

    local function Index(row, label, extra)
        if not label or label == "" then return end
        index[#index + 1] = {
            label = label, page = buildingPage, section = currentSection, row = row, order = #index,
            words = string.lower(label .. " " .. (currentSection or "") .. " " .. PAGES[buildingPage].title .. " " .. (extra or "")),
        }
    end
    addon.SettingsSearchIndex = index

    function addon.RefreshSettingChecks()
        for _, check in ipairs(allChecks) do
            check:SetChecked(SpeakStone_MainDB[check.optionKey] and true or false)
        end
        for _, fn in ipairs(refreshers) do fn() end
        PaintReader()
    end

    local function RelayoutActive()
        if pageRelayout[activePage] and pageContents[activePage]:IsShown() then
            local h = pageRelayout[activePage]()
            pageContents[activePage]:SetHeight(math.max(h, 100))
            UpdateScrollRange(h)
        end
    end

    local function NewPage()
        local p = CreateFrame("Frame", nil, scroll)
        p:SetWidth(CONTENT_WIDTH)
        p:Hide()
        pageContents[buildingPage] = p
        currentSection = nil
        return p
    end

    -- The page's own title and one line on what it holds.
    local function MakePageTitle(parent)
        local page = PAGES[buildingPage]
        local row = CreateFrame("Frame", nil, parent)
        row:SetSize(CONTENT_WIDTH, 44)
        local title = row:CreateFontString(nil, "ARTWORK", "GameFontNormalHuge")
        title:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
        title:SetText(page.title)
        local blurb = row:CreateFontString(nil, "ARTWORK", "GameFontDisable")
        blurb:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
        blurb:SetWidth(CONTENT_WIDTH)
        blurb:SetJustifyH("LEFT")
        blurb:SetText(page.blurb)
        row.height = 50
        return row
    end

    local function MakeHeader(parent, title, info)
        currentSection = title
        local row = CreateFrame("Frame", nil, parent)
        row:SetSize(CONTENT_WIDTH, 24)
        local text = row:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
        text:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
        text:SetText(title)
        if info then
            CreateInfoIcon(row, title, info):SetPoint("LEFT", text, "RIGHT", 6, 0)
        end
        local div = UIK.Divider(row)
        div:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -21)
        div:SetSize(CONTENT_WIDTH, 1)
        row.height = 28
        return row
    end

    -- A plain line of text (notes, status). heightFn (optional) sizes the row from its text each layout.
    local function MakeNote(parent, text, font)
        local row = CreateFrame("Frame", nil, parent)
        row:SetSize(CONTENT_WIDTH, 22)
        local fs = row:CreateFontString(nil, "ARTWORK", font or "GameFontDisable")
        fs:SetPoint("TOPLEFT", row, "TOPLEFT", 2, -3)
        fs:SetWidth(CONTENT_WIDTH - 8)
        fs:SetJustifyH("LEFT")
        fs:SetText(text or "")
        row.text = fs
        row.height = 24
        function row:Fit()
            self.height = math.max(22, math.ceil(fs:GetStringHeight() or 14) + 10)
        end
        return row
    end

    local function MakeCheck(parent, option, label, tooltip, onChange, width, keywords)
        local check = UIK.Check(parent, label, "GameFontNormal")
        check.optionKey = option
        check:SetHitRectInsets(0, -math.min(width or 290, check.text:GetStringWidth() + 6), 0, 0)
        check:SetChecked(SpeakStone_MainDB[option] and true or false)
        check:SetScript("OnClick", function(self)
            SpeakStone_MainDB[option] = self:GetChecked() and true or false
            if onChange then onChange(SpeakStone_MainDB[option]) end
            NotifySetting(option)
            addon.RefreshSettingChecks()
        end)
        allChecks[#allChecks + 1] = check
        AttachTooltip(check, label, tooltip)
        Index(parent, label, keywords)
        return check
    end

    -- Two tick boxes side by side.
    local function MakeCheckPair(parent, leftSpec, rightSpec)
        local row = CreateFrame("Frame", nil, parent)
        row:SetSize(CONTENT_WIDTH, 24)
        local half = math.floor(CONTENT_WIDTH / 2)
        if leftSpec then
            local c = MakeCheck(row, leftSpec.option, leftSpec.label, leftSpec.tooltip, leftSpec.onChange,
                rightSpec and (half - 28) or (CONTENT_WIDTH - 40), leftSpec.keywords)
            c:SetPoint("TOPLEFT", row, "TOPLEFT", leftSpec.indent and 18 or 2, -2)
            row.left = c
        end
        if rightSpec then
            local c = MakeCheck(row, rightSpec.option, rightSpec.label, rightSpec.tooltip, rightSpec.onChange, half - 28,
                rightSpec.keywords)
            c:SetPoint("TOPLEFT", row, "TOPLEFT", half + 4, -2)
            row.right = c
        end
        row.height = 26
        return row
    end

    -- needs = { on = fn, label = "Turn on X", turnOn = fn }: while on() is false the control is greyed and a button
    -- beside it turns the other switch on.
    -- follows: the row above has the same button, so this one is only greyed.
    local function AddNeedsButton(row, needs, setEnabled, follows)
        local b = UIK.Button(row, needs.label, needs.w or 196, 20, function()
            needs.turnOn()
            addon.RefreshSettingChecks()
            RelayoutActive()
        end)
        addon.MenuFont(b.label, "GameFontHighlightSmall")
        b:SetPoint("TOPRIGHT", row, "TOPRIGHT", -2, -2)
        AttachTooltip(b, needs.label, needs.why or "This setting only takes effect when that is on.")
        local function Refresh()
            local ok = needs.on() and true or false
            setEnabled(ok)
            b:SetShown(not ok and not follows)
        end
        refreshers[#refreshers + 1] = Refresh
        Refresh()
        return b
    end

    -- One tick box that depends on another switch.
    local function MakeNeedsRow(parent, spec)
        local row = CreateFrame("Frame", nil, parent)
        row:SetSize(CONTENT_WIDTH, 24)
        local c = MakeCheck(row, spec.option, spec.label, spec.tooltip, spec.onChange, CONTENT_WIDTH - 240, spec.keywords)
        c:SetPoint("TOPLEFT", row, "TOPLEFT", spec.indent and 18 or 2, -2)
        row.check = c
        AddNeedsButton(row, spec.needs, function(ok)
            if ok then c:Enable() else c:Disable() end
        end, spec.follows)
        row.height = 26
        return row
    end

    -- One choice from a longer list: a drop-down with an arrow either side (UIK.Stepper). Arguments as MakeSegmentRow.
    local function MakeStepperRow(parent, label, options, getVal, setVal, tooltip, rightExtra, keywords)
        local row = CreateFrame("Frame", nil, parent)
        row:SetSize(CONTENT_WIDTH, 28)
        local lbl = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        lbl:SetPoint("LEFT", row, "LEFT", 2, 0)
        lbl:SetText(label)
        if tooltip then AttachTooltip(row, label, tooltip) end
        row.stepper = UIK.Stepper(row, 250, options, getVal, function(value)
            setVal(value)
            addon.RefreshSettingChecks()
            RelayoutActive()
        end)
        row.stepper:SetPoint("LEFT", row, "LEFT", LABEL_X, 0)
        if rightExtra then
            local eb = UIK.Button(row, rightExtra.label, rightExtra.w or 78, 22, rightExtra.onClick)
            eb:SetPoint("RIGHT", row, "RIGHT", -2, 0)
            if rightExtra.tooltip then AttachTooltip(eb, rightExtra.label, rightExtra.tooltip) end
            row.extraBtn = eb
        end
        refreshers[#refreshers + 1] = function() row.stepper:Refresh() end
        local words = {}
        for i, opt in ipairs(options) do words[i] = opt.label end
        Index(row, label, table.concat(words, " ") .. " " .. (keywords or ""))
        row.height = 30
        return row
    end

    -- A label, then one button per choice; the chosen one lit.
    local function MakeSegmentRow(parent, label, options, getVal, setVal, tooltip, rightExtra, keywords)
        local row = CreateFrame("Frame", nil, parent)
        row:SetSize(CONTENT_WIDTH, 28)
        local lbl = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        lbl:SetPoint("LEFT", row, "LEFT", 2, 0)
        lbl:SetText(label)
        if tooltip then AttachTooltip(row, label, tooltip) end

        local btns = {}
        local x = LABEL_X
        local words = {}
        for _, opt in ipairs(options) do
            local bw = opt.w or math.max(70, #opt.label * 7 + 22)
            local b = UIK.Button(row, opt.label, bw, 22, function()
                setVal(opt.value)
                addon.RefreshSettingChecks()
                RelayoutActive()
            end)
            b:SetPoint("LEFT", row, "LEFT", x, 0)
            b.segValue = opt.value
            if opt.tooltip then AttachTooltip(b, opt.label, opt.tooltip) end
            btns[#btns + 1] = b
            words[#words + 1] = opt.label
            x = x + bw + 4
        end
        if rightExtra then
            local eb = UIK.Button(row, rightExtra.label, rightExtra.w or 78, 22, rightExtra.onClick)
            eb:SetPoint("RIGHT", row, "RIGHT", -2, 0)
            if rightExtra.tooltip then AttachTooltip(eb, rightExtra.label, rightExtra.tooltip) end
            row.extraBtn = eb
        end
        local function Refresh()
            local cur = getVal()
            for _, b in ipairs(btns) do b:SetSelected(b.segValue == cur) end
        end
        refreshers[#refreshers + 1] = Refresh
        Refresh()
        Index(row, label, table.concat(words, " ") .. " " .. (keywords or ""))
        row.height = 30
        return row
    end

    local function MakeSliderRow(parent, spec)
        local row = CreateFrame("Frame", nil, parent)
        row:SetSize(CONTENT_WIDTH, 54)
        local slider = UIK.Slider(row, 260)
        slider:SetPoint("TOPLEFT", row, "TOPLEFT", 22, -16)
        slider:SetMinMaxValues(spec.min, spec.max)
        slider:SetValueStep(spec.step)
        slider:SetObeyStepOnDrag(true)
        slider.low:SetText(spec.low)
        slider.high:SetText(spec.high)

        local function Snap(v) return math.floor(v / spec.step + 0.5) * spec.step end
        local function Describe(v) slider.caption:SetText(spec.describe(v)) end

        local refreshingSlider = false
        slider:SetScript("OnValueChanged", function(_, value)
            if refreshingSlider then return end
            value = Snap(value)
            if spec.set then
                spec.set(value)
            else
                SpeakStone_MainDB[spec.option] = value
            end
            Describe(value)
            if spec.option then NotifySetting(spec.option) end
        end)
        local function Refresh()
            local v = spec.get and spec.get() or tonumber(SpeakStone_MainDB[spec.option]) or spec.default
            refreshingSlider = true
            slider:SetValue(v)
            refreshingSlider = false
            Describe(v)
        end
        refreshers[#refreshers + 1] = Refresh
        Refresh()
        AttachTooltip(slider, spec.title, spec.tooltip)
        if spec.needs then
            AddNeedsButton(row, spec.needs, function(ok)
                if ok then slider:Enable() else slider:Disable() end
            end)
        end
        Index(row, spec.title, spec.keywords)
        row.slider = slider
        row.height = 56
        return row
    end

    -- A row of buttons: specs = { { label, onClick, w, tooltip, selected }, ... }; an optional note after them.
    local function MakeButtonRow(parent, specs, note)
        local row = CreateFrame("Frame", nil, parent)
        row:SetSize(CONTENT_WIDTH, 28)
        local x = 2
        row.buttons = {}
        for _, spec in ipairs(specs) do
            local b = UIK.Button(row, spec.label, spec.w or 140, 22, spec.onClick)
            b:SetPoint("LEFT", row, "LEFT", x, 0)
            if spec.selected then b:SetSelected(true) end
            if spec.tooltip then AttachTooltip(b, spec.label, spec.tooltip) end
            Index(row, spec.label, spec.keywords)
            row.buttons[#row.buttons + 1] = b
            x = x + (spec.w or 140) + 8
        end
        if note then
            local fs = row:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
            fs:SetPoint("LEFT", row, "LEFT", x + 4, 0)
            fs:SetPoint("RIGHT", row, "RIGHT", -2, 0)
            fs:SetJustifyH("LEFT")
            fs:SetText(note)
            row.note = fs
        end
        row.height = 30
        return row
    end

    local MakeCard = UIK.Card

    -- Stacks the rows that are shown and returns the page's height. A row is { frame=, when=, reveal= } or a
    -- frame; a number is a gap. A row whose when() is false is hidden, unless it has reveal and a search asked
    -- to see this page's put-away rows.
    -- gap: room above it, while it is shown.
    local function LayoutRows(rows, startY)
        local y = startY or -4
        for _, item in ipairs(rows) do
            if type(item) == "number" then
                y = y - item
            else
                -- rawget: a spec is a plain table; a frame's own methods must not read as spec fields.
                local w = rawget(item, "frame") or item
                local when = rawget(item, "when")
                local shown = not when or when() or (rawget(item, "reveal") and revealPage == activePage)
                if shown then
                    y = y - (rawget(item, "gap") or 0)
                    if w.Fit then w:Fit() end
                    w:Show()
                    w:ClearAllPoints()
                    w:SetPoint("TOPLEFT", w:GetParent(), "TOPLEFT", 0, y)
                    w.ssLayoutY = -y
                    y = y - (rawget(w, "height") or 26)
                else
                    w:Hide()
                end
            end
        end
        return -y + 12
    end

    -- "The Lore pack is missing" with its link to copy: the rows show only while it is not installed.
    local function LoreMissingRows(p)
        local title, url = "SpeakStone Lore Voices", ""
        if addon.LorePackInfo then title, url = addon.LorePackInfo() end
        local head = MakeHeader(p, "Missing: the Lore pack (optional)")
        local note = MakeNote(p, "A storyteller tells the story of each zone, area, dungeon and boss when you arrive. A free download, \""
            .. title .. "\" on CurseForge; quests, books and greetings work the same without it. Ctrl+C copies the link:",
            "GameFontHighlight")
        local link = CreateFrame("Frame", nil, p)
        link:SetSize(CONTENT_WIDTH, 28)
        UIK.CopyBox(link, url, 460):SetPoint("LEFT", 2, 0)
        Index(link, "Get the Lore pack", "download install optional missing stories curseforge")
        link.height = 30
        return { frame = head, when = LoreMissing }, { frame = note, when = LoreMissing },
            { frame = link, when = LoreMissing, reveal = true }
    end

    local function FinishPage(rows)
        local page = buildingPage
        pageRows[page] = rows
        pageRelayout[page] = function() return LayoutRows(rows, -2) end
    end

    local function GoToPage(key)
        return function()
            if search:GetText() ~= "" then search:SetText("") end
            SelectPage(PageIndex(key))
        end
    end

    local function AutoOn() return SpeakStone_MainDB.autoPlayEnabled and true or false end
    local NEEDS_AUTO = {
        on = AutoOn,
        label = "Turn on Read automatically",
        why = "These choose what is read on its own, so they only matter while Read automatically is on.",
        turnOn = function() Modes.SetReading("auto") end,
    }
    -- What a page needs from the window. The pages are built by one function each, above CreateWindow.
    local kit = {
        frame = frame, UIK = UIK, Modes = Modes, refreshers = refreshers,
        NEEDS_AUTO = NEEDS_AUTO,
        NewPage = NewPage, MakePageTitle = MakePageTitle, MakeHeader = MakeHeader, MakeNote = MakeNote,
        MakeCheck = MakeCheck, MakeCheckPair = MakeCheckPair, MakeNeedsRow = MakeNeedsRow,
        MakeSegmentRow = MakeSegmentRow, MakeStepperRow = MakeStepperRow, MakeSliderRow = MakeSliderRow, MakeButtonRow = MakeButtonRow,
        MakeCard = MakeCard, LoreMissingRows = LoreMissingRows, Index = Index, FinishPage = FinishPage,
        RelayoutActive = RelayoutActive, GoToPage = GoToPage,
        -- A search can ask to see the rows a page has put away (revealPage). A page asks whether it was
        -- asked for, and drops the request once the player chooses for themselves.
        Revealed = function() return revealPage == activePage end,
        ClearReveal = function() revealPage = nil end,
    }

    -- ======================================================================
    -- Home
    -- ======================================================================
    buildingPage = PageIndex("home")
    BuildHomePage(kit)

    -- ======================================================================
    -- Reading
    -- ======================================================================
    buildingPage = PageIndex("reading")
    BuildReadingPage(kit)

    -- ======================================================================
    -- Speech bar
    -- ======================================================================
    buildingPage = PageIndex("screen")
    BuildScreenPage(kit)

    -- ======================================================================
    -- Speech bar looks
    -- ======================================================================
    buildingPage = PageIndex("barlook")
    BuildBarLookPage(kit)

    -- ======================================================================
    -- Text & highlight
    -- ======================================================================
    buildingPage = PageIndex("text")
    BuildTextPage(kit)

    -- ======================================================================
    -- Menu theme
    -- ======================================================================
    buildingPage = PageIndex("look")
    BuildLookPage(kit)

    -- ======================================================================
    -- Sound
    -- ======================================================================
    buildingPage = PageIndex("sound")
    BuildSoundPage(kit)

    -- ======================================================================
    -- Zone lore
    -- ======================================================================
    buildingPage = PageIndex("lore")
    BuildLorePage(kit)

    -- ======================================================================
    -- Controller & TV
    -- ======================================================================
    buildingPage = PageIndex("pad")
    BuildPadPage(kit)

    -- ======================================================================
    -- Voice packs
    -- ======================================================================
    buildingPage = PageIndex("packs")
    local rPackStatus = BuildPacksPage(kit)

    -- ======================================================================
    -- Help & report
    -- ======================================================================
    buildingPage = PageIndex("help")
    local rCaptureStatus = BuildHelpPage(kit)

    -- ======================================================================
    -- Advanced
    -- ======================================================================
    buildingPage = PageIndex("advanced")
    BuildAdvancedPage(kit)

    -- ----------------------------------------------------------------------
    -- Search results
    -- ----------------------------------------------------------------------
    local results = CreateFrame("Frame", nil, scroll)
    results:SetWidth(CONTENT_WIDTH)
    results:Hide()
    results.head = results:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    results.head:SetPoint("TOPLEFT", results, "TOPLEFT", 0, -2)
    results.rows = {}
    local shownMatches = {}

    local flasher = CreateFrame("Frame")
    local flashingRow
    local function Flash(row)
        if flashingRow and flashingRow ~= row and flashingRow.ssFlash then
            flashingRow.ssFlash:Hide()
        end
        flashingRow = row
        if not row.ssFlash then
            row.ssFlash = row:CreateTexture(nil, "BACKGROUND")
            row.ssFlash:SetAllPoints()
        end
        local a = addon.MenuTheme().ui.accent
        row.ssFlash:SetColorTexture(a[1], a[2], a[3], 0.28)
        row.ssFlash:SetAlpha(1)
        row.ssFlash:Show()
        local t0 = GetTime()
        flasher:SetScript("OnUpdate", function(self)
            local k = (GetTime() - t0) / 1.8
            if k >= 1 then
                row.ssFlash:Hide()
                if flashingRow == row then flashingRow = nil end
                self:SetScript("OnUpdate", nil)
            else
                row.ssFlash:SetAlpha(1 - k)
            end
        end)
    end

    local function GoTo(entry)
        search:SetText("")
        search:ClearFocus()
        SelectPage(entry.page, entry.row)
    end

    local function ShowResults(text)
        shownMatches = addon.SettingsSearchMatches(index, text)
        for _, c in ipairs(pageContents) do c:Hide() end
        results:Show()
        scroll:SetScrollChild(results)
        local n = #shownMatches
        results.head:SetText(n == 0 and "No setting matches" or (n .. (n == 1 and " setting found" or " settings found")))
        local y = -34
        for i = 1, math.min(n, 40) do
            local entry = shownMatches[i]
            local row = results.rows[i]
            if not row then
                row = CreateFrame("Button", nil, results)
                row:SetSize(CONTENT_WIDTH, 36)
                row.hl = row:CreateTexture(nil, "HIGHLIGHT")
                row.hl:SetAllPoints()
                row.label = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
                row.label:SetPoint("TOPLEFT", row, "TOPLEFT", 8, -4)
                row.where = row:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
                row.where:SetPoint("TOPLEFT", row.label, "BOTTOMLEFT", 0, -3)
                results.rows[i] = row
            end
            local hover = addon.MenuTheme().ui.hover
            row.hl:SetColorTexture(hover[1], hover[2], hover[3], hover[4] or 0.1)
            row.label:SetText(entry.label)
            row.where:SetText(PAGES[entry.page].title .. (entry.section and ("  >  " .. entry.section) or ""))
            row:SetScript("OnClick", function() GoTo(entry) end)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", results, "TOPLEFT", 0, y)
            row:Show()
            y = y - 38
        end
        for i = math.min(n, 40) + 1, #results.rows do results.rows[i]:Hide() end
        -- Rows are made here, after the window's own recolour pass: without this a new row keeps the game's
        -- white text and drop shadow, which is hard to read on the light theme (owner, 2026-12-23).
        if addon.ThemeRecolour then addon.ThemeRecolour(results) end
        results:SetHeight(-y + 10)
        UpdateScrollRange(-y + 10)
        SetScroll(0)
        crumb:SetText(">  Search")
        marker:Hide()
        for _, b in ipairs(navButtons) do b:SetSelected(false) end
        if frame.ssNav and frame.ssNav.Reset then frame.ssNav.Reset() end  -- GamepadNav sets ssNav
    end

    search:HookScript("OnTextChanged", function(self)
        local text = self:GetText() or ""
        if text:match("%S") then
            ShowResults(text)
        elseif results:IsShown() then
            SelectPage(activePage)
        end
    end)
    search:SetScript("OnEnterPressed", function(self)
        if shownMatches[1] and (self:GetText() or ""):match("%S") then
            GoTo(shownMatches[1])
        end
        self:ClearFocus()
    end)
    search:SetScript("OnEscapePressed", function(self)
        self:SetText("")
        self:ClearFocus()
    end)

    -- ----------------------------------------------------------------------
    -- Page switching
    -- ----------------------------------------------------------------------
    -- A page's rows come up one after another.
    local function Cascade(i)
        local shown = {}
        for _, item in ipairs(pageRows[i]) do
            local w = type(item) == "table" and (rawget(item, "frame") or item)
            if w and w:IsShown() then shown[#shown + 1] = w end
        end
        local STEP, EACH = 0.05, 0.5       -- shares of the whole: from one row to the next, and what each takes
        local span = 1 / (EACH + STEP * #shown)
        addon.Ease(frame, "page", 0.32, function(k)
            for n, w in ipairs(shown) do
                local t = math.max(0, math.min(1, (k / span - (n - 1) * STEP) / EACH))
                w:SetAlpha(k >= 1 and 1 or t)
                if w.ssLayoutY and w:IsShown() then
                    w:SetPoint("TOPLEFT", w:GetParent(), "TOPLEFT", 0, -w.ssLayoutY - (k >= 1 and 0 or 10 * (1 - t)))
                end
            end
        end)
    end

    SelectPage = function(i, focusRow)
        if not PAGES[i] then i = 1 end
        if i ~= activePage then revealPage = nil end
        local turned = i ~= activePage or results:IsShown()
        activePage = i
        SpeakStone_MainDB.settingsPage = PAGES[i].key
        results:Hide()
        for n, b in ipairs(navButtons) do b:SetSelected(n == i) end
        addon.StopEase(scroll, "go")
        MoveMarker(navButtons[i].navY)
        marker:Show()
        for n, c in ipairs(pageContents) do c:SetShown(n == i) end
        crumb:SetText(">  " .. PAGES[i].title)
        local content = pageContents[i]
        scroll:SetScrollChild(content)
        local h = pageRelayout[i]()
        if focusRow and not focusRow:IsShown() then
            -- A search found a row that belongs to a style not chosen: show that section anyway.
            revealPage = i
            h = pageRelayout[i]()
        end
        content:SetHeight(math.max(h, 100))
        UpdateScrollRange(h)
        if focusRow and focusRow.ssLayoutY then
            SetScroll(focusRow.ssLayoutY - 40)
            Flash(focusRow)
        else
            SetScroll(0)
        end
        if turned then Cascade(i) end
        if frame.ssNav and frame.ssNav.Reset then frame.ssNav.Reset() end  -- GamepadNav sets ssNav
    end

    function frame.SelectPageKey(key, searchText)
        if searchText and searchText ~= "" then
            search:SetText(searchText)
            return
        end
        if search:GetText() ~= "" then search:SetText("") end
        SelectPage(PageIndex(key) or 1)
    end

    -- ----------------------------------------------------------------------
    -- Status: the two buttons at the sidebar's foot, the packs page, captured text, Home's pack line
    -- ----------------------------------------------------------------------
    local function RefreshDashboard()
        -- The sidebar buttons sit on dark button fills (even on Parchment): bright accents for contrast.
        local good = "|cff7dff9b"
        local bad = "|cffff887a"

        if addon.GetInstalledAudioSummary then
            local packs, clips, quests = addon.GetInstalledAudioSummary()
            local pill, tip, packLine, ok = addon.VoicePackStatus(packs, clips, quests)
            packsPill:SetText((ok and good or bad) .. pill .. "|r")
            packsTooltip = tip
            if rPackStatus then rPackStatus.text:SetText(packLine) end
            if frame.homePacksLine then frame.homePacksLine.text:SetText("Voice packs: " .. packLine) end
        end

        if addon.HarvestCounts then
            local capturedQuests, passages, _, npcs, glines, items, pages, _, _, _, _, bugs, _, optionNPCs, unknownLines =
                addon.HarvestCounts()
            bugs = bugs or 0
            optionNPCs = optionNPCs or 0
            unknownLines = unknownLines or 0
            local function Count(n, one, many) return n .. " " .. (n == 1 and one or many) end
            local parts = {}
            if npcs > 0 then table.insert(parts, (glines == 1 and "greeting" or "greetings") .. " from " .. Count(npcs, "NPC", "NPCs")) end
            -- Windows whose speaker the client would not name (Harvester.lua RecordUnknownGossip).
            if unknownLines > 0 then table.insert(parts, Count(unknownLines, "greeting", "greetings") .. " with no NPC named") end
            if items > 0 then table.insert(parts, Count(pages, "page", "pages") .. " in " .. Count(items, "book", "books")) end
            if capturedQuests > 0 then table.insert(parts, Count(passages, "passage", "passages") .. " from " .. Count(capturedQuests, "quest", "quests")) end
            if bugs > 0 then table.insert(parts, Count(bugs, "reported line", "reported lines")) end
            -- Not in `entries`: options alone never make the store "ready to send in" (Harvester.lua HarvestEntryCount).
            if optionNPCs > 0 then table.insert(parts, "gossip choices from " .. Count(optionNPCs, "NPC", "NPCs")) end

            local entries = capturedQuests + npcs + items + bugs + unknownLines
            local headline = (glines + unknownLines) > 0 and (glines + unknownLines) or entries
            local recording = SpeakStone_MainDB.harvestEnabled
            local ready = addon.HarvestShouldSubmit and addon.HarvestShouldSubmit(entries)

            if not recording then
                capturesPill:SetText(bad .. headline .. " captured (off)|r")
            elseif ready then
                capturesPill:SetText(good .. headline .. " captured: send in|r")
            else
                capturesPill:SetText(headline .. " captured")
            end

            local summary = #parts > 0 and table.concat(parts, ", ") or "Nothing captured yet."
            if not recording then
                summary = summary .. "\nCapture is off."
            elseif ready then
                summary = summary .. "\nReady to send in."
            end
            capturesTooltip = summary .. "\nClick for Help & report."
            if rCaptureStatus then
                rCaptureStatus.text:SetText(#parts > 0 and ("Captured so far: " .. table.concat(parts, ", ") .. ".") or "Nothing captured yet.")
            end
        end
        if frame:IsShown() then RelayoutActive() end
    end

    addon.RefreshSettingsStatus = RefreshDashboard
    addon.ThemeRegister(function()
        if not frame:IsShown() then return end
        RefreshDashboard()
        RelayoutActive()        -- a theme's typeface can make a note taller
    end)

    -- Gamepad: LB / RB move between pages, the D-pad between controls.
    if addon.GamepadNav then
        addon.GamepadNav(frame, {
            prev = function() SelectPage(activePage > 1 and (activePage - 1) or #PAGES) end,
            next = function() SelectPage(activePage < #PAGES and (activePage + 1) or 1) end,
        })
    end

    frame:HookScript("OnShow", function()
        if addon.PlaceTutorial then addon.PlaceTutorial() end
        addon.RefreshSettingChecks()
        local want = frame.ssWantPage or SpeakStone_MainDB.settingsPage
        frame.ssWantPage = nil
        SelectPage(PageIndex(want) or 1)
        RefreshDashboard()
    end)
    frame:HookScript("OnHide", function()
        if search:GetText() ~= "" then search:SetText("") end
        if UIK.ClosePopupMenu then UIK.ClosePopupMenu() end
    end)

    addon.settingsWindow = frame
    return frame
end

-- From the game's own settings window to SpeakStone's.
local function OpenFromOptions()
    if not InCombatLockdown() then
        HideUIPanel(SettingsPanel)
    end
    addon:ShowSettings()
end

-- SpeakStone's page under Spoken's in the game's settings (SpokenBridge.lua), behind the Settings button on its card there.
function addon.BuildSpokenPage()
    local page = CreateFrame("Frame")
    page:Hide()
    local title = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightHuge")
    title:SetPoint("TOPLEFT", 7, -22)
    title:SetText("SpeakStone")
    local blurb = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    blurb:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -16)
    blurb:SetWidth(490)
    blurb:SetJustifyH("LEFT")
    blurb:SetSpacing(3)
    blurb:SetText("SpeakStone's settings are in its own window. Open it here, with the minimap button, or by typing |cffffd100/ss|r.")
    local button = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
    button:SetSize(200, 24)
    button:SetPoint("TOPLEFT", blurb, "BOTTOMLEFT", 0, -14)
    button:SetText("Open SpeakStone settings")
    button:SetScript("OnClick", OpenFromOptions)
    return page
end

-- Blizzard Options > AddOns doorway
function SpeakStone:CreateSettings()
    local optionsFrame = CreateFrame("Frame", nil, nil, "VerticalLayoutFrame")
    optionsFrame.spacing = 8
    local category = Settings.RegisterCanvasLayoutCategory(optionsFrame, "SpeakStone |TInterface\\AddOns\\" .. addonName .. "\\cs_icon.tga:18:18:0:0|t")
    addon.settingsCategoryID = category.ID
    Settings.RegisterAddOnCategory(category)

    local header = CreateFrame("Frame", nil, optionsFrame)
    header:SetSize(400, 50)
    local headerText = header:CreateFontString(nil, "ARTWORK", "GameFontHighlightHuge")
    headerText:SetPoint("TOPLEFT", 7, -22)
    headerText:SetText("SpeakStone")
    local divider = header:CreateTexture(nil, "ARTWORK")
    divider:SetAtlas("Options_HorizontalDivider", true)
    divider:SetPoint("BOTTOMLEFT", -50)
    header.layoutIndex = 1
    header.bottomPadding = 10

    local blurbFrame = CreateFrame("Frame", nil, optionsFrame)
    blurbFrame:SetSize(500, 40)
    blurbFrame.layoutIndex = 2
    blurbFrame.bottomPadding = 8
    local blurb = blurbFrame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    blurb:SetPoint("TOPLEFT", blurbFrame, "TOPLEFT", 7, 0)
    blurb:SetWidth(490)
    blurb:SetJustifyH("LEFT")
    blurb:SetSpacing(3)
    blurb:SetText("SpeakStone's settings, voice pack status and captured text all live in its own window.\nOpen it here, with the minimap button, or by typing |cffffd100/ss|r.")

    local openFrame = CreateFrame("Frame", nil, optionsFrame)
    openFrame:SetSize(500, 30)
    openFrame.layoutIndex = 3
    local openButton = CreateFrame("Button", nil, openFrame, "UIPanelButtonTemplate")
    openButton:SetSize(200, 24)
    openButton:SetPoint("TOPLEFT", openFrame, "TOPLEFT", 7, 0)
    openButton:SetText("Open SpeakStone settings")
    openButton:SetScript("OnClick", OpenFromOptions)

    local speechFrame = CreateFrame("Frame", nil, optionsFrame)
    speechFrame:SetSize(500, 230)
    speechFrame.layoutIndex = 4
    speechFrame.topPadding = 14
    local speechTitle = speechFrame:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    speechTitle:SetPoint("TOPLEFT", speechFrame, "TOPLEFT", 7, 0)
    speechTitle:SetText("Quick toggles")
    CreateInfoIcon(speechFrame, "Speech bar", SPEECH_FRAME_INFO):SetPoint("LEFT", speechTitle, "RIGHT", 6, 0)

    local previous = speechTitle
    for _, spec in ipairs({
        { "autoPlayEnabled", "Read automatically when a window opens" },
        { "showSpeechFrame", "Show the speech bar when you walk away" },
        { "showSubtitles", "Show subtitles instead of the speech bar" },
        { "queueQuestSpeech", "Queue quests instead of cutting in" },
        { "autoAcceptQuests", "Accept quests for me (hold Shift to skip)" },
        { "showMinimapButton", "Minimap button" },
    }) do
        local key, label = spec[1], spec[2]
        local check = CreateFrame("CheckButton", nil, speechFrame, "UICheckButtonTemplate")
        check:SetSize(26, 26)
        check:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", previous == speechTitle and -4 or 0, previous == speechTitle and -6 or 0)
        local text = check:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        text:SetPoint("LEFT", check, "RIGHT", 2, 1)
        text:SetText(label)
        check:SetHitRectInsets(0, -text:GetStringWidth() - 4, 0, 0)
        check:SetScript("OnShow", function(self) self:SetChecked(SpeakStone_MainDB[key]) end)
        check:SetScript("OnClick", function(self)
            SpeakStone_MainDB[key] = self:GetChecked() and true or false
            if addon.SpeechSettingChanged then addon.SpeechSettingChanged(key) end
            if addon.UpdateMinimapButtonVisibility then addon.UpdateMinimapButtonVisibility() end
            if addon.RefreshSettingChecks then addon.RefreshSettingChecks() end
        end)
        check:SetChecked(SpeakStone_MainDB[key])
        previous = check
    end

    optionsFrame:Layout()
end

function addon:ShowSettings()
    local frame = addon.settingsWindow or SpeakStone:CreateWindow()
    frame:Show()
end

function addon:OpenSettings()
    local frame = addon.settingsWindow or SpeakStone:CreateWindow()
    if frame:IsShown() then
        frame:Hide()
    else
        frame:Show()
    end
end


-- Open the settings window at a page (a key from addon.SETTINGS_PAGES), or with a search typed in.
function addon:OpenSettingsPage(key, searchText)
    local frame = addon.settingsWindow or SpeakStone:CreateWindow()
    if frame:IsShown() then
        frame.SelectPageKey(key, searchText)
    else
        frame.ssWantPage = key
        frame:Show()
        if searchText then frame.SelectPageKey(key, searchText) end
    end
end

-- Things the player can do from anywhere: also on the minimap button's menu (QuickSettings.lua).
function addon.StopEverything()
    local cur = addon.activeSound
    if addon.Rumble and (cur or addon.pausedSound) then addon.Rumble("stop") end
    if cur and cur.textType == "item" and addon.StopBook then
        addon.StopBook()
    elseif addon.StopCurrentSound then
        addon.StopCurrentSound()
    end
    if addon.ClearSpeechQueue then addon.ClearSpeechQueue() end
    addon.pausedSound = nil
    if addon.StopSampleLine then addon.StopSampleLine() end
    if addon.RefreshPlayLabels then pcall(addon.RefreshPlayLabels) end
end

function addon.ReplayLastLine()
    local sd = (addon.PausedSound and addon.PausedSound()) or addon.activeSound or addon.lastPlayedSound
    if sd and not sd.preview and sd.soundPath and addon.ReplaySound then
        addon.pausedSound = nil
        addon.ReplaySound(sd)
        return true
    end
    return false
end

function addon.TogglePause()
    if addon.PausedSound and addon.PausedSound() then
        return addon.ResumeSound()
    end
    return addon.PauseSound and addon.PauseSound()
end

local SLASH_HELP = {
    "|cffffd100SpeakStone|r commands:",
    "  /ss  open settings      /ss journal  every voiced line      /ss lore  the lore stories",
    "  /ss pause  pause or resume      /ss replay  the last line again      /ss stop  stop and clear the queue",
    "  /ss report  report the line playing      /ss export  copy captured text      /ss welcome  first-time setup",
    "  /ss find <words>  search the settings      /ss forget  forget heard quests      /ss whatsnew",
    "  /ss why  why the last line had no speech bar",
    "  /ss perf  switch the performance recorder on or off      /ss perf show  what it measured",
    "  /ss forget lore  tell every place's story again, as if never found",
}

SLASH_SPEAKSTONE1, SLASH_SPEAKSTONE2, SLASH_SPEAKSTONE3, SLASH_SPEAKSTONE4 = '/qr', '/questreader', '/ss', '/speakstone'
SlashCmdList.SPEAKSTONE = function(msg)
    local raw = strtrim(msg or "")
    msg = strlower(raw)
    if msg == "tutorial" or msg == "setup" or msg == "welcome" or msg == "profile" or msg == "profiles" then
        if addon.ShowTutorial then addon.ShowTutorial(1) end
        return
    elseif msg == "journal" or msg == "guide" or msg == "library" then
        if addon.OpenAudioLibrary then addon.OpenAudioLibrary() end
        return
    elseif msg == "lore" then
        if addon.LoreBookOpen then addon.LoreBookOpen() end
        return
    elseif msg == "stop" then
        addon.StopEverything()
        return
    elseif msg == "replay" or msg == "again" then
        if not addon.ReplayLastLine() then print("SpeakStone: no line to play again yet.") end
        return
    elseif msg == "pause" or msg == "resume" then
        if not addon.TogglePause() then print("SpeakStone: nothing is playing.") end
        return
    elseif msg == "report" then
        if addon.OpenReportMenu then addon.OpenReportMenu(addon.settingsWindow or UIParent) end
        return
    elseif msg == "export" then
        if addon.ShowHarvestExport then addon.ShowHarvestExport() end
        return
    elseif msg == "help" or msg == "?" then
        for _, line in ipairs(SLASH_HELP) do print(line) end
        return
    elseif msg:match("^find%s") or msg:match("^search%s") then
        addon:OpenSettingsPage(nil, raw:match("^%S+%s+(.+)$"))
        return
    elseif msg == "forget lore" then
        -- Owner 2026-12-07: "how do I reset the new zone stuff to show me it again".
        ClearFoundLore()
        return
    elseif msg == "forget" then
        if SpeakStone_MainDB and SpeakStone_MainDB.heardQuests then
            wipe(SpeakStone_MainDB.heardQuests)
        end
        print("SpeakStone: forgot which quests you have heard. They will autoplay again.")
        return
    elseif msg == "why" then
        -- Owner, 2026-12-29: "not showing the bars on auto play on quests".
        for _, line in ipairs(addon.SpeechFrameWhy()) do print("SpeakStone: " .. line) end
        return
    elseif msg:match("^perf") then
        -- Owner, 2026-12-29: "performance testing and going into dungeons / delves / bosses" (PerfLog.lua).
        if addon.PerfCommand then addon.PerfCommand(msg:match("^perf%s+(%a+)")) end
        return
    elseif msg == "packs preview" then
        -- The missing-packs window, for someone who has them all (PackReminder.lua).
        if addon.PreviewPackReminder then addon.PreviewPackReminder() end
        return
    elseif msg == "frame" then
        if addon.SpeechFramePreview then addon.SpeechFramePreview() end
        return
    elseif msg:match("^face") then
        local zoom = msg:match("^face%s+([%d%.]+)")
        if addon.SpeechFrameFace then
            local z = addon.SpeechFrameFace(tonumber(zoom))
            print(string.format("SpeakStone: head zoom %.2f (the default is 1.35; lower = closer). "
                .. "/ss frame shows your own head to try it on.", z))
        end
        return
    elseif msg == "whatsnew" or msg == "new" then
        addon.ShowWhatsNew()
        return
    end
    addon:OpenSettings()
end
