--------------------------------------------------------------------------------
-- Drag Frame
--
-- Allows users to move arounds bars in configuration mode and access bar
-- specific settings
--------------------------------------------------------------------------------

local AddonName, Addon = ...
local L = Addon:GetLocale()

local DragFrame = {}

DragFrame.__index = DragFrame

-- yay bitflags
local function HasFlag(state, flag)
    return bit.band(state, flag) == flag
end

local DRAG_FRAME_STATE = {
    -- default state
    DEFAULT = 0,
    -- a bar that's hidden
    HIDDEN = 1,
    -- a bar that's currently in focus
    FOCUSED = 2,
    -- a bar docked to another bar
    ANCHORED = 4,
    -- a bar in preview mode, so we want to see what the bar will look like
    PREVIEW = 8,
    -- a bar being edited: its menu is open
    SELECTED = 16
}

DragFrame.state = DRAG_FRAME_STATE.DEFAULT

-- a bar on its own, until OverlayUI says otherwise (see SetGroup)
local NO_GROUP = {
    neighbors = {},
    seamNeighbors = {},
    highlighted = false,
    grouped = false,
    host = false
}

DragFrame.group = NO_GROUP

-- drag frame levels
local FRAME_STRATA_LEVELS = {
    BACKGROUND = 1000,
    LOW = 2000,
    MEDIUM = 3000,
    HIGH = 4000,
    FOCUSED = 5000
}

-- hidden bars' drag frames sit below every shown bar's, in the same order.
-- display levels go up to 200, so the layers don't overlap
local GHOST_STRATA_LEVELS = {
    BACKGROUND = 0,
    LOW = 200,
    MEDIUM = 400,
    HIGH = 600
}

-- two tone: a black fill that darkens the bar, and the color in the border.
-- the outline's weight and style carry the state
local FILL_ALPHA = 0.5

-- the host of a docked group (the bar the rest dock to, docked to nothing
-- itself) is tinted, so it stands out over icons and empty space alike
-- #1e5a96
local FILL_HOST_COLOR = CreateColor(0.118, 0.353, 0.588)
local FILL_HOST_ALPHA = 0.45

-- a hidden host's fill, muted like the rest of a ghost
local FILL_GHOST_HOST_ALPHA = 0.2
local FILL_GHOST_HOVERED_ALPHA_OFFSET = -0.1

-- hovered bars lighten, so what's under them shows
local FILL_HOVERED_ALPHA_OFFSET = -0.15

-- r, g, b, a for a bar's fill
local function getFillColor(group, focused, hidden)
    if hidden then
        local r, g, b = FILL_HOST_COLOR:GetRGB()
        local offset = focused and FILL_GHOST_HOVERED_ALPHA_OFFSET or 0

        return r, g, b, FILL_GHOST_HOST_ALPHA + offset
    end

    local offset = focused and FILL_HOVERED_ALPHA_OFFSET or 0

    if group.host then
        local r, g, b = FILL_HOST_COLOR:GetRGB()

        return r, g, b, FILL_HOST_ALPHA + offset
    end

    return 0, 0, 0, FILL_ALPHA + offset
end

-- #6fa3d6
local BORDER = CreateColor(0.435, 0.639, 0.839, 1)
local BORDER_HOVERED = CreateColor(1, 1, 1, 1)

-- loose bars are thinnest. docked groups, host included, a pixel heavier, and
-- hovered another pixel on top
local BORDER_PIXELS = 1
local BORDER_GROUPED_PIXELS = 2
local BORDER_HOVERED_EXTRA_PIXELS = 1

-- the bar being edited shows through, outlined in gold with a glow
local SELECTED_COLOR = CreateColor(1, 0.82, 0, 1)
local SELECTED_GLOW_COLOR = CreateColor(1, 0.82, 0, 0.6)
local SELECTED_BORDER_PIXELS = 2
local SELECTED_GLOW_PIXELS = 6

-- hidden bars are ghosts: they work like shown bars, but dashed, muted gray,
-- and only a host is filled
-- #9a9a9a
local GHOST_BORDER = CreateColor(0.604, 0.604, 0.604, 1)
local DASH_PIXELS = 4
local DASH_GAP_PIXELS = 3

-- other settings
local KEYBOARD_MOVEMENT_INCREMENT = 1
local OPACITY_INCREMENT = 0.05

--------------------------------------------------------------------------------
-- Fonts
--------------------------------------------------------------------------------

local function createFont(name, template)
    local font = CreateFont(AddonName .. name)

    font:CopyFontObject(template)

    return font
end

-- an outline instead of the shadow, for text with no plate behind it
local function createOutlinedFont(name, template)
    local font = createFont(name, template)

    local path, size = font:GetFont()
    font:SetFont(path, size, 'OUTLINE')
    font:SetShadowOffset(0, 0)

    return font
end

-- labels sit on the soft plate, so the template's shadow is enough
local LabelFont = createFont('DragFrameFont', 'GameFontNormal')
local LabelHighlightFont = createFont('DragFrameHighlightFont', 'GameFontHighlight')

-- ghosts have no plate, so outlined. muted gray, white when hovered
local GhostFont = createOutlinedFont('DragFrameGhostFont', 'GameFontDisable')
local GhostHighlightFont = createOutlinedFont('DragFrameGhostHighlightFont', 'GameFontHighlight')

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------

function DragFrame:Create(parent)
    local frame = setmetatable({ }, DragFrame)

    frame:OnLoad(parent)

    return frame
end

function DragFrame:OnLoad(parent)
    -- create the frame
    self.frame  = CreateFrame('Button', nil, parent)
    self.frame:EnableKeyboard(false)
    self.frame:Hide()
    self.frame:RegisterForClicks('AnyUp')
    self.frame:SetFrameStrata('DIALOG')
    self.frame:SetScript('OnKeyDown', function(_, key) self:OnKeyDown(key) end)
    self.frame:SetScript("OnClick", function(_, button) self:OnClick(button) end)
    self.frame:SetScript("OnEnter", function() self:OnEnter() end)
    self.frame:SetScript("OnLeave", function() self:OnLeave() end)
    self.frame:SetScript("OnMouseDown", function(_, button) self:OnMouseDown(button) end)
    self.frame:SetScript("OnMouseUp", function() self:OnMouseUp() end)
    self.frame:SetScript("OnMouseWheel", function(_, delta) self:OnMouseWheel(delta) end)
    self.frame:SetScript("OnSizeChanged", function() Addon.OverlayUI:MarkDirty() end)
    self.frame.UpdateTooltip = function() self:UpdateTooltip() end

    self.fill = Addon:CreateCrispTexture(self.frame, 'BACKGROUND', 1)
    self.border = Addon:CreateBorder(self.frame)
    self.dashedBorder = Addon:CreateDashedBorder(self.frame)
    self.glow = Addon:CreateGlow(self.frame)

    -- the bar's name, or for a moment, the result of a change (opacity, etc)
    self.caption = Addon:CreateCaption(self.frame)
end

function DragFrame:OnClick(button)
    if button == 'RightButton' then
        if IsModifierKeyDown() then
            self:SetOwnerShown(not self:IsOwnerShown())
        else
            self:ShowOwnerContextMenu()
        end
    elseif button == 'LeftButton' then
        if IsModifierKeyDown() then
            self:ShowOwnerContextMenu()
        end
    elseif button == 'MiddleButton' then
        self:SetOwnerShown(not self:IsOwnerShown())
    end

    -- hiding a bar can hide the bars docked to it too
    Addon.OverlayUI:MarkDirty()
end

function DragFrame:OnEnter()
    self:AddState(DRAG_FRAME_STATE.FOCUSED)

    -- what's highlighted with it changes
    Addon.OverlayUI:MarkDirty()

    GameTooltip:SetOwner(self.frame, 'ANCHOR_LEFT')

    self:UpdateTooltip()
end

function DragFrame:OnLeave()
    self:RemoveState(DRAG_FRAME_STATE.FOCUSED)
    Addon.OverlayUI:MarkDirty()

    if GameTooltip:GetOwner() == self.frame then
        GameTooltip:Hide()
    end
end

local function IsKeyInSet(key, ...)
    for i = 1, select('#', ...) do
        if key == select(i, ...) then
            return true
        end
    end
end

function DragFrame:OnKeyDown(key)
    local handled = false

    if self:HasState(DRAG_FRAME_STATE.FOCUSED) then
        if IsKeyInSet(key, GetBindingKey('MOVEFORWARD')) then
            self:NudgeFrame(0, KEYBOARD_MOVEMENT_INCREMENT)
            handled = true
        elseif IsKeyInSet(key, GetBindingKey('MOVEBACKWARD')) then
            self:NudgeFrame(0, -KEYBOARD_MOVEMENT_INCREMENT)
            handled = true
        -- Modern keybindings place WASD on strafe left/right. Allow both for movement.
        elseif IsKeyInSet(key, GetBindingKey('STRAFELEFT'), GetBindingKey('TURNLEFT')) then
            self:NudgeFrame(-KEYBOARD_MOVEMENT_INCREMENT, 0)
            handled = true
        elseif IsKeyInSet(key, GetBindingKey('STRAFERIGHT'), GetBindingKey('TURNRIGHT')) then
            self:NudgeFrame(KEYBOARD_MOVEMENT_INCREMENT, 0)
            handled = true
        end
    end

    self.frame:SetPropagateKeyboardInput(not handled)
end

function DragFrame:OnMouseDown(button)
    if button == 'LeftButton' and not IsModifierKeyDown() then
        -- to tell a click from a move when the button comes back up
        self.startLeft = self.owner:GetLeft()
        self.startBottom = self.owner:GetBottom()

        self:SetMoving(true)
    end
end

function DragFrame:OnMouseUp()
    if self.isMoving then
        self:SetMoving(false)
    end
end

function DragFrame:OnMouseWheel(delta)
    self:IncrementOpacity(delta)
end

function DragFrame:OnMovingChanged(isMoving)
    local owner = self.owner
    if not owner then
        return
    end

    if isMoving then
        owner:StartMoving()
        return
    end

    owner:StopMovingOrSizing()

    -- a click that didn't move shouldn't snap or dock the bar. stopping
    -- re-anchors it to its parent though, so put back what it had
    local moved = owner:GetLeft() ~= self.startLeft or owner:GetBottom() ~= self.startBottom

    if not moved then
        if not owner:RestoreAnchor() then
            owner:RestorePosition()
        end

        return
    end

    owner:Stick()
    self:OnOwnerMoved()
end

-- the one step after any move: drag, nudge
function DragFrame:OnOwnerMoved()
    local owner = self.owner

    owner:SaveDockedPositions()
    owner:UpdateWatched()

    -- docking changes other bars' overlays too
    Addon.OverlayUI:MarkDirty()
end

function DragFrame:OnOwnerChanged(owner)
    if not owner then
        self.temporaryText = nil
        self.group = nil
        self.frame:Hide()
        return
    end

    -- OverlayUI replaces it with one that differs from every other bar's
    self.name = owner:GetDisplayName()
    self.shortName = Addon:ShortenName(self.name)

    self:UpdateState()

    -- attach to frame
    self.frame:ClearAllPoints()
    self.frame:SetAllPoints(owner)

    self.frame:Show()
    self:UpdateFrameLevel()
    self:Render()
end

function DragFrame:OnStateChanged()
    self:Render()
    self:UpdateFrameLevel()
end

--------------------------------------------------------------------------------
-- Methods
--------------------------------------------------------------------------------

function DragFrame:SetOwner(owner)
    local oldOwner = self.owner
    if oldOwner ~= owner then
        self.owner = owner
        self:OnOwnerChanged(owner)
    end
end

function DragFrame:SetMoving(isMoving)
    isMoving = isMoving and true

    local wasMoving = self.isMoving and true

    if wasMoving ~= isMoving then
        self.isMoving = isMoving
        self:OnMovingChanged(isMoving)
    end
end

function DragFrame:AddState(value)
    local oldState = self.state
    local newState = bit.bor(self.state, value)

    if oldState ~= newState then
        self.state = newState
        self:OnStateChanged(newState)
    end
end

function DragFrame:RemoveState(value)
    local oldState = self.state
    local newState = bit.band(self.state, bit.bnot(value))

    if oldState ~= newState then
        self.state = newState
        self:OnStateChanged(newState)
    end
end

function DragFrame:ClearState()
    local oldState = self.state
    local newState = 0

    if oldState ~= newState then
        self.state = newState
        self:OnStateChanged(newState)
    end
end

function DragFrame:IsFocused()
    return self:HasState(DRAG_FRAME_STATE.FOCUSED)
end

function DragFrame:IsSelected()
    return self:HasState(DRAG_FRAME_STATE.SELECTED)
end

-- set by OverlayUI from the open menus
function DragFrame:SetSelected(selected)
    if selected then
        self:AddState(DRAG_FRAME_STATE.SELECTED)
    else
        self:RemoveState(DRAG_FRAME_STATE.SELECTED)
    end
end

function DragFrame:HasState(value)
    return HasFlag(self.state, value)
end

function DragFrame:UpdateState()
    if not self.owner then
        self:ClearState()
        return
    end

    if self.owner:IsAnchored() then
        self:AddState(DRAG_FRAME_STATE.ANCHORED)
    else
        self:RemoveState(DRAG_FRAME_STATE.ANCHORED)
    end

    if not self:IsOwnerShown() then
        self:AddState(DRAG_FRAME_STATE.HIDDEN)
    else
        self:RemoveState(DRAG_FRAME_STATE.HIDDEN)
    end
end

function DragFrame:UpdateTooltip()
    local tooltip = _G.GameTooltip

    GameTooltip_SetTitle(tooltip, ('%s %s(%s)%s'):format(self.owner:GetDisplayName(), NORMAL_FONT_COLOR_CODE, self.owner.id, FONT_COLOR_CODE_CLOSE))

    local description = self.owner:GetDescription()
    if description then
        GameTooltip_AddNormalLine(tooltip, description)
    end

    GameTooltip_AddBlankLinesToTooltip(tooltip, 1)

    GameTooltip_AddInstructionLine(tooltip, L.ShowConfig)

    if self:IsOwnerShown() then
        GameTooltip_AddInstructionLine(tooltip, L.HideBar)
    else
        GameTooltip_AddInstructionLine(tooltip, L.ShowBar)
    end

    GameTooltip_AddInstructionLine(tooltip, L.SetAlpha:format(Round(self.owner:GetFrameAlpha() * 100)))

    GameTooltip_AddInstructionLine(tooltip, L.KeyboardMovementTip)

    tooltip:Show()
end

-- visibility
function DragFrame:SetOwnerShown(isShown)
    if not self.owner then
        return
    end

    if isShown then
        self.owner:ShowFrame()
        self:ShowTemporaryText(0.5, L.Shown)
    else
        self.owner:HideFrame()
        self:ShowTemporaryText(0.5, L.Hidden)
    end
end

function DragFrame:IsOwnerShown()
    return self.owner and self.owner:FrameIsShown()
end

-- opacity
function DragFrame:SetOwnerOpacity(opacity)
    if not self.owner then
        return
    end

    self.owner:SetFrameAlpha(opacity)
    self:ShowTemporaryText(0.5, "%s %s", FormatPercentage(opacity, true), OPACITY)
    self:ShowTemporaryPreview(0.5)
end

function DragFrame:GetOwnerOpacity()
    if self.owner then
        return self.owner:GetFrameAlpha()
    end
    return 1
end

function DragFrame:IncrementOpacity(direction)
    if not self.owner then
        return
    end

    local delta = OPACITY_INCREMENT * direction
    local newOpacity = Clamp(self:GetOwnerOpacity() + delta, 0, 1)

    self:SetOwnerOpacity(newOpacity)
end

-- position
function DragFrame:NudgeFrame(dx, dy)
    local f = self.owner

    -- grab all the coordinates we need
    -- frame
    local fl, fb, fw, fh = f:GetScaledRect()
    local fs = f:GetEffectiveScale()

    -- parent (effectively UIParent)
    local _, _, pw, ph = f:GetParent():GetScaledRect()

    -- screen position (for pixel precision)
    local _, sh = GetPhysicalScreenSize()

    -- adjust increments so that they're always in terms of screen pixels
    dx = dx * (ph / sh)
    dy = dy * (ph / sh)

    -- calculate the new coordinates. Ensure that they're within the screen
    local x = Clamp(fl + dx, 0, pw - fw)
    local y = Clamp(fb + dy, 0, ph - fh)

    local wasDocked = f:IsAnchored()

    -- reposition the frame, and save our position again (so that it is)
    -- stored relative to the nearest screen corner
    f:ClearSavedAnchor()
    f:ClearAllPoints()
    f:SetPoint("BOTTOMLEFT", x / fs, y / fs)
    f:SaveRelativePosition()
    f:RestorePosition()

    self:OnOwnerMoved()

    -- report in terms of screen pixels
    if wasDocked then
        self:ShowTemporaryText(0.5, "%s (%d, %d)", L.Undocked, x * (sh / ph), y * (sh / ph))
    else
        self:ShowTemporaryText(0.5, "(%d, %d)", x * (sh / ph), y * (sh / ph))
    end
end

function DragFrame:SetShortName(shortName)
    self.shortName = shortName
    self:Render()
end

-- set by OverlayUI before it renders, as a table of:
-- neighbors: the frames this one merges its outline with
-- seamNeighbors: those it draws the seam for, so each seam is drawn once
-- highlighted: in the hovered bar's group
-- grouped: docked, or docked to, so it gets the heavier outline
-- host: the top of a docked group, docked to nothing itself, so it gets the
-- tinted fill
function DragFrame:SetGroup(group)
    self.group = group
end

-- drawing
function DragFrame:Render()
    if not self.owner then
        return
    end

    local caption = self.caption

    -- hovered, or in the hovered bar's group, so it would move with it. the
    -- outline and fill show that. the label only lights up on the bar under
    -- the cursor
    local hovered = self:HasState(DRAG_FRAME_STATE.FOCUSED)
    local focused = hovered or self.group.highlighted
    local selected = self:IsSelected()
    local hidden = self:HasState(DRAG_FRAME_STATE.HIDDEN)

    self.fill:Hide()
    self.border:Hide()
    self.dashedBorder:Hide()
    self.glow:Hide()

    if selected then
        self:DrawOutline(hidden, SELECTED_BORDER_PIXELS, SELECTED_COLOR)
        self.glow:SetLook(SELECTED_GLOW_PIXELS, SELECTED_GLOW_COLOR)
    else
        self:RenderBar(focused, hidden)
    end

    -- ghosts stay light, so no plate, but feedback ("Hidden") still needs to
    -- read
    caption:SetPlated(not hidden or self.temporaryText ~= nil)

    -- the menu's title names the bar being edited, and a preview is about the
    -- bar, so neither has a label. feedback (opacity, etc) still shows
    if self.temporaryText then
        caption:Show(self.temporaryText, nil, LabelFont)
    elseif selected or self:HasState(DRAG_FRAME_STATE.PREVIEW) then
        caption:Hide()
    elseif hidden then
        caption:Show(self.name, self.shortName, hovered and GhostHighlightFont or GhostFont)
    elseif hovered then
        caption:Show(self.name, self.shortName, LabelHighlightFont)
    else
        caption:Show(self.name, self.shortName, LabelFont)
    end
end

-- solid for a shown bar, dashed for a ghost. returns the thickness in ui units
function DragFrame:DrawOutline(hidden, pixels, color, covered, seams)
    if hidden then
        return self.dashedBorder:SetLook(pixels, DASH_PIXELS, DASH_GAP_PIXELS, color, covered, seams)
    end

    return self.border:SetLook(pixels, color, covered, seams)
end

-- shown bars and ghosts alike. a ghost differs only in its dashed outline, and
-- only a ghost host is filled: the host's hue still shows, while a fill on
-- every ghost would hide that it's hidden
function DragFrame:RenderBar(focused, hidden)
    local group = self.group
    local pixels = group.grouped and BORDER_GROUPED_PIXELS or BORDER_PIXELS
    local borderColor = hidden and GHOST_BORDER or BORDER

    if focused then
        pixels = pixels + BORDER_HOVERED_EXTRA_PIXELS
        borderColor = BORDER_HOVERED
    end

    -- one outline around a docked group: edges other bars touch are left out
    local covered = Addon:GetTouchingSpans(self.frame, group.neighbors)
    local seams = Addon:GetTouchingSpans(self.frame, group.seamNeighbors)
    local borderSize = self:DrawOutline(hidden, pixels, borderColor, covered, seams)

    -- a preview leaves the fill out, so the bar shows as it is
    if self:HasState(DRAG_FRAME_STATE.PREVIEW) then
        return
    end

    if hidden and not group.host then
        return
    end

    -- the fill sits inside the border
    local fill = self.fill

    fill:ClearAllPoints()
    fill:SetPoint('TOPLEFT', borderSize, -borderSize)
    fill:SetPoint('BOTTOMRIGHT', -borderSize, borderSize)
    fill:SetColorTexture(getFillColor(group, focused, hidden))
    fill:Show()
end

-- preview
function DragFrame:ShowTemporaryText(duration, text, ...)
    if select("#", ...) > 0 then
        text = text:format(...)
    end

    self.temporaryText = text
    self._tempTextEndTime = GetTime() + duration

    if not self._hideTempText then
        self._hideTempText = function()
            if self._tempTextEndTime and self._tempTextEndTime <= GetTime() then
                self.temporaryText = nil
                self:Render()
            end
        end
    end

    self:Render()

    _G.C_Timer.After(duration, self._hideTempText)
end

function DragFrame:ShowTemporaryPreview(duration)
    self:AddState(DRAG_FRAME_STATE.PREVIEW)

    self._previewEndTime = GetTime() + duration

    if not self._hidePreview then
        self._hidePreview = function()
            if self._previewEndTime and self._previewEndTime <= GetTime() then
                self:RemoveState(DRAG_FRAME_STATE.PREVIEW)
            end
        end
    end

    _G.C_Timer.After(duration, self._hidePreview)
end

function DragFrame:ShowOwnerContextMenu()
    if not self.owner then
        return
    end

    self.owner:ShowMenu()
end

function DragFrame:UpdateFrameLevel()
    local owner = self.owner
    if not owner then
        return
    end

    local layer = owner:GetDisplayLayer()

    -- hovered and selected bars come forward, so nothing covers them
    if self:HasState(DRAG_FRAME_STATE.FOCUSED) or self:IsSelected() then
        self.frame:SetFrameLevel(FRAME_STRATA_LEVELS.FOCUSED)
    elseif self:HasState(DRAG_FRAME_STATE.HIDDEN) then
        self.frame:SetFrameLevel((GHOST_STRATA_LEVELS[layer] or 0) + owner:GetDisplayLevel())
    else
        self.frame:SetFrameLevel((FRAME_STRATA_LEVELS[layer] or 0) + owner:GetDisplayLevel())
    end
end

--------------------------------------------------------------------------------
-- Exports
--------------------------------------------------------------------------------

Addon.DragFrame = DragFrame
