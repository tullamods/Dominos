--------------------------------------------------------------------------------
-- Bar Snapshots - each bar as ConfigModeUI's refresh read it (its rect, shown,
-- hovered, selected, previewed, what it's attached to), and what follows from
-- that: docked groups, and where the bars in them touch. Build fills the
-- outputs from the inputs, and keeps nothing between calls
--------------------------------------------------------------------------------

local _, Addon = ...

local BarSnapshots = {}

-- edges this close still touch
local TOLERANCE_PIXELS = 1

--------------------------------------------------------------------------------
-- Spans - where other bars touch a bar's edges
--------------------------------------------------------------------------------

-- spans are flat start, end pairs sorted by start ({ 0, 10, 20, 30 } is 0-10
-- and 20-30), one list per edge, so filling them doesn't allocate. in pixels
-- from the bar's top left: top and bottom run left to right, left and right
-- top to bottom
local function createSpans()
    return { TOP = {}, BOTTOM = {}, LEFT = {}, RIGHT = {} }
end

local function wipeSpans(spans)
    for _, list in pairs(spans) do
        wipe(list)
    end
end

-- sorted by start
local function insertSpan(list, first, last)
    local index = #list + 1

    while index > 1 and list[index - 2] > first do
        list[index] = list[index - 2]
        list[index + 1] = list[index - 1]
        index = index - 2
    end

    list[index] = first
    list[index + 1] = last
end

-- a bar snapshot's sides, or nothing for one that hasn't had a rect yet
local function getSides(barSnapshot)
    if BarSnapshots:HasRect(barSnapshot) then
        local left = barSnapshot.left
        local bottom = barSnapshot.bottom

        return left, left + barSnapshot.width, bottom, bottom + barSnapshot.height
    end
end

-- where other touches barSnapshot's edges, added to spans
local function addTouchingSpans(spans, barSnapshot, other)
    local left, right, bottom, top = getSides(barSnapshot)
    local otherLeft, otherRight, otherBottom, otherTop = getSides(other)

    if not (left and otherLeft) then
        return
    end

    local overlapLeft = math.max(left, otherLeft)
    local overlapRight = math.min(right, otherRight)
    local overlapTop = math.min(top, otherTop)
    local overlapBottom = math.max(bottom, otherBottom)

    if overlapRight > overlapLeft then
        if ApproximatelyEqual(otherBottom, top, TOLERANCE_PIXELS) then
            insertSpan(spans.TOP, overlapLeft - left, overlapRight - left)
        elseif ApproximatelyEqual(otherTop, bottom, TOLERANCE_PIXELS) then
            insertSpan(spans.BOTTOM, overlapLeft - left, overlapRight - left)
        end
    end

    if overlapTop > overlapBottom then
        if ApproximatelyEqual(otherRight, left, TOLERANCE_PIXELS) then
            insertSpan(spans.LEFT, top - overlapTop, top - overlapBottom)
        elseif ApproximatelyEqual(otherLeft, right, TOLERANCE_PIXELS) then
            insertSpan(spans.RIGHT, top - overlapTop, top - overlapBottom)
        end
    end
end

--------------------------------------------------------------------------------
-- Snapshots
--------------------------------------------------------------------------------

-- one per bar, made once and refilled. the caller fills the inputs before
-- Build, which fills the rest
function BarSnapshots:Create()
    return {
        -- the bar, and its rect in pixels from the screen's bottom left, so
        -- bars at different scales line up
        bar = nil,
        left = 0,
        bottom = 0,
        width = 0,
        height = 0,
        -- whether the last refresh got a rect, or kept the one before
        resolved = false,

        shown = true,
        -- its display layer and level, the draw order
        layer = 'LOW',
        level = 1,
        -- the bar snapshot of the bar it's attached to
        host = nil,

        -- copied from the state. only Render reads the last three: feedback
        -- text on the label for a moment, drawn without its fill for a
        -- moment, and dragged (moved, so the guides show where it lands)
        hovered = false,
        selected = false,
        flashText = nil,
        preview = false,
        dragged = false,

        -- filled by Build. lit: the hovered bar, and those docked under it,
        -- so what a drag would move
        lit = false,
        -- docked, or docked to
        grouped = false,
        -- the top of a docked group, docked to nothing itself
        isHost = false,
        -- where the bars its outline merges with touch it, and the part of
        -- that it draws the seam for, so each seam is drawn once
        covered = createSpans(),
        seams = createSpans()
    }
end

-- onto a bar, with no rect until the next refresh reads one. a reused
-- snapshot's is another bar's
function BarSnapshots:Reset(barSnapshot, bar)
    barSnapshot.bar = bar
    barSnapshot.left = 0
    barSnapshot.bottom = 0
    barSnapshot.width = 0
    barSnapshot.height = 0
    barSnapshot.resolved = false
end

-- whether it's had a rect: a bar just made or shown can have none for a frame
-- or two, and one with no size never does. a refresh that gets none keeps the
-- last, so once true, it stays true
function BarSnapshots:HasRect(barSnapshot)
    return barSnapshot.width > 0 and barSnapshot.height > 0
end

-- whether barSnapshot moves with other: other is its host, its host's host...
function BarSnapshots:IsDockedUnder(barSnapshot, other)
    local host = barSnapshot.host

    while host do
        if host == other then
            return true
        end

        host = host.host
    end

    return false
end

--------------------------------------------------------------------------------
-- Building
--------------------------------------------------------------------------------

-- bar snapshot -> the top of the run of bars its outline merges with. scratch,
-- wiped each build
local mergeRoots = {}

-- outlines merge between bars that are both shown or both hidden (ghosts),
-- so a ghost splits a shown group where it sits, and the other way around
local function mergesWithHost(barSnapshot)
    local host = barSnapshot.host

    return host ~= nil and host.shown == barSnapshot.shown
end

-- remembered as it goes, so each bar is walked once
local function findMergeRoot(barSnapshot)
    local root = mergeRoots[barSnapshot]

    if not root then
        root = mergesWithHost(barSnapshot) and findMergeRoot(barSnapshot.host) or barSnapshot
        mergeRoots[barSnapshot] = root
    end

    return root
end

-- a selected bar gets its own full outline, so it's clear which one is
-- edited. lit bars merge apart from the rest of their group
local function outlinesMerge(barSnapshot, other)
    return not (barSnapshot.selected or other.selected)
        and barSnapshot.lit == other.lit
        and findMergeRoot(barSnapshot) == findMergeRoot(other)
end

-- docking counts every bar, shown or hidden, since a hidden host still moves
-- its group. bar snapshots come in a fixed order (ConfigModeUI sorts them by bar
-- id), since the later of two bars draws their seam
function BarSnapshots:Build(barSnapshots)
    local hovered

    wipe(mergeRoots)

    for _, barSnapshot in ipairs(barSnapshots) do
        if barSnapshot.hovered then
            hovered = barSnapshot
        end

        barSnapshot.grouped = false
        wipeSpans(barSnapshot.covered)
        wipeSpans(barSnapshot.seams)
    end

    for _, barSnapshot in ipairs(barSnapshots) do
        local host = barSnapshot.host

        if host then
            barSnapshot.grouped = true
            host.grouped = true
        end

        barSnapshot.lit = hovered ~= nil and (barSnapshot == hovered or self:IsDockedUnder(barSnapshot, hovered))
    end

    for i, barSnapshot in ipairs(barSnapshots) do
        barSnapshot.isHost = barSnapshot.grouped and barSnapshot.host == nil

        -- each pair once
        for j = 1, i - 1 do
            local other = barSnapshots[j]

            if outlinesMerge(barSnapshot, other) then
                addTouchingSpans(barSnapshot.covered, barSnapshot, other)
                addTouchingSpans(other.covered, other, barSnapshot)
                addTouchingSpans(barSnapshot.seams, barSnapshot, other)
            end
        end
    end
end

--------------------------------------------------------------------------------
-- Exports
--------------------------------------------------------------------------------

Addon.BarSnapshots = BarSnapshots
