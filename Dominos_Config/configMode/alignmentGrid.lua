--------------------------------------------------------------------------------
-- Alignment Grid - every line config mode snaps to besides bars, and the
-- grid drawn from them (Grid in shell.xml, on the backdrop), so what's drawn
-- is what snaps. lines are in whole screen pixels, from the bottom left
--------------------------------------------------------------------------------

local _, Addon = ...
local ParentAddon = Addon:GetParent()

-- Edit Mode's grid, so the two look alike
local LINE_PIXELS = 1

--------------------------------------------------------------------------------
-- Lines - pure
--------------------------------------------------------------------------------

local AlignmentGrid = {}

-- the screen's center and edges, { xs, ys }, center first. these always snap,
-- grid shown or not
function AlignmentGrid:GetScreenLines(width, height)
    return {
        xs = { math.floor(width / 2), 0, Round(width) },
        ys = { math.floor(height / 2), 0, Round(height) }
    }
end

-- spacing apart and out from the center, { xs, ys }, center first. on an odd
-- size the center is the pixel left of (or below) the middle, so every line is
-- on a whole pixel
function AlignmentGrid:GetGridLines(width, height, spacing)
    local cx = math.floor(width / 2)
    local cy = math.floor(height / 2)
    local xs = { cx }
    local ys = { cy }

    for x = spacing, cx, spacing do
        tinsert(xs, cx + x)
        tinsert(xs, cx - x)
    end

    for y = spacing, cy, spacing do
        tinsert(ys, cy + y)
        tinsert(ys, cy - y)
    end

    return { xs = xs, ys = ys }
end

--------------------------------------------------------------------------------
-- The drawn grid
--------------------------------------------------------------------------------

local AlignmentGridMixin = {}

-- a pool per color, so no line changes color while the backdrop fades (see
-- README.md). the screen's lines are highlighted, as they always snap
function AlignmentGridMixin:OnLoad()
    self.screenLinePool = self:CreateLinePool(EDIT_MODE_GRID_CENTER_LINE_COLOR)
    self.gridLinePool = self:CreateLinePool(EDIT_MODE_GRID_LINE_COLOR)
end

function AlignmentGridMixin:CreateLinePool(color)
    return CreateUnsecuredObjectPool(
        function()
            local line = Addon:CreateCrispTexture(self, 'ARTWORK')

            line:SetColorTexture(color:GetRGBA())

            return line
        end,
        Pool_HideAndClearAnchors
    )
end

-- followed only while shown, as showing draws it anyway. pixel sizes change
-- with the ui scale and resolution even when the frame's size doesn't
function AlignmentGridMixin:OnShow()
    self:RegisterEvent('UI_SCALE_CHANGED')
    self:RegisterEvent('DISPLAY_SIZE_CHANGED')

    ParentAddon.RegisterCallback(self, 'ALIGNMENT_GRID_ENABLED', 'UpdateLines')
    ParentAddon.RegisterCallback(self, 'ALIGNMENT_GRID_SPACING_CHANGED', 'UpdateLines')

    self:UpdateLines()
end

function AlignmentGridMixin:OnHide()
    self:UnregisterEvent('UI_SCALE_CHANGED')
    self:UnregisterEvent('DISPLAY_SIZE_CHANGED')

    ParentAddon.UnregisterCallback(self, 'ALIGNMENT_GRID_ENABLED')
    ParentAddon.UnregisterCallback(self, 'ALIGNMENT_GRID_SPACING_CHANGED')

    self:ClearLines()
end

-- showing draws it, so changes while hidden wait for that
function AlignmentGridMixin:UpdateLines()
    if not self:IsVisible() then
        return
    end

    if ParentAddon:GetAlignmentGridEnabled() then
        self:PaintLines()
    else
        self:ClearLines()
    end
end

function AlignmentGridMixin:PaintLines()
    local pixel = ParentAddon:PixelsToUI(self, 1)
    local width, height = Addon:GetScreenPixelSize()
    local screenLines = AlignmentGrid:GetScreenLines(width, height)
    local gridLines = AlignmentGrid:GetGridLines(width, height, ParentAddon:GetAlignmentGridSpacing())

    -- a size read can lay frames out, which can run OnSizeChanged and so
    -- this, right here. clearing after keeps that from doubling the lines
    self:ClearLines()

    -- a line fills the pixel after it, so the right and top edges go a pixel
    -- in, to stay on screen
    for _, x in ipairs(screenLines.xs) do
        self:PaintLine(self.screenLinePool, true, Clamp(x, 0, width - LINE_PIXELS), pixel)
    end

    for _, y in ipairs(screenLines.ys) do
        self:PaintLine(self.screenLinePool, false, Clamp(y, 0, height - LINE_PIXELS), pixel)
    end

    -- the center, and any line landing on an edge, are drawn already
    for _, x in ipairs(gridLines.xs) do
        if not tContains(screenLines.xs, x) then
            self:PaintLine(self.gridLinePool, true, x, pixel)
        end
    end

    for _, y in ipairs(gridLines.ys) do
        if not tContains(screenLines.ys, y) then
            self:PaintLine(self.gridLinePool, false, y, pixel)
        end
    end
end

-- at: in pixels, from the left for a vertical line, else from the bottom.
-- pixel: one pixel in ui units
function AlignmentGridMixin:PaintLine(pool, vertical, at, pixel)
    local line = pool:Acquire()
    local offset = at * pixel

    if vertical then
        line:SetPoint('TOPLEFT', self, 'TOPLEFT', offset, 0)
        line:SetPoint('BOTTOMLEFT', self, 'BOTTOMLEFT', offset, 0)
        line:SetWidth(LINE_PIXELS * pixel)
    else
        line:SetPoint('BOTTOMLEFT', self, 'BOTTOMLEFT', 0, offset)
        line:SetPoint('BOTTOMRIGHT', self, 'BOTTOMRIGHT', 0, offset)
        line:SetHeight(LINE_PIXELS * pixel)
    end

    line:Show()
end

function AlignmentGridMixin:ClearLines()
    self.screenLinePool:ReleaseAll()
    self.gridLinePool:ReleaseAll()
end

--------------------------------------------------------------------------------
-- Exports
--------------------------------------------------------------------------------

Addon.AlignmentGrid = AlignmentGrid
Addon.AlignmentGridMixin = AlignmentGridMixin

-- for shell.xml: only newer clients' xml can name a mixin on the addon table
DominosConfigModeAlignmentGridMixin = AlignmentGridMixin
