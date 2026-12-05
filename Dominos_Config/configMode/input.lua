--------------------------------------------------------------------------------
-- Input - the nudge keys: which keys nudge the hovered bar, and repeating held
-- ones. one set, on ConfigModeUI, so there's no doubt which bar they move
--------------------------------------------------------------------------------

local _, Addon = ...

-- a nudge moves this many screen pixels, or more with shift
local NUDGE_PIXELS = 1
local NUDGE_BIG_PIXELS = 10

-- a held key nudges again after a pause, then steadily
local NUDGE_REPEAT_DELAY_SECONDS = 0.35
local NUDGE_REPEAT_INTERVAL_SECONDS = 0.05

-- arrow keys always nudge, as in Edit Mode
local FIXED_DIRECTIONS = {
    UP = { 0, 1 },
    DOWN = { 0, -1 },
    LEFT = { -1, 0 },
    RIGHT = { 1, 0 }
}

-- and so do the movement bindings (often WASD), since they're handier
local BOUND_DIRECTIONS = {
    { 'MOVEFORWARD', 0, 1 },
    { 'MOVEBACKWARD', 0, -1 },
    { 'STRAFELEFT', -1, 0 },
    { 'TURNLEFT', -1, 0 },
    { 'STRAFERIGHT', 1, 0 },
    { 'TURNRIGHT', 1, 0 }
}

local function isKeyBoundTo(key, ...)
    for i = 1, select('#', ...) do
        if key == select(i, ...) then
            return true
        end
    end

    return false
end

-- the direction a key nudges in, or nothing for other keys
local function getNudgeDirection(key)
    local fixed = FIXED_DIRECTIONS[key]
    if fixed then
        return fixed[1], fixed[2]
    end

    for _, binding in ipairs(BOUND_DIRECTIONS) do
        if isKeyBoundTo(key, GetBindingKey(binding[1])) then
            return binding[2], binding[3]
        end
    end
end

local NudgeKeys = {}

NudgeKeys.__index = NudgeKeys

-- onNudge(dx, dy): a step, in screen pixels
function Addon:CreateNudgeKeys(onNudge)
    local keys = setmetatable({
        onNudge = onNudge,
        repeatKey = nil,
        repeatDX = 0,
        repeatDY = 0,
        repeatTimer = nil,
        repeatTicker = nil
    }, NudgeKeys)

    -- made once, so holding keys doesn't allocate closures
    keys.onRepeatDelay = function()
        keys.repeatTicker = C_Timer.NewTicker(NUDGE_REPEAT_INTERVAL_SECONDS, keys.onRepeat)
    end

    keys.onRepeat = function()
        keys:Step(keys.repeatDX, keys.repeatDY)
    end

    return keys
end

-- one step. shift is read each time, so it can change mid hold
function NudgeKeys:Step(dx, dy)
    local pixels = NUDGE_PIXELS

    if IsShiftKeyDown() then
        pixels = NUDGE_BIG_PIXELS
    end

    self.onNudge(dx * pixels, dy * pixels)
end

-- whether the key is one this handles. a key already held is repeating on our
-- timer. if the client repeats key downs too, they don't double up
function NudgeKeys:KeyDown(key)
    local dx, dy = getNudgeDirection(key)
    if not dx then
        return false
    end

    if key ~= self.repeatKey then
        self:Step(dx, dy)
        self:StartRepeat(key, dx, dy)
    end

    return true
end

function NudgeKeys:KeyUp(key)
    if key == self.repeatKey then
        self:Stop()
    end
end

function NudgeKeys:StartRepeat(key, dx, dy)
    self:Stop()

    self.repeatKey = key
    self.repeatDX = dx
    self.repeatDY = dy
    self.repeatTimer = C_Timer.NewTimer(NUDGE_REPEAT_DELAY_SECONDS, self.onRepeatDelay)
end

-- ends any repeat. also for when the keyboard goes away, since no key up
-- arrives after that
function NudgeKeys:Stop()
    if self.repeatTimer then
        self.repeatTimer:Cancel()
        self.repeatTimer = nil
    end

    if self.repeatTicker then
        self.repeatTicker:Cancel()
        self.repeatTicker = nil
    end

    self.repeatKey = nil
end
