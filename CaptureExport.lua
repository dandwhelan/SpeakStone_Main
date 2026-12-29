-- The window that hands captured text over for the website, and /ssmissing and /ssharvest.
-- Cut out of SpeakStone_Main.lua on 2026-12-21, which had one top-level local left of the 200 Lua allows a file.
-- Loads right after it (SpeakStone_Main.toc).
local _, addon = ...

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
        local ui = addon.MenuTheme().ui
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
        local unknownLines = select(15, addon.HarvestCounts()) or 0
        print("SpeakStone capture: " .. (SpeakStone_MainDB.harvestEnabled and "|cff00ff00on|r" or "|cffff0000off|r"))
        -- Greetings and book text first: neither exists in the client's own
        -- files nor anywhere scrapeable, so capture is the only way they can
        -- ever be obtained. Quest text can at least be sourced elsewhere.
        print("  " .. npcs .. " NPC(s), " .. lines .. " greeting line(s).")
        if unknownLines > 0 then
            -- A window whose speaker the client would not name (Harvester.lua RecordUnknownGossip).
            print("  " .. unknownLines .. " greeting line(s) from windows with no NPC named.")
        end
        print("  " .. items .. " book(s)/plaque(s), " .. pages .. " page(s).")
        print("  " .. quests .. " quest(s), " .. passages .. " passage(s).")
        if unvoiced > 0 then
            -- A passage with no creature ID cannot be matched to a voice later.
            print("  " .. unvoiced .. " passage(s) have no NPC recorded (offered by an object or auto-accepted).")
        end
        print("  '/ssharvest export' to copy it all out, then paste at speakstone.beanw.co.uk.")
    end
end
