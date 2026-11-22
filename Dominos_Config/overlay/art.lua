--------------------------------------------------------------------------------
-- Overlay art - the parts drag frames draw with, sized in screen pixels so
-- they stay crisp at any ui scale
--------------------------------------------------------------------------------

local _, Addon = ...
local L = Addon:GetLocale()

-- the plate behind captions: a dark middle whose edges fade out
local PLATE_COLOR = CreateColor(0, 0, 0, 0.6)
local PLATE_CLEAR = CreateColor(0, 0, 0, 0)
local PLATE_FADE_PIXELS = 6
local PLATE_PADDING_PIXELS = 3

-- one utf-8 character, so localized names don't split mid character
local CHARACTER = '[%z\1-\127\194-\244][\128-\191]*'

--------------------------------------------------------------------------------
-- Pixels
--------------------------------------------------------------------------------

-- screen pixels to the region's ui units
function Addon:PixelsToUI(region, pixels)
    local _, physicalHeight = GetPhysicalScreenSize()

    return pixels * (768 / physicalHeight) / region:GetEffectiveScale()
end

-- snap to whole pixels. mists, tbc, and vanilla lack it
local function roundToPixels(region)
    if region.SetRoundLayoutToNearestPixel then
        region:SetRoundLayoutToNearestPixel(true)
    end
end

function Addon:CreateCrispTexture(parent, layer, subLevel)
    local texture = parent:CreateTexture(nil, layer, nil, subLevel)

    texture:SetSnapToPixelGrid(false)
    texture:SetTexelSnappingBias(0)
    roundToPixels(texture)

    return texture
end

--------------------------------------------------------------------------------
-- Names
--------------------------------------------------------------------------------

-- words short forms leave out, since nearly every bar has them
local SKIPPED_WORDS = {}

for word in L.ShortNameSkippedWords:gmatch('%S+') do
    SKIPPED_WORDS[word:lower()] = true
end

local function getWords(name)
    local words = {}

    for word in name:gmatch('%S+') do
        if not SKIPPED_WORDS[word:lower()] then
            tinsert(words, word)
        end
    end

    -- a name made only of skipped words keeps them
    if #words == 0 then
        for word in name:gmatch('%S+') do
            tinsert(words, word)
        end
    end

    return words
end

local function firstCharacters(word, count)
    local result = ''
    local taken = 0

    for character in word:gmatch(CHARACTER) do
        result = result .. character
        taken = taken + 1

        if taken == count then
            break
        end
    end

    return result
end

-- a number stays whole, so numbered bars stay apart
local function getInitial(word)
    if tonumber(word) then
        return word
    end

    return firstCharacters(word, 1)
end

-- the short forms a name can take, tried in order until one doesn't clash
-- with another bar's:
-- 1. the first two letters ("Pet Bar" -> "Pe")
-- 2. the initials of the first two words ("Action Bar 1" -> "A1")
-- 3. more of the first word ("Act", "Acti", ...)
function Addon:GetShortNames(name)
    local words = getWords(name)
    local first = words[1]
    local shortNames = {}

    local function add(shortName)
        if shortName ~= shortNames[#shortNames] then
            tinsert(shortNames, shortName)
        end
    end

    add(firstCharacters(first, 2))

    if #words > 1 then
        add(getInitial(first) .. getInitial(words[2]))
    end

    local length = select(2, first:gsub(CHARACTER, ''))

    for count = 3, length do
        add(firstCharacters(first, count))
    end

    return shortNames
end

-- a short form for a name too wide for its bar
function Addon:ShortenName(name)
    return self:GetShortNames(name)[1]
end

-- short forms for a set of names, as name -> short. names that clash move on
-- to their next short form, until none do or they run out
function Addon:ShortenNames(names)
    local candidates = {}
    local picks = {}

    for _, name in ipairs(names) do
        candidates[name] = self:GetShortNames(name)
        picks[name] = 1
    end

    while true do
        local counts = {}

        for name, pick in pairs(picks) do
            local shortName = candidates[name][pick]

            counts[shortName] = (counts[shortName] or 0) + 1
        end

        local changed = false

        for name, pick in pairs(picks) do
            local shortName = candidates[name][pick]

            if counts[shortName] > 1 and candidates[name][pick + 1] then
                picks[name] = pick + 1
                changed = true
            end
        end

        if not changed then
            break
        end
    end

    local shortNames = {}

    for name, pick in pairs(picks) do
        shortNames[name] = candidates[name][pick]
    end

    return shortNames
end

--------------------------------------------------------------------------------
-- Touching - where other regions meet a region's edges
--------------------------------------------------------------------------------

-- where each other region touches each of the region's edges, as spans along
-- that edge in the region's units. top and bottom spans run left to right,
-- left and right ones top to bottom. all regions need the same scale
function Addon:GetTouchingSpans(region, others)
    local spans = { TOP = {}, BOTTOM = {}, LEFT = {}, RIGHT = {} }
    local left, bottom, width, height = region:GetRect()

    -- rects resolve a frame after showing
    if not left then
        return spans
    end

    local right = left + width
    local top = bottom + height
    local tolerance = self:PixelsToUI(region, 1)

    for _, other in ipairs(others) do
        local otherLeft, otherBottom, otherWidth, otherHeight = other:GetRect()

        if otherLeft then
            local otherRight = otherLeft + otherWidth
            local otherTop = otherBottom + otherHeight
            local overlapLeft = math.max(left, otherLeft)
            local overlapRight = math.min(right, otherRight)
            local overlapTop = math.min(top, otherTop)
            local overlapBottom = math.max(bottom, otherBottom)

            if overlapRight > overlapLeft then
                if math.abs(otherBottom - top) <= tolerance then
                    tinsert(spans.TOP, { overlapLeft - left, overlapRight - left })
                elseif math.abs(otherTop - bottom) <= tolerance then
                    tinsert(spans.BOTTOM, { overlapLeft - left, overlapRight - left })
                end
            end

            if overlapTop > overlapBottom then
                if math.abs(otherRight - left) <= tolerance then
                    tinsert(spans.LEFT, { top - overlapTop, top - overlapBottom })
                elseif math.abs(otherLeft - right) <= tolerance then
                    tinsert(spans.RIGHT, { top - overlapTop, top - overlapBottom })
                end
            end
        end
    end

    return spans
end

-- the parts of [first, last] that the covered spans don't reach
local function subtractSpans(first, last, covered)
    local sorted = CopyTable(covered)

    table.sort(sorted, function(a, b)
        return a[1] < b[1]
    end)

    local visible = {}
    local cursor = first

    for _, span in ipairs(sorted) do
        if span[1] > cursor then
            tinsert(visible, { cursor, math.min(span[1], last) })
        end

        cursor = math.max(cursor, span[2])
    end

    if cursor < last then
        tinsert(visible, { cursor, last })
    end

    return visible
end

--------------------------------------------------------------------------------
-- Border - edges just inside the parent. in a docked group, the edges other
-- bars touch are left out, so the group reads as one shape
--------------------------------------------------------------------------------

-- a faint line where two bars in a group meet, so they stay distinct without
-- breaking the group's shape
local SEAM_ALPHA = 0.2

local NO_SPANS = { TOP = {}, BOTTOM = {}, LEFT = {}, RIGHT = {} }

local function isCovered(spans, at)
    for _, span in ipairs(spans) do
        if span[1] <= at and at <= span[2] then
            return true
        end
    end

    return false
end

local Border = {}

Border.__index = Border

function Addon:CreateBorder(parent)
    return setmetatable({ parent = parent, segments = {} }, Border)
end

function Border:AcquireSegment(index)
    local segment = self.segments[index]

    if not segment then
        segment = Addon:CreateCrispTexture(self.parent, 'BORDER')
        self.segments[index] = segment
    end

    return segment
end

-- covered: spans other bars touch, left out (see GetTouchingSpans). seams:
-- spans to draw faintly instead. returns the thickness in ui units
function Border:SetLook(pixels, color, covered, seams)
    local parent = self.parent
    local thickness = Addon:PixelsToUI(parent, pixels)
    local width = parent:GetWidth()
    local height = parent:GetHeight()
    local r, g, b, a = color:GetRGBA()
    local count = 0

    covered = covered or NO_SPANS
    seams = seams or NO_SPANS

    local function addSegment(key, from, to, alpha)
        count = count + 1

        local segment = self:AcquireSegment(count)
        segment:ClearAllPoints()

        if key == 'TOP' then
            segment:SetPoint('TOPLEFT', from, 0)
            segment:SetSize(to - from, thickness)
        elseif key == 'BOTTOM' then
            segment:SetPoint('BOTTOMLEFT', from, 0)
            segment:SetSize(to - from, thickness)
        elseif key == 'LEFT' then
            segment:SetPoint('TOPLEFT', 0, -from)
            segment:SetSize(thickness, to - from)
        else
            segment:SetPoint('TOPRIGHT', 0, -from)
            segment:SetSize(thickness, to - from)
        end

        segment:SetColorTexture(r, g, b, alpha)
        segment:Show()
    end

    local function addSpans(key, first, last, spans, alpha)
        for _, span in ipairs(spans) do
            local from = math.max(span[1], first)
            local to = math.min(span[2], last)

            if to > from then
                addSegment(key, from, to, alpha)
            end
        end
    end

    -- the top and bottom run the full width, the sides fit between them. but
    -- where the top or bottom is left out at a corner, the side takes the
    -- corner instead, or there'd be a notch
    local function sideFirst(x)
        if isCovered(covered.TOP, x) then
            return 0
        end

        return thickness
    end

    local function sideLast(x)
        if isCovered(covered.BOTTOM, x) then
            return height
        end

        return height - thickness
    end

    local leftX = thickness / 2
    local rightX = width - thickness / 2

    local edges = {
        { key = 'TOP', first = 0, last = width },
        { key = 'BOTTOM', first = 0, last = width },
        { key = 'LEFT', first = sideFirst(leftX), last = sideLast(leftX) },
        { key = 'RIGHT', first = sideFirst(rightX), last = sideLast(rightX) }
    }

    for _, edge in ipairs(edges) do
        local key = edge.key

        addSpans(key, edge.first, edge.last, subtractSpans(edge.first, edge.last, covered[key]), a)
        addSpans(key, edge.first, edge.last, seams[key], a * SEAM_ALPHA)
    end

    for i = count + 1, #self.segments do
        self.segments[i]:Hide()
    end

    return thickness
end

function Border:Hide()
    for _, segment in ipairs(self.segments) do
        segment:Hide()
    end
end

--------------------------------------------------------------------------------
-- Glow - a soft additive glow just outside the parent, fading out. corners
-- stay empty, so it reads as rounded
--------------------------------------------------------------------------------

local Glow = {}

Glow.__index = Glow

function Addon:CreateGlow(parent)
    local glow = setmetatable({ parent = parent }, Glow)

    for _, side in ipairs({ 'top', 'bottom', 'left', 'right' }) do
        local piece = Addon:CreateCrispTexture(parent, 'BACKGROUND')

        piece:SetColorTexture(1, 1, 1, 1)
        piece:SetBlendMode('ADD')
        piece:Hide()

        glow[side] = piece
    end

    return glow
end

function Glow:SetLook(pixels, color)
    local parent = self.parent
    local size = Addon:PixelsToUI(parent, pixels)
    local solid = color
    local clear = CreateColor(color.r, color.g, color.b, 0)

    self.top:ClearAllPoints()
    self.top:SetPoint('BOTTOMLEFT', parent, 'TOPLEFT')
    self.top:SetPoint('BOTTOMRIGHT', parent, 'TOPRIGHT')
    self.top:SetHeight(size)
    self.top:SetGradient('VERTICAL', solid, clear)

    self.bottom:ClearAllPoints()
    self.bottom:SetPoint('TOPLEFT', parent, 'BOTTOMLEFT')
    self.bottom:SetPoint('TOPRIGHT', parent, 'BOTTOMRIGHT')
    self.bottom:SetHeight(size)
    self.bottom:SetGradient('VERTICAL', clear, solid)

    self.left:ClearAllPoints()
    self.left:SetPoint('TOPRIGHT', parent, 'TOPLEFT')
    self.left:SetPoint('BOTTOMRIGHT', parent, 'BOTTOMLEFT')
    self.left:SetWidth(size)
    self.left:SetGradient('HORIZONTAL', clear, solid)

    self.right:ClearAllPoints()
    self.right:SetPoint('TOPLEFT', parent, 'TOPRIGHT')
    self.right:SetPoint('BOTTOMLEFT', parent, 'BOTTOMRIGHT')
    self.right:SetWidth(size)
    self.right:SetGradient('HORIZONTAL', solid, clear)

    for _, side in ipairs({ 'top', 'bottom', 'left', 'right' }) do
        self[side]:Show()
    end
end

function Glow:Hide()
    for _, side in ipairs({ 'top', 'bottom', 'left', 'right' }) do
        self[side]:Hide()
    end
end

--------------------------------------------------------------------------------
-- Dashed border - dashes just inside the parent, for bars that are hidden
--------------------------------------------------------------------------------

local DashedBorder = {}

DashedBorder.__index = DashedBorder

function Addon:CreateDashedBorder(parent)
    return setmetatable({ parent = parent, dashes = {} }, DashedBorder)
end

function DashedBorder:AcquireDash(index)
    local dash = self.dashes[index]

    if not dash then
        dash = Addon:CreateCrispTexture(self.parent, 'BORDER')
        self.dashes[index] = dash
    end

    return dash
end

-- covered and seams work as they do for Border:SetLook, so a hidden group
-- merges too. returns the thickness in ui units
function DashedBorder:SetLook(pixels, dashPixels, gapPixels, color, covered, seams)
    local parent = self.parent
    local thickness = Addon:PixelsToUI(parent, pixels)
    local dashLength = Addon:PixelsToUI(parent, dashPixels)
    local step = dashLength + Addon:PixelsToUI(parent, gapPixels)
    local width = parent:GetWidth()
    local height = parent:GetHeight()
    local r, g, b, a = color:GetRGBA()
    local count = 0

    covered = covered or NO_SPANS
    seams = seams or NO_SPANS

    local function addDash(key, from, to, alpha)
        count = count + 1

        local dash = self:AcquireDash(count)
        dash:ClearAllPoints()

        if key == 'TOP' then
            dash:SetPoint('TOPLEFT', from, 0)
            dash:SetSize(to - from, thickness)
        elseif key == 'BOTTOM' then
            dash:SetPoint('BOTTOMLEFT', from, 0)
            dash:SetSize(to - from, thickness)
        elseif key == 'LEFT' then
            dash:SetPoint('TOPLEFT', 0, -from)
            dash:SetSize(thickness, to - from)
        else
            dash:SetPoint('TOPRIGHT', 0, -from)
            dash:SetSize(thickness, to - from)
        end

        dash:SetColorTexture(r, g, b, alpha)
        dash:Show()
    end

    -- the dash pattern runs from the edge's start, clipped to each span. the
    -- last dash is cut short at the corner
    local function addDashes(key, length, spans, alpha)
        for _, span in ipairs(spans) do
            for start = 0, length, step do
                local from = math.max(start, span[1])
                local to = math.min(start + dashLength, span[2], length)

                if to > from then
                    addDash(key, from, to, alpha)
                end
            end
        end
    end

    local edges = {
        { key = 'TOP', length = width },
        { key = 'BOTTOM', length = width },
        { key = 'LEFT', length = height },
        { key = 'RIGHT', length = height }
    }

    for _, edge in ipairs(edges) do
        local key = edge.key

        addDashes(key, edge.length, subtractSpans(0, edge.length, covered[key]), a)
        addDashes(key, edge.length, seams[key], a * SEAM_ALPHA)
    end

    for i = count + 1, #self.dashes do
        self.dashes[i]:Hide()
    end

    return thickness
end

function DashedBorder:Hide()
    for _, dash in ipairs(self.dashes) do
        dash:Hide()
    end
end

--------------------------------------------------------------------------------
-- Caption - one line of centered text on a soft plate, that switches to a
-- short form when it doesn't fit the parent
--------------------------------------------------------------------------------

local Caption = {}

Caption.__index = Caption

function Addon:CreateCaption(parent)
    local caption = setmetatable({ parent = parent }, Caption)

    local text = parent:CreateFontString(nil, 'OVERLAY')
    text:SetWordWrap(false)
    text:SetPoint('CENTER')
    caption.text = text

    -- over the fill, under the border. corners stay empty, so it reads round
    local plate = {}

    plate.center = Addon:CreateCrispTexture(parent, 'BACKGROUND', 3)
    plate.center:SetColorTexture(PLATE_COLOR:GetRGBA())

    for _, side in ipairs({ 'top', 'bottom', 'left', 'right' }) do
        plate[side] = Addon:CreateCrispTexture(parent, 'BACKGROUND', 3)
        plate[side]:SetColorTexture(1, 1, 1, 1)
    end

    plate.top:SetGradient('VERTICAL', PLATE_COLOR, PLATE_CLEAR)
    plate.bottom:SetGradient('VERTICAL', PLATE_CLEAR, PLATE_COLOR)
    plate.left:SetGradient('HORIZONTAL', PLATE_CLEAR, PLATE_COLOR)
    plate.right:SetGradient('HORIZONTAL', PLATE_COLOR, PLATE_CLEAR)

    caption.plate = plate
    caption.plated = true

    caption:Hide()

    return caption
end

-- whether the text sits on the plate. on by default
function Caption:SetPlated(plated)
    self.plated = plated
end

function Caption:Show(text, shortText, fontObject)
    local label = self.text
    local padding = Addon:PixelsToUI(self.parent, PLATE_PADDING_PIXELS)
    local fade = Addon:PixelsToUI(self.parent, PLATE_FADE_PIXELS)
    -- zero until the parent's rect resolves. its OnSizeChanged shows it again
    local maxWidth = math.max(0, self.parent:GetWidth() - padding * 2)

    -- measured with the font in place, since outlines widen text
    label:SetFontObject(fontObject)
    label:SetText(text)

    if shortText and label:GetUnboundedStringWidth() > maxWidth then
        label:SetText(shortText)
    end

    -- anything still too wide truncates
    local width = math.min(label:GetUnboundedStringWidth(), maxWidth)
    local height = label:GetStringHeight()

    label:SetWidth(width)
    label:Show()

    local plate = self.plate

    if not self.plated then
        for _, piece in pairs(plate) do
            piece:Hide()
        end

        return
    end

    local center = plate.center

    center:ClearAllPoints()
    center:SetPoint('CENTER', label)
    center:SetSize(width + padding * 2, height + padding * 2)

    plate.top:ClearAllPoints()
    plate.top:SetPoint('BOTTOMLEFT', center, 'TOPLEFT')
    plate.top:SetPoint('BOTTOMRIGHT', center, 'TOPRIGHT')
    plate.top:SetHeight(fade)

    plate.bottom:ClearAllPoints()
    plate.bottom:SetPoint('TOPLEFT', center, 'BOTTOMLEFT')
    plate.bottom:SetPoint('TOPRIGHT', center, 'BOTTOMRIGHT')
    plate.bottom:SetHeight(fade)

    plate.left:ClearAllPoints()
    plate.left:SetPoint('TOPRIGHT', center, 'TOPLEFT')
    plate.left:SetPoint('BOTTOMRIGHT', center, 'BOTTOMLEFT')
    plate.left:SetWidth(fade)

    plate.right:ClearAllPoints()
    plate.right:SetPoint('TOPLEFT', center, 'TOPRIGHT')
    plate.right:SetPoint('BOTTOMLEFT', center, 'BOTTOMRIGHT')
    plate.right:SetWidth(fade)

    for _, piece in pairs(plate) do
        piece:Show()
    end
end

function Caption:Hide()
    self.text:Hide()

    for _, piece in pairs(self.plate) do
        piece:Hide()
    end
end
