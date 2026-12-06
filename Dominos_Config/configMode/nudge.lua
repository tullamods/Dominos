--------------------------------------------------------------------------------
-- Nudge - moving the focused bar with keys, a step at a time. it holds the
-- keys a moment after the last step, since nudging moves the bar out from
-- under the cursor
--------------------------------------------------------------------------------

local _, Addon = ...

local NUDGE_PIXELS = 1
local NUDGE_BIG_PIXELS = 10

local NUDGE_REPEAT_DELAY_SECONDS = 0.35
local NUDGE_REPEAT_INTERVAL_SECONDS = 0.05

local NUDGE_WINDOW_SECONDS = 1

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

local NudgeMixin = {}

-- the direction a key nudges in, or nothing for other keys
function NudgeMixin:GetKeyDirection(key)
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

--------------------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------------------

-- shell: ShowFeedback and OnGestureEnded
function NudgeMixin:Init(bar, shell)
    self.bar = bar
    self.shell = shell
    self.endTime = 0
    self.repeatKey = nil
    self.repeatDX = 0
    self.repeatDY = 0
    self.repeatTimer = nil
    self.repeatTicker = nil

    -- made once, so holding keys doesn't allocate closures
    self.onRepeatDelay = function()
        self.repeatTicker = C_Timer.NewTicker(NUDGE_REPEAT_INTERVAL_SECONDS, self.onRepeat)
    end

    self.onRepeat = function()
        self:Step(self.repeatDX, self.repeatDY)
    end
end

-- from the shell's clock
function NudgeMixin:Update(now)
    if now >= self.endTime then
        self:Finish()
    end
end

-- however it ends. no key up comes once the keys go away, so the repeat stops
-- here too
function NudgeMixin:Finish()
    self:StopRepeat()
    self.shell:OnGestureEnded(self)
end

--------------------------------------------------------------------------------
-- Keys
--------------------------------------------------------------------------------

-- whether the key is one this handles. a key already held is repeating on our
-- timer. if the client repeats key downs too, they don't double up
function NudgeMixin:KeyDown(key)
    local dx, dy = self:GetKeyDirection(key)
    if not dx then
        return false
    end

    if key ~= self.repeatKey then
        self:Step(dx, dy)
        self:StartRepeat(key, dx, dy)
    end

    return true
end

function NudgeMixin:KeyUp(key)
    if key == self.repeatKey then
        self:StopRepeat()
    end
end

-- one step. shift is read each time, so it can change mid hold
function NudgeMixin:Step(dx, dy)
    local bar = self.bar
    local pixels = NUDGE_PIXELS

    if IsShiftKeyDown() then
        pixels = NUDGE_BIG_PIXELS
    end

    local undocked = bar:MoveByPixels(dx * pixels, dy * pixels)

    self.endTime = GetTime() + NUDGE_WINDOW_SECONDS
    self.shell:ShowFeedback(bar, Addon:GetBarPositionText(bar, undocked))
end

function NudgeMixin:StartRepeat(key, dx, dy)
    self:StopRepeat()

    self.repeatKey = key
    self.repeatDX = dx
    self.repeatDY = dy
    self.repeatTimer = C_Timer.NewTimer(NUDGE_REPEAT_DELAY_SECONDS, self.onRepeatDelay)
end

function NudgeMixin:StopRepeat()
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

--------------------------------------------------------------------------------
-- Exports
--------------------------------------------------------------------------------

Addon.NudgeMixin = NudgeMixin
