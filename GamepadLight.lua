local addonName, addon = ...

-- The PlayStation controller's light bar follows the voice: a slow pulse while a line is read, in a colour for the
-- kind of line, and a steady dim white while it is paused. When the voice is done the bar gets back the colour it had.
--
-- Driven by what is playing, not by a list of events: playback wakes it (NotifySpeechFrame, "start" and "pause"), and
-- from then on it looks for itself until nothing is playing or paused. So no way of ending a line can leave it lit.

local function DB()
    return SpeakStone_MainDB or {}
end

local COLORS = {
    quest  = { 1.00, 0.70, 0.00 },  -- gold
    gossip = { 0.10, 0.90, 0.25 },  -- green
    lore   = { 0.55, 0.15, 1.00 },  -- purple: zone and boss stories
    item   = { 0.10, 0.45, 1.00 },  -- blue: books, letters and plaques
    paused = { 0.25, 0.25, 0.25 },
}

local STEP = 0.1              -- seconds between colour changes
local PULSE_SECONDS = 1.8
local PULSE_LOW = 0.3         -- dimmest point of the pulse, as a share of the full colour
local PAUSED_SECONDS = 60     -- a line left paused does not hold the light all evening
local PREVIEW_SECONDS = 3

local driver = CreateFrame("Frame")
driver:Hide()

local lit = false     -- the light bar shows our colour
local before          -- the colour it had, { r, g, b }; nil = none set
local broken = false  -- the client refused a call: no more attempts this session
local shownState, stateSince, previewUntil

local function Enabled()
    return not broken and DB().controllerLight ~= false
        and addon.ControllerLayout and addon.ControllerLayout() == "PS"
        and C_GamePad and C_GamePad.SetLedColor and C_GamePad.ClearLedColor and true or false
end

local function Restore()
    if not lit then return end
    lit = false
    if before then
        pcall(C_GamePad.SetLedColor, { r = before[1], g = before[2], b = before[3] })
    else
        pcall(C_GamePad.ClearLedColor)
    end
    before = nil
end

local function Light(color, level)
    if not lit then
        -- The game's faction colour, or another addon's. Copied: the client may hand out a table it reuses.
        before = nil
        local ok, c = pcall(function() return C_GamePad.GetLedColor and C_GamePad.GetLedColor() end)
        if ok and type(c) == "table" and c.r and c.g and c.b and (c.r + c.g + c.b) > 0 then
            before = { c.r, c.g, c.b }
        end
        lit = true
    end
    if not pcall(C_GamePad.SetLedColor, { r = color[1] * level, g = color[2] * level, b = color[3] * level }) then
        broken = true
    end
end

local function State(now)
    if previewUntil and now < previewUntil then return "quest" end
    previewUntil = nil
    local sd = addon.activeSound
    if sd and sd.isPlaying then
        return COLORS[sd.textType] and sd.textType or "quest"
    end
    return addon.pausedSound and "paused" or nil
end

local function Sleep()
    Restore()
    shownState, previewUntil = nil, nil
    driver:Hide()
end

local function Tick()
    local now = GetTime()
    local state = State(now)
    if not state or not Enabled() then
        Sleep()
        return
    end
    if state ~= shownState then
        shownState, stateSince = state, now
    end
    if state == "paused" and now - stateSince > PAUSED_SECONDS then
        Sleep()
        return
    end
    -- On the mouse the light goes back, and returns if the controller does while the line is still being read.
    if not (addon.padActive or previewUntil) then
        Restore()
        return
    end
    local level = 1
    if state ~= "paused" then
        local wave = 0.5 - 0.5 * math.cos((now - stateSince) / PULSE_SECONDS * 2 * math.pi)
        level = PULSE_LOW + (1 - PULSE_LOW) * wave
    end
    Light(COLORS[state], level)
end

driver:SetScript("OnUpdate", function(self, elapsed)
    self.accum = (self.accum or 0) + elapsed
    if self.accum < STEP then return end
    self.accum = 0
    Tick()
end)

-- A line started or was paused.
function addon.ControllerLightWake()
    if Enabled() then driver:Show() end
end

-- The settings tick box: a few pulses when it is turned on, whichever device ticked it.
function addon.ControllerLightChanged(on)
    if on and Enabled() then
        previewUntil = GetTime() + PREVIEW_SECONDS
        driver:Show()
    end
end

-- Also fires on /reload, which would otherwise leave the controller on our colour.
driver:RegisterEvent("PLAYER_LOGOUT")
driver:SetScript("OnEvent", Sleep)
