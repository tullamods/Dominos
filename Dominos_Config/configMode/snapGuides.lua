--------------------------------------------------------------------------------
-- Snap Guides - what a drag shows (SnapGuides in shell.xml): where the bar
-- would land, the lines it would snap to, and the bar it would dock to. drawn
-- as the cursor moves, outside the shell's refresh
--------------------------------------------------------------------------------

local _, Addon = ...
local ParentAddon = Addon:GetParent()

local GUIDE_PIXELS = 1

-- like Edit Mode's magnetism lines, but softer
local GUIDE_COLOR = CreateColor(1, 0, 0, 0.6)

local TARGET_BORDER_PIXELS = 2
local TARGET_BORDER_COLOR = CreateColor(1, 0, 0, 1)
local NO_SPANS = { TOP = {}, BOTTOM = {}, LEFT = {}, RIGHT = {} }

-- the drag's position reads like feedback on a bar
local FEEDBACK_FONT = 'DominosConfigModeFeedbackFont'

local SnapGuidesMixin = {}

-- Target and Feedback are its children, so they follow its strata and level
function SnapGuidesMixin:OnLoad()
    self:SetFrameStrata(Addon.Style.STRATA)
    self:SetFrameLevel(Addon.Style.SNAP_LEVEL)

    self.verticalGuide = Addon:CreateCrispTexture(self, 'OVERLAY')
    self.verticalGuide:SetColorTexture(GUIDE_COLOR:GetRGBA())

    self.horizontalGuide = Addon:CreateCrispTexture(self, 'OVERLAY')
    self.horizontalGuide:SetColorTexture(GUIDE_COLOR:GetRGBA())

    self.targetBorder = CreateAndInitFromMixin(Addon.SpanBorderMixin, self.Target)
    self.feedbackCaption = CreateAndInitFromMixin(Addon.CaptionMixin, self.Feedback)
end

-- dragged: the bar's snapshot. snap: from Snap:Solve, or nothing. text: where
-- it would land
function SnapGuidesMixin:ShowDrag(dragged, snap, text)
    local feedback = self.Feedback

    feedback:ClearAllPoints()
    feedback:SetAllPoints(dragged.bar)
    self.feedbackCaption:Paint(text, nil, FEEDBACK_FONT, true, dragged.width)

    self:ShowSnap(snap)
    self:Show()
end

-- the overlay hiding keeps this shown, so every way a drag ends calls it
function SnapGuidesMixin:HideDrag()
    self:Hide()
end

-- with no from, it runs the whole screen
local function placeGuide(guide, parent, vertical, at, from, to, pixel)
    guide:ClearAllPoints()

    if vertical then
        if from then
            guide:SetPoint('BOTTOMLEFT', parent, 'BOTTOMLEFT', at * pixel, from * pixel)
            guide:SetHeight((to - from) * pixel)
        else
            guide:SetPoint('TOPLEFT', parent, 'TOPLEFT', at * pixel, 0)
            guide:SetPoint('BOTTOMLEFT', parent, 'BOTTOMLEFT', at * pixel, 0)
        end

        guide:SetWidth(GUIDE_PIXELS * pixel)
    else
        if from then
            guide:SetPoint('BOTTOMLEFT', parent, 'BOTTOMLEFT', from * pixel, at * pixel)
            guide:SetWidth((to - from) * pixel)
        else
            guide:SetPoint('BOTTOMLEFT', parent, 'BOTTOMLEFT', 0, at * pixel)
            guide:SetPoint('BOTTOMRIGHT', parent, 'BOTTOMRIGHT', 0, at * pixel)
        end

        guide:SetHeight(GUIDE_PIXELS * pixel)
    end
end

-- a guide fills the pixels after its position, so one on the screen's right
-- or top edge would sit just off screen. pulled back inside
local function keepOnScreen(at, size)
    return Clamp(at, 0, size - GUIDE_PIXELS)
end

function SnapGuidesMixin:ShowSnap(snap)
    if not snap then
        self.verticalGuide:Hide()
        self.horizontalGuide:Hide()
        self.Target:Hide()
        return
    end

    local pixel = ParentAddon:PixelsToUI(self, 1)
    local width, height = Addon:GetScreenPixelSize()

    if snap.x then
        placeGuide(self.verticalGuide, self, true, keepOnScreen(snap.x, width), snap.xFrom, snap.xTo, pixel)
    end

    if snap.y then
        placeGuide(self.horizontalGuide, self, false, keepOnScreen(snap.y, height), snap.yFrom, snap.yTo, pixel)
    end

    self.verticalGuide:SetShown(snap.x ~= nil)
    self.horizontalGuide:SetShown(snap.y ~= nil)
    self:ShowTarget(snap.relSnapshot)
end

-- only docking outlines the target. lining up with it just gets the guide
function SnapGuidesMixin:ShowTarget(barSnapshot)
    local target = self.Target

    if not barSnapshot then
        target:Hide()
        return
    end

    self.targetBorder:Paint(
        barSnapshot.width,
        barSnapshot.height,
        NO_SPANS,
        NO_SPANS,
        TARGET_BORDER_PIXELS,
        TARGET_BORDER_COLOR,
        not barSnapshot.shown
    )

    target:ClearAllPoints()
    target:SetAllPoints(barSnapshot.bar)
    target:Show()
end

--------------------------------------------------------------------------------
-- Exports
--------------------------------------------------------------------------------

Addon.SnapGuidesMixin = SnapGuidesMixin

-- for shell.xml: only newer clients' xml can name a mixin on the addon table
DominosConfigModeSnapGuidesMixin = SnapGuidesMixin
