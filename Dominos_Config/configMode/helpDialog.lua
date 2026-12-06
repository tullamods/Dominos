--------------------------------------------------------------------------------
-- Help Dialog - shown with config mode (HelpDialog in shell.xml): how to move
-- bars, and the alignment grid settings
--------------------------------------------------------------------------------

local _, Addon = ...
local ParentAddon = Addon:GetParent()
local L = Addon:GetLocale()

-- the slider steps through every allowed spacing
local GRID_SPACING_MINIMUM = ParentAddon.ALIGNMENT_GRID_MIN_SPACING
local GRID_SPACING_MAXIMUM = ParentAddon.ALIGNMENT_GRID_MAX_SPACING
local GRID_SPACING_STEP = ParentAddon.ALIGNMENT_GRID_SPACING_STEP

-- the label's gap from the check box, as in shell.xml
local GRID_LABEL_GAP = 4

local HelpDialogMixin = {}

function HelpDialogMixin:OnLoad()
    self.Header.Text:SetText(L.ConfigMode)
    self.Description:SetText(L.ConfigModeHelp)

    -- the close button leaves config mode, as escape does (see the shell)
    self.onCloseCallback = function()
        ParentAddon:SetLock(true)
    end

    self:LoadGridCheck()
    self:LoadGridSpacing()
end

function HelpDialogMixin:LoadGridCheck()
    local check = self.GridRow.GridCheck
    local label = check.Label

    label:SetText(L.ShowAlignmentGrid)

    -- let clicks on the label reach the check box
    check:SetHitRectInsets(0, -(label:GetStringWidth() + GRID_LABEL_GAP), 0, 0)

    check:SetScript('OnClick', function()
        ParentAddon:SetAlignmentGridEnabled(check:GetChecked() and true)
    end)
end

function HelpDialogMixin:LoadGridSpacing()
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

    local function showTooltip()
        GameTooltip:SetOwner(spacing, 'ANCHOR_RIGHT')
        GameTooltip_SetTitle(GameTooltip, L.AlignmentGridSpacing)
        GameTooltip_AddNormalLine(GameTooltip, L.AlignmentGridSpacingTooltip)
        GameTooltip:Show()
    end

    local function hideTooltip()
        if GameTooltip:IsOwned(spacing) then
            GameTooltip:Hide()
        end
    end

    -- the slider's own buttons and thumb are children, so hook each
    for _, region in ipairs({ spacing, spacing.Slider, spacing.Back, spacing.Forward }) do
        region:HookScript('OnEnter', showTooltip)
        region:HookScript('OnLeave', hideTooltip)
    end
end

-- after the layout's own OnShow, and named apart from it. it forgets where it
-- was dragged, as Edit Mode's dialogs do. settings can change while it's hidden, through profiles,
-- and while it's shown, through options
function HelpDialogMixin:OnDialogShow()
    self:ResetPosition()
    self:Refresh()

    ParentAddon.RegisterCallback(self, 'ALIGNMENT_GRID_ENABLED', 'Refresh')
    ParentAddon.RegisterCallback(self, 'ALIGNMENT_GRID_SPACING_CHANGED', 'Refresh')
end

function HelpDialogMixin:OnDialogHide()
    ParentAddon.UnregisterCallback(self, 'ALIGNMENT_GRID_ENABLED')
    ParentAddon.UnregisterCallback(self, 'ALIGNMENT_GRID_SPACING_CHANGED')
end

function HelpDialogMixin:ResetPosition()
    self:ClearAllPoints()
    self:SetPoint('TOP', 0, -24)
end

function HelpDialogMixin:Refresh()
    local row = self.GridRow
    local enabled = ParentAddon:GetAlignmentGridEnabled()

    row.GridCheck:SetChecked(enabled)
    row.GridSpacing:SetEnabled(enabled)
    row.GridSpacing:SetValue(ParentAddon:GetAlignmentGridSpacing())
end

--------------------------------------------------------------------------------
-- Exports
--------------------------------------------------------------------------------

Addon.HelpDialogMixin = HelpDialogMixin

-- for shell.xml: only newer clients' xml can name a mixin on the addon table
DominosConfigModeHelpDialogMixin = HelpDialogMixin
