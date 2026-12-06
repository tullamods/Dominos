--------------------------------------------------------------------------------
-- Input - the keyboard frame (Keyboard in shell.xml), and the mouse on every
-- drag frame. each control becomes one shell intent, and the tooltip names
-- them, so a control and its line sit together here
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

local InputMixin = {}

-- the modified click held while dragging to drop without snapping (alt,
-- unless it's been rebound)
InputMixin.SKIP_SNAP_CLICK = 'DOMINOS_IGNORE_STICKY_FRAMES'

--------------------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------------------

-- at the raised drag frame's level, so it gets keys as early as that would. a
-- Frame, not a Button, so it doesn't take the mouse. keyboard's on while it's
-- shown, so escape works with no bar focused
function InputMixin:OnLoad()
    self:SetFrameStrata(Addon.Style.STRATA)
    self:SetFrameLevel(Addon.Style.RAISED_LEVEL)
    self:SetPropagateKeyboardInput(true)
end

function InputMixin:Init(shell)
    self.shell = shell

    -- made once, and shared by every drag frame
    self.dragFrameScripts = {}

    for script, method in pairs(DRAG_FRAME_SCRIPT_METHODS) do
        self.dragFrameScripts[script] = function(dragFrame, ...)
            self[method](self, dragFrame, ...)
        end
    end

    self.updateDragFrameTooltip = function(dragFrame)
        self:UpdateTooltip(dragFrame)
    end
end

-- once per drag frame, as the pool makes it
function InputMixin:BindDragFrame(dragFrame)
    dragFrame:RegisterForClicks('AnyUp')

    for script, handler in pairs(self.dragFrameScripts) do
        dragFrame:SetScript(script, handler)
    end

    -- GameTooltip calls this on its owner
    dragFrame.UpdateTooltip = self.updateDragFrameTooltip
end

--------------------------------------------------------------------------------
-- Keyboard
--------------------------------------------------------------------------------

-- the keys the shell doesn't use pass through
function InputMixin:OnKeyDown(key)
    self:SetPropagateKeyboardInput(not self.shell:KeyDown(key))
end

-- key ups always pass through, or the game could miss one for a key it saw
-- go down (say, walking before hovering a bar) and keep moving
function InputMixin:OnKeyUp(key)
    self:SetPropagateKeyboardInput(true)
    self.shell:KeyUp(key)
end

function InputMixin:IsSkipSnapHeld()
    return IsModifiedClick(self.SKIP_SNAP_CLICK)
end

--------------------------------------------------------------------------------
-- Mouse
--------------------------------------------------------------------------------

-- left button with any modifier but the skip snap one
function InputMixin:IsMenuClick()
    return IsModifierKeyDown() and not self:IsSkipSnapHeld()
end

function InputMixin:OnDragFrameClick(dragFrame, button)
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

function InputMixin:OnDragFrameEnter(dragFrame)
    self.shell:SetHovered(dragFrame.bar)
    self:ShowTooltip(dragFrame)
end

function InputMixin:OnDragFrameLeave(dragFrame)
    if GameTooltip:GetOwner() == dragFrame then
        GameTooltip:Hide()
    end

    self.shell:ClearHovered(dragFrame.bar)
end

function InputMixin:OnDragFrameMouseDown(dragFrame, button)
    if button == 'LeftButton' and not self:IsMenuClick() then
        self.shell:StartDrag(dragFrame.bar)
    end
end

-- only the button that starts a drag ends it
function InputMixin:OnDragFrameMouseUp(_, button)
    if button == 'LeftButton' then
        self.shell:StopDrag()
    end
end

-- shift cycles through the bars under the cursor, so a covered one can be
-- reached. not any modifier: alt skips snapping
function InputMixin:OnDragFrameMouseWheel(dragFrame, delta)
    if IsShiftKeyDown() then
        self.shell:CycleBarsUnderCursor(delta)
    else
        self.shell:StepBarOpacity(dragFrame.bar, delta)
    end
end

--------------------------------------------------------------------------------
-- Tooltip - the bar, then the controls above
--------------------------------------------------------------------------------

function InputMixin:ShowTooltip(dragFrame)
    GameTooltip:SetOwner(dragFrame, 'ANCHOR_LEFT')
    self:UpdateTooltip(dragFrame)
end

function InputMixin:UpdateTooltip(dragFrame)
    local tooltip = GameTooltip
    local bar = dragFrame.bar

    GameTooltip_SetTitle(tooltip, ('%s %s(%s)%s'):format(bar:GetDisplayName(), NORMAL_FONT_COLOR_CODE, bar.id, FONT_COLOR_CODE_CLOSE))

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
        GameTooltip_AddInstructionLine(tooltip, L.SkipSnapTip:format(_G[skipModifier .. '_KEY'] or skipModifier))
    end

    tooltip:Show()
end

--------------------------------------------------------------------------------
-- Exports
--------------------------------------------------------------------------------

Addon.InputMixin = InputMixin

-- for shell.xml: only newer clients' xml can name a mixin on the addon table
DominosConfigModeInputMixin = InputMixin
