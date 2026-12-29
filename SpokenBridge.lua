local addonName, addon = ...

-- SpeakStone's lines through Spoken's player (rusty-key/spoken-wow), retail only. Built 2026-11-30 against Spoken PR
-- 1478 ("Load Spoken's player on Retail"), whose notes say retail content comes from companion addons.
--
-- With Spoken installed and "Play through Spoken" on, DoPlaySound hands each clip to Spoken's queue instead of calling
-- PlaySoundFile: Spoken shows it in its narrator (captions, portrait, its own Pause/Skip) and plays it in turn with any
-- line of its own. SpeakStone still decides WHAT plays and WHEN (lookups, its quest queue, autoplay delay, combat
-- hold); Spoken only plays it. Spoken's stopCallback, not SpeakStone's length timer, says when a line is over, since
-- Spoken may hold a line behind another or through combat.
--
-- Checked 2026-12-08 against rusty's master after PRs 1478 + 1532 merged: RegisterSource, the source's PlayNow /
-- Continue / Remove, the clip fields and stopCallback(clip, finished) are unchanged; master asserts on a key
-- registered twice, which GetSource below already handles. Master's Retail loads only Spoken's player (its quests,
-- places, readables and bosses modules leave Retail out), so on Retail this bridge is how SpeakStone's lines reach it.
--
-- Spoken:RegisterSource and the clip table are Spoken's "Module" tier (docs/spoken/API.md): not frozen. So every
-- call is guarded, and anything unexpected (a refusal, an error, a changed shape) returns nil and SpeakStone plays the
-- line on its own player as before. A player never loses a line to this bridge.
--
-- Forever is left out: Spoken Quests voices Forever itself, and two addons voicing one quest is the double-audio
-- case to avoid.

local Bridge = {}
addon.SpokenBridge = Bridge

local SOURCE_KEY = "speakstone"
local PAGE_ORDER = 50   -- after Spoken's own parts; the card's Settings button opens the page with the card's order
local source
local broken -- set once registration fails: no more attempts this session

local function SpokenAPI()
    -- rawget: never a stub a test harness put behind _G's metatable.
    local spoken = rawget(_G, "Spoken")
    if type(spoken) == "table" and type(spoken.IsCompatible) == "function" and type(spoken.RegisterSource) == "function" then
        return spoken
    end
end

-- Whether lines should go through Spoken now. Cheap: called on every play.
function Bridge.Enabled()
    if addon.IS_FOREVER or broken then
        return false
    end
    if type(SpeakStone_MainDB) == "table" and SpeakStone_MainDB.playThroughSpoken == false then
        return false
    end
    local spoken = SpokenAPI()
    if not spoken then
        return false
    end
    local ok, compatible = pcall(spoken.IsCompatible, spoken, 1)
    if not (ok and compatible) then
        return false
    end
    -- The player switched SpeakStone off on Spoken's own page: SpeakStone plays by itself, as without Spoken.
    if type(spoken.IsPartOn) == "function" then
        local okPart, on = pcall(spoken.IsPartOn, spoken, SOURCE_KEY)
        if okPart and on == false then
            return false
        end
    end
    return true
end

-- SpeakStone's voice packs with clips in them, by folder: Spoken counts them on SpeakStone's card, and without a count
-- its welcome window told players "No voice pack installed. Nothing is read aloud" (owner's screenshot, 2026-12-28).
local function Packs()
    local names = {}
    for name, lengths in pairs(addon.soundSources or {}) do
        if name ~= addonName and type(lengths) == "table" and next(lengths) ~= nil then
            names[#names + 1] = name
        end
    end
    table.sort(names)
    return names
end

local function GetSource()
    if source then
        return source
    end
    if broken then
        return nil
    end
    local spoken = SpokenAPI()
    if not spoken then
        return nil
    end
    local ok, result = pcall(spoken.RegisterSource, spoken, SOURCE_KEY, {
        title = "SpeakStone",
        addon = addonName,
        about = "Quest, gossip and book voices from SpeakStone, similar to the in-game characters.",
        icon = "Interface\\AddOns\\" .. addonName .. "\\cs_icon.tga",
        order = PAGE_ORDER,
        packs = Packs,
    })
    if not (ok and type(result) == "table") and type(spoken.GetSource) == "function" then
        -- RegisterSource refuses a key taken twice; the source may already be ours.
        local okGet, existing = pcall(spoken.GetSource, spoken, SOURCE_KEY)
        if okGet and type(existing) == "table" then
            ok, result = true, existing
        end
    end
    if ok and type(result) == "table" and type(result.PlayNow) == "function" and type(result.Remove) == "function" then
        source = result
        return source
    end
    broken = true
    if addon.DebugPrint then
        addon.DebugPrint("Spoken found but its player could not be used: " .. tostring(result))
    end
    return nil
end
Bridge.GetSource = GetSource

-- The page behind the Settings button on SpeakStone's card, which was greyed out without one (owner, 2026-12-28): a
-- doorway to SpeakStone's own window.
local pageAdded
local function AddPage(spoken)
    if pageAdded or type(spoken.AddSettingsPage) ~= "function" or not addon.BuildSpokenPage then
        return
    end
    pageAdded = true
    local ok, err = pcall(function()
        spoken:AddSettingsPage(addon.BuildSpokenPage(), "SpeakStone", PAGE_ORDER)
    end)
    if not ok and addon.DebugPrint then
        addon.DebugPrint("SpeakStone's page in Spoken's settings: " .. tostring(err))
    end
end

-- Register as SpeakStone loads: Spoken draws its page at PLAYER_LOGIN, before our own login handler runs, so a card
-- registered then was missing from it (owner's screenshot, 2026-12-28). Also with SpeakStone switched off on that page
-- (Bridge.Enabled asks that for each line): without its card nobody could switch it on again.
function Bridge.Register()
    if addon.IS_FOREVER or (type(SpeakStone_MainDB) == "table" and SpeakStone_MainDB.playThroughSpoken == false) then
        return
    end
    local spoken = SpokenAPI()
    if not spoken then
        return
    end
    local ok, compatible = pcall(spoken.IsCompatible, spoken, 1)
    if ok and compatible and GetSource() then
        AddPage(spoken)
    end
end

local function Plain(value)
    if type(value) ~= "string" or value == "" then
        return nil
    end
    if addon.IsSecret and addon.IsSecret(value) then
        return nil
    end
    return value
end

-- The line's title in Spoken, with how many of SpeakStone's lines wait behind it. They wait in SpeakStone's own queue, so
-- Spoken's list does not show them, and a quest opened during a long story looked forgotten (owner, 2026-12-28).
local function Label(soundData)
    local title = Plain(soundData.title)
    local waiting = #(addon.speechQueue or {})
    if waiting == 0 then
        return title
    end
    return (title and (title .. "  ") or "") .. "(" .. waiting .. " waiting)"
end

local function CreatureID(guid)
    guid = Plain(guid)
    if not guid then
        return nil
    end
    local ok, unitType, _, _, _, _, id = pcall(strsplit, "-", guid)
    if ok and (unitType == "Creature" or unitType == "Vehicle") then
        return tonumber(id)
    end
end

-- What Spoken's round frame shows: the speaker, else the place's own picture for a story, else Spoken's icon of its zone;
-- a book or a notice where there is nobody and nothing to show, as Spoken does for its own lines. Never an empty ring
-- (owner, 2026-12-28: "no art?").
local function Portrait(soundData, creatureID)
    if creatureID then
        return { kind = "model", creatureID = creatureID }
    end
    local texture, coords = soundData.loreFace, soundData.loreFaceCoords
    if not texture and soundData.loreMap and Spoken and Spoken.ZoneIcon then
        local ok, icon, crop = pcall(Spoken.ZoneIcon, Spoken, soundData.loreMap)
        if ok and icon then
            texture, coords = icon, crop
        end
    end
    if not texture then
        local pages = soundData.textType == "lore" or soundData.textType == "book" or soundData.textType == "item"
        texture = pages and "Interface\\Icons\\INV_Misc_Book_09" or "Interface\\Icons\\INV_Misc_Note_01"
        coords = nil
    end
    return { kind = "texture", texture = texture, texCoord = coords or { 0.08, 0.92, 0.08, 0.92 } }
end

local function StopPlayer(player)
    player.stopped = true
    if player.clip and source then
        pcall(source.Remove, source, player.clip)
    end
end

-- The clips this file made, to tell them from the ones Spoken makes from the same pack (IsOurPack).
local ownClips = setmetatable({}, { __mode = "k" })

-- Hand `soundData` (DoPlaySound's table) to Spoken. Returns a player shaped like addon.PlayClip's ({ handle, offset,
-- Stop }), or nil when Spoken is not there or would not take it: the caller then plays it itself. `onEnd(finished)`
-- runs once when Spoken is done with the line (played out, skipped, dropped), never after player:Stop().
-- `onStart(at)` runs each time the voice starts, `at` seconds into the line: at once as a rule (before this returns), later
-- for a line Spoken holds, again for each chunk and after a pause in Spoken. player.speaking says whether it is heard now.
function Bridge.Play(soundData, fromSeconds, onEnd, onStart)
    if not (soundData and Bridge.Enabled()) then
        return nil
    end
    local src = GetSource()
    local path = soundData.soundPath
    if not src or type(path) ~= "string" then
        return nil
    end

    local total = tonumber(soundData.duration)
    if total and total <= 0 then
        total = nil
    end
    -- A long clip is stored as chunks (ClipChunks.lua): Spoken plays them as one line, part after part.
    local starts = addon.ClipChunkStarts and addon.ClipChunkStarts(path) or { 0 }
    local first = 1
    local from = tonumber(fromSeconds) or 0
    for i = #starts, 1, -1 do
        if from >= starts[i] then
            first = i
            break
        end
    end

    local creatureID = CreatureID(soundData.npcGUID) or tonumber(soundData.npcID)
    local present = {
        header = Plain(soundData.npcName),
        label = Label(soundData),
        transcript = Plain(soundData.text),
        portrait = Portrait(soundData, creatureID),
    }
    local baseKey = "ss:" .. tostring(soundData.soundFile or path)
    local player = { offset = starts[first], handle = baseKey, Stop = StopPlayer, present = present }
    local chunked = #starts > 1

    local function Part(i)
        local nextStart = starts[i + 1]
        local length
        if nextStart then
            length = nextStart - starts[i]
        elseif total then
            length = math.max(total - starts[i], 0.1)
        end
        local clip = {
            key = chunked and (baseKey .. ":" .. i) or baseKey,
            path = chunked and addon.ClipChunkPath(path, i) or path,
            length = length,
            priority = soundData.textType == "gossip" and "low" or "normal",
            group = chunked and baseKey or nil,
            continues = nextStart ~= nil or nil,
            span = (chunked and total) and { before = starts[i], total = total } or nil,
            present = present,
        }
        ownClips[clip] = true
        clip.startCallback = function()
            if player.stopped or player.clip ~= clip then
                return
            end
            player.speaking = true
            if onStart then
                onStart(starts[i])
            end
        end
        clip.stopCallback = function(_, finished)
            if player.stopped or player.clip ~= clip then
                return
            end
            if finished and nextStart then
                local nextClip = Part(i + 1)
                player.clip = nextClip
                local ok, queued = pcall(src.Continue or src.Enqueue, src, nextClip)
                if ok and queued then
                    return
                end
            end
            player.stopped, player.speaking = true, false
            if onEnd then
                onEnd(finished and true or false)
            end
        end
        return clip
    end

    local clip = Part(first)
    player.clip = clip
    local ok, queued = pcall(src.PlayNow, src, clip)
    if not (ok and queued) then
        player.stopped = true
        if addon.DebugPrint then
            addon.DebugPrint("Spoken did not take " .. tostring(soundData.soundFile) .. " (" .. tostring(queued) .. "); playing it here")
        end
        return nil
    end
    return player
end

-- Another line joined SpeakStone's queue: say so on the line Spoken is reading.
function Bridge.ShowWaiting()
    local current = addon.activeSound
    local player = current and current.viaSpoken and current.player
    if not (player and player.present) then
        return
    end
    player.present.label = Label(current)
    local spoken = SpokenAPI()
    if spoken and type(spoken.RefreshPlayer) == "function" then
        spoken:RefreshPlayer()
    end
end

-- Whether the player stopped or paused this line in Spoken's player.
function Bridge.Halted(soundData)
    local spoken = soundData and soundData.viaSpoken and SpokenAPI()
    if not (spoken and type(spoken.IsPaused) == "function") then
        return false
    end
    local ok, paused = pcall(spoken.IsPaused, spoken)
    return ok and paused == true
end

-- Spoken let go of our line before its end: Skip, or its queue menu. The next of SpeakStone's waiting lines follows, as it
-- does after SpeakStone's own Next. It was taken for a Stop, which drops the queue, so skipping a lore story lost the
-- quest waiting behind it (owner, 2026-12-28). A frame later: Spoken is still taking the line out. Its Stop-everything
-- button empties SpeakStone's queue in that time (WatchStopAll).
function Bridge.AfterSkip()
    if #addon.speechQueue == 0 then
        addon.ClearSpeechQueue()
        return
    end
    C_Timer.After(0, function()
        if not addon.activeSound and not addon.pausedSound and #addon.speechQueue > 0 then
            addon.PlayNextQueued()
        end
    end)
end

-- Spoken tells sources the same thing for Skip and for its Stop-everything button, so the button is watched where it is
-- (internal, so guarded: without it that button acts like Skip).
local function WatchStopAll()
    local env = rawget(_G, "SpokenEnv")
    local queue = type(env) == "table" and rawget(env, "SoundQueue")
    if type(queue) == "table" and type(queue.RemoveAllSoundsFromQueue) == "function" then
        hooksecurefunc(queue, "RemoveAllSoundsFromQueue", function()
            addon.ClearSpeechQueue()
        end)
    end
end

-- Who reads SpeakStone's lines now, for the button at the foot of the settings window: "spoken"; "speakstone" (the
-- player's setting); "partoff" (SpeakStone is switched off on Spoken's page); "unusable" (this Spoken will not take
-- them); nil without Spoken.
function Bridge.Reader()
    if addon.IS_FOREVER or type(rawget(_G, "Spoken")) ~= "table" then
        return nil
    elseif type(SpeakStone_MainDB) == "table" and SpeakStone_MainDB.playThroughSpoken == false then
        return "speakstone"
    elseif Bridge.Enabled() then
        return "spoken"
    end
    local spoken = SpokenAPI()
    local ok, on = pcall(function() return spoken:IsPartOn(SOURCE_KEY) end)
    return (not broken and ok and on == false) and "partoff" or "unusable"
end

-- --------------------------------------------------------------------------
-- One line, read once (2026-12-28). SpeakStone's own packs for Spoken (SpokenCommunity_speakstone*, from Spoken
-- Manager) hold the same lines as SpeakStone's packs, and a SpeakStone pack made for both add-ons (tools/dual_pack.py)
-- is read by each of them. With both installed Spoken reads a line and SpeakStone reads it
-- again, so SpeakStone gives way: DoPlaySound asks Covers before it plays, and OnQueued stops a line of ours that
-- Spoken takes up a moment later. This holds with "Play through Spoken's player" off too: then both would speak at
-- once. Only our own packs count: another team's voice is the player's choice beside SpeakStone's.
-- --------------------------------------------------------------------------
local OUR_PACKS = "SpokenCommunity_speakstone"
local BOTH_PACKS = "\\SpeakStone_Pack_"
local PASSAGE = { accept = "description", progress = "progress", complete = "completion",
    description = "description", completion = "completion" }
-- SpeakStone waits out its autoplay delay first. A line Spoken took up in that time and the player already skipped, or
-- that was over in a second, stays read.
local RECENT_SECONDS = 10
local recent = {}

local function Letters(text)
    text = Plain(text)
    text = text and text:lower():gsub("[%s%p]+", "")
    return text ~= "" and text or nil
end

local function IsOurPack(clip)
    local path = type(clip) == "table" and Plain(clip.path)
    if not path then
        return nil
    end
    -- From a SpeakStone pack: Spoken's own reading of it, not the lines this file hands over.
    return (path:find(OUR_PACKS, 1, true) or (path:find(BOTH_PACKS, 1, true) and not ownClips[clip])) and path or nil
end

-- Whether Spoken's `clip`, from a pack of ours, is the line in `soundData`.
local function SameLine(clip, soundData)
    local path = IsOurPack(clip)
    local kind = soundData.textType
    if not path then
        return false
    end
    local stem = path:match("([^\\/]+)%.%w+$") or ""
    local file = tostring(soundData.soundFile or "")
    local present = type(clip.present) == "table" and clip.present or {}
    local ownStem = file:gsub("%.%w+$", "")

    if stem ~= "" and stem == ownStem then
        return true
    elseif kind == "lore" then
        return stem == (ownStem:gsub("^zonelore_", "lore_zone_"))
    elseif kind == "item" then
        if type(clip.book) ~= "table" then
            return false
        end
        -- Spoken reads on through the book by itself, so any page of it will do.
        local title = Letters(soundData.title)
        if title and (title == Letters(present.label) or title == Letters(present.header)) then
            return true
        end
        local text = Letters(soundData.text)
        return text ~= nil and text == Letters(present.transcript)
    elseif kind == "gossip" then
        if not (path:find("[\\/]gossip[\\/]") or stem:find("^npc%d+_gossip")) then
            return false
        end
        -- Both read the window's words: an NPC's second page is another line.
        local theirs, ours = Letters(clip.text), Letters(soundData.text)
        if theirs and ours then
            return theirs == ours
        end
        local npc = CreatureID(clip.unitGUID)
        return npc ~= nil and npc == (CreatureID(soundData.npcGUID) or tonumber(soundData.npcID))
    end
    -- "100-accept" in a pack for Spoken ("f-100-accept": what a female player hears), "100_description" in one for both.
    local quest, passage = stem:gsub("^f%-", ""):match("^(%d+)[%-_](%l+)")
    local ourQuest, ourPassage = file:match("^(%d+)_(%l+)")
    return quest ~= nil and quest == ourQuest and PASSAGE[passage] == ourPassage
end

-- Whether Spoken has this line from a pack of ours, so SpeakStone should not read it as well. `soundData.asked`: the
-- player pressed Play. Then only a line still in Spoken's queue counts, and a paused one goes on.
function Bridge.Covers(soundData)
    local spoken = not addon.IS_FOREVER and SpokenAPI()
    if not (spoken and soundData and type(spoken.GetQueue) == "function") then
        return false
    end
    local ok, queue = pcall(spoken.GetQueue, spoken)
    for _, clip in ipairs(ok and type(queue) == "table" and queue or {}) do
        if SameLine(clip, soundData) then
            if soundData.asked and clip == queue[1] and type(spoken.IsPaused) == "function" and type(spoken.Resume) == "function"
                and spoken:IsPaused() then
                spoken:Resume()
            end
            return true
        end
    end
    if soundData.asked then
        return false
    end
    for i = #recent, 1, -1 do
        if GetTime() - recent[i].at > RECENT_SECONDS then
            table.remove(recent, i)
        elseif SameLine(recent[i].clip, soundData) then
            return true
        end
    end
    return false
end

local function OnQueued(clip)
    if not IsOurPack(clip) then
        return
    end
    recent[#recent + 1] = { clip = clip, at = GetTime() }
    local current = addon.activeSound
    if not (current and current.isPlaying and SameLine(clip, current)) then
        return
    end
    -- After Spoken is done adding it: taking ours out of its queue from inside this call would run its queue twice.
    C_Timer.After(0, function()
        if addon.activeSound == current and current.isPlaying then
            addon.StopCurrentSound(true)
            if current.questID and addon.PlayNextQueued then
                addon.PlayNextQueued()
            end
        end
    end)
end

-- Spoken took it out unheard (behind too many others, say): then SpeakStone may read it.
local function OnDropped(clip)
    for i = #recent, 1, -1 do
        if recent[i].clip == clip then
            table.remove(recent, i)
        end
    end
end

-- Whether Spoken Quests is about to read this page itself, from any pack. It marks the words in Dialogue UI's window,
-- and cannot find them once DialogueSync.lua has blanked them. Its own check, as its Dialogue UI part asks it: internal,
-- so guarded, and "no" when it is not there. A Play press is SpeakStone's to read.
local PAGE_EVENT = { description = "QUEST_DETAIL", progress = "QUEST_PROGRESS", completion = "QUEST_COMPLETE" }
function Bridge.SpokenWillRead(soundData)
    local quests = not addon.IS_FOREVER and rawget(_G, "VoiceOver")
    if type(quests) ~= "table" or rawget(quests, "AddonFolder") ~= "Spoken_Quests" or not soundData or soundData.asked then
        return false
    end
    local part = rawget(quests, "Addon")
    if type(part) ~= "table" or type(part.ExpectedLine) ~= "function" then
        return false
    end
    local event = PAGE_EVENT[soundData.textType]
    if soundData.textType == "gossip" then
        event = soundData.questGreeting and "QUEST_GREETING" or "GOSSIP_SHOW"
    end
    if not event then
        return false
    end
    local ok, text = pcall(part.ExpectedLine, part, event, true)
    return ok and type(text) == "string" and text ~= ""
end

-- Our line stopped being heard without ending: paused in Spoken, or another line went in front. The words in Dialogue
-- UI go back whole, as on SpeakStone's own Pause; onStart picks them up when the voice returns.
local function OnAudioChanged()
    local current = addon.activeSound
    local player = current and current.viaSpoken and current.player
    if not (player and player.speaking and player.clip) then
        return
    end
    local spoken = SpokenAPI()
    if not (spoken and type(spoken.GetCurrent) == "function" and type(spoken.IsPaused) == "function") then
        return
    end
    if spoken:GetCurrent() ~= player.clip or spoken:IsPaused() then
        player.speaking = false
        if addon.QuestTextSyncNotify then
            addon.QuestTextSyncNotify("stop", current)
        end
    end
end

function Bridge.Watch()
    local spoken = not addon.IS_FOREVER and SpokenAPI()
    if spoken and type(spoken.RegisterCallback) == "function" then
        spoken:RegisterCallback("CLIP_QUEUED", OnQueued)
        spoken:RegisterCallback("CLIP_DROPPED", OnDropped)
        spoken:RegisterCallback("AUDIO_CHANGED", OnAudioChanged)
        WatchStopAll()
    end
end

local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("ADDON_LOADED")
loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function(self, event, name)
    if event == "ADDON_LOADED" and name ~= addonName then
        return
    end
    self:UnregisterEvent(event)
    for _, start in ipairs(event == "ADDON_LOADED" and { Bridge.Register } or { Bridge.Register, Bridge.Watch }) do
        local ok, err = pcall(start)
        if not ok and geterrorhandler then
            geterrorhandler()(err)
        end
    end
end)
