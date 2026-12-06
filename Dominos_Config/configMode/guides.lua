--------------------------------------------------------------------------------
-- Guides - what config mode draws across the screen rather than on a bar: the
-- alignment grid, and while dragging, where the bar would land, where it
-- would snap, and the bar it would dock to
--------------------------------------------------------------------------------

local _, Addon = ...
local ParentAddon = Addon:GetParent()

-- Edit Mode's grid, so the two look alike
local GRID_LINE_PIXELS = 1

-- like Edit Mode's magnetism lines, but softer
local SNAP_GUIDE_COLOR = CreateColor(1, 0, 0, 0.6)
local SNAP_LEVEL = Addon.DragFrame.RAISED_LEVEL + 1

local SNAP_TARGET_BORDER_PIXELS = 2
local SNAP_TARGET_BORDER_COLOR = CreateColor(1, 0, 0, 1)
local NO_SPANS = { TOP = {}, BOTTOM = {}, LEFT = {}, RIGHT = {} }

local Guides = {
    gridXs = {},
    gridYs = {}
}

--------------------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------------------

-- the grid goes on the backdrop, so it fades with it. the drag goes on parent
function Guides:OnLoad(backdrop, parent)
    local frame = CreateFrame('Frame', nil, backdrop)

    frame:SetAllPoints()
    frame:SetScript('OnShow', function() self:OnGridShow() end)
    frame:SetScript('OnHide', function() self:OnGridHide() end)
    frame:SetScript('OnSizeChanged', function() self:UpdateGrid() end)
    frame:SetScript('OnEvent', function() self:UpdateGrid() end)

    self.frame = frame

    -- a pool per color, so no line changes color while the backdrop fades
    -- (see README.md)
    local function createLinePool(color)
        return CreateUnsecuredObjectPool(
            function()
                local line = Addon:CreateCrispTexture(frame, 'ARTWORK')

                line:SetColorTexture(color:GetRGBA())

                return line
            end,
            Pool_HideAndClearAnchors
        )
    end

    self.gridLinePool = createLinePool(EDIT_MODE_GRID_LINE_COLOR)
    self.gridCenterLinePool = createLinePool(EDIT_MODE_GRID_CENTER_LINE_COLOR)

    local snapFrame = CreateFrame('Frame', nil, parent)

    snapFrame:SetFrameStrata('DIALOG')
    snapFrame:SetFrameLevel(SNAP_LEVEL)
    snapFrame:SetAllPoints()
    snapFrame:Hide()

    self.snapFrame = snapFrame

    self.verticalGuide = Addon:CreateCrispTexture(snapFrame, 'OVERLAY')
    self.verticalGuide:SetColorTexture(SNAP_GUIDE_COLOR:GetRGBA())

    self.horizontalGuide = Addon:CreateCrispTexture(snapFrame, 'OVERLAY')
    self.horizontalGuide:SetColorTexture(SNAP_GUIDE_COLOR:GetRGBA())

    self.snapTarget = CreateFrame('Frame', nil, snapFrame)
    self.snapTargetBorder = Addon:CreateDragFrameBorder(self.snapTarget)

    self.dragFeedback = CreateFrame('Frame', nil, snapFrame)
    self.dragFeedbackLabel = Addon:CreateDragFrameLabel(self.dragFeedback)
end

-- followed only while shown, as showing draws it anyway. pixel sizes change
-- with the ui scale and resolution even when the frame's size doesn't
function Guides:OnGridShow()
    local frame = self.frame

    frame:RegisterEvent('UI_SCALE_CHANGED')
    frame:RegisterEvent('DISPLAY_SIZE_CHANGED')

    ParentAddon.RegisterCallback(self, 'ALIGNMENT_GRID_ENABLED', 'UpdateGrid')
    ParentAddon.RegisterCallback(self, 'ALIGNMENT_GRID_SPACING_CHANGED', 'UpdateGrid')

    self:UpdateGrid()
end

function Guides:OnGridHide()
    local frame = self.frame

    frame:UnregisterEvent('UI_SCALE_CHANGED')
    frame:UnregisterEvent('DISPLAY_SIZE_CHANGED')

    ParentAddon.UnregisterCallback(self, 'ALIGNMENT_GRID_ENABLED')
    ParentAddon.UnregisterCallback(self, 'ALIGNMENT_GRID_SPACING_CHANGED')

    self:ClearGrid()
end

--------------------------------------------------------------------------------
-- Grid
--------------------------------------------------------------------------------

-- showing draws it, so changes while hidden wait for that
function Guides:UpdateGrid()
    if not self.frame:IsVisible() then
        return
    end

    if ParentAddon:GetAlignmentGridEnabled() then
        self:PaintGrid()
    else
        self:ClearGrid()
    end
end

-- lines on whole screen pixels, as snapping sees them (see Snap:GetGridLines)
function Guides:PaintGrid()
    local frame = self.frame
    local pixel = ParentAddon:PixelsToUI(frame, 1)
    local thickness = GRID_LINE_PIXELS * pixel
    local xs = self.gridXs
    local ys = self.gridYs
    local width, height = Addon:GetScreenPixelSize()

    -- a size read can lay frames out, which can run OnSizeChanged and so
    -- this, right here. clearing after keeps that from doubling the lines
    Addon.Snap:GetGridLines(width, height, ParentAddon:GetAlignmentGridSpacing(), xs, ys)

    self:ClearGrid()

    -- the center lines come first, highlighted
    for i, x in ipairs(xs) do
        local line = self:AcquireGridLine(i == 1)

        line:SetPoint('TOPLEFT', frame, 'TOPLEFT', x * pixel, 0)
        line:SetPoint('BOTTOMLEFT', frame, 'BOTTOMLEFT', x * pixel, 0)
        line:SetWidth(thickness)
        line:Show()
    end

    for i, y in ipairs(ys) do
        local line = self:AcquireGridLine(i == 1)

        line:SetPoint('BOTTOMLEFT', frame, 'BOTTOMLEFT', 0, y * pixel)
        line:SetPoint('BOTTOMRIGHT', frame, 'BOTTOMRIGHT', 0, y * pixel)
        line:SetHeight(thickness)
        line:Show()
    end
end

function Guides:AcquireGridLine(center)
    if center then
        return self.gridCenterLinePool:Acquire()
    end

    return self.gridLinePool:Acquire()
end

function Guides:ClearGrid()
    self.gridLinePool:ReleaseAll()
    self.gridCenterLinePool:ReleaseAll()
end

--------------------------------------------------------------------------------
-- Dragging - drawn as the cursor moves, outside the shell's refresh
--------------------------------------------------------------------------------

-- dragged: the bar's snapshot
function Guides:ShowDrag(dragged, snap, text)
    local dragFeedback = self.dragFeedback

    dragFeedback:ClearAllPoints()
    dragFeedback:SetAllPoints(dragged.bar)
    self.dragFeedbackLabel:Paint(text, nil, Addon.DragFrame.FEEDBACK_FONT, true, dragged.width)

    self:ShowSnap(snap)
    self.snapFrame:Show()
end

-- the overlay hiding keeps this shown, so every way a drag ends calls it
function Guides:HideDrag()
    self.snapFrame:Hide()
end

-- with no from, it runs the whole screen
local function placeGuide(line, parent, vertical, at, from, to, pixel)
    line:ClearAllPoints()

    if vertical then
        if from then
            line:SetPoint('BOTTOMLEFT', parent, 'BOTTOMLEFT', at * pixel, from * pixel)
            line:SetHeight((to - from) * pixel)
        else
            line:SetPoint('TOPLEFT', parent, 'TOPLEFT', at * pixel, 0)
            line:SetPoint('BOTTOMLEFT', parent, 'BOTTOMLEFT', at * pixel, 0)
        end

        line:SetWidth(GRID_LINE_PIXELS * pixel)
    else
        if from then
            line:SetPoint('BOTTOMLEFT', parent, 'BOTTOMLEFT', from * pixel, at * pixel)
            line:SetWidth((to - from) * pixel)
        else
            line:SetPoint('BOTTOMLEFT', parent, 'BOTTOMLEFT', 0, at * pixel)
            line:SetPoint('BOTTOMRIGHT', parent, 'BOTTOMRIGHT', 0, at * pixel)
        end

        line:SetHeight(GRID_LINE_PIXELS * pixel)
    end
end

-- a guide fills the pixels after its position, so one on the screen's right
-- or top edge would sit just off screen. pulled back inside
local function keepOnScreen(at, size)
    return Clamp(at, 0, size - GRID_LINE_PIXELS)
end

-- snap: from Snap:Solve
function Guides:ShowSnap(snap)
    if not snap then
        self.verticalGuide:Hide()
        self.horizontalGuide:Hide()
        self.snapTarget:Hide()
        return
    end

    local snapFrame = self.snapFrame
    local pixel = ParentAddon:PixelsToUI(snapFrame, 1)
    local width = Round(snapFrame:GetWidth() / pixel)
    local height = Round(snapFrame:GetHeight() / pixel)

    if snap.x then
        local x = keepOnScreen(snap.x, width)

        placeGuide(self.verticalGuide, snapFrame, true, x, snap.xFrom, snap.xTo, pixel)
    end

    if snap.y then
        local y = keepOnScreen(snap.y, height)

        placeGuide(self.horizontalGuide, snapFrame, false, y, snap.yFrom, snap.yTo, pixel)
    end

    self.verticalGuide:SetShown(snap.x ~= nil)
    self.horizontalGuide:SetShown(snap.y ~= nil)
    self:ShowSnapTarget(snap.relSnapshot)
end

-- only docking outlines the target. lining up with it just gets the guide
function Guides:ShowSnapTarget(barSnapshot)
    local snapTarget = self.snapTarget

    if not barSnapshot then
        snapTarget:Hide()
        return
    end

    self.snapTargetBorder:Paint(
        barSnapshot.width,
        barSnapshot.height,
        NO_SPANS,
        NO_SPANS,
        SNAP_TARGET_BORDER_PIXELS,
        SNAP_TARGET_BORDER_COLOR,
        not barSnapshot.shown
    )

    snapTarget:ClearAllPoints()
    snapTarget:SetAllPoints(barSnapshot.bar)
    snapTarget:Show()
end

--------------------------------------------------------------------------------
-- Exports
--------------------------------------------------------------------------------

Addon.Guides = Guides
