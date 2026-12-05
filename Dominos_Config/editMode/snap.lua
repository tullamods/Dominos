--------------------------------------------------------------------------------
-- Snap - the alignment grid's lines, and where a moving bar snaps to. the
-- grid drawing and snapping share the lines, so what's drawn is what snaps.
-- everything is in screen pixels, from the screen's bottom left
--
-- rects are tables with left, bottom, width and height
--------------------------------------------------------------------------------

local _, Addon = ...

local Snap = {}

-- how near an edge has to come to a line, or to a bar it sits against, to
-- snap. docking reaches further (see DOCK_TOLERANCE_SCALE)
Snap.TOLERANCE_PIXELS = 8

-- where each point sits on a rect, as fractions of its width and height
local POINT_OFFSETS = {
    TOPLEFT = { 0, 1 },
    TOP = { 0.5, 1 },
    TOPRIGHT = { 1, 1 },
    RIGHT = { 1, 0.5 },
    BOTTOMRIGHT = { 1, 0 },
    BOTTOM = { 0.5, 0 },
    BOTTOMLEFT = { 0, 0 },
    LEFT = { 0, 0.5 },
    CENTER = { 0.5, 0.5 }
}

-- in the order they're tried, so ties keep the first
local POINTS = { 'TOPLEFT', 'TOP', 'TOPRIGHT', 'RIGHT', 'BOTTOMRIGHT', 'BOTTOM', 'BOTTOMLEFT', 'LEFT' }

-- the points on another bar each of the moving bar's points docks to: beside
-- it, lined up with its top, middle or bottom, or above or below it, lined up
-- with its left or right
local DOCK_POINTS = {
    TOPLEFT = { 'TOPRIGHT', 'RIGHT', 'BOTTOMLEFT', 'BOTTOM' },
    TOP = { 'BOTTOM' },
    TOPRIGHT = { 'TOPLEFT', 'LEFT', 'BOTTOMRIGHT', 'BOTTOM' },
    RIGHT = { 'LEFT' },
    BOTTOMRIGHT = { 'BOTTOMLEFT', 'LEFT', 'TOPRIGHT', 'TOP' },
    BOTTOM = { 'TOP' },
    BOTTOMLEFT = { 'BOTTOMRIGHT', 'RIGHT', 'TOPLEFT', 'TOP' },
    LEFT = { 'RIGHT' }
}

local function getPoint(rect, point)
    local offset = POINT_OFFSETS[point]

    return rect.left + rect.width * offset[1], rect.bottom + rect.height * offset[2]
end

--------------------------------------------------------------------------------
-- Lines
--------------------------------------------------------------------------------

-- the grid's line positions, spacing apart and out from the center, filled
-- into xs (vertical lines) and ys (horizontal ones). the center line comes
-- first in each. on an odd size the center is the pixel left of (or below) the
-- middle, so every line is on a whole pixel
function Snap:GetGridLines(width, height, spacing, xs, ys)
    wipe(xs)
    wipe(ys)

    local cx = math.floor(width / 2)
    local cy = math.floor(height / 2)

    tinsert(xs, cx)
    tinsert(ys, cy)

    for x = spacing, cx, spacing do
        tinsert(xs, cx + x)
        tinsert(xs, cx - x)
    end

    for y = spacing, cy, spacing do
        tinsert(ys, cy + y)
        tinsert(ys, cy - y)
    end
end

-- the screen's edges and center, filled into xs and ys
function Snap:GetScreenLines(width, height, xs, ys)
    wipe(xs)
    wipe(ys)

    tinsert(xs, math.floor(width / 2))
    tinsert(xs, 0)
    tinsert(xs, Round(width))

    tinsert(ys, math.floor(height / 2))
    tinsert(ys, 0)
    tinsert(ys, Round(height))
end

--------------------------------------------------------------------------------
-- Solving
--------------------------------------------------------------------------------

local CORNERS = {
    TOPLEFT = true,
    TOPRIGHT = true,
    BOTTOMLEFT = true,
    BOTTOMRIGHT = true
}

-- docking reaches further than lines, so it takes less aim
local DOCK_TOLERANCE_SCALE = 1.5

-- corner to corner docks reach further still, as Edit Mode's do: the
-- tolerance on both axes at once
local CORNER_TOLERANCE_SCALE = math.sqrt(2)

-- the nearest point pairing between the moving rect and another bar, within
-- docking's reach
local function findDock(moving, bars, tolerance)
    local bestDistance = math.huge
    local bestBar
    local bestPoint
    local bestRelPoint

    for _, point in ipairs(POINTS) do
        local x, y = getPoint(moving, point)

        for _, bar in ipairs(bars) do
            for _, relPoint in ipairs(DOCK_POINTS[point]) do
                local relX, relY = getPoint(bar, relPoint)
                local distance = math.sqrt((x - relX) ^ 2 + (y - relY) ^ 2)
                local limit = tolerance * DOCK_TOLERANCE_SCALE

                if CORNERS[point] and CORNERS[relPoint] then
                    limit = limit * CORNER_TOLERANCE_SCALE
                end

                if distance <= limit and distance < bestDistance then
                    bestDistance = distance
                    bestBar = bar
                    bestPoint = point
                    bestRelPoint = relPoint
                end
            end
        end
    end

    return bestBar, bestPoint, bestRelPoint
end

-- how far to move along one axis so an edge or the middle of start, size
-- lands on line, if nearer than best. returns the distance and shift
local function tryLine(start, size, line, best, bestShift)
    for i = 0, 2 do
        local shift = line - (start + size * i / 2)
        local distance = math.abs(shift)

        if distance < best then
            best = distance
            bestShift = shift
        end
    end

    return best, bestShift
end

-- the nearest line within tolerance: the shift to it, and the line
local function findLine(start, size, lines, tolerance)
    local best = math.huge
    local bestShift
    local bestLine

    for _, line in ipairs(lines) do
        local distance, shift = tryLine(start, size, line, best, bestShift)

        if distance < best then
            best = distance
            bestShift = shift
            bestLine = line
        end
    end

    if best <= tolerance then
        return bestShift, bestLine
    end
end

-- whether two spans overlap, touching included
local function overlaps(aStart, aSize, bStart, bSize)
    return aStart <= bStart + bSize and bStart <= aStart + aSize
end

-- per axis, sitting against a bar beside it, as Edit Mode does: an edge on the
-- other bar's facing edge (my left on its right, or my right on its left), for
-- bars overlapping on the other axis. the shift, the line, and the bar.
-- horizontal: along x, otherwise along y
local function findFacingEdge(moving, bars, horizontal, tolerance)
    local best = math.huge
    local bestShift
    local bestLine
    local bestBar

    local start = horizontal and moving.left or moving.bottom
    local size = horizontal and moving.width or moving.height
    local across = horizontal and moving.bottom or moving.left
    local acrossSize = horizontal and moving.height or moving.width

    for _, bar in ipairs(bars) do
        local barStart = horizontal and bar.left or bar.bottom
        local barSize = horizontal and bar.width or bar.height
        local barAcross = horizontal and bar.bottom or bar.left
        local barAcrossSize = horizontal and bar.height or bar.width

        if overlaps(across, acrossSize, barAcross, barAcrossSize) then
            -- after it, then before it
            local afterShift = barStart + barSize - start
            local beforeShift = barStart - (start + size)

            if math.abs(afterShift) < best then
                best = math.abs(afterShift)
                bestShift = afterShift
                bestLine = barStart + barSize
                bestBar = bar
            end

            if math.abs(beforeShift) < best then
                best = math.abs(beforeShift)
                bestShift = beforeShift
                bestLine = barStart
                bestBar = bar
            end
        end
    end

    if best <= tolerance then
        return bestShift, bestLine, bestBar
    end
end

-- where a and b line up along one axis, a guide to draw there
local function findGuide(aStart, aSize, bStart, bSize)
    for i = 0, 2 do
        local a = aStart + aSize * i / 2

        for j = 0, 2 do
            if math.abs(a - (bStart + bSize * j / 2)) < 0.5 then
                return a
            end
        end
    end
end

-- a guide against a bar runs across both, not the whole screen
local function getSpan(aStart, aSize, bStart, bSize)
    return math.min(aStart, bStart), math.max(aStart + aSize, bStart + bSize)
end

-- one axis. a bar beside it, or the screen's edges and center, whichever is
-- nearest, then the grid, even with a grid line nearer. the shift, the line,
-- and the bar, if it's one
local function solveAxis(moving, bars, screenLines, gridLines, horizontal, tolerance)
    local start = horizontal and moving.left or moving.bottom
    local size = horizontal and moving.width or moving.height

    local shift, line, bar = findFacingEdge(moving, bars, horizontal, tolerance)
    local screenShift, screenLine = findLine(start, size, screenLines, tolerance)

    if screenShift and not (shift and math.abs(shift) <= math.abs(screenShift)) then
        shift = screenShift
        line = screenLine
        bar = nil
    end

    if not shift and gridLines then
        shift, line = findLine(start, size, gridLines, tolerance)
    end

    return shift, line, bar
end

-- fills in the guides' spans against the bars they line up with
local function spanGuides(result, moving, xBar, yBar, dockBar)
    xBar = xBar or dockBar
    yBar = yBar or dockBar

    if result.x and xBar then
        local from, to = getSpan(result.bottom, moving.height, xBar.bottom, xBar.height)

        result.xFrom = from
        result.xTo = to
    end

    if result.y and yBar then
        local from, to = getSpan(result.left, moving.width, yBar.left, yBar.width)

        result.yFrom = from
        result.yTo = to
    end
end

-- where a moving rect would snap, without moving anything, so the same answer
-- can be drawn while dragging and applied on drop. docking to a bar comes
-- first. then per axis, sitting against a bar beside it or the screen's edges
-- and center, whichever is nearest, then the grid. snapping to a bar is one
-- axis only, the nearer, so it doesn't pull both ways at once. two lines snap
-- both. bars: other bars' rects, each with its bar. lines: screenXs and
-- screenYs (GetScreenLines), and gridXs and gridYs (GetGridLines) while the
-- grid is shown
--
-- fills result and returns it, or returns nothing when nothing's in reach:
-- left, bottom: where the moving rect would go, in whole pixels
-- relFrame, point, relPoint: the bar it docks to, and how
-- relRect: that bar's rect, from bars
-- x, y: guides to draw, a vertical line at x and a horizontal one at y
-- xFrom, xTo, yFrom, yTo: where a guide against a bar runs. none for a screen
-- or grid line, which runs the whole screen
function Snap:Solve(moving, bars, lines, tolerance, result)
    wipe(result)

    local dockBar, point, relPoint = findDock(moving, bars, tolerance)

    if dockBar then
        local x, y = getPoint(moving, point)
        local relX, relY = getPoint(dockBar, relPoint)

        result.relFrame = dockBar.bar
        result.relRect = dockBar
        result.point = point
        result.relPoint = relPoint
        result.left = Round(moving.left + relX - x)
        result.bottom = Round(moving.bottom + relY - y)
        result.x = findGuide(result.left, moving.width, dockBar.left, dockBar.width)
        result.y = findGuide(result.bottom, moving.height, dockBar.bottom, dockBar.height)

        spanGuides(result, moving, nil, nil, dockBar)

        return result
    end

    local dx, lineX, xBar = solveAxis(moving, bars, lines.screenXs, lines.gridXs, true, tolerance)
    local dy, lineY, yBar = solveAxis(moving, bars, lines.screenYs, lines.gridYs, false, tolerance)

    if not (dx or dy) then
        return
    end

    if dx and dy and (xBar or yBar) then
        if math.abs(dx) <= math.abs(dy) then
            dy = nil
            lineY = nil
            yBar = nil
        else
            dx = nil
            lineX = nil
            xBar = nil
        end
    end

    result.left = Round(moving.left + (dx or 0))
    result.bottom = Round(moving.bottom + (dy or 0))
    result.x = lineX
    result.y = lineY

    spanGuides(result, moving, xBar, yBar)

    return result
end

--------------------------------------------------------------------------------
-- Exports
--------------------------------------------------------------------------------

Addon.Snap = Snap
