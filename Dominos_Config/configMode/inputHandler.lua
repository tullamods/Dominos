--------------------------------------------------------------------------------
-- Input Handler - Turns keys and the mouse into shell intents
--------------------------------------------------------------------------------

local _, Addon = ...
local ParentAddon = Addon:GetParent()
local L = Addon:GetLocale()

-- drag frame script -> the method that handles it
local DRAG_FRAME_SCRIPT_METHODS = {
    OnClick = 'OnDragFrameClick',
    OnEnter = 'OnDragFrameEnter',
    OnLeave = 'OnDragFrameLeave',
    OnMouseDown = 'OnDragFrameMouseDown',
    OnMouseUp = 'OnDragFrameMouseUp',
    OnMouseWheel = 'OnDragFrameMouseWheel'
}

-- arrow keys always nudge, as in Edit Mode
local FIXED_NUDGE_DIRECTIONS = {
    UP = { 0, 1 },
    DOWN = { 0, -1 },
    LEFT = { -1, 0 },
    RIGHT = { 1, 0 }
}

-- and so do the movement bindings (often WASD), since they're handier
local BOUND_NUDGE_DIRECTIONS = {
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
    local fixed = FIXED_NUDGE_DIRECTIONS[key]
    if fixed then
        return fixed[1], fixed[2]
    end

    for _, binding in ipairs(BOUND_NUDGE_DIRECTIONS) do
        if isKeyBoundTo(key, GetBindingKey(binding[1])) then
            return binding[2], binding[3]
        end
    end
end

local InputHandlerMixin = {}

-- the modified click held while dragging to drop without snapping (alt,
-- unless it's been rebound)
InputHandlerMixin.SKIP_SNAP_CLICK = 'DOMINOS_IGNORE_STICKY_FRAMES'

--------------------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------------------

-- at the raised drag frame's level, so it gets keys as early as that would. a
-- Frame, not a Button, so it doesn't take the mouse. keyboard's on while it's
-- shown, so escape works with no bar focused
function InputHandlerMixin:OnLoad()
    self:SetFrameStrata(Addon.Style.STRATA)
    self:SetFrameLevel(Addon.Style.RAISED_LEVEL)
    self:SetPropagateKeyboardInput(true)
end

function InputHandlerMixin:Init(shell)
    self.shell = shell

    -- made once, and shared by every drag frame
    self.dragFrameScripts = {}

    for script, method in pairs(DRAG_FRAME_SCRIPT_METHODS) do
        self.dragFrameScripts[script] = function(dragFrame, ...)
            self[method](self, dragFrame, ...)
        end
    end

    -- GameTooltip calls this on its owner every so often, which keeps the
    -- tooltip current as opacity or shown changes, and as the cursor moves
    -- over or off bars underneath
    self.updateDragFrameTooltip = function(dragFrame)
        self:UpdateTooltip(dragFrame)
    end
end

-- once per drag frame, as the pool makes it
function InputHandlerMixin:BindDragFrame(dragFrame)
    dragFrame:RegisterForClicks('AnyUp')

    for script, handler in pairs(self.dragFrameScripts) do
        dragFrame:SetScript(script, handler)
    end

    dragFrame.UpdateTooltip = self.updateDragFrameTooltip
end

--------------------------------------------------------------------------------
-- Keyboard
--------------------------------------------------------------------------------

-- the keys the shell doesn't use pass through
function InputHandlerMixin:OnKeyDown(key)
    local used = false
    local dx, dy = getNudgeDirection(key)

    if dx then
        used = self.shell:HoldNudge(key, dx, dy)
    elseif key == 'ESCAPE' then
        self.shell:CloseTopLayer()
        used = true
    end

    self:SetPropagateKeyboardInput(not used)
end

-- key ups always pass through, or the game could miss one for a key it saw
-- go down (say, walking before hovering a bar) and keep moving. a key that
-- isn't held for a nudge is ignored there
function InputHandlerMixin:OnKeyUp(key)
    self:SetPropagateKeyboardInput(true)
    self.shell:ReleaseNudge(key)
end

function InputHandlerMixin:IsSkipSnapHeld()
    return IsModifiedClick(self.SKIP_SNAP_CLICK)
end

--------------------------------------------------------------------------------
-- Mouse
--------------------------------------------------------------------------------

-- left button with any modifier but the skip snap one
function InputHandlerMixin:IsMenuClick()
    return IsModifierKeyDown() and not self:IsSkipSnapHeld()
end

function InputHandlerMixin:OnDragFrameClick(dragFrame, button)
    local shell = self.shell
    local bar = dragFrame.bar

    if button == 'RightButton' then
        if IsModifierKeyDown() then
            shell:ToggleBarShown(bar)
        else
            shell:OpenBarMenu(bar)
        end
    elseif button == 'LeftButton' then
        if self:IsMenuClick() then
            shell:OpenBarMenu(bar)
        end
    elseif button == 'MiddleButton' then
        shell:ToggleBarShown(bar)
    end
end

-- cycling raises the next bar's drag frame under the cursor, so this follows
-- it too
function InputHandlerMixin:OnDragFrameEnter(dragFrame)
    self.shell:SetHovered(dragFrame.bar)
    self:UpdateTooltipShown(dragFrame, true)
end

function InputHandlerMixin:OnDragFrameLeave(dragFrame)
    self:UpdateTooltipShown(dragFrame, false)
    self.shell:ClearHovered(dragFrame.bar)
end

function InputHandlerMixin:OnDragFrameMouseDown(dragFrame, button)
    if button == 'LeftButton' and not self:IsMenuClick() then
        self.shell:StartDrag(dragFrame.bar)
        self:UpdateTooltipShown(dragFrame, true)
    end
end

-- only the button that starts a drag ends it. the drop can snap the bar out
-- from under the cursor
function InputHandlerMixin:OnDragFrameMouseUp(dragFrame, button)
    if button == 'LeftButton' and self.shell:IsDragging() then
        self.shell:StopDrag()
        self:UpdateTooltipShown(dragFrame, dragFrame:IsMouseOver())
    end
end

-- shift cycles through the bars under the cursor, so a covered one can be
-- reached. not any modifier: alt skips snapping
function InputHandlerMixin:OnDragFrameMouseWheel(dragFrame, delta)
    if IsShiftKeyDown() then
        self.shell:CycleBarsUnderCursor(delta)
    else
        self.shell:StepBarOpacity(dragFrame.bar, delta)
    end
end

--------------------------------------------------------------------------------
-- Tooltip - the bar, then a line per control above ("Right click to
-- configure"), the main control only. worded like Dominos' other strings, and
-- no <> around each: there are too many lines. the alternatives are in the
-- dialog's title tooltip
--------------------------------------------------------------------------------

-- hidden mid drag: its lines are about everything but the drag, and the snap
-- guides show where the bar lands
function InputHandlerMixin:UpdateTooltipShown(dragFrame, hovered)
    if hovered and not self.shell:IsDragging() then
        GameTooltip:SetOwner(dragFrame, 'ANCHOR_LEFT')
        self:UpdateTooltip(dragFrame)
    elseif GameTooltip:IsOwned(dragFrame) then
        GameTooltip:Hide()
    end
end

function InputHandlerMixin:UpdateTooltip(dragFrame)
    local tooltip = GameTooltip
    local bar = dragFrame.bar
    local id = NORMAL_FONT_COLOR:WrapTextInColorCode(('(%s)'):format(bar.id))

    GameTooltip_SetTitle(tooltip, ('%s %s'):format(bar:GetDisplayName(), id))

    local description = bar:GetDescription()
    if description then
        GameTooltip_AddNormalLine(tooltip, description)
    end

    GameTooltip_AddBlankLinesToTooltip(tooltip, 1)

    GameTooltip_AddInstructionLine(tooltip, L.ShowConfig)

    if bar:FrameIsShown() then
        GameTooltip_AddInstructionLine(tooltip, L.HideBar)
    else
        GameTooltip_AddInstructionLine(tooltip, L.ShowBar)
    end

    GameTooltip_AddInstructionLine(tooltip, L.SetAlpha:format(Round(bar:GetFrameAlpha() * 100)))

    GameTooltip_AddInstructionLine(tooltip, L.KeyboardMovementTip)

    if self.shell:CountBarsUnderCursor() > 1 then
        GameTooltip_AddInstructionLine(tooltip, L.CycleBarsTip)
    end

    -- NONE when it's unbound
    local skipModifier = GetModifiedClick(self.SKIP_SNAP_CLICK)

    if ParentAddon:Sticky() and skipModifier ~= 'NONE' then
        GameTooltip_AddInstructionLine(tooltip, L.SkipSnapTip:format(_G[skipModifier .. '_KEY_TEXT'] or skipModifier))
    end

    tooltip:Show()
end

--------------------------------------------------------------------------------
-- Exports
--------------------------------------------------------------------------------

Addon.InputHandlerMixin = InputHandlerMixin

-- for shell.xml: only newer clients' xml can name a mixin on the addon table
DominosConfigModeInputHandlerMixin = InputHandlerMixin
