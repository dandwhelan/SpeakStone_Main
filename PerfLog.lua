local addonName, addon = ...

-- /ss perf: a recorder for how much SpeakStone costs while you play (owner, 2026-12-29: "performance testing and going
-- into dungeons / delves / bosses"). Off unless switched on, and off means no event, no timer and no reading.
-- On, once a second it reads the game's own add-on profiler (C_AddOnProfiler, milliseconds a frame) and adds it up for
-- each place (dungeon, delve, raid, battleground, the world) and each boss fight. Kept in SpeakStone_MainDB.perfLog,
-- which the game writes at log-out and /reload; the short line in chat says the same at the end of a place or a fight.

local KEEP = 80             -- places and fights remembered
local SHORTEST = 20         -- seconds; a shorter stay is not worth a line
local TOP_EVERY = 5         -- seconds between looks at which add-ons cost the most
local DELVE_DIFFICULTY = 208

local GOLD, GREY, END = "|cffffd100", "|cff9d9d9d", "|r"
local KIND = { party = "Dungeon", raid = "Raid", pvp = "Battleground", arena = "Arena", scenario = "Scenario" }

local place, fight          -- what is being added up: the place you are in, and the boss fight inside it
local ticker, loadingSince
local events = CreateFrame("Frame")

local function DB() return SpeakStone_MainDB end

local function Say(text) print(GOLD .. "SpeakStone:" .. END .. " " .. text) end

local function Clean(name)
    if type(name) ~= "string" or (addon.IsSecret and addon.IsSecret(name)) or name == "" then return "?" end
    return name
end

-- A reading of the profiler, 0 when the client has none to give.
local function Metric(which, name)
    local P, E = C_AddOnProfiler, Enum and Enum.AddOnProfilerMetric
    if not (P and E and E[which]) then return 0 end
    local ok, value
    if name == "all" then
        ok, value = pcall(P.GetOverallMetric, E[which])
    elseif name == "game" then
        ok, value = pcall(P.GetApplicationMetric, E[which])
    else
        ok, value = pcall(P.GetAddOnMetric, addonName, E[which])
    end
    return ok and type(value) == "number" and not (addon.IsSecret and addon.IsSecret(value)) and value or 0
end

local COUNTS = { over1 = "CountTimeOver1Ms", over5 = "CountTimeOver5Ms", over10 = "CountTimeOver10Ms",
    over50 = "CountTimeOver50Ms", over100 = "CountTimeOver100Ms" }

local function Open(kind, name)
    local r = { kind = kind, name = Clean(name), at = time(), n = 0, own = 0, all = 0, game = 0, fps = 0, low = 9999,
        said = 0, saidOwn = 0, top = {}, from = {}, peak = Metric("PeakTime") }
    for key, metric in pairs(COUNTS) do
        r.from[key], r.from["all" .. key] = Metric(metric), Metric(metric, "all")
    end
    return r
end

local function Line(r)
    return string.format("%s%s|r %s, %d min %02d s: %.0f fps (lowest %.0f). SpeakStone %.3f ms a frame, all add-ons %.2f ms%s.",
        GOLD, r.kind, r.name, math.floor(r.secs / 60), r.secs % 60, r.fps, r.low, r.own, r.all,
        r.over10 > 0 and string.format("; %d frame(s) where it took over 10 ms", r.over10) or "")
end
addon.PerfLine = Line

local function Close(r)
    if not r or r.n < SHORTEST or not DB() then return end
    local rec = { kind = r.kind, name = r.name, at = r.at, secs = r.n, own = r.own / r.n, all = r.all / r.n,
        game = r.game / r.n, fps = r.fps / r.n, low = r.low, said = r.said,
        ownWhileReading = r.said > 0 and r.saidOwn / r.said or nil, lua = collectgarbage("count") / 1024, top = {} }
    for key, metric in pairs(COUNTS) do
        rec[key] = Metric(metric) - r.from[key]
        rec["all" .. key] = Metric(metric, "all") - r.from["all" .. key]
    end
    local peak = Metric("PeakTime")
    if peak > r.peak then rec.peak = peak end      -- the session's worst frame happened in here
    for name, sum in pairs(r.top) do rec.top[#rec.top + 1] = { name = name, ms = sum / math.max(1, r.looks or 1) } end
    table.sort(rec.top, function(a, b) return a.ms > b.ms end)
    for i = #rec.top, 9, -1 do rec.top[i] = nil end
    local log = DB().perfLog or {}
    DB().perfLog = log
    log[#log + 1] = rec
    while #log > KEEP do table.remove(log, 1) end
    if r.kind ~= "World" then Say(Line(rec)) end
end

local function Add(r, own, all, game, fps, reading, top)
    r.n = r.n + 1
    r.own, r.all, r.game, r.fps = r.own + own, r.all + all, r.game + game, r.fps + fps
    if fps < r.low then r.low = fps end
    if reading then r.said, r.saidOwn = r.said + 1, r.saidOwn + own end
    if top then
        r.looks = (r.looks or 0) + 1
        for _, t in ipairs(top) do r.top[t.addOnName] = (r.top[t.addOnName] or 0) + t.metricValue end
    end
end

local beat = 0
local function Sample()
    if loadingSince or not place then return end
    beat = beat + 1
    local top
    if beat % TOP_EVERY == 0 and C_AddOnProfiler and C_AddOnProfiler.GetTopKAddOnsForMetric then
        local ok, list = pcall(C_AddOnProfiler.GetTopKAddOnsForMetric, Enum.AddOnProfilerMetric.RecentAverageTime, 8)
        top = ok and type(list) == "table" and list or nil
    end
    local sd = addon.activeSound
    local own, all, game = Metric("RecentAverageTime"), Metric("RecentAverageTime", "all"), Metric("RecentAverageTime", "game")
    local fps, reading = GetFramerate(), sd ~= nil and sd.isPlaying == true
    Add(place, own, all, game, fps, reading, top)
    if fight then Add(fight, own, all, game, fps, reading, top) end
end

local function Here()
    local name, kind, difficulty = GetInstanceInfo()
    if kind == "none" or not kind then return "World", GetRealZoneText() end
    return difficulty == DELVE_DIFFICULTY and "Delve" or KIND[kind] or "Scenario", name
end

local function Note(what, seconds)
    local log = DB().perfLog or {}
    DB().perfLog = log
    log[#log + 1] = { kind = what, name = Clean(GetRealZoneText and GetRealZoneText()), at = time(), secs = seconds }
    while #log > KEEP do table.remove(log, 1) end
end

events:SetScript("OnEvent", function(_, event, ...)
    if event == "LOADING_SCREEN_ENABLED" then
        loadingSince = time()
    elseif event == "LOADING_SCREEN_DISABLED" then
        if loadingSince then Note("Loading screen", time() - loadingSince) end
        loadingSince = nil
    elseif event == "PLAYER_ENTERING_WORLD" then
        Close(fight) Close(place)
        fight, place = nil, Open(Here())
        loadingSince = nil
    elseif event == "ENCOUNTER_START" then
        local _, name = ...
        Close(fight)
        fight = Open("Boss", name)
    elseif event == "ENCOUNTER_END" then
        Close(fight)
        fight = nil
    elseif event == "PLAYER_LOGOUT" then
        Close(fight) Close(place)
        fight, place = nil, nil
        DB().perfLeftAt = time()
    end
end)

local EVENTS = { "PLAYER_ENTERING_WORLD", "ENCOUNTER_START", "ENCOUNTER_END", "PLAYER_LOGOUT", "LOADING_SCREEN_ENABLED",
    "LOADING_SCREEN_DISABLED" }

local function Start()
    if ticker then return end
    for _, event in ipairs(EVENTS) do pcall(events.RegisterEvent, events, event) end
    ticker = C_Timer.NewTicker(1, Sample)
end

local function Stop()
    if not ticker then return end
    ticker:Cancel()
    ticker = nil
    events:UnregisterAllEvents()
    Close(fight) Close(place)
    fight, place, loadingSince = nil, nil, nil
end

-- /ss perf switches it, /ss perf show lists what it has, /ss perf clear empties it.
function addon.PerfCommand(word)
    local db = DB()
    if not db then return end
    if word == "show" then
        local log = db.perfLog or {}
        if #log == 0 then return Say("nothing recorded yet. /ss perf switches the recorder on.") end
        for i = math.max(1, #log - 14), #log do
            local r = log[i]
            print(r.own and Line(r) or string.format("%s%s|r %s: %d s", GOLD, r.kind, r.name, r.secs))
        end
    elseif word == "clear" then
        db.perfLog = nil
        Say("the recorder's list is empty.")
    elseif ticker then
        db.perfRecording = nil
        Stop()
        Say("performance recorder off. " .. GREY .. "/ss perf show|r lists what it measured.")
    else
        db.perfRecording = true
        Start()
        place = Open(Here())
        Say("performance recorder on. Play as usual: each dungeon, delve, raid and boss gets a line in chat.")
        if not (C_AddOnProfiler and C_AddOnProfiler.IsEnabled and C_AddOnProfiler.IsEnabled()) then
            Say("this game's add-on profiler is off, so only frame rates are recorded.")
        end
    end
end

-- Switched on in an earlier session: carry on from this one's first loading screen, and note how long a /reload took.
local first = CreateFrame("Frame")
first:RegisterEvent("PLAYER_LOGIN")
first:RegisterEvent("PLAYER_ENTERING_WORLD")
first:SetScript("OnEvent", function(self, event, _, isReload)
    local db = DB()
    if event == "PLAYER_LOGIN" then
        if db and db.perfRecording then Start() end
        return
    end
    self:UnregisterAllEvents()
    if not (db and db.perfRecording) then return end
    local left = db.perfLeftAt
    db.perfLeftAt = nil
    if isReload and type(left) == "number" and time() - left < 600 then Note("Reload", time() - left) end
end)
