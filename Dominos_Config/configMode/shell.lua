--------------------------------------------------------------------------------
-- Shell - config mode's root frame (DominosConfigMode in shell.xml): the
-- darkened backdrop, a drag frame over each bar, and the state they're drawn
-- from. how it fits together is in README.md
--------------------------------------------------------------------------------

local _, Addon = ...
local ParentAddon = Addon:GetParent()
local L = Addon:GetLocale()

local RECT_RETRY_SECONDS = 0.5
local OPACITY_STEP = 0.05
local FEEDBACK_SECONDS = 0.5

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
    -- only the State and Gestures sections' methods write it. end times are
    -- GetTime()'s
    self.state = {
        hovered = nil,
        -- bar -> the order its menu opened in, while it's open
        selected = {},
        -- reused: no bar when there's no feedback
        feedback = { bar = nil, text = nil, preview = false, endTime = 0 },
        -- the Drag or Nudge going, if any
        gesture = nil
    }

    -- made fresh on each show and bar list change, and dropped on hide. in
    -- bar id order (see BarSnapshots:CreateAll)
    self.barSnapshots = {}
    self.barSnapshotsByBar = {}
    self.dragFramesByBar = {}

    -- Dominos_Config loads on demand, after the first layout has loaded
    self.layoutLoaded = true

    -- counts menus opened, to order selected
    self.menuOpenCount = 0

    -- Input, on the keyboard frame
    self.input = self.Overlay.Keyboard
    self.input:Init(self)

    self.dragFramePool = CreateUnsecuredFramePool(
        'Button',
        self.Overlay,
        'DominosConfigModeDragFrameTemplate',
        function(_, dragFrame)
            dragFrame:SetBar(nil)
        end
    )

    self.onRefreshDue = function()
        self:Refresh()
    end

    self.onDragFrameSizeChanged = function()
        self:MarkDirty()
    end

    self:RegisterEvent('PLAYER_REGEN_DISABLED')

    ParentAddon.RegisterCallback(self, 'CONFIG_MODE_ENABLED', 'UpdateShown')
    ParentAddon.RegisterCallback(self, 'CONFIG_MODE_DISABLED', 'UpdateShown')
    ParentAddon.RegisterCallback(self, 'LAYOUT_LOADED')
    ParentAddon.RegisterCallback(self, 'LAYOUT_UNLOADED')
    ParentAddon.RegisterCallback(self, 'CONTEXT_MENU_SHOWN')
    ParentAddon.RegisterCallback(self, 'CONTEXT_MENU_HIDDEN')

    self:UpdateShown()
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

-- the clock. only runs while shown, and hiding finishes the gesture
function ShellMixin:OnOverlayUpdate()
    local state = self.state
    local now = GetTime()

    if state.feedback.bar and now >= state.feedback.endTime then
        self:HideFeedback()
    end

    if self.barsChanged then
        self:RebuildDragFrames()
    end

    local gesture = state.gesture

    if gesture then
        gesture:Update(now)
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
        self.Backdrop:FadeIn()
    else
        self.Backdrop:FadeOut()
    end
end

--------------------------------------------------------------------------------
-- State
--------------------------------------------------------------------------------

-- lit, raised, and nudged: the gesture's bar, else the hovered one
function ShellMixin:GetFocusedBar()
    local state = self.state
    local gesture = state.gesture

    return gesture and gesture.bar or state.hovered
end

function ShellMixin:SetHovered(bar)
    self.state.hovered = bar
    self:MarkDirty()
end

-- a cycle may have already moved hover onto another bar
function ShellMixin:ClearHovered(bar)
    if self.state.hovered == bar then
        self:SetHovered(nil)
    end
end

-- StopInteractions leaves this alone, as menus close on their own
function ShellMixin:SetSelected(bar, selected)
    if selected then
        self.menuOpenCount = self.menuOpenCount + 1
        self.state.selected[bar] = self.menuOpenCount
    else
        self.state.selected[bar] = nil
    end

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

-- the gesture first, since dropping a bar shows where it landed
function ShellMixin:StopInteractions()
    local gesture = self.state.gesture

    if gesture then
        gesture:Finish()
    end

    self:HideFeedback()
    self:SetHovered(nil)
end

--------------------------------------------------------------------------------
-- Gestures - one at a time, each finishing itself however it ends
--------------------------------------------------------------------------------

-- finishes the one going first: a drag replaces a nudge
function ShellMixin:StartGesture(gesture)
    local going = self.state.gesture

    if going then
        going:Finish()
    end

    self.state.gesture = gesture
    self:MarkDirty()
end

-- every way a gesture ends calls this
function ShellMixin:OnGestureEnded(gesture)
    if self.state.gesture == gesture then
        self.state.gesture = nil
    end

    self:MarkDirty()
end

function ShellMixin:IsDragging()
    local gesture = self.state.gesture

    return gesture ~= nil and gesture.isDrag == true
end

-- reads the bars first, as the last refresh may predate a move
function ShellMixin:StartDrag(bar)
    if self:IsDragging() then
        return
    end

    self:ReadBarSnapshots()

    local drag = CreateAndInitFromMixin(
        Addon.DragMixin,
        self:GetBarSnapshot(bar),
        self.barSnapshots,
        self.Overlay.SnapGuides,
        self
    )

    self:StartGesture(drag)
end

function ShellMixin:StopDrag()
    if self:IsDragging() then
        self.state.gesture:Finish()
    end
end

-- whether the key was used. a gesture going gets it first. otherwise a nudge
-- key starts a nudge on the hovered bar. then escape
function ShellMixin:KeyDown(key)
    local state = self.state
    local gesture = state.gesture

    if gesture then
        if gesture:KeyDown(key) then
            return true
        end
    elseif state.hovered and Addon.NudgeMixin:GetKeyDirection(key) then
        local nudge = CreateAndInitFromMixin(Addon.NudgeMixin, state.hovered, self)

        self:StartGesture(nudge)

        return nudge:KeyDown(key)
    end

    if key == 'ESCAPE' then
        self:CloseTopLayer()
        return true
    end

    return false
end

-- escape's own layering, rather than the game menu's: Blizzard's runs our
-- code inside its own, and on classic can't close a menu before the dialog.
-- the menu opened last, else config mode
function ShellMixin:CloseTopLayer()
    local topBar
    local topOrder = 0

    for bar, order in pairs(self.state.selected) do
        if order > topOrder then
            topBar = bar
            topOrder = order
        end
    end

    if topBar then
        topBar:HideMenu()
    else
        ParentAddon:SetLock(true)
    end
end

function ShellMixin:KeyUp(key)
    local gesture = self.state.gesture

    if gesture then
        gesture:KeyUp(key)
    end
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
    for _, barSnapshot in ipairs(self.barSnapshots) do
        self.dragFramesByBar[barSnapshot.bar]:Render(barSnapshot)
    end

    self:RetryIfMissingRects(allHaveRects)
end

-- returns whether every bar had a rect
function ShellMixin:ReadBarSnapshots()
    local barSnapshots = self.barSnapshots
    local state = self.state
    local feedback = state.feedback
    local focused = self:GetFocusedBar()
    -- only a drag has moved
    local dragged = state.gesture and state.gesture.moved and state.gesture.bar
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
        barSnapshot.focused = focused == bar
        barSnapshot.selected = state.selected[bar] ~= nil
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
    return Addon.Style:GetBaseFrameLevel(a) > Addon.Style:GetBaseFrameLevel(b)
end

function ShellMixin:IsBarUnderCursor(bar)
    local dragFrame = self.dragFramesByBar[bar]

    return dragFrame:IsShown() and dragFrame:IsMouseOver()
end

-- top first
function ShellMixin:GetBarSnapshotsUnderCursor()
    wipe(stack)

    for _, barSnapshot in ipairs(self.barSnapshots) do
        if self:IsBarUnderCursor(barSnapshot.bar) then
            tinsert(stack, barSnapshot)
        end
    end

    table.sort(stack, compareLevels)

    return stack
end

-- for the tooltip, so it doesn't sort
function ShellMixin:CountBarsUnderCursor()
    local count = 0

    for _, barSnapshot in ipairs(self.barSnapshots) do
        if self:IsBarUnderCursor(barSnapshot.bar) then
            count = count + 1
        end
    end

    return count
end

-- not mid drag, which keeps focus on the dragged bar
function ShellMixin:CycleBarsUnderCursor(delta)
    if self:IsDragging() then
        return
    end

    local barSnapshots = self:GetBarSnapshotsUnderCursor()
    local count = #barSnapshots

    if count < 2 then
        return
    end

    local focused = self:GetFocusedBar()
    local index = 1

    for i, barSnapshot in ipairs(barSnapshots) do
        if barSnapshot.bar == focused then
            index = i
            break
        end
    end

    local step = delta < 0 and 1 or -1
    local nextBar = barSnapshots[(index - 1 + step) % count + 1].bar

    -- a nudge ends, so focus can follow
    local gesture = self.state.gesture

    if gesture then
        gesture:Finish()
    end

    self:SetHovered(nextBar)
    self.input:ShowTooltip(self.dragFramesByBar[nextBar])
end

--------------------------------------------------------------------------------
-- Drag frames - one per bar, pooled, each with a fresh bar snapshot
--------------------------------------------------------------------------------

function ShellMixin:AcquireDragFrames()
    local bars = {}

    for _, bar in ParentAddon.Frame:GetAll() do
        tinsert(bars, bar)
    end

    self.barSnapshots = Addon.BarSnapshots:CreateAll(bars)

    for _, barSnapshot in ipairs(self.barSnapshots) do
        local bar = barSnapshot.bar
        local dragFrame, new = self.dragFramePool:Acquire()

        if new then
            dragFrame:SetScript('OnSizeChanged', self.onDragFrameSizeChanged)
            self.input:BindDragFrame(dragFrame)
        end

        dragFrame:SetBar(bar)
        self.barSnapshotsByBar[bar] = barSnapshot
        self.dragFramesByBar[bar] = dragFrame
    end

    self.barsChanged = false
end

-- the snapshots go too, so a hidden config mode holds none
function ShellMixin:ReleaseDragFrames()
    self.dragFramePool:ReleaseAll()
    self.barSnapshots = {}
    wipe(self.barSnapshotsByBar)
    wipe(self.dragFramesByBar)
end

-- stops first, so a drag ends on the bars it started with
function ShellMixin:RebuildDragFrames()
    self:StopInteractions()
    self:ReleaseDragFrames()
    self:AcquireDragFrames()
    self:MarkDirty()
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
