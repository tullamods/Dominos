--------------------------------------------------------------------------------
-- Drag Frame
--
-- Allows users to move arounds bars in configuration mode and access bar
-- specific settings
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

-- a shown bar's, or a hidden one's (a ghost). two tone: a fill that darkens
-- the bar, and the color in the border. the outline's weight and style carry
-- the state. lit means hovered, or in the hovered bar's group, so it would
-- move with it
local DRAG_FRAME_STYLES = {
    Shown = {
        -- #6fa3d6
        border = CreateColor(0.435, 0.639, 0.839, 1),
        dashed = false,
        -- lit fills are lighter, so what's under them shows
        fill = CreateColor(0, 0, 0, 0.5),
        litFill = CreateColor(0, 0, 0, 0.35),
        -- the host of a docked group (the bar the rest dock to, docked to
        -- nothing itself) is tinted #1e5a96, so it stands out over icons and
        -- empty space
        hostFill = CreateColor(0.118, 0.353, 0.588, 0.45),
        hostLitFill = CreateColor(0.118, 0.353, 0.588, 0.3),
        -- labels sit on the soft plate, so the template's shadow is enough
        font = createFont('DragFrameFont', 'GameFontNormal'),
        highlightFont = createFont('DragFrameHighlightFont', 'GameFontHighlight'),
        plated = true,
        -- frame levels in the DIALOG strata by display layer. display levels
        -- (up to 200) go on top, so layers don't overlap
        levels = { BACKGROUND = 1000, LOW = 2000, MEDIUM = 3000, HIGH = 4000 }
    },

    -- ghosts work like shown bars, but dashed, muted gray, and only a host is
    -- filled, so a fill doesn't hide that they're hidden. they sit below
    -- every shown bar, in the same order
    Hidden = {
        -- #9a9a9a
        border = CreateColor(0.604, 0.604, 0.604, 1),
        dashed = true,
        hostFill = CreateColor(0.118, 0.353, 0.588, 0.2),
        hostLitFill = CreateColor(0.118, 0.353, 0.588, 0.1),
        -- no plate, so outlined
        font = createOutlinedFont('DragFrameHiddenFont', 'GameFontDisable'),
        highlightFont = createOutlinedFont('DragFrameHiddenHighlightFont', 'GameFontHighlight'),
        plated = false,
        levels = { BACKGROUND = 0, LOW = 200, MEDIUM = 400, HIGH = 600 }
    }
}

-- loose bars are thinnest. docked groups, host included, a pixel heavier, and
-- lit ones another pixel on top, in white
local BORDER_PIXELS = 1
local BORDER_GROUPED_PIXELS = 2
local BORDER_LIT_EXTRA_PIXELS = 1
local BORDER_LIT_COLOR = CreateColor(1, 1, 1, 1)

-- the bar being edited shows through, outlined in gold
local SELECTED_BORDER_PIXELS = 2
local SELECTED_BORDER_COLOR = CreateColor(1, 0.82, 0, 1)

-- hovered or selected bars come forward, so nothing covers them. the snap
-- guides go above it
DragFrame.RAISED_LEVEL = 5000

-- feedback on a change (opacity, position, shown / hidden) reads the same on
-- every bar, ghosts included, always plated. the guides' drag readout too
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

    -- the whole bar, under the border. inset, docked bars had an undarkened
    -- strip where edges were left out
    self.fill = Addon:CreateCrispTexture(frame, 'BACKGROUND', 1)
    self.fill:SetAllPoints()
    self.border = Addon:CreateDragFrameBorder(frame)

    self.label = Addon:CreateDragFrameLabel(frame)

    -- the bar as ConfigModeUI's refresh read it, and its group (see
    -- barSnapshots.lua). kept here so it pools with the frame, but only
    -- ConfigModeUI writes it. Render draws from it alone, never from the drag
    -- frame's own rect
    self.barSnapshot = Addon.BarSnapshots:Create()
end

function DragFrame:SetOwner(owner)
    local oldOwner = self.owner
    if oldOwner ~= owner then
        self.owner = owner
        self:OnOwnerChanged(owner)
    end
end

function DragFrame:OnOwnerChanged(owner)
    if not owner then
        self.frame:Hide()
        return
    end

    -- ConfigModeUI sets the short name, as it has to differ from every other bar's
    self.name = owner:GetDisplayName()
    self.shortName = nil

    -- attach to frame. it stays hidden until the refresh renders it, which
    -- sets the level too, so reopening doesn't flash what was drawn last time
    self.frame:ClearAllPoints()
    self.frame:SetAllPoints(owner)
end

--------------------------------------------------------------------------------
-- Mouse - what it does to the bar goes through ConfigModeUI's bar actions
--------------------------------------------------------------------------------

-- the modified click held while dragging to drop without snapping (alt,
-- unless it's been rebound)
local SKIP_SNAP_CLICK = 'DOMINOS_IGNORE_STICKY_FRAMES'

-- for the left button: with no modifier it drags, and with the skip modifier
-- too (it drops without snapping). any other modifier makes it a click that
-- opens the menu
local function isMenuClick()
    return IsModifierKeyDown() and not IsModifiedClick(SKIP_SNAP_CLICK)
end

function DragFrame:OnClick(button)
    if button == 'RightButton' then
        if IsModifierKeyDown() then
            Addon.ConfigModeUI:ToggleBarShown(self.owner)
        else
            Addon.ConfigModeUI:OpenBarMenu(self.owner)
        end
    elseif button == 'LeftButton' then
        if isMenuClick() then
            Addon.ConfigModeUI:OpenBarMenu(self.owner)
        end
    elseif button == 'MiddleButton' then
        Addon.ConfigModeUI:ToggleBarShown(self.owner)
    end
end

function DragFrame:OnEnter()
    Addon.ConfigModeUI:SetPointed(self.owner)
    self:ShowTooltip()
end

function DragFrame:OnLeave()
    if GameTooltip:GetOwner() == self.frame then
        GameTooltip:Hide()
    end

    Addon.ConfigModeUI:ClearPointed(self.owner)
end

function DragFrame:ShowTooltip()
    GameTooltip:SetOwner(self.frame, 'ANCHOR_LEFT')
    self:UpdateTooltip()
end

function DragFrame:UpdateTooltip()
    local tooltip = GameTooltip

    GameTooltip_SetTitle(tooltip, ('%s %s(%s)%s'):format(self.owner:GetDisplayName(), NORMAL_FONT_COLOR_CODE, self.owner.id, FONT_COLOR_CODE_CLOSE))

    local description = self.owner:GetDescription()
    if description then
        GameTooltip_AddNormalLine(tooltip, description)
    end

    GameTooltip_AddBlankLinesToTooltip(tooltip, 1)

    GameTooltip_AddInstructionLine(tooltip, L.ShowConfig)

    if self.owner:FrameIsShown() then
        GameTooltip_AddInstructionLine(tooltip, L.HideBar)
    else
        GameTooltip_AddInstructionLine(tooltip, L.ShowBar)
    end

    GameTooltip_AddInstructionLine(tooltip, L.SetAlpha:format(Round(self.owner:GetFrameAlpha() * 100)))

    GameTooltip_AddInstructionLine(tooltip, L.KeyboardMovementTip)

    if Addon.ConfigModeUI:CountDragFramesUnderCursor() > 1 then
        GameTooltip_AddInstructionLine(tooltip, L.CycleBarsTip)
    end

    -- the modifier as Blizzard's own modified click settings name it. none
    -- bound means none skips
    local skipModifier = GetModifiedClick(SKIP_SNAP_CLICK)

    if ParentAddon:Sticky() and skipModifier ~= 'NONE' then
        GameTooltip_AddInstructionLine(tooltip, L.SkipSnapTip:format(_G[skipModifier .. '_KEY'] or skipModifier))
    end

    tooltip:Show()
end

function DragFrame:OnMouseDown(button)
    if button == 'LeftButton' and not isMenuClick() then
        Addon.ConfigModeUI:StartDrag(self.owner)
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
        Addon.ConfigModeUI:StepBarOpacity(self.owner, delta)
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
    if not self.owner then
        return
    end

    local barSnapshot = self.barSnapshot
    local style = self:GetStyle()

    -- lit: hovered, or in the hovered bar's group, so it would move with it.
    -- the outline and fill show that
    local lit = barSnapshot.lit
    local selected = barSnapshot.selected
    local preview = barSnapshot.preview

    self:UpdateFrameLevel()
    self.fill:Hide()

    if selected then
        -- dashed for a ghost. groups leave a selected bar's outline whole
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
        self:RenderBar(style, lit, preview)
    end

    self:RenderLabel(style)
    self.frame:Show()
end

-- feedback on a change shows over everything. otherwise the name, lit up on
-- the hovered bar, except on a selected bar (its menu's title names it) or a
-- dragged one (the guides show where it would land)
function DragFrame:RenderLabel(style)
    local barSnapshot = self.barSnapshot
    local label = self.label

    if barSnapshot.flashText then
        label:Paint(barSnapshot.flashText, nil, DragFrame.FEEDBACK_FONT, true, barSnapshot.width)
    elseif barSnapshot.selected or barSnapshot.dragged then
        label:Clear()
    else
        local font = barSnapshot.hovered and style.highlightFont or style.font

        label:Paint(self.name, self.shortName, font, style.plated, barSnapshot.width)
    end
end

-- shown bars and ghosts alike, each in its style
function DragFrame:RenderBar(style, lit, preview)
    local barSnapshot = self.barSnapshot
    local pixels = barSnapshot.grouped and BORDER_GROUPED_PIXELS or BORDER_PIXELS
    local borderColor = style.border
    local fill = lit and style.litFill or style.fill

    if barSnapshot.isHost then
        fill = lit and style.hostLitFill or style.hostFill
    end

    if lit then
        pixels = pixels + BORDER_LIT_EXTRA_PIXELS
        borderColor = BORDER_LIT_COLOR
    end

    -- one outline around a docked group: edges other bars touch are left out
    self.border:Paint(
        barSnapshot.width,
        barSnapshot.height,
        barSnapshot.covered,
        barSnapshot.seams,
        pixels,
        borderColor,
        style.dashed
    )

    -- a preview leaves the fill out, so the bar shows as it is
    if fill and not preview then
        self.fill:SetColorTexture(fill:GetRGBA())
        self.fill:Show()
    end
end

function DragFrame:UpdateFrameLevel()
    local owner = self.owner
    if not owner then
        return
    end

    if self.barSnapshot.hovered or self.barSnapshot.selected then
        self.frame:SetFrameLevel(DragFrame.RAISED_LEVEL)
    else
        self.frame:SetFrameLevel(self:GetBaseFrameLevel())
    end
end

-- the level by the bar's own layer and order, when nothing raises it
function DragFrame:GetBaseFrameLevel()
    local barSnapshot = self.barSnapshot

    return self:GetStyle().levels[barSnapshot.layer] + barSnapshot.level
end

--------------------------------------------------------------------------------
-- Exports
--------------------------------------------------------------------------------

Addon.DragFrame = DragFrame
