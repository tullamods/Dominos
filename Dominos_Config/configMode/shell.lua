--------------------------------------------------------------------------------
-- Shell - config mode's root frame (DominosConfigMode in shell.xml): the
-- darkened backdrop, a drag frame over each bar, and the state they're drawn
-- from. how it fits together is in README.md
--------------------------------------------------------------------------------

local _, Addon = ...
local ParentAddon = Addon:GetParent()
local L = Addon:GetLocale()

local BACKDROP_COLOR = CreateColor(0, 0, 0, 0.7)

local BACKDROP_FADE_SECONDS = 0.2
local RECT_RETRY_SECONDS = 0.5
local OPACITY_STEP = 0.05
local FEEDBACK_SECONDS = 0.5

-- keys stay on the nudged bar this long, since nudging moves it out from
-- under the cursor
local NUDGE_WINDOW_SECONDS = 1

-- followed only while the overlay's shown, which reads every bar anyway
local BAR_CALLBACK_METHODS = {
    -- an options change, a bar count, the progress bars' one bar mode
    BAR_ACQUIRED = 'MarkBarsChanged',
    BAR_RELEASED = 'MarkBarsChanged',

    -- these fire as bars load, and once per bar when a change reaches a
    -- group, so they only mark dirty
    BAR_DISPLAY_LAYER_UPDATED = 'MarkDirty',
    BAR_DISPLAY_LEVEL_UPDATED = 'MarkDirty',
    BAR_PLACEMENT_UPDATED = 'MarkDirty',
    BAR_VISIBILITY_UPDATED = 'MarkDirty'
}

-- pixel sizes change with these, even when UIParent's size in ui units
-- doesn't (so OnSizeChanged doesn't fire)
local PIXEL_SIZE_EVENTS = {
    'UI_SCALE_CHANGED',
    'DISPLAY_SIZE_CHANGED'
}

local ShellMixin = {}

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------

function ShellMixin:OnLoad()
    -- only the State section's methods (and dragging's, and cycling's) write
    -- it. end times are GetTime()'s
    self.state = {
        hovered = nil,
        -- reused: no bar when nothing's nudged
        nudge = { bar = nil, endTime = 0 },
        -- bar -> true, while its menu is open
        selected = {},
        -- reused: no bar when there's no feedback
        feedback = { bar = nil, text = nil, preview = false, endTime = 0 },
        drag = nil,
        -- only UpdateFocused writes this
        focused = nil
    }

    -- sorted by bar id (see AcquireDragFrames)
    self.activeDragFrames = {}

    -- in the same order as activeDragFrames
    self.barSnapshots = {}
    self.barSnapshotsByBar = {}

    -- Dominos_Config loads on demand, after the first layout has loaded
    self.layoutLoaded = true

    self:LoadBackdrop()

    -- drag frames and the drag's guides. shows and hides at once
    self.Overlay:SetFrameLevel(self.Backdrop:GetFrameLevel() + 1)

    self.nudgeKeys = Addon:CreateNudgeKeys(function(dx, dy)
        self:NudgeBar(self.state.focused, dx, dy)
    end)

    -- at the focused drag frame's level, so it gets keys as early as that
    -- would. a Frame, not a Button, so it doesn't take the mouse
    local keyboardFrame = CreateFrame('Frame', nil, self.Overlay)

    keyboardFrame:SetFrameStrata('DIALOG')
    keyboardFrame:SetFrameLevel(Addon.DragFrame.RAISED_LEVEL)
    keyboardFrame:SetAllPoints()
    keyboardFrame:EnableKeyboard(false)
    keyboardFrame:SetPropagateKeyboardInput(true)
    keyboardFrame:SetScript('OnKeyDown', function(_, key) self:OnKeyDown(key) end)
    keyboardFrame:SetScript('OnKeyUp', function(_, key) self:OnKeyUp(key) end)

    self.keyboardFrame = keyboardFrame

    self.dragFramePool = CreateUnsecuredObjectPool(
        function()
            return Addon.DragFrame:Create(self.Overlay)
        end,
        function(_, dragFrame)
            dragFrame:SetBar(nil)
        end
    )

    self.onRefreshDue = function()
        self:Refresh()
    end

    Addon.Guides:OnLoad(self.Backdrop, self.Overlay)
    Addon.HelpDialog:OnLoad(self.Overlay)

    -- drag frames still call up to the shell, until Input takes their scripts
    Addon.Shell = self

    self:RegisterEvent('PLAYER_REGEN_DISABLED')

    ParentAddon.RegisterCallback(self, 'CONFIG_MODE_ENABLED', 'UpdateShown')
    ParentAddon.RegisterCallback(self, 'CONFIG_MODE_DISABLED', 'UpdateShown')
    ParentAddon.RegisterCallback(self, 'LAYOUT_LOADED')
    ParentAddon.RegisterCallback(self, 'LAYOUT_UNLOADED')
    ParentAddon.RegisterCallback(self, 'CONTEXT_MENU_SHOWN')
    ParentAddon.RegisterCallback(self, 'CONTEXT_MENU_HIDDEN')

    self:UpdateShown()
end

-- darkens the screen, and holds the grid. it's the only thing that fades,
-- so nothing that repaints can go on it (see README.md)
function ShellMixin:LoadBackdrop()
    local backdrop = self.Backdrop
    local bg = backdrop:CreateTexture(nil, 'BACKGROUND')

    bg:SetColorTexture(BACKDROP_COLOR:GetRGBA())
    bg:SetAllPoints(backdrop)

    local backdropFadeIn = backdrop:CreateAnimationGroup()

    local fadeIn = backdropFadeIn:CreateAnimation('Alpha')

    fadeIn:SetFromAlpha(0)
    fadeIn:SetToAlpha(1)
    fadeIn:SetSmoothing('IN')
    fadeIn:SetDuration(BACKDROP_FADE_SECONDS)

    self.backdropFadeIn = backdropFadeIn

    local backdropFadeOut = backdrop:CreateAnimationGroup()

    backdropFadeOut:SetScript('OnFinished', function() backdrop:Hide() end)

    local fadeOut = backdropFadeOut:CreateAnimation('Alpha')

    fadeOut:SetFromAlpha(1)
    fadeOut:SetToAlpha(0)
    fadeOut:SetSmoothing('OUT')
    fadeOut:SetDuration(BACKDROP_FADE_SECONDS)

    self.backdropFadeOut = backdropFadeOut
end

function ShellMixin:OnEvent(event, ...)
    self[event](self, event, ...)
end

function ShellMixin:OnOverlayShow()
    for callback, method in pairs(BAR_CALLBACK_METHODS) do
        ParentAddon.RegisterCallback(self, callback, method)
    end

    for _, event in ipairs(PIXEL_SIZE_EVENTS) do
        self:RegisterEvent(event)
    end

    self.retryUntil = nil
    self:AcquireDragFrames()
    self:MarkDirty()
end

function ShellMixin:OnOverlayHide()
    self:StopInteractions()
    self:ReleaseDragFrames()

    for callback in pairs(BAR_CALLBACK_METHODS) do
        ParentAddon.UnregisterCallback(self, callback)
    end

    for _, event in ipairs(PIXEL_SIZE_EVENTS) do
        self:UnregisterEvent(event)
    end
end

-- only runs while shown, so hiding stops timers and drags alike
function ShellMixin:OnOverlayUpdate()
    local state = self.state
    local now = GetTime()

    if state.feedback.bar and now >= state.feedback.endTime then
        self:HideFeedback()
    end

    if state.nudge.bar and now >= state.nudge.endTime then
        self:StopNudging()
    end

    if self.barsChanged then
        self:RebuildDragFrames()
    end

    if state.drag then
        self:UpdateDrag()
    end
end

function ShellMixin:UI_SCALE_CHANGED()
    self:MarkDirty()
end

function ShellMixin:DISPLAY_SIZE_CHANGED()
    self:MarkDirty()
end

function ShellMixin:CONTEXT_MENU_SHOWN(_, bar)
    self:SetSelected(bar, true)
end

function ShellMixin:CONTEXT_MENU_HIDDEN(_, bar)
    self:SetSelected(bar, false)
end

-- leaves config mode for good, as coming back on its own after combat would
-- be a surprise. fires just before lockdown, while protected calls still
-- work. CONFIG_MODE_DISABLED does the hiding, right away
function ShellMixin:PLAYER_REGEN_DISABLED()
    ParentAddon:SetLock(true)
end

function ShellMixin:LAYOUT_LOADED()
    self.layoutLoaded = true
    self:UpdateShown()
end

function ShellMixin:LAYOUT_UNLOADED()
    self.layoutLoaded = false
    self:UpdateShown()
end

--------------------------------------------------------------------------------
-- Properties
--------------------------------------------------------------------------------

-- the backdrop stays up across a layout unload. drag frames need bars
function ShellMixin:UpdateShown()
    local active = not (ParentAddon:Locked() or InCombatLockdown())

    self.Overlay:SetShown(active and self.layoutLoaded)

    if active then
        self:ShowBackdrop()
    else
        self:HideBackdrop()
    end
end

--------------------------------------------------------------------------------
-- State - anything that writes hovered, nudge or drag ends with UpdateFocused
--------------------------------------------------------------------------------

-- a held key stops, rather than carry on moving another bar
function ShellMixin:UpdateFocused()
    local state = self.state
    local focused = state.drag and state.drag.bar or state.nudge.bar or state.hovered

    if focused == state.focused then
        return
    end

    state.focused = focused
    self.nudgeKeys:Stop()
    self.keyboardFrame:EnableKeyboard(focused ~= nil)
    self:MarkDirty()
end

function ShellMixin:SetHovered(bar)
    self.state.hovered = bar
    self:UpdateFocused()
end

-- a cycle may have already moved hover onto another bar
function ShellMixin:ClearHovered(bar)
    if self.state.hovered == bar then
        self:SetHovered(nil)
    end
end

-- the bar's top left, from the screen's top left
local function getPositionText(bar, undocked)
    local x, y = bar:GetPixelPosition()
    local text = ('(%d, %d)'):format(x, y)

    if undocked then
        return L.Undocked .. ' ' .. text
    end

    return text
end

-- not mid drag, where it would fight StartMoving
function ShellMixin:NudgeBar(bar, dx, dy)
    if not bar or self.state.drag then
        return
    end

    local nudge = self.state.nudge
    local undocked = bar:MoveByPixels(dx, dy)

    self:ShowFeedback(bar, getPositionText(bar, undocked))

    nudge.bar = bar
    nudge.endTime = GetTime() + NUDGE_WINDOW_SECONDS
    self:UpdateFocused()
end

function ShellMixin:StopNudging()
    self.state.nudge.bar = nil
    self:UpdateFocused()
end

-- StopInteractions leaves this alone, as menus close on their own
function ShellMixin:SetSelected(bar, selected)
    self.state.selected[bar] = selected or nil
    self:MarkDirty()
end

-- preview leaves the bar's fill off too, so an opacity change shows
function ShellMixin:ShowFeedback(bar, text, preview)
    local feedback = self.state.feedback

    feedback.bar = bar
    feedback.text = text
    feedback.preview = preview or false
    feedback.endTime = GetTime() + FEEDBACK_SECONDS

    self:MarkDirty()
end

function ShellMixin:HideFeedback()
    local feedback = self.state.feedback

    if feedback.bar then
        feedback.bar = nil
        feedback.text = nil
        self:MarkDirty()
    end
end

-- the drag first, since dropping a bar shows where it landed
function ShellMixin:StopInteractions()
    self:StopDrag()
    self:HideFeedback()
    self:StopNudging()
    self:SetHovered(nil)
end

--------------------------------------------------------------------------------
-- Dragging
--------------------------------------------------------------------------------

-- one drag at a time, so these are shared and reused
local dragTargets = {}
local dragLines = { screenXs = {}, screenYs = {} }
local dragGridXs = {}
local dragGridYs = {}
local dragRect = {}
local dragSnap = {}

local function hasDragMoved(drag)
    local bar = drag.bar

    return bar:GetLeft() ~= drag.startLeft or bar:GetBottom() ~= drag.startBottom
end

local function getDragPositionText(bar, snap)
    if not snap then
        return getPositionText(bar)
    end

    local _, parentHeight = bar:GetParentPixelSize()
    local _, _, _, height = bar:GetPixelRect()

    return ('(%d, %d)'):format(snap.left, Round(parentHeight - (snap.bottom + height)))
end

function ShellMixin:StartDrag(bar)
    if self.state.drag then
        return
    end

    self:GatherDragTargets(bar)

    self.state.drag = {
        bar = bar,
        startLeft = bar:GetLeft(),
        startBottom = bar:GetBottom(),
        moved = false
    }

    -- this updates focus too
    self:StopNudging()

    bar:StartMoving()
end

-- the bar leaves its group on its first real move, not on mouse down, so a
-- click on a docked bar doesn't split it for a frame
function ShellMixin:UpdateDrag()
    local drag = self.state.drag
    local x, y = GetCursorPosition()
    local skipSnap = IsModifiedClick(Addon.DragFrame.SKIP_SNAP_CLICK)

    if x == drag.cursorX and y == drag.cursorY and skipSnap == drag.skipSnap then
        return
    end

    drag.cursorX = x
    drag.cursorY = y
    drag.skipSnap = skipSnap

    if not drag.moved then
        if not hasDragMoved(drag) then
            return
        end

        drag.moved = true
        self:MarkDirty()
    end

    local bar = drag.bar
    local snap = self:GetDragSnap(bar)

    Addon.Guides:ShowDrag(self:GetBarSnapshot(bar), snap, getDragPositionText(bar, snap))
end

-- StopMovingOrSizing re-anchors even a bar that was only clicked, so that
-- one gets its placement back
function ShellMixin:StopDrag()
    local drag = self.state.drag
    if not drag then
        return
    end

    local bar = drag.bar

    Addon.Guides:HideDrag()
    bar:StopMovingOrSizing()

    if hasDragMoved(drag) then
        bar:Place(self:GetDragSnap(bar))
        self:ShowFeedback(bar, getPositionText(bar))
    else
        bar:RestorePlacement()
    end

    self.state.drag = nil
    self:UpdateFocused()
    self:MarkDirty()
end

-- bars docked under the dragged one move with it, so they're never targets
local function isDragTarget(barSnapshot, dragged)
    return barSnapshot ~= dragged
        and Addon.BarSnapshots:HasRect(barSnapshot)
        and not Addon.BarSnapshots:IsDockedUnder(barSnapshot, dragged)
end

-- reads the bars again, as the last refresh may predate a move
function ShellMixin:GatherDragTargets(bar)
    self:ReadBarSnapshots()

    local dragged = self:GetBarSnapshot(bar)

    wipe(dragTargets)

    for _, barSnapshot in ipairs(self.barSnapshots) do
        if isDragTarget(barSnapshot, dragged) then
            tinsert(dragTargets, barSnapshot)
        end
    end

    local width, height = Addon:GetScreenPixelSize()

    Addon.Snap:GetScreenLines(width, height, dragLines.screenXs, dragLines.screenYs)

    if ParentAddon:GetAlignmentGridEnabled() then
        Addon.Snap:GetGridLines(
            width,
            height,
            ParentAddon:GetAlignmentGridSpacing(),
            dragGridXs,
            dragGridYs
        )

        dragLines.gridXs = dragGridXs
        dragLines.gridYs = dragGridYs
    else
        dragLines.gridXs = nil
        dragLines.gridYs = nil
    end
end

function ShellMixin:GetDragSnap(bar)
    if not ParentAddon:Sticky() or IsModifiedClick(Addon.DragFrame.SKIP_SNAP_CLICK) then
        return
    end

    local left, bottom, width, height = bar:GetPixelRect()
    if not left then
        return
    end

    dragRect.left = left
    dragRect.bottom = bottom
    dragRect.width = width
    dragRect.height = height

    return Addon.Snap:Solve(dragRect, dragTargets, dragLines, Addon.Snap.TOLERANCE_PIXELS, dragSnap)
end

--------------------------------------------------------------------------------
-- Bar actions
--------------------------------------------------------------------------------

function ShellMixin:ToggleBarShown(bar)
    if bar:FrameIsShown() then
        bar:HideFrame()
        self:ShowFeedback(bar, L.Hidden)
    else
        bar:ShowFrame()
        self:ShowFeedback(bar, L.Shown)
    end
end

-- direction: 1 or -1
function ShellMixin:StepBarOpacity(bar, direction)
    local opacity = Clamp(bar:GetFrameAlpha() + OPACITY_STEP * direction, 0, 1)

    bar:SetFrameAlpha(opacity)
    self:ShowFeedback(bar, ('%s %s'):format(FormatPercentage(opacity, true), OPACITY), true)
end

function ShellMixin:OpenBarMenu(bar)
    bar:ShowMenu()
end

--------------------------------------------------------------------------------
-- Actions
--------------------------------------------------------------------------------

-- fades in, unless it's in or on its way. a layout load mustn't replay it
function ShellMixin:ShowBackdrop()
    local backdrop = self.Backdrop

    if backdrop:IsShown() and not self.backdropFadeOut:IsPlaying() then
        return
    end

    self.backdropFadeOut:Stop()
    backdrop:Show()
    self.backdropFadeIn:Play()
end

-- fades out, then hides
function ShellMixin:HideBackdrop()
    if not self.Backdrop:IsShown() or self.backdropFadeOut:IsPlaying() then
        return
    end

    self.backdropFadeIn:Stop()
    self.backdropFadeOut:Play()
end

-- one redraw next frame, however many changes come in. one change can touch
-- several bars (docking), so everything's redrawn
function ShellMixin:MarkDirty()
    if self.dirty then
        return
    end

    self.dirty = true
    RunNextFrame(self.onRefreshDue)
end

-- rebuilt on the overlay's next OnUpdate, as this fires partway through a
-- module loading or unloading its bars
function ShellMixin:MarkBarsChanged()
    self.barsChanged = true
end

-- no IsRectValid check: GetRect lays out anything pending, so it'd report a
-- resize GetRect resolves. no rect, or no size, keeps the last one. returns
-- whether it got one
local function readBarSnapshot(barSnapshot)
    local left, bottom, width, height = barSnapshot.bar:GetPixelRect()
    local hasRect = left ~= nil and width > 0 and height > 0

    if hasRect then
        barSnapshot.left = left
        barSnapshot.bottom = bottom
        barSnapshot.width = width
        barSnapshot.height = height
    end

    return hasRect
end

function ShellMixin:Refresh()
    self.dirty = false

    if not self.Overlay:IsShown() then
        return
    end

    local allHaveRects = self:ReadBarSnapshots()

    Addon.BarSnapshots:Build(self.barSnapshots)

    -- the level and fill don't need rects, so render either way
    for _, dragFrame in ipairs(self.activeDragFrames) do
        dragFrame:Render()
    end

    self:RetryIfMissingRects(allHaveRects)
end

-- returns whether every bar had a rect
function ShellMixin:ReadBarSnapshots()
    local barSnapshots = self.barSnapshots
    local state = self.state
    local feedback = state.feedback
    local dragged = state.drag and state.drag.moved and state.drag.bar
    local allHaveRects = true

    for _, barSnapshot in ipairs(barSnapshots) do
        local bar = barSnapshot.bar
        local hasFeedback = feedback.bar == bar

        if not readBarSnapshot(barSnapshot) then
            allHaveRects = false
        end

        barSnapshot.shown = bar:FrameIsShown()
        barSnapshot.strata = bar:GetDisplayLayer()
        barSnapshot.level = bar:GetDisplayLevel()
        barSnapshot.focused = state.focused == bar
        barSnapshot.selected = state.selected[bar] or false
        barSnapshot.feedbackText = hasFeedback and feedback.text or nil
        barSnapshot.preview = hasFeedback and feedback.preview
        barSnapshot.dragged = dragged == bar
    end

    -- GetDockHost, so what's drawn as docked is what placement and linked
    -- opacity treat as docked
    for _, barSnapshot in ipairs(barSnapshots) do
        barSnapshot.host = self:GetBarSnapshot(barSnapshot.bar:GetDockHost())
    end

    -- whatever GetPoint says mid drag
    if dragged then
        self:GetBarSnapshot(dragged).host = nil
    end

    return allHaveRects
end

-- a bar just created or shown can have no rect yet. gives up after a bit, in
-- case one never comes
function ShellMixin:RetryIfMissingRects(allHaveRects)
    if allHaveRects then
        self.retryUntil = nil
        return
    end

    local now = GetTime()

    if not self.retryUntil then
        self.retryUntil = now + RECT_RETRY_SECONDS
    end

    if now < self.retryUntil then
        self:MarkDirty()
    end
end

--------------------------------------------------------------------------------
-- Cycling - reaching covered bars
--------------------------------------------------------------------------------

-- by base level, so raising the focused one doesn't reorder the cycle
local stack = {}

local function compareLevels(a, b)
    return a:GetBaseFrameLevel() > b:GetBaseFrameLevel()
end

function ShellMixin:GetDragFramesUnderCursor()
    wipe(stack)

    for _, dragFrame in ipairs(self.activeDragFrames) do
        if dragFrame.frame:IsShown() and dragFrame.frame:IsMouseOver() then
            tinsert(stack, dragFrame)
        end
    end

    table.sort(stack, compareLevels)

    return stack
end

function ShellMixin:CountDragFramesUnderCursor()
    return #self:GetDragFramesUnderCursor()
end

-- not mid drag, which keeps focus on the dragged bar
function ShellMixin:CycleBarsUnderCursor(delta)
    if self.state.drag then
        return
    end

    local dragFrames = self:GetDragFramesUnderCursor()
    local count = #dragFrames

    if count < 2 then
        return
    end

    local index = 1

    for i, dragFrame in ipairs(dragFrames) do
        if dragFrame.bar == self.state.focused then
            index = i
            break
        end
    end

    local step = delta < 0 and 1 or -1
    local nextDragFrame = dragFrames[(index - 1 + step) % count + 1]

    -- StopNudging updates focus
    self.state.hovered = nextDragFrame.bar
    self:StopNudging()

    nextDragFrame:ShowTooltip()
end

--------------------------------------------------------------------------------
-- Keyboard
--------------------------------------------------------------------------------

-- the keys it doesn't use pass through
function ShellMixin:OnKeyDown(key)
    self.keyboardFrame:SetPropagateKeyboardInput(not self.nudgeKeys:KeyDown(key))
end

-- key ups always pass through, or the game could miss one for a key it saw
-- go down (say, walking before hovering a bar) and keep moving
function ShellMixin:OnKeyUp(key)
    self.keyboardFrame:SetPropagateKeyboardInput(true)
    self.nudgeKeys:KeyUp(key)
end

--------------------------------------------------------------------------------
-- Drag frames - one per bar, pooled
--------------------------------------------------------------------------------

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

function ShellMixin:AcquireDragFrames()
    local activeDragFrames = self.activeDragFrames

    for _, bar in ParentAddon.Frame:GetAll() do
        local dragFrame = self.dragFramePool:Acquire()

        dragFrame:SetBar(bar)
        tinsert(activeDragFrames, dragFrame)
    end

    -- the later bar draws a seam (see BarSnapshots:Build), so keep it stable
    table.sort(activeDragFrames, compareBarIds)

    for _, dragFrame in ipairs(activeDragFrames) do
        local barSnapshot = dragFrame.barSnapshot

        -- a pooled frame may have been on another bar
        Addon.BarSnapshots:Reset(barSnapshot, dragFrame.bar)
        tinsert(self.barSnapshots, barSnapshot)
        self.barSnapshotsByBar[dragFrame.bar] = barSnapshot
    end

    self.barsChanged = false
    self:UpdateShortNames()
end

function ShellMixin:ReleaseDragFrames()
    self.dragFramePool:ReleaseAll()
    wipe(self.activeDragFrames)
    wipe(self.barSnapshots)
    wipe(self.barSnapshotsByBar)
end

-- stops first, so a drag ends on the bars it started with
function ShellMixin:RebuildDragFrames()
    self:StopInteractions()
    self:ReleaseDragFrames()
    self:AcquireDragFrames()
    self:MarkDirty()
end

-- short names have to differ from every other bar's, so they're worked out
-- together
function ShellMixin:UpdateShortNames()
    local activeDragFrames = self.activeDragFrames
    local names = {}

    for _, dragFrame in ipairs(activeDragFrames) do
        tinsert(names, dragFrame.name)
    end

    local shortNames = Addon.ShortNames:Get(names)

    for _, dragFrame in ipairs(activeDragFrames) do
        dragFrame:SetShortName(shortNames[dragFrame.name])
    end
end

-- nothing for a frame that isn't a bar
function ShellMixin:GetBarSnapshot(bar)
    return self.barSnapshotsByBar[bar]
end

--------------------------------------------------------------------------------
-- exports
--------------------------------------------------------------------------------

Addon.ShellMixin = ShellMixin

-- for shell.xml: only newer clients' xml can name a mixin on the addon table
DominosConfigModeShellMixin = ShellMixin
