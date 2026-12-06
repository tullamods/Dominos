--------------------------------------------------------------------------------
-- Drag Frame - the button over each bar in config mode
-- (DominosConfigModeDragFrameTemplate in shell.xml). it draws the bar snapshot
-- it's handed. Input handles its mouse
--------------------------------------------------------------------------------

local _, Addon = ...

-- highlighted: focused, or docked under the focused bar. fonts are shell.xml's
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
        font = 'DominosConfigModeDragFrameFont',
        highlightFont = 'DominosConfigModeDragFrameHighlightFont',
        backed = true
    },

    -- only an anchor is filled, so a fill doesn't hide that the bar's hidden
    Hidden = {
        -- #9a9a9a
        border = CreateColor(0.604, 0.604, 0.604, 1),
        dashed = true,
        anchorFill = CreateColor(0.118, 0.353, 0.588, 0.2),
        anchorHighlightFill = CreateColor(0.118, 0.353, 0.588, 0.1),
        font = 'DominosConfigModeDragFrameHiddenFont',
        highlightFont = 'DominosConfigModeDragFrameHiddenHighlightFont',
        backed = false
    }
}

-- feedback reads the same on every bar, hidden ones included
local FEEDBACK_FONT = 'DominosConfigModeFeedbackFont'

local BORDER_PIXELS = 1
local BORDER_GROUPED_PIXELS = 2
local BORDER_HIGHLIGHT_EXTRA_PIXELS = 1
local BORDER_HIGHLIGHT_COLOR = CreateColor(1, 1, 1, 1)

-- the bar being edited shows through, outlined in gold
local SELECTED_BORDER_PIXELS = 2
local SELECTED_BORDER_COLOR = CreateColor(1, 0.82, 0, 1)

local DragFrameMixin = {}

--------------------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------------------

function DragFrameMixin:OnLoad()
    self:SetFrameStrata(Addon.Style.STRATA)

    -- not inset: docked bars had an undarkened strip between them
    self.fill = Addon:CreateCrispTexture(self, 'BACKGROUND', 1)
    self.fill:SetAllPoints()

    self.border = CreateAndInitFromMixin(Addon.SpanBorderMixin, self)
    self.caption = CreateAndInitFromMixin(Addon.CaptionMixin, self)
end

-- hidden until the refresh renders it, so reopening doesn't flash what was
-- drawn last time
function DragFrameMixin:SetBar(bar)
    if self.bar == bar then
        return
    end

    self.bar = bar
    self:Hide()
    self:ClearAllPoints()

    if bar then
        self:SetAllPoints(bar)
    end
end

--------------------------------------------------------------------------------
-- Drawing
--------------------------------------------------------------------------------

local function getStyle(barSnapshot)
    if barSnapshot.shown then
        return DRAG_FRAME_STYLES.Shown
    end

    return DRAG_FRAME_STYLES.Hidden
end

-- shown even before its bar snapshot has a rect (it paints nothing at no
-- size): a shown drag frame lays out the bar it's attached to, hidden ones
-- included, and its OnSizeChanged brings the refresh that reads it
function DragFrameMixin:Render(barSnapshot)
    local style = getStyle(barSnapshot)

    self:UpdateFrameLevel(barSnapshot)
    self.fill:Hide()

    if barSnapshot.selected then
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
        self:RenderBar(barSnapshot, style)
    end

    self:RenderCaption(barSnapshot, style)
    self:Show()
end

-- feedback on a change shows over everything. otherwise the name, highlighted
-- on the focused bar, except on a selected bar (its menu's title names it) or
-- a dragged one (the guides show where it would land)
function DragFrameMixin:RenderCaption(barSnapshot, style)
    local caption = self.caption

    if barSnapshot.feedbackText then
        caption:Paint(barSnapshot.feedbackText, nil, FEEDBACK_FONT, true, barSnapshot.width)
    elseif barSnapshot.selected or barSnapshot.dragged then
        caption:Clear()
    else
        local font = barSnapshot.focused and style.highlightFont or style.font

        caption:Paint(barSnapshot.name, barSnapshot.shortName, font, style.backed, barSnapshot.width)
    end
end

function DragFrameMixin:RenderBar(barSnapshot, style)
    local highlighted = barSnapshot.highlighted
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
    if fill and not barSnapshot.preview then
        self.fill:SetColorTexture(fill:GetRGBA())
        self.fill:Show()
    end
end

function DragFrameMixin:UpdateFrameLevel(barSnapshot)
    if barSnapshot.focused or barSnapshot.selected then
        self:SetFrameLevel(Addon.Style.RAISED_LEVEL)
    else
        self:SetFrameLevel(Addon.Style:GetBaseFrameLevel(barSnapshot))
    end
end

--------------------------------------------------------------------------------
-- Exports
--------------------------------------------------------------------------------

Addon.DragFrameMixin = DragFrameMixin

-- for shell.xml: only newer clients' xml can name a mixin on the addon table
DominosConfigModeDragFrameMixin = DragFrameMixin
