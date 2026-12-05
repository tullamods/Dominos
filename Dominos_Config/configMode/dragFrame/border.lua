--------------------------------------------------------------------------------
-- Drag Frame Border - a drag frame's outline, left out where docked bars
-- touch it
--------------------------------------------------------------------------------

local AddonName, Addon = ...
local ParentAddon = Addon:GetParent()

local DragFrameBorder = {}

DragFrameBorder.__index = DragFrameBorder

-- spans are flat start, end pairs sorted by start, one list per edge, in
-- pixels from the bar's top left (see barSnapshots.lua). everything here is
-- in pixels until a segment is placed

-- top and bottom spans run left to right, left and right ones top to bottom
local EDGES = {
    TOP = { point = 'TOPLEFT', horizontal = true },
    BOTTOM = { point = 'BOTTOMLEFT', horizontal = true },
    LEFT = { point = 'TOPLEFT', horizontal = false },
    RIGHT = { point = 'TOPRIGHT', horizontal = false }
}

-- the parts of [first, last] the covered spans don't reach
local function subtractSpans(first, last, covered, visible)
    wipe(visible)

    local cursor = first

    for i = 1, #covered, 2 do
        if covered[i] > cursor then
            tinsert(visible, cursor)
            tinsert(visible, math.min(covered[i], last))
        end

        cursor = math.max(cursor, covered[i + 1])
    end

    if cursor < last then
        tinsert(visible, cursor)
        tinsert(visible, last)
    end

    return visible
end

function Addon:CreateDragFrameBorder(parent)
    local border = {
        parent = parent,
        segments = {},

        -- the look being painted, set by Paint. pixel is one screen pixel in
        -- ui units, the rest are pixels
        pixel = 0,
        thickness = 0,
        color = nil,
        dashed = false,
        count = 0
    }

    return setmetatable(border, DragFrameBorder)
end

--------------------------------------------------------------------------------
-- Painting - what's left of each edge, just inside the parent, solid or dashed
--------------------------------------------------------------------------------

-- where two docked bars meet: faint, so the group keeps its shape
local SEAM_ALPHA = 0.2

-- 8x8, columns 0-3 opaque white: 4 on, 4 off, one texel per screen pixel
local DASH_TEXTURE = ('Interface\\AddOns\\%s\\textures\\dash'):format(AddonName)
local DASH_PERIOD_PIXELS = 8
local DASH_ON_PIXELS = 4

-- reused, so painting doesn't allocate
local visibleSpans = {}

local function isCovered(spans, at)
    for i = 1, #spans, 2 do
        if spans[i] <= at and at <= spans[i + 1] then
            return true
        end
    end

    return false
end

-- a side runs between the top and bottom, unless one is left out at its
-- corner, when the side takes the corner instead, or there'd be a notch
local function getSideRange(covered, x, height, thickness)
    local first = thickness
    local last = height - thickness

    if isCovered(covered.TOP, x) then
        first = 0
    end

    if isCovered(covered.BOTTOM, x) then
        last = height
    end

    return first, last
end

-- where another bar covers the rest of an edge, the outline steps. carry the
-- span a border's width into it, to meet that bar's edge. the square is inside
-- this bar, so the two never overlap
local function extendIntoSteps(visible, first, last, thickness)
    for i = 1, #visible, 2 do
        if visible[i] > first then
            visible[i] = math.max(first, visible[i] - thickness)
        end

        if visible[i + 1] < last then
            visible[i + 1] = math.min(last, visible[i + 1] + thickness)
        end
    end
end

local function acquireSegment(border, index)
    local segment = border.segments[index]

    if not segment then
        segment = Addon:CreateCrispTexture(border.parent, 'BORDER')
        border.segments[index] = segment
    end

    return segment
end

-- the one place pixels turn into ui units
local function placeSegment(segment, edge, from, to, thickness, pixel)
    segment:ClearAllPoints()

    if edge.horizontal then
        segment:SetPoint(edge.point, from * pixel, 0)
        segment:SetSize((to - from) * pixel, thickness * pixel)
    else
        segment:SetPoint(edge.point, 0, -from * pixel)
        segment:SetSize(thickness * pixel, (to - from) * pixel)
    end
end

-- fitted so a span starts and ends on a dash, and every corner gets one from
-- both sides. nearest filtering keeps the slight stretch crisp. sides turn the
-- texture
local function paintDashes(segment, edge, from, to)
    local lengthPixels = to - from
    local first = 0
    local last = lengthPixels / DASH_PERIOD_PIXELS

    -- too short for a dash and a gap: one partial dash
    if lengthPixels > DASH_PERIOD_PIXELS then
        local repeats = Round((lengthPixels - DASH_ON_PIXELS) / DASH_PERIOD_PIXELS)

        last = repeats + DASH_ON_PIXELS / DASH_PERIOD_PIXELS
    end

    segment:SetTexture(DASH_TEXTURE, 'REPEAT', 'REPEAT', 'NEAREST')

    if edge.horizontal then
        segment:SetTexCoord(first, last, 0, 1)
    else
        segment:SetTexCoord(first, 0, last, 0, first, 1, last, 1)
    end
end

local function paintSegment(border, edge, from, to, alpha)
    border.count = border.count + 1

    local segment = acquireSegment(border, border.count)
    local r, g, b, a = border.color:GetRGBA()

    placeSegment(segment, edge, from, to, border.thickness, border.pixel)

    -- solid segments get their color from the texture, not the vertex color,
    -- to work around some rendering issues. dashes are white, so tinted
    if border.dashed then
        paintDashes(segment, edge, from, to)
        segment:SetVertexColor(r, g, b, a * alpha)
    else
        segment:SetColorTexture(r, g, b, a * alpha)
        segment:ResetTexCoord()
        segment:SetVertexColor(1, 1, 1, 1)
    end

    segment:Show()
end

local function paintSpans(border, edge, first, last, spans, alpha)
    for i = 1, #spans, 2 do
        local from = Clamp(spans[i], first, last)
        local to = Clamp(spans[i + 1], first, last)

        if to > from then
            paintSegment(border, edge, from, to, alpha)
        end
    end
end

local function paintEdge(border, key, first, last, covered, seams)
    local edge = EDGES[key]
    local visible = subtractSpans(first, last, covered[key], visibleSpans)

    extendIntoSteps(visible, first, last, border.thickness)

    paintSpans(border, edge, first, last, visible, 1)
    paintSpans(border, edge, first, last, seams[key], SEAM_ALPHA)
end

-- width and height: the bar's, from its bar snapshot, never the parent's own
-- rect, which can lag behind the bar's. covered: where the bars it merges with
-- touch it, left out. seams: faint lines where it draws the seam
function DragFrameBorder:Paint(width, height, covered, seams, pixels, color, dashed)
    self.pixel = ParentAddon:PixelsToUI(self.parent, 1)
    self.thickness = pixels
    self.color = color
    self.dashed = dashed
    self.count = 0

    local leftFirst, leftLast = getSideRange(covered, pixels / 2, height, pixels)
    local rightFirst, rightLast = getSideRange(covered, width - pixels / 2, height, pixels)

    paintEdge(self, 'TOP', 0, width, covered, seams)
    paintEdge(self, 'BOTTOM', 0, width, covered, seams)
    paintEdge(self, 'LEFT', leftFirst, leftLast, covered, seams)
    paintEdge(self, 'RIGHT', rightFirst, rightLast, covered, seams)

    for i = self.count + 1, #self.segments do
        self.segments[i]:Hide()
    end
end
