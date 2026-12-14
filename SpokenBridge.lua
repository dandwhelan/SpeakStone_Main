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
        order = 50,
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

-- Register at login, so SpeakStone has its card on Spoken's page before the first line plays.
function Bridge.Register()
    if Bridge.Enabled() then
        GetSource()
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

local function StopPlayer(player)
    player.stopped = true
    if player.clip and source then
        pcall(source.Remove, source, player.clip)
    end
end

-- Hand `soundData` (DoPlaySound's table) to Spoken. Returns a player shaped like addon.PlayClip's ({ handle, offset,
-- Stop }), or nil when Spoken is not there or would not take it: the caller then plays it itself. `onEnd(finished)`
-- runs once when Spoken is done with the line (played out, skipped, dropped), never after player:Stop().
function Bridge.Play(soundData, fromSeconds, onEnd)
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
        label = Plain(soundData.title),
        transcript = Plain(soundData.text),
        portrait = creatureID and { kind = "model", creatureID = creatureID } or nil,
    }
    local baseKey = "ss:" .. tostring(soundData.soundFile or path)
    local player = { offset = starts[first], handle = baseKey, Stop = StopPlayer }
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
            path = chunked and path:gsub("%.(%w+)$", "_c" .. i .. ".%1") or path,
            length = length,
            priority = soundData.textType == "gossip" and "low" or "normal",
            group = chunked and baseKey or nil,
            continues = nextStart ~= nil or nil,
            span = (chunked and total) and { before = starts[i], total = total } or nil,
            present = present,
        }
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
            player.stopped = true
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

local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")
    local ok, err = pcall(Bridge.Register)
    if not ok and geterrorhandler then
        geterrorhandler()(err)
    end
end)
