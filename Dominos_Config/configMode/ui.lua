--------------------------------------------------------------------------------
-- Config Mode UI - what's shown while bars are unlocked: the darkened
-- backdrop, a drag frame over each bar, and the state they're drawn from.
-- how it fits together is in README.md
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

local ConfigModeUI = Addon:NewModule('ConfigModeUI', 'AceEvent-3.0')

-- only the State section's methods (and dragging's, and cycling's) write it.
-- end times are GetTime()'s
ConfigModeUI.state = {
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
ConfigModeUI.activeDragFrames = {}

-- in the same order as activeDragFrames
ConfigModeUI.barSnapshots = {}
ConfigModeUI.barSnapshotsByBar = {}

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------

function ConfigModeUI:OnInitialize()
    -- darkens the screen, and holds the grid. it's the only thing that fades,
    -- so nothing that repaints can go on it (see README.md)
    local backdrop = CreateFrame('Frame', nil, UIParent)

    backdrop:SetFrameStrata('BACKGROUND')
    backdrop:EnableMouse(false)
    backdrop:SetAllPoints(backdrop:GetParent())
    backdrop:Hide()

    local bg = backdrop:CreateTexture(nil, 'BACKGROUND')

    bg:SetColorTexture(BACKDROP_COLOR:GetRGBA())
    bg:SetAllPoints(backdrop)

    self.backdrop = backdrop

    -- drag frames and the drag's guides. shows and hides at once
    self.frame = CreateFrame('Frame', nil, UIParent)

    self.frame:SetFrameStrata('BACKGROUND')
    self.frame:SetFrameLevel(backdrop:GetFrameLevel() + 1)
    self.frame:EnableMouse(false)
    self.frame:SetAllPoints(self.frame:GetParent())
    self.frame:Hide()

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

    self.nudgeKeys = Addon:CreateNudgeKeys(function(dx, dy)
        self:NudgeBar(self.state.focused, dx, dy)
    end)

    -- at the focused drag frame's level, so it gets keys as early as that
    -- would. a Frame, not a Button, so it doesn't take the mouse
    local keyboardFrame = CreateFrame('Frame', nil, self.frame)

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
            return Addon.DragFrame:Create(self.frame)
        end,
        function(_, dragFrame)
            dragFrame:SetBar(nil)
        end
    )

    self.frame:SetScript("OnShow", function() self:OnShow() end)
    self.frame:SetScript("OnHide", function() self:OnHide() end)
    self.frame:SetScript("OnUpdate", function() self:OnUpdate() end)

    -- the ui scale changed, so pixel sizes did too
    self.frame:SetScript("OnSizeChanged", function() self:MarkDirty() end)

    self.onRefreshDue = function()
        self:Refresh()
    end

    Addon.Guides:OnLoad(backdrop, self.frame)
    Addon.HelpDialog:OnLoad(self.frame)
end

function ConfigModeUI:OnEnable()
    self:RegisterEvent('PLAYER_REGEN_DISABLED')

    -- pixel sizes change with the ui scale and resolution, even when UIParent's
    -- size in ui units doesn't (so OnSizeChanged doesn't fire)
    self:RegisterEvent('UI_SCALE_CHANGED', 'MarkDirty')
    self:RegisterEvent('DISPLAY_SIZE_CHANGED', 'MarkDirty')

    ParentAddon.RegisterCallback(self, 'CONFIG_MODE_ENABLED')
    ParentAddon.RegisterCallback(self, 'CONFIG_MODE_DISABLED')
    ParentAddon.RegisterCallback(self, 'LAYOUT_UNLOADED')
    ParentAddon.RegisterCallback(self, 'LAYOUT_LOADED')
    -- an options change, a bar count, the progress bars' one bar mode
    ParentAddon.RegisterCallback(self, 'BAR_ACQUIRED', 'MarkBarsChanged')
    ParentAddon.RegisterCallback(self, 'BAR_RELEASED', 'MarkBarsChanged')

    -- these fire as bars load, and once per bar when a change reaches a
    -- group, so they only mark dirty
    ParentAddon.RegisterCallback(self, 'BAR_DISPLAY_LAYER_UPDATED', 'MarkDirty')
    ParentAddon.RegisterCallback(self, 'BAR_DISPLAY_LEVEL_UPDATED', 'MarkDirty')
    ParentAddon.RegisterCallback(self, 'BAR_PLACEMENT_UPDATED', 'MarkDirty')
    ParentAddon.RegisterCallback(self, 'BAR_VISIBILITY_UPDATED', 'MarkDirty')

    ParentAddon.RegisterCallback(self, 'CONTEXT_MENU_SHOWN')
    ParentAddon.RegisterCallback(self, 'CONTEXT_MENU_HIDDEN')

    self:SetShown(not (ParentAddon:Locked() or InCombatLockdown()))
end

function ConfigModeUI:OnShow()
    self.retryUntil = nil
    self:AcquireDragFrames()
    self:MarkDirty()
end

function ConfigModeUI:OnHide()
    self:StopInteractions()
    self:ReleaseDragFrames()
end

-- only runs while shown, so hiding stops timers and drags alike
function ConfigModeUI:OnUpdate()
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

function ConfigModeUI:CONTEXT_MENU_SHOWN(_, bar)
    self:SetSelected(bar, true)
end

function ConfigModeUI:CONTEXT_MENU_HIDDEN(_, bar)
    self:SetSelected(bar, false)
end

function ConfigModeUI:CONFIG_MODE_ENABLED()
    self:SetShown(not InCombatLockdown())
end

function ConfigModeUI:CONFIG_MODE_DISABLED()
    -- menus belong to config mode. left open, they could change bars in combat
    Addon.ContextMenus:CloseAll()
    self:SetShown(false)
end

-- leaves config mode for good, as coming back on its own after combat would
-- be a surprise. fires just before lockdown, while protected calls still work
function ConfigModeUI:PLAYER_REGEN_DISABLED()
    self:SetShown(false)

    ParentAddon:SetLock(true)
end

function ConfigModeUI:LAYOUT_LOADED()
    if not (ParentAddon:Locked() or InCombatLockdown()) then
        self.frame:Show()
    end
end

function ConfigModeUI:LAYOUT_UNLOADED()
    self.frame:Hide()
end

--------------------------------------------------------------------------------
-- Properties
--------------------------------------------------------------------------------

function ConfigModeUI:SetShown(shown)
    self.frame:SetShown(shown)

    if shown then
        self.backdrop:Show()
        self:FadeInBackdrop()
    elseif self.backdrop:IsShown() then
        self:FadeOutBackdrop()
    end
end

--------------------------------------------------------------------------------
-- State - anything that writes hovered, nudge or drag ends with UpdateFocused
--------------------------------------------------------------------------------

-- a held key stops, rather than carry on moving another bar
function ConfigModeUI:UpdateFocused()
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

function ConfigModeUI:SetHovered(bar)
    self.state.hovered = bar
    self:UpdateFocused()
end

-- a cycle may have already moved hover onto another bar
function ConfigModeUI:ClearHovered(bar)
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
function ConfigModeUI:NudgeBar(bar, dx, dy)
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

function ConfigModeUI:StopNudging()
    self.state.nudge.bar = nil
    self:UpdateFocused()
end

-- StopInteractions leaves this alone, as menus close on their own
function ConfigModeUI:SetSelected(bar, selected)
    self.state.selected[bar] = selected or nil
    self:MarkDirty()
end

-- preview leaves the bar's fill off too, so an opacity change shows
function ConfigModeUI:ShowFeedback(bar, text, preview)
    local feedback = self.state.feedback

    feedback.bar = bar
    feedback.text = text
    feedback.preview = preview or false
    feedback.endTime = GetTime() + FEEDBACK_SECONDS

    self:MarkDirty()
end

function ConfigModeUI:HideFeedback()
    local feedback = self.state.feedback

    if feedback.bar then
        feedback.bar = nil
        feedback.text = nil
        self:MarkDirty()
    end
end

-- the drag first, since dropping a bar shows where it landed
function ConfigModeUI:StopInteractions()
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

function ConfigModeUI:StartDrag(bar)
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
function ConfigModeUI:UpdateDrag()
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
function ConfigModeUI:StopDrag()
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
function ConfigModeUI:GatherDragTargets(bar)
    self:ReadBarSnapshots()

    local dragged = self:GetBarSnapshot(bar)

    wipe(dragTargets)

    for _, barSnapshot in ipairs(self.barSnapshots) do
        if isDragTarget(barSnapshot, dragged) then
            tinsert(dragTargets, barSnapshot)
        end
    end

    local width, height = bar:GetParentPixelSize()

    Addon.Snap:GetScreenLines(Round(width), Round(height), dragLines.screenXs, dragLines.screenYs)

    if ParentAddon:GetAlignmentGridEnabled() then
        Addon.Snap:GetGridLines(
            Round(width),
            Round(height),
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

function ConfigModeUI:GetDragSnap(bar)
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

function ConfigModeUI:ToggleBarShown(bar)
    if bar:FrameIsShown() then
        bar:HideFrame()
        self:ShowFeedback(bar, L.Hidden)
    else
        bar:ShowFrame()
        self:ShowFeedback(bar, L.Shown)
    end
end

-- direction: 1 or -1
function ConfigModeUI:StepBarOpacity(bar, direction)
    local opacity = Clamp(bar:GetFrameAlpha() + OPACITY_STEP * direction, 0, 1)

    bar:SetFrameAlpha(opacity)
    self:ShowFeedback(bar, ('%s %s'):format(FormatPercentage(opacity, true), OPACITY), true)
end

function ConfigModeUI:OpenBarMenu(bar)
    bar:ShowMenu()
end

--------------------------------------------------------------------------------
-- Actions
--------------------------------------------------------------------------------

function ConfigModeUI:FadeInBackdrop()
    if self.backdropFadeOut:IsPlaying() then
        self.backdropFadeOut:Stop()
    end

    if not self.backdropFadeIn:IsPlaying() then
        self.backdropFadeIn:Play()
    end
end

function ConfigModeUI:FadeOutBackdrop()
    if self.backdropFadeIn:IsPlaying() then
        self.backdropFadeIn:Stop()
    end

    if not self.backdropFadeOut:IsPlaying() then
        self.backdropFadeOut:Play()
    end
end

-- one redraw next frame, however many changes come in. one change can touch
-- several bars (docking), so everything's redrawn
function ConfigModeUI:MarkDirty()
    if self.dirty then
        return
    end

    self.dirty = true
    RunNextFrame(self.onRefreshDue)
end

-- rebuilt on the next OnUpdate, as this fires partway through a module
-- loading or unloading its bars
function ConfigModeUI:MarkBarsChanged()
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

function ConfigModeUI:Refresh()
    self.dirty = false

    if not self.frame:IsShown() then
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
function ConfigModeUI:ReadBarSnapshots()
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
function ConfigModeUI:RetryIfMissingRects(allHaveRects)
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

function ConfigModeUI:GetDragFramesUnderCursor()
    wipe(stack)

    for _, dragFrame in ipairs(self.activeDragFrames) do
        if dragFrame.frame:IsShown() and dragFrame.frame:IsMouseOver() then
            tinsert(stack, dragFrame)
        end
    end

    table.sort(stack, compareLevels)

    return stack
end

function ConfigModeUI:CountDragFramesUnderCursor()
    return #self:GetDragFramesUnderCursor()
end

-- not mid drag, which keeps focus on the dragged bar
function ConfigModeUI:CycleBarsUnderCursor(delta)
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
function ConfigModeUI:OnKeyDown(key)
    self.keyboardFrame:SetPropagateKeyboardInput(not self.nudgeKeys:KeyDown(key))
end

-- key ups always pass through, or the game could miss one for a key it saw
-- go down (say, walking before hovering a bar) and keep moving
function ConfigModeUI:OnKeyUp(key)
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

function ConfigModeUI:AcquireDragFrames()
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

function ConfigModeUI:ReleaseDragFrames()
    self.dragFramePool:ReleaseAll()
    wipe(self.activeDragFrames)
    wipe(self.barSnapshots)
    wipe(self.barSnapshotsByBar)
end

-- stops first, so a drag ends on the bars it started with
function ConfigModeUI:RebuildDragFrames()
    self:StopInteractions()
    self:ReleaseDragFrames()
    self:AcquireDragFrames()
    self:MarkDirty()
end

-- short names have to differ from every other bar's, so they're worked out
-- together
function ConfigModeUI:UpdateShortNames()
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
function ConfigModeUI:GetBarSnapshot(bar)
    return self.barSnapshotsByBar[bar]
end

--------------------------------------------------------------------------------
-- exports
--------------------------------------------------------------------------------

Addon.ConfigModeUI = ConfigModeUI
