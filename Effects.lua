local _, addon = ...

-- How things come and go (owner, 2026-12-29: "The look and feel of how dialogues open is also important. Having
-- animation on opening and closing is good"): the speech bar and the subtitles (speechOpenFx, speechCloseFx, at
-- speechAnimSpeed), and SpeakStone's own windows (menuOpenFx, menuMotion).
--
-- An effect moves a frame as it is drawn, with the client's animations, and never its saved place or size. The frame's
-- owner fades it alongside. Each has a far end: where it comes from, and where it goes.
--   x, y       how far off, in the frame's own units; side = towards the nearer side of the screen
--   sx, sy     its size there, 1 being its own
--   origin     what stays put while it grows
--   over       how much it overshoots before it settles: units for a move, a share for a size
--   open, close  seconds each way
--   solid      how soon it is fully there: 3 = a third of the way in (a scroll is seen unrolling, not fading)
--   words      the words wait until it is open: letters do not grow evenly with what they are written on

local LAND = 0.12      -- the settling after an overshoot, in seconds

local FX = {
    glide  = { open = 0.24, close = 0.24, y = -14, opens = "Glide up", closes = "Sink away",
               opensTip = "Rises a little as it fades in.", closesTip = "Sinks a little as it fades out." },
    fade   = { open = 0.22, close = 0.22, opens = "Fade in", closes = "Fade out",
               opensTip = "Appears where it stands.", closesTip = "Fades where it stands." },
    drop   = { open = 0.34, close = 0.28, y = 90, over = 7, solid = 1.6, opens = "Drop in", closes = "Lift away",
               opensTip = "Falls from above and lands with a small bounce.", closesTip = "Pulled up and out of sight." },
    slide  = { open = 0.36, close = 0.3, side = 260, over = 9, solid = 1.6, opens = "Slide in", closes = "Slide out",
               opensTip = "Comes in from the nearer side of the screen.", closesTip = "Goes off to the nearer side of the screen." },
    grow   = { open = 0.26, close = 0.2, sx = 0.55, sy = 0.55, over = 0.05, solid = 1.6, words = true, opens = "Pop up", closes = "Shrink away",
               opensTip = "Grows from small to full size.", closesTip = "Shrinks to nothing." },
    land   = { open = 0.28, close = 0.24, sx = 1.45, sy = 1.45, words = true, opens = "Land", closes = "Rush past",
               opensTip = "Comes down onto the screen from in front of it.", closesTip = "Grows past you as it goes." },
    unroll = { open = 0.5, close = 0.38, sx = 0.05, sy = 1, solid = 4, words = true, opens = "Unroll", closes = "Roll up",
               opensTip = "Opens from the middle to both sides, then the words appear.", closesTip = "Closes from both sides to the middle." },
    unfold = { open = 0.42, close = 0.32, sx = 1, sy = 0.05, origin = "TOP", solid = 4, words = true, opens = "Unfold", closes = "Fold away",
               opensTip = "Opens downwards from its top edge, then the words appear.", closesTip = "Folds up to its top edge." },
}
local ORDER = { "glide", "fade", "drop", "slide", "grow", "land", "unroll", "unfold" }

-- What suits each look of the speech bar: { opening, closing }. The plain bars fly out of the quest window, as they
-- always have (SpeechFrame.lua Fly), or glide up when there was none.
local SUITS = {
    scroll = { "unroll", "unroll" }, letter = { "unfold", "unfold" }, banner = { "unfold", "unfold" },
    ribbon = { "unroll", "unroll" }, bubble = { "grow", "grow" }, card = { "drop", "drop" },
    keystone = { "land", "fade" }, window = { "slide", "slide" }, metal = { "land", "fade" },
    wood = { "drop", "drop" }, faction = { "unfold", "unfold" }, grove = { "grow", "fade" },
    earthen = { "land", "fade" }, isles = { "slide", "slide" }, midnight = { "fade", "fade" },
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

-- The animations of one effect, one way, made once for each frame.
local function Parts(frame, key, way)
    frame.ssEffects = frame.ssEffects or {}
    local id = key .. way
    local p = frame.ssEffects[id]
    if p then return p end
    local fx = FX[key]
    p = { group = frame:CreateAnimationGroup() }
    local function Add(kind, order, smooth)
        local a = p.group:CreateAnimation(kind)
        a:SetOrder(order)
        if a.SetSmoothing then a:SetSmoothing(smooth) end
        if kind == "Scale" and a.SetOrigin then a:SetOrigin(fx.origin or "CENTER", 0, 0) end
        return a
    end
    p.moves = (fx.x or fx.y or fx.side) and true or false
    p.sizes = fx.sx and true or false
    if way == "open" then
        -- To the far end at once, unseen; then home, past it, and back.
        if p.moves then p.moveOut, p.move = Add("Translation", 1, "NONE"), Add("Translation", 2, "OUT") end
        if p.sizes then p.sizeOut, p.size = Add("Scale", 1, "NONE"), Add("Scale", 2, "OUT") end
        if fx.over then
            if p.moves then p.moveBack = Add("Translation", 3, "IN_OUT") end
            if p.sizes then p.sizeBack = Add("Scale", 3, "IN_OUT") end
        end
    else
        if p.moves then p.move = Add("Translation", 1, "IN") end
        if p.sizes then p.size = Add("Scale", 1, "IN") end
    end
    frame.ssEffects[id] = p
    return p
end

local function Size(a, x, y, time)
    if a.SetScaleFrom then
        a:SetScaleFrom(1, 1)
        a:SetScaleTo(x, y)
    else
        a:SetScale(x, y)
    end
    a:SetDuration(time)
end

local function Move(a, x, y, time)
    a:SetOffset(x, y)
    a:SetDuration(time)
end

function addon.StopEffect(frame)
    if frame.ssPlaying then
        frame.ssPlaying:Stop()
        frame.ssPlaying = nil
    end
end

-- Plays it at `speed` (2 = twice as fast). Returns the seconds its owner should take to fade the frame, and the effect.
function addon.PlayEffect(frame, key, way, speed)
    local fx = FX[key] or FX.fade
    local time = (way == "open" and fx.open or fx.close) / (speed or 1)
    addon.StopEffect(frame)
    local x, y = fx.x or 0, fx.y or 0
    if fx.side then
        local at, mid = frame:GetCenter(), UIParent:GetWidth() / 2
        x = (at and at * frame:GetEffectiveScale() / UIParent:GetEffectiveScale() > mid + 1) and fx.side or -fx.side
    end
    local p = Parts(frame, FX[key] and key or "fade", way)
    if not (p.moves or p.sizes) then return time, fx end
    if way == "open" then
        local over, land = fx.over or 0, LAND / (speed or 1)
        if p.moves then
            local far = math.sqrt(x * x + y * y)
            local px, py = x / far * over, y / far * over
            Move(p.moveOut, x, y, 0.001)
            Move(p.move, -x - px, -y - py, time)
            if p.moveBack then Move(p.moveBack, px, py, land) end
        end
        if p.sizes then
            local grown = p.moves and 1 or 1 + over
            Size(p.sizeOut, fx.sx, fx.sy, 0.001)
            Size(p.size, grown / fx.sx, grown / fx.sy, time)
            if p.sizeBack then Size(p.sizeBack, 1 / grown, 1 / grown, land) end
        end
    else
        -- A little longer than the fade, so it is gone before the client puts it back in its place.
        if p.moves then Move(p.move, x, y, time * 1.08) end
        if p.sizes then Size(p.size, fx.sx, fx.sy, time * 1.08) end
    end
    p.group:Play()
    frame.ssPlaying = p.group
    return time, fx
end

-- How much of a frame shows at `level` (0 gone, 1 there) of an effect.
function addon.EffectAlpha(fx, level)
    local t = math.min(1, level * (fx and fx.solid or 1))
    return t * t * (3 - 2 * t)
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

-- step(k), k from 0 to 1 eased out, over `time` seconds; the same owner's slot again takes the place of the one running.
-- At once, step(1), with movement off.
function addon.Ease(owner, slot, time, step, done)
    local mine = running[owner]
    if not mine then
        mine = {}
        running[owner] = mine
    end
    mine[slot] = nil
    if not addon.MotionOn() then
        step(1)
        if done then done() end
        return
    end
    mine[slot] = { at = 0, time = time, step = step, done = done }
    step(0)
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
            task.step(1 - (1 - t) ^ 3)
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
        addon.Ease(window, "come", time, function(k) window:SetAlpha(addon.EffectAlpha(fx, k)) end)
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
        addon.Ease(self, "come", time, function(k) self:SetAlpha(addon.EffectAlpha(fx, 1 - k)) end,
            function() hide(self) end)
    end
    function window:Show()
        if leaving then Stop() end
        show(self)
    end
end
