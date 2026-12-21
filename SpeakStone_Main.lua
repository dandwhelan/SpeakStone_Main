local addonName, addon = ...
-- WoW Forever reports interface numbers in the 16xxx band (Harvester.lua matches the same band). Read at run time so
-- one source tree serves both games: the Forever build only renames the saved variables and swaps the data tables.
do
    local interfaceVersion = select(4, GetBuildInfo())
    addon.IS_FOREVER = type(interfaceVersion) == "number" and interfaceVersion >= 16000 and interfaceVersion <= 16999
end

local function IsSecret(val)
    if val == nil then return false end
    if issecretvalue and issecretvalue(val) then return true end
    if SecretUtil and SecretUtil.IsSecretValue and SecretUtil.IsSecretValue(val) then return true end
    return false
end
addon.IsSecret = IsSecret
-- Silent lookups: only the minimap button needs these. On 2026-11-14 a player's CurseForge-app install arrived
-- without the bundled CallbackHandler files, so LibDataBroker failed to load and a plain LibStub() call here threw,
-- which ended this file at line 8: no pack registration, no tutorial. A missing library now costs only the button.
local LDB = LibStub("LibDataBroker-1.1", true)
local icon = LibStub("LibDBIcon-1.0", true)

-- QuestTitles.lua and QuestInfo.lua keep their per-quest values as one string per block of quest ids
-- (tools/lua_chunked.py): a table entry per quest cost 8.6 MB of the add-on's memory, the blocks about 2 MB (measured
-- 2026-12-10). This turns each block list back into a table that finds a value in its block when read, so readers
-- keep writing SpeakStone_QuestTitles[questID]. Nothing is cached here: the Journal caches what it shows and drops
-- it on close. A data file in the old plain format (no chunk size global) is left as it is.
-- Plain-text finds, not patterns: the Journal looks up every voiced quest when it groups its list, and a plain find
-- in a small block is several times faster than a pattern match.
local find, floor = string.find, math.floor
local function UnpackChunked(globalName, size, readValue)
    local blocks = _G[globalName]
    size = tonumber(size)
    if type(blocks) ~= "table" or not size then
        return
    end
    _G[globalName] = setmetatable({}, { __index = function(_, id)
        if type(id) ~= "number" or id < 0 or id % 1 ~= 0 then
            return nil
        end
        local block = blocks[floor(id / size) + 1]
        if type(block) ~= "string" or block == "" then
            return nil
        end
        local _, keyEnd = find(block, "\n[" .. id .. "]=", 1, true)
        return keyEnd and readValue(block, keyEnd + 1) or nil
    end })
end
-- A title is written "Text", with \" and \\ escaped; it ends at the first ",<newline> (titles hold no newline).
UnpackChunked("SpeakStone_QuestTitles", rawget(_G, "SpeakStone_QuestTitleChunk"), function(block, at)
    local close = find(block, "\",\n", at + 1, true)
    local title = close and block:sub(at + 1, close - 1)
    if title and find(title, "\\", 1, true) then
        title = title:gsub("\\(.)", "%1")
    end
    return title
end)
local function ReadNumber(block, at)
    return tonumber(block:match("^%d+", at))
end
UnpackChunked("SpeakStone_QuestZoneOf", rawget(_G, "SpeakStone_QuestInfoChunk"), ReadNumber)
UnpackChunked("SpeakStone_QuestGiverOf", rawget(_G, "SpeakStone_QuestInfoChunk"), ReadNumber)

-- Ogg first: new content ships as Ogg Vorbis, and where both exist the
-- smaller file is preferred.
-- Local, not a global: "SOUND_EXTENSIONS" is a name any other addon could
-- plausibly claim, and whichever loaded second would win. The audio library
-- used to be handed this list to walk itself; it shares FindSound now, which
-- is the only thing that ever needed to know the order.
local SOUND_EXTENSIONS = { ".ogg", ".wav" }

-- Sound packs (per-expansion audio, shipped as separate addons) merge their
-- duration index in here, keyed by the pack's addon name. Every lookup below
-- searches this whole table, so it does not matter how many packs are
-- installed, or whether a given one is: an absent pack just never adds an
-- entry, and the "no audio for this quest" path already used for gaps in the
-- base library covers it too. No error, no crash, just silence.
addon.soundSources = {}
-- Voice race/sex per pack, for the audio library. See RegisterSoundPack.
addon.voiceSources = {}
addon.soundSources["SpeakStone_Main"] = SpeakStoneSoundLengths

-- Anything derived from soundSources is cached, because deriving it means
-- walking every clip in every installed pack -- tens of thousands of table
-- entries with a string match each. A pack arriving later is the only thing
-- that can change the answer, so this is called from the two places that
-- register one.
local function InvalidateAudioCaches()
    addon.audioIndex = nil
    addon.audioCounts = nil
    if addon.AudioLibraryInvalidate then
        addon.AudioLibraryInvalidate()
    end
end
addon.InvalidateAudioCaches = InvalidateAudioCaches

-- Expansion packs are independent addons, and WoW gives no guarantee about
-- which of two independent addons finishes loading first. A pack that loads
-- *before* this one has nowhere to register yet, so it drops itself into a
-- plain global that exists regardless of load order; a pack that loads
-- *after* calls this function directly. Either way the pack's audio becomes
-- visible as soon as both sides have run, whichever order that happens in.
--
-- Packs call this as:
--   SpeakStone_RegisterSoundPack(addonName, ThisPackSoundLengths, ThisPackVoiceInfo)
-- The third argument is optional: the race and sex of each voice in the
-- pack, shown in the audio library. Format:
--   { races = { Hu = "Human", ... },        -- code -> display name
--     npc   = { [npcID] = "HuM", ... },     -- race code + M/F/N
--     quest = { [questID] = "HuM",          -- one voice for all three clips
--               [questID] = { d = "HuM", p = "HuM", c = "DwF" } } }
-- falling back to the pending-queue global if it is not yet defined. See
-- the example pack under packs/ for the exact two-line pattern.
function SpeakStone_RegisterSoundPack(packName, soundLengths, voiceInfo)
    if type(packName) ~= "string" or type(soundLengths) ~= "table" then
        return
    end
    -- Merge rather than replace: overwriting dropped the sounds bundled
    -- with the base addon in an earlier version of this mechanism, and
    -- breaking here meant only one pack could ever be registered.
    addon.soundSources[packName] = soundLengths
    if type(voiceInfo) == "table" then
        addon.voiceSources[packName] = voiceInfo
    end
    -- The audio library caches its index on first open, and the settings
    -- dashboard caches its clip counts. A pack arriving after either would
    -- otherwise stay invisible until reload.
    InvalidateAudioCaches()
end

-- Drain anything a pack queued before this file ran (see above).
if type(_G.SpeakStonePendingSoundPacks) == "table" then
    for _, entry in ipairs(_G.SpeakStonePendingSoundPacks) do
        SpeakStone_RegisterSoundPack(entry.name, entry.index, entry.voice)
    end
    _G.SpeakStonePendingSoundPacks = nil
end

-- Sentence start times, one table per pack (SentenceTimings.lua in the pack, written by
-- tools/build_sentence_timings.py). Registered the same way as a sound pack: directly if this file has run, else
-- through a pending global. Values stay as strings ("31,65": sentence 2 starts at 3.1 s, 3 at 6.5 s when unit = 10)
-- and are parsed only for the clip being played. A pack without the file simply has no entry.
addon.sentenceSources = {}
function SpeakStone_RegisterSentenceTimings(packName, timings, unit)
    if type(packName) ~= "string" or type(timings) ~= "table" then
        return
    end
    addon.sentenceSources[packName] = { t = timings, unit = tonumber(unit) or 100 }
end
if type(_G.SpeakStonePendingSentenceTimings) == "table" then
    for _, entry in ipairs(_G.SpeakStonePendingSentenceTimings) do
        SpeakStone_RegisterSentenceTimings(entry.name, entry.timings, entry.unit)
    end
    _G.SpeakStonePendingSentenceTimings = nil
end

-- Start times (seconds) of sentence 2, 3, ... of a clip, or nil when no installed pack has timings for it. Second
-- return: true when the clip's stage directions are read aloud by the narrator (value starts "n", e.g. "n31,65" or a
-- bare "n"; tools/build_sentence_timings.py). Those words then take time like any other; an addon older than this
-- reads the marks only and, its sentence count not matching, keeps its estimate.
function addon.SentenceTimesFor(soundFile)
    if type(soundFile) ~= "string" then
        return nil
    end
    local key = soundFile:gsub("%.%w+$", "")
    for _, source in pairs(addon.sentenceSources) do
        local raw = source.t[key]
        if type(raw) == "string" then
            local marks = {}
            for number in raw:gmatch("%d+") do
                marks[#marks + 1] = tonumber(number) / source.unit
            end
            return marks, raw:sub(1, 1) == "n"
        end
    end
    return nil
end

-- Long clips cut into chunks at sentence pauses (ClipChunks.lua in the pack, written by tools/chunk_pack_clips.py).
-- PlaySoundFile cannot start part-way into a file, so this is what lets Resume pick up near where it stopped: it
-- starts the chunk the player paused in. A chunked clip keeps its SoundLengths entry (total length) but its files are
-- <clip>_c1.ogg .. _cN.ogg. Registered like the sentence timings: directly, or through a pending global.
addon.chunkSources = {}
function SpeakStone_RegisterClipChunks(packName, chunks, unit)
    if type(packName) ~= "string" or type(chunks) ~= "table" then
        return
    end
    addon.chunkSources[packName] = { t = chunks, unit = tonumber(unit) or 100 }
end
if type(_G.SpeakStonePendingClipChunks) == "table" then
    for _, entry in ipairs(_G.SpeakStonePendingClipChunks) do
        SpeakStone_RegisterClipChunks(entry.name, entry.chunks, entry.unit)
    end
    _G.SpeakStonePendingClipChunks = nil
end

-- Chunk start times in seconds ({0, 14.6, 28.4}) of the clip at soundPath, or nil when it is a single file. Only the
-- chunk table of the pack the path points into is read: two packs could hold clips of the same name.
function addon.ClipChunkStarts(soundPath)
    if type(soundPath) ~= "string" then
        return nil
    end
    local pack = soundPath:match("[Aa]dd[Oo]ns[/\\]([^/\\]+)[/\\]")
    local source = pack and addon.chunkSources[pack]
    if not source then
        return nil
    end
    local key = (soundPath:match("[^/\\]+$") or soundPath):gsub("%.%w+$", "")
    local raw = source.t[key]
    if type(raw) ~= "string" then
        return nil
    end
    local starts = { 0 }
    for number in raw:gmatch("%d+") do
        starts[#starts + 1] = tonumber(number) / source.unit
    end
    return #starts > 1 and starts or nil
end

local function StopClipPlayer(player)
    player.stopped = true
    if player.timer then
        player.timer:Cancel()
        player.timer = nil
    end
    if player.handle then
        StopSound(player.handle)
    end
end

-- Play a clip, starting at the chunk that holds `fromSeconds` (0 or nil: the top). Returns a player, or nil when
-- nothing could start: player.handle is the sound playing now, player.offset the clip time it started at, and
-- player:Stop() stops it and every chunk still to come. A clip with no chunks is one PlaySoundFile, as before.
-- Chunks follow each other on a timer; the join sits in the middle of a sentence pause, so a frame of timer jitter
-- only nudges that pause.
function addon.PlayClip(soundPath, channel, fromSeconds)
    local starts = addon.ClipChunkStarts(soundPath)
    if not starts then
        local willPlay, handle = PlaySoundFile(soundPath, channel)
        if not (willPlay and handle) then
            return nil
        end
        return { handle = handle, offset = 0, Stop = StopClipPlayer }
    end
    local first = 1
    local from = tonumber(fromSeconds) or 0
    for i = #starts, 1, -1 do
        if from >= starts[i] then
            first = i
            break
        end
    end
    local player = { offset = starts[first], chunks = #starts, Stop = StopClipPlayer }
    local function PlayChunk(i)
        player.timer = nil
        if player.stopped then
            return false
        end
        local path = soundPath:gsub("%.(%w+)$", "_c" .. i .. ".%1")
        local willPlay, handle = PlaySoundFile(path, channel)
        if not (willPlay and handle) then
            return false
        end
        player.handle, player.chunk = handle, i
        if starts[i + 1] then
            player.timer = C_Timer.NewTimer(starts[i + 1] - starts[i], function()
                PlayChunk(i + 1)
            end)
        end
        return true
    end
    if not PlayChunk(first) then
        return nil
    end
    return player
end

-- Whether a clip reads its <stage directions> aloud (the narrator's parts stitched in, since 2026-11-04).
-- text (optional): the passage. A clip the narrator reads whole (an object's note, Forever quest 79007) reads its
-- directions too, but the pack's timings flag only stitched clips. So when the timings are unflagged and the text has
-- a direction, the clip counts as narrated if its sentence marks fit the text only with the directions read (owner's
-- screenshot, 2026-12-07: the read-along lit the note's quote while the voice was still reading the narration).
function addon.ClipNarrated(soundFile, text)
    if type(soundFile) ~= "string" then
        return false
    end
    local ok, marks, narrated = pcall(addon.SentenceTimesFor, soundFile:match("[^/\\]+$") or soundFile)
    if not ok then
        return false
    end
    if narrated == true then
        return true
    end
    if type(marks) ~= "table" or type(text) ~= "string" or not text:find("<", 1, true)
        or not (addon.SubtitleWords and addon.SubtitleSentences) then
        return false
    end
    local plain = #addon.SubtitleSentences(addon.SubtitleWords(text, false))
    local read = #addon.SubtitleSentences(addon.SubtitleWords(text, true))
    return read ~= plain and #marks == read - 1
end

-- Legacy mechanism, kept for the existing TWW language packs: explicitly
-- named OptionalDeps that this addon loads and merges itself, rather than
-- the pack registering on its own. New expansion packs should prefer
-- self-registration above; it does not require this addon to know their
-- names in advance.
local optionalSoundPacks = {
    "SpeakStone_TWW_EN",
    "SpeakStone_TWW_FR"
}

-- Default values for saved settings. SavedVariables are not populated until
-- ADDON_LOADED fires, so defaults are applied in InitializeAddonDB rather than
-- at file scope, where they would be overwritten by the saved variables file.
local defaultSettings = {
    showMinimapButton = true,
    -- The master switch. The three below are what it covers, so a player who
    -- wants narration for books but not for every passing greeting does not
    -- have to give up autoplay entirely.
    autoPlayEnabled = true,
    autoPlayQuests = true,
    autoPlayGossip = true,
    autoPlayItemText = true,
    -- Books read on to the end: opening one queues every page from page 1,
    -- and closing the window does not stop it (owner, 2026-09-28). A page
    -- turn jumps the reading to that page; /ss stop or the book's Stop
    -- button ends it.
    keepReadingBooks = true,
    -- Same for quest dialogue (owner, 2026-09-28): closing the quest window
    -- (or accepting) lets the line finish, and reopening the same quest
    -- panel while it is still playing does not restart it.
    keepReadingQuests = true,
    autoPlayInQuestMap = false,
    -- Off: Blizzard's own voice acting plays, and narration waits its turn
    -- (see autoPlayDelay). The game's voiced dialogue is the thing the player
    -- came for where it exists; SpeakStone fills the silence where it does
    -- not. Turning this on silences the game's Dialog channel instead and
    -- narrates immediately.
    -- On by default from 1.5.1, owner's call.
    muteGossip = true,
    -- Blizzard's voiced story lines don't all arrive with the quest window:
    -- a talking head, or the quest giver speaking aloud after you accept or
    -- hand in, starts whenever the server scripts it. With this on, narration
    -- that hasn't started yet waits for that line to finish, and narration
    -- already playing stops for a talking head rather than talking over it.
    -- Only matters while muteGossip is off; muted lines need no room.
    yieldToNPCVoice = true,
    -- Off by default 2026-09-12, owner's call: a quest window is often
    -- closed the moment its objective is read, but the narration itself
    -- isn't finished -- keep speaking through a closed window rather than
    -- cutting a sentence off, matching how Blizzard's own voiced dialogue
    -- behaves (it doesn't stop just because you closed the quest frame).
    stopDialogueOnClose = false,
    -- Off by default again, owner's call: new players get a quiet chat. The
    -- Helper / Tester profile and /ssdebug turn it on for bug reports.
    showDebugMessages = false,
    -- Capture quest/gossip/book text as it is encountered, so gaps in the
    -- voiced library can be filled. On by default: this is the one thing the
    -- project needs from players that nothing else can supply, it costs
    -- nothing to run, and the player's own character name is scrubbed before
    -- anything is stored. Switched off in the settings panel.
    harvestEnabled = true,
    -- Shown at the bottom of the quest window / quest log. Some players use a
    -- replacement quest UI and never want ours drawn over it.
    showQuestButton = true,
    -- Seconds to hold narration back so Blizzard's own voice line can finish
    -- first. Was hardcoded to 2; a slider is better because the right value
    -- depends on how fast the player clicks through dialogue. Only applies
    -- while those lines are audible -- see muteGossip. 1.0s from 1.5.1: 0.5
    -- started narration on top of most quest givers' greetings.
    autoPlayDelay = 1.0,
    -- The speech frame (SpeechFrame.lua): who is talking, the text, and
    -- pause/stop, shown once the dialogue window has closed (or the quest
    -- was auto-accepted) and narration is still going.
    showSpeechFrame = true,
    -- "small", "medium", "large" or "xlarge": the same frame at four scales, on
    -- top of the game's own UI scale. While TV size is in force the bar reads
    -- speechTVSize / speechTVTextSize instead (unset = the TV defaults).
    speechSize = "medium",
    speechFrameLocked = false,
    -- Scroll the text along with the voice. Off = the text stays put and the
    -- mouse wheel scrolls it.
    speechAutoScroll = true,
    -- Dialogue UI: show the quest text paragraph by paragraph as the voice
    -- reaches it. Off by default (it hides text the player may want to skim).
    syncDialogueText = false,
    -- Subtitles: the line in a small bar over the world, words typed out as the
    -- voice reaches them, the word being read in gold (Subtitles.lua). Off by
    -- default; when on, the speech frame stays away.
    -- The look of SpeakStone's own windows: "parchment", "stone" or "midnight" (Theme.lua).
    uiTheme = "stone",
    showSubtitles = false,
    -- Zone lore: a banner once per zone on entering it (ZoneLore.lua). Off by default; the Lore tab works either way.
    zoneLoreBanner = false,
    -- Lore pack (Lore.lua): narrate each zone, area and dungeon the first time you enter it, and a boss the first time
    -- you target it out of combat. On by default: installing the Lore pack is the opt-in. Without it nothing plays.
    loreNarrate = true,
    loreNarrateZones = true,
    loreNarrateAreas = true,
    loreNarrateDungeons = true,
    loreNarrateBosses = true,
    -- Tell a zone, area or dungeon's story again each time you come back to it (Lore.lua RepeatDue). Off: once.
    loreRepeat = false,
    -- Minutes after an area story before another area is told (zones, dungeons and bosses have no gap).
    loreAreaGap = 3,
    -- Living painting (owner 2026-12-08): a story's big picture drifts slowly while it plays (SpeechFrame.lua).
    loreMotion = true,
    -- Storybook plate for zones (owner 2026-12-08, a trial: "test it out for main areas like Durotar and Voidstorm"):
    -- a zone's story shows its loading screen or world map as a framed plate beside the text. Off by default. Boss
    -- and dungeon plates need no switch.
    loreZonePlate = false,
    -- The speech bar's size: "small" (580 wide, a 60 px head, three lines, never grown) or "large" (720 wide, the
    -- full head, the layout picked under Size). Small is the default since 2026-12-08 (owner: "smaller speech bar
    -- should be the new default, give users on next login or on the tutorial, the option to pick"); it was the
    -- trial switch speechSmallerTrial from 2026-12-05. A player from before keeps the bar they had (see
    -- InitializeAddonDB) and picks on the setup's "Speech bar" page. Switches live.
    speechBar = "small",
    speechFloatShade = 0.4,   -- Floating (speechBar = "float"): the shade behind the words, 0 clear to 1 dark
    -- Subtitles also over the open quest window (off: they wait until you walk away).
    subtitlesWhileOpen = false,
    -- The font the subtitles, speech frame and Guide text are read in (Fonts.lua): "default",
    -- "opendyslexic", ... and the subtitle text size.
    readingFont = "default",
    subtitleFontSize = 18,
    -- The colour of the word being read: "auto" (gold, deep red on parchment), "gold", "white", ...
    highlightColour = "auto",
    -- Subtitle bar: its own background and text colours (accessibility); "theme" follows the theme.
    subtitleBack = "theme",
    subtitleText = "theme",
    -- Blizzard's talking head: light the word being read (DialogueSync.lua). WoW Forever has no talking heads.
    talkingHeadHighlight = not addon.IS_FOREVER,
    -- A quest line that comes up in combat waits and plays when combat ends,
    -- instead of talking over the fight (or, with pauseAutoPlayInCombat, being
    -- dropped).
    waitForCombatEnd = false,
    subtitleTypeOut = true,
    -- Typed-out text appears letter by letter rather than a whole word at a
    -- time (player request, 2026-12-04). Subtitles and Dialogue UI's window.
    typeOutLetters = true,
    -- An NPC with no quests and one service option (vendor, trainer, flight
    -- master...) opens that service at once. Shift held shows the chat.
    -- skipServiceGossip on/off; serviceGossipRead: the greeting is still read
    -- as the service opens (Spoken's way, the default) or not. Player
    -- request, 2026-12-04.
    skipServiceGossip = true,
    serviceGossipRead = true,
    -- With muteGossip: the Dialog channel is muted as you right-click an NPC
    -- SpeakStone voices, so Blizzard's greeting is not heard starting.
    muteGreetingOnClick = true,
    subtitleHighlight = true,
    subtitleRows = 2,
    subtitleLocked = false,
    -- Compact four scrolling lines is the default (owner, 2026-11-22): stays
    -- compact and glides smoothly with the voice instead of growing a giant box.
    -- Matches the tutorial's "Let me play (use defaults)" choices so a new
    -- player who skips the tutorial gets the exact same recommended set.
    -- Defaults only fill unset keys: existing players keep what they have.
    speechCompact = true,
    -- The speech bar fades and glides in, fades out, and fades each new line in
    -- (SpeechFrame.lua). Player request 2026-12-04.
    speechAnimate = true,
    -- 1 = Normal; settings offer Max 3, Fast 1.6, Slow 0.6.
    speechAnimSpeed = 1,
    speechFitText = false,
    speechTVAlways = false,
    speechTVOnPad = true,
    speechCombat = "show",
    speechHideOnTaxi = false,
    controllerRumble = true,
    controllerShowLegend = true,
    -- On by default (2026-11-14, was off): a new quest line waits its turn behind
    -- the one being read instead of cutting it off. The speech frame shows "1/2"
    -- and a Next button.
    queueQuestSpeech = true,
    -- With Spoken installed (retail), lines play through Spoken's player and narrator (SpokenBridge.lua).
    playThroughSpoken = true,
    -- Off by default: accepting a quest is the player's decision. Shift held
    -- while the quest opens skips it for that quest.
    autoAcceptQuests = false,
    -- Autoplay stays quiet in combat and/or inside instances. Off by default
    -- so nothing changes for anyone who has not asked for it. Manual plays
    -- (the button, the keybind) still work.
    pauseAutoPlayInCombat = false,
    pauseAutoPlayInInstances = false,
    -- Autoplay skips quest text already heard once (any character on the
    -- account). Off by default. Read Quest still plays it.
    skipHeardQuests = false,
    -- Lower music and ambience while narration plays, by duckAmount (0-1).
    -- WoW has no per-sound volume, so this is the way to make narration
    -- stand out without touching the player's master volume.
    duckOtherSounds = false,
    duckAmount = 0.7,
    -- A small muted-speaker icon on the quest window when the passage on
    -- screen has no voice yet.
    showMissingVoiceIcon = true,
    -- A play button beside each quest in Kaliel's Tracker's list (KalielsTracker.lua).
    showKTTrackerButton = true,
    -- A 4 x 3 guide grid while the speech bar, subtitles or lore banner is dragged, snapping to its lines (UIKit.lua).
    dragGrid = true,
    -- Its look (Settings > Advanced): columns across, rows down, line width in pixels, and a colour key
    -- (addon.GridColours, or "custom" with dragGridColourCustom).
    dragGridCols = 4,
    dragGridRows = 3,
    dragGridWidth = 2,
    dragGridColour = "white",
    -- Optional Report button on the speech frame and quest window to flag a
    -- line (wrong voice, audio glitch, pronunciation) into your capture export.
    showReportButton = false,
    -- A small report flag in the top-right corner of Dialogue UI's window, on
    -- a voiced quest or greeting (DialogueUIVoice.lua). Owner, 2026-11-06.
    showDialogueReportFlag = true,
    -- SpeakStone's theme follows Dialogue UI's Brown / Dark when that addon
    -- is installed (Theme.lua). Picking a theme by hand turns this off.
    followDialogueUITheme = true,
    -- While a line is read, the paragraphs (or, in the Lore Book, the
    -- sentences) not being read are drawn dimmer.
    fadeOtherParagraphs = true,
    -- The speech frame shows the NPC as a moving 3D head that talks with the
    -- voice (SpeechFrame.lua); off: the still picture in a thin ring. Off by
    -- default (owner, 2026-11-07); the tutorial's look page offers both.
    speechPortrait3D = false,
}

-- Autoplay for one kind of text. The master switch gates all three, so
-- turning autoplay off still means off; each kind then has its own say.
-- Nil-safe on the sub-keys so a saved-variables file written before they
-- existed reads as "on" rather than silently disabling narration.
local function AutoPlayAllowed(kind)
    if not SpeakStone_MainDB or not SpeakStone_MainDB.autoPlayEnabled then
        return false
    end
    -- "Wait for combat to end" holds the line instead (ScheduleSound), so it
    -- is not dropped here.
    if SpeakStone_MainDB.pauseAutoPlayInCombat and not SpeakStone_MainDB.waitForCombatEnd
        and ((InCombatLockdown and InCombatLockdown()) or UnitAffectingCombat("player")) then
        return false
    end
    if SpeakStone_MainDB.pauseAutoPlayInInstances and IsInInstance and IsInInstance() then
        return false
    end
    return SpeakStone_MainDB[kind] ~= false
end
addon.AutoPlayAllowed = AutoPlayAllowed

-- Defined at the bottom of the file, alongside the rest of the CVar
-- handling. Declared here so everything in between can reach them, and so
-- they stop being globals -- "MuteDialogChannel" is not a name this addon
-- has any claim to.
local MuteDialogChannel, UnmuteDialogChannel

local function DebugPrint(...)
    if SpeakStone_MainDB and SpeakStone_MainDB.showDebugMessages then
        print(...)
    end
end
addon.DebugPrint = DebugPrint

-- /ssdebug: how long a handler took, printed when it is long enough to feel (owner, 2026-11-19: "the game
-- stuttered and it took a while for the ui to open"). Costs two clock reads when debug is off.
local SLOW_MS = 5
function addon.Timed(label, fn, ...)
    if not (debugprofilestop and SpeakStone_MainDB and SpeakStone_MainDB.showDebugMessages) then
        return fn(...)
    end
    local started = debugprofilestop()
    fn(...)
    local ms = debugprofilestop() - started
    if ms >= SLOW_MS then
        print(string.format("|cff33ff99SpeakStone:|r %s took %.0f ms", label, ms))
    end
end

-- Applying defaults is idempotent, and both this file and the settings panel
-- want it done before they read anything. Their ADDON_LOADED handlers run in
-- no guaranteed order -- EventUtil's frame registered for the event long
-- before ours did -- so the settings panel calls this itself rather than
-- assuming it has already run. Whichever gets there first does the work; the
-- second call finds every key present and changes nothing.
local dbInitialized = false

local function InitializeAddonDB()
    if dbInitialized then return end
    dbInitialized = true
    SpeakStone_MainDB = SpeakStone_MainDB or {}
    -- Nothing saved yet means this is the first time the addon has run on
    -- this account. The tutorial only applies its default profile then.
    addon.isFreshInstall = next(SpeakStone_MainDB) == nil
    SpeakStone_MainDB.minimapButton = SpeakStone_MainDB.minimapButton or { hide = false }
    SpeakStone_MainDB.minimapIconPosition = SpeakStone_MainDB.minimapIconPosition or {}

    -- The speech bar's size became a setting with small as the default (2026-12-08). A player from before keeps
    -- the bar they had: the large one, or the small one if they ticked the trial. Before the defaults, which would
    -- otherwise hand them "small".
    if not addon.isFreshInstall and SpeakStone_MainDB.speechBar == nil then
        SpeakStone_MainDB.speechBar = SpeakStone_MainDB.speechSmallerTrial == true and "small" or "large"
    end
    SpeakStone_MainDB.speechSmallerTrial = nil

    for option, default in pairs(defaultSettings) do
        if SpeakStone_MainDB[option] == nil then
            SpeakStone_MainDB[option] = default
        end
    end

    -- One-time migration: the autoplay delay's default used to be 2s, which
    -- in practice was long enough that it read as "autoplay doesn't work"
    -- rather than "autoplay is waiting." Anyone still sitting on that old
    -- default (never having moved the slider off it) gets carried to the new
    -- 0.5s default. Guarded so it only ever fires once, and never touches a
    -- value the player deliberately set to 2.
    if not SpeakStone_MainDB.migratedAutoPlayDelayV2 then
        SpeakStone_MainDB.migratedAutoPlayDelayV2 = true
        if SpeakStone_MainDB.autoPlayDelay == 2 then
            SpeakStone_MainDB.autoPlayDelay = 0.5
        end
    end
    -- And again when the default went from 0.5s to 1.0s, so Blizzard's own
    -- greeting gets room by default. Same rule: only the old default moves.
    if not SpeakStone_MainDB.migratedAutoPlayDelayV3 then
        SpeakStone_MainDB.migratedAutoPlayDelayV3 = true
        if SpeakStone_MainDB.autoPlayDelay == 0.5 then
            SpeakStone_MainDB.autoPlayDelay = 1.0
        end
    end

    SpeakStone_MainDB.IsPaused = false
    SpeakStone_MainDB.IsSoundPaused = false

    -- Lists, so not in defaultSettings (a shared default table would be
    -- written into by every change). See the favourites block further down.
    SpeakStone_MainDB.favourites = SpeakStone_MainDB.favourites or {}
    SpeakStone_MainDB.recentClips = SpeakStone_MainDB.recentClips or {}
    SpeakStone_MainDB.heardQuests = SpeakStone_MainDB.heardQuests or {}
    SpeakStone_MainDB.zoneLoreHeard = SpeakStone_MainDB.zoneLoreHeard or {}
    SpeakStone_MainDB.loreFound = SpeakStone_MainDB.loreFound or {}

    -- Fold in anything from the older stores (the standalone Harvester addon,
    -- and the missingCaptures table this addon used before capture was built
    -- in). Runs after the defaults above so the store it writes into exists.
    if addon.HarvestMigrate then
        addon.HarvestMigrate()
    end
end

-- SetCVar writes through to the client's config file, so a session that ended
-- while narration had the Dialog channel muted -- a crash, or a disconnect
-- between the mute and the unmute -- comes back with the player's dialogue
-- still silent and nothing on screen to explain it. The volume that was
-- muted over is saved to disk at the same time, so this can put it back.
-- Never restores a zero: that is the state being rescued from.
local function RestoreStrandedDialogVolume()
    -- Called straight after InitializeAddonDB, so the store is there -- but
    -- the read below used to be guarded and the write beside it was not,
    -- which is the wrong way round for a function whose whole job is to run
    -- before anything else has touched the volume.
    if not SpeakStone_MainDB then return end
    local saved = SpeakStone_MainDB.savedDialogVolume
    SpeakStone_MainDB.savedDialogVolume = nil
    local level = tonumber(saved)
    if level and level > 0 then
        -- The number that was validated, not the raw saved value: a store
        -- written by an older build holds a string, and "0.5abc" reaching the
        -- CVar is not something to find out about at the client's discretion.
        SetCVar("Sound_DialogVolume", level)
        DebugPrint("SpeakStone: restored the dialogue volume left muted by the last session.")
    end
end
addon.EnsureDB = InitializeAddonDB

-- Create the LDB launcher
local speakStoneLauncher = LDB and LDB:NewDataObject("SpeakStone_Main", {
    type = "launcher",
    -- Named with the extension on purpose. An extensionless texture path
    -- resolves to .blp first, and the old cs_icon.blp has been removed in
    -- favour of a TGA, which is the other format WoW loads and the only one
    -- of the two this project can author.
    icon = "Interface\\AddOns\\" .. addonName .. "\\cs_icon.tga",
    -- Left: Settings (Shift: the last line again). Right: the player menu (QuickSettings.lua: playback, two quick
    -- switches, the Journal, Report). Middle: pause / resume. Export and debug messages live on Settings' Help page.
    OnClick = function(frame, button)
        if button == "LeftButton" then
            if IsShiftKeyDown and IsShiftKeyDown() and addon.ReplayLastLine then
                if not addon.ReplayLastLine() then print("|cff33ff99SpeakStone:|r no line to play again yet.") end
            else
                addon:OpenSettings()
            end
        elseif button == "RightButton" then
            if addon.ShowPlayerMenu then
                addon.ShowPlayerMenu(frame)
            else
                addon:OpenSettings()
            end
        elseif button == "MiddleButton" then
            if addon.TogglePause and not addon.TogglePause() then
                print("|cff33ff99SpeakStone:|r nothing is playing.")
            end
        end
    end,
    OnTooltipShow = function(tooltip)
        tooltip:AddLine("SpeakStone")
        local paused = addon.PausedSound and addon.PausedSound()
        local cur = addon.activeSound
        local sd = paused or (cur and cur.isPlaying and not cur.preview and cur)
        if sd then
            tooltip:AddLine((paused and "Paused: " or "Playing: ") .. tostring(sd.title or sd.npcName or "a line"), 0.2, 1, 0.2)
        end
        tooltip:AddLine("|cffffffffClick:|r Settings", 1, 1, 1)
        tooltip:AddLine("|cffffffffShift-click:|r Replay the last line", 1, 1, 1)
        tooltip:AddLine("|cffffffffRight-click:|r Playback, quick switches, Journal", 1, 1, 1)
        tooltip:AddLine("|cffffffffMiddle-click:|r Pause / resume", 1, 1, 1)
    end,
})

local function UpdateMinimapButtonVisibility()
    if not icon then return end
    -- LibDBIcon reads its own hide flag out of this table on register and on
    -- profile refresh. Setting only showMinimapButton left the two disagreeing,
    -- so the button came back on the next login after being hidden.
    SpeakStone_MainDB.minimapButton = SpeakStone_MainDB.minimapButton or {}
    SpeakStone_MainDB.minimapButton.hide = not SpeakStone_MainDB.showMinimapButton
    if SpeakStone_MainDB.showMinimapButton then
        icon:Show("SpeakStone_Main")
        C_Timer.After(0.1, function()
            local minimapButton = icon:GetMinimapButton("SpeakStone_Main")
            if minimapButton and SpeakStone_MainDB.minimapIconPosition.point then
                minimapButton:ClearAllPoints()
                minimapButton:SetPoint(
                    SpeakStone_MainDB.minimapIconPosition.point,
                    Minimap,
                    SpeakStone_MainDB.minimapIconPosition.relPoint,
                    SpeakStone_MainDB.minimapIconPosition.x,
                    SpeakStone_MainDB.minimapIconPosition.y
                )
            end
        end)
    else
        icon:Hide("SpeakStone_Main")
    end
end
addon.UpdateMinimapButtonVisibility = UpdateMinimapButtonVisibility

-- Defined further down, next to the pack-loading it does; declared here so
-- the PLAYER_LOGIN handler below closes over the local rather than looking
-- for a global that no longer exists.
local DetectSoundPacks
local PromptForAudioPacksIfMissing

-- Create a frame to listen for the ADDON_LOADED event
local loadingFrame = CreateFrame("Frame")
loadingFrame:RegisterEvent("ADDON_LOADED")
loadingFrame:RegisterEvent("PLAYER_LOGIN")
loadingFrame:SetScript("OnEvent", function(self, event, loadedAddonName)
    if event == "ADDON_LOADED" and loadedAddonName == addonName then
        InitializeAddonDB()
        RestoreStrandedDialogVolume()
        if addon.RestoreStrandedDuckVolumes then addon.RestoreStrandedDuckVolumes() end
        if speakStoneLauncher and icon then
            SpeakStone_MainDB.minimapButton = SpeakStone_MainDB.minimapButton or {}
            SpeakStone_MainDB.minimapButton.hide = not SpeakStone_MainDB.showMinimapButton
            icon:Register("SpeakStone_Main", speakStoneLauncher, SpeakStone_MainDB.minimapButton)
            C_Timer.After(0.5, function()
                UpdateMinimapButtonVisibility()
                local minimapButton = icon:GetMinimapButton("SpeakStone_Main")
                if minimapButton then
                    minimapButton:HookScript("OnDragStop", function()
                        local point, _, relPoint, x, y = minimapButton:GetPoint()
                        SpeakStone_MainDB.minimapIconPosition = {
                            point = point,
                            relPoint = relPoint,
                            x = x,
                            y = y
                        }
                    end)
                end
            end)
        else
            print("|cff33ff99SpeakStone:|r the minimap button is unavailable because a bundled library did not load. "
                .. "Everything else works; reinstalling SpeakStone restores the button.")
        end
        loadingFrame:UnregisterEvent("ADDON_LOADED")
    elseif event == "PLAYER_LOGIN" then
        -- All addons should now be loaded, call DetectSoundPacks safely here
        DetectSoundPacks()
        -- Delayed so late self-registering packs have arrived first.
        -- First start gets the tutorial, whose audio-pack page replaces the
        -- separate popup.
        C_Timer.After(3, function()
            if addon.MaybeShowTutorial and addon.MaybeShowTutorial() then
                return
            end
            C_Timer.After(2, PromptForAudioPacksIfMissing)
        end)
        -- Held back so it is not lost in the wall of text every other addon
        -- prints at login.
        if addon.HarvestRemindIfLarge then
            C_Timer.After(10, addon.HarvestRemindIfLarge)
        end
        -- Both events this frame exists for have now fired once, and neither
        -- fires again in a way this addon cares about.
        loadingFrame:UnregisterEvent("PLAYER_LOGIN")
    end
end)
-- Quest frame buttons are created from InitializeQuestFrameButtons on
-- ADDON_LOADED. Creating them at file scope as well produced a second,
-- identical button stacked on the first under the same global name.
local questButtonFrame = CreateFrame("Frame")
questButtonFrame:RegisterEvent("ADDON_LOADED")

-- Kept so the settings toggle can show and hide them after creation.
local function GetCurrentSound()
    return addon.activeSound
end
addon.GetCurrentSound = GetCurrentSound

local REPORT_REASONS = {
    { key = "wrong_voice", label = "Wrong voice / sex" },
    { key = "bad_take", label = "Audio glitch / bad take" },
    { key = "mispronounced", label = "Wrong pronunciation" },
    { key = "cut_off", label = "Cut off / too long" },
    { key = "wrong_text", label = "Text doesn't match" },
    { key = "other", label = "Other issue" },
}
addon.REPORT_REASONS = REPORT_REASONS

function addon.GetReportableSound()
    if addon.activeSound and not addon.activeSound.preview then
        return addon.activeSound
    end
    if addon.lastPlayedSound and not addon.lastPlayedSound.preview then
        return addon.lastPlayedSound
    end
    if QuestFrame and QuestFrame:IsVisible() then
        local qid = GetQuestID()
        local ptype = nil
        if QuestFrameDetailPanel and QuestFrameDetailPanel:IsVisible() then ptype = "description"
        elseif QuestFrameProgressPanel and QuestFrameProgressPanel:IsVisible() then ptype = "progress"
        elseif QuestFrameRewardPanel and QuestFrameRewardPanel:IsVisible() then ptype = "completion"
        end
        if not IsSecret(qid) and type(qid) == "number" and qid > 0 and ptype then
            local sf = addon.QuestClipFor and addon.QuestClipFor(qid, ptype)
            if sf then
                local text, title
                if addon.CaptureQuestText then text, title = addon.CaptureQuestText(qid, ptype) end
                local line = {
                    questID = qid,
                    textType = ptype,
                    soundFile = sf,
                    text = text,
                    title = title,
                }
                line.npcGUID, line.npcName, line.npcID = addon.QuestSpeaker(qid, ptype)
                return line
            end
        end
    end
    return nil
end

function addon.OpenReportMenu(owner, sd)
    sd = sd or addon.GetReportableSound()
    if not sd or not sd.soundFile then
        print("|cffffd100SpeakStone:|r No voiced line is playing or active to report.")
        return
    end
    local function DoReport(reasonKey, reasonLabel)
        if addon.HarvestRecordBug and addon.HarvestRecordBug(sd, reasonKey) then
            print("|cffffd100SpeakStone:|r Reported |cff00ccff" .. tostring(sd.soundFile) .. "|r (" .. reasonLabel .. ") -- added to your capture export (/ssharvest export).")
            if addon.RefreshSettingsStatus then addon.RefreshSettingsStatus() end
        else
            print("|cffffd100SpeakStone:|r Already reported |cff00ccff" .. tostring(sd.soundFile) .. "|r (" .. reasonLabel .. ").")
        end
    end
    if MenuUtil and MenuUtil.CreateContextMenu then
        MenuUtil.CreateContextMenu(owner, function(_, root)
            root:CreateTitle("Report line: " .. tostring(sd.soundFile))
            for _, r in ipairs(REPORT_REASONS) do
                root:CreateButton(r.label, function()
                    DoReport(r.key, r.label)
                end)
            end
        end)
    else
        DoReport("reported", "Reported")
    end
end

addon.questButtons = {}

local function UpdateQuestButtonVisibility()
    local show = SpeakStone_MainDB.showQuestButton
    for _, button in ipairs(addon.questButtons) do
        if show then button:Show() else button:Hide() end
    end
    if addon.UpdateGossipButton then addon.UpdateGossipButton() end
    if addon.questReportButton then
        if SpeakStone_MainDB.showReportButton then
            addon.questReportButton:Show()
        else
            addon.questReportButton:Hide()
        end
    end
    if addon.questLogButton then
        if QuestMapFrame and QuestMapFrame.DetailsFrame and QuestMapFrame.DetailsFrame.BackButton then
            addon.questLogButton:SetFrameLevel(QuestMapFrame.DetailsFrame.BackButton:GetFrameLevel() + 1)
            addon.questLogButton:ClearAllPoints()
            addon.questLogButton:SetPoint("LEFT", QuestMapFrame.DetailsFrame.BackButton, "RIGHT", 6, 0)
        end
        addon.RefreshQuestPlayButtons()
    end
end
addon.UpdateQuestButtonVisibility = UpdateQuestButtonVisibility

-- "playing" / "paused" when that quest's line is, else nil (Read Quest and the quest log's Play button).
function addon.QuestPlayState(questID)
    if not questID then
        return nil
    end
    local cur = addon.activeSound
    if cur and cur.questID == questID and cur.isPlaying then
        return "playing"
    end
    if addon.PausedSound and addon.PausedSound(questID) then
        return "paused"
    end
    return nil
end

local PLAY_STATE_LABELS = { playing = "Pause", paused = "Resume" }
function addon.RefreshQuestPlayButtons()
    if addon.questFrameButton then
        local state = addon.QuestPlayState(GetQuestID())
        addon.questFrameButton:SetText(PLAY_STATE_LABELS[state] or "Read Quest")
    end
    if addon.questLogButton then
        local qid = (C_QuestLog and C_QuestLog.GetSelectedQuest and C_QuestLog.GetSelectedQuest()) or GetQuestID()
        local state = addon.QuestPlayState(qid)
        addon.questLogButton:SetText(PLAY_STATE_LABELS[state] or "Play")
        if addon.questLogStop then
            addon.questLogStop:SetShown(state ~= nil and addon.questLogButton:IsShown())
        end
    end
end

-- The quest giver window's passage, from whichever panel is up.
local function QuestFramePassage()
    if QuestFrameDetailPanel and QuestFrameDetailPanel:IsVisible() then return "description" end
    if QuestFrameProgressPanel and QuestFrameProgressPanel:IsVisible() then return "progress" end
    if QuestFrameRewardPanel and QuestFrameRewardPanel:IsVisible() then return "completion" end
    return nil
end

-- --------------------------------------------------------------------------
-- Play buttons (Read Quest, the quest log's Play, the book and gossip Play):
-- one tooltip that says what the button does and what state things are in,
-- and right-click to turn autoplay for that kind of text on or off. The idea
-- is Dialogue UI's play button's; the code is ours.
-- --------------------------------------------------------------------------
local AUTOPLAY_KINDS = {
    quest = { key = "autoPlayQuests", noun = "quests" },
    gossip = { key = "autoPlayGossip", noun = "NPC greetings" },
    book = { key = "autoPlayItemText", noun = "books" },
}

local function AutoPlayOn(kind)
    return SpeakStone_MainDB.autoPlayEnabled and SpeakStone_MainDB[AUTOPLAY_KINDS[kind].key] ~= false
end

-- Off turns off this kind only; on also turns the master switch on, or the
-- kind's own switch would do nothing.
local function ToggleAutoPlay(kind)
    local key = AUTOPLAY_KINDS[kind].key
    if AutoPlayOn(kind) then
        SpeakStone_MainDB[key] = false
    else
        SpeakStone_MainDB.autoPlayEnabled = true
        SpeakStone_MainDB[key] = true
    end
    if addon.RefreshSettingChecks then
        addon.RefreshSettingChecks()
    end
    print("|cffffd100SpeakStone:|r autoplay for " .. AUTOPLAY_KINDS[kind].noun .. " "
        .. (AutoPlayOn(kind) and "|cff19ff19on|r" or "|cffff2020off|r"))
end

local function ShowPlayTooltip(button, spec)
    GameTooltip:SetOwner(button, "ANCHOR_TOP")
    local title = spec.title
    local key = spec.binding and GetBindingKey and GetBindingKey(spec.binding)
    if key then
        title = title .. " |cffffd100(" .. key .. ")|r"
    end
    GameTooltip:AddLine(title, 1, 1, 1)
    local on = AutoPlayOn(spec.kind)
    GameTooltip:AddDoubleLine("Autoplay " .. AUTOPLAY_KINDS[spec.kind].noun, on and "On" or "Off",
        1, 1, 1, on and 0.1 or 1, on and 1 or 0.13, on and 0.1 or 0.13)
    local voiced
    if spec.voiced then
        local ok, result = pcall(spec.voiced)
        voiced = ok and result
    end
    if voiced == true then
        GameTooltip:AddLine("SpeakStone has a voice for this text.", 1, 0.82, 0)
    elseif voiced == false then
        GameTooltip:AddLine("No voice for this text yet.", 1, 0.13, 0.13)
    end
    GameTooltip:AddLine(spec.hint or "Left-click: read it from the top.", 0.7, 0.7, 0.7)
    GameTooltip:AddLine("Right-click: turn autoplay for " .. AUTOPLAY_KINDS[spec.kind].noun .. " on or off.", 0.7, 0.7, 0.7)
    GameTooltip:Show()
end

-- spec: kind ("quest" | "gossip" | "book"), title, onClick(button), and
-- optionally binding (a Bindings.xml name), voiced() -> true / false / nil, hint.
function addon.SetUpPlayButton(button, spec)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:SetScript("OnClick", function(self, mouseButton)
        if mouseButton == "RightButton" then
            ToggleAutoPlay(spec.kind)
        else
            spec.onClick(self)
        end
        if self:IsMouseOver() then
            ShowPlayTooltip(self, spec)
        end
    end)
    button:HookScript("OnEnter", function(self) ShowPlayTooltip(self, spec) end)
    button:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

local function InitializeQuestFrameButtons()
    -- Create the button for the QuestFrame
    local questFrameButton = CreateFrame("Button", "SpeakStoneButtonFrame", QuestFrame, "UIPanelButtonTemplate")
    questFrameButton:SetSize(90, 21)
    questFrameButton:SetText("Read Quest")
    questFrameButton:SetPoint("BOTTOMRIGHT", QuestFrame, "BOTTOMRIGHT", -120, 4)

    addon.SetUpPlayButton(questFrameButton, {
        kind = "quest", title = "Read Quest", binding = "PLAYACTIVEQUEST",
        hint = "Left-click: read it; while it reads, pause and resume. Shift-click: from the top.",
        onClick = function()
            local state = addon.QuestPlayState(GetQuestID())
            if IsShiftKeyDown() or not state then
                PlayQuestAudio(nil, true)
            elseif state == "playing" then
                addon.PauseSound()
            else
                addon.ResumeSound()
            end
        end,
        voiced = function()
            local passage = QuestFramePassage()
            if not passage then return nil end
            return addon.QuestClipFor(GetQuestID(), passage) ~= nil
        end,
    })
    table.insert(addon.questButtons, questFrameButton)

    local questReportButton = CreateFrame("Button", "SpeakStoneReportButtonFrame", QuestFrame, "UIPanelButtonTemplate")
    questReportButton:SetSize(58, 21)
    questReportButton:SetText("Report")
    questReportButton:SetPoint("RIGHT", questFrameButton, "LEFT", -4, 0)
    questReportButton:SetScript("OnClick", function(self)
        addon.OpenReportMenu(self)
    end)
    questReportButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Report this voice line", 1, 0.82, 0)
        GameTooltip:AddLine("Flag a wrong voice, audio glitch or pronunciation issue. Added to your capture export.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    questReportButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
    addon.questReportButton = questReportButton

    -- Create the button for the Quest Log (QuestMapFrame)
    if QuestMapFrame and QuestMapFrame.DetailsFrame then
        local questLogButton = CreateFrame("Button", "QuestLogReaderButtonFrame", QuestMapFrame.DetailsFrame, "UIPanelButtonTemplate")
        questLogButton:SetSize(75, 22)
        questLogButton:SetText("Play")
        if QuestMapFrame.DetailsFrame.BackButton then
            questLogButton:SetFrameLevel(QuestMapFrame.DetailsFrame.BackButton:GetFrameLevel() + 1)
            questLogButton:SetPoint("LEFT", QuestMapFrame.DetailsFrame.BackButton, "RIGHT", 6, 0)
            questLogButton:SetHeight(QuestMapFrame.DetailsFrame.BackButton:GetHeight() or 22)
        else
            questLogButton:SetFrameLevel(QuestMapFrame.DetailsFrame:GetFrameLevel() + 10)
            questLogButton:SetPoint("TOPLEFT", QuestMapFrame.DetailsFrame, "TOPLEFT", 105, -10)
        end

        local function SelectedQuest()
            return (C_QuestLog and C_QuestLog.GetSelectedQuest and C_QuestLog.GetSelectedQuest()) or GetQuestID()
        end
        addon.SetUpPlayButton(questLogButton, {
            kind = "quest", title = "Read the quest description",
            hint = "Left-click: play, pause, resume. Shift-click: from the top.",
            onClick = function()
                local state = addon.QuestPlayState(SelectedQuest())
                if IsShiftKeyDown() or not state then
                    -- The log's selected quest, not GetQuestID(): with a quest giver's window open too, that is the giver's.
                    PlayQuestAudio("description", true, SelectedQuest())
                elseif state == "playing" then
                    addon.PauseSound()
                else
                    addon.ResumeSound()
                end
            end,
            voiced = function() return addon.QuestClipFor(SelectedQuest(), "description") ~= nil end,
        })
        table.insert(addon.questButtons, questLogButton)
        addon.questLogButton = questLogButton

        -- Stop, beside it while this quest is playing or paused (Play became Play / Pause / Resume).
        local questLogStop = CreateFrame("Button", "QuestLogReaderStopFrame", QuestMapFrame.DetailsFrame, "UIPanelButtonTemplate")
        questLogStop:SetSize(50, questLogButton:GetHeight() or 22)
        questLogStop:SetText("Stop")
        questLogStop:SetPoint("LEFT", questLogButton, "RIGHT", 4, 0)
        questLogStop:SetFrameLevel(questLogButton:GetFrameLevel())
        -- addon.StopCurrentSound: the local of that name is defined further down the file, so it is not in scope here.
        questLogStop:SetScript("OnClick", function() addon.StopCurrentSound() addon.RefreshPlayLabels() end)
        questLogStop:Hide()
        addon.questLogStop = questLogStop

        QuestMapFrame.DetailsFrame:HookScript("OnShow", function()
            if addon.questLogButton and QuestMapFrame.DetailsFrame.BackButton then
                addon.questLogButton:SetFrameLevel(QuestMapFrame.DetailsFrame.BackButton:GetFrameLevel() + 1)
                addon.questLogButton:ClearAllPoints()
                addon.questLogButton:SetPoint("LEFT", QuestMapFrame.DetailsFrame.BackButton, "RIGHT", 6, 0)
            end
            if UpdateQuestButtonVisibility then UpdateQuestButtonVisibility() end
        end)
    end
    addon.questFrameButton = questFrameButton
    -- Read Quest's label (Read Quest / Pause / Resume) follows the quest on screen.
    for _, panel in ipairs({ QuestFrame, QuestFrameDetailPanel, QuestFrameProgressPanel, QuestFrameRewardPanel }) do
        if panel and panel.HookScript then
            panel:HookScript("OnShow", function() addon.RefreshQuestPlayButtons() end)
        end
    end

    UpdateQuestButtonVisibility()
    if addon.InitMissingVoiceIcons then addon.InitMissingVoiceIcons() end
    if addon.InitGossipButton then addon.InitGossipButton() end
end

-- --------------------------------------------------------------------------
-- Missing-voice icon (showMissingVoiceIcon): a muted speaker beside Read
-- Quest when the passage on screen has no clip in any installed pack.
-- --------------------------------------------------------------------------
local MISSING_ICON = "Interface\\Common\\VoiceChat-Muted"
local missingIcons = {}

local function MakeMissingIcon(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(20, 20)
    b:SetNormalTexture(MISSING_ICON)
    b:GetNormalTexture():SetVertexColor(0.75, 0.75, 0.75)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("No voice yet", 1, 0.82, 0)
        GameTooltip:AddLine("SpeakStone has no recording of this text. With capture on, it has been "
            .. "saved for you: export it from /ss and send it in at speakstone.beanw.co.uk "
            .. "so it can be voiced.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:Hide()
    return b
end

local function ShowIfMissing(icon, questID, textType)
    if not icon then return end
    local hasClip = false
    if not IsSecret(questID) and type(questID) == "number" and questID > 0 and textType then
        hasClip = (addon.QuestClipFor and addon.QuestClipFor(questID, textType)) ~= nil
    end
    local show = SpeakStone_MainDB and SpeakStone_MainDB.showMissingVoiceIcon ~= false
        and not IsSecret(questID) and type(questID) == "number" and questID > 0 and textType
        and not hasClip
    icon:SetShown(show and true or false)
end

function addon.UpdateMissingVoiceIcons()
    if QuestFrame and QuestFrame:IsVisible() then
        if missingIcons.quest then
            missingIcons.quest:ClearAllPoints()
            local anchor = (addon.questReportButton and addon.questReportButton:IsShown()) and addon.questReportButton or addon.questFrameButton
            missingIcons.quest:SetPoint("RIGHT", anchor, "LEFT", -4, 0)
        end
        ShowIfMissing(missingIcons.quest, GetQuestID(), QuestFramePassage())
    elseif missingIcons.quest then
        missingIcons.quest:Hide()
    end
    if missingIcons.log then
        local questID = QuestMapFrame and QuestMapFrame.DetailsFrame and QuestMapFrame.DetailsFrame:IsVisible()
            and C_QuestLog and C_QuestLog.GetSelectedQuest and C_QuestLog.GetSelectedQuest()
        ShowIfMissing(missingIcons.log, questID, questID and "description")
    end
end

-- Panels are shown by Blizzard's own event handlers, which may run after
-- ours, so the check waits a frame.
local function QueueMissingVoiceUpdate()
    C_Timer.After(0, addon.UpdateMissingVoiceIcons)
end

function addon.InitMissingVoiceIcons()
    if missingIcons.quest then return end
    if addon.questFrameButton then
        missingIcons.quest = MakeMissingIcon(QuestFrame)
        missingIcons.quest:SetPoint("RIGHT", addon.questFrameButton, "LEFT", -4, 0)
        for _, panel in ipairs({ QuestFrameDetailPanel, QuestFrameProgressPanel, QuestFrameRewardPanel }) do
            if panel then panel:HookScript("OnShow", QueueMissingVoiceUpdate) end
        end
        QuestFrame:HookScript("OnShow", QueueMissingVoiceUpdate)
    end
    if addon.questLogButton then
        missingIcons.log = MakeMissingIcon(QuestMapFrame.DetailsFrame)
        missingIcons.log:SetPoint("LEFT", addon.questLogButton, "RIGHT", 4, 0)
        QuestMapFrame.DetailsFrame:HookScript("OnShow", QueueMissingVoiceUpdate)
        if QuestMapFrame_ShowQuestDetails then
            hooksecurefunc("QuestMapFrame_ShowQuestDetails", QueueMissingVoiceUpdate)
        end
    end
end

questButtonFrame:SetScript("OnEvent", function(self, event, loadedAddonName)
    if loadedAddonName == addonName then
        InitializeQuestFrameButtons()
        questButtonFrame:UnregisterEvent("ADDON_LOADED")
    end
end)

-- Slash command to toggle minimap button
SLASH_SPEAKSTONETOGGLE1, SLASH_SPEAKSTONETOGGLE2 = '/qrtoggle', '/sstoggle'
SlashCmdList["SPEAKSTONETOGGLE"] = function()
    SpeakStone_MainDB.showMinimapButton = not SpeakStone_MainDB.showMinimapButton
    UpdateMinimapButtonVisibility()
    print("SpeakStone minimap button: " .. (SpeakStone_MainDB.showMinimapButton and "|cff00ff00shown|r" or "|cffff0000hidden|r"))
end

-- Load one of the legacy named packs and hand back its duration table, along
-- with the folder name the client knows it by -- which is what the sound
-- paths are built from, so it is taken from the client rather than assumed to
-- match the name we asked for.
local function LoadSoundPackIfAvailable(packName)
    local name, _, _, loadable = C_AddOns.GetAddOnInfo(packName)
    if not name or not loadable then
        return nil
    end
    if not C_AddOns.IsAddOnLoaded(packName) and not C_AddOns.LoadAddOn(packName) then
        return nil
    end
    return _G[packName], name
end

-- addon.soundSources is initialised at file scope, above, so it exists
-- before ADDON_LOADED fires and a pack that self-registers early has
-- somewhere to land.
addon.activeSound = nil
-- Quest audio the player has encountered that no installed pack provides.
addon.reportedMissing = {}
-- The passage type of the last quest panel seen. Declared here, empty, so the
-- "Read Quest" button has something valid to fall back on before any quest
-- panel has been shown. It used to be assigned from an out-of-scope variable
-- at the bottom of the file, which made it nil and turned a click with no
-- panel open into a "concatenate a nil value" error.
local lastTextType = ""

-- Everything derived from the installed packs, from one walk over them.
--
-- Walking every clip in every pack is the single most expensive thing this
-- addon does -- around 34,000 clips with today's packs and growing with every
-- expansion -- and it was being done twice over: once here for the settings
-- dashboard's counts, and again in QuestAudioLibraryUI's own index for the
-- library list, each with its own string match per clip. Both answers come
-- out of the same pass now, and both are dropped together when a pack
-- registers. The two used to derive the quest count with slightly different
-- patterns, so the dashboard and the library could disagree about how many
-- quests were voiced; sharing the pass makes that impossible.
-- A quest's clip types ({ description = true, completion = true }) as one table shared by every quest with the
-- same set: only a handful of sets exist, and a table per quest was 4.6 MB of the Journal's index (2026-12-10).
-- Never written to after the index is built; SharedTypes returns the set with one more type, not a changed one.
local NO_TYPES = {}
local typeSets = {}
-- set -> passage -> the set with it added: made once, so the walk over every clip allocates nothing here.
local typeNext = setmetatable({}, { __mode = "k" })
local function SharedTypes(types, passage)
    if types[passage] then
        return types
    end
    local known = typeNext[types]
    local hit = known and known[passage]
    if hit then
        return hit
    end
    if not known then
        known = {}
        typeNext[types] = known
    end
    local names = { passage }
    for name in pairs(types) do
        names[#names + 1] = name
    end
    table.sort(names)
    local key = table.concat(names, " ")
    local set = typeSets[key]
    if not set then
        set = {}
        for _, name in ipairs(names) do
            set[name] = true
        end
        typeSets[key] = set
    end
    known[passage] = set
    return set
end

-- A quest's index entry: { id = <questID> } and nothing else of its own. Its pack and clip types (entry.pack,
-- entry.types) are read through a metatable shared by every quest with the same pack and types, about a hundred of
-- them in all. A table with three fields of its own took 216 bytes, one with one field 96: 34k quests, 4 MB less
-- while the Journal is open (2026-12-10). Readers write entry.pack / entry.types as before; nothing writes them.
local entryMetas = {}
local function QuestMeta(packName, types)
    local byTypes = entryMetas[packName]
    if not byTypes then
        byTypes = {}
        entryMetas[packName] = byTypes
    end
    local meta = byTypes[types]
    if not meta then
        meta = { __index = { pack = packName, types = types } }
        byTypes[types] = meta
    end
    return meta
end

-- A greeting's index row: npcID and soundFile of its own, variant and pack through a shared metatable (as quest entries:
-- two fields of its own are 136 bytes, four were 216; 17k rows).
local function GossipRow(npcID, variant, soundFile, packName)
    local key = "g" .. tostring(variant)
    local byVariant = entryMetas[packName]
    if not byVariant then
        byVariant = {}
        entryMetas[packName] = byVariant
    end
    local meta = byVariant[key]
    if not meta then
        meta = { __index = { variant = variant, pack = packName } }
        byVariant[key] = meta
    end
    return setmetatable({ npcID = npcID, soundFile = soundFile }, meta)
end

local function BuildAudioIndex()
    local index = addon.audioIndex
    if index then return index end

    local packs, clips = {}, 0
    local quests, questCount = {}, 0
    -- One row per gossip clip rather than grouped by NPC like quests are --
    -- the Audio Library shows these as a flat browsable list, not a
    -- per-NPC set of buttons, since a gossip NPC can have anywhere from one
    -- to several variants and a fixed three-button row layout does not
    -- generalize to that.
    local gossip, gossipNPCCount = {}, 0
    local gossipNPCSeen = {}
    -- Suppressed clips are correctly voiced and browsable in the Audio
    -- Library, but never autoplay -- see PlayGossipAudio. That cost is
    -- invisible by design (an NPC that never speaks looks no different from
    -- one nobody captured yet), so the settings dashboard surfaces the count
    -- rather than leaving it to be noticed as silence in-game.
    local gossipSuppressedClips = 0
    -- Books (owner, 2026-09-28: a Books tab in the Audio Library that plays
    -- whole books or single pages). Book clips are "<name>_page<n>.<ext>",
    -- where <name> is "item<ID>", "item_<title>", "<title>" or
    -- "<title>_<first words of page 1>"; grouped here by <name>.
    local books, bookByBase = {}, {}
    for packName, soundLengths in pairs(addon.soundSources or {}) do
        if type(soundLengths) == "table" then
            local packClips = 0
            for soundFile in pairs(soundLengths) do
                packClips = packClips + 1
                -- "<questID>_<passage>.<ext>". Gossip clips are named
                -- "npc<id>_gossip<n>...", so they never match this pattern.
                local questID, passage = soundFile:match("^(%d+)_(%a+)%.")
                local id = questID and tonumber(questID)
                if id then
                    local entry = quests[id]
                    if not entry then
                        entry = setmetatable({ id = id }, QuestMeta(packName, NO_TYPES))
                        quests[id] = entry
                        questCount = questCount + 1
                    end
                    -- A new clip type moves the entry to the shared metatable for its pack and the larger set.
                    local shared = getmetatable(entry).__index
                    local types = SharedTypes(shared.types, passage)
                    if types ~= shared.types then
                        setmetatable(entry, QuestMeta(shared.pack, types))
                    end
                else
                    -- Gossip filenames start with "npc", so the quest
                    -- pattern above never matches them and we land here.
                    -- (Until 2026-09-13 this branch sat inside the
                    -- "if questID" block, so it could never run and the
                    -- Gossip tab was always empty.)
                    local npcIDStr, variantStr = soundFile:match("^npc(%d+)_gossip(%d+)%.")
                    if npcIDStr then
                        local npcID = tonumber(npcIDStr)
                        table.insert(gossip, GossipRow(npcID, tonumber(variantStr), soundFile, packName))
                        if not gossipNPCSeen[npcID] then
                            gossipNPCSeen[npcID] = true
                            gossipNPCCount = gossipNPCCount + 1
                        end
                        -- Text-matched NPCs are not suppressed: their
                        -- clips play whenever the live line matches.
                        if addon.GossipClipAutoplayState(npcID) == "suppressed" then
                            gossipSuppressedClips = gossipSuppressedClips + 1
                        end
                    else
                        local bookBase, pageStr = soundFile:match("^(.-)_page(%d+)%.")
                        if bookBase then
                            local book = bookByBase[bookBase]
                            if not book then
                                book = { base = bookBase, pages = {}, pageSeen = {} }
                                bookByBase[bookBase] = book
                                table.insert(books, book)
                            end
                            local page = tonumber(pageStr)
                            if not book.pageSeen[page] then
                                book.pageSeen[page] = true
                                table.insert(book.pages, page)
                            end
                        end
                    end
                end
            end
            if packClips > 0 then
                table.insert(packs, { name = packName, clips = packClips })
                clips = clips + packClips
            end
        end
    end
    table.sort(packs, function(a, b) return a.name < b.name end)
    table.sort(gossip, function(a, b)
        if a.npcID == b.npcID then return a.variant < b.variant end
        return a.npcID < b.npcID
    end)

    for _, book in ipairs(books) do
        table.sort(book.pages)
        book.pageSeen = nil
    end
    table.sort(books, function(a, b) return a.base < b.base end)

    index = {
        books = books,
        packs = packs, clips = clips,
        quests = quests, questCount = questCount,
        gossip = gossip, gossipNPCCount = gossipNPCCount,
        gossipSuppressedClips = gossipSuppressedClips,
    }
    addon.audioIndex = index
    return index
end
addon.GetAudioIndex = BuildAudioIndex

-- The Audio Library owns the full index only while it is open. Holding it
-- for the session cost ~35,000 quest rows (two tables and a string each)
-- plus a row per gossip clip -- most of the addon's memory, measured
-- 2026-09-24 at 26 MB for the base addon -- for a window most players
-- open rarely. The library calls this when it closes.
function addon.ReleaseAudioIndex()
    addon.audioIndex = nil
end

-- Counts only, for the settings dashboard. Same walk and same patterns as
-- BuildAudioIndex so the two can never disagree, but nothing per quest
-- survives it: the quest-ID set is local and goes when this returns, and
-- only the handful of numbers is kept.
local function CountAudio()
    if addon.audioIndex then
        local index = addon.audioIndex
        return index.packs, index.clips, index.questCount, index.gossipSuppressedClips
    end
    if addon.audioCounts then
        local c = addon.audioCounts
        return c.packs, c.clips, c.questCount, c.gossipSuppressedClips
    end
    local packs, clips = {}, 0
    local questSeen, questCount = {}, 0
    local suppressed = 0
    for packName, soundLengths in pairs(addon.soundSources or {}) do
        if type(soundLengths) == "table" then
            local packClips = 0
            for soundFile in pairs(soundLengths) do
                packClips = packClips + 1
                local questID = soundFile:match("^(%d+)_%a+%.")
                local id = questID and tonumber(questID)
                if id then
                    if not questSeen[id] then
                        questSeen[id] = true
                        questCount = questCount + 1
                    end
                else
                    local npcIDStr = soundFile:match("^npc(%d+)_gossip%d+%.")
                    if npcIDStr and addon.GossipClipAutoplayState(tonumber(npcIDStr)) == "suppressed" then
                        suppressed = suppressed + 1
                    end
                end
            end
            if packClips > 0 then
                table.insert(packs, { name = packName, clips = packClips })
                clips = clips + packClips
            end
        end
    end
    table.sort(packs, function(a, b) return a.name < b.name end)
    addon.audioCounts = {
        packs = packs, clips = clips, questCount = questCount,
        gossipSuppressedClips = suppressed,
    }
    return packs, clips, questCount, suppressed
end

-- How much audio is actually installed, and where it came from. The settings
-- panel shows this: "no audio for this quest" and "no packs installed at all"
-- look identical from the player's side otherwise.
function addon.GetInstalledAudioSummary()
    local packs, clips, questCount = CountAudio()
    return packs, clips, questCount
end

-- See the comment on gossipSuppressedClips above: this number only grows,
-- silently, as more gossip gets captured for NPCs already on the dynamic
-- list. The settings dashboard surfaces it so growth is visible.
function addon.GetSuppressedGossipCount()
    return (select(4, CountAudio()))
end

-- Function to detect available sound packs
function DetectSoundPacks()
    local registered = false

    for _, depName in ipairs(optionalSoundPacks) do
        -- LoadSoundPackIfAvailable asks the client whether the pack is
        -- loadable itself; asking here as well meant two GetAddOnInfo calls
        -- per pack for one answer.
        local pack, name = LoadSoundPackIfAvailable(depName)
        if pack then
            -- Merge rather than replace: overwriting dropped the sounds
            -- bundled with the base addon, and breaking here meant only
            -- one language pack could ever be active at a time.
            addon.soundSources[name or depName] = pack
            registered = true
        end
    end

    -- Once, after the loop. Invalidating per pack threw away an index that
    -- the next pack in the same loop would only have had to rebuild.
    if registered then
        InvalidateAudioCaches()
    end
end

-- Nudge players with no audio pack installed towards CurseForge. Only the
-- base addon's own entry in soundSources means no pack registered, whether
-- by self-registration or the legacy OptionalDeps load above.
local function HasAnyAudioPack()
    for packName in pairs(addon.soundSources) do
        -- The base add-on's own entry is keyed "SpeakStone_Main" in both games; Forever's folder name is another, so
        -- a Forever player with no packs was never told (2026-12-21).
        if packName ~= addonName and packName ~= "SpeakStone_Main" then
            return true
        end
    end
    return false
end

local AUDIO_PACK_PROMPT_TEXT = "SpeakStone works better with the audio packs installed.\n\n"
    .. "Please look on CurseForge to get the Audio packs. They are always being updated and improved."
addon.AUDIO_PACK_EXTRA_NOTE = ""

-- WoW cannot open a browser, so the link sits in a pre-selected edit box
-- the player can Ctrl+C.
local CURSEFORGE_URL = "https://www.curseforge.com/members/dandwhelan/projects"
local FOREVER_PACK3_URL = "https://www.curseforge.com/wow/addons/speakstone-forever-audio-pack-3"

StaticPopupDialogs["SPEAKSTONE_AUDIO_PACK_PROMPT"] = {
    text = AUDIO_PACK_PROMPT_TEXT .. "\n\nPress Ctrl+C to copy the link:",
    button1 = OKAY,
    hasEditBox = true,
    editBoxWidth = 320,
    OnShow = function(self)
        local editBox = self.editBox or self.EditBox or _G[self:GetName() .. "EditBox"]
        if editBox then
            editBox:SetText(CURSEFORGE_URL)
            editBox:HighlightText()
            editBox:SetFocus()
        end
    end,
    EditBoxOnEnterPressed = function(editBox)
        editBox:GetParent():Hide()
    end,
    EditBoxOnEscapePressed = function(editBox)
        editBox:GetParent():Hide()
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

local NEW_AUDIO_PACK_PROMPT_TEXT = "A new audio pack is available!\n\n"
    .. "SpeakStone Forever Quest Voices - Audio Pack 3 has been released. "
    .. "Please install it from CurseForge to hear the latest voiced quests and every book and letter (books moved there)."

StaticPopupDialogs["SPEAKSTONE_NEW_AUDIO_PACK_PROMPT"] = {
    text = NEW_AUDIO_PACK_PROMPT_TEXT .. "\n\nPress Ctrl+C to copy the link:",
    button1 = OKAY,
    hasEditBox = true,
    editBoxWidth = 320,
    OnShow = function(self)
        local editBox = self.editBox or self.EditBox or _G[self:GetName() .. "EditBox"]
        if editBox then
            editBox:SetText(FOREVER_PACK3_URL)
            editBox:HighlightText()
            editBox:SetFocus()
        end
    end,
    EditBoxOnEnterPressed = function(editBox)
        editBox:GetParent():Hide()
    end,
    EditBoxOnEscapePressed = function(editBox)
        editBox:GetParent():Hide()
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

-- The Lore pack (owner 2026-12-10: "lore isnt essential but alert players just the one of the new addon and say what
-- it does"): told once ever (lorePackNewsShown), only to a player without it, retail and Forever alike. Public wording.
local function LorePackName()
    return addon.IS_FOREVER and "SpeakStone_Forever_Pack_Lore" or "SpeakStone_Pack_Lore"
end
-- Its name and page on CurseForge, for every place that says it is missing (settings, Journal, welcome window).
function addon.LorePackInfo()
    if addon.IS_FOREVER then
        return "SpeakStone Forever Lore Voices", "https://www.curseforge.com/wow/addons/speakstone-forever-lore-voices"
    end
    return "SpeakStone Lore Voices", "https://www.curseforge.com/wow/addons/speakstone-lore-voices"
end
function addon.HasLorePack()
    return (addon.soundSources and addon.soundSources[LorePackName()] ~= nil) or false
end

local LORE_PACK_NEWS_TEXT = "New optional extra: the SpeakStone Lore pack\n\n"
    .. "A storyteller tells the story of each zone, area, dungeon and boss the first time you arrive, and the Journal's "
    .. "Lore book plays any story again.\n\n"
    .. "Choose which stories play in Settings > Zone lore: switch Zones, Areas, Dungeons and Bosses on or off, "
    .. "and set the gap between area stories.\n\n"
    .. "Install \"%s\" from CurseForge if you'd like it; SpeakStone works just the same without it."

StaticPopupDialogs["SPEAKSTONE_LORE_PACK_NEWS"] = {
    text = LORE_PACK_NEWS_TEXT .. "\n\nPress Ctrl+C to copy the link:",
    button1 = OKAY,
    hasEditBox = true,
    editBoxWidth = 360,
    OnShow = function(self)
        local editBox = self.editBox or self.EditBox or _G[self:GetName() .. "EditBox"]
        if editBox then
            local _, url = addon.LorePackInfo()
            editBox:SetText(url)
            editBox:HighlightText()
            editBox:SetFocus()
        end
    end,
    EditBoxOnEnterPressed = function(editBox) editBox:GetParent():Hide() end,
    EditBoxOnEscapePressed = function(editBox) editBox:GetParent():Hide() end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

-- Returns true when it showed the popup. A player who has the pack never sees it, and the flag is saved so a later
-- uninstall does not bring it up either.
local function ShowLorePackNewsOnce()
    if SpeakStone_MainDB.lorePackNewsShown then return false end
    if addon.HasLorePack() then
        SpeakStone_MainDB.lorePackNewsShown = true
        return false
    end
    SpeakStone_MainDB.lorePackNewsShown = true
    local title, url = addon.LorePackInfo()
    print("|cff33ff99SpeakStone:|r New optional extra: the Lore pack, a told story for each zone, area, dungeon and "
        .. "boss when you arrive (turn each kind on or off in Settings > Zone lore). Install \"" .. title
        .. "\" from CurseForge: " .. url)
    StaticPopup_Show("SPEAKSTONE_LORE_PACK_NEWS", title)
    return true
end
addon.ShowLorePackNewsOnce = ShowLorePackNewsOnce

-- One-off news (owner, 2026-11-29), RETAIL ONLY (owner: Forever players don't need it): players missing a Gossip &
-- Book Voices (Chatter) part are told which, and hear about the SpeakStone Worker app, downloaded from the SpeakStone
-- site (owner: "direct people to the SpeakStone site"). Shown once ever (newsChatter3WorkerShown), never on the same
-- login as another SpeakStone popup. Public wording: no AI / generated / clone.
local WORKER_URL = "https://speakstone.beanw.co.uk"
local CHATTER_PARTS = { "Chatter_Part1", "Chatter_Part2", "Chatter_Part3" }

local function MissingChatterParts()
    if addon.IS_FOREVER then return {} end
    local missing = {}
    for _, short in ipairs(CHATTER_PARTS) do
        if not (addon.soundSources and addon.soundSources["SpeakStone_Pack_" .. short]) then
            missing[#missing + 1] = "Part " .. short:match("%d+$")
        end
    end
    return missing
end
addon.MissingChatterParts = MissingChatterParts

-- Every item is a bullet (owner, 2026-11-29: the new-pack line had none).
local WORKER_NEWS_TEXT = "- New: the free SpeakStone Worker app (Windows and Linux), from the SpeakStone website. "
    .. "It keeps your SpeakStone add-ons up to date by itself.\n\n"
    .. "- It sends the quest, gossip and book text you capture, and the lines you report, to the SpeakStone "
    .. "website for you: no more copy and paste.\n\n"
    .. "- Optional: lend your graphics card while your PC is idle to make batches of new voice lines for "
    .. "everyone. Off unless you switch it on."

function addon.BuildNewsText(missingChatter)
    -- Owner's thank-you (2026-11-29), in public wording (voice lines, never "generated").
    local text = "SpeakStone news\n\n"
        .. "Thank you to every player who has sent in game text over the past couple of months: we have now reached "
        .. "11,000 new submissions, which is really impressive. The more the community (you!) sends in, the better "
        .. "the add-on gets for everybody. SpeakStone now has 450 hours of voice lines.\n\n"
    if missingChatter and #missingChatter > 0 then
        text = text .. "- New voice pack: SpeakStone Gossip & Book Voices - Part 3. You are missing Gossip & Book Voices "
            .. table.concat(missingChatter, ", ") .. ". "
            .. "Install from CurseForge (search SpeakStone) to hear more NPC greetings and books.\n\n"
    end
    return text .. WORKER_NEWS_TEXT
end

StaticPopupDialogs["SPEAKSTONE_NEWS_CHATTER3_WORKER"] = {
    text = "%s\n\nPress Ctrl+C to copy the SpeakStone website link (the Worker download is there):",
    button1 = OKAY,
    hasEditBox = true,
    editBoxWidth = 360,
    OnShow = function(self)
        local editBox = self.editBox or self.EditBox or _G[self:GetName() .. "EditBox"]
        if editBox then
            editBox:SetText(WORKER_URL)
            editBox:HighlightText()
            editBox:SetFocus()
        end
    end,
    EditBoxOnEnterPressed = function(editBox) editBox:GetParent():Hide() end,
    EditBoxOnEscapePressed = function(editBox) editBox:GetParent():Hide() end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

local function ShowNewsOnce()
    if addon.IS_FOREVER or SpeakStone_MainDB.newsChatter3WorkerShown then return false end
    SpeakStone_MainDB.newsChatter3WorkerShown = true
    local missing = MissingChatterParts()
    if #missing > 0 then
        print("|cff33ff99SpeakStone:|r New voice pack: Gossip & Book Voices - Part 3. Missing: "
            .. table.concat(missing, ", ") .. ". " .. CURSEFORGE_URL)
    end
    print("|cff33ff99SpeakStone:|r SpeakStone Worker app (keeps the add-ons up to date, sends captured text): download it from " .. WORKER_URL)
    StaticPopup_Show("SPEAKSTONE_NEWS_CHATTER3_WORKER", addon.BuildNewsText(missing))
    return true
end
addon.ShowNewsOnce = ShowNewsOnce

-- Shown once ever: the flag is saved the first time the prompt appears. Returns true when it showed a popup (or when
-- there are no packs at all: the news names packs, so it waits until some are installed).
local function PromptForAudioPacksCore()
    -- Case 1: No audio packs installed at all
    if not HasAnyAudioPack() then
        if not SpeakStone_MainDB.audioPackPromptShown then
            SpeakStone_MainDB.audioPackPromptShown = true
            print("|cff33ff99SpeakStone:|r " .. AUDIO_PACK_PROMPT_TEXT:gsub("\n\n", " "))
            print("|cff33ff99SpeakStone:|r " .. CURSEFORGE_URL)
            StaticPopup_Show("SPEAKSTONE_AUDIO_PACK_PROMPT")
        end
        return true
    end

    -- Case 2: Forever player is missing Audio Pack 3
    if addon.IS_FOREVER then
        local hasPack3 = addon.soundSources and addon.soundSources["SpeakStone_Forever_Audio_Pack3"] ~= nil
        if not hasPack3 then
            if not SpeakStone_MainDB.audioPack3BooksPromptShown then
                SpeakStone_MainDB.audioPack3BooksPromptShown = true
                print("|cff33ff99SpeakStone:|r " .. NEW_AUDIO_PACK_PROMPT_TEXT:gsub("\n\n", " "))
                print("|cff33ff99SpeakStone:|r " .. FOREVER_PACK3_URL)
                StaticPopup_Show("SPEAKSTONE_NEW_AUDIO_PACK_PROMPT")
                return true
            end
        else
            SpeakStone_MainDB.audioPack3BooksPromptShown = true
        end
    end

    -- Case 3: the optional Lore pack, told once to a player without it.
    return ShowLorePackNewsOnce()
end

-- At most one SpeakStone popup per login; the news waits for a login with none.
function PromptForAudioPacksIfMissing()
    if not SpeakStone_MainDB then
        return
    end
    if not PromptForAudioPacksCore() then
        ShowNewsOnce()
    end
end
addon.PromptForAudioPacksIfMissing = PromptForAudioPacksIfMissing   -- tests/lua/news_popup_test.lua

-- Tell the speech frame (SpeechFrame.lua) about a clip. An error in there
-- is reported but never stops playback itself.
-- --------------------------------------------------------------------------
-- Lowering other sounds while narration plays (duckOtherSounds)
--
-- Same rescue as the Dialog mute: the volumes are written to disk while they
-- are lowered, so a crash mid-line doesn't leave the player's music quiet.
-- --------------------------------------------------------------------------
local DUCK_CVARS = { "Sound_MusicVolume", "Sound_AmbienceVolume" }
local duckedVolumes -- cvar -> { original = n, lowered = n }

local function DuckOtherSounds()
    if duckedVolumes or not SpeakStone_MainDB or not SpeakStone_MainDB.duckOtherSounds then
        return
    end
    local amount = tonumber(SpeakStone_MainDB.duckAmount) or 0.7
    amount = math.max(0, math.min(1, amount))
    duckedVolumes = {}
    local saved = {}
    for _, cvar in ipairs(DUCK_CVARS) do
        local original = tonumber(GetCVar(cvar))
        if original and original > 0 then
            local lowered = original * (1 - amount)
            duckedVolumes[cvar] = { original = original, lowered = lowered }
            saved[cvar] = original
            SetCVar(cvar, lowered)
        end
    end
    SpeakStone_MainDB.savedDuckVolumes = saved
end

-- Unconditional, like UnmuteDialogChannel: the option can be switched off
-- while a line is playing.
local function RestoreDuckedSounds()
    if duckedVolumes then
        for cvar, v in pairs(duckedVolumes) do
            -- The player moved the slider themselves while it was lowered:
            -- their new value wins.
            local now = tonumber(GetCVar(cvar))
            if not now or math.abs(now - v.lowered) < 0.01 then
                SetCVar(cvar, v.original)
            end
        end
        duckedVolumes = nil
    end
    if SpeakStone_MainDB then
        SpeakStone_MainDB.savedDuckVolumes = nil
    end
end

function addon.RestoreStrandedDuckVolumes()
    if not SpeakStone_MainDB then return end
    local saved = SpeakStone_MainDB.savedDuckVolumes
    SpeakStone_MainDB.savedDuckVolumes = nil
    if type(saved) ~= "table" then return end
    for _, cvar in ipairs(DUCK_CVARS) do
        local level = tonumber(saved[cvar])
        if level and level > 0 then
            SetCVar(cvar, level)
        end
    end
end

-- --------------------------------------------------------------------------
-- Favourites, recently played and already-heard quests
--
-- An "item key" names what the Audio Library shows as one row:
--   "q:<questID>"            a quest (all three of its clips)
--   "g:<npcID>:<variant>"    one gossip clip
--   "b:<book base>"          a book (all its pages)
-- --------------------------------------------------------------------------
local RECENT_MAX = 50

function addon.ClipItemKey(soundFile)
    if type(soundFile) ~= "string" then return nil end
    -- A both-sex NPC's second take ("<clip>_f" / "<clip>_m") and a per-NPC take ("<clip>_npc<id>") are the same
    -- line: one key for all. So is a quest passage's second text ("<clip>_t<k>", QuestTextTakeSuffix).
    local base = soundFile:gsub("%.%a+$", ""):gsub("_npc%d+$", ""):gsub("_[mf]$", ""):gsub("_pf$", ""):gsub("_t%d+$", "")
    local questID = base:match("^(%d+)_%a+$")
    if questID then return "q:" .. questID end
    local npcID, variant = base:match("^npc(%d+)_gossip(%d+)$")
    if npcID then return "g:" .. npcID .. ":" .. variant end
    local book = base:match("^(.-)_page%d+$")
    if book and book ~= "" then return "b:" .. book end
    return nil
end

local function IndexOf(list, value)
    for i, v in ipairs(list) do
        if v == value then return i end
    end
    return nil
end

function addon.IsFavourite(key)
    local list = SpeakStone_MainDB and SpeakStone_MainDB.favourites
    return key and list and IndexOf(list, key) ~= nil or false
end

-- Returns the new state.
function addon.ToggleFavourite(key)
    if not key or not SpeakStone_MainDB then return false end
    local list = SpeakStone_MainDB.favourites
    local i = IndexOf(list, key)
    if i then
        table.remove(list, i)
    else
        table.insert(list, 1, key)
    end
    if addon.FavouritesChanged then addon.FavouritesChanged() end
    return i == nil
end

-- Newest first, no repeats.
function addon.NoteRecent(key)
    if not key or not SpeakStone_MainDB then return end
    local list = SpeakStone_MainDB.recentClips
    local i = IndexOf(list, key)
    if i then table.remove(list, i) end
    table.insert(list, 1, key)
    while #list > RECENT_MAX do
        table.remove(list)
    end
end

local QUEST_PASSAGES = { description = true, progress = true, completion = true }

local function NoteHeard(soundData)
    if not SpeakStone_MainDB or type(soundData.questID) ~= "number"
        or not QUEST_PASSAGES[soundData.textType] then
        return
    end
    SpeakStone_MainDB.heardQuests[soundData.questID .. "_" .. soundData.textType] = true
end

local function AlreadyHeard(questID, textType)
    local heard = SpeakStone_MainDB and SpeakStone_MainDB.heardQuests
    return heard and heard[questID .. "_" .. textType] or false
end

local function NotifySpeechFrame(event, soundData)
    -- The Play / Stop buttons' labels follow the clip too.
    if addon.RefreshPlayLabels then
        local ok, err = pcall(addon.RefreshPlayLabels)
        if not ok then
            geterrorhandler()(err)
        end
    end
    if not addon.SpeechFrameNotify then
        return
    end
    -- Spoken's narrator shows a line it plays (SpokenBridge.lua): the speech bar would be a second copy of it.
    if event == "start" and soundData and soundData.viaSpoken then
        return
    end
    local ok, err = pcall(addon.SpeechFrameNotify, event, soundData)
    if not ok then
        geterrorhandler()(err)
    end
end

-- The one place a clip is looked up, for all three playback paths. Returns
-- the file name, its full path, and the clip's length -- which is the value
-- SoundLengths stores against each file, and the only thing that can tell
-- this addon when playback has finished.
--
-- Callers pass their candidate base names in preference order; books have
-- several (item ID, then two name-derived shapes), quests and gossip one.
local function FindSound(baseNames)
    for _, baseName in ipairs(baseNames) do
        for _, extension in ipairs(SOUND_EXTENSIONS) do
            local candidate = baseName .. extension
            for packName, soundLengths in pairs(addon.soundSources) do
                if type(soundLengths) == "table" and soundLengths[candidate] then
                    return candidate,
                        "Interface\\AddOns\\" .. packName .. "\\Sounds\\" .. candidate,
                        tonumber(soundLengths[candidate])
                end
            end
        end
    end
end
-- The audio library looks clips up too, and had its own copy of this walk in
-- two places. One lookup means one set of rules about extension order and
-- pack precedence.
addon.FindSound = FindSound

-- Both-sex NPC names (one name, male and female bodies in the game, e.g. Ironforge Mountaineer) ship a second take,
-- "<clip>_f" or "<clip>_m", for the sex the plain clip is not (owner, 2026-10-26). Try the take that matches the NPC
-- on screen first. No take, no NPC (quest log), or a sex the game won't say (secret value): the plain clip, as before.
-- A line whose words change with the PLAYER's sex ("um, little <boy/girl>?", $gbrother:sister;) ships a female-player
-- take, "<clip>_pf" (owner, 2026-12-20: Great-father Winter said "little boy" to every player;
-- docs/player_sex_takes.md). The plain clip says the male word. The take goes after any _t<k> text take and before the
-- NPC's _f/_m/_npc<id> take: "<clip>[_t<k>]_pf[_f|_m|_npc<id>]". A female player tries each name's _pf twin just before
-- it, so the NPC's own sex take still beats the word (right voice, male word) when only the plain line has a _pf take.
-- addon fields, not locals: the main chunk is at Lua 5.1's 200-local limit.
function addon.PlayerIsFemale()
    local ok, sex = pcall(UnitSex, "player")
    if not ok or not addon.IsSecret or addon.IsSecret(sex) then return false end
    return sex == 3
end

-- Every name in names starts with baseName.
function addon.WithPlayerSexTakes(baseName, names)
    if not addon.PlayerIsFemale() then return names end
    local list = {}
    for _, name in ipairs(names) do
        list[#list + 1] = baseName .. "_pf" .. name:sub(#baseName + 1)
        list[#list + 1] = name
    end
    return list
end

local function SexTakeCandidates(baseName)
    local ok, sex = pcall(UnitSex, "npc")
    -- Ask IsSecret before comparing: a secret value must not be compared (it handles nil itself).
    if not ok or not addon.IsSecret or addon.IsSecret(sex) then return addon.WithPlayerSexTakes(baseName, { baseName }) end
    if sex == 3 then return addon.WithPlayerSexTakes(baseName, { baseName .. "_f", baseName }) end
    if sex == 2 then return addon.WithPlayerSexTakes(baseName, { baseName .. "_m", baseName }) end
    return addon.WithPlayerSexTakes(baseName, { baseName })
end

-- A quest handed in at a different NPC per faction ships a take per NPC, "<clip>_npc<creatureID>" (owner,
-- 2026-11-24: Forever's "A Sealed Crate" 91899-91907 end at Dokimi for the Horde and Marcy Baker for the Alliance;
-- docs/quest_faction_takes.md). The plain clip stays one NPC's take, so an older add-on and a missing take still play
-- it. NPC on screen first; with no creature to ask (quest log, a game object, a secret GUID), the hand-in NPCs of the
-- player's faction. Factions from ForeverDB D.nfac.
-- Retail: "Arakkoa Exodus" 34653 is offered by Rokhan (Horde garrison) and Bodrick Grey (Alliance garrison), TDB 12.1
-- creature_queststarter (owner 2026-11-24, report on Rokhan); the plain clip is Bodrick Grey's.
-- Retail: "To Go'shek Farm" 90883 is offered by Thrall 244642 (Horde) and Lady Jaina Proudmoore 244643 (Alliance) with
-- different words per faction (site "Faction text", 2026-12-17); the plain clip is Thrall's, Jaina's is the take.
-- Only takes that exist are played, so listing an NPC here costs a quest with no take one table miss.
local FACTION_TAKE_NPCS = {
    Horde = { 256386, 78487 },             -- Dokimi (Forever), Rokhan (retail)
    Alliance = { 256390, 81492, 244643 },  -- Marcy Baker (Forever), Bodrick Grey (retail), Jaina (retail 90883)
}

local function AppendQuestTakes(list, baseName)
    local okGUID, guid = pcall(UnitGUID, "npc")
    local npcID = okGUID and addon.CreatureIDFromGUID and addon.CreatureIDFromGUID(guid)
    local npcTakes = {}
    if npcID then
        npcTakes[1] = baseName .. "_npc" .. npcID
    else
        local okFaction, faction = pcall(UnitFactionGroup, "player")
        if okFaction and addon.IsSecret and not addon.IsSecret(faction) and type(faction) == "string" then
            for _, id in ipairs(FACTION_TAKE_NPCS[faction] or {}) do
                npcTakes[#npcTakes + 1] = baseName .. "_npc" .. id
            end
        end
    end
    for _, name in ipairs(addon.WithPlayerSexTakes(baseName, npcTakes)) do
        list[#list + 1] = name
    end
    for _, name in ipairs(SexTakeCandidates(baseName)) do
        list[#list + 1] = name
    end
end

-- questID / textType: when the passage has a second text ("<clip>_t<k>", addon.QuestTextTakeSuffix), the take whose
-- words are on screen comes first. The plain clip follows it, so a pack that does not carry the take yet still plays.
local function QuestTakeCandidates(baseName, questID, textType)
    local list = {}
    local suffix = questID and textType and addon.QuestTextTakeSuffix and addon.QuestTextTakeSuffix(questID, textType)
    if suffix and suffix ~= "" then
        AppendQuestTakes(list, baseName .. suffix)
    end
    AppendQuestTakes(list, baseName)
    return list
end

-- The clip a quest passage would play, or nil: Dialogue UI asks before it
-- draws its play button (DialogueUIVoice.lua).
function addon.QuestClipFor(questID, textType)
    if not questID or not textType then
        return nil
    end
    return FindSound(QuestTakeCandidates(questID .. "_" .. textType, questID, textType))
end

-- The clip has run its course, or never started. Distinct from
-- StopCurrentSound, which interrupts one: there is no handle left to stop
-- here. The identity check keeps a late timer from tearing down whatever
-- clip has since replaced the one it was scheduled for.
local function FinishPlayback(soundData)
    if addon.activeSound ~= soundData then
        return
    end
    soundData.isPlaying = false
    soundData.endTimer = nil
    addon.activeSound = nil
    UnmuteDialogChannel()
    RestoreDuckedSounds()
    -- Before onFinished, so a book's next page arrives as a fresh "start"
    -- after this "finish" rather than the other way round.
    NotifySpeechFrame("finish", soundData)
    -- Natural end only (StopCurrentSound never reaches here): lets a book
    -- queue its next page.
    if soundData.onFinished and soundData.soundHandle then
        soundData.onFinished(soundData)
    end
    -- Queued quest lines: the next one starts when this one ends by itself,
    -- or failed to start at all (no handle), so the queue never stalls.
    if soundData.questID and not addon.activeSound and addon.PlayNextQueued then
        addon.PlayNextQueued()
    end
end

-- Longest a clip is assumed to run when its pack does not record a length.
-- Only ever used to release the Dialog channel, so it is not a cutoff:
-- nothing here can stop a clip early, and one that is still going at two
-- minutes has outlasted anything the packs contain.
local MAX_CLIP_SECONDS = 120

local function DoPlaySound(soundData)
    soundData = soundData or GetCurrentSound()
    -- Identity-checked, not just non-nil. A delayed clip whose timer outlived
    -- it -- the player clicked on to the next panel while it was still
    -- waiting -- used to reach here and play whatever had replaced it, which
    -- then played again on its own timer: the same line twice over, with the
    -- first handle overwritten so nothing could stop it.
    if not soundData or addon.activeSound ~= soundData then
        return
    end
    -- A clip starting (this one resumed, or another line) leaves nothing paused.
    addon.pausedSound = nil

    -- The game stops anything playing on the Dialog channel when the quest or
    -- gossip window closes, whatever this addon does. With "stop narration when
    -- the window closes" off (the default) that cut every clip short, so the
    -- setting looked broken (player report, 2026-10-20). Narration that should
    -- outlive the window plays on Master instead.
    local audioChannel = "Dialog"
    if SpeakStone_MainDB.muteGossip then
        MuteDialogChannel()
        audioChannel = "Master"
    elseif not SpeakStone_MainDB.stopDialogueOnClose then
        audioChannel = "Master"
    end

    -- resumeFrom: set by ReplaySound for a Resume; a chunked clip starts at the chunk holding that time.
    -- With Spoken installed (retail), its player plays the line and says when it is over (SpokenBridge.lua); if it
    -- will not take the line, it plays here as always.
    local player
    soundData.viaSpoken = nil
    if addon.SpokenBridge then
        local ok, bridged = pcall(addon.SpokenBridge.Play, soundData, soundData.resumeFrom, function(finished)
            if finished == false then
                if addon.activeSound == soundData then
                    addon.StopCurrentSound()
                end
            else
                FinishPlayback(soundData)
            end
        end)
        if ok and bridged then
            player = bridged
            soundData.viaSpoken = true
        elseif not ok then
            DebugPrint("Spoken bridge error: " .. tostring(bridged))
        end
    end
    if not player then
        player = addon.PlayClip(soundData.soundPath, audioChannel, soundData.resumeFrom)
    end
    soundData.resumeFrom = nil
    soundData.player = player
    soundData.isPlaying = player ~= nil
    soundData.soundHandle = player and player.handle
    local offset = player and player.offset or 0

    -- /ssdebug: where each clip went (2026-12-18, owner: with "Stop reading when the window closes" on, Dialogue UI
    -- NPCs went silent).
    DebugPrint(string.format("play %s on %s%s handle=%s", tostring(soundData.soundFile), audioChannel,
        soundData.viaSpoken and " (via Spoken)" or "", tostring(soundData.soundHandle)))
    if not soundData.soundHandle then
        DebugPrint("Failed to play audio: " .. tostring(soundData.soundFile))
        -- Nothing is playing, so nothing will ever finish. Release the
        -- channel now rather than leaving Dialog muted under silence.
        FinishPlayback(soundData)
        return
    end

    -- Nothing tells an addon when a PlaySoundFile clip ends. Without this the
    -- sound stayed "playing" for the rest of the session: every later play
    -- called StopSound on a dead handle, and with "silence Blizzard's voice
    -- lines" on, the Dialog channel stayed at zero until the next narration
    -- or logout -- which, with "stop narration when the window closes" off,
    -- meant the player's dialogue simply never came back. The duration is
    -- already in SoundLengths; a small margin covers rounding in it.
    --
    -- Scheduled even when the length is missing or unreadable. Skipping it
    -- there reached that same dead end by another route: nothing ever
    -- finished the clip, so activeSound stayed set for the session and the
    -- Dialog channel stayed muted under it.
    local duration = soundData.duration
    if not duration or duration <= 0 then
        duration = MAX_CLIP_SECONDS
    end
    -- A line Spoken plays may wait behind one of its own or through combat: its stopCallback ends it, not a timer.
    if not soundData.viaSpoken then
        soundData.endTimer = C_Timer.NewTimer(math.max(duration - offset, 0) + 0.25, function()
            FinishPlayback(soundData)
        end)
    end

    DuckOtherSounds()
    NoteHeard(soundData)
    addon.NoteRecent(addon.ClipItemKey(soundData.soundFile))

    -- Nothing reports a clip's position either, so the speech frame works
    -- it out from when it started (backdated when a Resume began part-way in).
    soundData.startedAt = GetTime() - offset
    addon.lastPlayedSound = soundData
    NotifySpeechFrame("start", soundData)
end

local function IsPlaying()
    local currentSound = GetCurrentSound()
    return currentSound and currentSound.isPlaying
end
addon.IsPlaying = IsPlaying

-- keepQueue: the quest queue survives (Next, Pause/Resume/Replay, a new
-- quest line). Any other stop is an interruption and the queue goes too,
-- or it would sit there blocking gossip and later start out of nowhere.
local function StopCurrentSound(keepQueue)
    if not keepQueue and addon.ClearSpeechQueue then
        addon.ClearSpeechQueue()
    end
    -- Any stop but a Pause's own ends a paused line too: Stop means stop.
    if not addon.pausingSound then
        addon.pausedSound = nil
    end
    local currentSound = GetCurrentSound()

    if not currentSound then
        return
    end

    if addon.combatHold == currentSound then
        addon.combatHold = nil
        currentSound.waitingReason = nil
    end
    if SpeakStone_MainDB and SpeakStone_MainDB.showDebugMessages and debugstack then
        local where = (debugstack(2, 2, 0) or ""):gsub("Interface[/\\]AddOns[/\\]", ""):gsub("\n", " < ")
        DebugPrint("stop " .. tostring(currentSound.soundFile) .. " from " .. where:sub(1, 200))
    end
    if currentSound.nextSoundTimer then
        currentSound.nextSoundTimer:Cancel()
    end
    if currentSound.endTimer then
        currentSound.endTimer:Cancel()
    end

    if currentSound.player then
        currentSound.player:Stop()
        currentSound.player = nil
    elseif currentSound.soundHandle then
        StopSound(currentSound.soundHandle)
    end

    -- Unconditionally: the setting can be turned off while a clip is
    -- playing, and gating on it left the Dialog channel muted for the rest
    -- of the session.
    UnmuteDialogChannel()
    RestoreDuckedSounds()

    addon.activeSound = nil
    currentSound.isPlaying = false
    NotifySpeechFrame(addon.pausingSound and "pause" or "stop", currentSound)
end
addon.StopCurrentSound = StopCurrentSound

-- Pause and Resume for every play button (Read Quest, the quest log, the speech bar, the gamepad). The game has no
-- pause, so Pause stops the clip and remembers where; Resume plays it again from there through ReplaySound, which
-- starts a chunked clip (ClipChunks.lua) at the chunk holding that time and a single-file clip from the top.
-- addon.pausedSound = { sd = soundData, at = seconds into the clip }. Any other stop or new clip forgets it.
function addon.PauseSound()
    local cur = GetCurrentSound()
    if not (cur and cur.isPlaying and cur.startedAt) then
        return false
    end
    local at = math.max(0, GetTime() - cur.startedAt)
    if cur.duration and cur.duration > 0 then
        at = math.min(at, cur.duration)
    end
    cur.pausedAt = at
    addon.pausedSound = { sd = cur, at = at }
    addon.pausingSound = true
    local ok, err = pcall(StopCurrentSound, true)
    addon.pausingSound = false
    if not ok then
        geterrorhandler()(err)
    end
    if addon.RefreshPlayLabels then
        pcall(addon.RefreshPlayLabels)
    end
    return true
end

function addon.ResumeSound()
    local paused = addon.pausedSound
    if not paused then
        return false
    end
    addon.pausedSound = nil
    addon.ReplaySound(paused.sd, paused.at)
    return true
end

-- The paused line, or nil. With a quest ID: only when the paused line is that quest's.
function addon.PausedSound(questID)
    local paused = addon.pausedSound
    if not paused or (questID and paused.sd.questID ~= questID) then
        return nil
    end
    return paused.sd
end

-- A window opened that has no clip of its own. Each play path used to stop
-- the current clip before looking its own up, so talking to any NPC, opening
-- any plaque or quest with no audio cut off a book or quest line still being
-- read after its window closed -- keepReadingBooks / keepReadingQuests --
-- and left silence in its place. Now a clip still waiting out its delay goes
-- (it belongs to a window the player has moved past), and so does gossip
-- (its text is no longer on screen), but a quest line or book already being
-- heard carries on.
local function YieldToSilentWindow(keepQueue)
    local cur = GetCurrentSound()
    if cur and (not cur.isPlaying or cur.textType == "gossip") then
        StopCurrentSound(keepQueue)
    end
end

-- Play a clip again: the speech frame's Resume (fromSeconds = where it was paused) and Replay (nil: the top).
-- PlaySoundFile cannot start part-way into a file, so a single-file clip starts over; a chunked clip (ClipChunks.lua)
-- starts at the chunk holding fromSeconds. Either way startedAt is set to match, and the frame's text follows it.
function addon.ReplaySound(soundData, fromSeconds)
    if not soundData or not soundData.soundPath then
        return
    end
    StopCurrentSound(true)
    soundData.isPlaying = false
    soundData.soundHandle = nil
    soundData.player = nil
    soundData.endTimer = nil
    soundData.nextSoundTimer = nil
    soundData.resumeFrom = fromSeconds
    addon.activeSound = soundData
    DoPlaySound(soundData)
end

-- The quest speech queue (queueQuestSpeech). queuePos/queueTotal drive the
-- speech frame's "1/2"; both reset once the queue has run dry.
addon.speechQueue = {}
addon.queuePos, addon.queueTotal = 0, 0
-- Queued lines already heard, oldest first, for the speech bar's Previous (2026-11-23 prototype): a line missed
-- while several were queued can be heard again. Cleared with the queue; at most HISTORY_MAX kept.
addon.speechHistory = {}
local HISTORY_MAX = 20

function addon.ClearSpeechQueue()
    wipe(addon.speechQueue)
    wipe(addon.speechHistory)
    addon.queuePos, addon.queueTotal = 0, 0
end

local function RememberHeard(soundData)
    if not soundData or not soundData.questID or soundData.preview then
        return
    end
    local history = addon.speechHistory
    if history[#history] == soundData then
        return
    end
    history[#history + 1] = soundData
    if #history > HISTORY_MAX then
        table.remove(history, 1)
    end
end

local function EnqueueSpeech(soundData)
    local cur = addon.activeSound
    if cur and cur.questID == soundData.questID and cur.textType == soundData.textType then
        return
    end
    for _, queued in ipairs(addon.speechQueue) do
        if queued.questID == soundData.questID and queued.textType == soundData.textType then
            return
        end
    end
    if addon.queueTotal == 0 then
        addon.queuePos, addon.queueTotal = 1, 1
    end
    table.insert(addon.speechQueue, soundData)
    addon.queueTotal = addon.queueTotal + 1
    if addon.SpeechFrameCapturePortrait then
        addon.SpeechFrameCapturePortrait(soundData)
    end
    NotifySpeechFrame("queue", addon.activeSound)
    if addon.Rumble then addon.Rumble("queue") end
end

-- Start the next queued line now (the frame's Next button, or the end of
-- the current one). Returns false when nothing is waiting.
function addon.PlayNextQueued()
    -- Turned off with lines still waiting: drop them.
    if not SpeakStone_MainDB.queueQuestSpeech then
        addon.ClearSpeechQueue()
        return false
    end
    -- The line being left (playing, paused, or just finished) goes into the history for Previous.
    local leaving = addon.activeSound or (addon.pausedSound and addon.pausedSound.sd) or addon.lastPlayedSound
    local nextSound = table.remove(addon.speechQueue, 1)
    if not nextSound then
        -- Ran dry: the last line stays reachable with Previous while the bar is still up.
        if #addon.speechHistory > 0 then
            RememberHeard(leaving)
        end
        addon.queuePos, addon.queueTotal = 0, 0
        return false
    end
    RememberHeard(leaving)
    StopCurrentSound(true)
    if addon.Rumble then addon.Rumble("next") end
    addon.queuePos = addon.queuePos + 1
    nextSound.isPlaying = false
    nextSound.soundHandle = nil
    nextSound.endTimer = nil
    nextSound.nextSoundTimer = nil
    addon.activeSound = nextSound
    if nextSound.onStart then nextSound.onStart() end
    DoPlaySound(nextSound)
    return true
end

-- Go back one queued line (the speech bar's Previous): the line before plays from the top and the one being left
-- goes back to the front of the queue, so Next returns to it. Returns false when nothing came before.
function addon.PlayPreviousQueued()
    local previous = table.remove(addon.speechHistory)
    if not previous then
        return false
    end
    local leaving = addon.activeSound or (addon.pausedSound and addon.pausedSound.sd)
    StopCurrentSound(true)
    if leaving and leaving ~= previous then
        table.insert(addon.speechQueue, 1, leaving)
    end
    addon.queuePos = #addon.speechHistory + 1
    addon.queueTotal = addon.queuePos + #addon.speechQueue
    if addon.Rumble then addon.Rumble("next") end
    previous.isPlaying = false
    previous.soundHandle = nil
    previous.player = nil
    previous.endTimer = nil
    previous.nextSoundTimer = nil
    addon.activeSound = previous
    if previous.onStart then previous.onStart() end
    DoPlaySound(previous)
    return true
end

-- When Blizzard's own voice line (a talking head, or an NPC speaking aloud)
-- is expected to finish, as a GetTime() value. Set by the event handler at
-- the bottom of the file; read here so every autoplay path waits for it.
local npcVoiceEndsAt = 0
-- Breathing room after the NPC's line, so narration doesn't start on the
-- same beat the voice actor stops. The same "Wait before speaking" slider as
-- the autoplay delay: one setting for how long SpeakStone gives Blizzard.
local function NPCVoiceGap()
    return tonumber(SpeakStone_MainDB.autoPlayDelay) or 1.0
end

local function YieldingToNPCVoice()
    return SpeakStone_MainDB.yieldToNPCVoice ~= false and not SpeakStone_MainDB.muteGossip
end

-- Start an autoplayed clip after `delay` seconds, or after whatever NPC
-- voice line is still running, whichever is later. Called again on a clip
-- that is already waiting when a new voice line starts, to push it back.
-- Manual plays (the keybind, the quest window button) skip this: pressing
-- play means now.
local HoldForCombat

local function ScheduleSound(soundData, delay)
    delay = delay or 0
    if HoldForCombat(soundData) then
        return
    end
    if YieldingToNPCVoice() then
        delay = math.max(delay, npcVoiceEndsAt - GetTime() + NPCVoiceGap())
    end
    if soundData.nextSoundTimer then
        soundData.nextSoundTimer:Cancel()
        soundData.nextSoundTimer = nil
    end
    if delay > 0 then
        -- NewTimer, not After: After returns nothing, so the handle
        -- stored here was always nil and StopCurrentSound's Cancel never
        -- ran. A queued clip then fired after the player had walked away.
        -- The clip is passed in rather than read back out of activeSound,
        -- so a timer that survives its own cancellation plays nothing
        -- instead of playing its successor.
        soundData.nextSoundTimer = C_Timer.NewTimer(delay, function()
            soundData.nextSoundTimer = nil
            DoPlaySound(soundData)
        end)
    else
        DoPlaySound(soundData)
    end
end

-- A quest line that comes up in combat waits for it to end (waitForCombatEnd)
-- and plays then. Only quest text: gossip and books belong to a window the
-- player is looking at, which is no longer the case once the fight is over.
local function InCombat()
    return (InCombatLockdown and InCombatLockdown()) or UnitAffectingCombat("player")
end

local combatFrame

-- Combat ended: play the line that was waiting, if it is still the one the
-- player is waiting for (not stopped, not replaced).
function addon.OnCombatEnded()
    if combatFrame then
        combatFrame:UnregisterEvent("PLAYER_REGEN_ENABLED")
    end
    local held = addon.combatHold
    addon.combatHold = nil
    if held and addon.activeSound == held then
        held.waitingReason = nil
        ScheduleSound(held, tonumber(SpeakStone_MainDB.autoPlayDelay) or 1.0)
    end
end

function HoldForCombat(soundData)
    if not SpeakStone_MainDB.waitForCombatEnd or not InCombat() then
        return false
    end
    if not soundData.questID or soundData.textType == "gossip" or soundData.textType == "item" then
        return false
    end
    addon.combatHold = soundData
    soundData.waitingReason = "Waiting: in combat"
    if not combatFrame then
        combatFrame = CreateFrame("Frame")
        combatFrame:SetScript("OnEvent", addon.OnCombatEnded)
    end
    combatFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
    NotifySpeechFrame("wait", soundData)
    return true
end

-- Capture for a passage that had no audio. The recording itself lives in
-- Harvester.lua, which captures every quest encountered; this only marks
-- the ones that were gaps, so /ssmissing can export just those without
-- keeping a second copy of the same text.
local MISSING_QUEST_TEXT_GETTERS = {
    description = GetQuestText,
    progress = GetProgressText,
    completion = GetRewardText,
}

local function CaptureMissingQuestAudio(questID, textType)
    local getter = MISSING_QUEST_TEXT_GETTERS[textType]
    if not getter or not addon.HarvestRecordPassage then
        return
    end
    -- Respects the capture toggle: a player who turned harvesting off
    -- should not have text quietly recorded by this path either.
    if not (addon.HarvestEnabled and addon.HarvestEnabled()) then
        return
    end
    -- The getters (and the harvester's title and speaker) read the quest
    -- GIVER's window. The quest log's Read Quest button arrives here with the
    -- log's selected quest, which need not be the quest that window last
    -- showed, and recording then filed one quest's text under another's ID.
    -- Only capture when the giver window is on this very quest.
    local liveQID = GetQuestID()
    if IsSecret(liveQID) or liveQID ~= questID then
        return
    end
    local ok, text = pcall(getter)
    if ok and type(text) == "string" and not IsSecret(text) and text ~= "" then
        addon.HarvestRecordPassage(questID, textType, text, true)
    end
end

-- Global on purpose: Bindings.xml calls this by name. Everything else that
-- used to sit in the global namespace alongside it now lives on addon.
-- forQuestID: the caller already knows the quest (Dialogue UI's play button),
-- so the windows are not asked which one is showing.
-- queueIt: a manual play that still waits behind a quest line already being read (the tracker's play
-- buttons, ObjectiveTracker.lua), instead of cutting it off.
function PlayQuestAudio(textType, skipDelay, forQuestID, queueIt)
    -- Get quest ID from Quest Log if it's open, otherwise from quest giver
    local questID
    -- From the quest log or Kaliel's Tracker's details: their only passage is the description.
    local fromLog = false
    if forQuestID then
        questID = forQuestID
    elseif QuestFrame and QuestFrame:IsVisible() then
        questID = GetQuestID()
    elseif addon.KTDetailsQuestID and addon.KTDetailsQuestID() then
        questID = addon.KTDetailsQuestID()   -- Kaliel's Tracker's own quest details panel (KalielsTracker.lua)
        fromLog = true
    elseif QuestMapFrame and QuestMapFrame:IsVisible() then
        questID = (C_QuestLog and C_QuestLog.GetSelectedQuest and C_QuestLog.GetSelectedQuest()) or GetQuestID()
        fromLog = true
    else
        questID = GetQuestID()
    end

    if not textType then
        -- Initialize textType based on visible panels
        if QuestFrameDetailPanel and QuestFrameDetailPanel:IsVisible() then
            textType = "description"
        elseif QuestFrameProgressPanel and QuestFrameProgressPanel:IsVisible() then
            textType = "progress"
        elseif QuestFrameRewardPanel and QuestFrameRewardPanel:IsVisible() then
            textType = "completion"
        -- Gossip has its own playback path, PlayGossipAudio: it has no
        -- questID to key on, so it cannot share this function's lookup.
        elseif fromLog then
            -- The keybind (F6) with only the log open. lastTextType is the last quest window's passage, and
            -- QUEST_FINISHED blanks it, so it used to play nothing here.
            textType = "description"
        else
            textType = lastTextType
            if not textType or textType == "" then
                return
            end
        end
    end

    if not textType or textType == "" then
        return
    end

    -- Debug: Ensure questID and textType are valid
    if questID and textType ~= "" then
        -- Reopened the quest whose line is still being read (keepReadingQuests):
        -- let it carry on rather than starting it again. A manual play
        -- (skipDelay) still restarts, since pressing play means "from the top".
        local cur = GetCurrentSound()
        if not skipDelay and SpeakStone_MainDB.keepReadingQuests ~= false and cur
            and cur.questID == questID and cur.textType == textType
            and (cur.isPlaying or cur.nextSoundTimer) then
            return
        end
        -- Heard this passage before (skipHeardQuests): autoplay leaves it
        -- alone. Read Quest (skipDelay) still plays it.
        if not skipDelay and SpeakStone_MainDB.skipHeardQuests and AlreadyHeard(questID, textType) then
            -- Said under /ssdebug: a silent quest giver was taken for a broken "Stop reading when the window closes"
            -- (owner, 2026-12-18) when this setting had skipped a line he had already heard.
            DebugPrint("skip " .. questID .. "_" .. textType .. ": heard before (skip quests I've heard is on)")
            return
        end
        -- Queue mode: a quest line already being read keeps going and this
        -- one waits behind it. Manual plays (skipDelay) still mean "now".
        local queueing = (queueIt or (SpeakStone_MainDB.queueQuestSpeech and not skipDelay)) and cur
            and cur.questID and cur.textType ~= "gossip" and (cur.isPlaying or cur.nextSoundTimer)

        -- Newer audio ships as Ogg Vorbis, which is a fraction of the
        -- size of the original PCM library and is what the game itself uses.
        -- Both are accepted so a pack can mix them while it is converted over.
        local baseName = questID .. "_" .. textType
        local soundFile, soundPath, duration = FindSound(QuestTakeCandidates(baseName, questID, textType))

        if not soundPath then
            -- Report the gap so players can tell "not recorded yet" apart from
            -- a broken addon, and can report the ID. Deduplicated per session so
            -- autoplay does not repeat the same line on every quest interaction.
            if not addon.reportedMissing[baseName] then
                addon.reportedMissing[baseName] = true
                DebugPrint("SpeakStone: no audio for quest " .. questID .. " (" .. textType .. ")")
            end
            -- Capture the text itself, not just the fact that it is missing,
            -- so it is ready to submit whether or not this player ever runs
            -- the separate Harvester addon.
            CaptureMissingQuestAudio(questID, textType)
            if not queueing then
                YieldToSilentWindow(true)
            end
            return
        end

        -- Unconditionally, not only when something is audible. A clip still
        -- waiting out the autoplay delay is not "playing", so gating on that
        -- left its timer running to fire over whatever came next.
        if not queueing then
            StopCurrentSound(true)
            if #addon.speechQueue == 0 then
                addon.queuePos, addon.queueTotal = 0, 0
            end
        end

        local soundData = {
            questID = questID,
            textType = textType,
            soundFile = soundFile,
            soundPath = soundPath,
            duration = duration,
        }
        -- Who is speaking, so their own voiced lines can be waited for (never the player: addon.QuestSpeaker).
        soundData.npcGUID, soundData.npcName, soundData.npcID = addon.QuestSpeaker(questID, textType)
        -- The text and title, kept for the speech frame: once the window
        -- closes the client will not hand them over again.
        if addon.CaptureQuestText then
            soundData.text, soundData.title = addon.CaptureQuestText(questID, textType)
        end
        if queueing then
            EnqueueSpeech(soundData)
            return
        end
        addon.activeSound = soundData
        -- Dialogue UI's own text: blank its words now so the page does not flash
        -- whole before the voice starts (DialogueSync.lua; opt-in).
        if addon.QuestTextSyncExpect then
            local ok, err = pcall(addon.QuestTextSyncExpect, soundData)
            if not ok then
                geterrorhandler()(err)
            end
        end

        -- Delay shortly to account for greeting audio when using autoplay
        if SpeakStone_MainDB.autoPlayEnabled and not skipDelay and not SpeakStone_MainDB.muteGossip then
            ScheduleSound(soundData, tonumber(SpeakStone_MainDB.autoPlayDelay) or 1.0)
        elseif not skipDelay and HoldForCombat(soundData) then
            -- Autoplay with muteGossip on (the default) skips ScheduleSound, which is where the combat hold lived:
            -- "Wait until combat ends" did nothing and lines played mid-fight. Manual plays (skipDelay) still mean now.
            return
        else
            DoPlaySound(soundData)
        end
    end
end

-- A text getter's first return, or nil when it fails, is empty or secret.
local function ReadText(getter, ...)
    if type(getter) ~= "function" then
        return nil
    end
    local ok, value = pcall(getter, ...)
    if ok and type(value) == "string" and not IsSecret(value) and value ~= "" then
        return value
    end
    return nil
end

-- The text and title of the quest passage about to be narrated, for the
-- speech frame. Read from the quest giver's window when that is where the
-- play came from, otherwise from the quest log (description only: the log
-- has no progress or completion text).
function addon.CaptureQuestText(questID, textType)
    local text, title
    -- The giver's getters, only when the giver data is this quest. "QuestFrame
    -- is shown" alone would hand another quest's text to a caller asking about
    -- a different one; requiring QuestFrame at all would starve replacement
    -- quest UIs (DialogueUI, Immersion), which hide it.
    local liveQID = GetQuestID()
    if not IsSecret(liveQID) and liveQID == questID then
        text = ReadText(MISSING_QUEST_TEXT_GETTERS[textType])
        title = ReadText(GetTitleText)
    end
    if not text and textType == "description" then
        -- The log hands over the text of the quest selected in it, whichever that is: a quest played from the
        -- tracker showed the selected one's words (2026-12-21).
        local selected = C_QuestLog and C_QuestLog.GetSelectedQuest and C_QuestLog.GetSelectedQuest()
        if not IsSecret(selected) and (selected == nil or selected == questID) then
            text = ReadText(GetQuestLogQuestText)
        end
    end
    -- No window to read (the line started with no giver window open, e.g. from the
    -- quest log or tracker): the text the clip was voiced from, shipped in QuestTexts.lua.
    if not text and addon.QuestTextFor and tonumber(questID) then
        local ok, t = pcall(addon.QuestTextFor, tonumber(questID), textType)
        if ok and type(t) == "string" and t ~= "" then
            text = addon.QuestLiveText and addon.QuestLiveText(t) or t
        end
    end
    if not title and C_QuestLog and C_QuestLog.GetTitleForQuestID then
        title = ReadText(C_QuestLog.GetTitleForQuestID, questID)
    end
    return text, title
end

-- Accept the quest on screen (autoAcceptQuests). Deferred a moment so the
-- harvester and any replacement quest UI see QUEST_DETAIL first, and checked
-- again afterwards in case the player already moved on. Shift skips it.
function addon.MaybeAutoAccept()
    if not SpeakStone_MainDB.autoAcceptQuests or IsShiftKeyDown() then
        return
    end
    -- Quests the game accepts by itself only need acknowledging, and it
    -- shows its own window for those.
    if QuestGetAutoAccept and QuestGetAutoAccept() then
        return
    end
    local questID = GetQuestID()
    if IsSecret(questID) or not questID or questID == 0 then
        return
    end
    local cur = GetCurrentSound()
    if cur and cur.questID == questID then
        -- Lets QUEST_FINISHED keep a clip that is still waiting out the
        -- autoplay delay.
        cur.autoAccepted = true
    end
    C_Timer.After(0.2, function()
        local curQID = GetQuestID()
        if not IsSecret(curQID) and curQID == questID and not IsShiftKeyDown() then
            AcceptQuest()
        end
    end)
end

-- Gossip text matching. GossipTexts.lua (tools/build_gossip_texts.py) maps
-- each NPC's captured gossip text to the variant number voiced from it. To
-- look the live text up, it has to be shaped exactly the way the harvester
-- shaped it when it was stored. Harvester.lua's Detokenize swaps the
-- player's name for "$n", then tools/harvest_export.py expands "$n" to the
-- spoken word "adventurer" before generation, so that is the form the
-- corpus (and GossipTexts.lua) carries: not one stored gossip text contains
-- "$n". The live text carries the real character name, so it is swapped
-- for "adventurer" here. ASCII whitespace runs collapse to one space,
-- trimmed. No case folding: Lua's lower() is ASCII-only and would disagree
-- with the Python side on accented names.
local PLAYER_NAME_SPOKEN = "adventurer"

-- Whole-word, plain-text swap of `word` for `replacement`. The player's name has to be swapped the way the
-- Harvester stored the corpus (Detokenize, whole words only), or a short name like "Co" turns "Come" into
-- "adventurerme" and the live text never matches. Bytes >= 128 count as letters, so an accented name is one word.
-- Shared with Harvester.lua, which loads after this file.
local function IsWordByte(b)
    return b ~= nil and (b >= 128 or (b >= 65 and b <= 90) or (b >= 97 and b <= 122)
        or (b >= 48 and b <= 57) or b == 95)
end
local function ReplaceWholeWord(text, word, replacement, isLetterAt)
    isLetterAt = isLetterAt or function(t, i) return IsWordByte(t:byte(i)) end
    local wordLen = #word
    if wordLen == 0 then return text end
    local out, pos, last = nil, 1, 1
    while true do
        local s, e = text:find(word, pos, true)
        if not s then break end
        if not (s > 1 and isLetterAt(text, s - 1)) and not isLetterAt(text, e + 1) then
            out = out or {}
            out[#out + 1] = text:sub(last, s - 1)
            out[#out + 1] = replacement
            last = e + 1
            pos = e + 1
        else
            pos = s + 1
        end
    end
    if not out then return text end
    out[#out + 1] = text:sub(last)
    return table.concat(out)
end
addon.ReplaceWholeWord = ReplaceWholeWord

local function DetokenizePlayerName(text)
    if not text or text == "" then return text end
    local name = UnitName("player")
    if type(name) ~= "string" or name == "" or IsSecret(name) then return text end
    local ok, res = pcall(ReplaceWholeWord, text, name, PLAYER_NAME_SPOKEN)
    return (ok and res) or text
end

local function NormalizeGossipText(text)
    if type(text) ~= "string" then return nil end
    text = DetokenizePlayerName(text)
    -- Double quotes count as single: in-game text and the emulator data
    -- quote titles differently ("Expert Cookbook" / 'Expert Cookbook'), and
    -- tools/build_gossip_texts.py folds them the same way (2026-10-08).
    text = text:gsub('"', "'")
    text = text:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
    return text
end
addon.NormalizeGossipText = NormalizeGossipText

-- What the automatic GOSSIP_SHOW path will do with a given NPC's clips:
--   "matched"    captured text is on file, so a clip plays only when the
--                live gossip is exactly the text it was voiced from
--   "suppressed" no text on file and the NPC is on the dynamic list, so
--                nothing autoplays
--   "legacy"     no text on file, not on the list: gossip1 plays blind
function addon.GossipClipAutoplayState(npcID)
    if SpeakStone_GossipTexts and SpeakStone_GossipTexts[npcID] then
        return "matched"
    end
    if SpeakStone_DynamicGossipNPCs and SpeakStone_DynamicGossipNPCs[npcID] then
        return "suppressed"
    end
    return "legacy"
end

-- Whether this NPC's live greeting is one already matched to a voiced clip.
-- The harvester asks, so it doesn't keep recording text the corpus has.
-- Greetings that name the player's class or race ("Welcome, druid") are
-- stored with $c / $r in place of that word once the site has proven the
-- substitution (two captures from different classes, one word apart), and
-- voiced with a neutral noun. The live text carries the real word, so it is
-- tried as-is first, then with this character's class and race swapped
-- back to the tokens. Whole words only, and in either capitalisation, since
-- a line can open with it. A lookup, not a rewrite: a false "$c" can only
-- miss, never match a line that isn't there.
local playerIdentityWords

local function IdentityWords()
    if playerIdentityWords then return playerIdentityWords end
    local words = {}
    local className = UnitClass("player")
    local raceName = UnitRace("player")
    for token, word in pairs({ ["$c"] = className, ["$r"] = raceName }) do
        if type(word) == "string" and word ~= "" and not IsSecret(word) then
            local escaped = word:gsub("(%W)", "%%%1")
            local lower = escaped:lower()
            local title = lower:sub(1, 1):upper() .. lower:sub(2)
            words[token] = { "%f[%w]" .. lower .. "%f[%W]", "%f[%w]" .. title .. "%f[%W]" }
        end
    end
    playerIdentityWords = words
    return words
end

local function SwapIdentity(text, token)
    local patterns = IdentityWords()[token]
    if not patterns then return text end
    for _, pattern in ipairs(patterns) do
        text = text:gsub(pattern, token)
    end
    return text
end

local function CanonicalGossip(text)
    if type(text) ~= "string" then return "" end
    local s = text:lower():gsub("[%p%c]", " ")
    return s:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
end

local function WordsSet(canonicalText)
    local set, count = {}, 0
    for w in canonicalText:gmatch("%S+") do
        if not set[w] then
            set[w] = true
            count = count + 1
        end
    end
    return set, count
end

local function WordJaccard(words1, count1, words2, count2)
    if count1 == 0 or count2 == 0 then return 0 end
    local match = 0
    for w in pairs(words1) do
        if words2[w] then match = match + 1 end
    end
    local union = count1 + count2 - match
    if union == 0 then return 0 end
    return match / union
end

local function LookupGossipVariant(knownTexts, liveText, transcribed)
    local ok, key = pcall(NormalizeGossipText, liveText)
    if not ok or not key then return nil end

    -- 1. Byte-exact match
    if knownTexts[key] then return knownTexts[key] end

    -- 2. Exact match with class/race substitutions ($c, $r)
    local okSwap, withClass, withRace, withBoth = pcall(function()
        local c = SwapIdentity(key, "$c")
        return c, SwapIdentity(key, "$r"), SwapIdentity(c, "$r")
    end)
    if okSwap then
        local found = knownTexts[withClass] or knownTexts[withRace] or knownTexts[withBoth]
        if found then return found end
    end

    -- 3. Canonical match (punctuation, em-dashes '--', smart quotes, casing insensitive)
    local canonLive = CanonicalGossip(key)
    local canonWithClass = okSwap and CanonicalGossip(withClass)
    local canonWithRace = okSwap and CanonicalGossip(withRace)
    local canonWithBoth = okSwap and CanonicalGossip(withBoth)

    for k, v in pairs(knownTexts) do
        local ck = CanonicalGossip(k)
        if ck == canonLive or ck == canonWithClass or ck == canonWithRace or ck == canonWithBoth then
            return v
        end
    end

    -- 4. Word-overlap fallback (>= 70% with a clear margin), ONLY against lines whose stored text was transcribed
    -- from the clip (SpeakStone_GossipTranscribed, tools/build_gossip_texts.py) and may hold a misheard word. Run
    -- against Blizzard's own text it misfired: city guards have dozens of near-identical answers, and with one
    -- clip missing, ~300 of 8,693 lines would have played another variant (2026-10-18 measurement).
    local liveWords, liveWordCount = WordsSet(canonLive)
    if transcribed and liveWordCount >= 5 then
        local bestVariant, bestScore, secondScore = nil, 0, 0
        for k, v in pairs(transcribed) do
            local kWords, kWordCount = WordsSet(CanonicalGossip(k))
            local score = WordJaccard(liveWords, liveWordCount, kWords, kWordCount)
            if score > bestScore then
                secondScore = bestScore
                bestScore = score
                bestVariant = v
            elseif score > secondScore then
                secondScore = score
            end
        end
        if bestScore >= 0.70 and (bestScore - secondScore >= 0.15) then
            return bestVariant
        end
    end

    return nil
end

function addon.GossipTextKnown(npcID, text)
    local known = npcID and SpeakStone_GossipTexts and SpeakStone_GossipTexts[npcID]
    if not known or type(text) ~= "string" or IsSecret(text) then
        return false
    end
    if addon.LocalizedGossipVariant and addon.LocalizedGossipVariant(npcID, text) then
        return true   -- the line in the client's language (Locales/<locale>.lua)
    end
    return LookupGossipVariant(known, text, SpeakStone_GossipTranscribed and SpeakStone_GossipTranscribed[npcID]) ~= nil
end

-- A quest passage whose words change with the player's progress has a take per text: the plain clip and
-- "<clip>_t<k>" (owner, 2026-12-11: retail 99509 "Seeking Knowledge: Archival Logic" opens "Since its restoration..."
-- the first time and "With the revelation that the Void..." later). SpeakStone_QuestTextTakes (QuestTexts.lua, built
-- by tools/build_quest_texts.py) holds each take's words, lower-case with the punctuation gone:
--   SpeakStone_QuestTextTakes[questID][passage] = { [""] = "<plain clip's words>", ["_t2"] = "<second text's words>" }
-- The words on screen pick the take by word overlap. The takes are different lines, not rewordings (the owner keeps
-- one only for a capture the site held as a different text), so a clear winner is required, and anything unsure plays
-- the plain clip, as every add-on before this one did.
local QUEST_TAKE_MIN_SCORE, QUEST_TAKE_MARGIN = 0.5, 0.15

function addon.QuestTextTakeSuffix(questID, textType)
    local byQuest = SpeakStone_QuestTextTakes and SpeakStone_QuestTextTakes[tonumber(questID)]
    local takes = byQuest and byQuest[textType]
    if type(takes) ~= "table" or not addon.CaptureQuestText then return "" end
    local ok, live = pcall(addon.CaptureQuestText, questID, textType)
    if not ok or type(live) ~= "string" or IsSecret(live) or live == "" then return "" end
    local okNorm, key = pcall(NormalizeGossipText, live)
    if not okNorm or not key then return "" end
    local liveWords, liveCount = WordsSet(CanonicalGossip(key))
    local best, bestScore, secondScore = "", -1, -1
    for suffix, words in pairs(takes) do
        if type(words) == "string" then
            local w, n = WordsSet(words)
            local score = WordJaccard(liveWords, liveCount, w, n)
            if score > bestScore then
                best, secondScore, bestScore = suffix, bestScore, score
            elseif score > secondScore then
                secondScore = score
            end
        end
    end
    if bestScore >= QUEST_TAKE_MIN_SCORE and bestScore - secondScore >= QUEST_TAKE_MARGIN then
        return best
    end
    return ""
end

-- "Creature-0-<server>-<instance>-<zone>-<creatureID>-<spawn>". Harvester.lua uses this one too.
local function CreatureIDFromGUID(guid)
    if not guid or IsSecret(guid) or type(guid) ~= "string" then
        return nil
    end
    local ok, unitType, _, _, _, _, creatureID = pcall(strsplit, "-", guid)
    if ok and (unitType == "Creature" or unitType == "Vehicle") then
        return tonumber(creatureID)
    end
    return nil
end
-- The speech frame's 3D head loads the NPC by creature ID once it is out of reach.
addon.CreatureIDFromGUID = CreatureIDFromGUID

-- Who says a quest line, as speaker GUID, name and creature ID. Normally the quest window's "npc" unit. A quest
-- opened from the objective tracker or a pop-up (no NPC talked to) makes "npc" the player: the speech bar showed the
-- player's own name and head over Lady Liadrin's "Midnight: Delves" line (owner's screenshot, 2026-12-08), with her
-- standing 40 yards away. Then the quest's giver (QuestInfo.lua) stands in: a unit near the player with that name
-- gives its exact GUID (and the head its exact look); otherwise, for the description only (progress and completion
-- can be another NPC's), the name and a creature ID from NPCNames.lua for the head. Nothing known: no speaker, the
-- bar shows the quest title and the still picture -- never the player.
local NEARBY_UNITS = { "npc", "target", "mouseover", "softinteract", "focus" }

local function NpcIsPlayer()
    local ok, isPlayer = pcall(UnitIsUnit, "npc", "player")
    if ok and not IsSecret(isPlayer) and isPlayer then
        return true
    end
    local guid = UnitGUID("npc")
    return type(guid) == "string" and not IsSecret(guid) and guid:sub(1, 7) == "Player-"
end

-- A unit token around the player whose GUID or name matches, or nil. Nameplates count, so an NPC in sight is found.
local function NearbyUnit(match)
    local function Check(unit)
        local ok, hit = pcall(function()
            return UnitExists(unit) and match(unit)
        end)
        return ok and hit == true
    end
    for _, unit in ipairs(NEARBY_UNITS) do
        if Check(unit) then return unit end
    end
    if C_NamePlate and C_NamePlate.GetNamePlates then
        local ok, plates = pcall(C_NamePlate.GetNamePlates)
        if ok and type(plates) == "table" then
            for _, plate in ipairs(plates) do
                local unit = plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
                if unit and Check(unit) then return unit end
            end
        end
    end
    return nil
end

-- The unit showing the NPC with this GUID right now (the quest window's NPC, the target, a nameplate...), or nil.
function addon.UnitWithGUID(guid)
    if type(guid) ~= "string" or IsSecret(guid) then
        return nil
    end
    return NearbyUnit(function(unit)
        local g = UnitGUID(unit)
        return not IsSecret(g) and g == guid
    end)
end

local npcIDByName = {}
-- A creature ID for an NPC name, from NPCNames.lua. A name with many IDs (Lady Liadrin has 62, one per phase and
-- expansion) takes the highest: the newest version of the character.
local function NPCIDNamed(name)
    if npcIDByName[name] == nil then
        local best = false
        for id, n in pairs(SpeakStone_NPCNames or {}) do
            if n == name and type(id) == "number" and id > 0 and (not best or id > best) then
                best = id
            end
        end
        npcIDByName[name] = best
    end
    return npcIDByName[name] or nil
end

function addon.QuestSpeaker(questID, textType)
    local okPlayer, isPlayer = pcall(NpcIsPlayer)
    if UnitExists("npc") and okPlayer and not isPlayer then
        local name = UnitName("npc")
        local guid = UnitGUID("npc")
        if IsSecret(name) then name = nil end
        if IsSecret(guid) then guid = nil end
        return guid, name, nil
    end
    local index = type(questID) == "number" and SpeakStone_QuestGiverOf and SpeakStone_QuestGiverOf[questID]
    local name = index and SpeakStone_QuestNames and SpeakStone_QuestNames[index]
    if type(name) ~= "string" or name == "" then
        return nil, nil, nil
    end
    local unit = NearbyUnit(function(u)
        if UnitIsPlayer(u) then return false end
        local n = UnitName(u)
        return not IsSecret(n) and n == name
    end)
    local guid = unit and UnitGUID(unit)
    if guid and not IsSecret(guid) and CreatureIDFromGUID(guid) then
        return guid, name, nil
    end
    if textType ~= "description" then
        return nil, nil, nil
    end
    return nil, name, NPCIDNamed(name)
end

-- Queue mode: a quest line being read (or waiting) is not cut off by an
-- NPC's greeting, and closing the gossip window does not stop it.
local function QuestQueueHolds()
    if not SpeakStone_MainDB.queueQuestSpeech then
        return false
    end
    local cur = GetCurrentSound()
    return (cur and cur.questID and cur.textType ~= "gossip" and (cur.isPlaying or cur.nextSoundTimer))
        or #addon.speechQueue > 0
end

-- Gossip clips keyed by their text alone (GossipTextClips.lua, tools/build_gossip_text_clips.py). Some lines are known
-- only from the game's own text cache (BroadcastText rows players' caches send to the site, 2026-12-11), which gives the
-- words and an id but not the NPC that says them: Forever's mount descriptions, race introductions, guard directions.
-- Those clips are named after the text (bt<BroadcastTextID>), and this table maps the text, in the canonical form
-- NormalizeGossipText gives (the form tools/build_gossip_texts.py stores), to the clip.
-- Exact text only: no canonical / word-overlap matching, and never a blind guess. It is the fallback for an NPC with no
-- matched clip of its own, so an NPC's own matched clip always wins. Returns the clip's FindSound results, or nil.
local function GossipTextClipSound(liveText)
    local clips = SpeakStone_GossipTextClips
    if type(clips) ~= "table" or type(liveText) ~= "string" or IsSecret(liveText) then
        return nil
    end
    local ok, key = pcall(NormalizeGossipText, liveText)
    if not ok or type(key) ~= "string" or key == "" then
        return nil
    end
    local clip = clips[key]
    if (type(clip) ~= "string" or clip == "") and addon.LocalizedTextClip then
        clip = addon.LocalizedTextClip(liveText)   -- the client's language (Locales/<locale>.lua)
    end
    if type(clip) ~= "string" or clip == "" then
        return nil
    end
    return FindSound({ clip })
end
addon.GossipTextClipSound = GossipTextClipSound

-- Other languages (player report ae14943f, 2026-12-11: "no audio from NPC gossips" on a non-English client, quests
-- fine). The captured texts are English, so on another language the live text never matches and every NPC with text
-- on file went silent (quests are keyed by ID, so they played). The client gives no BroadcastText ID for gossip, so
-- the words cannot be matched; what is known is how many lines the NPC has. An NPC with exactly ONE voiced line, not on
-- the dynamic list, plays it ("localized" tier): no worse a guess than the blind gossip1 every client already plays for
-- an NPC with no text on file, and latched once per window like it, so the reply to a chosen option does not replay
-- it. An NPC with several lines, or one whose line varies, stays silent: there is no telling which is on screen.
-- English clients never reach this tier (a miss there is proof the line is not on screen).
local function ClientIsEnglish()
    local ok, locale = pcall(function() return GetLocale() end)
    return not ok or type(locale) ~= "string" or locale:sub(1, 2) == "en"
end
addon.ClientIsEnglish = ClientIsEnglish

local function OnlyGossipVariant(knownTexts)
    local only
    for _, variant in pairs(knownTexts) do
        if only ~= nil and variant ~= only then
            return nil
        end
        only = variant
    end
    return only
end

-- Greetings and book titles in the client's own language (owner, 2026-12-20: "fix the books and greetings for other
-- languages"). Locales/<locale>.lua (tools/build_locale_texts.py) loads on that client only and sets
-- SpeakStone_LocaleTexts: each NPC's voiced lines as the server sends them in that language (from the BroadcastText
-- IDs of the English lines), stored as LocaleHash values, and the books' titles in that language. A hash hit is the
-- same proof an English text match is, so it plays as "matched". The live text is shaped the way the builder shaped
-- the stored text (live_forms): the player's name back to $n, '"' as "'", whitespace collapsed; then the class and
-- race words back to $c / $r are tried too. Must match locale_hash() in tools/build_locale_texts.py: djb2 over the
-- bytes, mod 2^32 (exact in Lua 5.1's doubles: h * 33 + 255 < 2^38).
-- One do-block: the main chunk is at Lua 5.1's 200-local limit, so these helpers are reached through addon fields.
do
local function LocaleHash(text)
    local h = 5381
    for i = 1, #text do
        h = (h * 33 + text:byte(i)) % 4294967296
    end
    return h
end
addon.LocaleHash = LocaleHash

local function LocaleTexts()
    local t = SpeakStone_LocaleTexts
    if type(t) ~= "table" or ClientIsEnglish() then
        return nil
    end
    return t
end

-- Is the character at byte i a letter that would make the word next to it a longer one? IsWordByte counts every byte
-- >= 128, so the Chinese comma, a Korean particle or the French space before "!" next to "$n" stopped the player's name
-- from ever being put back: about 2,000 Chinese greetings never matched (2026-12-21). Here only the alphabets that
-- write words apart count (accented Latin, Greek, Cyrillic: UTF-8 lead bytes C3-D4, not the signs C3 97 and C3 B7).
-- Look-ups in the client's own language only; the harvester and the English texts keep IsWordByte.
local function LocaleLetterAt(text, i)
    local b = text:byte(i)
    if not b or b < 128 then
        return IsWordByte(b)
    end
    local s = i
    while s > 1 and b >= 128 and b < 192 do
        s = s - 1
        b = text:byte(s)
    end
    if b == 195 then
        local c = text:byte(s + 1)
        return c ~= 151 and c ~= 183
    end
    return b > 195 and b <= 212
end

-- The word with a lower-case first letter: ASCII, or Cyrillic (Lua's lower() is ASCII-only).
local function LowerFirst(word)
    local a, b = word:byte(1, 2)
    if a == 208 and b and b >= 144 and b <= 159 then          -- U+0410..U+041F
        return string.char(208, b + 32) .. word:sub(3)
    elseif a == 208 and b and b >= 160 and b <= 175 then      -- U+0420..U+042F
        return string.char(209, b - 32) .. word:sub(3)
    end
    return word:sub(1, 1):lower() .. word:sub(2)
end

-- Russian declines the name, class and race inside a sentence, so the live word is not the one UnitClass gives. Any
-- ending (up to three letters) on the word's stem is put back to the token.
local RU_ENDINGS = { ["\208\176"] = true, ["\208\181"] = true, ["\208\184"] = true, ["\208\185"] = true,
    ["\208\190"] = true, ["\209\131"] = true, ["\209\139"] = true, ["\209\140"] = true, ["\209\142"] = true,
    ["\209\143"] = true }
local function SwapDeclined(text, word, token)
    if #word < 6 or word:byte(1) < 208 or word:byte(1) > 209 then
        return text
    end
    local stem = RU_ENDINGS[word:sub(-2)] and word:sub(1, -3) or word
    local out, last, pos = {}, 1, 1
    while true do
        local s, e = text:find(stem, pos, true)
        if not s then break end
        local stop = e
        for _ = 1, 3 do
            local b = text:byte(stop + 1)
            if b ~= 208 and b ~= 209 then break end
            stop = stop + 2
        end
        if not (s > 1 and LocaleLetterAt(text, s - 1)) and not LocaleLetterAt(text, stop + 1) then
            out[#out + 1] = text:sub(last, s - 1)
            out[#out + 1] = token
            last = stop + 1
        end
        pos = stop + 1
    end
    out[#out + 1] = text:sub(last)
    return table.concat(out)
end

-- A word swapped back to its token, whole words only, as written and with a lower-case first letter (a class or race
-- name inside a sentence: French "guerrier", where UnitClass gives "Guerrier"); in Russian in any case ending.
local function SwapWordBack(text, word, token)
    if type(word) ~= "string" or word == "" or IsSecret(word) then
        return text
    end
    local lowered = LowerFirst(word)
    text = ReplaceWholeWord(text, word, token, LocaleLetterAt)
    if lowered ~= word then
        text = ReplaceWholeWord(text, lowered, token, LocaleLetterAt)
    end
    if GetLocale() == "ruRU" and not word:find(" ", 1, true) then
        text = SwapDeclined(text, word, token)
        if lowered ~= word then
            text = SwapDeclined(text, lowered, token)
        end
    end
    return text
end

-- The hashes to look the live text up by: with the player's name as a token, then also the class word, the race word,
-- and both; then the same with the name left alone (a name that is also a word of the line, common in Chinese).
local function LocaleTextHashes(liveText)
    if type(liveText) ~= "string" or IsSecret(liveText) or liveText == "" then
        return nil
    end
    -- The spaces by name, not %s: under some C locales %s takes in byte 160, which is part of many UTF-8 letters.
    local plain = liveText:gsub('"', "'"):gsub("[ \t\r\n\v\f]+", " "):gsub("^ ", ""):gsub(" $", "")
    local name = UnitName("player")
    local named = plain
    if type(name) == "string" and name ~= "" and not IsSecret(name) then
        named = ReplaceWholeWord(plain, name, "$n", LocaleLetterAt)
        if GetLocale() == "ruRU" then
            named = SwapDeclined(named, name, "$n")
        end
    end
    local className, raceName = UnitClass("player"), UnitRace("player")
    local forms = {}
    for _, text in ipairs({ named, plain }) do
        local withClass = SwapWordBack(text, className, "$c")
        forms[#forms + 1] = text
        forms[#forms + 1] = withClass
        forms[#forms + 1] = SwapWordBack(text, raceName, "$r")
        forms[#forms + 1] = SwapWordBack(withClass, raceName, "$r")
    end
    local hashes, seen = {}, {}
    for _, form in ipairs(forms) do
        if not seen[form] then
            seen[form] = true
            hashes[#hashes + 1] = LocaleHash(form)
        end
    end
    return hashes
end
addon.LocaleTextHashes = LocaleTextHashes

-- The variant of an NPC's voiced line the live text is, in the client's language, or nil.
local function LocalizedGossipVariant(npcID, liveText)
    local t = LocaleTexts()
    local byHash = t and type(t.gossip) == "table" and t.gossip[npcID]
    if type(byHash) ~= "table" then
        return nil
    end
    local ok, hashes = pcall(LocaleTextHashes, liveText)
    if not ok or not hashes then
        return nil
    end
    for _, h in ipairs(hashes) do
        if type(byHash[h]) == "number" then
            return byHash[h]
        end
    end
    return nil
end
addon.LocalizedGossipVariant = LocalizedGossipVariant

-- A text-keyed gossip clip (GossipTextClips.lua's bt<id>) for the live text in the client's language, or nil.
function addon.LocalizedTextClip(liveText)
    local t = LocaleTexts()
    local clips = t and t.textClips
    if type(clips) ~= "table" then
        return nil
    end
    local ok, hashes = pcall(LocaleTextHashes, liveText)
    if not ok or not hashes then
        return nil
    end
    for _, h in ipairs(hashes) do
        if type(clips[h]) == "string" then
            return clips[h]
        end
    end
    return nil
end

-- A book's clip base from its title in the client's language (ItemTextGetItem), or nil.
function addon.LocalizedBookBase(title)
    local t = LocaleTexts()
    local books = t and t.books
    if type(books) ~= "table" or type(title) ~= "string" or IsSecret(title) then
        return nil
    end
    local key = title:gsub("\194\160", " "):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
    local base = books[key]
    return type(base) == "string" and base or nil
end
end

-- Which gossip clip an NPC's live text calls for. Returns the variant number,
-- or nil, and which tier decided: "matched", "localized", "nomatch", "suppressed", "blind".
-- The rules are explained in PlayGossipAudio below.
local function ResolveGossipVariant(npcID, liveText)
    local knownTexts = SpeakStone_GossipTexts and SpeakStone_GossipTexts[npcID]
    if knownTexts then
        local variant
        if type(liveText) == "string" and not IsSecret(liveText) then
            variant = LookupGossipVariant(knownTexts, liveText,
                SpeakStone_GossipTranscribed and SpeakStone_GossipTranscribed[npcID])
        end
        if variant then
            return variant, "matched"
        end
        variant = addon.LocalizedGossipVariant(npcID, liveText)
        if variant then
            return variant, "matched"
        end
        if not ClientIsEnglish() and not (SpeakStone_DynamicGossipNPCs and SpeakStone_DynamicGossipNPCs[npcID]) then
            local only = OnlyGossipVariant(knownTexts)
            if only then
                return only, "localized"
            end
        end
        return nil, "nomatch"
    elseif SpeakStone_DynamicGossipNPCs and SpeakStone_DynamicGossipNPCs[npcID] then
        return nil, "suppressed"
    end
    return 1, "blind"
end

-- The clip an NPC's gossip would play, or nil (DialogueUIVoice.lua).
-- Same order as PlayGossipAudio: the NPC's own matched clip, then a clip keyed by the exact text, then the blind gossip1
-- (or, on a non-English client, the NPC's only line).
function addon.GossipClipFor(npcID, liveText)
    local variant, tier
    if npcID then
        variant, tier = ResolveGossipVariant(npcID, liveText)
    end
    if tier == "matched" then
        local soundFile = FindSound(SexTakeCandidates("npc" .. npcID .. "_gossip" .. variant))
        if soundFile then
            return soundFile
        end
    end
    local textClip = GossipTextClipSound(liveText)
    if textClip then
        return textClip
    end
    if tier == "blind" or tier == "localized" then
        return FindSound(SexTakeCandidates("npc" .. npcID .. "_gossip" .. variant))
    end
    return nil
end

-- skipDelay: a play button, not the window opening. Plays now, and plays a
-- blind-tier greeting again even if this window already heard it.
-- `greeting` (optional): the text of a quest-giver's greeting window (QUEST_GREETING, GetGreetingText), which the
-- Harvester files as that NPC's gossip from 6.4. It plays only on an exact text match, never the blind gossip1
-- guess: an NPC with no text on file may have a gossip greeting that is not this one.
local function PlayGossipAudio(skipDelay, greeting)
    local guid = UnitGUID("npc")
    if not guid or IsSecret(guid) then
        return
    end

    local npcID = CreatureIDFromGUID(guid)
    if not npcID or IsSecret(npcID) then
        return
    end

    -- Which variant? Three tiers, strongest evidence first.
    --
    -- 1. Text match. If GossipTexts.lua knows this NPC, read the text the
    --    server is showing right now and look it up. A hit is proof the clip
    --    was voiced from exactly this line, so it plays whatever the dynamic
    --    list says. A miss means the NPC is saying something never captured
    --    (a story beat, a holiday line, a reputation tier) -- stay silent
    --    rather than play a line that is provably not on screen.
    -- 2. Dynamic list (tools/build_dynamic_gossip_npcs.py). Only reached for
    --    NPCs with no text on file. Known or suspected to vary: silent.
    -- 3. Blind gossip1, the pre-2026-09-13 behaviour, for everything else.
    --
    -- All three only govern AUTOPLAY. Every clip stays reachable by hand
    -- from the Audio Library's Gossip tab, which bypasses this.
    local liveText = greeting
    if not greeting then
        local ok, text = pcall(C_GossipInfo.GetText)
        if ok then
            liveText = text
        end
    end
    local variant, tier = ResolveGossipVariant(npcID, liveText)
    local soundFile, soundPath, duration
    if tier == "matched" then
        soundFile, soundPath, duration = FindSound(SexTakeCandidates("npc" .. npcID .. "_gossip" .. variant))
    end
    -- 0. No matched clip of the NPC's own: a clip keyed by this exact text (GossipTextClipSound) plays, whatever the
    --    tier, since exact words are proof it is the line on screen. Ahead of the blind gossip1 guess, never inside it.
    if not soundPath then
        local textFile, textPath, textDuration = GossipTextClipSound(liveText)
        if textPath then
            soundFile, soundPath, duration = textFile, textPath, textDuration
            tier = "text"
        end
    end
    if greeting and tier ~= "matched" and tier ~= "text" then
        return
    end
    if tier == "nomatch" then
        local key = "gossip-nomatch-" .. npcID
        if not addon.reportedMissing[key] then
            addon.reportedMissing[key] = true
            DebugPrint("SpeakStone: NPC " .. npcID .. " is showing gossip text that was never captured -- not autoplaying")
        end
        YieldToSilentWindow()
        return
    elseif tier == "suppressed" then
        if not addon.reportedMissing["gossip-suppressed-" .. npcID] then
            addon.reportedMissing["gossip-suppressed-" .. npcID] = true
            DebugPrint("SpeakStone: gossip autoplay suppressed for NPC " .. npcID
                .. " (" .. SpeakStone_DynamicGossipNPCs[npcID] .. ") -- no captured text to match against")
        end
        YieldToSilentWindow()
        return
    elseif tier == "blind" or tier == "localized" then
        -- Blind tier (and the localized one, ResolveGossipVariant): nothing proves the clip matches what is on screen. Picking
        -- a gossip option re-fires GOSSIP_SHOW with the NPC's reply, which would
        -- replay the greeting over it. So it plays once per open window; the
        -- latch is cleared on GOSSIP_CLOSED. A play button is asked for, so it
        -- is not latched out.
        if addon.blindGossipPlayedGUID == guid and not skipDelay then
            YieldToSilentWindow()
            return
        end
        addon.blindGossipPlayedGUID = guid
    end

    local baseName = soundFile or ("npc" .. npcID .. "_gossip" .. tostring(variant))
    if tier == "blind" or tier == "localized" then
        soundFile, soundPath, duration = FindSound(SexTakeCandidates(baseName))
    end

    if not soundPath then
        -- Same dedup as the quest path: report once per session, not once
        -- per NPC interaction.
        if not addon.reportedMissing[baseName] then
            addon.reportedMissing[baseName] = true
            DebugPrint("SpeakStone: no gossip audio for NPC " .. npcID)
        end
        YieldToSilentWindow()
        return
    end

    -- Also clears a clip still waiting out the autoplay delay; see the quest
    -- path above.
    StopCurrentSound()

    local npcName = UnitName("npc")
    if IsSecret(npcName) then npcName = nil end
    local soundData = {
        questID = "npc" .. npcID,
        textType = "gossip",
        soundFile = soundFile,
        soundPath = soundPath,
        duration = duration,
        npcGUID = guid,
        npcName = npcName,
    }
    if greeting then
        soundData.text = greeting
    else
        local ok, text = pcall(C_GossipInfo.GetText)
        if ok and type(text) == "string" and not IsSecret(text) and text ~= "" then
            soundData.text = text
        end
    end
    addon.activeSound = soundData
    -- Dialogue UI's greeting text: blank it until the voice reaches it (DialogueSync.lua; opt-in).
    if addon.QuestTextSyncExpect then
        local ok, err = pcall(addon.QuestTextSyncExpect, soundData)
        if not ok then
            geterrorhandler()(err)
        end
    end

    -- Same autoplay delay as the quest path above -- this was missing here,
    -- so gossip always narrated instantly regardless of the slider.
    if SpeakStone_MainDB.autoPlayEnabled and not skipDelay and not SpeakStone_MainDB.muteGossip then
        ScheduleSound(soundData, tonumber(SpeakStone_MainDB.autoPlayDelay) or 1.0)
    else
        DoPlaySound(soundData)
    end
end

-- --------------------------------------------------------------------------
-- Straight to the vendor or trainer (skipServiceGossip, on by default; player
-- request 2026-12-04, as Spoken does it). An NPC with no quests for you and a
-- single option that opens a service -- buy and sell, train, bank, fly -- has
-- that option picked for you. With serviceGossipRead (default) its greeting is
-- read as the service opens, and closing the gossip window for it does not
-- stop that line; off, the greeting is skipped too. Shift held as the window
-- opens shows the chat as before. Blizzard's own frame already does this for NPCs the server
-- does not force a chat window for; this covers the rest.
-- --------------------------------------------------------------------------

-- Retail: the option's icon (Interface/GossipFrame/*GossipIcon, by file ID).
-- 132053 is the plain chat bubble and is never a service.
local SERVICE_ICONS = {
    [132050] = true,   -- banker
    [132051] = true,   -- battlemaster
    [132052] = true,   -- binder (innkeeper)
    [132055] = true,   -- petition (guild master)
    [132056] = true,   -- tabard
    [132057] = true,   -- taxi (flight master)
    [132058] = true,   -- trainer
    [132060] = true,   -- vendor
}
-- Older clients name the option's kind instead.
local SERVICE_TYPES = {
    banker = true, battlemaster = true, binder = true, petition = true,
    tabard = true, taxi = true, trainer = true, vendor = true,
}

local function CountOf(fn)
    if type(fn) ~= "function" then
        return 0
    end
    local ok, list = pcall(fn)
    if not ok then
        return 0
    end
    if type(list) == "table" then
        return #list
    end
    return tonumber(list) or 0
end

-- The single service option this gossip window offers, or nil.
local function ServiceOnlyOption()
    if not C_GossipInfo or type(C_GossipInfo.GetOptions) ~= "function" then
        return nil
    end
    local quests = CountOf(C_GossipInfo.GetAvailableQuests or C_GossipInfo.GetNumAvailableQuests)
        + CountOf(C_GossipInfo.GetActiveQuests or C_GossipInfo.GetNumActiveQuests)
    if quests > 0 then
        return nil
    end
    local ok, options = pcall(C_GossipInfo.GetOptions)
    if not ok or type(options) ~= "table" or #options ~= 1 then
        return nil
    end
    local option = options[1]
    if type(option) ~= "table" or IsSecret(option.icon) or IsSecret(option.type) then
        return nil
    end
    if SERVICE_ICONS[option.icon] or (type(option.type) == "string" and SERVICE_TYPES[option.type:lower()]) then
        return option
    end
    return nil
end

-- The service option to open for this window, or nil.
local function ServiceToSkipTo()
    if not SpeakStone_MainDB or SpeakStone_MainDB.skipServiceGossip == false then
        return nil
    end
    if IsShiftKeyDown and IsShiftKeyDown() then
        return nil
    end
    return ServiceOnlyOption()
end

-- Opens the service. Returns true when it did.
local function SkipToService(option)
    if not option then
        return false
    end
    DebugPrint("SpeakStone: straight to " .. tostring(option.name or "the service") .. " (Shift shows the chat)")
    local ok, err = pcall(function()
        if option.gossipOptionID and C_GossipInfo.SelectOption then
            C_GossipInfo.SelectOption(option.gossipOptionID)
        elseif C_GossipInfo.SelectOptionByIndex then
            C_GossipInfo.SelectOptionByIndex(option.orderIndex or 1)
        elseif SelectGossipOption then
            SelectGossipOption(1)
        end
    end)
    if not ok then
        DebugPrint("SpeakStone: could not open the service: " .. tostring(err))
        return false
    end
    return true
end
addon.SkipToService = SkipToService

-- The chat window stays drawn for the server's round trip between picking the
-- service and the shop/bank opening, so it flashed up and vanished (owner
-- 2026-12-04: "how do we hide it forever?"). While a service is being opened,
-- every chat window (Blizzard's, Dialogue UI's, Immersion's) is kept at alpha 0;
-- GOSSIP_CLOSED, or HIDE_SAFETY seconds with no reply, gives it back.
local GOSSIP_WINDOWS = { "GossipFrame", "DUIQuestFrame", "ImmersionFrame" }
local HIDE_SAFETY = 2
local hidingGossip, hideToken = false, 0
local alphaHooked = {}
local savedAlpha = {}

local function KeepHidden(frame)
    if hidingGossip and frame.GetAlpha and frame:GetAlpha() ~= 0 then
        frame:SetAlpha(0)
    end
end

local function ShowGossipWindows()
    if not hidingGossip then
        return
    end
    hidingGossip = false
    for _, name in ipairs(GOSSIP_WINDOWS) do
        local frame = rawget(_G, name)
        if frame and savedAlpha[name] then
            pcall(frame.SetAlpha, frame, savedAlpha[name])
        end
        savedAlpha[name] = nil
    end
end
addon.ShowGossipWindows = ShowGossipWindows

local function HideGossipWindows()
    for _, name in ipairs(GOSSIP_WINDOWS) do
        local frame = rawget(_G, name)
        if type(frame) == "table" and frame.SetAlpha then
            if not hidingGossip then
                savedAlpha[name] = frame:GetAlpha() or 1
                if savedAlpha[name] == 0 then savedAlpha[name] = 1 end
            end
            -- Dialogue UI and Immersion fade their window in by setting its
            -- alpha each frame: put it back to 0 whenever they do.
            if not alphaHooked[name] and hooksecurefunc then
                alphaHooked[name] = true
                pcall(hooksecurefunc, frame, "SetAlpha", KeepHidden)
            end
            pcall(frame.SetAlpha, frame, 0)
        end
    end
    hidingGossip = true
    hideToken = hideToken + 1
    local token = hideToken
    if C_Timer and C_Timer.After then
        C_Timer.After(HIDE_SAFETY, function()
            if token == hideToken then
                ShowGossipWindows()
            end
        end)
    end
end
addon.HideGossipWindows = HideGossipWindows

-- At GOSSIP_CLOSED: Dialogue UI fades its window out after the chat ends, so
-- its alpha is given back once that is over, not at once.
local CLOSE_FADE = 0.6
local function ShowGossipWindowsAfterClose()
    if not hidingGossip then
        return
    end
    hideToken = hideToken + 1
    local token = hideToken
    if C_Timer and C_Timer.After then
        C_Timer.After(CLOSE_FADE, function()
            if token == hideToken then
                ShowGossipWindows()
            end
        end)
    else
        ShowGossipWindows()
    end
end

-- --------------------------------------------------------------------------
-- Greeting silenced from the click (muteGreetingOnClick, with muteGossip;
-- player request 2026-12-04, as Spoken does it). The game starts an NPC's
-- greeting as you right-click it, before the gossip window opens, so muting
-- only when SpeakStone's line starts let the first half-second of Blizzard's
-- greeting through on a first chat. Right-clicking an NPC SpeakStone has a
-- greeting for mutes the Dialog channel there and then; if no line of ours
-- starts within MUTE_AHEAD seconds (no window, a greeting we do not voice, a
-- vendor skipped), the channel is given back.
-- --------------------------------------------------------------------------
local MUTE_AHEAD = 1.5
local muteAheadTimer

local function OursSpeaking()
    local cur = addon.activeSound
    return cur and (cur.isPlaying or cur.nextSoundTimer) and true or false
end

local function EndMuteAhead()
    if not muteAheadTimer then
        return
    end
    muteAheadTimer:Cancel()
    muteAheadTimer = nil
    -- A line of ours that is speaking gives the channel back itself when it ends.
    if not OursSpeaking() then
        UnmuteDialogChannel()
    end
end

local function HasGreetingFor(npcID)
    if not npcID or addon.GossipClipAutoplayState(npcID) == "suppressed" then
        return false
    end
    return FindSound(SexTakeCandidates("npc" .. npcID .. "_gossip1")) ~= nil
end

local function MuteGreetingOnClick(button)
    local db = SpeakStone_MainDB
    if button ~= "RightButton" or not db or not db.muteGossip or db.muteGreetingOnClick == false
        or db.IsPaused or not AutoPlayAllowed("autoPlayGossip") or QuestQueueHolds() then
        return
    end
    local unit = "mouseover"
    local ok, usable = pcall(function()
        return UnitExists(unit) and not UnitIsPlayer(unit) and not UnitCanAttack("player", unit)
            and not UnitIsDead(unit)
    end)
    if not ok or IsSecret(usable) or not usable then
        return
    end
    local guid = UnitGUID(unit)
    if not guid or IsSecret(guid) then
        return
    end
    local npcID = CreatureIDFromGUID(guid)
    if not npcID or IsSecret(npcID) or not HasGreetingFor(npcID) then
        return
    end
    MuteDialogChannel()
    if muteAheadTimer then
        muteAheadTimer:Cancel()
    end
    muteAheadTimer = C_Timer.NewTimer(MUTE_AHEAD, function()
        muteAheadTimer = nil
        if not OursSpeaking() then
            UnmuteDialogChannel()
        end
    end)
end

if WorldFrame and WorldFrame.HookScript then
    WorldFrame:HookScript("OnMouseDown", function(_, button)
        local ok, err = pcall(MuteGreetingOnClick, button)
        if not ok then
            DebugPrint("SpeakStone: greeting mute: " .. tostring(err))
        end
    end)
end

local currentItemName = nil
local currentItemPage = 1
local itemAudioTimer = nil
-- The book being read aloud, which can outlive its window (keepReadingBooks).
-- `page` is the page currently playing; the next one is queued when it ends.
local bookReading = nil
local UpdateBookButton

-- Some titles are shared by books with different text: 65 of them in the
-- server data measured 2026-09-28 ("Placard", "Memorial Plaque", "Singed
-- Page"...), so a title alone can play the wrong book. Each book is also keyed
-- by the first words of its FIRST page, captured when it opens (books always
-- open on page 1), so the key stays the same while it reads on through later
-- pages. The pipeline names those clips <title>_<first six words>_page<n>.
-- Must match book_slug() in tools/: lowercase, keep a-z0-9 and spaces, first
-- six words joined by "_".
local BOOK_SLUG_WORDS = 6
-- book_slug()/clean() in tools/ use Python's \s, which counts a non-breaking
-- space as a space, and clean() trims "_" from both ends; Lua's %s does
-- neither, so such titles missed their clip (2026-10-08).
local NBSP = "\194\160"
local bookSlugs = {}

local function BookSlug(text)
    local slug
    pcall(function()
        local words = {}
        for w in text:gsub(NBSP, " "):lower():gsub("[^%w%s]", ""):gmatch("%S+") do
            words[#words + 1] = w
            if #words >= BOOK_SLUG_WORDS then break end
        end
        if #words > 0 then slug = table.concat(words, "_") end
    end)
    return slug
end

local function RememberBookSlug(itemLink)
    if not itemLink or (ItemTextGetPage() or 1) ~= 1 then return end
    local text = ItemTextGetText()
    local slug = text and text ~= "" and BookSlug(text)
    bookSlugs[itemLink] = slug or nil
end

-- Returns true when a clip was found and started (or scheduled).
-- `immediate` skips the autoplay delay: used when the next page follows on.
local function PlayItemAudioDirect(itemLink, page, immediate)
    page = page or 1
    local itemID
    if itemLink then
        pcall(function()
            itemID = tonumber(itemLink:match("item:(%d+)"))
        end)
    end
    local baseNames = {}

    -- The title in the client's language (Locales/<locale>.lua): the English names below never match it.
    local localBase = itemLink and addon.LocalizedBookBase and addon.LocalizedBookBase(itemLink)
    if localBase then
        table.insert(baseNames, localBase .. "_page" .. page)
    end

    if itemID then
        table.insert(baseNames, "item" .. itemID .. "_page" .. page)
    elseif itemLink then
        local clean
        local ok = pcall(function()
            clean = itemLink:gsub(NBSP, " "):lower():gsub("[^%w%s]", ""):gsub("%s+", "_")
                :gsub("^_+", ""):gsub("_+$", "")
        end)
        if ok and clean and clean ~= "" then
            -- Title + first-page words first: the only name that tells apart
            -- two books sharing a title.
            local slug = bookSlugs[itemLink]
            if slug then
                table.insert(baseNames, clean .. "_" .. slug .. "_page" .. page)
            end
            table.insert(baseNames, "item_" .. clean .. "_page" .. page)
            table.insert(baseNames, clean .. "_page" .. page)
        end
    end

    local soundFile, soundPath, duration
    if #baseNames > 0 then
        soundFile, soundPath, duration = FindSound(baseNames)
    end

    if not soundPath then
        if #baseNames > 0 then
            local displayName = itemID and ("item " .. itemID) or ("'" .. itemLink .. "'")
            local reportKey = baseNames[1]
            if not addon.reportedMissing[reportKey] then
                addon.reportedMissing[reportKey] = true
                DebugPrint("SpeakStone: no audio for " .. displayName .. " (page " .. page .. ")")
            end
        end
        -- Turning to a silent page of the book being read moves the reading
        -- there, so it stops; any other silent book or plaque leaves a quest
        -- line or another book still being heard alone.
        if bookReading and bookReading.link == itemLink then
            -- Keep the quest queue: this is also how the read-on chain ends (onFinished asks for the page after
            -- the last), and clearing it here dropped every quest line waiting behind the book.
            StopCurrentSound(true)
        else
            YieldToSilentWindow()
        end
        return false
    end

    local cur = GetCurrentSound()
    -- Turning a page of the book being read moves the reading there; it never queues behind its own book.
    local sameBook = cur and cur.textType == "item" and bookReading and bookReading.link == itemLink
    local queueing = SpeakStone_MainDB.queueQuestSpeech and not immediate and not sameBook and cur
        and cur.questID and cur.textType ~= "gossip" and (cur.isPlaying or cur.nextSoundTimer)

    local soundData = {
        questID = baseNames[1],
        textType = "item",
        soundFile = soundFile,
        soundPath = soundPath,
        duration = duration,
        page = page,
    }
    -- The page's text, for the speech frame. Only the page on screen can be
    -- read, so later pages reached with the book closed carry none.
    pcall(function()
        soundData.title = ItemTextGetItem()
        if ItemTextFrame and ItemTextFrame:IsShown() and ItemTextGetPage() == page then
            local text = ItemTextGetText()
            if type(text) == "string" and not IsSecret(text) and text ~= "" then
                soundData.text = text
            end
        end
    end)
    if IsSecret(soundData.title) or soundData.title == "" then
        soundData.title = nil
    end
    -- Book closed (the reading carries on after the player walks away): the
    -- window has no text to read, so use the page text shipped in BookTexts.lua,
    -- keyed by the clip's own name.
    if not soundData.text and type(SpeakStone_BookTexts) == "table" and type(soundFile) == "string" then
        local base = soundFile:match("^(.-)_page%d+%.")
        local pageTexts = base and SpeakStone_BookTexts[base]
        local t = type(pageTexts) == "table" and pageTexts[page]
        if type(t) == "string" and t ~= "" then
            soundData.text = t
        end
    end
    -- Read the whole book: when this page ends on its own, the next page
    -- follows. The chain stops at the first page with no audio, or as soon
    -- as anything else replaces this clip (StopCurrentSound never calls
    -- onFinished). onStart marks this book as the one being read, also when
    -- the page waited in the quest queue first: until 2026-12-21 a queued
    -- book had neither and stopped after page 1.
    soundData.onStart = function()
        bookReading = { link = itemLink, page = page }
        if UpdateBookButton then UpdateBookButton() end
    end
    if SpeakStone_MainDB.keepReadingBooks ~= false then
        soundData.onFinished = function()
            if bookReading and bookReading.link == itemLink and bookReading.page == page then
                if not PlayItemAudioDirect(itemLink, page + 1, true) then
                    bookReading = nil
                    if addon.PlayNextQueued and addon.speechQueue and #addon.speechQueue > 0 then
                        addon.PlayNextQueued()
                    end
                end
                if UpdateBookButton then UpdateBookButton() end
            end
        end
    end
    if queueing then
        -- Same queue handling as quest lines: counter, duplicate check, the speech bar told.
        EnqueueSpeech(soundData)
        DebugPrint("SpeakStone: queued item " .. (itemID and ("item " .. itemID) or ("'" .. itemLink .. "'")) .. " (page " .. page .. ")")
        return true
    end

    -- Clear current sound but preserve the quest queue
    StopCurrentSound(true)
    addon.activeSound = soundData
    DebugPrint("SpeakStone: playing " .. (itemID and ("item " .. itemID) or ("'" .. itemLink .. "'")) .. " (page " .. page .. ")")

    soundData.onStart()

    -- Same autoplay delay as the quest path above -- this was missing here,
    -- so item/book narration always started instantly regardless of the
    -- slider.
    if not immediate and SpeakStone_MainDB.autoPlayEnabled and not SpeakStone_MainDB.muteGossip then
        ScheduleSound(soundData, tonumber(SpeakStone_MainDB.autoPlayDelay) or 1.0)
    else
        DoPlaySound(soundData)
    end
    if UpdateBookButton then UpdateBookButton() end
    return true
end

local function BookIsReading()
    local cur = GetCurrentSound()
    return bookReading ~= nil and cur ~= nil and cur.textType == "item"
end

local function StopBook()
    bookReading = nil
    if BookIsReading() or (GetCurrentSound() and GetCurrentSound().textType == "item") then
        StopCurrentSound()
    end
    if UpdateBookButton then UpdateBookButton() end
end
addon.StopBook = StopBook

-- Defined below, but hooked from here. A forward declaration rather than a
-- global, which is what let the hook reach it before.
local PlayItemAudio

local function HookDialogueUI()
    if addon.QuestTextSyncHook then
        addon.QuestTextSyncHook()
    end
    if DUIBookFrame and not addon.duiHooked then
        if type(DUIBookFrame.ScrollToPage) == "function" and type(DUIBookFrame.ScrollTo) == "function" then
            addon.duiHooked = true
            hooksecurefunc(DUIBookFrame, "ScrollToPage", function(self, page)
                if self:IsShown() and page and page > 0 and page ~= currentItemPage and currentItemName then
                    PlayItemAudio(page)
                end
            end)
            hooksecurefunc(DUIBookFrame, "ScrollTo", function(self, offset)
                if self:IsShown() and offset == 0 and currentItemPage ~= 1 and currentItemName then
                    PlayItemAudio(1)
                end
            end)
        end
    end
end

function PlayItemAudio(page)
    local itemLink = ItemTextGetItem()
    if IsSecret(itemLink) then itemLink = nil end
    if not itemLink or itemLink == "" then
        if DUIBookFrame and DUIBookFrame.Header and DUIBookFrame.Header.Title then
            pcall(function()
                local t = DUIBookFrame.Header.Title:GetText()
                if not IsSecret(t) then itemLink = t end
            end)
        end
    end
    if not itemLink or itemLink == "" then
        return
    end

    HookDialogueUI()

    -- Explicit page requested (e.g. user clicked page 1, 2, 3, 4 tab or scrolled)
    if page then
        currentItemPage = page
        currentItemName = itemLink
        -- Turning to the page the reading has already reached: carry on,
        -- don't restart it.
        if bookReading and bookReading.link == itemLink and bookReading.page == page and BookIsReading() then
            return
        end
        if itemAudioTimer then
            itemAudioTimer:Cancel()
            itemAudioTimer = nil
        end
        PlayItemAudioDirect(itemLink, page)
        return
    end

    -- Reopening a book that is still being read aloud: leave it running.
    if itemLink ~= currentItemName and bookReading and bookReading.link == itemLink and BookIsReading() then
        currentItemName = itemLink
        currentItemPage = ItemTextGetPage() or 1
        return
    end

    -- Initial opening event from game: always start on Page 1
    if itemLink ~= currentItemName then
        currentItemName = itemLink
        currentItemPage = 1
        RememberBookSlug(itemLink)

        if itemAudioTimer then
            itemAudioTimer:Cancel()
            itemAudioTimer = nil
        end

        -- Cancellable, for the same reason as the quest delay above.
        itemAudioTimer = C_Timer.NewTimer(0.1, function()
            itemAudioTimer = nil
            if currentItemName == itemLink then
                PlayItemAudioDirect(itemLink, 1)
            end
        end)
    else
        -- Standard Blizzard UI only: DialogueUI pre-fetches pages 2..N via
        -- ItemTextNextPage() before DUIBookFrame is shown, with ItemTextFrame
        -- unregistered and hidden. Following ITEM_TEXT_READY while ItemTextFrame
        -- is hidden played every cached page in order and landed on the last page.
        if ItemTextFrame and ItemTextFrame:IsShown() and (not DUIBookFrame or not DUIBookFrame:IsShown()) then
            local p = ItemTextGetPage() or 1
            if p ~= currentItemPage then
                currentItemPage = p
                -- Follow the player's page turn, unless the reading is
                -- already on that page (it moves ahead on its own).
                if not (bookReading and bookReading.link == itemLink and bookReading.page == p and BookIsReading()) then
                    PlayItemAudioDirect(itemLink, p, true)
                end
            end
        end
    end
end

-- The saved Dialog volume, held while narration is muting the channel.
-- A global here meant any other addon writing the same name could strand the
-- player's dialogue at zero.
local originalDialogVolume = nil

addon.PlayQuestAudio = PlayQuestAudio
addon.PlayGossipAudio = PlayGossipAudio
addon.PlayItemAudio = PlayItemAudio

-- --------------------------------------------------------------------------
-- Play button on Blizzard's gossip window, beside Goodbye. Shown and hidden
-- with Read Quest (showQuestButton). Dialogue UI and Immersion hide this
-- window; Dialogue UI's own play button covers greetings there.
-- --------------------------------------------------------------------------
local gossipButton

local function CurrentGossipNPC()
    local guid = UnitGUID("npc")
    if not guid or IsSecret(guid) then
        return nil
    end
    return CreatureIDFromGUID(guid)
end

local function GossipClipShowing()
    local npcID = CurrentGossipNPC()
    if not npcID then
        return nil
    end
    local ok, text = pcall(C_GossipInfo.GetText)
    return addon.GossipClipFor(npcID, ok and text or nil)
end

local function GossipPlaying()
    local cur = GetCurrentSound()
    local npcID = CurrentGossipNPC()
    return cur and npcID and cur.textType == "gossip" and cur.questID == "npc" .. npcID and cur.isPlaying
end

-- This NPC's greeting, paused (addon.PauseSound).
local function GossipPaused()
    local npcID = CurrentGossipNPC()
    local paused = addon.PausedSound and addon.PausedSound("npc" .. tostring(npcID))
    return npcID and paused and paused.textType == "gossip"
end

addon.CurrentGossipNPC = CurrentGossipNPC

function addon.UpdateGossipButton()
    if not gossipButton then
        return
    end
    gossipButton:SetShown(SpeakStone_MainDB.showQuestButton ~= false)
    gossipButton:SetText(GossipPlaying() and "Pause" or (GossipPaused() and "Resume" or "Play"))
end

function addon.InitGossipButton()
    if gossipButton or not GossipFrame then
        return
    end
    gossipButton = CreateFrame("Button", "SpeakStoneGossipButton", GossipFrame, "UIPanelButtonTemplate")
    gossipButton:SetSize(64, 22)
    local panel = GossipFrame.GreetingPanel
    local goodbye = (panel and panel.GoodbyeButton) or _G.GossipFrameGreetingGoodbyeButton
    if goodbye then
        gossipButton:SetPoint("RIGHT", goodbye, "LEFT", -6, 0)
    else
        gossipButton:SetPoint("BOTTOMRIGHT", GossipFrame, "BOTTOMRIGHT", -110, 4)
    end
    addon.SetUpPlayButton(gossipButton, {
        kind = "gossip", title = "Read this greeting",
        hint = "Left-click: play, pause, resume. Shift-click: from the top.",
        onClick = function()
            if GossipPlaying() and not IsShiftKeyDown() then
                addon.PauseSound()
            elseif GossipPaused() and not IsShiftKeyDown() then
                addon.ResumeSound()
            elseif GossipClipShowing() then
                PlayGossipAudio(true)
            else
                print("|cffffd100SpeakStone:|r no voice for this greeting yet.")
            end
            addon.UpdateGossipButton()
        end,
        voiced = function() return GossipClipShowing() ~= nil end,
    })
    GossipFrame:HookScript("OnShow", addon.UpdateGossipButton)
    addon.UpdateGossipButton()
end

function addon.RefreshPlayLabels()
    addon.UpdateGossipButton()
    if UpdateBookButton then
        UpdateBookButton()
    end
    addon.RefreshQuestPlayButtons()
end

-- Play/Stop on the book window itself (owner, 2026-09-28). Play reads from
-- the page on screen to the end of the book; Stop ends the reading, open or
-- closed. Built lazily: ItemTextFrame belongs to Blizzard's UI.
local bookButton
function UpdateBookButton()
    if bookButton then
        bookButton:SetText(BookIsReading() and "Stop" or "Play")
    end
end
local function EnsureBookButton()
    if bookButton or not ItemTextFrame then
        return
    end
    bookButton = CreateFrame("Button", "SpeakStoneBookButton", ItemTextFrame, "UIPanelButtonTemplate")
    bookButton:SetSize(64, 22)
    bookButton:SetPoint("TOPRIGHT", ItemTextFrame, "TOPRIGHT", -30, -28)
    bookButton:SetFrameStrata("HIGH")
    addon.SetUpPlayButton(bookButton, {
        kind = "book", title = "Read this book",
        hint = "Left-click: read from this page on, or stop it while it reads.",
        onClick = function()
            if BookIsReading() then
                StopBook()
                return
            end
            local link = ItemTextGetItem()
            if link and link ~= "" then
                local page = ItemTextGetPage() or 1
                if page == 1 then RememberBookSlug(link) end
                currentItemName = link
                currentItemPage = page
                if not PlayItemAudioDirect(link, page, true) then
                    DebugPrint("SpeakStone: no audio for this page.")
                end
            end
            UpdateBookButton()
        end,
    })
    bookButton:SetScript("OnShow", UpdateBookButton)
    UpdateBookButton()
end
addon.EnsureBookButton = EnsureBookButton

local function OnPlayerLogout()
    local currentSound = GetCurrentSound()
    if currentSound then
        if currentSound.nextSoundTimer then
            currentSound.nextSoundTimer:Cancel()
        end
        if currentSound.endTimer then
            currentSound.endTimer:Cancel()
        end
    end
    UnmuteDialogChannel()
    RestoreDuckedSounds()
end

-- Keybindings
BINDING_HEADER_SPEAKSTONE = "SpeakStone"
BINDING_NAME_PLAYACTIVEQUEST = "Play active quest voiceover"
BINDING_NAME_SPEAKSTONEPAUSE = "Pause / resume narration"

-- Event Handling for Quest Dialog Events
local questEventFrame = CreateFrame("Frame")
questEventFrame:RegisterEvent("ADDON_LOADED")
questEventFrame:RegisterEvent("QUEST_DETAIL")
questEventFrame:RegisterEvent("QUEST_PROGRESS")
questEventFrame:RegisterEvent("QUEST_COMPLETE")
questEventFrame:RegisterEvent("QUEST_FINISHED")
questEventFrame:RegisterEvent("GOSSIP_SHOW")
questEventFrame:RegisterEvent("QUEST_GREETING")
questEventFrame:RegisterEvent("GOSSIP_CLOSED")
questEventFrame:RegisterEvent("ITEM_TEXT_READY")
questEventFrame:RegisterEvent("ITEM_TEXT_CLOSED")
-- A vendor / trainer / flight master / bank window closing (player report d4c409c6, 2026-12-18: "window closes and
-- voice continues even with setting"). pcall: not every client has every one of these.
for _, closeEvent in ipairs({ "MERCHANT_CLOSED", "TRAINER_CLOSED", "TAXIMAP_CLOSED", "BANKFRAME_CLOSED",
        "AUCTION_HOUSE_CLOSED", "GUILDBANKFRAME_CLOSED", "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" }) do
    pcall(questEventFrame.RegisterEvent, questEventFrame, closeEvent)
end
local SERVICE_CLOSE_EVENTS = {
    MERCHANT_CLOSED = true, TRAINER_CLOSED = true, TAXIMAP_CLOSED = true, BANKFRAME_CLOSED = true,
    AUCTION_HOUSE_CLOSED = true, GUILDBANKFRAME_CLOSED = true, PLAYER_INTERACTION_MANAGER_FRAME_HIDE = true,
}

local function OnQuestEvent(self, event, ...)
    if event == "ADDON_LOADED" then
        HookDialogueUI()
        -- ADDON_LOADED keeps firing for every on-demand addon the client
        -- loads all session. The hook is the only reason to listen, so once
        -- it is installed there is nothing left to wait for.
        if addon.duiHooked then
            self:UnregisterEvent("ADDON_LOADED")
        end
        return
    end
    -- Gossip and Items have no questID and their own lookup, so they are handled before
    -- anything below assumes one exists.
    if event == "GOSSIP_SHOW" then
        local service = ServiceToSkipTo()
        if service then
            HideGossipWindows()
        else
            -- A chat we are not skipping (Shift, another NPC) is seen at once.
            ShowGossipWindows()
        end
        if service and not SpeakStone_MainDB.serviceGossipRead then
            if SkipToService(service) then
                EndMuteAhead()
                return
            end
            ShowGossipWindows()
            service = nil
        end
        if AutoPlayAllowed("autoPlayGossip") and not QuestQueueHolds() then
            PlayGossipAudio()
        end
        if service then
            -- Read as the service opens: the gossip window closing under the
            -- greeting is not the player walking away from it.
            local cur = GetCurrentSound()
            if cur and cur.textType == "gossip" then
                cur.serviceOpened = true
            end
            if not SkipToService(service) then
                ShowGossipWindows()
            end
        end
        -- The click muted the greeting for a line that did not come.
        EndMuteAhead()
        return
    elseif event == "GOSSIP_CLOSED" then
        addon.blindGossipPlayedGUID = nil
        ShowGossipWindowsAfterClose()
        -- Closing the gossip window ends the gossip, not a book or quest line
        -- still being read from a window closed earlier (keepReading*).
        local cur = GetCurrentSound()
        DebugPrint(string.format("GOSSIP_CLOSED: stopOnClose=%s playing=%s type=%s",
            tostring(SpeakStone_MainDB.stopDialogueOnClose), tostring(cur and cur.soundFile), tostring(cur and cur.textType)))
        if SpeakStone_MainDB.stopDialogueOnClose and cur and cur.textType == "gossip" and not cur.serviceOpened then
            StopCurrentSound()
        end
        return
    elseif SERVICE_CLOSE_EVENTS[event] then
        -- A greeting read as a service opened outlives the gossip window (serviceOpened above), but the service window
        -- closing is the player leaving: with "Stop reading when the window closes" on, the greeting stops there.
        -- Until 2026-12-18 nothing stopped it (player report d4c409c6). The interaction manager's hide also fires for
        -- the gossip and quest windows themselves; those are GOSSIP_CLOSED's and QUEST_FINISHED's to handle.
        if event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
            local kind = ...
            local types = Enum and Enum.PlayerInteractionType
            if not types or kind == types.Gossip or kind == types.QuestGiver then
                return
            end
        end
        local cur = GetCurrentSound()
        if SpeakStone_MainDB.stopDialogueOnClose and cur and cur.textType == "gossip" and cur.serviceOpened then
            DebugPrint(event .. ": service window closed, stopping " .. tostring(cur.soundFile))
            StopCurrentSound()
        end
        return
    elseif event == "ITEM_TEXT_READY" then
        EnsureBookButton()
        UpdateBookButton()
        if AutoPlayAllowed("autoPlayItemText") then
            PlayItemAudio()
        end
        return
    elseif event == "QUEST_GREETING" then
        -- A quest giver offering several quests opens this window instead of gossip.
        if AutoPlayAllowed("autoPlayGossip") and not QuestQueueHolds() then
            local ok, text = pcall(GetGreetingText)
            if ok and not IsSecret(text) and type(text) == "string" and text ~= "" then
                PlayGossipAudio(nil, text)
            end
        end
        return
    elseif event == "ITEM_TEXT_CLOSED" then
        currentItemName = nil
        currentItemPage = 1
        if itemAudioTimer then
            itemAudioTimer:Cancel()
            itemAudioTimer = nil
        end
        -- Keep reading after the book is closed (owner, 2026-09-28): shut the
        -- book, get back on the road, hear the rest. Only a book that is
        -- actually being read carries on; anything else stops as before.
        -- With "Stop narration when the window closes" on, that wins and the
        -- book stops (2026-11-16, same player report as QUEST_FINISHED below);
        -- keepReadingBooks applies when the option is off.
        if SpeakStone_MainDB.stopDialogueOnClose then
            local cur = GetCurrentSound()
            if cur and cur.textType == "item" then
                StopCurrentSound(true)
            end
            bookReading = nil
        end
        return
    end

    -- Map event to appropriate textType
    local textType = ""
    if event == "QUEST_DETAIL" then
        textType = "description"
    elseif event == "QUEST_PROGRESS" then
        textType = "progress"
    elseif event == "QUEST_COMPLETE" then
        textType = "completion"
    end

    if textType ~= "" and AutoPlayAllowed("autoPlayQuests") then
        if ((QuestMapFrame and QuestMapFrame:IsVisible()) or (addon.KTDetailsQuestID and addon.KTDetailsQuestID()))
            and not (QuestFrame and QuestFrame:IsVisible()) then
            if not SpeakStone_MainDB.autoPlayInQuestMap then
                lastTextType = textType
                return
            end
        end
        PlayQuestAudio(textType)  -- Call PlayQuestAudio with textType from event
        if event == "QUEST_DETAIL" and addon.MaybeAutoAccept then
            addon.MaybeAutoAccept()
        end
    elseif event == "QUEST_DETAIL" then
        -- Auto-accept doesn't depend on narration being on.
        if addon.MaybeAutoAccept then
            addon.MaybeAutoAccept()
        end
    end
    if event == "QUEST_FINISHED" then
        -- /ssdebug: what closing the window found, so "it kept playing" can be told apart from "the
        -- close never arrived" or "the option reads off" (2026-11-16, owner retest of the fix below).
        local cur = GetCurrentSound()
        DebugPrint(string.format("QUEST_FINISHED: stopOnClose=%s playing=%s type=%s autoAccepted=%s",
            tostring(SpeakStone_MainDB.stopDialogueOnClose), tostring(cur and cur.soundFile),
            tostring(cur and cur.textType), tostring(cur and cur.autoAccepted)))
    end
    if event == "QUEST_FINISHED" and SpeakStone_MainDB.stopDialogueOnClose then
        -- "Stop narration when the window closes" means exactly that, and it
        -- wins over keepReadingQuests and the quest queue. Until 2026-11-16
        -- either of those kept a playing quest line going, so the option did
        -- nothing for quests (player report: "I close the convo and it keeps
        -- playing when I walk away"). keepReadingQuests still applies when
        -- this option is off. The one exception is auto-accept: it closes the
        -- window itself, the player did not walk away, so the line goes on.
        local cur = GetCurrentSound()
        if not (cur and cur.autoAccepted) then
            StopCurrentSound() -- clears the queue too: the player left the conversation
        end
    end

    lastTextType = textType
end
questEventFrame:SetScript("OnEvent", function(self, event, ...)
    addon.Timed("quest event " .. tostring(event), OnQuestEvent, self, event, ...)
end)

-- Blizzard's own voiced lines. Nothing reports when the game plays one, but
-- the two ways a quest's story beats get spoken both announce themselves:
--
-- * Talking heads (retail). Always voiced, and the line's length is known.
--   Narration still waiting holds until it ends; narration already playing
--   stops, since the talking head is the newer beat and it is Blizzard's
--   own performance. It isn't replayed afterwards: by then the player has
--   moved on from the window it belonged to.
-- * An NPC speaking aloud in chat (/say, /yell, whisper, party). Most of
--   these have no voice at all, and the client never says which do, so
--   VoicedLines.lua (tools/build_voiced_lines.py) lists the ones Blizzard's
--   own data marks as voiced. A listed line, from any NPC, wins the same way
--   a talking head does. An unlisted one only counts from the NPC being
--   narrated for -- the list holds only what the client ships, mostly
--   current content -- and then only holds back narration that hasn't
--   started, rather than cutting it off for a line that may well be silent.
--   Either way the length is guessed from the text.
local NPC_CHARS_PER_SECOND = 15
local TALKINGHEAD_LINE_GAP = 2

local function EstimateSpokenSeconds(text)
    if type(text) ~= "string" or IsSecret(text) then
        return 3
    end
    return math.min(20, math.max(2, #text / NPC_CHARS_PER_SECOND))
end

-- Text hash shared with the build script and the harvester. Same arithmetic
-- as line_hash in tools/build_voiced_lines.py: exact in a double, so it
-- agrees across Lua 5.1 and Python byte for byte.
local byte = string.byte
local function HashText(text)
    local h = 0
    for i = 1, #text do
        h = (h * 31 + byte(text, i)) % 4294967296
    end
    return h
end
addon.HashText = HashText

local voicedName

-- Whole words only (ReplaceWholeWord): BroadcastText has "$n" only where the name goes, so a player called "Storm"
-- must not turn "Stormwind" into "$nwind".
local function VoicedLineHash(text)
    if voicedName then
        text = ReplaceWholeWord(text, voicedName, "$n")
    end
    text = text:gsub("[ \t\r\n]+", " "):gsub("^ ", ""):gsub(" $", "")
    return HashText(text)
end

-- Every NPC chat line is checked twice (here and by the harvester) on the
-- same frame, and city chatter is a firehose: remember the last answer.
local lastVoicedText, lastVoicedResult

-- Shaped the way the build script shapes BroadcastText: the player's name
-- back to "$n", whitespace runs to one space, trimmed.
local function IsKnownVoicedLine(text)
    if type(SpeakStone_VoicedLines) ~= "table"
        or SpeakStone_VoicedLinesLocale ~= GetLocale()
        or type(text) ~= "string" or IsSecret(text) or text == "" then
        return false
    end
    if not voicedName then
        local name = UnitName("player")
        if type(name) == "string" and not IsSecret(name) and name ~= "" then
            voicedName = name
        end
    end
    if text == lastVoicedText then
        return lastVoicedResult
    end
    local ok, hash = pcall(VoicedLineHash, text)
    local result = ok and SpeakStone_VoicedLines[hash] ~= nil
    lastVoicedText, lastVoicedResult = text, result
    return result
end
addon.IsKnownVoicedLine = IsKnownVoicedLine

-- A talking head cut a queued quest line off: the rest of the queue waits
-- for the NPC to finish (and the usual gap), then carries on. Re-checks on
-- firing, since another line may have pushed the voice back or the player
-- may have started something else meanwhile.
local queueResumeTimer
local function ResumeQueueAfterNPCVoice()
    if queueResumeTimer then
        queueResumeTimer:Cancel()
    end
    local wait = math.max(0, npcVoiceEndsAt - GetTime() + NPCVoiceGap())
    queueResumeTimer = C_Timer.NewTimer(wait, function()
        queueResumeTimer = nil
        -- A line the NPC paused (and nobody has resumed, stopped or replaced since) comes first.
        local npcPaused = addon.pausedSound and addon.pausedSound.byNPC
        if GetCurrentSound() or (not npcPaused and #addon.speechQueue == 0) then
            return
        end
        if npcVoiceEndsAt + NPCVoiceGap() > GetTime() then
            ResumeQueueAfterNPCVoice()
            return
        end
        if npcPaused then
            addon.ResumeSound()
        else
            addon.PlayNextQueued()
        end
    end)
end

local function NoteNPCVoice(seconds, interruptPlaying)
    if not SpeakStone_MainDB or not YieldingToNPCVoice() then
        return
    end
    npcVoiceEndsAt = math.max(npcVoiceEndsAt, GetTime() + seconds)
    local current = GetCurrentSound()
    if not current then
        return
    end
    if current.isPlaying then
        if interruptPlaying then
            -- A quest line or book is paused, not dropped, by a voiced NPC line (a talking head from a world event):
            -- it picks up again when the NPC has finished, at the chunk it stopped in (ClipChunks.lua) or from the
            -- top, and the queue carries on after it (owner, 2026-11-23 prototype). A greeting stops: its window
            -- has usually gone by then.
            if current.textType ~= "gossip" and addon.PauseSound() then
                DebugPrint("SpeakStone: an NPC started speaking -- pausing narration until it finishes")
                addon.pausedSound.byNPC = true
                ResumeQueueAfterNPCVoice()
            else
                DebugPrint("SpeakStone: an NPC started speaking -- stopping narration")
                -- Queued quests are paused, not dropped, by a voiced NPC line.
                local holdQueue = current.questID and current.textType ~= "gossip" and #addon.speechQueue > 0
                    and SpeakStone_MainDB.queueQuestSpeech
                StopCurrentSound(holdQueue)
                if holdQueue then
                    ResumeQueueAfterNPCVoice()
                end
            end
        end
    elseif current.nextSoundTimer then
        ScheduleSound(current, 0)
    end
end

-- Whether a chat line came from the NPC being talked to or narrated for.
-- Compared inside pcall: in restricted content these can be secret values,
-- which refuse comparison outright.
local function MatchesSender(value, sender, guid)
    return value == guid or value == sender
end

local function IsCandidate(value, sender, guid)
    if not value or IsSecret(value) then
        return false
    end
    local ok, match = pcall(MatchesSender, value, sender, guid)
    return ok and match
end

-- No table or closures per call: this runs for every NPC chat line.
local function IsNarratedNPC(sender, guid)
    local current = GetCurrentSound()
    return IsCandidate(UnitGUID("npc"), sender, guid)
        or IsCandidate(UnitName("npc"), sender, guid)
        or (current and (IsCandidate(current.npcGUID, sender, guid)
            or IsCandidate(current.npcName, sender, guid))) or false
end

local npcVoiceFrame = CreateFrame("Frame")
-- pcall: talking heads are retail-only, and registering an event the client
-- doesn't have is an error on Classic.
for _, event in ipairs({
    "TALKINGHEAD_REQUESTED", "TALKINGHEAD_CLOSE",
    "CHAT_MSG_MONSTER_SAY", "CHAT_MSG_MONSTER_YELL",
    "CHAT_MSG_MONSTER_WHISPER", "CHAT_MSG_MONSTER_PARTY",
}) do
    pcall(npcVoiceFrame.RegisterEvent, npcVoiceFrame, event)
end
npcVoiceFrame:SetScript("OnEvent", function(_, event, ...)
    if event == "TALKINGHEAD_REQUESTED" then
        if not (C_TalkingHead and C_TalkingHead.GetCurrentLineInfo) then
            return
        end
        local ok, _, _, vo, duration, lineNumber, numLines, _, text = pcall(C_TalkingHead.GetCurrentLineInfo)
        if not ok or not vo or IsSecret(vo) or vo <= 0 then
            return
        end
        if IsSecret(duration) or not duration or duration <= 0 then
            duration = EstimateSpokenSeconds(text)
        end
        -- A multi-line talking head pauses between lines. Without cover for
        -- that pause, a held clip starts in it and is cut off by the next
        -- line a moment later. The next line's own event resets the wait,
        -- and TALKINGHEAD_CLOSE lets go early if the conversation ends.
        if type(lineNumber) == "number" and type(numLines) == "number"
            and not IsSecret(lineNumber) and not IsSecret(numLines)
            and lineNumber < numLines then
            duration = duration + TALKINGHEAD_LINE_GAP
        end
        NoteNPCVoice(duration, true)
    elseif event == "TALKINGHEAD_CLOSE" then
        -- Closing a talking head silences it, so there is nothing left to
        -- wait for: let a held clip go now instead of on the old estimate.
        npcVoiceEndsAt = math.min(npcVoiceEndsAt, GetTime())
        local current = GetCurrentSound()
        if current and not current.isPlaying and current.nextSoundTimer and SpeakStone_MainDB then
            ScheduleSound(current, 0)
        end
    else
        -- Nothing below has any effect unless narration yields to NPC
        -- voices, so skip the hashing for every chat line when it doesn't.
        if not SpeakStone_MainDB or not YieldingToNPCVoice() then
            return
        end
        local text, sender = ...
        local guid = select(12, ...)
        if IsKnownVoicedLine(text) then
            NoteNPCVoice(EstimateSpokenSeconds(text), true)
        elseif IsNarratedNPC(sender, guid) then
            NoteNPCVoice(EstimateSpokenSeconds(text), false)
        end
    end
end)

local logoutFrame = CreateFrame("Frame")
logoutFrame:RegisterEvent("PLAYER_LOGOUT")
logoutFrame:SetScript("OnEvent", OnPlayerLogout)

-- Slash command to toggle auto-play
SLASH_SPEAKSTONEAUTO1, SLASH_SPEAKSTONEAUTO2, SLASH_SPEAKSTONEAUTO3 = '/qrauto', '/ssauto', '/speakstoneauto'
SlashCmdList["SPEAKSTONEAUTO"] = function(msg)
    if msg == "on" then
        SpeakStone_MainDB.autoPlayEnabled = true
    elseif msg == "off" then
        SpeakStone_MainDB.autoPlayEnabled = false
    else
        SpeakStone_MainDB.autoPlayEnabled = not SpeakStone_MainDB.autoPlayEnabled
    end
    print("SpeakStone Auto-Play: " .. (SpeakStone_MainDB.autoPlayEnabled and "Enabled" or "Disabled"))
end

-- Slash command to toggle debug messages
SLASH_SPEAKSTONEDEBUG1, SLASH_SPEAKSTONEDEBUG2, SLASH_SPEAKSTONEDEBUG3 = '/qrdebug', '/ssdebug', '/speakstonedebug'
SlashCmdList["SPEAKSTONEDEBUG"] = function(msg)
    if msg == "on" then
        SpeakStone_MainDB.showDebugMessages = true
    elseif msg == "off" then
        SpeakStone_MainDB.showDebugMessages = false
    else
        SpeakStone_MainDB.showDebugMessages = not SpeakStone_MainDB.showDebugMessages
    end
    print("SpeakStone Debug Messages: " .. (SpeakStone_MainDB.showDebugMessages and "Enabled" or "Disabled"))
end

-- The export window, built the first time it is asked for. It used to be
-- created at file scope: a frame, a scroll frame, an edit box, a button and
-- two font strings put together on every login for a window most players
-- open rarely and many never do.
local exportFrame, exportEditBox

local function EnsureExportFrame()
    if exportFrame then
        return exportFrame, exportEditBox
    end

    -- Drawn with UIKit like the settings window and the Guide, so it takes the
    -- theme (Parchment / Stone / Midnight, or Dialogue UI's) instead of
    -- Blizzard's grey frame and red buttons (owner, 2026-11-07).
    local UIK = addon.UIK
    local frame = UIK.Window("SpeakStoneMissingCopyFrame", 560, 440, "Captured Text -- Export to Submit")
    -- Escape closes it like every other addon window. Previously only the edit
    -- box handled Escape, so clicking anywhere else in the frame first left the
    -- player with no way out but the X.
    tinsert(UISpecialFrames, "SpeakStoneMissingCopyFrame")

    local scrollFrame = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    scrollFrame:SetPoint("TOPLEFT", frame, "TOPLEFT", 20, -44)
    -- The scroll area has to end above the button row, or the two overlap.
    scrollFrame:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -38, 66)

    -- The box the export sits in: the theme's inset colour behind the text.
    local well = frame:CreateTexture(nil, "BORDER")
    well:SetPoint("TOPLEFT", scrollFrame, "TOPLEFT", -6, 6)
    well:SetPoint("BOTTOMRIGHT", scrollFrame, "BOTTOMRIGHT", 26, -6)

    local editBox = CreateFrame("EditBox", nil, scrollFrame)
    editBox:SetSize(scrollFrame:GetSize())
    editBox:SetMultiLine(true)
    -- Focus is not taken: the frame opens with everything already selected, and
    -- grabbing focus meant a stray keypress replaced the export the player was
    -- about to copy.
    editBox:SetAutoFocus(false)
    editBox:SetFontObject("ChatFontNormal")
    editBox:SetScript("OnEscapePressed", function() frame:Hide() end)
    scrollFrame:SetScrollChild(editBox)

    -- The edit box draws its own text, which the theme's recolouring does not
    -- reach: white on parchment could not be read.
    local function PaintBox()
        local ui = addon.Theme().ui
        well:SetColorTexture(ui.inset[1], ui.inset[2], ui.inset[3], ui.inset[4] or 1)
        editBox:SetTextColor(ui.text[1], ui.text[2], ui.text[3])
        addon.ThemeShadow(editBox)
    end
    frame:HookScript("OnShow", PaintBox)
    addon.ThemeRegister(function() if frame:IsShown() then PaintBox() end end)

    -- One-click re-select, for when the highlight has been lost to a click in
    -- the box. Ctrl+A still works; this is just discoverable.
    local selectAllButton = UIK.Button(frame, "Select All", 110, 22, function()
        editBox:SetFocus()
        editBox:HighlightText()
    end)
    selectAllButton:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 16, 14)

    -- A long-running capture serialises to more than one edit box should be
    -- asked to hold, so the payload arrives in pieces and these step between
    -- them. Each piece is a complete export on its own -- see
    -- HarvestExportBatches -- so a player who pastes only the first has still
    -- sent something whole.
    local nextButton = UIK.Button(frame, "Next >", 58, 22)
    nextButton:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -16, 14)

    local partText = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    partText:SetWidth(96)
    partText:SetJustifyH("CENTER")
    partText:SetPoint("RIGHT", nextButton, "LEFT", -4, 0)

    local prevButton = UIK.Button(frame, "< Prev", 58, 22)
    prevButton:SetPoint("RIGHT", partText, "LEFT", -4, 0)

    -- Its own line above the buttons now that the row holds four of them.
    local copyHintText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    copyHintText:SetPoint("BOTTOMLEFT", selectAllButton, "TOPLEFT", 2, 8)
    copyHintText:SetPoint("RIGHT", frame, "RIGHT", -14, 0)
    copyHintText:SetJustifyH("LEFT")

    -- Clears what was exported from the saved capture once it has been
    -- pasted in -- see HarvestMarkSent. Only on the last part, so it can't
    -- be clicked with pieces still unsent.
    local sentButton = UIK.Button(frame, "Submitted -- clear it", 150, 22, function()
        StaticPopup_Show("SPEAKSTONE_HARVEST_MARK_SENT")
    end)
    sentButton:SetPoint("LEFT", selectAllButton, "RIGHT", 8, 0)
    -- Hooked: the button's own OnEnter / OnLeave paint its hover look.
    sentButton:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Submitted -- clear it")
        GameTooltip:AddLine("Once everything here is pasted in at the site, this removes it from your saved capture so it isn't sent twice, and stops the same lines being captured again. Keeps the file small.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    sentButton:HookScript("OnLeave", GameTooltip_Hide)

    -- Put one piece in the box, ready to copy.
    function frame:ShowBatch(index)
        local batches = self.batches or {}
        local total = #batches
        if total == 0 then return end
        index = math.max(1, math.min(index or 1, total))
        self.batchIndex = index

        editBox:SetText(batches[index])
        editBox:SetCursorPosition(0)
        editBox:HighlightText()

        if total > 1 then
            partText:SetText(string.format("Part %d of %d", index, total))
            partText:Show()
            prevButton:Show()
            nextButton:Show()
            if index > 1 then prevButton:Enable() else prevButton:Disable() end
            if index < total then nextButton:Enable() else nextButton:Disable() end
            if index == total then sentButton:Enable() else sentButton:Disable() end
            copyHintText:SetText("Ctrl+C, paste at |cff00ccffspeakstone.beanw.co.uk|r, then Next")
        else
            partText:Hide()
            prevButton:Hide()
            nextButton:Hide()
            sentButton:Enable()
            copyHintText:SetText("Ctrl+C, then paste at |cff00ccffspeakstone.beanw.co.uk|r")
        end
    end

    prevButton:SetScript("OnClick", function() frame:ShowBatch((frame.batchIndex or 1) - 1) end)
    nextButton:SetScript("OnClick", function() frame:ShowBatch((frame.batchIndex or 1) + 1) end)
    frame:HookScript("OnHide", function(self)
        self.batches = nil
        self.snapshot = nil
        editBox:SetText("")
    end)

    exportFrame, exportEditBox = frame, editBox
    return frame, editBox
end

StaticPopupDialogs["SPEAKSTONE_HARVEST_MARK_SENT"] = {
    text = "Pasted everything in at speakstone.beanw.co.uk?\n\nThis clears it from your saved capture. Anything captured since the export opened is kept.",
    button1 = "Yes, clear it",
    button2 = "Not yet",
    OnAccept = function()
        if not (exportFrame and addon.HarvestMarkSent) then return end
        local cleared = addon.HarvestMarkSent(exportFrame.snapshot)
        exportFrame.snapshot = nil
        exportFrame:Hide()
        print("SpeakStone: thanks! Cleared " .. cleared .. " submitted line(s) from your capture.")
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

-- Slash command to export the text captured for quests the installed sound
-- packs have no audio for, ready to paste into the website's submit form --
-- see the missing-quest capture block above PlayQuestAudio.
-- Shared window for both export commands. addon.ShowHarvestExport is what
-- the launcher's right-click and the settings panel call, so all three routes
-- put up the same frame rather than each building their own.
function addon.ShowHarvestExport()
    if not addon.HarvestExportBatches then
        print("SpeakStone: capture module not loaded.")
        return
    end
    local batches, count = addon.HarvestExportBatches()
    if count == 0 then
        if not (addon.HarvestEnabled and addon.HarvestEnabled()) then
            -- Only say this when it is actually true. Blaming the setting
            -- while capture was running sent people to toggle a switch that
            -- was already on.
            print("SpeakStone: text capture is switched off -- turn it back on in settings, or with '/ssharvest on'.")
        else
            print("SpeakStone: nothing captured yet. Talk to an NPC or pick up a quest and it records automatically.")
        end
        return
    end

    -- The player has the payload in front of them now, so the reminder clock
    -- starts again regardless of what they do with it.
    if addon.HarvestMarkOffered then
        addon.HarvestMarkOffered()
    end

    local frame = EnsureExportFrame()
    frame.batches = batches
    frame.snapshot = addon.HarvestSnapshot and addon.HarvestSnapshot()
    -- Same fix as the Audio Library window: a bare SetPoint("CENTER") landed
    -- this exactly on top of Settings (its main entry point) or the Library
    -- (the minimap right-click route can open this while that is up too).
    frame:ClearAllPoints()
    if SpeakStoneSettingsFrame and SpeakStoneSettingsFrame:IsShown() then
        frame:SetPoint("RIGHT", SpeakStoneSettingsFrame, "LEFT", -12, 0)
    elseif SpeakStoneAudioLibraryUI and SpeakStoneAudioLibraryUI:IsShown() then
        frame:SetPoint("RIGHT", SpeakStoneAudioLibraryUI, "LEFT", -12, 0)
    else
        frame:SetPoint("CENTER")
    end
    frame:Show()
    frame:Raise()
    frame:ShowBatch(1)

    if #batches > 1 then
        -- Said plainly, because a player who copies the first box and stops
        -- would otherwise never know the rest existed. Each piece stands on
        -- its own, so stopping early costs only what is left, not the lot.
        print("SpeakStone: " .. count .. " entry(s) ready -- quests, greetings and books."
            .. " Too much for one paste, so it is in " .. #batches .. " parts:"
            .. " copy this one to speakstone.beanw.co.uk, then click Next and repeat.")
    else
        print("SpeakStone: " .. count .. " entry(s) ready -- quests, greetings and books. Ctrl+A, Ctrl+C, then paste at speakstone.beanw.co.uk to submit.")
    end
end

-- There is one export now, and this is an alias for it. The command used to
-- produce a quests-only subset; keeping the name working matters more than
-- retiring it, since it is the one printed in the README and in chat.
SLASH_SPEAKSTONEMISSING1, SLASH_SPEAKSTONEMISSING2, SLASH_SPEAKSTONEMISSING3 = '/qrmissing', '/ssmissing', '/speakstonemissing'
SlashCmdList["SPEAKSTONEMISSING"] = function()
    addon.ShowHarvestExport()
end

-- Everything captured: quests, gossip and book text, voiced or not.
do
    SLASH_SPEAKSTONEHARVEST1, SLASH_SPEAKSTONEHARVEST2, SLASH_SPEAKSTONEHARVEST3 = '/qrharvest', '/ssharvest', '/speakstoneharvest'
    SlashCmdList["SPEAKSTONEHARVEST"] = function(msg)
        if msg == "export" or msg == "copy" then
            addon.ShowHarvestExport()
            return
        elseif msg == "wipe" or msg == "clear" then
            addon.HarvestWipe()
            print("SpeakStone: captured text cleared.")
            return
        elseif msg == "on" or msg == "off" then
            SpeakStone_MainDB.harvestEnabled = (msg == "on")
            print("SpeakStone: text capture " .. (msg == "on" and "enabled" or "disabled") .. ".")
            return
        end

        local quests, passages, unvoiced, npcs, lines, items, pages = addon.HarvestCounts()
        print("SpeakStone capture: " .. (SpeakStone_MainDB.harvestEnabled and "|cff00ff00on|r" or "|cffff0000off|r"))
        -- Greetings and book text first: neither exists in the client's own
        -- files nor anywhere scrapeable, so capture is the only way they can
        -- ever be obtained. Quest text can at least be sourced elsewhere.
        print("  " .. npcs .. " NPC(s), " .. lines .. " greeting line(s).")
        print("  " .. items .. " book(s)/plaque(s), " .. pages .. " page(s).")
        print("  " .. quests .. " quest(s), " .. passages .. " passage(s).")
        if unvoiced > 0 then
            -- A passage with no creature ID cannot be matched to a voice later.
            print("  " .. unvoiced .. " passage(s) have no NPC recorded (offered by an object or auto-accepted).")
        end
        print("  '/ssharvest export' to copy it all out, then paste at speakstone.beanw.co.uk.")
    end
end

-- The minimap button's position is saved by the OnDragStop hook installed
-- after icon:Register, up in the ADDON_LOADED handler. A second copy used to
-- sit here at file scope, where the button does not exist yet, so it never
-- hooked anything -- and it captured only GetPoint's first return into one
-- local before unpacking it into four fields, which would have stored a point
-- and three nils had it ever run.

-- Function to mute the dialog channel
function MuteDialogChannel()
    -- Check if the original volume has already been saved
    if not originalDialogVolume then
        -- Get the current dialog volume and store it
        originalDialogVolume = GetCVar("Sound_DialogVolume")
        -- And store it to disk as well. SetCVar writes through to the
        -- client's config, so the in-memory copy alone was lost to a crash
        -- or a disconnect, stranding the player's dialogue at zero with
        -- nothing to explain it. See RestoreStrandedDialogVolume.
        if SpeakStone_MainDB then
            SpeakStone_MainDB.savedDialogVolume = originalDialogVolume
        end
    end

    -- Set the dialog volume to 0 (mute)
    SetCVar("Sound_DialogVolume", 0)
end

-- Function to unmute the dialog channel
function UnmuteDialogChannel()
    if originalDialogVolume then
        -- Restore the original volume
        SetCVar("Sound_DialogVolume", originalDialogVolume)

        -- Clear the original volume to avoid accidental overwriting in future
        originalDialogVolume = nil
    end
    -- Cleared even when nothing was held in memory: the saved copy is only
    -- ever a rescue for a session that did not get here.
    if SpeakStone_MainDB then
        SpeakStone_MainDB.savedDialogVolume = nil
    end
end
