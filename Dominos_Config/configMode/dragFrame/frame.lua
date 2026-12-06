--------------------------------------------------------------------------------
-- Drag Frame - the button over each bar in config mode. it draws the bar from
-- its snapshot, and passes clicks, drags and the wheel on to ConfigModeUI
--------------------------------------------------------------------------------

local AddonName, Addon = ...
local ParentAddon = Addon:GetParent()
local L = Addon:GetLocale()

local DragFrame = {}

DragFrame.__index = DragFrame

--------------------------------------------------------------------------------
-- Styles
--------------------------------------------------------------------------------

local function createFont(name, template)
    local font = CreateFont(AddonName .. name)

    font:CopyFontObject(template)

    return font
end

-- an outline instead of the shadow, for text with no plate behind it
local function createOutlinedFont(name, template)
    local font = createFont(name, template)

    local path, size = font:GetFont()
    font:SetFont(path, size, 'OUTLINE')
    font:SetShadowOffset(0, 0)

    return font
end

-- highlighted: focused, or docked under the focused bar
local DRAG_FRAME_STYLES = {
    Shown = {
        -- #6fa3d6
        border = CreateColor(0.435, 0.639, 0.839, 1),
        dashed = false,
        -- highlighted fills are lighter, so what's under them shows
        fill = CreateColor(0, 0, 0, 0.5),
        highlightFill = CreateColor(0, 0, 0, 0.35),
        -- #1e5a96, so it stands out over icons and empty space
        anchorFill = CreateColor(0.118, 0.353, 0.588, 0.45),
        anchorHighlightFill = CreateColor(0.118, 0.353, 0.588, 0.3),
        -- labels sit on the soft plate, so the template's shadow is enough
        font = createFont('DragFrameFont', 'GameFontNormal'),
        highlightFont = createFont('DragFrameHighlightFont', 'GameFontHighlight'),
        plated = true,
        -- by the bar's strata. display levels (up to 200) go on top, so strata
        -- don't overlap
        strataLevels = { BACKGROUND = 1000, LOW = 2000, MEDIUM = 3000, HIGH = 4000 }
    },

    -- only an anchor is filled, so a fill doesn't hide that the bar's hidden.
    -- below every shown bar
    Hidden = {
        -- #9a9a9a
        border = CreateColor(0.604, 0.604, 0.604, 1),
        dashed = true,
        anchorFill = CreateColor(0.118, 0.353, 0.588, 0.2),
        anchorHighlightFill = CreateColor(0.118, 0.353, 0.588, 0.1),
        -- no plate, so outlined
        font = createOutlinedFont('DragFrameHiddenFont', 'GameFontDisable'),
        highlightFont = createOutlinedFont('DragFrameHiddenHighlightFont', 'GameFontHighlight'),
        plated = false,
        strataLevels = { BACKGROUND = 0, LOW = 200, MEDIUM = 400, HIGH = 600 }
    }
}

local BORDER_PIXELS = 1
local BORDER_GROUPED_PIXELS = 2
local BORDER_HIGHLIGHT_EXTRA_PIXELS = 1
local BORDER_HIGHLIGHT_COLOR = CreateColor(1, 1, 1, 1)

-- the bar being edited shows through, outlined in gold
local SELECTED_BORDER_PIXELS = 2
local SELECTED_BORDER_COLOR = CreateColor(1, 0.82, 0, 1)

-- focused or selected bars come forward, so nothing covers them. the snap
-- guides go above it
DragFrame.RAISED_LEVEL = 5000

-- feedback reads the same on every bar, hidden ones included
DragFrame.FEEDBACK_FONT = DRAG_FRAME_STYLES.Shown.font

--------------------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------------------

function DragFrame:Create(parent)
    local frame = setmetatable({ }, DragFrame)

    frame:OnLoad(parent)

    return frame
end

function DragFrame:OnLoad(parent)
    local frame = CreateFrame('Button', nil, parent)

    frame:Hide()
    frame:RegisterForClicks('AnyUp')
    frame:SetFrameStrata('DIALOG')
    frame:SetScript('OnClick', function(_, button) self:OnClick(button) end)
    frame:SetScript('OnEnter', function() self:OnEnter() end)
    frame:SetScript('OnLeave', function() self:OnLeave() end)
    frame:SetScript('OnMouseDown', function(_, button) self:OnMouseDown(button) end)
    frame:SetScript('OnMouseUp', function(_, button) self:OnMouseUp(button) end)
    frame:SetScript('OnMouseWheel', function(_, delta) self:OnMouseWheel(delta) end)
    frame:SetScript('OnSizeChanged', function() Addon.ConfigModeUI:MarkDirty() end)
    frame.UpdateTooltip = function() self:UpdateTooltip() end

    self.frame = frame

    -- not inset: docked bars had an undarkened strip between them
    self.fill = Addon:CreateCrispTexture(frame, 'BACKGROUND', 1)
    self.fill:SetAllPoints()
    self.border = Addon:CreateDragFrameBorder(frame)

    self.label = Addon:CreateDragFrameLabel(frame)

    -- kept here so it pools with the frame. only ConfigModeUI writes it
    self.barSnapshot = Addon.BarSnapshots:Create()
end

function DragFrame:SetBar(bar)
    local oldBar = self.bar
    if oldBar ~= bar then
        self.bar = bar
        self:OnBarChanged(bar)
    end
end

function DragFrame:OnBarChanged(bar)
    if not bar then
        self.frame:Hide()
        return
    end

    -- ConfigModeUI sets the short name, as it has to differ from every other
    -- bar's
    self.name = bar:GetDisplayName()
    self.shortName = nil

    -- hidden until the refresh renders it, so reopening doesn't flash what
    -- was drawn last time
    self.frame:ClearAllPoints()
    self.frame:SetAllPoints(bar)
end

--------------------------------------------------------------------------------
-- Mouse
--------------------------------------------------------------------------------

-- the modified click held while dragging to drop without snapping (alt,
-- unless it's been rebound)
DragFrame.SKIP_SNAP_CLICK = 'DOMINOS_IGNORE_STICKY_FRAMES'

-- left button with any modifier but the skip snap one
local function isMenuClick()
    return IsModifierKeyDown() and not IsModifiedClick(DragFrame.SKIP_SNAP_CLICK)
end

function DragFrame:OnClick(button)
    if button == 'RightButton' then
        if IsModifierKeyDown() then
            Addon.ConfigModeUI:ToggleBarShown(self.bar)
        else
            Addon.ConfigModeUI:OpenBarMenu(self.bar)
        end
    elseif button == 'LeftButton' then
        if isMenuClick() then
            Addon.ConfigModeUI:OpenBarMenu(self.bar)
        end
    elseif button == 'MiddleButton' then
        Addon.ConfigModeUI:ToggleBarShown(self.bar)
    end
end

function DragFrame:OnEnter()
    Addon.ConfigModeUI:SetHovered(self.bar)
    self:ShowTooltip()
end

function DragFrame:OnLeave()
    if GameTooltip:GetOwner() == self.frame then
        GameTooltip:Hide()
    end

    Addon.ConfigModeUI:ClearHovered(self.bar)
end

function DragFrame:ShowTooltip()
    GameTooltip:SetOwner(self.frame, 'ANCHOR_LEFT')
    self:UpdateTooltip()
end

function DragFrame:UpdateTooltip()
    local tooltip = GameTooltip

    GameTooltip_SetTitle(tooltip, ('%s %s(%s)%s'):format(self.bar:GetDisplayName(), NORMAL_FONT_COLOR_CODE, self.bar.id, FONT_COLOR_CODE_CLOSE))

    local description = self.bar:GetDescription()
    if description then
        GameTooltip_AddNormalLine(tooltip, description)
    end

    GameTooltip_AddBlankLinesToTooltip(tooltip, 1)

    GameTooltip_AddInstructionLine(tooltip, L.ShowConfig)

    if self.bar:FrameIsShown() then
        GameTooltip_AddInstructionLine(tooltip, L.HideBar)
    else
        GameTooltip_AddInstructionLine(tooltip, L.ShowBar)
    end

    GameTooltip_AddInstructionLine(tooltip, L.SetAlpha:format(Round(self.bar:GetFrameAlpha() * 100)))

    GameTooltip_AddInstructionLine(tooltip, L.KeyboardMovementTip)

    if Addon.ConfigModeUI:CountDragFramesUnderCursor() > 1 then
        GameTooltip_AddInstructionLine(tooltip, L.CycleBarsTip)
    end

    -- NONE when it's unbound
    local skipModifier = GetModifiedClick(DragFrame.SKIP_SNAP_CLICK)

    if ParentAddon:Sticky() and skipModifier ~= 'NONE' then
        GameTooltip_AddInstructionLine(tooltip, L.SkipSnapTip:format(_G[skipModifier .. '_KEY'] or skipModifier))
    end

    tooltip:Show()
end

function DragFrame:OnMouseDown(button)
    if button == 'LeftButton' and not isMenuClick() then
        Addon.ConfigModeUI:StartDrag(self.bar)
    end
end

-- only the button that starts a drag ends it
function DragFrame:OnMouseUp(button)
    if button == 'LeftButton' then
        Addon.ConfigModeUI:StopDrag()
    end
end

-- shift cycles through the bars under the cursor, so a covered one can be
-- reached. not any modifier: alt skips snapping
function DragFrame:OnMouseWheel(delta)
    if IsShiftKeyDown() then
        Addon.ConfigModeUI:CycleBarsUnderCursor(delta)
    else
        Addon.ConfigModeUI:StepBarOpacity(self.bar, delta)
    end
end

--------------------------------------------------------------------------------
-- Drawing
--------------------------------------------------------------------------------

function DragFrame:SetShortName(shortName)
    self.shortName = shortName
end

function DragFrame:GetStyle()
    if self.barSnapshot.shown then
        return DRAG_FRAME_STYLES.Shown
    end

    return DRAG_FRAME_STYLES.Hidden
end

-- shown even before its bar snapshot has a rect (it paints nothing at no
-- size): a shown drag frame lays out the bar it's attached to, hidden ones
-- included, and its OnSizeChanged brings the refresh that reads it
function DragFrame:Render()
    if not self.bar then
        return
    end

    local barSnapshot = self.barSnapshot
    local style = self:GetStyle()

    local highlighted = barSnapshot.highlighted
    local selected = barSnapshot.selected
    local preview = barSnapshot.preview

    self:UpdateFrameLevel()
    self.fill:Hide()

    if selected then
        self.border:Paint(
            barSnapshot.width,
            barSnapshot.height,
            barSnapshot.covered,
            barSnapshot.seams,
            SELECTED_BORDER_PIXELS,
            SELECTED_BORDER_COLOR,
            style.dashed
        )
    else
        self:RenderBar(style, highlighted, preview)
    end

    self:RenderLabel(style)
    self.frame:Show()
end

-- feedback on a change shows over everything. otherwise the name, highlighted
-- on the focused bar, except on a selected bar (its menu's title names it) or
-- a dragged one (the guides show where it would land)
function DragFrame:RenderLabel(style)
    local barSnapshot = self.barSnapshot
    local label = self.label

    if barSnapshot.feedbackText then
        label:Paint(barSnapshot.feedbackText, nil, DragFrame.FEEDBACK_FONT, true, barSnapshot.width)
    elseif barSnapshot.selected or barSnapshot.dragged then
        label:Clear()
    else
        local font = barSnapshot.focused and style.highlightFont or style.font

        label:Paint(self.name, self.shortName, font, style.plated, barSnapshot.width)
    end
end

function DragFrame:RenderBar(style, highlighted, preview)
    local barSnapshot = self.barSnapshot
    local pixels = barSnapshot.grouped and BORDER_GROUPED_PIXELS or BORDER_PIXELS
    local borderColor = style.border
    local fill = highlighted and style.highlightFill or style.fill

    if barSnapshot.isAnchor then
        fill = highlighted and style.anchorHighlightFill or style.anchorFill
    end

    if highlighted then
        pixels = pixels + BORDER_HIGHLIGHT_EXTRA_PIXELS
        borderColor = BORDER_HIGHLIGHT_COLOR
    end

    self.border:Paint(
        barSnapshot.width,
        barSnapshot.height,
        barSnapshot.covered,
        barSnapshot.seams,
        pixels,
        borderColor,
        style.dashed
    )

    -- a preview shows the bar as it is
    if fill and not preview then
        self.fill:SetColorTexture(fill:GetRGBA())
        self.fill:Show()
    end
end

function DragFrame:UpdateFrameLevel()
    if not self.bar then
        return
    end

    if self.barSnapshot.focused or self.barSnapshot.selected then
        self.frame:SetFrameLevel(DragFrame.RAISED_LEVEL)
    else
        self.frame:SetFrameLevel(self:GetBaseFrameLevel())
    end
end

-- the level when nothing raises it
function DragFrame:GetBaseFrameLevel()
    local barSnapshot = self.barSnapshot

    return self:GetStyle().strataLevels[barSnapshot.strata] + barSnapshot.level
end

--------------------------------------------------------------------------------
-- Exports
--------------------------------------------------------------------------------

Addon.DragFrame = DragFrame
