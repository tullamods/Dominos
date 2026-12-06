--------------------------------------------------------------------------------
-- Dialog - Config mode's own window, with its settings
--------------------------------------------------------------------------------

local _, Addon = ...
local ParentAddon = Addon:GetParent()
local L = Addon:GetLocale()

-- the slider steps through every allowed spacing
local GRID_SPACING_MINIMUM = ParentAddon.ALIGNMENT_GRID_MIN_SPACING
local GRID_SPACING_MAXIMUM = ParentAddon.ALIGNMENT_GRID_MAX_SPACING
local GRID_SPACING_STEP = ParentAddon.ALIGNMENT_GRID_SPACING_STEP

-- the label's gap from the check box, as in shell.xml
local CHECK_LABEL_GAP = 4

-- the grid check enables the spacing slider through these
local SETTING_CALLBACKS = {
    'ALIGNMENT_GRID_ENABLED',
    'ALIGNMENT_GRID_SPACING_CHANGED'
}

local function showTooltip(owner, title, text)
    GameTooltip:SetOwner(owner, 'ANCHOR_RIGHT')
    GameTooltip_SetTitle(GameTooltip, title)
    GameTooltip_AddNormalLine(GameTooltip, text)
    GameTooltip:Show()
end

local function hideTooltip(owner)
    if GameTooltip:IsOwned(owner) then
        GameTooltip:Hide()
    end
end

local DialogMixin = {}

function DialogMixin:OnLoad()
    -- the close button leaves config mode, as escape does (see the shell)
    self.onCloseCallback = function()
        ParentAddon:SetLock(true)
    end

    self:LoadHeader()

    self:LoadCheck(self.GridRow.GridCheck, L.ShowAlignmentGrid, nil, function(enable)
        ParentAddon:SetAlignmentGridEnabled(enable)
    end)

    self:LoadGridSpacing()

    self:LoadCheck(self.StickyCheck, L.StickyBars, L.StickyBarsTooltip, function(enable)
        ParentAddon:SetSticky(enable)
    end)

    self:LoadCheck(self.LinkedOpacityCheck, L.LinkedOpacity, L.LinkedOpacityTooltip, function(enable)
        ParentAddon:SetLinkedOpacity(enable)
    end)
end

-- the bars' own tooltips name their controls, so this only points there and
-- lists what they leave out
function DialogMixin:LoadHeader()
    local header = self.Header

    header:Setup(L.ConfigMode)

    -- it takes the mouse for its tooltip, so the dialog behind it can't see a
    -- drag. it moves the dialog itself, then, as the dialog does
    header:EnableMouse(true)
    header:RegisterForDrag('LeftButton')

    header:SetScript('OnDragStart', function()
        self:StartMoving()
    end)

    header:SetScript('OnDragStop', function()
        self:StopMovingOrSizing()
    end)

    header:SetScript('OnEnter', function()
        showTooltip(header, L.ConfigMode, L.ConfigModeHelp)
    end)

    header:SetScript('OnLeave', hideTooltip)
end

-- set gets whether it's now checked. tooltipText is optional
function DialogMixin:LoadCheck(check, text, tooltipText, set)
    local label = check.Label

    label:SetText(text)

    -- let clicks on the label reach the check box
    check:SetHitRectInsets(0, -(label:GetStringWidth() + CHECK_LABEL_GAP), 0, 0)

    check:SetScript('OnClick', function()
        set(check:GetChecked() and true)
    end)

    if tooltipText then
        check:SetScript('OnEnter', function()
            showTooltip(check, text, tooltipText)
        end)

        check:SetScript('OnLeave', hideTooltip)
    end
end

function DialogMixin:LoadGridSpacing()
    local spacing = self.GridRow.GridSpacing
    local rightLabel = MinimalSliderWithSteppersMixin.Label.Right

    spacing:Init(
        ParentAddon:GetAlignmentGridSpacing(),
        GRID_SPACING_MINIMUM,
        GRID_SPACING_MAXIMUM,
        (GRID_SPACING_MAXIMUM - GRID_SPACING_MINIMUM) / GRID_SPACING_STEP,
        { [rightLabel] = CreateMinimalSliderFormatter(rightLabel) }
    )

    spacing:EnableMouseWheel(true)

    spacing:SetScript('OnMouseWheel', function(_, delta)
        local slider = spacing.Slider

        if slider:IsEnabled() then
            slider:SetValue(slider:GetValue() + delta * slider:GetValueStep())
        end
    end)

    -- only a change is saved, so setting it from Refresh doesn't loop
    spacing:RegisterCallback(MinimalSliderWithSteppersMixin.Event.OnValueChanged, function(_, value)
        ParentAddon:SetAlignmentGridSpacing(value)
    end, spacing)

    local function showSpacingTooltip()
        showTooltip(spacing, L.AlignmentGridSpacing, L.AlignmentGridSpacingTooltip)
    end

    local function hideSpacingTooltip()
        hideTooltip(spacing)
    end

    -- the slider's own buttons and thumb are children, so hook each
    for _, region in ipairs({ spacing, spacing.Slider, spacing.Back, spacing.Forward }) do
        region:HookScript('OnEnter', showSpacingTooltip)
        region:HookScript('OnLeave', hideSpacingTooltip)
    end
end

-- after the layout's own OnShow, and named apart from it. it forgets where it
-- was dragged, as Edit Mode's dialogs do. settings can change while it's
-- hidden, through profiles, so it reads them again
function DialogMixin:OnDialogShow()
    self:ResetPosition()
    self:Refresh()

    for _, callback in ipairs(SETTING_CALLBACKS) do
        ParentAddon.RegisterCallback(self, callback, 'Refresh')
    end
end

function DialogMixin:OnDialogHide()
    for _, callback in ipairs(SETTING_CALLBACKS) do
        ParentAddon.UnregisterCallback(self, callback)
    end
end

function DialogMixin:ResetPosition()
    self:ClearAllPoints()
    self:SetPoint('TOP', 0, -24)
end

function DialogMixin:Refresh()
    local row = self.GridRow
    local enabled = ParentAddon:GetAlignmentGridEnabled()

    row.GridCheck:SetChecked(enabled)
    row.GridSpacing:SetEnabled(enabled)
    row.GridSpacing:SetValue(ParentAddon:GetAlignmentGridSpacing())

    self.StickyCheck:SetChecked(ParentAddon:Sticky())
    self.LinkedOpacityCheck:SetChecked(ParentAddon:IsLinkedOpacityEnabled())
end

--------------------------------------------------------------------------------
-- Exports
--------------------------------------------------------------------------------

Addon.DialogMixin = DialogMixin

-- for shell.xml: only newer clients' xml can name a mixin on the addon table
DominosConfigModeDialogMixin = DialogMixin
