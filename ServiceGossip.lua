-- Straight to the vendor or trainer, with the chat window kept out of sight.
-- Cut out of SpeakStone_Main.lua on 2026-12-21, which had one top-level local left of the 200 Lua allows a file.
-- Loads right after it (SpeakStone_Main.toc).
local _, addon = ...
local IsSecret, DebugPrint = addon.IsSecret, addon.DebugPrint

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
function addon.ServiceToSkipTo()
    if not SpeakStone_MainDB or SpeakStone_MainDB.skipServiceGossip == false then
        return nil
    end
    if IsShiftKeyDown and IsShiftKeyDown() then
        return nil
    end
    return ServiceOnlyOption()
end

-- Opens the service. Returns true when it did.
function addon.SkipToService(option)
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

function addon.HideGossipWindows()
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

-- At GOSSIP_CLOSED: Dialogue UI fades its window out after the chat ends, so
-- its alpha is given back once that is over, not at once.
local CLOSE_FADE = 0.6
function addon.ShowGossipWindowsAfterClose()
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
