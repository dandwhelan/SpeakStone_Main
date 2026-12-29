-- The index of every installed clip (Journal) and the clip counts (settings).
-- Cut out of SpeakStone_Main.lua on 2026-12-21, which had one top-level local left of the 200 Lua allows a file.
-- Loads right after it (SpeakStone_Main.toc).
local _, addon = ...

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
        return index.packs, index.clips, index.questCount
    end
    if addon.audioCounts then
        local c = addon.audioCounts
        return c.packs, c.clips, c.questCount
    end
    local packs, clips = {}, 0
    local questSeen, questCount = {}, 0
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
    }
    return packs, clips, questCount
end

-- How much audio is actually installed, and where it came from. The settings
-- panel shows this: "no audio for this quest" and "no packs installed at all"
-- look identical from the player's side otherwise.
function addon.GetInstalledAudioSummary()
    local packs, clips, questCount = CountAudio()
    return packs, clips, questCount
end

-- --------------------------------------------------------------------------
-- When each voice pack last played something (the Journal's Packs page)
-- --------------------------------------------------------------------------
-- Owner, 2026-12-29: "show the last time a file from one of the packs played, and if it's not played for over 30 mins go
-- red and suggest disabling". Saved as packPlayed (pack folder -> time) and packSession (when this login began: a pack
-- that last played yesterday is not red the moment you log in, only after 30 minutes without it).
local PACK_IDLE = 30 * 60

function addon.NotePackPlayed(soundPath)
    local pack = type(soundPath) == "string" and soundPath:match("AddOns[\\/]+([^\\/]+)[\\/]")
    local db = SpeakStone_MainDB
    if not (pack and db) or not (addon.soundSources and addon.soundSources[pack]) then return end
    if type(db.packPlayed) ~= "table" then db.packPlayed = {} end
    db.packPlayed[pack] = time()
end

-- Seconds since the pack played (nil: never), and whether that is long enough to say so.
function addon.PackIdle(pack)
    local db, now = SpeakStone_MainDB or {}, time()
    local last = type(db.packPlayed) == "table" and tonumber(db.packPlayed[pack]) or nil
    local since = math.max(last or 0, tonumber(db.packSession) or now)
    return last and math.max(0, now - last) or nil, now - since >= PACK_IDLE
end

-- Installed, but switched off in the game's AddOns list: not missing, so nothing asks the player to go and get it.
function addon.PackOff(pack)
    if addon.soundSources and addon.soundSources[pack] then return false end
    local info = C_AddOns and C_AddOns.GetAddOnInfo
    if not info then return false end
    local ok, _, _, _, _, reason = pcall(info, pack)
    return ok and reason == "DISABLED"
end

function addon.AgoText(seconds)
    local minutes = math.floor((seconds or 0) / 60)
    if minutes < 1 then return "just now" end
    if minutes < 60 then return minutes .. " min ago" end
    local hours = math.floor(minutes / 60)
    if hours < 24 then return hours .. (hours == 1 and " hour ago" or " hours ago") end
    local days = math.floor(hours / 24)
    return days .. (days == 1 and " day ago" or " days ago")
end

local session = CreateFrame("Frame")
session:RegisterEvent("PLAYER_ENTERING_WORLD")
session:SetScript("OnEvent", function(self, event, isInitialLogin)
    self:UnregisterEvent(event)
    local db = SpeakStone_MainDB
    if db and (isInitialLogin or not tonumber(db.packSession)) then db.packSession = time() end
end)
