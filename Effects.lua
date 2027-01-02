local _, addon = ...

-- How things come and go (owner, 2026-12-29: "The look and feel of how dialogues open is also important. Having
-- animation on opening and closing is good"): the speech bar and the subtitles (speechOpenFx, speechCloseFx, at
-- speechAnimSpeed), and SpeakStone's own windows (menuOpenFx, menuMotion).
--
-- An effect never touches a frame's saved place or size, and the frame's owner fades it alongside (EffectStep). Each has a
-- far end, where it comes from and where it goes, and is one of two kinds:
--   x, y       a move: how far off, in the frame's own units; side = towards the nearer side of the screen
--   even       a size: how big its page is there, 1 being its own, borders and all
--   wide, tall   or how much of the page's width (from the middle) or height (from the top) is open there
--   over       how much it overshoots before it settles: units for a move, true for a size
--   open, close  seconds each way
--   solid      how soon it is fully there: 3 = a third of the way in (a scroll is seen unrolling, not fading)
--
-- A move carries the whole frame, words and all, by the client's own animation. A size changes only the page behind the
-- words (frame.ssPage, a frame of its own), for real, with the words out of sight until it is open. The client's Scale
-- animation cannot do it: it sizes every piece about that piece's own middle, so the words, the rods and the picture
-- stood where the paper had gone, and the clock came up in giant letters (owner's screenshots, 2026-12-29).

local LAND = 0.12      -- the settling after an overshoot, in seconds
local WORDS = 0.7      -- the words come once a page is this far open, and have gone when it is this far from closed

local FX = {
    glide  = { open = 0.24, close = 0.24, y = -14, opens = "Glide up", closes = "Sink away",
               opensTip = "Rises a little as it fades in.", closesTip = "Sinks a little as it fades out." },
    fade   = { open = 0.22, close = 0.22, opens = "Fade in", closes = "Fade out",
               opensTip = "Appears where it stands.", closesTip = "Fades where it stands." },
    drop   = { open = 0.34, close = 0.28, y = 90, over = 7, solid = 1.6, opens = "Drop in", closes = "Lift away",
               opensTip = "Falls from above and lands with a small bounce.", closesTip = "Pulled up and out of sight." },
    slide  = { open = 0.36, close = 0.3, side = 260, over = 9, solid = 1.6, opens = "Slide in", closes = "Slide out",
               opensTip = "Comes in from the nearer side of the screen.", closesTip = "Goes off to the nearer side of the screen." },
    grow   = { open = 0.36, close = 0.28, even = 0.55, over = true, solid = 1.6, opens = "Pop up", closes = "Shrink away",
               opensTip = "Grows from small to full size, then the words appear.", closesTip = "The words fade and it shrinks to nothing." },
    land   = { open = 0.38, close = 0.3, even = 1.45, opens = "Land", closes = "Rush past",
               opensTip = "Comes down onto the screen from in front of it, then the words appear.", closesTip = "Grows past you as it goes." },
    unroll = { open = 0.6, close = 0.5, wide = 0.05, solid = 4, opens = "Unroll", closes = "Roll up",
               opensTip = "Opens from the middle to both sides, then the words appear.",
               closesTip = "The words fade and it closes from both sides to the middle." },
    unfold = { open = 0.6, close = 0.5, tall = 0.05, solid = 4, opens = "Unfold", closes = "Fold away",
               opensTip = "Opens downwards from its top edge, then the words appear.",
               closesTip = "The words fade and it folds up to its top edge." },
}
for _, fx in pairs(FX) do fx.sizes = (fx.even or fx.wide or fx.tall) ~= nil end
local ORDER = { "glide", "fade", "drop", "slide", "grow", "land", "unroll", "unfold" }

-- What suits each look of the speech bar: { opening, closing }. The plain bars fly out of the quest window, as they
-- always have (SpeechFrame.lua Fly), or glide up when there was none.
local SUITS = {
    scroll = { "unfold", "unfold" }, letter = { "unfold", "unfold" }, banner = { "unfold", "unfold" },
    ribbon = { "unroll", "unroll" }, bubble = { "grow", "grow" }, card = { "drop", "drop" },
    keystone = { "land", "grow" }, window = { "slide", "slide" }, metal = { "land", "fade" },
    wood = { "drop", "drop" }, faction = { "unfold", "unfold" }, grove = { "grow", "fade" },
    earthen = { "land", "fade" }, isles = { "slide", "slide" }, midnight = { "fade", "fade" },
    teletext = { "fade", "fade" }, basic = { "fade", "fade" },
}

local function DB()
    return SpeakStone_MainDB or {}
end

-- --------------------------------------------------------------------------
-- What can be picked
-- --------------------------------------------------------------------------

-- way: "open" or "close". bar: the speech bar's own two choices too, as opposed to a window's.
function addon.EffectChoices(way, bar)
    local list = {}
    local opens = way == "open"
    if bar then
        list[1] = { key = "look", label = "What suits the look",
            tip = opens and "Each look has its own: the Scroll unrolls, the Hero card drops in. The plain bars fly out of the quest window."
                or "Each look has its own: the Scroll rolls up, the Hero card lifts away. The plain bars fade." }
        if opens then
            list[2] = { key = "fly", label = "Fly from the quest window",
                tip = "From the window that just closed to the bar's own place. Glides up when there was none." }
        end
    end
    for _, key in ipairs(ORDER) do
        local fx = FX[key]
        list[#list + 1] = { key = key, label = opens and fx.opens or fx.closes, tip = opens and fx.opensTip or fx.closesTip }
    end
    list[#list + 1] = { key = "random", label = "Surprise me", tip = "A different one each time." }
    return list
end

-- The effect the player's choice comes to, for the look worn: a key of FX, or "fly".
function addon.BarEffect(way, look)
    local opens = way == "open"
    local pick = DB()[opens and "speechOpenFx" or "speechCloseFx"]
    if pick == "random" then return ORDER[math.random(#ORDER)] end
    if FX[pick] or opens and pick == "fly" then return pick end
    local suits = SUITS[look]
    if suits then return suits[opens and 1 or 2] end
    return opens and "fly" or "fade"
end

-- --------------------------------------------------------------------------
-- Playing one
-- --------------------------------------------------------------------------

-- The moves of one effect, one way, made once for each frame.
local function Parts(frame, key, way)
    frame.ssEffects = frame.ssEffects or {}
    local id = key .. way
    local p = frame.ssEffects[id]
    if p then return p end
    p = { group = frame:CreateAnimationGroup() }
    local function Add(order, smooth)
        local a = p.group:CreateAnimation("Translation")
        a:SetOrder(order)
        if a.SetSmoothing then a:SetSmoothing(smooth) end
        return a
    end
    if way == "open" then
        -- To the far end at once, unseen; then home, past it, and back.
        p.out, p.move = Add(1, "NONE"), Add(2, "OUT")
        if FX[key].over then p.back = Add(3, "IN_OUT") end
    else
        p.move = Add(1, "IN")
    end
    frame.ssEffects[id] = p
    return p
end

local function Move(a, x, y, time)
    a:SetOffset(x, y)
    a:SetDuration(time)
end

-- The page as it lies at rest: all of its frame, and seen through as much as that is.
local function Unsize(frame)
    local page = frame.ssSized
    if not page then return end
    frame.ssSized = nil
    page:SetScale(1)
    page:ClearAllPoints()
    page:SetAllPoints(frame)
    page:SetIgnoreParentAlpha(false)
    page:SetAlpha(1)
end

-- The page k of the way open. page.least = the narrowest it can be drawn, where its ends would meet.
local function Size(frame, page, fx, k)
    local w, h = frame:GetWidth(), frame:GetHeight()
    page:ClearAllPoints()
    if fx.even then
        page:SetScale(fx.even + (1 - fx.even) * k)
        page:SetSize(w, h)
        page:SetPoint("CENTER", frame, "CENTER")
    elseif fx.wide then
        local from = math.min(w, math.max(w * fx.wide, page.least or 0))
        page:SetPoint("TOP", frame, "TOP")
        page:SetPoint("BOTTOM", frame, "BOTTOM")
        page:SetWidth(from + (w - from) * k)
    else
        page:SetPoint("TOPLEFT", frame, "TOPLEFT")
        page:SetPoint("TOPRIGHT", frame, "TOPRIGHT")
        page:SetHeight(h * (fx.tall + (1 - fx.tall) * k))
    end
end

-- Back in its place and whole, whatever was playing.
function addon.StopEffect(frame)
    if frame.ssPlaying then
        frame.ssPlaying:Stop()
        frame.ssPlaying = nil
    end
    Unsize(frame)
end

-- Starts it at `speed` (2 = twice as fast). Returns the seconds its owner should take from one end of EffectStep to the
-- other, and the effect.
function addon.PlayEffect(frame, key, way, speed)
    key = FX[key] and key or "fade"
    local fx = FX[key]
    local time = (way == "open" and fx.open or fx.close) / (speed or 1)
    addon.StopEffect(frame)
    if not (fx.x or fx.y or fx.side) then return time, fx end
    local x, y = fx.x or 0, fx.y or 0
    if fx.side then
        local at, mid = frame:GetCenter(), UIParent:GetWidth() / 2
        x = (at and at * frame:GetEffectiveScale() / UIParent:GetEffectiveScale() > mid + 1) and fx.side or -fx.side
    end
    local p = Parts(frame, key, way)
    if way == "open" then
        local far = math.sqrt(x * x + y * y)
        local px, py = x / far * (fx.over or 0), y / far * (fx.over or 0)
        Move(p.out, x, y, 0.001)
        Move(p.move, -x - px, -y - py, time)
        if p.back then Move(p.back, px, py, LAND / (speed or 1)) end
    else
        -- A little longer than the fade, so it is gone before the client puts it back in its place.
        Move(p.move, x, y, time * 1.08)
    end
    p.group:Play()
    frame.ssPlaying = p.group
    return time, fx
end

local function Smooth(t)
    t = math.max(0, math.min(1, t))
    return t * t * (3 - 2 * t)
end

-- How much of a frame shows at `level` (0 gone, 1 there) of an effect.
function addon.EffectAlpha(fx, level)
    return Smooth(level * (fx and fx.solid or 1))
end

-- The frame as it is at `level` of an effect, times `base`. Returns how much of its words shows.
function addon.EffectStep(frame, fx, level, base)
    base = base or 1
    local page = fx and fx.sizes and level < 1 and frame.ssPage
    if not page then
        Unsize(frame)
        local alpha = addon.EffectAlpha(fx, level) * base
        frame:SetAlpha(alpha)
        return alpha
    end
    if frame.ssSized ~= page then
        Unsize(frame)
        frame.ssSized = page
        page:SetIgnoreParentAlpha(true)      -- seen while the words are not
    end
    -- Quick at first, slow at the end, and the other way round as it goes; `over` runs a tenth past and settles.
    local left = level - 1
    Size(frame, page, fx, fx.over and 1 + 2.7 * left ^ 3 + 1.7 * left ^ 2 or 1 + left ^ 3)
    page:SetAlpha(addon.EffectAlpha(fx, level) * base)
    local words = Smooth((level - WORDS) / (1 - WORDS)) * base
    frame:SetAlpha(words)
    return words
end

addon.Effects, addon.EffectOrder, addon.EffectSuits = FX, ORDER, SUITS

-- --------------------------------------------------------------------------
-- Small movements in SpeakStone's own windows (owner, 2026-12-29: "make it look smooth and eye pleasing"): a page's
-- rows, the mark beside the page picked, a button warming under the mouse. All off with menuMotion.
-- --------------------------------------------------------------------------

function addon.MotionOn()
    return DB().menuMotion ~= false
end

local running = {}          -- [owner] = { [slot] = task }
local ticker = CreateFrame("Frame")
ticker:Hide()

-- step(k, t), k from 0 to 1 eased out and t from 0 to 1 evenly, over `time` seconds; the same owner's slot again takes the
-- place of the one running. At once, step(1, 1), with movement off.
function addon.Ease(owner, slot, time, step, done)
    local mine = running[owner]
    if not mine then
        mine = {}
        running[owner] = mine
    end
    mine[slot] = nil
    if not addon.MotionOn() then
        step(1, 1)
        if done then done() end
        return
    end
    mine[slot] = { at = 0, time = time, step = step, done = done }
    step(0, 0)
    ticker:Show()
end

function addon.StopEase(owner, slot)
    if running[owner] then running[owner][slot] = nil end
end

ticker:SetScript("OnUpdate", function(self, elapsed)
    local due = {}
    for owner, mine in pairs(running) do
        if next(mine) == nil then
            running[owner] = nil
        else
            for slot, task in pairs(mine) do due[#due + 1] = { mine, slot, task } end
        end
    end
    if #due == 0 then self:Hide() return end
    -- A step may start or stop others, so the list is read first.
    for _, d in ipairs(due) do
        local mine, slot, task = d[1], d[2], d[3]
        if mine[slot] == task then
            task.at = task.at + elapsed
            local t = math.min(1, task.at / task.time)
            if t >= 1 then mine[slot] = nil end
            task.step(1 - (1 - t) ^ 3, t)
            if t >= 1 and task.done then task.done() end
        end
    end
end)

-- --------------------------------------------------------------------------
-- A window coming and going
-- --------------------------------------------------------------------------

-- Gives `window` its opening (menuOpenFx) and a closing that is the same backwards, whatever closes it: its X, Escape
-- or a command. Hiding it a second time while it goes hides it at once.
function addon.WindowEffects(window)
    local hide, show = window.Hide, window.Show
    local leaving = false
    local function Stop()
        leaving = false
        addon.StopEase(window, "come")
        addon.StopEffect(window)
        window:SetAlpha(1)
    end
    local function Key()
        local key = DB().menuOpenFx
        if key == "random" then return ORDER[math.random(#ORDER)] end
        return FX[key] and key or "glide"
    end
    function window.PlayOpening()
        Stop()
        if not addon.MotionOn() then return end
        local time, fx = addon.PlayEffect(window, Key(), "open", 1)
        addon.Ease(window, "come", time, function(k, t) addon.EffectStep(window, fx, fx.sizes and t or k) end)
    end
    window:HookScript("OnShow", window.PlayOpening)
    window:HookScript("OnHide", Stop)
    function window:Hide()
        if leaving or not self:IsVisible() or not addon.MotionOn() then
            hide(self)
            return
        end
        leaving = true
        local time, fx = addon.PlayEffect(self, Key(), "close", 1.4)
        addon.Ease(self, "come", time, function(k, t) addon.EffectStep(self, fx, 1 - (fx.sizes and t or k)) end,
            function() hide(self) end)
    end
    function window:Show()
        if leaving then Stop() end
        show(self)
    end
end
