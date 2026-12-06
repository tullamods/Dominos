--------------------------------------------------------------------------------
-- Drag - moving a bar with the mouse, from mouse down until it ends: mouse
-- up, config mode hiding, combat, or the bar list changing. each way drops the
-- bar where it would snap to
--------------------------------------------------------------------------------

local _, Addon = ...
local ParentAddon = Addon:GetParent()

local DragMixin = {}

-- what the shell tells a drag from a nudge by
DragMixin.isDrag = true

--------------------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------------------

-- barSnapshot: the dragged bar's, freshly read, as are the barSnapshots it
-- can snap to. snapGuides: ShowDrag and HideDrag. shell: MarkDirty,
-- ShowFeedback and OnGestureEnded
function DragMixin:Init(barSnapshot, barSnapshots, snapGuides, shell)
    local bar = barSnapshot.bar

    self.bar = bar
    self.barSnapshot = barSnapshot
    self.snapGuides = snapGuides
    self.shell = shell
    self.startLeft = bar:GetLeft()
    self.startBottom = bar:GetBottom()

    -- the bar leaves its group on its first real move, not on mouse down, so
    -- a click on a docked bar doesn't split it for a frame
    self.moved = false

    -- what Update last saw, so it only solves on a change
    self.cursorX = nil
    self.cursorY = nil
    self.skipSnap = nil

    self.targets = Addon.BarSnapshots:GetDragTargets(barSnapshots, barSnapshot)
    self:LoadSnapLines()
    self.rect = {}
    self.snap = {}

    bar:StartMoving()
end

-- from the shell's clock
function DragMixin:Update()
    local x, y = GetCursorPosition()
    local skipSnap = Addon.InputMixin:IsSkipSnapHeld()

    if x == self.cursorX and y == self.cursorY and skipSnap == self.skipSnap then
        return
    end

    self.cursorX = x
    self.cursorY = y
    self.skipSnap = skipSnap

    if not self.moved then
        if not self:HasMoved() then
            return
        end

        self.moved = true
        self.shell:MarkDirty()
    end

    local snap = self:GetSnap()

    self.snapGuides:ShowDrag(self.barSnapshot, snap, self:GetPositionText(snap))
end

-- StopMovingOrSizing re-anchors even a bar that was only clicked, so that
-- one gets its placement back. there's no cancel: combat drops it too
function DragMixin:Finish()
    local bar = self.bar

    self.snapGuides:HideDrag()
    bar:StopMovingOrSizing()

    if self:HasMoved() then
        bar:Place(self:GetSnap())
        self.shell:ShowFeedback(bar, Addon:GetBarPositionText(bar))
    else
        bar:RestorePlacement()
    end

    self.shell:OnGestureEnded(self)
end

--------------------------------------------------------------------------------
-- Keys
--------------------------------------------------------------------------------

-- swallows nudge keys, so nothing nudges a bar that's being dragged
function DragMixin:KeyDown(key)
    return Addon.NudgeMixin:GetKeyDirection(key) ~= nil
end

function DragMixin:KeyUp()
end

--------------------------------------------------------------------------------
-- Snapping
--------------------------------------------------------------------------------

function DragMixin:HasMoved()
    local bar = self.bar

    return bar:GetLeft() ~= self.startLeft or bar:GetBottom() ~= self.startBottom
end

-- the screen's lines, and the grid's while it's shown, as they're drawn
function DragMixin:LoadSnapLines()
    local width, height = Addon:GetScreenPixelSize()

    self.screenLines = Addon.AlignmentGrid:GetScreenLines(width, height)

    if ParentAddon:GetAlignmentGridEnabled() then
        self.gridLines = Addon.AlignmentGrid:GetGridLines(width, height, ParentAddon:GetAlignmentGridSpacing())
    else
        self.gridLines = nil
    end
end

-- where the bar would snap to, or nothing to drop it where it is
function DragMixin:GetSnap()
    if not ParentAddon:Sticky() or Addon.InputMixin:IsSkipSnapHeld() then
        return
    end

    local left, bottom, width, height = self.bar:GetPixelRect()
    if not left then
        return
    end

    local rect = self.rect

    rect.left = left
    rect.bottom = bottom
    rect.width = width
    rect.height = height

    return Addon.Snap:Solve(
        rect,
        self.targets,
        self.screenLines,
        self.gridLines,
        Addon.Snap.TOLERANCE_PIXELS,
        self.snap
    )
end

-- where it would land, from the screen's top left
function DragMixin:GetPositionText(snap)
    local bar = self.bar

    if not snap then
        return Addon:GetBarPositionText(bar)
    end

    local _, parentHeight = bar:GetParentPixelSize()
    local _, _, _, height = bar:GetPixelRect()

    return ('(%d, %d)'):format(snap.left, Round(parentHeight - (snap.bottom + height)))
end

--------------------------------------------------------------------------------
-- Exports
--------------------------------------------------------------------------------

Addon.DragMixin = DragMixin
