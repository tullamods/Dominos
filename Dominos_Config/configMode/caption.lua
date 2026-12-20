--------------------------------------------------------------------------------
-- Caption - The name or feedback text on a bar
--------------------------------------------------------------------------------

local _, Addon = ...
local ParentAddon = Addon:GetParent()

local BACKING_COLOR = CreateColor(0, 0, 0, 0.6)
local BACKING_CLEAR = CreateColor(0, 0, 0, 0)
local BACKING_FADE_PIXELS = 6
local BACKING_PADDING_PIXELS = 3

-- feedback reads the same on every bar, hidden ones included
local FEEDBACK_FONT = 'DominosConfigModeFeedbackFont'

local CaptionMixin = {}

-- the widest text that fits inside a bar, in ui units
local function getMaxTextWidth(barWidth, pixel)
    return (barWidth - BACKING_PADDING_PIXELS * 2) * pixel
end

local function setBackingShown(backing, shown)
    for _, piece in pairs(backing) do
        piece:SetShown(shown)
    end
end

function CaptionMixin:Init(parent)
    self.parent = parent

    local text = parent:CreateFontString(nil, 'OVERLAY')
    text:SetWordWrap(false)
    self.fontString = text

    -- over the fill, under the border. corners stay empty, so it reads round
    local backing = {}

    backing.center = Addon:CreateCrispTexture(parent, 'BACKGROUND', 3)
    backing.center:SetColorTexture(BACKING_COLOR:GetRGBA())

    for _, side in ipairs({ 'top', 'bottom', 'left', 'right' }) do
        backing[side] = Addon:CreateCrispTexture(parent, 'BACKGROUND', 3)
        backing[side]:SetColorTexture(1, 1, 1, 1)
    end

    backing.top:SetGradient('VERTICAL', BACKING_COLOR, BACKING_CLEAR)
    backing.bottom:SetGradient('VERTICAL', BACKING_CLEAR, BACKING_COLOR)
    backing.left:SetGradient('HORIZONTAL', BACKING_CLEAR, BACKING_COLOR)
    backing.right:SetGradient('HORIZONTAL', BACKING_COLOR, BACKING_CLEAR)

    -- the fades hang off the middle, so only sizes change on paint
    local center = backing.center

    center:SetPoint('CENTER', text)

    backing.top:SetPoint('BOTTOMLEFT', center, 'TOPLEFT')
    backing.top:SetPoint('BOTTOMRIGHT', center, 'TOPRIGHT')

    backing.bottom:SetPoint('TOPLEFT', center, 'BOTTOMLEFT')
    backing.bottom:SetPoint('TOPRIGHT', center, 'BOTTOMRIGHT')

    backing.left:SetPoint('TOPRIGHT', center, 'TOPLEFT')
    backing.left:SetPoint('BOTTOMRIGHT', center, 'BOTTOMLEFT')

    backing.right:SetPoint('TOPLEFT', center, 'TOPRIGHT')
    backing.right:SetPoint('BOTTOMLEFT', center, 'BOTTOMRIGHT')

    self.backing = backing

    self:Clear()
end

--------------------------------------------------------------------------------
-- Painting
--------------------------------------------------------------------------------

-- width: in pixels
function CaptionMixin:Paint(text, shortText, font, backed, width)
    local fontString = self.fontString
    local pixel = ParentAddon:PixelsToUI(self.parent, 1)
    local maxWidth = getMaxTextWidth(width, pixel)

    -- no room on a bar this narrow. SetWidth(0) would lift the limit instead
    if maxWidth <= 0 then
        self:Clear()
        return
    end

    self:SetText(text, font)

    if shortText and fontString:GetUnboundedStringWidth() > maxWidth then
        fontString:SetText(shortText)
    end

    -- anything still too wide truncates
    self:PlaceText(math.min(fontString:GetUnboundedStringWidth(), maxWidth), 'CENTER', 'CENTER', 0, 0)
    self:PaintBacking(backed, pixel)
end

-- small bars can't fit a position, so it can go outside. the rect's in pixels
-- from the screen's bottom left
function CaptionMixin:PaintFeedback(text, left, bottom, width, height)
    local fontString = self.fontString
    local pixel = ParentAddon:PixelsToUI(self.parent, 1)

    self:SetText(text, FEEDBACK_FONT)

    local textWidth = fontString:GetUnboundedStringWidth()
    local point = 'CENTER'
    local relativePoint = 'CENTER'
    local x = 0
    local y = 0

    if textWidth > getMaxTextWidth(width, pixel) then
        -- from the text to the backing's outer edge
        local margin = BACKING_PADDING_PIXELS + BACKING_FADE_PIXELS
        local boxWidth = Round(textWidth / pixel) + margin * 2
        local boxHeight = Round(fontString:GetStringHeight() / pixel) + margin * 2
        local screenWidth, screenHeight = Addon:GetScreenPixelSize()
        local barCenter = left + width / 2
        local boxLeft = Clamp(barCenter - boxWidth / 2, 0, screenWidth - boxWidth)

        x = Round(boxLeft + boxWidth / 2 - barCenter) * pixel

        if bottom + height + boxHeight <= screenHeight then
            point = 'BOTTOM'
            relativePoint = 'TOP'
            y = margin * pixel
        else
            point = 'TOP'
            relativePoint = 'BOTTOM'
            y = -margin * pixel
        end
    end

    self:PlaceText(textWidth, point, relativePoint, x, y)
    self:PaintBacking(true, pixel)
end

function CaptionMixin:Clear()
    self.fontString:Hide()
    setBackingShown(self.backing, false)
end

-- measured with the font in place, since outlines widen text
function CaptionMixin:SetText(text, font)
    local fontString = self.fontString

    fontString:SetFontObject(font)
    fontString:SetText(text)
end

-- in ui units, not pixels
function CaptionMixin:PlaceText(width, point, relativePoint, x, y)
    local fontString = self.fontString

    fontString:ClearAllPoints()
    fontString:SetPoint(point, self.parent, relativePoint, x, y)
    fontString:SetWidth(width)
    fontString:Show()
end

-- pixel: one pixel in ui units
function CaptionMixin:PaintBacking(backed, pixel)
    local backing = self.backing

    setBackingShown(backing, backed)

    if not backed then
        return
    end

    local fontString = self.fontString
    local padding = BACKING_PADDING_PIXELS * pixel
    local fade = BACKING_FADE_PIXELS * pixel

    backing.center:SetSize(fontString:GetWidth() + padding * 2, fontString:GetStringHeight() + padding * 2)
    backing.top:SetHeight(fade)
    backing.bottom:SetHeight(fade)
    backing.left:SetWidth(fade)
    backing.right:SetWidth(fade)
end

--------------------------------------------------------------------------------
-- Exports
--------------------------------------------------------------------------------

Addon.CaptionMixin = CaptionMixin
