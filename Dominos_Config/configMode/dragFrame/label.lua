--------------------------------------------------------------------------------
-- Drag Frame Label - one line of centered text, on a soft plate or not, that
-- switches to a short form when the full one doesn't fit. like the border, it
-- keeps nothing but its widgets: Paint takes everything it draws
--------------------------------------------------------------------------------

local _, Addon = ...
local ParentAddon = Addon:GetParent()

-- the plate: a dark middle whose edges fade out
local PLATE_COLOR = CreateColor(0, 0, 0, 0.6)
local PLATE_CLEAR = CreateColor(0, 0, 0, 0)
local PLATE_FADE_PIXELS = 6
local PLATE_PADDING_PIXELS = 3

local DragFrameLabel = {}

DragFrameLabel.__index = DragFrameLabel

local function setPlateShown(plate, shown)
    for _, piece in pairs(plate) do
        piece:SetShown(shown)
    end
end

function Addon:CreateDragFrameLabel(parent)
    local label = setmetatable({ parent = parent }, DragFrameLabel)

    local text = parent:CreateFontString(nil, 'OVERLAY')
    text:SetWordWrap(false)
    text:SetPoint('CENTER')
    label.fontString = text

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

    -- the fades hang off the middle, so only sizes change on paint
    local center = plate.center

    center:SetPoint('CENTER', text)

    plate.top:SetPoint('BOTTOMLEFT', center, 'TOPLEFT')
    plate.top:SetPoint('BOTTOMRIGHT', center, 'TOPRIGHT')

    plate.bottom:SetPoint('TOPLEFT', center, 'BOTTOMLEFT')
    plate.bottom:SetPoint('TOPRIGHT', center, 'BOTTOMRIGHT')

    plate.left:SetPoint('TOPRIGHT', center, 'TOPLEFT')
    plate.left:SetPoint('BOTTOMRIGHT', center, 'BOTTOMLEFT')

    plate.right:SetPoint('TOPLEFT', center, 'TOPRIGHT')
    plate.right:SetPoint('BOTTOMLEFT', center, 'BOTTOMRIGHT')

    label.plate = plate

    label:Clear()

    return label
end

--------------------------------------------------------------------------------
-- Painting
--------------------------------------------------------------------------------

-- shortText: used when text doesn't fit, if there is one. plated: whether it
-- sits on the plate. width: the bar's, in pixels, from its bar snapshot
function DragFrameLabel:Paint(text, shortText, font, plated, width)
    local fontString = self.fontString
    local pixel = ParentAddon:PixelsToUI(self.parent, 1)
    local padding = PLATE_PADDING_PIXELS * pixel
    local fade = PLATE_FADE_PIXELS * pixel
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

    local plate = self.plate

    setPlateShown(plate, plated)

    if not plated then
        return
    end

    plate.center:SetSize(textWidth + padding * 2, textHeight + padding * 2)
    plate.top:SetHeight(fade)
    plate.bottom:SetHeight(fade)
    plate.left:SetWidth(fade)
    plate.right:SetWidth(fade)
end

function DragFrameLabel:Clear()
    self.fontString:Hide()
    setPlateShown(self.plate, false)
end
