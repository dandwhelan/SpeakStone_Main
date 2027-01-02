-- The login pop-ups: no voice packs, a missing pack, the Lore pack, one-off news.
-- Cut out of SpeakStone_Main.lua on 2026-12-21, which had one top-level local left of the 200 Lua allows a file.
-- Loads right after it (SpeakStone_Main.toc).
local addonName, addon = ...

local function LorePackName()
    return addon.IS_FOREVER and "SpeakStone_Forever_Pack_Lore" or "SpeakStone_Pack_Lore"
end

-- Nudge players with no audio pack installed towards CurseForge. Only the
-- base addon's own entry in soundSources means no pack registered. Also asked
-- by the welcome window (Tutorial.lua).
function addon.HasAnyAudioPack()
    for packName in pairs(addon.soundSources or {}) do
        -- The base add-on's own entry is keyed "SpeakStone_Main" in both games; Forever's folder name is another, so
        -- a Forever player with no packs was never told (2026-12-21). The Lore pack reads no quest, greeting or book,
        -- so a player with only that one is told too.
        if packName ~= addonName and packName ~= "SpeakStone_Main" and packName ~= LorePackName() then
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
-- Its name and page on CurseForge, for every place that says it is missing (settings, Journal, welcome window).
function addon.LorePackInfo()
    if addon.IS_FOREVER then
        return "SpeakStone Forever Lore Voices", "https://www.curseforge.com/wow/addons/speakstone-forever-lore-voices"
    end
    return "SpeakStone Lore Voices", "https://www.curseforge.com/wow/addons/speakstone-lore-voices"
end
function addon.HasLorePack()
    return (addon.soundSources and addon.soundSources[LorePackName()] ~= nil)
        or (addon.PackOff ~= nil and addon.PackOff(LorePackName()))
end

local LORE_PACK_NEWS_TEXT = "New optional extra: the SpeakStone Lore pack\n\n"
    .. "A storyteller tells the story of each zone, area, dungeon and boss the first time you arrive, and the Journal's "
    .. "Lore book plays any story again.\n\n"
    .. "Choose which stories play in Settings > Zone lore: switch Zones, Areas, Dungeons, Raids and Bosses on or off, "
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

-- Shown once ever: the flag is saved the first time the prompt appears. Returns whether it showed a popup, and whether
-- there are no packs at all (the news names packs, so it waits until some are installed).
local function PromptForAudioPacksCore()
    -- Case 1: No audio packs installed at all
    if not addon.HasAnyAudioPack() then
        if not SpeakStone_MainDB.audioPackPromptShown then
            SpeakStone_MainDB.audioPackPromptShown = true
            print("|cff33ff99SpeakStone:|r " .. AUDIO_PACK_PROMPT_TEXT:gsub("\n\n", " "))
            print("|cff33ff99SpeakStone:|r " .. CURSEFORGE_URL)
            StaticPopup_Show("SPEAKSTONE_AUDIO_PACK_PROMPT")
            return true, true
        end
        return false, true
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

-- At most one SpeakStone popup per login; the news waits for a login with none, and the window that names the missing
-- packs (PackReminder.lua) for one without either.
function addon.PromptForAudioPacksIfMissing()
    if not SpeakStone_MainDB then
        return
    end
    local shown, noPacks = PromptForAudioPacksCore()
    if shown or (not noPacks and ShowNewsOnce()) then return end
    if addon.MaybeShowPackReminder then addon.MaybeShowPackReminder() end
end
