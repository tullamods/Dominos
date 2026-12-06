--------------------------------------------------------------------------------
-- Nudge - Moving a bar with the keyboard
--------------------------------------------------------------------------------

local _, Addon = ...

local NUDGE_PIXELS = 1
local NUDGE_BIG_PIXELS = 10

local NUDGE_REPEAT_DELAY_SECONDS = 0.35
local NUDGE_REPEAT_INTERVAL_SECONDS = 0.05

local NUDGE_WINDOW_SECONDS = 1

local NudgeMixin = {}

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
-- Holding
--------------------------------------------------------------------------------

-- a key already held is repeating on our timer. if the client repeats key
-- downs too, they don't double up
function NudgeMixin:Hold(key, dx, dy)
    if key ~= self.repeatKey then
        self:Step(dx, dy)
        self:StartRepeat(key, dx, dy)
    end
end

function NudgeMixin:Release(key)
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
