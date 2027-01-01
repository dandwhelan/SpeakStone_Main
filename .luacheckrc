-- luacheck config for the hand-written add-on code (.github/workflows/lint.yml).
-- Generated data files and bundled libraries are only syntax-checked (luac -p), not linted.
std = "lua51"
max_line_length = false
codes = true

exclude_files = {
    "Libs/**",
    "tools/**",
    -- Generated data (tools/build_*.py): huge tables, never hand-edited.
    "BookTexts.lua", "DynamicGossipNPCs.lua", "GiverDisplays.lua", "GossipTexts.lua", "LoreArt.lua",
    "NPCNames.lua", "QuestInfo.lua", "QuestTexts.lua", "QuestTitles.lua", "SoundLengths.lua",
    "SpeakerGaps.lua", "VoicedLines.lua", "ZoneLoreData.lua",
}

ignore = {
    "212",          -- unused argument: event handlers and callbacks take arguments they don't need
    "211/addonName", -- `local addonName, addon = ...` heads every file
    "431", "432",   -- shadowing an upvalue: widespread and deliberate (self, frame, info)
    "542",          -- empty if branch: used to say in a comment why a case does nothing
    "131/SLASH_.*", "131/BINDING_.*", -- read by WoW, never by this code
    "131/SpeakStone_.*", -- entry points called by keybindings (Bindings.xml) and the sound packs
}

-- Globals this add-on owns: saved variables, data tables from the generated files, the pack and keybinding entry
-- points, and the slash-command and keybinding names WoW reads.
globals = {
    "SpeakStone_MainDB", "SpeakStone_ForeverMainDB", "SpeakStone_LoreCharDB", "SpeakStone_WorkerReceipt",
    "SpeakStoneHarvesterDB", -- the retired standalone Harvester's saved variables, imported if it is still installed
    "SpeakStone_RegisterSoundPack", "SpeakStone_RegisterSentenceTimings", "SpeakStone_RegisterClipChunks",
    "SpeakStone_RegisterLore",
    "PlayQuestAudio", "SpeakStone_TogglePause", "SpeakStone_Stop", "SpeakStone_Next", "SpeakStone_Previous",
    "SpeakStone_Replay", "SpeakStone_ControllerFocus",
    "SlashCmdList", "StaticPopupDialogs", "UISpecialFrames",
}
-- SLASH_SPEAKSTONE*, BINDING_HEADER_SPEAKSTONE, BINDING_NAME_*: names WoW reads, set once at file scope.
allow_defined_top = true

read_globals = {
    -- Generated data files and named frames of this add-on.
    "SpeakStoneSoundLengths", "SpeakStone_BookTexts", "SpeakStone_BookTitles", "SpeakStone_DynamicGossipNPCs",
    "SpeakStone_GiverDisplay", "SpeakStone_GossipTexts", "SpeakStone_GossipTranscribed", "SpeakStone_NPCNames",
    "SpeakStone_QuestContinentOf", "SpeakStone_QuestGiverOf", "SpeakStone_QuestNames", "SpeakStone_QuestTextChunk", "SpeakStone_QuestTextTakes",
    "SpeakStone_QuestTexts", "SpeakStone_QuestTitles", "SpeakStone_QuestZoneOf", "SpeakStone_SpeakerGaps",
    "SpeakStone_VoicedLines", "SpeakStone_VoicedLinesLocale",
    "SpeakStoneAudioLibraryUI", "SpeakStoneSettingsFrame", "SpeakStoneTutorialFrame",

    -- Other add-ons (all optional, always checked before use): Dialogue UI, Kaliel's Tracker, LibStub, Spoken.
    "DUIBookFrame", "KT_CampaignQuestObjectiveTracker", "KT_QuestMapFrame_ShowQuestDetails",
    "KT_QuestObjectiveTracker", "KT_QuestsFrame", "LibStub", "Spoken",

    -- WoW API and Blizzard UI. A new one used in the code goes here; a name not listed is flagged, which is how a
    -- typo in a global gets caught.
    table = { fields = { "wipe", "unpack" } },
    "AcceptQuest", "BackdropTemplateMixin", "CANCEL", "C_AddOns", "C_GamePad", "C_GossipInfo", "C_Item", "C_Map",
    "C_EncodingUtil", "Enum", "C_NamePlate", "C_QuestLog", "C_TalkingHead", "C_Texture", "C_Timer", "CinematicFrame", "ColorPickerFrame",
    "CreateColor", "CreateFont", "CreateFrame", "EventUtil", "GameFontHighlight", "GameFontHighlightLarge",
    "GameTooltip", "GameTooltip_Hide", "GetBindingKey", "GetBuildInfo", "GetCVar", "GetGreetingText",
    "GetInstanceInfo", "GetPlayerFacing", "GetItemInfo", "GetLocale", "GetProgressText", "GetQuestID", "GetQuestLogQuestText",
    "GetQuestText", "GetRealZoneText", "GetRewardText", "GetSubZoneText", "GetTime", "GetTitleText", "GetZoneText", "GossipFrame",
    "HideUIPanel", "InCinematic", "InCombatLockdown", "IsAddOnLoaded", "IsControlKeyDown", "IsInInstance",
    "IsMouseButtonDown", "IsShiftKeyDown", "ItemTextFrame", "ItemTextGetCreator", "ItemTextGetItem",
    "ItemTextGetPage", "ItemTextGetText", "MenuUtil", "Minimap", "MovieFrame", "NO", "OKAY", "PlaySoundFile",
    "QuestFrame", "QuestFrameDetailPanel", "QuestFrameProgressPanel", "QuestFrameRewardPanel",
    "QuestGetAutoAccept", "QuestMapFrame", "QuestMapFrame_ShowQuestDetails", "QuestUtils_GetQuestName",
    "SecretUtil", "SelectGossipOption", "SetCVar", "SetPortraitTexture", "Settings", "SettingsPanel",
    "ReloadUI", "StaticPopup_Hide", "StaticPopup_Show", "StopSound", "UIParent", "UNKNOWN", "UNKNOWNOBJECT",
    "UnitAffectingCombat", "UnitCanAttack", "UnitChromieTimeID", "UnitClass", "UnitCreatureType", "UnitExists", "UnitFactionGroup",
    "UnitGUID", "UnitIsDead", "UnitIsPlayer", "UnitIsUnit", "UnitLevel", "UnitName", "UnitOnTaxi", "UnitRace", "UnitSex",
    "C_AddOnProfiler", "GetActiveQuestID", "GetAvailableQuestInfo", "GetFramerate", "GetNumActiveQuests", "GetNumAvailableQuests", "GetPhysicalScreenSize",
    "WorldFrame", "YES", "debugprofilestop", "debugstack", "geterrorhandler", "hooksecurefunc", "issecretvalue", "strlower",
    "date", "strsplit", "strtrim", "time", "tinsert", "wipe",
}
