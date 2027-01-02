-- Quest/gossip/book text capture, built into the base addon.
--
-- This began life as a separate companion addon
-- (tools/SpeakStoneHarvester/) and is now folded in here, because asking a
-- player to find and install a second addon to contribute the one thing the
-- project most needs was a poor trade. It is on by default and can be turned
-- off in the settings panel.
--
-- Why capture at all: quest description/progress/completion text is delivered
-- by the server at runtime and exists nowhere in the files Blizzard ships, so
-- the only ways to get it are to read it off a live client or copy it from a site
-- that already did. Gossip text is worse -- there is no gossip-text table in
-- the client either, and no scrapeable equivalent, so it can *only* come from
-- capture like this.
--
-- The standalone addon is retired: this module always captures, and never
-- stands down for it. Its leftover saved data is still merged on export.

local addonName, addon = ...

local QUEST_PASSAGES = { "description", "progress", "completion" }

local function DebugPrint(...)
    if addon.DebugPrint then addon.DebugPrint(...) end
end

-- Capture is owned by this addon alone; the old standalone Harvester is no
-- longer deferred to (its saved data is still merged into exports below).
local function Enabled()
    return SpeakStone_MainDB and SpeakStone_MainDB.harvestEnabled
end
addon.HarvestEnabled = Enabled

local function Store()
    SpeakStone_MainDB.harvest = SpeakStone_MainDB.harvest or {}
    local h = SpeakStone_MainDB.harvest
    h.quests = h.quests or {}
    h.gossip = h.gossip or {}
    h.itemText = h.itemText or {}
    -- What NPCs say aloud in chat (/say, /yell, whisper, party), per NPC.
    -- The client can't tell which of these are voiced; the site can, by
    -- matching them against sources that list NPC sounds. See RecordNPCChat.
    h.npcChat = h.npcChat or {}
    -- Which characters did the capturing. The store is account-wide, so one
    -- export carries lines from every character on the account, but the
    -- export header only describes whoever is logged in when it's made.
    -- The site resolves $c/$r by comparing captures from different classes,
    -- and was being told every line came from that one character. Each
    -- capture now points at an entry here. Class, race, sex and faction
    -- only, never a name; deduplicated, so it is one row per kind of
    -- character, not per login.
    h.chars = h.chars or {}
    h.npcs = h.npcs or {}
    -- Which captured quests had no audio installed at the time. A set of IDs
    -- pointing into h.quests, so it costs nothing beyond the IDs. It used to
    -- drive a separate "missing quests only" export; that is gone, and this is
    -- now only a statistic -- and a soft one, since a quest with no audio is as
    -- likely to have been removed from the game as to be waiting for a voice.
    h.missingIDs = h.missingIDs or {}
    h.bugs = h.bugs or {}
    -- Hashes of everything already submitted (see HarvestMarkSent). Without
    -- it the store only ever grew: every export resent everything ever
    -- captured, the reminder kept counting lines long since sent, and the
    -- saved-variables file -- read at every login and /reload, written at
    -- every logout -- kept getting bigger for nothing. One number per line
    -- is a fraction of the text it stands for.
    h.sent = h.sent or {}
    -- Who speaks a voiced quest line nobody has a speaker for (SpeakerGaps.lua).
    -- Keyed "<questID>_<passage>"; holds npcID, name and model only, never text.
    h.speakers = h.speakers or {}
    -- Gossip text from a window whose speaker the client would not name (no creature ID, no name): a list, one
    -- entry per distinct text. See RecordUnknownGossip.
    h.unknownGossip = h.unknownGossip or {}
    return h
end
addon.HarvestStore = Store

-- One hash per captured line, keyed on where it lives as well as what it
-- says, so the same greeting from two NPCs stays two lines. HashText is
-- defined in SpeakStone_Main.lua, which loads first.
local function SentKey(...)
    return addon.HashText(table.concat({ ... }, "\31"))
end

-- --------------------------------------------------------------------------
-- Secret-value guards. WoW 12.x returns tagged "secret" values where plain
-- strings used to be; touching one throws, so everything from a unit is
-- checked before use.
-- --------------------------------------------------------------------------
-- Both live in SpeakStone_Main.lua, which loads first.
local IsSecret = addon.IsSecret
local CreatureIDFromGUID = addon.CreatureIDFromGUID

-- Signposts, portals and some books open a gossip window too. Their GUID is a
-- GameObject's, which CreatureIDFromGUID rightly refuses, so their lines were
-- kept under "name:<object name>" with no ID to tell two same-named objects apart.
local function ObjectIDFromGUID(guid)
    if type(guid) ~= "string" or IsSecret(guid) then return nil end
    local ok, unitType, _, _, _, _, objectID = pcall(strsplit, "-", guid)
    if ok and unitType == "GameObject" then return tonumber(objectID) end
    return nil
end

-- Resolve who is actually speaking, or admit that it cannot.
--
-- The "npc" unit token is only meaningful while an interaction is genuinely
-- open, and it is not safe to assume it is. Observed in the wild: with a
-- replacement dialogue addon (DialogueUI and similar) the event can arrive
-- when the unit has already gone, and UnitName("npc") then returned the
-- *player's own* name -- which got recorded as the quest giver. Worse, a
-- stale GUID persisted across several different NPCs, so every gossip line
-- captured in a session collapsed into one creature ID.
--
-- Attributing a line to the wrong NPC is worse than not attributing it: it
-- gets voiced in a stranger's voice and nothing downstream can tell. So each
-- of these checks fails closed, to "unknown speaker", rather than guessing.
-- UnitRace does not answer for NPCs (0 of 1,066 NPC records on the site ever had a race), but the model
-- does: a humanoid NPC wearing a playable race's model reports that model's file ID, which
-- tools/npc_model_race_map.json turns into race and sex (night elf female = 921844, male = 974343).
-- Owner tested the idea in game 2026-10-07. Left nil whenever the client will not say.
local modelFrame
local function NPCModelFileID()
    local ok, id = pcall(function()
        modelFrame = modelFrame or CreateFrame("PlayerModel")
        modelFrame:SetUnit("npc")
        return modelFrame:GetModelFileID()
    end)
    if ok and type(id) == "number" and not IsSecret(id) and id > 0 then
        return id
    end
end

local function CurrentSpeaker()
    if not UnitExists("npc") then
        return {}
    end
    -- The decisive one. If "npc" has fallen back to the player, everything
    -- read from it is the player, not the speaker.
    local okUnit, isPlayer = pcall(UnitIsUnit, "npc", "player")
    -- A secret answer (12.x, instances) cannot be tested; it says nothing about who spoke either.
    if not okUnit or IsSecret(isPlayer) or isPlayer then
        return {}
    end

    local guid = UnitGUID("npc")
    local name = UnitName("npc")
    local playerName = UnitName("player")
    if IsSecret(guid) then guid = nil end
    if IsSecret(name) then name = nil end
    if IsSecret(playerName) then playerName = nil end
    if name and playerName and name == playerName then
        return {}
    end

    -- Race, sex and creature type decide which stand-in voice an NPC gets
    -- when it has no recorded audio of its own -- roughly a fifth of them,
    -- the generic unnamed quest givers. tools/npc_traits.py resolves this
    -- from the client's Creature/CreatureDisplayInfo tables, but its own
    -- header notes where that fails: models with no extended display record,
    -- and NPCs too new to be in the published tables at all. That second case
    -- is precisely what gets captured here -- a live client knows what a
    -- datamined table published weeks ago does not.
    --
    -- Getting it wrong is not cosmetic: with race and sex unresolved, 2,671
    -- NPCs were once all assigned the same single fallback voice. Anything
    -- unavailable is left nil rather than guessed, so the resolver can tell
    -- "not captured" from "captured as unknown".
    -- UnitSex can return a secret number (seen in Proving Grounds, 12.x);
    -- comparing one taints and errors, so check before comparing.
    local okSex, sex = pcall(UnitSex, "npc")
    if not okSex or IsSecret(sex) then sex = nil end
    -- 1 is the API's "unknown", which is not a fact worth recording.
    if sex ~= 2 and sex ~= 3 then sex = nil end

    local raceName, raceToken
    local okRace, r1, r2 = pcall(UnitRace, "npc")
    if okRace and not IsSecret(r1) then
        raceName, raceToken = r1, r2
    end

    local creatureType
    local okType, t = pcall(UnitCreatureType, "npc")
    if okType and not IsSecret(t) then creatureType = t end

    return {
        id = CreatureIDFromGUID(guid),
        objectID = ObjectIDFromGUID(guid),
        guid = guid,
        name = name,
        sex = sex,
        race = raceName,
        raceToken = raceToken,
        creatureType = creatureType,
        modelFileID = NPCModelFileID(),
    }
end

-- --------------------------------------------------------------------------
-- Identity scrubbing.
--
-- Server text arrives with the player's own name already substituted in: "$n"
-- became the character's name before the addon ever saw the string. Left
-- alone that costs three things -- two players' captures of the same line are
-- different text and can never confirm each other, a stranger's character
-- name gets baked into the audio, and that name travels to whoever the
-- capture is shared with for no purpose. So it is put back to "$n" at capture
-- time and never reaches SavedVariables at all.
--
-- Only the name is reverted. Class and race substitutions are just as real --
-- a Silvermoon Guard greets a priest as "priest", which is $c -- but words
-- like "priest" also occur naturally in quest text and a single capture
-- cannot tell the two apart. Guessing would corrupt genuine lines, so class
-- and race travel as metadata instead and get resolved where several players'
-- captures of one line can be compared.
-- --------------------------------------------------------------------------
--
-- Every name this account has played is scrubbed, not just the current one
-- (2026-10-04). A capture leaked "Nerfwins" to the site in three lines, two of
-- them voiced: the store is account-wide and also absorbs older captures
-- (SpeakStoneHarvesterDB, missingCaptures) that predate this scrub or were
-- taken on another character, and the old version cached the first name it
-- saw for the session -- including the client's "Unknown" placeholder if a
-- capture fired during loading, which then scrubbed nothing all session. The
-- names live in SpeakStone_MainDB.selfNames, which no export ever writes.
local function ValidSelfName(name)
    return type(name) == "string" and name ~= "" and not IsSecret(name)
        and name ~= UNKNOWNOBJECT and name ~= UNKNOWN and name ~= "Unknown"
end

local nameList, nameListCount = nil, -1

local function SelfNameList()
    if not SpeakStone_MainDB then return {} end
    local names = SpeakStone_MainDB.selfNames or {}
    SpeakStone_MainDB.selfNames = names
    local me = UnitName("player")
    if ValidSelfName(me) then names[me] = true end
    local count = 0
    for _ in pairs(names) do count = count + 1 end
    if count ~= nameListCount then
        -- Longest first: a name that is a prefix of another must not eat
        -- the front of the longer one.
        local sorted = {}
        for name in pairs(names) do
            if ValidSelfName(name) then sorted[#sorted + 1] = name end
        end
        table.sort(sorted, function(a, b) return #a > #b end)
        nameList = sorted
        nameListCount = count
    end
    return nameList
end

-- Replace whole-word occurrences of `name` with "$n" so a short character name
-- like "Co" never turns "Come" or "Cooking" into "$nme" or "$noking". The one
-- copy lives in SpeakStone_Main.lua, which loads first: the live gossip and
-- voiced-line lookups there must swap the name exactly the way this stores it. ReplaceName also takes the name in
-- capitals, as the server writes $N.
local function ReplaceWholeWord(text, name)
    return addon.ReplaceName(text, name, "$n")
end

local function Detokenize(text)
    if type(text) ~= "string" or text == "" or IsSecret(text) then return text end
    for _, name in ipairs(SelfNameList()) do
        local ok, res = pcall(ReplaceWholeWord, text, name)
        if ok and res then text = res end
    end
    return text
end

local function IsSelfName(name)
    return ValidSelfName(name) and SpeakStone_MainDB and SpeakStone_MainDB.selfNames
        and SpeakStone_MainDB.selfNames[name] == true
end

-- Second line of defence, run after migration and before every export: the
-- same scrub over everything already stored, and no passage attributed to one
-- of the account's own characters as its speaker (96612's completion was,
-- after an old capture recorded the player as the NPC).
local function ScrubStore(h)
    local function texts(list)
        for i, t in ipairs(list or {}) do list[i] = Detokenize(t) end
    end
    for _, entry in pairs(h.quests or {}) do
        for _, captured in pairs(entry) do
            if type(captured) == "table" then
                captured.text = Detokenize(captured.text)
                if IsSelfName(captured.npcName) then captured.npcName = nil end
            end
        end
    end
    for _, bucket in ipairs({ h.gossip, h.npcChat }) do
        for _, entry in pairs(bucket or {}) do
            texts(entry.texts)
            if IsSelfName(entry.npcName) then entry.npcName = nil end
        end
    end
    for _, entry in pairs(h.itemText or {}) do
        for page, t in pairs(entry.pages or {}) do entry.pages[page] = Detokenize(t) end
    end
    for _, entry in pairs(h.unknownGossip or {}) do
        if type(entry) == "table" then entry.text = Detokenize(entry.text) end
    end
    for _, entry in pairs(h.bugs or {}) do
        if type(entry) == "table" then
            entry.text = Detokenize(entry.text)
            if IsSelfName(entry.npcName) then entry.npcName = nil end
        end
    end
end

local function PlayerMetadata()
    local localizedClass, classToken = UnitClass("player")
    local localizedRace, raceToken = UnitRace("player")
    return {
        playerClass = classToken,
        playerClassName = localizedClass,
        playerRace = raceToken,
        playerRaceName = localizedRace,
        -- 1 unknown, 2 male, 3 female.
        playerSex = UnitSex("player"),
        faction = UnitFactionGroup("player"),
    }
end

-- An NPC's name, sex, race and creature type, kept once per creature ID.
-- Every quest passage used to carry its own copy -- six fields, about 150
-- bytes of saved variables each -- although the same quest giver hands out
-- every passage of a quest chain. Passages keep only the npcID now; the
-- export carries this table and the site reads a passage's speaker from it.
local NPC_TRAITS = { "npcName", "npcSex", "npcRace", "npcRaceToken", "npcCreatureType", "npcModelFileID" }

local function NoteNPC(h, npcID, traits)
    local npc = h.npcs[npcID] or {}
    for _, key in ipairs(NPC_TRAITS) do
        if traits[key] ~= nil then npc[key] = traits[key] end
    end
    h.npcs[npcID] = npc
end

-- The index into h.chars for the character playing now, adding a row the
-- first time this kind of character captures anything. Cached for the
-- session: none of these change without a relog.
local charIndex

local function CurrentCharIndex()
    if charIndex then return charIndex end
    local me = PlayerMetadata()
    local chars = Store().chars
    for i, c in ipairs(chars) do
        if c.playerClass == me.playerClass and c.playerRace == me.playerRace
            and c.playerSex == me.playerSex and c.faction == me.faction then
            charIndex = i
            return i
        end
    end
    chars[#chars + 1] = me
    charIndex = #chars
    return charIndex
end

-- --------------------------------------------------------------------------
-- Recording
-- --------------------------------------------------------------------------

-- The speaker is recorded per passage, not per quest: the NPC who offers a
-- quest is frequently not the one who takes it back, and voicing the turn-in
-- in the giver's voice is a mistake that can only be fixed by regenerating.
local function RecordPassage(questID, passage, text, wasMissing)
    if IsSecret(questID) or not questID or questID == 0
        or IsSecret(text) or type(text) ~= "string" or text == "" then return end

    local h = Store()
    text = Detokenize(text)
    if h.sent[SentKey("q", questID, passage, text)] then
        return
    end
    local entry = h.quests[questID]
    if not entry then
        entry = {}
        h.quests[questID] = entry
    end
    local okT, title = pcall(GetTitleText)
    if okT and not IsSecret(title) and type(title) == "string" and title ~= "" then
        entry.title = title
    end

    local speaker = CurrentSpeaker()
    local traits = {
        npcName = speaker.name,
        npcSex = speaker.sex,
        npcRace = speaker.race,
        npcRaceToken = speaker.raceToken,
        npcModelFileID = speaker.modelFileID,
        npcCreatureType = speaker.creatureType,
    }
    local captured = { text = text, npcID = speaker.id, char = CurrentCharIndex() }
    if speaker.id then
        -- Who the NPC is lives once in h.npcs; see NoteNPC.
        NoteNPC(h, speaker.id, traits)
    else
        -- No ID to point at, so the passage has to carry them itself.
        for key, value in pairs(traits) do captured[key] = value end
    end
    entry[passage] = captured
    if wasMissing then
        h.missingIDs[questID] = true
    end
end
addon.HarvestRecordPassage = RecordPassage

-- --------------------------------------------------------------------------
-- Speakers for voiced lines nobody has a speaker for (owner, 2026-11-23).
--
-- About 1,300 shipped quest lines have audio but no recorded speaker: every
-- data source was tried and has nothing. A player standing at the quest panel
-- knows who is talking, but a passage that already has audio was skipped
-- outright. SpeakerGaps.lua lists those lines (three comma-delimited strings,
-- one per passage, built by tools/build_speaker_gaps.py); for them only the
-- speaker is kept -- npcID, name and model, never the text -- and the line is
-- not counted as missing audio or towards the reminder.
--
-- Only a creature can be recorded: an object, an item, an auto-accepted quest
-- with no NPC open, or "npc" fallen back to the player all leave CurrentSpeaker
-- without an ID, and nothing is stored. The site merges a speaker only once two
-- players agree or it matches the quest's own Start/End NPC, so one stale unit
-- cannot cast a line on its own.
-- --------------------------------------------------------------------------
local function InSpeakerGaps(questID, passage)
    local gaps = SpeakStone_SpeakerGaps
    local list = type(gaps) == "table" and gaps[passage]
    if type(list) ~= "string" or list == "" or not questID then return false end
    return string.find(list, "," .. tostring(questID) .. ",", 1, true) ~= nil
end
addon.InSpeakerGaps = InSpeakerGaps

local function RecordSpeaker(questID, passage)
    if not questID or questID == 0 or not InSpeakerGaps(questID, passage) then return false end
    local speaker = CurrentSpeaker()
    if not speaker.id then return false end
    local name = speaker.name
    if IsSelfName(name) then return false end
    local h = Store()
    local key = questID .. "_" .. passage
    if h.sent[SentKey("s", key, speaker.id)] then return false end
    h.speakers[key] = {
        npcID = speaker.id,
        npcName = name,
        npcModelFileID = speaker.modelFileID,
        char = CurrentCharIndex(),
    }
    DebugPrint("SpeakStone: noted the speaker of " .. key .. " (" .. tostring(name) .. ").")
    return true
end
addon.HarvestRecordSpeaker = RecordSpeaker

-- Gossip is keyed on npcID directly: an NPC that gives no quest has no quest
-- ID to fold into. Some NPCs cycle through several greeting variants, so
-- distinct texts are kept as a list, deduplicated by exact match so revisiting
-- does not grow it without bound.
-- -> key, npcID for this speaker's gossip bucket; nil when nothing says who spoke.
local function GossipKey(speaker)
    local npcID, npcName = speaker.id, speaker.name
    if not npcID and not npcName then return nil end
    local gossip = Store().gossip
    local key = npcID

    -- A creature ID maps to exactly one name, so an existing bucket under
    -- this ID carrying a different name means the ID is stale -- the symptom
    -- that previously merged many NPCs into one entry. Fall back to keying by
    -- name so the two stay separate, and drop the untrustworthy ID rather
    -- than record it against the wrong speaker.
    if key and npcName then
        local existing = gossip[key]
        if existing and existing.npcName and existing.npcName ~= npcName then
            DebugPrint("SpeakStone: creature " .. tostring(key)
                .. " already recorded as '" .. existing.npcName
                .. "', now reporting '" .. npcName .. "' -- keying by name.")
            key = nil
        end
    end
    if not key then
        key = "name:" .. (npcName or "unknown")
        npcID = nil
    end
    return key, npcID
end

-- The bucket under `key`, made if missing, with the speaker's details brought up to date.
local function GossipEntry(speaker, key, npcID)
    local gossip = Store().gossip
    local npcName = speaker.name
    local entry = gossip[key]
    if not entry then
        entry = { npcName = npcName, npcID = npcID, texts = {} }
        gossip[key] = entry
    end
    entry.npcName = npcName or entry.npcName
    entry.npcID = npcID or entry.npcID
    -- Same reason as quest passages: this is what picks a stand-in voice for
    -- an NPC with no audio of its own.
    entry.npcSex = speaker.sex or entry.npcSex
    entry.npcRace = speaker.race or entry.npcRace
    entry.npcRaceToken = speaker.raceToken or entry.npcRaceToken
    entry.npcModelFileID = speaker.modelFileID or entry.npcModelFileID
    entry.npcCreatureType = speaker.creatureType or entry.npcCreatureType
    entry.objectID = speaker.objectID or entry.objectID
    return entry
end

-- --------------------------------------------------------------------------
-- What decided the line (owner, 2026-12-13).
--
-- The server picks an NPC's words from the player's quest progress, phase,
-- zone, level and timeline, and only ever sends the result. The text alone
-- cannot say why a greeting changed, or which of an NPC's lines is the reply
-- to which option -- a reply arrives as a fresh GOSSIP_SHOW and used to be
-- filed as one more greeting. So each line keeps, parallel to texts:
--   via[i]      the gossipOptionIDs clicked to reach it (empty: never seen as a reply)
--   direct[i]   true once seen as the window's opening greeting
--   ctx[i]      where and at what stage it was first seen: uiMapID, instance and
--               difficulty when inside one, level, Chromie Time, and the quests
--               the window itself offered and was taking in
--   allChars[i] every kind of character that has seen it, not only the first
--               (chars[i]), so a class- or race-only line can be told apart
-- Lists are capped: they describe a line, they are not a log of every visit.
-- --------------------------------------------------------------------------
local MAX_VIA, MAX_CHARS, MAX_QUESTS = 8, 16, 25

local function SafeNumber(v)
    if type(v) == "number" and not IsSecret(v) then return v end
    return nil
end

local function QuestIDs(list, field)
    local out
    for _, q in ipairs(type(list) == "table" and list or {}) do
        local id = SafeNumber(type(q) == "table" and q[field or "questID"] or q)
        if id and id > 0 then
            out = out or {}
            out[#out + 1] = id
            if #out >= MAX_QUESTS then break end
        end
    end
    return out
end

-- The quests a quest giver's greeting window (QUEST_GREETING) offers and takes
-- back. The gossip window answers the same question through C_GossipInfo.
local function GreetingQuestIDs()
    local available, active
    local okA, nA = pcall(GetNumAvailableQuests)
    for i = 1, (okA and SafeNumber(nA) or 0) do
        local ok, id = pcall(function() return select(5, GetAvailableQuestInfo(i)) end)
        id = ok and SafeNumber(id)
        if id and id > 0 then available = available or {}; available[#available + 1] = id end
        if available and #available >= MAX_QUESTS then break end
    end
    local okB, nB = pcall(GetNumActiveQuests)
    for i = 1, (okB and SafeNumber(nB) or 0) do
        local ok, id = pcall(GetActiveQuestID, i)
        id = ok and SafeNumber(id)
        if id and id > 0 then active = active or {}; active[#active + 1] = id end
        if active and #active >= MAX_QUESTS then break end
    end
    return available, active
end

local function CaptureContext(isGreetingWindow)
    local ctx = {}
    if C_Map and C_Map.GetBestMapForUnit then
        local ok, map = pcall(C_Map.GetBestMapForUnit, "player")
        ctx.map = ok and SafeNumber(map) or nil
    end
    local ok, _, instanceType, difficultyID, _, _, _, _, instanceID = pcall(GetInstanceInfo)
    if ok and instanceType and instanceType ~= "none" and not IsSecret(instanceType) then
        ctx.inst = SafeNumber(instanceID)
        ctx.diff = SafeNumber(difficultyID)
    end
    local okL, level = pcall(UnitLevel, "player")
    ctx.lvl = okL and SafeNumber(level) or nil
    if UnitChromieTimeID then
        local okC, ct = pcall(UnitChromieTimeID, "player")
        ct = okC and SafeNumber(ct)
        if ct and ct > 0 then ctx.ct = ct end
    end
    if isGreetingWindow then
        ctx.aq, ctx.act = GreetingQuestIDs()
    elseif C_GossipInfo then
        if C_GossipInfo.GetAvailableQuests then
            local okA, list = pcall(C_GossipInfo.GetAvailableQuests)
            if okA then ctx.aq = QuestIDs(list) end
        end
        if C_GossipInfo.GetActiveQuests then
            local okB, list = pcall(C_GossipInfo.GetActiveQuests)
            if okB then ctx.act = QuestIDs(list) end
        end
    end
    return ctx
end

-- The option the player just clicked, so the reply it brings can point back at
-- it. Set by the hooks below, spent by the next GOSSIP_SHOW from the same NPC,
-- and dropped when the window closes or it goes stale: clicking an option can
-- just as well open a vendor or a quest, or close the window, and the next
-- gossip window after that is a greeting, not this option's reply.
local pendingChoice
local shownOptions = {}       -- orderIndex -> gossipOptionID, from the window on screen
local CHOICE_TTL = 10

local function NoteChoice(optionID)
    optionID = SafeNumber(optionID)
    if not optionID or optionID <= 0 then pendingChoice = nil; return end
    local guid = UnitGUID and UnitGUID("npc")
    if IsSecret(guid) then guid = nil end
    pendingChoice = { id = optionID, guid = guid, at = GetTime() }
end

local function TakeChoice(speaker)
    local choice = pendingChoice
    pendingChoice = nil
    if not choice or GetTime() - choice.at > CHOICE_TTL then return nil end
    -- Only the same NPC's next window is the reply. Without a GUID on either
    -- side there is nothing to compare, and a wrong link is worse than none.
    if not choice.guid or choice.guid ~= speaker.guid then return nil end
    return choice.id
end

local function RememberShownOptions()
    shownOptions = {}
    if not (C_GossipInfo and C_GossipInfo.GetOptions) then return end
    local ok, options = pcall(C_GossipInfo.GetOptions)
    if not ok or type(options) ~= "table" then return end
    for i, option in ipairs(options) do
        local id = SafeNumber(option.gossipOptionID)
        local index = SafeNumber(option.orderIndex) or i
        if id then shownOptions[index] = id end
    end
end

if C_GossipInfo and hooksecurefunc then
    -- Post-hooks only: they run after Blizzard's call and cannot taint it.
    if C_GossipInfo.SelectOption then
        hooksecurefunc(C_GossipInfo, "SelectOption", function(optionID) NoteChoice(optionID) end)
    end
    if C_GossipInfo.SelectOptionByIndex then
        hooksecurefunc(C_GossipInfo, "SelectOptionByIndex", function(index)
            NoteChoice(shownOptions[SafeNumber(index) or -1])
        end)
    end
end

local function AddDistinct(list, value, cap)
    for _, v in ipairs(list) do
        if v == value then return end
    end
    if #list < cap then list[#list + 1] = value end
end

-- One more sighting of variant i: how it was reached, by whom, and (the first
-- time) in what circumstances.
local function NoteSighting(entry, i, via, ctx)
    entry.via = entry.via or {}
    entry.direct = entry.direct or {}
    entry.ctx = entry.ctx or {}
    entry.allChars = entry.allChars or {}
    if via then
        entry.via[i] = entry.via[i] or {}
        AddDistinct(entry.via[i], via, MAX_VIA)
    else
        entry.direct[i] = true
    end
    entry.allChars[i] = entry.allChars[i] or {}
    AddDistinct(entry.allChars[i], CurrentCharIndex(), MAX_CHARS)
    if ctx and not entry.ctx[i] then entry.ctx[i] = ctx end
end

local function RecordGossip(speaker, text, via, ctx)
    if not text or text == "" then return end
    -- With no way to say who spoke, the line cannot be voiced by anyone in
    -- particular, so there is nothing worth storing.
    local key, npcID = GossipKey(speaker)
    if not key then return end
    local npcName = speaker.name

    -- Before the duplicate check, not after: two greetings differing only by
    -- the player's name are the same greeting, and comparing raw strings
    -- would store both.
    text = Detokenize(text)

    if Store().sent[SentKey("g", key, text)] then
        DebugPrint("SpeakStone: gossip from " .. tostring(npcName or key)
            .. " already exported earlier, not captured again.")
        return
    end

    local entry = GossipEntry(speaker, key, npcID)
    -- Per variant, parallel to texts: which character first captured it,
    -- and how often and when it has been seen since. A greeting that stops
    -- appearing after a story beat keeps an old "last"; the one that
    -- replaced it keeps climbing. That is what lets the site tell the
    -- current line from a retired one, and voice the common ones first.
    entry.chars = entry.chars or {}
    entry.seen = entry.seen or {}
    local now = time()
    for i, existing in ipairs(entry.texts) do
        if existing == text then
            local seen = entry.seen[i]
            if seen then
                seen.count = (seen.count or 1) + 1
                seen.last = now
            else
                entry.seen[i] = { count = 1, first = now, last = now }
            end
            NoteSighting(entry, i, via, ctx)
            DebugPrint("SpeakStone: gossip from " .. tostring(npcName or key)
                .. " already captured (seen " .. entry.seen[i].count .. "x).")
            return entry
        end
    end
    table.insert(entry.texts, text)
    local i = #entry.texts
    entry.chars[i] = CurrentCharIndex()
    entry.seen[i] = { count = 1, first = now, last = now }
    NoteSighting(entry, i, via, ctx)
    DebugPrint("SpeakStone: captured gossip from " .. tostring(npcName or key) .. ".")
    return entry
end

-- The choices on an NPC's gossip window, by the server's gossipOptionID (6.4). The greeting alone says nothing about
-- what lies behind each option, and a line behind one is only captured if somebody clicks it. With the ids the site
-- can list, per NPC, which options nobody has opened yet and send harvesters straight there. The option text is the
-- player's own line, not the NPC's, so it is kept for the list and never voiced.
-- Recorded whatever became of the greeting: an NPC whose greeting is already voiced, or was sent before, is exactly
-- the one whose unopened options are worth listing. Kept on the NPC's gossip entry (made with no texts if need be);
-- each option is cleared on its own once sent (SentKey "o"), and never recorded again after that.
local MAX_OPTIONS = 32
local function RecordGossipOptions(speaker)
    if not C_GossipInfo or not C_GossipInfo.GetOptions then return end
    local ok, options = pcall(C_GossipInfo.GetOptions)
    if not ok or type(options) ~= "table" then return end
    local key, npcID = GossipKey(speaker)
    if not key then return end
    local sent, entry = Store().sent, nil
    for i, option in ipairs(options) do
        if i > MAX_OPTIONS then break end
        local id, name = option.gossipOptionID, option.name
        if type(id) == "number" and not IsSecret(id) and id > 0
            and type(name) == "string" and name ~= "" and not IsSecret(name)
            and not sent[SentKey("o", key, id)] then
            entry = entry or GossipEntry(speaker, key, npcID)
            entry.options = entry.options or {}
            entry.options[id] = Detokenize(name)
        end
    end
end

-- Gossip from a window whose speaker the client will not name (2026-12-23).
--
-- Inside the Lorewalking instance ("Lorewalking: Mysteries of the Earthen", the Lore Keeper of Norgannon's pages) the
-- client hides the NPC's GUID and name as secret values, while C_GossipInfo.GetText() stays readable. GossipKey has
-- nothing to key on, so until this the words were thrown away and the only way to voice such a line was for somebody's
-- game cache to hold its BroadcastText row. The words are kept here on their own instead: one entry per distinct text,
-- with the same `seen` counts and `char` a greeting keeps, the window's options, and what the client does say about
-- where the player stood (`ctx`). No speaker is recorded or guessed; the site matches the words against lines it already
-- knows and holds the rest for a person.
--
-- Its own section and its own export key ("unknownGossip"), never inside `gossip`: the site reads `gossip` keys as
-- creature IDs and warns about anything else, and an older site ignores a top-level key it does not know.
-- A window whose "npc" unit is gone or has fallen back to the player (CurrentSpeaker) lands here too: the words on
-- screen are still real, and nothing is attributed to anyone.
local UNKNOWN_GOSSIP_MAX = 200      -- distinct texts; past it nothing new is kept until an export clears the store
local UNKNOWN_GOSSIP_QUESTS = 25    -- quest IDs kept per window list (the site reads 25)
local UNKNOWN_GOSSIP_LOG = 40       -- and of the player's own log

-- v when it is a plain (not secret) value of type `kind`, else nil. The secret check comes first.
local function Plain(v, kind)
    if v == nil or IsSecret(v) or type(v) ~= kind then return nil end
    return v
end

-- The quest IDs in a C_GossipInfo quest list (GetActiveQuests / GetAvailableQuests), or nil when there are none.
local function WindowQuestIDs(getter)
    if type(getter) ~= "function" then return nil end
    local ok, list = pcall(getter)
    if not ok or IsSecret(list) or type(list) ~= "table" then return nil end
    local ids = {}
    for i, quest in ipairs(list) do
        if i > UNKNOWN_GOSSIP_QUESTS then break end
        local id = type(quest) == "table" and Plain(quest.questID, "number")
        if id and id > 0 then ids[#ids + 1] = id end
    end
    return #ids > 0 and ids or nil
end

-- The quests in the player's log, headers and hidden ones left out.
local function LogQuestIDs()
    if not C_QuestLog or not C_QuestLog.GetNumQuestLogEntries or not C_QuestLog.GetInfo then return nil end
    local ok, count = pcall(C_QuestLog.GetNumQuestLogEntries)
    count = ok and Plain(count, "number")
    if not count then return nil end
    local ids = {}
    for i = 1, count do
        if #ids >= UNKNOWN_GOSSIP_LOG then break end
        local okInfo, info = pcall(C_QuestLog.GetInfo, i)
        if okInfo and not IsSecret(info) and type(info) == "table"
            and Plain(info.isHeader, "boolean") == false and Plain(info.isHidden, "boolean") ~= true then
            local id = Plain(info.questID, "number")
            if id and id > 0 then ids[#ids + 1] = id end
        end
    end
    return #ids > 0 and ids or nil
end

-- What the client says about where the player is and at what stage, for placing a line nobody is named as speaking.
-- The short field names are the ones the unmerged gossip-context capture (branch gossip-context, 2026-12-13) gives a
-- named NPC's line and the site already reads (lib/harvest.ts readGossipContext): map, inst, diff, lvl, ct, aq, act.
-- Added here, because there is no NPC to look the place up from: instName, instType, zone, sub, log.
-- Every value is checked for a secret before it is stored; anything the client withholds is simply absent.
local function WindowContext()
    local ctx = {}
    if C_Map and C_Map.GetBestMapForUnit then
        local ok, mapID = pcall(C_Map.GetBestMapForUnit, "player")
        if ok then ctx.map = Plain(mapID, "number") end
    end
    local inInstance = false
    if GetInstanceInfo then
        local ok, name, instanceType, difficultyID, _, _, _, _, instanceID = pcall(GetInstanceInfo)
        instanceType = ok and Plain(instanceType, "string")
        if instanceType and instanceType ~= "" and instanceType ~= "none" then
            inInstance = true
            ctx.instType = instanceType
            ctx.inst = Plain(instanceID, "number")
            ctx.diff = Plain(difficultyID, "number")
            name = Plain(name, "string")
            if name and name ~= "" then ctx.instName = name end
        end
    end
    for field, getter in pairs({ zone = GetRealZoneText, sub = GetSubZoneText }) do
        if type(getter) == "function" then
            local ok, name = pcall(getter)
            name = ok and Plain(name, "string")
            if name and name ~= "" then ctx[field] = name end
        end
    end
    local okLevel, level = pcall(UnitLevel, "player")
    if okLevel then ctx.lvl = Plain(level, "number") end
    if UnitChromieTimeID then
        local ok, ct = pcall(UnitChromieTimeID, "player")
        ct = ok and Plain(ct, "number")
        if ct and ct > 0 then ctx.ct = ct end
    end
    -- The quests the window itself lists: who starts and ends a quest is in the game's tables, so these can name the NPC.
    if C_GossipInfo then
        ctx.aq = WindowQuestIDs(C_GossipInfo.GetAvailableQuests)
        ctx.act = WindowQuestIDs(C_GossipInfo.GetActiveQuests)
    end
    -- The player's own quests only inside an instance, where a story instance's quest says which story this is. In
    -- the open world the log is thirty unrelated quests on every entry, for nothing.
    if inInstance then ctx.log = LogQuestIDs() end
    return ctx
end

-- The window's choices, by gossipOptionID, onto `entry` (the player's own lines; listed, never voiced).
local function NoteUnknownOptions(entry)
    if not C_GossipInfo or not C_GossipInfo.GetOptions then return end
    local ok, options = pcall(C_GossipInfo.GetOptions)
    if not ok or IsSecret(options) or type(options) ~= "table" then return end
    for i, option in ipairs(options) do
        if i > MAX_OPTIONS then break end
        local id = type(option) == "table" and Plain(option.gossipOptionID, "number")
        local name = id and Plain(option.name, "string")
        if id and id > 0 and name and name ~= "" then
            entry.options = entry.options or {}
            entry.options[id] = Detokenize(name)
        end
    end
end

-- `unit`: what the window's "npc" unit was -- "hidden" (a secret GUID), "none", or the GUID's type ("GameObject").
local function RecordUnknownGossip(text, unit)
    if IsSecret(text) or type(text) ~= "string" or text == "" then return end
    text = Detokenize(text)
    local h = Store()
    if h.sent[SentKey("u", text)] then
        DebugPrint("SpeakStone: gossip with no NPC named already exported earlier, not captured again.")
        return
    end
    local list = h.unknownGossip
    local now = time()
    for _, entry in ipairs(list) do
        if entry.text == text then
            local seen = entry.seen
            if type(seen) == "table" then
                seen.count = (seen.count or 1) + 1
                seen.last = now
            else
                entry.seen = { count = 1, first = now, last = now }
            end
            NoteUnknownOptions(entry)
            DebugPrint("SpeakStone: gossip with no NPC named already captured (seen " .. entry.seen.count .. "x).")
            return entry
        end
    end
    if #list >= UNKNOWN_GOSSIP_MAX then
        DebugPrint("SpeakStone: gossip with no NPC named not captured: " .. UNKNOWN_GOSSIP_MAX
            .. " are waiting already. '/ssharvest export' sends them in and makes room.")
        return
    end
    -- ctx is where it was first seen; a later sighting only moves `seen`.
    local entry = {
        text = text,
        unit = unit,
        char = CurrentCharIndex(),
        seen = { count = 1, first = now, last = now },
        ctx = WindowContext(),
    }
    NoteUnknownOptions(entry)
    list[#list + 1] = entry
    DebugPrint("SpeakStone: captured this gossip text with no NPC named (npc unit: " .. tostring(unit) .. ").")
    return entry
end

-- NPC chat lines. Same bucket shape as gossip ({ npcName, npcID, texts }),
-- so the site can treat both alike.
--
-- Kept narrow on purpose, because chat is a firehose: only creatures (a
-- GUID says so), never while the player is fighting (combat barks are most
-- of the volume and none of the story), nothing already known to be voiced,
-- and at most NPC_CHAT_MAX distinct lines per NPC.
local NPC_CHAT_MAX = 25
-- And at most this many NPCs. Past it, new speakers are ignored until an
-- export clears the store, so a week of city idling can't bloat the file.
local NPC_CHAT_MAX_NPCS = 300

local function RecordNPCChat(text, sender, guid)
    if type(text) ~= "string" or IsSecret(text) or text == "" then return end
    if IsSecret(sender) then sender = nil end
    local npcID = CreatureIDFromGUID(guid)
    if not npcID then return end
    if InCombatLockdown() or (UnitAffectingCombat and UnitAffectingCombat("player")) then return end
    if addon.IsKnownVoicedLine and addon.IsKnownVoicedLine(text) then return end

    text = Detokenize(text)
    local h = Store()
    if h.sent[SentKey("c", npcID, text)] then return end

    local entry = h.npcChat[npcID]
    if not entry then
        local npcs = 0
        for _ in pairs(h.npcChat) do npcs = npcs + 1 end
        if npcs >= NPC_CHAT_MAX_NPCS then return end
        entry = { npcName = sender, npcID = npcID, texts = {} }
        h.npcChat[npcID] = entry
    end
    entry.npcName = sender or entry.npcName
    if #entry.texts >= NPC_CHAT_MAX then return end
    for _, existing in ipairs(entry.texts) do
        if existing == text then return end
    end
    table.insert(entry.texts, text)
end

-- Books, letters, scrolls and dungeon plaques, read through ItemTextFrame.
local function RecordItemText(itemID, itemName, page, text)
    if IsSecret(text) or type(text) ~= "string" or text == "" then return end
    if IsSecret(itemName) then itemName = nil end
    if IsSecret(itemID) then itemID = nil end
    local h = Store()
    local items = h.itemText
    -- Plaques and world objects come through the same frame as books but
    -- carry no item link, so they can only be keyed by name. Both key shapes
    -- have to be accepted; the ID is recorded whenever known so the two can be
    -- reconciled later.
    local key = itemID or itemName or "unknown"
    page = page or 1
    text = Detokenize(text)
    if h.sent[SentKey("i", key, page, text)] then
        return
    end
    local entry = items[key]
    if not entry then
        entry = { itemID = itemID, itemName = itemName, pages = {} }
        items[key] = entry
    end
    entry.itemName = itemName or entry.itemName
    entry.itemID = itemID or entry.itemID
    entry.pages[page] = text
end

-- Per-line bug reports from the in-game Report button (owner, 2026-11-06).
-- Stored in h.bugs alongside unvoiced quest/gossip captures so they travel out
-- in the same SpeakStone_MainExport payload.
local function RecordBug(sd, reason, note)
    if type(sd) ~= "table" or not sd.soundFile or sd.soundFile == "" or sd.preview then
        return false
    end
    local h = Store()
    reason = (type(reason) == "string" and reason ~= "") and reason or "reported"
    local key = tostring(sd.soundFile) .. ":" .. reason
    local text = Detokenize(sd.text)
    if h.sent[SentKey("b", key, text or "")] then
        return false
    end
    local speaker = CurrentSpeaker()
    local npcID = sd.npcID or CreatureIDFromGUID(sd.npcGUID) or speaker.id
    local npcName = sd.npcName or speaker.name
    if IsSelfName(npcName) then npcName = nil end
    local entry = {
        soundFile = tostring(sd.soundFile),
        reason = reason,
        questID = sd.questID,
        passage = sd.textType,
        npcID = npcID,
        npcName = npcName,
        title = sd.title,
        text = text,
        note = (type(note) == "string" and note ~= "") and Detokenize(note) or nil,
        timestamp = time(),
        char = CurrentCharIndex(),
    }
    if npcID and speaker.id == npcID then
        NoteNPC(h, npcID, {
            npcName = npcName,
            npcSex = speaker.sex,
            npcRace = speaker.race,
            npcRaceToken = speaker.raceToken,
            npcModelFileID = speaker.modelFileID,
            npcCreatureType = speaker.creatureType,
        })
    end
    h.bugs[key] = entry
    return true
end
addon.HarvestRecordBug = RecordBug

-- --------------------------------------------------------------------------
-- Events
-- --------------------------------------------------------------------------
local frame = CreateFrame("Frame")
frame:RegisterEvent("QUEST_DETAIL")
frame:RegisterEvent("QUEST_PROGRESS")
frame:RegisterEvent("QUEST_COMPLETE")
frame:RegisterEvent("GOSSIP_SHOW")
frame:RegisterEvent("GOSSIP_CLOSED")
frame:RegisterEvent("QUEST_GREETING")
frame:RegisterEvent("ITEM_TEXT_READY")
frame:RegisterEvent("CHAT_MSG_MONSTER_SAY")
frame:RegisterEvent("CHAT_MSG_MONSTER_YELL")
frame:RegisterEvent("CHAT_MSG_MONSTER_WHISPER")
frame:RegisterEvent("CHAT_MSG_MONSTER_PARTY")

local CHAT_EVENTS = {
    CHAT_MSG_MONSTER_SAY = true, CHAT_MSG_MONSTER_YELL = true,
    CHAT_MSG_MONSTER_WHISPER = true, CHAT_MSG_MONSTER_PARTY = true,
}

local function OnHarvestEvent(_, event, ...)
    if not Enabled() then return end

    if CHAT_EVENTS[event] then
        local text, sender = ...
        RecordNPCChat(text, sender, (select(12, ...)))
        return
    end

    if event == "GOSSIP_CLOSED" then
        pendingChoice = nil
        return
    end

    if event == "GOSSIP_SHOW" then
        local speaker = CurrentSpeaker()
        -- Before RememberShownOptions: this window's list replaces the one the choice was made from.
        local via = TakeChoice(speaker)
        RememberShownOptions()
        local ok, text = pcall(C_GossipInfo.GetText)
        -- A greeting already matched to a voiced clip is already in the
        -- corpus; recording it again only grows the store.
        local who = tostring(speaker.name or "?") .. " (" .. tostring(speaker.id or "no id") .. ")"
        -- Nothing says who is speaking (a scripted or object window: Lorewalking's story pages, 2026-12-23), so
        -- RecordGossip and RecordGossipOptions below keep nothing. The words go to RecordUnknownGossip instead, with
        -- what the window did report about its unit.
        local unknown = not speaker.id and not speaker.name
        local unit
        if unknown then
            local okGuid, guid = pcall(UnitGUID, "npc")
            unit = "none"
            if not okGuid then
                unit = "unknown"
            elseif IsSecret(guid) then
                unit = "hidden"
            elseif type(guid) == "string" then
                unit = guid:match("^(%a+)%-") or "unknown"
            end
        end
        if not ok or IsSecret(text) then
            -- Hidden by the client (instances); nothing to say about it.
            if unknown then
                DebugPrint("SpeakStone: this gossip window has no NPC behind it (npc unit: " .. unit
                    .. ") and its text is hidden by the client too; nothing is captured.")
            end
        elseif not text or text == "" then
            DebugPrint("SpeakStone: gossip from " .. who .. " has no greeting text.")
        elseif unknown then
            -- A clip keyed by these very words (GossipTextClips.lua) means the line is voiced already.
            local okClip, clip = pcall(addon.GossipTextClipSound or function() end, text)
            if okClip and clip then
                DebugPrint("SpeakStone: this gossip window has no NPC behind it (npc unit: " .. unit
                    .. "); its text is already voiced, not captured.")
            else
                RecordUnknownGossip(text, unit)
            end
        elseif addon.GossipTextKnown and addon.GossipTextKnown(speaker.id, text) then
            DebugPrint("SpeakStone: gossip from " .. who .. " already voiced, not captured.")
        else
            RecordGossip(speaker, text, via, CaptureContext(false))
        end
        RecordGossipOptions(speaker)
        return
    end

    -- A quest giver offering several quests opens a greeting window instead of gossip, and its text
    -- (GetGreetingText) is the NPC speaking just the same. Never captured before 6.4: filed as that NPC's gossip, so
    -- the site, the export and the clip lookup treat it like any other greeting.
    if event == "QUEST_GREETING" then
        local speaker = CurrentSpeaker()
        local ok, text = pcall(GetGreetingText)
        if not ok or IsSecret(text) or type(text) ~= "string" or text == "" then
            return
        elseif addon.GossipTextKnown and addon.GossipTextKnown(speaker.id, text) then
            DebugPrint("SpeakStone: quest greeting already voiced, not captured.")
        else
            -- A greeting window is opened, never reached through a gossip option.
            pendingChoice = nil
            RecordGossip(speaker, text, nil, CaptureContext(true))
        end
        return
    end

    if event == "ITEM_TEXT_READY" then
        local itemLink = ItemTextGetItem()
        if IsSecret(itemLink) then itemLink = nil end
        local itemID, itemName
        if itemLink then
            pcall(function()
                itemID = tonumber(itemLink:match("item:(%d+)"))
                itemName = itemLink:match("%[(.-)%]")
            end)
        end
        if not itemName then
            local ok, rawItem = pcall(ItemTextGetItem)
            if ok and not IsSecret(rawItem) and type(rawItem) == "string" then itemName = rawItem end
        end
        -- A letter copied out of the mailbox (owner, 2026-12-10). Every copy
        -- is the item "Plain Letter" (8383), whoever wrote it, so captures of
        -- unrelated NPC letters fought over one clip and players' own mail
        -- ("en xtra", "re") reached the site and was voiced. Text a player
        -- wrote carries a creator; game text never does.
        local okC, creator = pcall(ItemTextGetCreator)
        if itemID == 8383 or itemName == "Plain Letter"
            or (okC and not IsSecret(creator) and type(creator) == "string" and creator ~= "") then
            DebugPrint("SpeakStone: copied mail letter, not captured.")
            return
        end
        local okTxt, body = pcall(ItemTextGetText)
        -- A page in a script this character has not learned is pictures of letters, not text (2027-01-02).
        if okTxt and not IsSecret(body) and type(body) == "string" and body ~= ""
            and not (addon.InUnlearnedScript and addon.InUnlearnedScript(body)) then
            RecordItemText(itemID, itemName, ItemTextGetPage() or 1, body)
        end
        return
    end

    local questID = GetQuestID()
    if IsSecret(questID) then return end
    -- Same for quest text: audio for a passage means its text was already
    -- in hand when the clip was made.
    local passage = (event == "QUEST_DETAIL" and "description")
        or (event == "QUEST_PROGRESS" and "progress")
        or (event == "QUEST_COMPLETE" and "completion")
    if passage and questID and addon.FindSound and addon.FindSound({ questID .. "_" .. passage }) then
        -- Voiced, but nobody knows who says it: keep only the speaker.
        RecordSpeaker(questID, passage)
        return
    end
    if event == "QUEST_DETAIL" then
        RecordPassage(questID, "description", GetQuestText())
    elseif event == "QUEST_PROGRESS" then
        RecordPassage(questID, "progress", GetProgressText())
    elseif event == "QUEST_COMPLETE" then
        RecordPassage(questID, "completion", GetRewardText())
    end
end
frame:SetScript("OnEvent", function(self, event, ...)
    if addon.Timed then
        addon.Timed("text capture " .. tostring(event), OnHarvestEvent, self, event, ...)
    else
        OnHarvestEvent(self, event, ...)
    end
end)

-- --------------------------------------------------------------------------
-- Submitting
--
-- Capture is only worth anything once it reaches the website; until then it
-- is a table in a saved-variables file doing nobody any good. Nothing in the
-- addon ever said so unprompted, so a player could collect for months and
-- never think to send it. This is that prompt.
--
-- It is a reminder, not a limit: nothing is dropped, capture keeps running,
-- and a player who ignores it loses nothing.
-- --------------------------------------------------------------------------

-- Roughly a long evening's play. Low enough to catch people early, high
-- enough not to fire at someone who just installed the addon.
local REMIND_AT = 250
-- And not again for this long, however much more accumulates. A reminder that
-- arrives every login is an annoyance, not a prompt.
local REMIND_INTERVAL = 3 * 24 * 60 * 60

-- Top-level entries only -- quests, NPCs and books -- which is the same thing
-- the export counts. Deliberately not the full per-passage walk HarvestCounts
-- does: this runs at login, where the cheap answer is the right one.
-- An NPC with gossip options but no captured greeting does not count: every
-- vendor, flight master and banker has options, and this number drives a
-- reminder about lines waiting to be voiced. The options still go out with the
-- next export.
function addon.HarvestEntryCount()
    local h = Store()
    local count = 0
    for _ in pairs(h.quests) do count = count + 1 end
    for _, entry in pairs(h.gossip) do
        if entry.texts and #entry.texts > 0 then count = count + 1 end
    end
    for _ in pairs(h.itemText) do count = count + 1 end
    for _ in pairs(h.npcChat) do count = count + 1 end
    for _ in pairs(h.bugs) do count = count + 1 end
    for _ in pairs(h.speakers) do count = count + 1 end
    count = count + #h.unknownGossip
    return count
end

-- Whether the store has grown past the point of being worth sending in. The
-- settings dashboard asks this to colour its card, so it carries no
-- side-effects and no time check.
--
-- Takes the count when the caller already has it. The dashboard calls
-- HarvestCounts immediately before this, which walks the whole store, and
-- then walked it a second time here for a number the first walk had already
-- counted -- twice over on every settings open, since the window refreshed
-- itself once on build and again on show.
function addon.HarvestShouldSubmit(entries)
    return (entries or addon.HarvestEntryCount()) >= REMIND_AT
end

-- Called after an export: the player has just been handed the payload, so
-- the clock starts again whether or not they paste it anywhere.
function addon.HarvestMarkOffered()
    Store().lastReminder = time()
end

local remindCombatWaiter
function addon.HarvestRemindIfLarge()
    if not Enabled() then return end

    local count = addon.HarvestEntryCount()
    if count < REMIND_AT then return end

    local h = Store()
    local now = time()
    if h.lastReminder and (now - h.lastReminder) < REMIND_INTERVAL then
        return
    end
    -- Not over the missing-packs window (PackReminder.lua): the next login asks.
    if addon.PackReminderShown and addon.PackReminderShown() then return end
    -- Not over a fight: a dialog popping up mid-pull is how a reminder gets
    -- dismissed unread. Try again once combat ends instead.
    if InCombatLockdown() then
        if not remindCombatWaiter then
            remindCombatWaiter = CreateFrame("Frame")
            remindCombatWaiter:SetScript("OnEvent", function(self)
                self:UnregisterAllEvents()
                addon.HarvestRemindIfLarge()
            end)
        end
        remindCombatWaiter:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    h.lastReminder = now

    -- A dialog, not only a chat line: the chat line scrolled away in the
    -- login spam and was the only prompt there was.
    StaticPopup_Show("SPEAKSTONE_HARVEST_REMINDER", count)
    print("|cffffd100SpeakStone:|r " .. count .. " captured entries are waiting to be sent in."
        .. " |cff00ff00/ssharvest export|r copies them out for |cff00ccffspeakstone.beanw.co.uk|r.")
end

StaticPopupDialogs["SPEAKSTONE_HARVEST_REMINDER"] = {
    text = "SpeakStone has captured %d quests, greetings and books that aren't voiced yet.\n\n"
        .. "Send them in at speakstone.beanw.co.uk and they can be voiced for everyone -- "
        .. "greetings and book text can only come from a live client like yours.",
    button1 = "Export now",
    button2 = "Later",
    OnAccept = function()
        if addon.ShowHarvestExport then addon.ShowHarvestExport() end
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

-- --------------------------------------------------------------------------
-- Counting and export
-- --------------------------------------------------------------------------
function addon.HarvestCounts()
    local h = Store()
    local quests, passages, unvoiced = 0, 0, 0
    for _, entry in pairs(h.quests) do
        quests = quests + 1
        for _, passage in ipairs(QUEST_PASSAGES) do
            local captured = entry[passage]
            if captured then
                passages = passages + 1
                -- A passage with no creature ID cannot be matched to a voice.
                if not captured.npcID then unvoiced = unvoiced + 1 end
            end
        end
    end
    -- npcs: NPCs with at least one captured greeting. optionNPCs: NPCs with
    -- gossip options recorded (most also have no new greeting; see
    -- HarvestEntryCount).
    local npcs, lines, optionNPCs = 0, 0, 0
    for _, entry in pairs(h.gossip) do
        local n = entry.texts and #entry.texts or 0
        if n > 0 then npcs = npcs + 1 end
        lines = lines + n
        if entry.options and next(entry.options) then optionNPCs = optionNPCs + 1 end
    end
    local items, pages = 0, 0
    for _, entry in pairs(h.itemText) do
        items = items + 1
        for _ in pairs(entry.pages) do pages = pages + 1 end
    end
    local missing = 0
    for _ in pairs(h.missingIDs) do missing = missing + 1 end
    local chatNPCs, chatLines = 0, 0
    for _, entry in pairs(h.npcChat) do
        chatNPCs = chatNPCs + 1
        chatLines = chatLines + #entry.texts
    end
    local sent = 0
    for _ in pairs(h.sent) do sent = sent + 1 end
    local bugs = 0
    for _ in pairs(h.bugs) do bugs = bugs + 1 end
    local speakers = 0
    for _ in pairs(h.speakers) do speakers = speakers + 1 end
    -- unknownLines: gossip texts from windows whose speaker the client would not name (RecordUnknownGossip).
    return quests, passages, unvoiced, npcs, lines, items, pages, missing, chatNPCs, chatLines, sent, bugs, speakers,
        optionNPCs, #h.unknownGossip
end

-- Minimal Lua-table serialiser. The website's parser only cares about the
-- shape (top-level .quests/.gossip/.itemText plus locale and player
-- metadata), not which addon wrote it, so this output is interchangeable with
-- the standalone Harvester's.
-- One pass over the string rather than four chained gsubs, each of which
-- copied the whole thing again. Quest and gossip text is the bulk of the
-- payload, so every passage in the store was being rebuilt four times over on
-- every export. A replacement table also removes the ordering trap the old
-- chain had to be careful about -- each character is matched and replaced
-- exactly once, so an added escape can no longer be escaped again.
local ESCAPES = { ["\\"] = "\\\\", ['"'] = '\\"', ["\r"] = "\\r", ["\n"] = "\\n" }

local function EscapeString(text)
    return (text:gsub('[\\"\r\n]', ESCAPES))
end

-- Forever reports interface numbers in the 16xxx band, which no Blizzard
-- client uses: retail is 110000+, and every Classic flavour lands between
-- 11500 and 50500. Matching the band rather than one exact number means a
-- Forever point release keeps being recognised.
local FOREVER_INTERFACE_MIN = 16000
local FOREVER_INTERFACE_MAX = 16999

local function HarvestFlavour()
    local interfaceVersion = select(4, GetBuildInfo())
    if type(interfaceVersion) == "number"
        and interfaceVersion >= FOREVER_INTERFACE_MIN
        and interfaceVersion <= FOREVER_INTERFACE_MAX then
        return "forever"
    end
    return "retail"
end

-- Append this table's lines to `out`, depth-first.
--
-- This used to return a string per level, which the level above embedded in a
-- string of its own: with the payload four tables deep, every byte of it was
-- copied four times and the intermediates handed straight to the collector. A
-- player with a few hundred captured quests exports megabytes, so that was
-- the export's whole cost. Fragments go into one buffer now and are joined
-- once at the end.
--
-- The old version also wrapped each key in a pcall over a fresh closure --
-- two allocations and a protected call per key, tens of thousands of them on
-- a real store -- to guard operations that cannot throw on the only key types
-- this data holds. A key that is neither a string nor a number has no
-- representation here and is skipped rather than written out as
-- "table: 0x...", which is what the guarded path produced.
local function SerializeInto(out, tbl, indent)
    local childIndent = indent .. "  "
    for k, v in pairs(tbl) do
        local keyStr
        local kt = type(k)
        if kt == "number" then
            keyStr = "[" .. k .. "]"
        elseif kt == "string" then
            -- Escaped like any other string. Table keys are not all ours to
            -- choose: books and plaques are keyed by their in-game name when
            -- they carry no item ID, and a name holding a quote -- or a
            -- backslash, or a newline -- closed the key early and left the
            -- whole export unparseable at the far end.
            keyStr = '["' .. EscapeString(k) .. '"]'
        end
        if keyStr then
            local vt = type(v)
            if vt == "table" then
                out[#out + 1] = indent .. keyStr .. " = {\n"
                SerializeInto(out, v, childIndent)
                out[#out + 1] = indent .. "},\n"
            elseif vt == "string" then
                out[#out + 1] = indent .. keyStr .. ' = "' .. EscapeString(v) .. '",\n'
            elseif vt == "number" or vt == "boolean" then
                out[#out + 1] = indent .. keyStr .. " = " .. tostring(v) .. ",\n"
            end
        end
    end
end

--- How much of a payload to put in front of the player at once.
---
--- The export goes into a game edit box for the player to select and copy,
--- and that widget is not built for a document. A store that has been
--- collecting for months serialises to megabytes -- the reminder to submit
--- fires at 250 entries and nothing prunes the store afterwards, so this is
--- the ordinary end state of an addon left switched on, not a pathological
--- one. Past some size the box stops being something a person can select and
--- copy out, and the failure is silent: the text is simply not all there.
---
--- So the payload is cut into pieces, each a complete and valid export in its
--- own right rather than a fragment that only means something reassembled.
--- The website already merges and deduplicates submissions, so pasting three
--- pieces one after another lands exactly what one big paste would have, and
--- a player who stops after the first has still sent real, usable data rather
--- than a broken half of something.
---
--- The number is deliberately conservative and has not been measured against
--- a live client -- it wants checking against a real edit box with a real
--- store behind it, and can be raised if the widget turns out to cope.
local EXPORT_BATCH_BYTES = 384 * 1024

--- Build the export payload: everything captured, of every kind, split into
--- pieces no larger than `maxBytes`.
---
--- Returns the list of payload strings and the number of top-level entries
--- across all of them.
---
--- There used to be a second, narrower export of "quests with no audio
--- installed" only, promoted as the most useful thing to submit. Two things
--- were wrong with it. Most of those quests turn out to have been removed from
--- the game, so they can never be voiced no matter how often they are
--- submitted. And it dropped gossip and book text from the payload entirely --
--- which is precisely the material that cannot be obtained any other way,
--- since neither has a table in the client or a scrapeable equivalent. The
--- narrow export was therefore worth less than the full one it was recommended
--- over, so there is now only the full one.
function addon.HarvestExportBatches(maxBytes)
    maxBytes = maxBytes or EXPORT_BATCH_BYTES
    local h = Store()
    ScrubStore(h)

    -- Every piece carries the same metadata. Which client, which build and
    -- which player wrote a capture is not a property of the quests in it, so
    -- a piece without it would be worth less than the whole.
    local meta = {
        locale = GetLocale(),
        build = select(2, GetBuildInfo()),
        -- The interface number, and the site's name for the game it belongs
        -- to. Quest IDs -- and the flat sound filenames built from them -- are
        -- only unique within one game's corpus, and Forever allocates IDs that
        -- interleave the retail space, so a capture that does not say which
        -- game it came from cannot be told apart from one that did. Retail is
        -- the default because every capture before Forever was retail.
        --
        -- The raw interface number goes alongside deliberately: the flavour is
        -- this addon's reading of it, and if a later Forever build moves out
        -- of the band below, the site can still reclassify from the number
        -- without waiting for players to update.
        interface = select(4, GetBuildInfo()),
        flavour = HarvestFlavour(),
        addonVersion = (C_AddOns and C_AddOns.GetAddOnMetadata
                        and C_AddOns.GetAddOnMetadata(addonName, "Version")) or "unknown",
    }
    for key, value in pairs(PlayerMetadata()) do
        meta[key] = value
    end
    -- Every piece carries both lists, since any piece may point into them.
    meta.chars = h.chars
    meta.npcs = h.npcs
    local header = {}
    SerializeInto(header, meta, "  ")
    header = table.concat(header)

    -- One flat, ordered list of everything to write, so the cut between two
    -- pieces can fall anywhere without either losing an entry or repeating
    -- one. Grouped by kind, which is what lets a piece hold at most one open
    -- sub-table at a time.
    local plan = {}
    for key, entry in pairs(h.quests) do plan[#plan + 1] = { "quests", key, entry } end
    for key, entry in pairs(h.gossip) do plan[#plan + 1] = { "gossip", key, entry } end
    for key, entry in pairs(h.itemText) do plan[#plan + 1] = { "itemText", key, entry } end
    for key, entry in pairs(h.npcChat) do plan[#plan + 1] = { "npcChat", key, entry } end
    for key, entry in pairs(h.bugs) do plan[#plan + 1] = { "bugs", key, entry } end
    for key, entry in pairs(h.speakers) do plan[#plan + 1] = { "speakers", key, entry } end
    -- Its own top-level key, never inside "gossip": see RecordUnknownGossip.
    for key, entry in ipairs(h.unknownGossip) do plan[#plan + 1] = { "unknownGossip", key, entry } end

    local batches = {}
    local out, size, openKind, inBatch

    local function Emit(text)
        out[#out + 1] = text
        size = size + #text
    end
    local function Begin()
        out, size, openKind, inBatch = {}, 0, nil, 0
        Emit("SpeakStone_MainExport = {\n")
        Emit(header)
    end
    local function CloseKind()
        if openKind then
            Emit("  },\n")
            openKind = nil
        end
    end
    local function Finish()
        CloseKind()
        Emit("}")
        batches[#batches + 1] = table.concat(out)
    end

    Begin()
    for _, item in ipairs(plan) do
        local kind, key, entry = item[1], item[2], item[3]

        -- Serialised on its own first, because whether it fits cannot be known
        -- until its size is.
        local piece = {}
        piece[#piece + 1] = "    " ..
            (type(key) == "number" and ("[" .. key .. "]")
                                    or ('["' .. EscapeString(tostring(key)) .. '"]')) .. " = {\n"
        SerializeInto(piece, entry, "      ")
        piece[#piece + 1] = "    },\n"
        piece = table.concat(piece)

        local opening = (openKind ~= kind) and ('  ["' .. kind .. '"] = {\n') or nil
        -- Room for what this entry costs plus the punctuation that has to
        -- follow it: closing whatever sub-table is open, and the final brace.
        local needed = #piece + (opening and #opening or 0) + (openKind and 5 or 0) + 1

        -- An entry larger than a whole batch still has to go somewhere, so a
        -- batch holding nothing yet always accepts one. Without that guard
        -- this loop would cut forever without ever writing it.
        if inBatch > 0 and size + needed > maxBytes then
            Finish()
            Begin()
            opening = '  ["' .. kind .. '"] = {\n'
        end

        if openKind ~= kind then
            CloseKind()
            Emit(opening or ('  ["' .. kind .. '"] = {\n'))
            openKind = kind
        end
        Emit(piece)
        inBatch = inBatch + 1
    end
    Finish()

    return batches, #plan
end

--- The whole capture as a single payload, however large.
---
--- Kept because it is the shape anything outside this file expects, and
--- because the split above has to be able to say what it would otherwise have
--- produced. Everything the player sees goes through HarvestExportBatches.
function addon.HarvestExportText()
    -- Count everything the payload actually carries, not just quests. Counting
    -- quests alone made a full export refuse to open whenever a session had
    -- captured gossip but no new quest text -- which is the normal shape of a
    -- session spent talking to NPCs -- and the "nothing captured yet" message
    -- then wrongly blamed the capture setting for data that was sitting right
    -- there in the payload.
    local batches, count = addon.HarvestExportBatches(math.huge)
    return batches[1], count
end

-- Every captured line's SentKey, as of now. Taken when the export window
-- opens, so marking it sent later clears exactly what the player was given
-- and nothing captured since.
function addon.HarvestSnapshot()
    local h = Store()
    ScrubStore(h)   -- keys must be of the text the export will carry
    local snap = {}
    for questID, entry in pairs(h.quests) do
        for _, passage in ipairs(QUEST_PASSAGES) do
            local captured = entry[passage]
            if captured and captured.text then
                snap[SentKey("q", questID, passage, captured.text)] = true
            end
        end
    end
    for key, entry in pairs(h.gossip) do
        for _, text in ipairs(entry.texts or {}) do
            snap[SentKey("g", key, text)] = true
        end
        for id in pairs(entry.options or {}) do
            snap[SentKey("o", key, id)] = true
        end
    end
    for key, entry in pairs(h.itemText) do
        for page, text in pairs(entry.pages or {}) do
            snap[SentKey("i", key, page, text)] = true
        end
    end
    for key, entry in pairs(h.npcChat) do
        for _, text in ipairs(entry.texts or {}) do
            snap[SentKey("c", key, text)] = true
        end
    end
    for key, entry in pairs(h.bugs) do
        snap[SentKey("b", key, entry.text or "")] = true
    end
    for key, entry in pairs(h.speakers) do
        if entry.npcID then snap[SentKey("s", key, entry.npcID)] = true end
    end
    for _, entry in ipairs(h.unknownGossip) do
        if entry.text then snap[SentKey("u", entry.text)] = true end
    end
    return snap
end

-- The player has pasted it in: drop those lines from the store and remember
-- their hashes, so meeting the same line again doesn't capture it again.
-- Returns how many lines were cleared.
function addon.HarvestMarkSent(snap)
    if type(snap) ~= "table" then return 0 end
    local h = Store()
    local cleared = 0
    local function Take(key)
        if snap[key] then
            h.sent[key] = true
            cleared = cleared + 1
            return true
        end
    end

    for questID, entry in pairs(h.quests) do
        local left = false
        for _, passage in ipairs(QUEST_PASSAGES) do
            local captured = entry[passage]
            if captured then
                if captured.text and Take(SentKey("q", questID, passage, captured.text)) then
                    entry[passage] = nil
                else
                    left = true
                end
            end
        end
        if not left then
            h.quests[questID] = nil
            h.missingIDs[questID] = nil
        end
    end
    for key, entry in pairs(h.gossip) do
        -- texts and every list beside it (chars, seen, via, direct, ctx, allChars) are parallel; they move together.
        local kept, keptChars, keptSeen = {}, {}, {}
        local keptVia, keptDirect, keptCtx, keptAll = {}, {}, {}, {}
        for i, text in ipairs(entry.texts or {}) do
            if not Take(SentKey("g", key, text)) then
                local n = #kept + 1
                kept[n] = text
                keptChars[n] = entry.chars and entry.chars[i]
                keptSeen[n] = entry.seen and entry.seen[i]
                keptVia[n] = entry.via and entry.via[i]
                keptDirect[n] = entry.direct and entry.direct[i]
                keptCtx[n] = entry.ctx and entry.ctx[i]
                keptAll[n] = entry.allChars and entry.allChars[i]
            end
        end
        for id in pairs(entry.options or {}) do
            if Take(SentKey("o", key, id)) then
                entry.options[id] = nil
            end
        end
        if entry.options and not next(entry.options) then
            entry.options = nil
        end
        if #kept == 0 and not entry.options then
            h.gossip[key] = nil
        else
            entry.texts, entry.chars, entry.seen = kept, keptChars, keptSeen
            entry.via, entry.direct, entry.ctx, entry.allChars = keptVia, keptDirect, keptCtx, keptAll
        end
    end
    for key, entry in pairs(h.itemText) do
        for page, text in pairs(entry.pages or {}) do
            if Take(SentKey("i", key, page, text)) then
                entry.pages[page] = nil
            end
        end
        if not next(entry.pages or {}) then
            h.itemText[key] = nil
        end
    end
    for key, entry in pairs(h.npcChat) do
        local kept = {}
        for _, text in ipairs(entry.texts or {}) do
            if not Take(SentKey("c", key, text)) then
                kept[#kept + 1] = text
            end
        end
        if #kept == 0 then
            h.npcChat[key] = nil
        else
            entry.texts = kept
        end
    end
    for key, entry in pairs(h.bugs) do
        if Take(SentKey("b", key, entry.text or "")) then
            h.bugs[key] = nil
        end
    end
    for key, entry in pairs(h.speakers) do
        if entry.npcID and Take(SentKey("s", key, entry.npcID)) then
            h.speakers[key] = nil
        end
    end
    -- A list, so it is rebuilt without the sent entries; an entry goes whole, its options and place with its text.
    local keptUnknown = {}
    for _, entry in ipairs(h.unknownGossip) do
        if not (entry.text and Take(SentKey("u", entry.text))) then
            keptUnknown[#keptUnknown + 1] = entry
        end
    end
    h.unknownGossip = keptUnknown
    -- An NPC nobody remaining points at has nothing left to describe.
    local referenced = {}
    for _, entry in pairs(h.quests) do
        for _, passage in ipairs(QUEST_PASSAGES) do
            local captured = entry[passage]
            if captured and captured.npcID then referenced[captured.npcID] = true end
        end
    end
    for _, entry in pairs(h.bugs) do
        if entry.npcID then referenced[entry.npcID] = true end
    end
    for npcID in pairs(h.npcs) do
        if not referenced[npcID] then h.npcs[npcID] = nil end
    end
    h.lastReminder = nil
    return cleared
end

function addon.HarvestWipe()
    local h = Store()
    h.quests, h.gossip, h.itemText, h.missingIDs, h.npcChat, h.bugs = {}, {}, {}, {}, {}, {}
    h.speakers = {}
    h.unknownGossip = {}
    h.npcs = {}
    -- Nothing left to submit, so nothing to be reminded about: an empty store
    -- should not sit silently through the interval before it can prompt again.
    h.lastReminder = nil
end

-- --------------------------------------------------------------------------
-- Migration
--
-- Two older stores fed into this one: the standalone addon's saved variables,
-- and the short-lived missingCaptures table this addon used before capture
-- was folded in. Both are drained on first load and then left alone, so
-- nothing a player already collected is stranded.
-- --------------------------------------------------------------------------
-- Bumped when captured data has to be repaired rather than just carried
-- forward.
--   2: speaker attribution was unreliable -- see CurrentSpeaker.
--   3: the pass for 2 kept quest npcIDs. Every one of them was a zoneUID, so
--      they all had to go, not just the ones that were obviously wrong.
--   4: NPC traits moved off every quest passage into h.npcs. A layout
--      change, not a repair: nothing is lost, the store just gets smaller.
local HARVEST_SCHEMA = 4

local function HoistNPCTraits(h)
    for _, entry in pairs(h.quests) do
        for _, passage in ipairs(QUEST_PASSAGES) do
            local captured = entry[passage]
            if captured and captured.npcID then
                NoteNPC(h, captured.npcID, captured)
                for _, key in ipairs(NPC_TRAITS) do captured[key] = nil end
            end
        end
    end
end

-- Throw away what the speaker bug produced.
--
-- Gossip goes entirely: it is keyed on the speaker, and a stale creature ID
-- merged many different NPCs into one bucket, so there is no way after the
-- fact to tell which line belonged to whom. Keeping it would mean submitting
-- lines to be voiced by an NPC who never said them, which is worse than
-- having none.
--
-- Quest text is kept -- the text itself is correct and is keyed by quest ID,
-- not by speaker. Every npcID recorded before the fix is a zoneUID rather
-- than a creature ID, though, so all of them go: a plausible-looking but
-- wrong ID is more dangerous than none, because nothing downstream can tell
-- it is wrong. npcName was always read correctly and is kept, except where it
-- is the player's own name, which is the one case that was visibly broken.
local function RepairSpeakerData(h)
    local dropped = 0
    for _ in pairs(h.gossip) do dropped = dropped + 1 end
    h.gossip = {}

    local playerName = UnitName("player")
    local ids, names = 0, 0
    for _, entry in pairs(h.quests) do
        for _, passage in ipairs(QUEST_PASSAGES) do
            local captured = entry[passage]
            if captured then
                if captured.npcID then
                    captured.npcID = nil
                    ids = ids + 1
                end
                if captured.npcName and captured.npcName == playerName then
                    captured.npcName = nil
                    names = names + 1
                end
            end
        end
    end

    if dropped > 0 or ids > 0 or names > 0 then
        print("SpeakStone: repaired captured data after a speaker-ID bug -- dropped "
            .. dropped .. " gossip capture(s), cleared " .. ids
            .. " wrong NPC ID(s) and " .. names
            .. " passage(s) attributed to your own character. All quest text was kept."
            .. " Talk to NPCs again to re-capture gossip with correct IDs.")
    end
end

-- The SpeakStone Worker sent these lines from the saved-variables file and the
-- website confirmed it has them (WorkerReceipt.lua). Clear them the same way
-- pasting the export does. Runs before ScrubStore so the hashes are of the
-- text exactly as the Worker read it from disk. Numbers only.
local function ApplyWorkerReceipt()
    local r = SpeakStone_WorkerReceipt
    SpeakStone_WorkerReceipt = nil
    if type(r) ~= "table" or type(r.sent) ~= "table" then return 0 end
    local snap, any = {}, false
    for _, k in ipairs(r.sent) do
        if type(k) == "number" then
            snap[k] = true
            any = true
        end
    end
    if not any then return 0 end
    return addon.HarvestMarkSent(snap)
end
addon.HarvestApplyWorkerReceipt = ApplyWorkerReceipt

function addon.HarvestMigrate()
    local h = Store()
    local moved = 0

    local schema = h.schema or 1
    if schema < 3 then
        RepairSpeakerData(h)
    end
    if schema < 4 then
        HoistNPCTraits(h)
    end
    h.schema = HARVEST_SCHEMA

    local old = SpeakStone_MainDB.missingCaptures
    if old and old.quests then
        for questID, entry in pairs(old.quests) do
            if not h.quests[questID] then
                h.quests[questID] = entry
                moved = moved + 1
            end
            h.missingIDs[questID] = true
        end
        SpeakStone_MainDB.missingCaptures = nil
    end

    if type(SpeakStoneHarvesterDB) == "table" then
        for questID, entry in pairs(SpeakStoneHarvesterDB.quests or {}) do
            if not h.quests[questID] then
                h.quests[questID] = entry
                moved = moved + 1
            end
        end
        for npcID, entry in pairs(SpeakStoneHarvesterDB.gossip or {}) do
            if not h.gossip[npcID] then h.gossip[npcID] = entry end
        end
        for key, entry in pairs(SpeakStoneHarvesterDB.itemText or {}) do
            if not h.itemText[key] then h.itemText[key] = entry end
        end
        -- Imported: empty it, as the settings' Clear does. Left full, every login copied back whatever "Submitted --
        -- clear it" had just removed, and the next export sent it again. Anything the old add-on captures later is
        -- imported at the next login.
        SpeakStoneHarvesterDB.quests = {}
        SpeakStoneHarvesterDB.gossip = {}
        SpeakStoneHarvesterDB.itemText = {}
    end

    local cleared = ApplyWorkerReceipt()
    if cleared > 0 then
        DebugPrint("SpeakStone: " .. cleared .. " captured line(s) already sent by SpeakStone Worker cleared.")
    end

    -- Imported captures (and any lines recorded while UnitName("player") was still "Unknown") must be scrubbed
    -- at login, because SpeakStone Worker reads SavedVariables directly without running the in-game export scrub.
    ScrubStore(h)

    if moved > 0 then
        DebugPrint("SpeakStone: imported " .. moved .. " previously captured quest(s).")
    end
end
