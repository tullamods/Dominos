--------------------------------------------------------------------------------
-- Bar Snapshots - a plain table per bar, holding it as the last refresh read
-- it, so everything drawn or snapped agrees on where bars are. the shell
-- reads each bar's own fields. this works out what depends on the others:
-- docked groups, where outlines merge (Build), and what a drag can snap to
--------------------------------------------------------------------------------

local _, Addon = ...

local BarSnapshots = {}

-- edges this close still touch
local TOLERANCE_PIXELS = 1

--------------------------------------------------------------------------------
-- Spans - where other bars touch a bar's edges
--------------------------------------------------------------------------------

-- flat start, end pairs ({ 0, 10, 20, 30 } is 0-10 and 20-30), so filling
-- them doesn't allocate. in pixels from the bar's top left
local function createSpans()
    return { TOP = {}, BOTTOM = {}, LEFT = {}, RIGHT = {} }
end

local function wipeSpans(spans)
    for _, list in pairs(spans) do
        wipe(list)
    end
end

-- kept sorted by start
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

-- a bar just made or shown can have no rect for a frame or two. once it's
-- had one, it keeps it (see the shell's readBarSnapshot)
local function hasRect(barSnapshot)
    return barSnapshot.width > 0 and barSnapshot.height > 0
end

-- nothing for one that hasn't had a rect yet
local function getSides(barSnapshot)
    if hasRect(barSnapshot) then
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

-- the fields are described in README.md
local function createBarSnapshot(bar, name)
    return {
        bar = bar,
        name = name,
        -- set by CreateAll, as it has to differ from every other bar's
        shortName = nil,

        -- read from the bar. the rect's in pixels, from the screen's bottom
        -- left, so bars at different scales line up
        left = 0,
        bottom = 0,
        width = 0,
        height = 0,
        shown = true,
        strata = 'LOW',
        level = 1,
        host = nil,

        -- copied from the state
        focused = false,
        selected = false,
        feedbackText = nil,
        preview = false,
        dragged = false,

        -- filled by Build
        highlighted = false,
        grouped = false,
        isAnchor = false,
        covered = createSpans(),
        seams = createSpans()
    }
end

-- numbered bars first, in order, then the rest by id
local function compareBarIds(a, b)
    local aId = a.bar.id
    local bId = b.bar.id
    local aNumbered = type(aId) == 'number'

    if aNumbered ~= (type(bId) == 'number') then
        return aNumbered
    end

    if aNumbered then
        return aId < bId
    end

    return tostring(aId) < tostring(bId)
end

-- every bar's, named, by bar id: the stable order Build needs. short names
-- have to differ from every other bar's, so they're worked out together. the
-- only way to make them, made fresh each time config mode shows and when the
-- bar list changes, never reused
function BarSnapshots:CreateAll(bars)
    local barSnapshots = {}
    local names = {}

    for _, bar in ipairs(bars) do
        tinsert(barSnapshots, createBarSnapshot(bar, bar:GetDisplayName()))
    end

    table.sort(barSnapshots, compareBarIds)

    for _, barSnapshot in ipairs(barSnapshots) do
        tinsert(names, barSnapshot.name)
    end

    local shortNames = Addon.ShortNames:Get(names)

    for _, barSnapshot in ipairs(barSnapshots) do
        barSnapshot.shortName = shortNames[barSnapshot.name]
    end

    return barSnapshots
end

-- whether other is its host, its host's host...
local function isDockedUnder(barSnapshot, other)
    local host = barSnapshot.host

    while host do
        if host == other then
            return true
        end

        host = host.host
    end

    return false
end

-- the bar snapshots a drag of dragged can snap to: ones with a rect, other
-- than dragged and the ones docked under it, which move with it
function BarSnapshots:GetDragTargets(barSnapshots, dragged)
    local targets = {}

    for _, barSnapshot in ipairs(barSnapshots) do
        if barSnapshot ~= dragged and hasRect(barSnapshot) and not isDockedUnder(barSnapshot, dragged) then
            tinsert(targets, barSnapshot)
        end
    end

    return targets
end

--------------------------------------------------------------------------------
-- Building
--------------------------------------------------------------------------------

-- bar snapshot -> the top of the run of bars its outline merges with
local mergeRoots = {}

-- a hidden bar splits a shown group where it sits, and the other way around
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

-- a selected bar gets a whole outline, so it's clear which one is edited
local function outlinesMerge(barSnapshot, other)
    return not (barSnapshot.selected or other.selected)
        and barSnapshot.highlighted == other.highlighted
        and findMergeRoot(barSnapshot) == findMergeRoot(other)
end

-- expects CreateAll's order, since the later of two bars draws their seam
function BarSnapshots:Build(barSnapshots)
    local focused

    wipe(mergeRoots)

    for _, barSnapshot in ipairs(barSnapshots) do
        if barSnapshot.focused then
            focused = barSnapshot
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

        barSnapshot.highlighted = focused ~= nil and (barSnapshot == focused or isDockedUnder(barSnapshot, focused))
    end

    for i, barSnapshot in ipairs(barSnapshots) do
        barSnapshot.isAnchor = barSnapshot.grouped and barSnapshot.host == nil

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
