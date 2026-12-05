--------------------------------------------------------------------------------
-- frame.lua
-- a custom window like object
--------------------------------------------------------------------------------
local AddonName, Addon = ...
local Frame = Addon:CreateClass('Frame')
local L = LibStub('AceLocale-3.0'):GetLocale(AddonName)

local function fireBarCallback(bar, callback, ...)
    Addon.callbacks:Fire(callback, bar, bar.id, ...)
end

local active = {}
local unused = {}

local function frame_OnSetAlpha(frame, alpha)
    frame:OnSetAlpha(alpha)
end

local function frame_OnSetScale(frame, scale)
    frame:OnSetScale(scale)
end

local frame_UpdateShown = [[
    if self:GetAttribute("state-hidden") then
        self:Hide()
        return
    end

    local isPetBattleUIShown = self:GetAttribute('state-petbattleui') and true
    if isPetBattleUIShown and not self:GetAttribute('state-showinpetbattleui') then
        self:Hide()
        return
    end

    local isOverrideUIShown = self:GetAttribute('state-overrideui') and true
    if isOverrideUIShown and not self:GetAttribute('state-showinoverrideui') then
        self:Hide()
        return
    end

    local requiredState = self:GetAttribute('state-display')
    if requiredState == 'hide' then
        self:Hide()
        return
    end

    local userState = self:GetAttribute('state-userDisplay')
    if userState == 'hide' then
        if self:GetAttribute('state-alpha') then
            self:SetAttribute('state-alpha', nil)
        end

        self:Hide()
        return
    end

    local userAlpha = tonumber(userState)
    if self:GetAttribute('state-alpha') ~= userAlpha then
        self:SetAttribute('state-alpha', userAlpha)
    end

    self:Show()
]]

local frame_CallUpdateShown = 'self:RunAttribute("UpdateShown")'

--------------------------------------------------------------------------------
-- Constructor / Destructor
--------------------------------------------------------------------------------

-- constructor
function Frame:New(id)
    id = tonumber(id) or id

    local frame = self:Restore(id) or self:Create(id)

    frame:LoadSettings()

    if Addon.OverrideController then
        Addon.OverrideController:Add(frame)
    end

    frame:OnAcquire(id)
    active[id] = frame

    -- bars saved as anchored to this one, that loaded before it
    frame:ReattachAnchored()

    fireBarCallback(frame, 'BAR_ACQUIRED')

    return frame
end

function Frame:Create(id)
    local frameName = ('%sFrame%s'):format(AddonName, id)

    local frame = self:Bind(CreateFrame('Frame', frameName, UIParent, 'SecureHandlerStateTemplate'))

    frame:SetClampedToScreen(true)
    frame:SetMovable(true)

    frame.id = id

    frame:SetAttribute('id', id)

    frame:SetAttribute('_onstate-alpha', "self:CallMethod('FadeOut')")
    frame:SetAttribute('_onstate-display', frame_CallUpdateShown)
    frame:SetAttribute('_onstate-hidden', frame_CallUpdateShown)
    frame:SetAttribute('_onstate-overrideui', frame_CallUpdateShown)
    frame:SetAttribute('_onstate-petbattleui', frame_CallUpdateShown)
    frame:SetAttribute('_onstate-showinoverrideui', frame_CallUpdateShown)
    frame:SetAttribute('_onstate-showinpetbattleui', frame_CallUpdateShown)
    frame:SetAttribute('_onstate-userDisplay', frame_CallUpdateShown)

    frame:SetAttribute('UpdateShown', frame_UpdateShown)
    hooksecurefunc(frame, 'SetAlpha', frame_OnSetAlpha)
    hooksecurefunc(frame, 'SetScale', frame_OnSetScale)

    frame:OnCreate(id)

    return frame
end

function Frame:Restore(id)
    local frame = unused[id]

    if frame then
        unused[id] = nil

        frame:OnRestore(id)

        return frame
    end
end

-- destructor
function Frame:Free(deleteSettings)
    active[self.id] = nil

    UnregisterStateDriver(self, 'display')
    UnregisterStateDriver(self, 'userDisplay')

    Addon.FadeManager:Remove(self)

    if Addon.OverrideController then
        Addon.OverrideController:Remove(self)
    end

    -- bars anchored to this one would follow a frame with no position
    self:DetachAnchored()

    self:ClearAllPoints()
    self:SetUserPlaced(false)
    self:Hide()

    self:OnRelease(self.id, deleteSettings)

    unused[self.id] = self

    fireBarCallback(self, 'BAR_RELEASED')
end

--------------------------------------------------------------------------------
-- Lifecycle Hooks/Events
--------------------------------------------------------------------------------

-- called when a frame is acquired from the pool
function Frame:OnAcquire(id)
    if self.OnEnable then
        Addon:Printf('Bar %q called deprecated method OnEnable', id)
        self:OnEnable()
    end
end

-- called when a frame is first created
function Frame:OnCreate(id)
end

-- called when a frame is pulled in from the inactive pool
function Frame:OnRestore(id)
end

-- called when a frame is sent to the inactive pool
function Frame:OnRelease(id, deleteSettings)
    if self.OnFree then
        Addon:Printf('Bar %q called deprecated method OnFree', id)
        self:OnFree()
    end
end

function Frame:OnLoadSettings()
end

function Frame:OnSetAlpha(newAlpha)
end

function Frame:OnSetScale(newScale)
end

--------------------------------------------------------------------------------
-- Initialization
--------------------------------------------------------------------------------

function Frame:LoadSettings()
    -- get defaults must be provided by anything implementing the Frame type
    self.sets = Addon:GetFrameSets(self.id)
        or Addon:SetFrameSets(self.id, self:GetDefaults())

    self:UpdateDisplayLayer()
    self:RestorePosition()
    self:RestoreAnchor()

    if self.sets.hidden then
        self:HideFrame()
    else
        self:ShowFrame()
    end

    self:UpdateDisplayConditions()
    self:UpdateUserDisplayConditions()
    self:ShowInOverrideUI(self:ShowingInOverrideUI())
    self:ShowInPetBattleUI(self:ShowingInPetBattleUI())

    self:OnLoadSettings()
end

--------------------------------------------------------------------------------
-- Layout
--------------------------------------------------------------------------------

function Frame:Layout()
    local width, height = 32, 32
    local paddingW, paddingH = self:GetPadding()

    self:TrySetSize(width + paddingW * 2, height + paddingH * 2)
end

function Frame:TrySetSize(width, height)
    if not InCombatLockdown() then
        self:SetSize(width, height)
        return true
    end

    return false
end

--------------------------------------------------------------------------------
-- Padding
--------------------------------------------------------------------------------

function Frame:SetPadding(width, height)
    width = tonumber(width) or 0
    height = tonumber(height) or width

    self.sets.padW = width ~= 0 and width or nil
    self.sets.padH = height ~= 0 and height or nil

    self:Layout()
end

function Frame:GetPadding()
    local width = self.sets.padW or 0
    local height = self.sets.padH or width

    return width, height
end

--------------------------------------------------------------------------------
-- Scaling
--------------------------------------------------------------------------------

-- scales the frame where it stands: its point's offset is in its own scaled
-- units, so it's adjusted to keep the frame in place
local function setScaleInPlace(frame, scale)
    local oldScale = frame:GetScale() or 1

    if Round(oldScale * 100) == Round(scale * 100) then
        return
    end

    local ratio = 0
    if scale ~= 0 and oldScale ~= 0 then
        ratio = oldScale / scale
    end

    local point, relFrame, relPoint, x, y = frame:GetPoint()

    frame:ClearAllPoints()
    frame:SetScale(scale)

    if point then
        frame:SetPoint(point, relFrame, relPoint, x * ratio, y * ratio)
    end
end

function Frame:SetFrameScale(newScale, scaleAnchored)
    newScale = tonumber(newScale) or 1

    self.sets.scale = newScale

    setScaleInPlace(self, newScale)
    self:SavePlacement()

    if scaleAnchored then
        self:ForAnchored('SetFrameScale', newScale, scaleAnchored)
    end
end

function Frame:GetFrameScale()
    return self.sets.scale or 1
end

--------------------------------------------------------------------------------
-- Opacity
--------------------------------------------------------------------------------

function Frame:SetFrameAlpha(alpha)
    if alpha == 1 then
        self.sets.alpha = nil
    else
        self.sets.alpha = alpha
    end

    self:UpdateAlpha()
end

function Frame:GetFrameAlpha()
    return self.sets.alpha or 1
end

--------------------------------------------------------------------------------
-- Faded Opacity
--------------------------------------------------------------------------------

-- faded opacity (mouse not over the frame)
function Frame:SetFadeMultiplier(alpha)
    alpha = tonumber(alpha) or 1

    if alpha == 1 then
        self.sets.fadeAlpha = nil
    else
        self.sets.fadeAlpha = alpha
    end

    self:UpdateWatched()
    self:UpdateAlpha()
end

function Frame:GetFadeMultiplier()
    return self.sets.fadeAlpha or 1
end

--------------------------------------------------------------------------------
-- Fade In Timing
--------------------------------------------------------------------------------

function Frame:SetFadeInDelay(delay)
    delay = tonumber(delay) or 0
    self.sets.fadeInDelay = delay ~= 0 and delay
    self:UpdateWatched()
end

function Frame:GetFadeInDelay()
    return self.sets.fadeInDelay or 0
end

function Frame:SetFadeInDuration(duration)
    duration = tonumber(duration) or 0.1
    self.sets.fadeInDuration = duration ~= 0.1 and duration
    self:UpdateWatched()
end

function Frame:GetFadeInDuration()
    return self.sets.fadeInDuration or 0.1
end

--------------------------------------------------------------------------------
-- Fade Out Timing
--------------------------------------------------------------------------------

function Frame:SetFadeOutDelay(delay)
    delay = tonumber(delay) or 0
    self.sets.fadeOutDelay = delay ~= 0 and delay
    self:UpdateWatched()
end

function Frame:GetFadeOutDelay()
    return self.sets.fadeOutDelay or 0
end

function Frame:SetFadeOutDuration(duration)
    duration = tonumber(duration) or 0.1
    self.sets.fadeOutDuration = duration ~= 0.1 and duration
    self:UpdateWatched()
end

function Frame:GetFadeOutDuration()
    return self.sets.fadeOutDuration or 0.1
end

--------------------------------------------------------------------------------
-- Mouseover
--------------------------------------------------------------------------------

function Frame:UpdateWatched()
    local watch = self:FrameIsShown()
        and self:GetFadeMultiplier() < 1
        and not (Addon:IsLinkedOpacityEnabled() and self:IsAnchored())

    if watch then
        Addon.FadeManager:Add(self)
    else
        Addon.FadeManager:Remove(self)
    end
end

--------------------------------------------------------------------------------
-- Fade Out Timing
--------------------------------------------------------------------------------

function Frame:UpdateAlpha()
    self:SetAlpha(self:GetExpectedAlpha())

    if Addon:IsLinkedOpacityEnabled() then
        self:ForAnchored('UpdateAlpha')
    end
end

-- returns the opacity value we expect the frame to be at in its current state
function Frame:GetExpectedAlpha()
    -- if this is a docked frame and linked opacity is enabled
    -- then return the expected opacity of the parent frame. the bar it's
    -- attached to, not just saved as: two bars saved as docked to each other
    -- would ask each other forever
    if Addon:IsLinkedOpacityEnabled() then
        local host = self:GetDockHost()
        if host then
            return host:GetExpectedAlpha()
        end
    end

    -- if there's a statealpha value for the frame, then use it
    local alpha = self:GetAttribute('state-alpha')
    if alpha then
        return alpha / 100
    end

    -- if the frame is moused over, then return the frame's normal opacity
    if self:IsFocus() then
        return self:GetFrameAlpha()
    end

    return self:GetFrameAlpha() * self:GetFadeMultiplier()
end

--------------------------------------------------------------------------------
-- Focus Checking
--------------------------------------------------------------------------------

local function isDescendant(frame, ancestor)
    while frame do
        if frame == ancestor then
            return true
        end

        if frame:IsForbidden() then
            return false
        end

        frame = frame:GetParent()
    end

    return false
end

local function isFlyoutFocus(flyout, owner)
    if flyout and flyout:IsVisible() and flyout:IsMouseOver(1, -1, -1, 1) then
        return isDescendant(flyout, owner)
    end

    return false
end

local function isFocus(frame)
    if frame:IsForbidden() then
        return false
    end

    for _, focus in ipairs(GetMouseFoci()) do
        -- not focused on a particular frame, check to see if the mouse is over
        -- either the frame itself, or a flyout owned by the frame
        if focus == WorldFrame then
            if frame:IsMouseOver(1, -1, -1, 1) then
                return true
            end

            if isFlyoutFocus(SpellFlyout, frame) then
                return true
            end
        end

        if isDescendant(focus, frame) then
            return true
        end
    end

    return false
end

function Frame:IsFocus()
    return isFocus(self) or (Addon:IsLinkedOpacityEnabled() and self:IfAnchored('IsFocus'))
end

--------------------------------------------------------------------------------
-- Fading
--------------------------------------------------------------------------------

function Frame:FadeIn()
    self:Fade(self:GetExpectedAlpha(), self:GetFadeInDelay(), self:GetFadeInDuration())
end

function Frame:FadeOut()
    self:Fade(self:GetExpectedAlpha(), self:GetFadeOutDelay(), self:GetFadeOutDuration())
end

function Frame:Fade(targetAlpha, delay, duration)
    Addon:Fade(self, targetAlpha, delay, duration)

    if Addon:IsLinkedOpacityEnabled() then
        self:ForAnchored('Fade', targetAlpha, delay, duration)
    end
end

function Frame:StopFade()
    Addon:StopFade(self)

    if Addon:IsLinkedOpacityEnabled() then
        self:ForAnchored('StopFade')
    end
end

--------------------------------------------------------------------------------
-- Frame Visibility
--------------------------------------------------------------------------------

function Frame:ShowFrame()
    self.sets.hidden = nil

    self:SetAttribute('state-hidden', nil)
    self:UpdateWatched()
    self:UpdateAlpha()

    fireBarCallback(self, 'BAR_VISIBILITY_UPDATED', true)

    if Addon:IsLinkedOpacityEnabled() then
        self:ForAnchored('ShowFrame')
    end
end

function Frame:HideFrame()
    self.sets.hidden = true

    self:SetAttribute('state-hidden', true)
    self:UpdateWatched()
    self:UpdateAlpha()

    fireBarCallback(self, 'BAR_VISIBILITY_UPDATED', false)

    if Addon:IsLinkedOpacityEnabled() then
        self:ForAnchored('HideFrame')
    end
end

function Frame:ToggleFrame()
    if self:FrameIsShown() then
        self:HideFrame()
    else
        self:ShowFrame()
    end
end

function Frame:FrameIsShown()
    return not self.sets.hidden
end

--------------------------------------------------------------------------------
-- Click Through
--------------------------------------------------------------------------------

function Frame:SetClickThrough(enable)
    self.sets.clickThrough = enable and true
    self:UpdateClickThrough()
end

function Frame:GetClickThrough()
    return self.sets.clickThrough
end

function Frame:UpdateClickThrough()
end

--------------------------------------------------------------------------------
-- Display Conditions - Override UI
--------------------------------------------------------------------------------

function Frame:ShowInOverrideUI(enable)
    self.sets.showInOverrideUI = enable and true

    self:SetAttribute('state-showinoverrideui', enable)
end

function Frame:ShowingInOverrideUI()
    return self.sets.showInOverrideUI
end

--------------------------------------------------------------------------------
-- Display Conditions - Pet Battle UI
--------------------------------------------------------------------------------

function Frame:ShowInPetBattleUI(enable)
    self.sets.showInPetBattleUI = enable and true
    self:SetAttribute('state-showinpetbattleui', enable)
end

function Frame:ShowingInPetBattleUI()
    return self.sets.showInPetBattleUI
end

--------------------------------------------------------------------------------
-- Child Frames
-- Just a simple helper for attaching a child element to the bar
--------------------------------------------------------------------------------

function Frame:AttachChild(child)
    -- blizzard managed frames: the ignore flag is only checked when a frame is
    -- added to the manager, but UpdateManagedFrames (UIParent re-shown)
    -- reparents everything already listed, so drop the frame from the list.
    -- (RemoveManagedFrame would run the manager's layout on our stack.)
    -- Done before the early return, as edit mode can re-list an attached frame.
    local managed = child.layoutParent and child.layoutParent.showingFrames
    if managed then
        child.ignoreFramePositionManager = true

        if managed[child] then
            managed[child] = nil

            -- listed frames are faded out when UIParent hides, and only listed
            -- frames are faded back in
            child:SetAlpha(1)
        end
    end

    local _, relativeTo = child:GetPoint()
    if relativeTo == self and child:GetParent() == self then
        return
    end

    -- edit mode systems override SetPoint/ClearAllPoints, so use the base versions
    local clearAllPoints = child.ClearAllPointsBase or child.ClearAllPoints
    local setPoint = child.SetPointBase or child.SetPoint

    child:SetParent(self)
    clearAllPoints(child)
    setPoint(child, 'CENTER', self)
end

--------------------------------------------------------------------------------
-- Display Conditions
--------------------------------------------------------------------------------

function Frame:GetDisplayConditions() end

function Frame:UpdateDisplayConditions()
    if InCombatLockdown() then
        if not self.needsDisplayConditionUpdate then
            self.needsDisplayConditionUpdate = true
            EventUtil.RegisterOnceFrameEventAndCallback("PLAYER_REGEN_ENABLED", function()
                self.needsDisplayConditionUpdate = nil

                -- the frame may have been freed while we were waiting
                if active[self.id] == self then
                    self:UpdateDisplayConditions()
                end
            end)
        end
    else
        local conditions = self:GetDisplayConditions()

        if conditions and conditions ~= '' then
            RegisterStateDriver(self, 'display', conditions)
        else
            UnregisterStateDriver(self, 'display')

            if self:GetAttribute('state-display') then
                self:SetAttribute('state-display', nil)
            end
        end
    end
end

--------------------------------------------------------------------------------
-- Display Conditions - User Set
--------------------------------------------------------------------------------

function Frame:SetUserDisplayConditions(states)
    self.sets.showstates = states
    self:UpdateUserDisplayConditions()
end

function Frame:GetUserDisplayConditions()
    local states = self.sets.showstates

    -- hack to convert [combat] into [combat]show;hide in case a user is using
    -- the old style of showstates
    if states then
        if states:sub(#states) == ']' then
            states = states .. 'show;hide'
            self.sets.showstates = states
        end
    end

    return states
end

function Frame:UpdateUserDisplayConditions()
    local states = self:GetUserDisplayConditions()

    if states and states ~= '' then
        RegisterStateDriver(self, 'userDisplay', states)
    else
        UnregisterStateDriver(self, 'userDisplay')

        if self:GetAttribute('state-userDisplay') then
            self:SetAttribute('state-userDisplay', nil)
        end
    end
end

--------------------------------------------------------------------------------
-- Positioning
--------------------------------------------------------------------------------

function Frame:SavePosition(point, relPoint, x, y)
    if point == nil then
        error('Usage: Frame:SavePosition(point, [relPoint, x, y])', 2)
    end

    if relPoint == point then
        relPoint = nil
    end

    if point == 'CENTER' then
        point = nil
    end

    x = tonumber(x) or 0
    if x == 0 then
        x = nil
    end

    y = tonumber(y) or 0
    if y == 0 then
        y = nil
    end

    local sets = self.sets
    sets.point = point
    sets.relPoint = relPoint
    sets.x = x
    sets.y = y
end

function Frame:GetSavedPosition()
    local sets = self.sets
    local point = sets.point or 'CENTER'
    local relPoint = sets.relPoint or point
    local x = sets.x or 0
    local y = sets.y or 0

    return point, relPoint, x, y
end

function Frame:SaveRelativePosition()
    local point, relPoint, x, y = self:GetRelativePosition()

    self:SavePosition(point, relPoint, x, y)
end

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
local POINTS = { 'TOPLEFT', 'TOP', 'TOPRIGHT', 'RIGHT', 'BOTTOMRIGHT', 'BOTTOM', 'BOTTOMLEFT', 'LEFT', 'CENTER' }

-- the parent points a frame's point can be saved against: its own corner or
-- edge, or the middle
local PARENT_POINTS = {
    TOPLEFT = { 'TOPLEFT', 'TOP', 'LEFT', 'CENTER' },
    TOP = { 'TOP', 'CENTER' },
    TOPRIGHT = { 'TOPRIGHT', 'TOP', 'RIGHT', 'CENTER' },
    RIGHT = { 'RIGHT', 'CENTER' },
    BOTTOMRIGHT = { 'BOTTOMRIGHT', 'BOTTOM', 'RIGHT', 'CENTER' },
    BOTTOM = { 'BOTTOM', 'CENTER' },
    BOTTOMLEFT = { 'BOTTOMLEFT', 'BOTTOM', 'LEFT', 'CENTER' },
    LEFT = { 'LEFT', 'CENTER' },
    CENTER = { 'CENTER' }
}

local function getPointCoords(point, left, bottom, width, height)
    local offset = POINT_OFFSETS[point]

    return left + width * offset[1], bottom + height * offset[2]
end

-- the parent point nearest the frame, and the frame's offset from it in its
-- own units. saving against the nearest corner keeps bars put when the
-- resolution or ui scale changes
function Frame:GetRelativePosition()
    local parent = self:GetParent() or UIParent
    local left, bottom, width, height = self:GetRect()
    local parentLeft, parentBottom, parentWidth, parentHeight = parent:GetRect()

    if not (left and parentLeft) then
        return self:GetSavedPosition()
    end

    -- the frame's rect in its parent's units
    local ratio = self:GetEffectiveScale() / parent:GetEffectiveScale()

    left = left * ratio
    bottom = bottom * ratio
    width = width * ratio
    height = height * ratio

    local bestDistance = math.huge
    local bestPoint
    local bestRelPoint
    local bestX
    local bestY

    for _, point in ipairs(POINTS) do
        local x, y = getPointCoords(point, left, bottom, width, height)

        for _, relPoint in ipairs(PARENT_POINTS[point]) do
            local relX, relY = getPointCoords(relPoint, parentLeft, parentBottom, parentWidth, parentHeight)
            local distance = math.sqrt((x - relX) ^ 2 + (y - relY) ^ 2)

            if distance < bestDistance then
                bestDistance = distance
                bestPoint = point
                bestRelPoint = relPoint
                bestX = x - relX
                bestY = y - relY
            end
        end
    end

    return bestPoint, bestRelPoint, bestX / ratio, bestY / ratio
end

-- sideways for tall bars, otherwise away from the nearest screen edge
function Frame:GetCalculatedFlyoutDirection()
    local width, height = self:GetSize()
    local _, relPoint = self:GetRelativePosition()

    if width < height then
        if relPoint and relPoint:match('RIGHT') then
            return 'LEFT'
        end

        return 'RIGHT'
    end

    if relPoint and relPoint:match('TOP') then
        return 'DOWN'
    end

    return 'UP'
end

function Frame:RestorePosition()
    local point, relPoint, x, y = self:GetSavedPosition()
    local scale = self:GetFrameScale()

    self:ClearAllPoints()
    self:SetScale(scale)
    self:SetPoint(point, self:GetParent() or UIParent, relPoint, x, y)

    --adding this here, as it will be be called by all frames, and Tuller seems to be considering layering to be a form of position now. ~Goranaws
    self:UpdateDisplayLevel()

    return true
end

--------------------------------------------------------------------------------
-- Anchoring
--------------------------------------------------------------------------------

function Frame:SaveAnchor(relFrame, point, relPoint, x, y)
    if relFrame == nil or point == nil then
        error('Usage: Frame:SaveAnchor(relFrame, point, [relPoint, x, y])', 2)
    end

    if relFrame == self then
        error('Cannot anchor to self', 2)
    end

    local relFrameId = relFrame.id
    if relFrameId == nil or Frame:Get(relFrameId) ~= relFrame then
        error('Can only anchor to another bar', 2)
    end

    local anchor = self.sets.anchor
    if not anchor or type(anchor) == "string" then
        anchor = {}
        self.sets.anchor = anchor
    end

    -- purge defaults
    if relPoint == point then
        relPoint = nil
    end

    x = tonumber(x) or 0
    if x == 0 then
        x = nil
    end

    y = tonumber(y) or 0
    if y == 0 then
        y = nil
    end

    anchor.point = point
    anchor.relFrame = relFrameId
    anchor.relFrameGroup = nil
    anchor.relPoint = relPoint
    anchor.x = x
    anchor.y = y

    if not next(anchor) then
        self.sets.anchor = nil
    end
end

-- the old string anchors' ids: point, then relPoint
local LEGACY_ANCHOR_POINTS = {
    BC = { 'TOP', 'BOTTOM' },
    BL = { 'TOPLEFT', 'BOTTOMLEFT' },
    BR = { 'TOPRIGHT', 'BOTTOMRIGHT' },
    LB = { 'BOTTOMRIGHT', 'BOTTOMLEFT' },
    LC = { 'RIGHT', 'LEFT' },
    LT = { 'TOPRIGHT', 'TOPLEFT' },
    RB = { 'BOTTOMLEFT', 'BOTTOMRIGHT' },
    RC = { 'LEFT', 'RIGHT' },
    RT = { 'TOPLEFT', 'TOPRIGHT' },
    TC = { 'BOTTOM', 'TOP' },
    TL = { 'BOTTOMLEFT', 'TOPLEFT' },
    TR = { 'BOTTOMRIGHT', 'TOPRIGHT' }
}

local function getLegacyAnchorPoints(anchorId)
    local points = LEGACY_ANCHOR_POINTS[anchorId]

    if points then
        return points[1], points[2]
    end
end

function Frame:GetSavedAnchor()
    local anchor = self.sets and self.sets.anchor

    if type(anchor) == 'table' then
        local point = anchor.point
        local relFrame
        local relPoint = anchor.relPoint or point
        local x = anchor.x or 0
        local y = anchor.y or 0

        -- anchors to another addon's frames (FlyPaper groups) don't restore
        if anchor.relFrameGroup == nil or anchor.relFrameGroup == AddonName then
            relFrame = Frame:Get(anchor.relFrame)
        end

        return relFrame, point, relPoint, x, y
    end

    -- legacy string based format
    if type(anchor) == 'string' then
        local relFrame = Frame:Get(anchor:sub(1, #anchor - 2))
        local point, relPoint = getLegacyAnchorPoints(anchor:sub(#anchor - 1))
        local x = 0
        local y = 0

        return relFrame, point, relPoint, x, y
    end
end

function Frame:ClearSavedAnchor()
    self.sets.anchor = nil
end

-- whether region is attached to frame, directly or through other regions
local function isDependentOn(region, frame)
    for i = 1, region:GetNumPoints() do
        local _, relativeTo = region:GetPoint(i)

        if relativeTo == frame then
            return true
        end

        if relativeTo and isDependentOn(relativeTo, frame) then
            return true
        end
    end

    return false
end

function Frame:RestoreAnchor()
    local relFrame, point, relPoint, x, y = self:GetSavedAnchor()
    local scale = self:GetFrameScale() or 1

    -- saved anchors can loop (two bars each saved as docked to the other),
    -- and the client refuses that anchor. keep the saved position instead
    if relFrame and isDependentOn(relFrame, self) then
        return false
    end

    if relFrame then
        self:ClearAllPoints()
        self:SetScale(scale)
        self:SetPoint(point, relFrame, relPoint, x, y)
        self:UpdateAlpha()
        return true
    end
end

function Frame:ForAnchored(method, ...)
    for _, frame in pairs(active) do
        if frame:IsAnchoredToFrame(self) then
            frame:MaybeCallMethod(method, ...)
        end
    end
end

function Frame:SaveDockedPositions()
    for _, frame in pairs(active) do
        if frame:IsAnchoredToFrame(self) then
            frame:SaveRelativePosition()
            frame:SaveDockedPositions()
        end
    end
end

function Frame:IfAnchored(method, ...)
    for _, frame in pairs(active) do
        if frame:IsAnchoredToFrame(self) then
            if frame:MaybeCallMethod(method, ...) then
                return true
            end
        end
    end

    return false
end

-- keeps them where they are on screen. their saved anchor stays, so they
-- reattach if this frame comes back
function Frame:DetachAnchored()
    for _, frame in pairs(active) do
        if frame:IsAnchoredToFrame(self) then
            frame:SaveRelativePosition()
            frame:RestorePosition()
        end
    end
end

function Frame:ReattachAnchored()
    for _, frame in pairs(active) do
        if frame ~= self and frame:GetSavedAnchor() == self and not frame:IsAnchoredToFrame(self) then
            frame:RestoreAnchor()
        end
    end
end

-- the bar this one is docked to: the one its saved anchor names, if it's
-- actually attached there. a saved anchor that couldn't be restored (one of a
-- loop, see RestoreAnchor) leaves the bar loose, so it doesn't count. what's
-- attached can't loop, since the client refuses that
function Frame:GetDockHost()
    local relFrame = self:GetSavedAnchor()

    if self:IsAnchoredToFrame(relFrame) then
        return relFrame
    end
end

function Frame:IsAnchored()
    return self:GetDockHost() ~= nil
end

function Frame:IsAnchoredToFrame(frame)
    if frame == nil or frame == self then
        return false
    end

    for i = 1, self:GetNumPoints() do
        local _, relFrame = self:GetPoint(i)
        if frame == relFrame then
            return true
        end
    end

    return false
end

--------------------------------------------------------------------------------
-- Placement - drags, nudges, scaling and typed positions all save through
-- SavePlacement, in whole screen pixels. snapping is worked out in config
-- mode (Dominos_Config/editMode/snap.lua), and handed to Stick
--------------------------------------------------------------------------------

-- a region's rect in screen pixels, from the screen's bottom left
local function getPixelRect(region)
    local left, bottom, width, height = region:GetRect()

    if not left then
        return
    end

    local pixel = Addon:PixelsToUI(region, 1)

    return left / pixel, bottom / pixel, width / pixel, height / pixel
end

function Frame:GetPixelRect()
    return getPixelRect(self)
end

-- the size of what the frame moves within (the screen, for bars on UIParent)
function Frame:GetParentPixelSize()
    local _, _, width, height = getPixelRect(self:GetParent() or UIParent)

    return width or 0, height or 0
end

-- the bar's top left, from the screen's top left, y counting down. what
-- feedback shows
function Frame:GetPixelPosition()
    local left, bottom, _, height = self:GetPixelRect()

    if not left then
        return 0, 0
    end

    local _, parentHeight = self:GetParentPixelSize()

    return Round(left), Round(parentHeight - (bottom + height))
end

-- puts the bar's bottom left at a spot in screen pixels, loose on its parent.
-- not saved, see SavePlacement
function Frame:SetPixelPosition(left, bottom)
    local parent = self:GetParent() or UIParent
    local pixel = Addon:PixelsToUI(self, 1)
    local ratio = parent:GetEffectiveScale() / self:GetEffectiveScale()
    local x = left * pixel - (parent:GetLeft() or 0) * ratio
    local y = bottom * pixel - (parent:GetBottom() or 0) * ratio

    self:ClearAllPoints()
    self:SetPoint('BOTTOMLEFT', parent, 'BOTTOMLEFT', x, y)
end

-- the one way a placement is saved. a loose bar lands on whole screen pixels,
-- saved against the nearest screen corner. a docked one keeps its anchor, with
-- its position saved as the fallback for when the anchor can't be restored.
-- either way, bars docked to it re-save theirs, since they moved too. fires
-- once, for this bar
function Frame:SavePlacement()
    if not self:IsAnchored() then
        local left, bottom = self:GetPixelRect()

        if left then
            self:SetPixelPosition(Round(left), Round(bottom))
        end

        self:SaveRelativePosition()
        self:RestorePosition()
    else
        self:SaveRelativePosition()
    end

    self:SaveDockedPositions()
    self:UpdateWatched()

    -- with linked opacity, a bar that docked or undocked follows a new alpha
    self:UpdateAlpha()

    self:OnPlaced()

    fireBarCallback(self, 'BAR_PLACEMENT_UPDATED')
end

-- after any placement is saved, for bars that lay out by where they are
-- (flyout directions)
function Frame:OnPlaced()
end

-- whether a stale snap can still dock onto relFrame: it's still an active bar,
-- and isn't docked under frame
local function canDockOnto(frame, relFrame)
    return Frame:Get(relFrame.id) == relFrame and not isDependentOn(relFrame, frame)
end

-- where a drag ends. snap is what the bar snaps to, or nil to leave it where
-- it was dropped: { left = pixels, bottom = pixels }, plus relFrame, point
-- and relPoint to dock. it won't dock onto a bar that's been freed or is
-- docked under this one (a stale snap), and lands at left, bottom instead
function Frame:Stick(snap)
    if snap and snap.relFrame and canDockOnto(self, snap.relFrame) then
        self:ClearAllPoints()
        self:SetPoint(snap.point, snap.relFrame, snap.relPoint)
        self:SaveAnchor(snap.relFrame, snap.point, snap.relPoint)
    else
        self:ClearSavedAnchor()

        if snap then
            self:SetPixelPosition(snap.left, snap.bottom)
        end
    end

    self:SavePlacement()
end

-- nudging: a docked bar breaks away from its host, bars docked to this one
-- come along, and it stays on screen. returns whether it was docked
function Frame:MoveByPixels(dx, dy)
    local left, bottom, width, height = self:GetPixelRect()
    if not left then
        return false
    end

    local wasDocked = self:IsAnchored()
    local parentWidth, parentHeight = self:GetParentPixelSize()

    self:ClearSavedAnchor()
    self:SetPixelPosition(
        Clamp(Round(left + dx), 0, math.max(0, math.floor(parentWidth - width))),
        Clamp(Round(bottom + dy), 0, math.max(0, math.floor(parentHeight - height)))
    )
    self:SavePlacement()

    return wasDocked
end

-- typed positions: the bar's top left from the screen's top left, y counting
-- down, as GetPixelPosition gives. never snaps or docks
function Frame:MoveToPixelPosition(x, y)
    local _, _, width, height = self:GetPixelRect()
    if not height then
        return
    end

    local parentWidth, parentHeight = self:GetParentPixelSize()

    x = Clamp(Round(x), 0, math.max(0, math.floor(parentWidth - width)))
    y = Clamp(Round(y), 0, math.max(0, math.floor(parentHeight - height)))

    self:ClearSavedAnchor()
    self:SetPixelPosition(x, Round(parentHeight - y - height))
    self:SavePlacement()
end

-- puts the bar back where it was saved: docked if it was, otherwise its
-- position. for a click that didn't move it
function Frame:RestorePlacement()
    if not self:RestoreAnchor() then
        self:RestorePosition()
    end
end

--------------------------------------------------------------------------------
-- Context Menus
--------------------------------------------------------------------------------

-- the questions the context menu asks about a bar
function Frame:CanClickThrough()
    return false
end

-- bars that only show when the game has something for them to show don't offer
-- show states
function Frame:CanSetShowStates()
    return true
end

function Frame:CanShowInOverrideUI()
    return Addon:IsGameType('standard', 'mists', 'forever')
end

function Frame:CanShowInPetBattleUI()
    return self:CanShowInOverrideUI() and not Addon:IsGameType('forever')
end

Frame.contextMenu = Addon.ContextMenu {
    {
        id = 'General',
        controls = {
            'PaddingSlider',
            'ScaleSlider',
            'OpacitySlider'
        }
    },
    {
        id = 'Visibility',
        controls = {
            {
                type = 'header',
                name = 'ShowStates',
                available = 'CanSetShowStates'
            },
            'ShowPresetDropdown',
            'ShowStatesText',
            {
                type = 'header',
                name = 'MouseoverFading'
            },
            'FadedOpacitySlider',
            'FadeInDelaySlider',
            'FadeInTimeSlider',
            'FadeOutDelaySlider',
            'FadeOutTimeSlider'
        }
    },
    {
        id = 'Advanced',
        controls = {
            'BehaviorHeader',
            'ClickThroughCheck',
            'ShowInOverrideUICheck',
            'ShowInPetBattleUICheck',
            'DrawOrderHeader',
            'FrameStrataDropdown',
            'FrameLevelSlider'
        }
    }
}

function Frame:ShowMenu()
    Addon:ShowContextMenu(self)
end

--------------------------------------------------------------------------------
-- Display Information
--------------------------------------------------------------------------------

function Frame:GetDisplayName()
    return L.BarDisplayName:format(tostring(self.id):gsub('^%l', string.upper))
end

function Frame:GetDescription()
    return
end

function Frame:GetDisplayLayer()
    return self.sets.displayLayer or 'MEDIUM'
end

function Frame:SetDisplayLayer(layer)
    self.sets.displayLayer = layer
    self:UpdateDisplayLayer()
end

function Frame:UpdateDisplayLayer()
    local layer = self:GetDisplayLayer()

    self:SetFrameStrata(layer)

    fireBarCallback(self, 'BAR_DISPLAY_LAYER_UPDATED', layer)
end

function Frame:GetDisplayLevel()
    return self.sets.displayLevel or 1
end

function Frame:SetDisplayLevel(level)
    self.sets.displayLevel = tonumber(level) or 0
    self:UpdateDisplayLevel()
end

function Frame:UpdateDisplayLevel()
    local level = self:GetDisplayLevel()

    self:SetFrameLevel(level)

    fireBarCallback(self, 'BAR_DISPLAY_LEVEL_UPDATED', level)
end

--------------------------------------------------------------------------------
-- Metamethods
--------------------------------------------------------------------------------

function Frame:Get(id)
    return active[tonumber(id) or id]
end

function Frame:GetAll()
    return pairs(active)
end

function Frame:CallMethod(method, ...)
    local func = self[method]

    if type(func) == 'function' then
        return func(self, ...)
    else
        error(('Frame %s does not have a method named %q'):format(self.id, method), 2)
    end
end

function Frame:MaybeCallMethod(method, ...)
    local func = self[method]

    if type(func) == 'function' then
        return func(self, ...)
    end
end

function Frame:ForEach(method, ...)
    for _, frame in self:GetAll() do
        frame:MaybeCallMethod(method, ...)
    end
end

function Frame:All(method, ...)
    for _, frame in self:GetAll() do
        local func = self[method]

        if type(func) == 'function' and not func(frame, ...) then
            return false
        end
    end

    return true
end

function Frame:Any(method, ...)
    for _, frame in self:GetAll() do
        local func = self[method]

        if type(func) == 'function' and func(frame, ...) then
            return true
        end
    end

    return false
end

-- takes a frameId, and performs the specified action on that frame
-- this adds two special ids: 'all' for all frames and '<number>-<number>' for
-- a range of IDs
function Frame:ForFrame(id, method, ...)
    if id == 'all' then
        self:ForEach(method, ...)
    else
        local startID, endID = tostring(id):match('(%d+)-(%d+)')

        startID = tonumber(startID)
        endID = tonumber(endID)

        if startID and endID then
            if startID > endID then
                local t = startID
                startID = endID
                endID = t
            end

            for i = startID, endID do
                local f = self:Get(i)
                if f then
                    f:MaybeCallMethod(method, ...)
                end
            end
        else
            local f = self:Get(id)
            if f then
                f:MaybeCallMethod(method, ...)
            end
        end
    end
end

-- exports
Addon.Frame = Frame
