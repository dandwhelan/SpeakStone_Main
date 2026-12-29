local addonName, addon = ...

-- Quest text that follows the voice inside Dialogue UI's own window (opt-in:
-- syncDialogueText). Dialogue UI lays a quest's text out in full the moment
-- the window opens and gives voiceover addons nothing to follow, so this works
-- it out as the subtitles do (Subtitles.lua): nothing reports a clip's
-- position, but we know when it started and how long it is, and the words'
-- start times are estimated from their length and punctuation.
--
-- With "type the words out" (subtitleTypeOut) each paragraph the voice reads
-- shows only the words reached so far, and the ones after it nothing (letter
-- by letter within the word being read, typeOutLetters); with
-- "highlight" (subtitleHighlight) the word being read and the one before it
-- are gold. The original text goes back when the line ends, the clip stops,
-- another quest takes the window, or the window closes: Dialogue UI reads that
-- text back for its own text-to-speech.
--
-- Nothing in Dialogue UI is changed. This reaches it from outside, through
-- names that are its internals rather than an API: DUIQuestFrame is the
-- window, each paragraph of text is a FontString in its fontStringPool, and
-- the Handle* methods build a page (hooked with hooksecurefunc, because it
-- rebuilds on an item reward resolving, a settings change or a repeated
-- QUEST_DETAIL). If any of it is missing nothing happens.
--
-- No flash: SpeakStone starts a clip a moment after the window opens (the
-- autoplay delay), and Dialogue UI draws the page at once. So the playback
-- code tells us a line is coming (QuestTextSyncExpect) and the words are blank
-- from the first frame until the voice reaches them.

local LEAD = 0.12              -- seconds the typing runs ahead of the voice
local UPDATE_INTERVAL = 0.03   -- letter by letter needs a finer step than whole words
local MIN_MATCH = 0.6          -- below this share of the spoken words matched, the window shows something else
local EXPECT_EXTRA = 2.5       -- seconds past the autoplay delay a coming line is waited for

local sync   -- { sd, paras, words, times, ticker, expecting, expectUntil }

local function DB()
    return SpeakStone_MainDB or {}
end

local function Norm(text)
    text = tostring(text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    return (text:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", ""))
end

local function Enabled()
    return DB().syncDialogueText == true
end

-- Paragraphs dimmed while another was read (fadeOtherParagraphs) back to full.
-- Unconditional on the text, unlike Restore: Dialogue UI reuses its
-- FontStrings, and one left faint would carry into the next page.
local function Undim(paras)
    for _, para in ipairs(paras or {}) do
        if para.dimmed then
            para.fs:SetAlpha(1)
            para.dimmed = nil
        end
    end
end

-- Put every paragraph back as Dialogue UI wrote it. A paragraph whose text is
-- no longer what we last set belongs to a page built since: left alone.
local function Restore(s)
    Undim(s.paras)
    for _, para in ipairs(s.paras or {}) do
        if para.fs:GetText() == para.shown then
            para.fs:SetText(para.orig)
        end
        para.shown = para.orig
    end
end

-- The page was built again or added to: put back what is still ours, then bind afresh. A gossip reply is added UNDER
-- the page already read (Dialogue UI's gossip history), in FontStrings that stay up, so letting go of them without
-- their text left "The earthen are a syn" on screen for good (owner, 2026-12-25).
local function LetGo(s)
    if s.paras then
        Restore(s)
        s.paras = nil
    end
    s.lastIndex = nil
end

-- Greetings: the pages already read stay above the new one, and "Back" shows the same words a second time. Only the
-- lowest copy is being read. `found` is top to bottom; working up from the bottom, each paragraph has to come before
-- the one under it in the spoken text, and one that cannot is history.
local function DropHistory(found, spoken)
    local kept, limit = {}, #spoken + 1
    for i = #found, 1, -1 do
        local para = found[i]
        local t = Norm(para.orig)
        local pos, from = nil, 1
        while true do
            local at = spoken:find(t, from, true)
            if not at or at >= limit then
                break
            end
            pos, from = at, at + 1
        end
        if pos then
            para.pos, limit = pos, pos
            table.insert(kept, 1, para)
        end
    end
    return kept
end

local function EndSync()
    local s = sync
    if not s then
        return
    end
    sync = nil
    if s.ticker then
        s.ticker:Cancel()
    end
    Restore(s)
end

-- The paragraphs of the spoken text Dialogue UI is showing, top to bottom,
-- with the words each holds. Nil when the window is not there or shows
-- something else.
local function Bind(sd)
    local ui = _G.DUIQuestFrame
    if not (ui and ui.IsShown and ui:IsShown() and ui.fontStringPool and ui.fontStringPool.EnumerateActive) then
        return nil
    end
    local spoken = Norm(sd.text)
    if spoken == "" then
        return nil
    end
    -- A clip whose narrator reads the stage directions (addon.ClipNarrated): their paragraphs are read too.
    local narrated = addon.ClipNarrated and addon.ClipNarrated(sd.soundFile, sd.text)
    local found, missed = {}, {}
    local placed = true   -- every paragraph has a position on screen
    local wholeInner = spoken:match("^<(.*)>$")
    local wholePassage = wholeInner and not wholeInner:find("[<>]")
    for _, fs in ui.fontStringPool:EnumerateActive() do
        local orig = fs:GetText()
        local t = Norm(orig)
        if t ~= "" and fs:IsShown() and not spoken:find(t, 1, true) then
            missed[#missed + 1] = t   -- /ssdebug only
        end
        if t ~= "" and fs:IsShown() and spoken:find(t, 1, true) then
            local bracketed = t:match("^<.*>$")
            local direction = bracketed and not narrated   -- on screen but not read
            local linked = orig:find("|H", 1, true)       -- never split a link
            local words = {}
            if not direction and not linked then
                if bracketed and not wholePassage then
                    -- A narrated stage direction on its own paragraph keeps its < > (owner 2026-12-05: they vanished
                    -- in Dialogue UI): SubtitleWords takes them off text wholly in brackets, which is right only
                    -- for whole-passage item text. The " x" stops that, as in WordsBefore below.
                    words = addon.SubtitleWords(orig .. " x", narrated)
                    words[#words] = nil
                else
                    words = addon.SubtitleWords(orig, narrated)
                end
            end
            local top = fs:GetTop()
            placed = placed and top ~= nil
            found[#found + 1] = {
                fs = fs, orig = orig, shown = orig, top = top or 0, chars = #t, words = words,
            }
            -- Dark text means light paper (the parchment theme).
            local r, g, b = fs:GetTextColor()
            if type(r) == "number" and type(g) == "number" and type(b) == "number" then
                found[#found].light = (r + g + b) < 1.5
            end
        end
    end
    table.sort(found, function(a, b) return a.top > b.top end)
    if sd.textType == "gossip" and placed then
        found = DropHistory(found, spoken)
    end
    local matched = 0
    for _, para in ipairs(found) do
        matched = matched + para.chars
    end
    if #found == 0 or matched < MIN_MATCH * #spoken then
        return nil
    end
    -- Time against the WHOLE spoken text, not just the paragraphs found on
    -- screen (2026-11-16, owner saw the highlight drift in Forever 5.0.11).
    -- A paragraph Dialogue UI changed (quotes, spacing, the player's name)
    -- fails the substring test above; when the timeline was built from the
    -- found paragraphs only, the clip's whole length was spread over fewer
    -- words, so the highlight ran ahead and stalled, and the sentence count
    -- no longer fitted the pack's SentenceTimings. Now that paragraph keeps
    -- its share of the time and simply gets no highlight.
    local words = addon.SubtitleWords(sd.text, narrated)
    if #words == 0 then
        return nil
    end
    -- Each found paragraph's place in that timeline: the words before it in
    -- the spoken text. The " x" stops a prefix that is only a stage
    -- direction from reading as whole-passage item text (SubtitleWords keeps
    -- those words); it is taken back off the count.
    -- Whole-passage item text ("<The idol appears...>") keeps every word, so
    -- its prefixes are counted with nothing stripped.
    local inner = spoken:match("^<(.*)>$")
    local whole = inner and not inner:find("[<>]")
    local function WordsBefore(pos)
        if whole then
            return #addon.SubtitleWords(spoken:sub(1, pos - 1), true)
        end
        return #addon.SubtitleWords(spoken:sub(1, pos - 1) .. " x", narrated) - 1
    end
    local cursor = 1
    for _, para in ipairs(found) do
        local t = Norm(para.orig)
        local pos = para.pos or spoken:find(t, cursor, true) or spoken:find(t, 1, true)
        para.a = WordsBefore(pos) + 1
        para.b = para.a + #para.words - 1
        cursor = pos + #t
        -- Should never happen; if the counts disagree, no highlight rather than the wrong words.
        if #para.words > 0 and WordsBefore(pos + #t) ~= para.b then
            para.words, para.b = {}, para.a - 1
        end
    end
    return found, words, missed
end

local function Draw(s, index, share)
    local db = DB()
    -- A chat reply that waited its turn (queueGossipReplies) has been on screen whole: lit as it is read, not blanked.
    local typeOut = db.subtitleTypeOut ~= false and not s.sd.waitedTurn
    local highlight = db.subtitleHighlight ~= false
    local fade = db.fadeOtherParagraphs ~= false
    local partial = typeOut and share and math.floor(share * 32) or -1
    if s.lastIndex == index and s.lastPartial == partial
        and s.lastTypeOut == typeOut and s.lastHighlight == highlight and s.lastFade == fade then
        return
    end
    s.lastIndex = index
    s.lastPartial = partial
    s.lastTypeOut = typeOut
    s.lastHighlight = highlight
    s.lastFade = fade
    local span = highlight and addon.SubtitleSpan(s.starts, index, s.words, typeOut) or nil
    for _, para in ipairs(s.paras) do
        if #para.words > 0 then
            local code = addon.HighlightCode(para.light)
            local want
            if typeOut and index < para.a then
                want = " "                                   -- not reached yet
            elseif not highlight and (not typeOut or index >= para.b) then
                want = para.orig                             -- nothing to mark: the text as it was
            elseif index > para.b and (not span or span[1] > para.b) and (index - 1 > para.b) then
                want = para.orig                             -- already finished and no highlighted word in this paragraph
            else
                local parts = {}
                for k, word in ipairs(para.words) do
                    local global = para.a + k - 1
                    if typeOut and global > index then
                        break
                    end
                    if typeOut and share and global == index then
                        word = addon.SubtitlePartialWord(word, share)
                    end
                    local lit
                    if span then
                        lit = global >= span[1] and global <= span[2]
                    else
                        lit = global == index or global == index - 1
                    end
                    if highlight and index > 0 and lit then
                        word = code .. word .. "|r"
                    end
                    parts[#parts + 1] = word
                end
                want = #parts > 0 and table.concat(parts, " ") or " "
            end
            if para.shown ~= want then
                para.fs:SetText(want)
                para.shown = want
            end
            -- The paragraphs not being read, fainter (fadeOtherParagraphs).
            local dim = fade and index > 0 and (index < para.a or index > para.b)
            if dim and not para.dimmed then
                para.fs:SetAlpha(0.4)
                para.dimmed = true
            elseif not dim and para.dimmed then
                para.fs:SetAlpha(1)
                para.dimmed = nil
            end
        end
    end
end

-- Long text: bring the paragraph being read into view (forward only, so a
-- player who scrolls back up is not dragged down again).
local function Follow(s, index)
    local ui = _G.DUIQuestFrame
    local range = ui and ui.ScrollFrame and ui.ScrollFrame.range or 0
    if range <= 0 or not ui.ScrollTo or not ui.ContentFrame or not ui.scrollViewHeight then
        return
    end
    for _, para in ipairs(s.paras) do
        if #para.words > 0 and index >= para.a and not para.scrolled then
            para.scrolled = true
            local top, bottom = ui.ContentFrame:GetTop(), para.fs:GetBottom()
            if top and bottom then
                local target = math.min(range, (top - bottom) - ui.scrollViewHeight)
                -- Never back up either: Dialogue UI puts a gossip reply at the top of the window with the old page
                -- scrolled away above it, and going to where the reply's end just fits brought the old page back
                -- (owner, 2026-12-25).
                local at = tonumber(ui.ScrollFrame.scrollTarget) or 0
                if target > math.max(s.scrolledTo or 0, at) then
                    s.scrolledTo = target
                    pcall(ui.ScrollTo, ui, target)
                end
            end
        end
    end
end

local function Tick()
    local s = sync
    if not s then
        return
    end
    local ui = _G.DUIQuestFrame
    if not (ui and ui:IsShown()) then
        return EndSync()
    end
    local sd = s.sd
    if not s.paras then
        s.paras, s.words, s.missed = Bind(sd)
        if not s.paras then
            if not s.expecting or GetTime() > s.expectUntil then
                EndSync()
            end
            return
        end
        s.times = nil
        s.lastIndex = nil
    end
    -- A page rebuilt under us is no longer ours.
    for _, para in ipairs(s.paras) do
        if #para.words > 0 and para.fs:GetText() ~= para.shown then
            LetGo(s)
            return
        end
    end
    local index, share = 0, nil
    if s.expecting then
        -- The line is coming: nothing read yet. Give up if it never starts.
        if GetTime() > s.expectUntil then
            return EndSync()
        end
    else
        local duration = tonumber(sd.duration)
        if not (duration and duration > 0 and sd.startedAt) then
            return EndSync()
        end
        if not s.times then
            s.times, s.starts = addon.SubtitleTiming(s.words, duration, sd.soundFile)
            -- /ssdebug: why a read-along drifts (2026-11-16, owner: "still drifts" in Dialogue UI). Pack marks that
            -- do not fit the window's sentence count mean the rough estimate is in use.
            if addon.DebugPrint then
                local matched, lit = 0, 0
                for _, para in ipairs(s.paras) do
                    matched = matched + 1
                    if #para.words > 0 then lit = lit + 1 end
                end
                local ok, marks = pcall(addon.SentenceTimesFor or function() end,
                    tostring(sd.soundFile):match("[^/\\]+$") or "")
                addon.DebugPrint(string.format("Read-along %s: %.1fs, %d words, %d sentences, pack marks %s -> %s; "
                    .. "%d of %d paragraphs matched (%d lit)", tostring(sd.soundFile):match("[^/\\]+$") or "?",
                    duration, #s.words, #addon.SubtitleSentences(s.words),
                    (ok and type(marks) == "table") and tostring(#marks) or "none",
                    s.starts and "anchored" or "ESTIMATE", matched, matched + #(s.missed or {}), lit))
                for _, t in ipairs(s.missed or {}) do
                    addon.DebugPrint("  not matched: " .. t:sub(1, 80))
                end
            end
        end
        local elapsed = math.max(0, GetTime() - sd.startedAt)
        index = elapsed >= duration and #s.words or addon.SubtitleWordAt(s.times, elapsed + LEAD)
        if elapsed < duration and addon.SubtitleLetterShare then
            share = addon.SubtitleLetterShare(s.times, index, elapsed + LEAD, duration, s.words[index])
        end
    end
    Draw(s, index, share)
    if index > 0 then
        Follow(s, index)
    end
    if not s.expecting and index >= #s.words and GetTime() - sd.startedAt >= tonumber(sd.duration) then
        EndSync()
    end
end

-- Quest passages, and NPC greetings (gossip pages are drawn in the same window).
local SYNCED = { description = true, progress = true, completion = true, gossip = true }

local function StartSync(sd, expecting)
    EndSync()
    if not Enabled() or not sd or not sd.questID or not sd.text or not SYNCED[sd.textType] then
        return
    end
    if not _G.DUIQuestFrame then
        return
    end
    local wait = (tonumber(DB().autoPlayDelay) or 1.0) + EXPECT_EXTRA
    sync = { sd = sd, expecting = expecting, expectUntil = GetTime() + math.min(10, wait) }
    sync.ticker = C_Timer.NewTicker(UPDATE_INTERVAL, Tick)
    Tick()
end

-- The playback code has a quest line it is about to read: blank its words now.
function addon.QuestTextSyncExpect(sd)
    if sd and sd.duration and sd.duration > 0 then
        -- Spoken Quests reads this page itself and marks its words: they must be there to find (SpokenBridge.lua).
        if addon.SpokenBridge and addon.SpokenBridge.SpokenWillRead and addon.SpokenBridge.SpokenWillRead(sd) then
            return EndSync()
        end
        StartSync(sd, true)
    end
end

function addon.QuestTextSyncNotify(event, sd)
    if event == "start" then
        StartSync(sd, false)
    elseif event == "wait" then
        -- Held (combat): the text shows whole until the voice is ready.
        EndSync()
    elseif sync and sync.sd == sd and (event == "stop" or event == "finish") then
        EndSync()
    end
end
addon.QuestTextSyncEnd = EndSync

-- A page Dialogue UI has just built or rebuilt: bind it before it is drawn.
function addon.QuestTextSyncHook()
    local ui = _G.DUIQuestFrame
    if not ui or addon.dialogueSyncHooked or type(hooksecurefunc) ~= "function" then
        return
    end
    for _, name in ipairs({ "HandleQuestDetail", "HandleQuestProgress", "HandleQuestComplete",
                            "HandleQuestGreeting", "HandleGossip" }) do
        if type(ui[name]) == "function" then
            addon.dialogueSyncHooked = true
            hooksecurefunc(ui, name, function()
                if sync then
                    LetGo(sync)
                    Tick()
                end
            end)
        end
    end
end

-- --------------------------------------------------------------------------
-- Talking heads (opt-in: talkingHeadHighlight)
-- --------------------------------------------------------------------------
-- Blizzard's talking head plays its own voice line and shows the words in
-- TalkingHeadFrame.TextFrame.Text. The line's length is known
-- (C_TalkingHead.GetCurrentLineInfo), so the word being read is lit the way the
-- subtitles do it. The words are not typed out (the head shows them whole), and
-- the original text goes back when the line ends.

local head   -- { fs, orig, shown, words, times, startedAt, duration, ticker }

local function EndHead()
    local h = head
    if not h then
        return
    end
    head = nil
    if h.ticker then
        h.ticker:Cancel()
    end
    local curText = h.fs:GetText()
    if not (addon.IsSecret and addon.IsSecret(curText)) and curText == h.shown then
        h.fs:SetText(h.orig)
    end
end

-- The head's voice is not being heard: SpeakStone is narrating with "silence Blizzard's voice lines" on (muteGossip
-- holds the Dialog channel at zero and narration does not yield). Lighting its words then follows a voice nobody
-- hears while the player listens to their own quest (owner's screenshot, 2026-11-23: Torundo the Grizzled's line lit
-- over a quest being read).
local function HeadVoiceMuted()
    return DB().muteGossip and addon.IsPlaying and addon.IsPlaying() and true or false
end

local function HeadTick()
    local h = head
    if not h then
        return
    end
    local frame = _G.TalkingHeadFrame
    local elapsed = GetTime() - h.startedAt
    local curText = h.fs:GetText()
    if not (frame and frame:IsShown()) or elapsed > h.duration + 0.5
        or (addon.IsSecret and addon.IsSecret(curText)) or curText ~= h.shown
        or HeadVoiceMuted() then
        return EndHead()
    end
    local index = addon.SubtitleWordAt(h.times, elapsed + LEAD)
    if index == h.lastIndex then
        return
    end
    h.lastIndex = index
    local want = addon.SubtitleRender(h.words, index, false, true, addon.HighlightCode(false))
    if want ~= h.shown then
        h.fs:SetText(want)
        h.shown = want
    end
end

local function StartHead()
    EndHead()
    if DB().talkingHeadHighlight ~= true or HeadVoiceMuted() then
        return
    end
    local frame = _G.TalkingHeadFrame
    local fs = frame and frame.TextFrame and frame.TextFrame.Text
    if not fs or not C_TalkingHead or not C_TalkingHead.GetCurrentLineInfo then
        return
    end
    local ok, _, _, _, duration = pcall(C_TalkingHead.GetCurrentLineInfo)
    if not ok or type(duration) ~= "number" or duration <= 0 then
        return
    end
    local orig = fs:GetText()
    if type(orig) ~= "string" or (addon.IsSecret and addon.IsSecret(orig)) or orig == "" then
        return
    end
    local words = {}
    for word in orig:gmatch("%S+") do
        words[#words + 1] = word
    end
    if #words == 0 or orig:find("|", 1, true) then
        return
    end
    head = { fs = fs, orig = orig, shown = orig, words = words, duration = duration,
        times = addon.SubtitleTiming(words, duration), startedAt = GetTime() - 0.1 }
    head.ticker = C_Timer.NewTicker(UPDATE_INTERVAL, HeadTick)
    HeadTick()
end

-- A talking head with several lines sends TALKINGHEAD_REQUESTED for the first one only: the frame moves on to the
-- next line by itself. So once a head has started, a light watcher looks for a new line's words appearing in the
-- frame and starts the highlight again for it; it stops when the head closes.
local watcher, lastText, watchRequestedAt

local function StopWatching()
    if watcher then
        watcher:Cancel()
        watcher = nil
    end
    lastText = nil
    watchRequestedAt = nil
end

local function WatchHead()
    if head then
        lastText = head.orig
        return
    end
    local frame = _G.TalkingHeadFrame
    if not (frame and frame:IsShown()) then
        if watchRequestedAt and (GetTime() - watchRequestedAt) > 2 then
            StopWatching()
        end
        return
    end
    local fs = frame.TextFrame and frame.TextFrame.Text
    if not fs then
        return
    end
    local text = fs:GetText()
    if not (addon.IsSecret and addon.IsSecret(text)) and type(text) == "string" and text ~= "" and text ~= lastText then
        StartHead()
        if head then
            lastText = head.orig
        end
    end
end

-- --------------------------------------------------------------------------
-- A talking head's 3D model while the game's UI is faded out
-- --------------------------------------------------------------------------
-- Owner, 2026-12-23 (the Lorewalking instance, Dialogue UI open): Li Li's bare head talking at the foot of the
-- screen with no frame, name or words round it. Dialogue UI hides the game's UI by setting UIParent's alpha to 0
-- (SetGameUIShownMethods in its Camera.lua), not by hiding it, so a talking head that arrives meanwhile is shown as
-- usual and is invisible. But a 3D model draws at its own alpha whatever its parents' (the engine fact behind
-- ApplyAlpha in SpeechFrame.lua), and Blizzard fades TalkingHeadFrame.MainFrame.Model on the model itself, so the
-- head alone stayed on screen for as long as the talking head ran.
-- While the frame round the model is faded out the model is hidden; it is shown again when the UI comes back or
-- the head closes. Hide / Show only: the model's alpha belongs to Blizzard's fade animations. Nothing is written
-- onto Blizzard's frame (the model we hid is remembered here), and nothing runs unless a talking head is up.
local HEAD_FADED = 0.1             -- under this effective alpha the frame round the model counts as invisible
local HEAD_MODEL_INTERVAL = 0.1
local HEAD_MODEL_GRACE = 2         -- seconds a requested head gets to come up before the watch gives up
local hiddenHeadModel, headModelTicker, headModelRequestedAt

local function RestoreHeadModel()
    local model = hiddenHeadModel
    hiddenHeadModel = nil
    if model then
        pcall(model.Show, model)
    end
end

local function StopHeadModelWatch()
    if headModelTicker then
        headModelTicker:Cancel()
        headModelTicker = nil
    end
    headModelRequestedAt = nil
    RestoreHeadModel()
end

local function CheckHeadModel()
    local frame = _G.TalkingHeadFrame
    local main = frame and frame.MainFrame
    local model = main and main.Model
    if not (model and model.Hide and model.Show and main.GetEffectiveAlpha)
        or (model.IsForbidden and model:IsForbidden()) then
        return StopHeadModelWatch()
    end
    if not frame:IsShown() then
        -- Closed, or not up yet (Blizzard shows it on the same event, in no promised order).
        RestoreHeadModel()
        if not headModelRequestedAt or GetTime() - headModelRequestedAt > HEAD_MODEL_GRACE then
            StopHeadModelWatch()
        end
        return
    end
    local ok, alpha = pcall(main.GetEffectiveAlpha, main)
    if not ok or type(alpha) ~= "number" or (addon.IsSecret and addon.IsSecret(alpha)) then
        -- Cannot tell: leave the head as Blizzard has it.
        return RestoreHeadModel()
    end
    if alpha < HEAD_FADED then
        if not hiddenHeadModel and model:IsShown()
            and not (InCombatLockdown() and model.IsProtected and model:IsProtected()) then
            hiddenHeadModel = model
            model:Hide()
            if addon.DebugPrint then
                addon.DebugPrint("SpeakStone: the game's UI is faded out -- hiding the talking head's 3D model")
            end
        end
    elseif hiddenHeadModel then
        RestoreHeadModel()
    end
end
addon.TalkingHeadModelCheck = CheckHeadModel

local headEvents = CreateFrame("Frame")
for _, event in ipairs({ "TALKINGHEAD_REQUESTED", "TALKINGHEAD_CLOSE" }) do
    pcall(headEvents.RegisterEvent, headEvents, event)
end
headEvents:SetScript("OnEvent", function(_, event)
    if event ~= "TALKINGHEAD_CLOSE" then
        -- Whatever the highlight setting. It stops itself once the head has closed (the close fades for a second
        -- or two after TALKINGHEAD_CLOSE, so that event is too early).
        headModelRequestedAt = GetTime()
        if not headModelTicker then
            headModelTicker = C_Timer.NewTicker(HEAD_MODEL_INTERVAL, CheckHeadModel)
        end
    end
    if event == "TALKINGHEAD_CLOSE" then
        EndHead()
        StopWatching()
    else
        -- A fresh request is a fresh line: forget the last one so it is picked up even if the words repeat.
        lastText = nil
        watchRequestedAt = GetTime()
        if not watcher and DB().talkingHeadHighlight == true then
            watcher = C_Timer.NewTicker(0.2, WatchHead)
        end
        -- After the frame has put the line's words up.
        C_Timer.After(0.1, StartHead)
    end
end)
