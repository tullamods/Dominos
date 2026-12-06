--------------------------------------------------------------------------------
-- Caption - one line of text centered on a frame, always fitting its width:
-- the short form when the full one doesn't fit, truncated past that. on a
-- soft backing or not, so it reads over icons. made with
-- CreateAndInitFromMixin(CaptionMixin, parent)
--------------------------------------------------------------------------------

local _, Addon = ...
local ParentAddon = Addon:GetParent()

-- the backing: a dark middle whose edges fade out
local BACKING_COLOR = CreateColor(0, 0, 0, 0.6)
local BACKING_CLEAR = CreateColor(0, 0, 0, 0)
local BACKING_FADE_PIXELS = 6
local BACKING_PADDING_PIXELS = 3

local CaptionMixin = {}

local function setBackingShown(backing, shown)
    for _, piece in pairs(backing) do
        piece:SetShown(shown)
    end
end

function CaptionMixin:Init(parent)
    self.parent = parent

    local text = parent:CreateFontString(nil, 'OVERLAY')
    text:SetWordWrap(false)
    text:SetPoint('CENTER')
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

-- font: a font object or its name. width: the bar's, in pixels, from its bar
-- snapshot
function CaptionMixin:Paint(text, shortText, font, backed, width)
    local fontString = self.fontString
    local pixel = ParentAddon:PixelsToUI(self.parent, 1)
    local padding = BACKING_PADDING_PIXELS * pixel
    local fade = BACKING_FADE_PIXELS * pixel
    local maxWidth = width * pixel - padding * 2

    -- no room on a bar this narrow. SetWidth(0) would lift the limit instead
    if maxWidth <= 0 then
        self:Clear()
        return
    end

    -- measured with the font in place, since outlines widen text
    fontString:SetFontObject(font)
    fontString:SetText(text)

    if shortText and fontString:GetUnboundedStringWidth() > maxWidth then
        fontString:SetText(shortText)
    end

    -- anything still too wide truncates
    local textWidth = math.min(fontString:GetUnboundedStringWidth(), maxWidth)
    local textHeight = fontString:GetStringHeight()

    fontString:SetWidth(textWidth)
    fontString:Show()

    local backing = self.backing

    setBackingShown(backing, backed)

    if not backed then
        return
    end

    backing.center:SetSize(textWidth + padding * 2, textHeight + padding * 2)
    backing.top:SetHeight(fade)
    backing.bottom:SetHeight(fade)
    backing.left:SetWidth(fade)
    backing.right:SetWidth(fade)
end

function CaptionMixin:Clear()
    self.fontString:Hide()
    setBackingShown(self.backing, false)
end

--------------------------------------------------------------------------------
-- Exports
--------------------------------------------------------------------------------

Addon.CaptionMixin = CaptionMixin
