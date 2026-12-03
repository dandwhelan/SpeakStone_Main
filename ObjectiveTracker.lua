-- Play buttons on the game's own objective tracker (owner, 2026-12-01).
--
-- One small play button per quest, all in one column at the tracker's right edge. A click queues the quest's
-- description behind whatever quest line is being read (it plays at once when nothing is), so a player can line
-- up several quests from the tracker. Clicking the quest that is playing stops it; shift-click plays it now.
-- Kaliel's Tracker has its own buttons (KalielsTracker.lua) and hides this tracker.
--
-- Taint: the tracker's blocks are the client's. Nothing here writes to a block (no rightEdgeOffset, no moving
-- HeaderText); the button is a child frame anchored to the block, created from a hooksecurefunc.

local addonName, addon = ...

local MODULES = { "QuestObjectiveTracker", "CampaignQuestObjectiveTracker" }
local SIZE = 20
-- The column sits this far in from the block's right edge, leaving the edge to the quest item button the
-- tracker draws there, so every play button lines up whether or not its quest has an item.
local COLUMN_INSET = 30
local ICON = "Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up"

local buttons = {}   -- block -> button (the tracker pools its blocks, so a block keeps one button)

local function Enabled()
    return SpeakStone_MainDB and SpeakStone_MainDB.showKTTrackerButton ~= false
end

local function Voiced(questID)
    return questID and addon.QuestClipFor and addon.QuestClipFor(questID, "description") ~= nil
end

local function IsPlaying(questID)
    local cur = addon.GetCurrentSound and addon.GetCurrentSound()
    return cur and questID and cur.questID == questID and cur.textType == "description"
        and (cur.isPlaying or cur.nextSoundTimer) and true or false
end

local function IsQueued(questID)
    for _, q in ipairs(addon.speechQueue or {}) do
        if q.questID == questID and q.textType == "description" then return true end
    end
    return false
end

-- Shared with Kaliel's Tracker's buttons: stop the quest that is playing, otherwise queue it (shift: play now).
function addon.TrackerPlayClick(questID)
    if not questID then return end
    if IsPlaying(questID) then
        addon.StopCurrentSound()
    elseif IsShiftKeyDown() then
        addon.PlayQuestAudio("description", true, questID)
    elseif not IsQueued(questID) then
        addon.PlayQuestAudio("description", true, questID, true)
    end
end

-- Playing: the same play icon, pulsing (owner 2026-12-01: the speaker icon looked odd in the column).
local function UpdateButton(b)
    local q = b.questID
    local t = b:GetNormalTexture()
    local playing = IsPlaying(q)
    if b.pulse then
        if playing and not b.pulse:IsPlaying() then b.pulse:Play()
        elseif not playing and b.pulse:IsPlaying() then b.pulse:Stop() end
    end
    if playing then
        t:SetVertexColor(1, 1, 1)   -- no tint (owner: the gold did not look good); the pulse marks it
        b:SetAlpha(1)
    else
        if not b.voiced then
            t:SetVertexColor(0.45, 0.45, 0.45)
            b:SetAlpha(0.55)
        elseif IsQueued(q) then
            t:SetVertexColor(0.4, 1, 0.4)   -- waiting in the queue
            b:SetAlpha(1)
        else
            t:SetVertexColor(1, 1, 1)
            b:SetAlpha(1)
        end
    end
end

local function ButtonFor(block)
    local b = buttons[block]
    if b then return b end
    b = CreateFrame("Button", nil, block)
    b:SetSize(SIZE, SIZE)
    b:SetNormalTexture(ICON)
    b:SetHighlightTexture(ICON, "ADD")
    if b.CreateAnimationGroup then
        local g = b:CreateAnimationGroup()
        g:SetLooping("BOUNCE")
        local a = g:CreateAnimation("Alpha")
        a:SetFromAlpha(1)
        a:SetToAlpha(0.35)
        a:SetDuration(0.6)
        b.pulse = g
    end
    addon.SetUpPlayButton(b, {
        kind = "quest", title = "Read the quest description",
        hint = "Left-click: queue it after the line being read (plays now if nothing is), or stop it while it "
            .. "plays. Shift-click: play it now.",
        onClick = function(self)
            if self.voiced then addon.TrackerPlayClick(self.questID) end
            UpdateButton(self)
        end,
        voiced = function(self) return Voiced(b.questID) end,
    })
    buttons[block] = b
    return b
end

local function Dress(block)
    if type(block) ~= "table" then return end
    local questID = type(block.id) == "number" and block.id > 0 and block.id or nil
    local b = buttons[block]
    if not questID or not Enabled() then
        if b and b:IsShown() then
            b:Hide()
            -- Give the title its width back (the tracker's own right edge for it).
            if block.HeaderText then
                block.HeaderText:SetPoint("RIGHT", block, "RIGHT", -(block.rightEdgeOffset or 0), 0)
                if block.HeaderText.SetWordWrap then block.HeaderText:SetWordWrap(true) end
            end
        end
        return
    end
    b = ButtonFor(block)
    b.questID = questID
    b.voiced = Voiced(questID) and true or false
    b:SetFrameLevel(block:GetFrameLevel() + 3)
    b:ClearAllPoints()
    b:SetPoint("TOPRIGHT", block, "TOPRIGHT", -COLUMN_INSET, 3)   -- centred on the title line
    -- The title ends before the column instead of running under the button (owner 2026-12-01: long titles overlapped).
    -- Only the font string's anchor moves; nothing the tracker reads for its item buttons (rightEdgeOffset) is written.
    -- One line only: the tracker sized the block for the full-width title, so a wrapped second line would run into
    -- the objectives below (owner 2026-12-01). The end of a long title is cut off instead.
    if block.HeaderText then
        block.HeaderText:SetPoint("RIGHT", b, "LEFT", -3, 0)
        if block.HeaderText.SetWordWrap then block.HeaderText:SetWordWrap(false) end
    end
    UpdateButton(b)
    b:Show()
end

-- Blocks drawn before the hook (the tracker lays out at login, before the packs register).
local function Sweep()
    for _, name in ipairs(MODULES) do
        local module = _G[name]
        local used = type(module) == "table" and module.usedBlocks
        if type(used) == "table" then
            for _, byTemplate in pairs(used) do
                if type(byTemplate) == "table" then
                    for _, block in pairs(byTemplate) do Dress(block) end
                end
            end
        end
    end
end

local hooked = {}
local function Install()
    for _, name in ipairs(MODULES) do
        local module = _G[name]
        if type(module) == "table" and type(module.AddBlock) == "function" and not hooked[name] then
            hooked[name] = true
            hooksecurefunc(module, "AddBlock", function(_, block)
                local ok, err = pcall(Dress, block)
                if not ok and SpeakStone_MainDB and SpeakStone_MainDB.debugMode then
                    print("|cffffd100SpeakStone:|r tracker play button failed: " .. tostring(err))
                end
            end)
        end
    end
end

-- The settings toggle (showKTTrackerButton) and the packs registering after login.
function addon.RefreshObjectiveTracker()
    for block, b in pairs(buttons) do
        if not Enabled() then b:Hide() end
    end
    if Enabled() then pcall(Sweep) end
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:RegisterEvent("PLAYER_ENTERING_WORLD")
f:SetScript("OnEvent", function(self, event)
    Install()
    -- Packs register over the first moments of login; sweep again once they have, so voiced quests are not grey.
    if C_Timer then C_Timer.After(2, addon.RefreshObjectiveTracker) end
    if event == "PLAYER_ENTERING_WORLD" then self:UnregisterEvent("PLAYER_ENTERING_WORLD") end
end)

-- Icon state follows playback and the queue, on a light ticker while any button is on screen.
if C_Timer and C_Timer.NewTicker then
    C_Timer.NewTicker(0.5, function()
        for _, b in pairs(buttons) do
            if b:IsVisible() then UpdateButton(b) end
        end
    end)
end
