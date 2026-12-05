--------------------------------------------------------------------------------
-- Overlay UI Parent - frame that owns the configuration UI
--------------------------------------------------------------------------------

local _, Addon = ...
local ParentAddon = Addon:GetParent()
local L = Addon:GetLocale()

local BACKGROUND_COLOR = CreateColor(0, 0, 0, 0.7)

-- how long the backdrop takes to fade in or out
local FADE_SECONDS = 0.2

-- how long the refresh keeps retrying bars with no rect yet (see
-- RetryIfUnresolved)
local RETRY_SECONDS = 0.5

-- the mouse wheel steps opacity this much
local OPACITY_STEP = 0.05

-- how long feedback on a change stays on a bar's label (and a preview leaves
-- its fill off, so the change shows)
local FLASH_SECONDS = 0.5

-- after a nudge, keys keep going to that bar for this long, even once the
-- cursor's left it (nudging moves the bar out from under the cursor)
local NUDGE_WINDOW_SECONDS = 1

local ConfigModeUI = Addon:NewModule('ConfigModeUI', 'AceEvent-3.0')

-- edit mode's state. nothing keeps a copy, and its writers (State, below)
-- mark the overlay dirty. times are GetTime()'s, and OnUpdate ends what's run
-- out
ConfigModeUI.state = {
    -- the bar under the cursor, as OnEnter, OnLeave and cycling report it.
    -- kept up through drags and nudges, so nothing has to look it up after
    pointed = nil,
    -- the nudged bar keeps hover until endTime, once the move takes it out
    -- from under the cursor. reused, with no bar when there's none
    nudge = { bar = nil, endTime = 0 },
    -- bar -> true, while its menu is open
    selected = {},
    -- feedback on a change: text on bar's label until endTime. preview leaves
    -- its fill off too. reused, with no bar when there's none
    flash = { bar = nil, text = nil, preview = false, endTime = 0 },
    -- mid drag: the bar, where it started, whether it's moved yet, and the
    -- cursor and skip modifier UpdateDrag last saw
    drag = nil,
    -- the dragged bar, else the nudged one, else the pointed one. it's lit,
    -- and gets the keys. only UpdateHovered writes it
    hovered = nil
}

-- a drag frame per bar while shown, sorted by bar id (see AcquireDragFrames).
-- the pool holds them, this keeps the order. filled once per session, as are
-- the two below
ConfigModeUI.activeDragFrames = {}

-- each drag frame's bar snapshot, in the same order, and by bar. the refresh
-- refills them
ConfigModeUI.barSnapshots = {}
ConfigModeUI.barSnapshotsByBar = {}

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------

function ConfigModeUI:OnInitialize()
    -- the backdrop, darkening the screen, and the grid on it. the one thing
    -- that fades, and so not the overlay's: colors painted inside an alpha
    -- animation can stay on screen as they were (a border piece kept a seam's
    -- color while taking its new place), so nothing repainted fades
    local backdrop = CreateFrame('Frame', nil, UIParent)

    backdrop:SetFrameStrata('BACKGROUND')
    backdrop:EnableMouse(false)
    backdrop:SetAllPoints(backdrop:GetParent())
    backdrop:Hide()

    local bg = backdrop:CreateTexture(nil, 'BACKGROUND')

    bg:SetColorTexture(BACKGROUND_COLOR:GetRGBA())
    bg:SetAllPoints(backdrop)

    self.backdrop = backdrop

    -- the overlay, over the backdrop: the drag frames, and the drag's guides.
    -- it shows and hides at once. the grid is the backdrop's (see Guides)
    self.frame = CreateFrame('Frame', nil, UIParent)

    self.frame:SetFrameStrata('BACKGROUND')
    self.frame:SetFrameLevel(backdrop:GetFrameLevel() + 1)
    self.frame:EnableMouse(false)
    self.frame:SetAllPoints(self.frame:GetParent())
    self.frame:Hide()

    -- a fade in for when showing
    local fadeInSequence = backdrop:CreateAnimationGroup()

    local fadeIn = fadeInSequence:CreateAnimation('Alpha')

    fadeIn:SetFromAlpha(0)
    fadeIn:SetToAlpha(1)
    fadeIn:SetSmoothing('IN')
    fadeIn:SetDuration(FADE_SECONDS)

    self.fadeInSequence = fadeInSequence

    -- and a fade out for when hiding
    local fadeOutSequence = backdrop:CreateAnimationGroup()

    fadeOutSequence:SetScript('OnFinished', function() backdrop:Hide() end)

    local fadeOut = fadeOutSequence:CreateAnimation('Alpha')

    fadeOut:SetFromAlpha(1)
    fadeOut:SetToAlpha(0)
    fadeOut:SetSmoothing('OUT')
    fadeOut:SetDuration(FADE_SECONDS)

    self.fadeOutSequence = fadeOutSequence

    -- one set, moving the hovered bar
    self.nudgeKeys = Addon:CreateNudgeKeys(function(dx, dy)
        self:NudgeBar(self.state.hovered, dx, dy)
    end)

    -- the keys, while something's hovered (UpdateHovered). at the raised
    -- level, where the hovered drag frame sits, so it hears them as early as
    -- that would. a plain frame, so it doesn't take the mouse
    local keyboardFrame = CreateFrame('Frame', nil, self.frame)

    keyboardFrame:SetFrameStrata('DIALOG')
    keyboardFrame:SetFrameLevel(Addon.DragFrame.RAISED_LEVEL)
    keyboardFrame:SetAllPoints()
    keyboardFrame:EnableKeyboard(false)
    keyboardFrame:SetPropagateKeyboardInput(true)
    keyboardFrame:SetScript('OnKeyDown', function(_, key) self:OnKeyDown(key) end)
    keyboardFrame:SetScript('OnKeyUp', function(_, key) self:OnKeyUp(key) end)

    self.keyboardFrame = keyboardFrame

    -- a released frame loses its bar, and so hides
    self.dragFramePool = CreateUnsecuredObjectPool(
        function()
            return Addon.DragFrame:Create(self.frame)
        end,
        function(_, dragFrame)
            dragFrame:SetOwner(nil)
        end
    )

    self.frame:SetScript("OnShow", function() self:OnShow() end)
    self.frame:SetScript("OnHide", function() self:OnHide() end)
    self.frame:SetScript("OnUpdate", function() self:OnUpdate() end)

    -- the ui scale changed, so pixel sizes did too
    self.frame:SetScript("OnSizeChanged", function() self:MarkDirty() end)

    -- the next frame's redraw (see MarkDirty)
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
    -- a bar was made or freed while open (an options change, a bar count, the
    -- progress bars' one bar mode), so the drag frames need new owners
    ParentAddon.RegisterCallback(self, 'BAR_ACQUIRED', 'MarkBarsChanged')
    ParentAddon.RegisterCallback(self, 'BAR_RELEASED', 'MarkBarsChanged')

    -- a bar moved, was shown or hidden, or changed its draw order (Render sets
    -- the level). these also fire as bars load, and once per bar when a change
    -- reaches a group, so they only mark dirty
    ParentAddon.RegisterCallback(self, 'BAR_DISPLAY_LAYER_UPDATED', 'MarkDirty')
    ParentAddon.RegisterCallback(self, 'BAR_DISPLAY_LEVEL_UPDATED', 'MarkDirty')
    ParentAddon.RegisterCallback(self, 'BAR_PLACEMENT_UPDATED', 'MarkDirty')
    ParentAddon.RegisterCallback(self, 'BAR_VISIBILITY_UPDATED', 'MarkDirty')

    ParentAddon.RegisterCallback(self, 'CONTEXT_MENU_SHOWN')
    ParentAddon.RegisterCallback(self, 'CONTEXT_MENU_HIDDEN')

    self:SetVisible(not (ParentAddon:Locked() or InCombatLockdown()))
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

-- the overlay's clock, while it's shown, so hiding stops everything that
-- runs. windows that have run out end, bars made or freed get drag frames, and
-- a drag follows the cursor. redrawing is next frame's (see MarkDirty)
function ConfigModeUI:OnUpdate()
    local state = self.state
    local now = GetTime()

    if state.flash.bar and now >= state.flash.endTime then
        self:StopFlash()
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

-- bars with their menu open are being edited
function ConfigModeUI:CONTEXT_MENU_SHOWN(_, bar)
    self:SetSelected(bar, true)
end

function ConfigModeUI:CONTEXT_MENU_HIDDEN(_, bar)
    self:SetSelected(bar, false)
end

function ConfigModeUI:CONFIG_MODE_ENABLED()
    self:SetVisible(not InCombatLockdown())
end

function ConfigModeUI:CONFIG_MODE_DISABLED()
    -- menus belong to config mode. left open, they could change bars in combat
    Addon.ContextMenus:CloseAll()
    self:SetVisible(false)
end

-- combat leaves config mode for good, rather than pausing it. coming back on
-- its own once combat ends would be a surprise. this fires just before
-- lockdown, while protected calls still work. hiding stops interactions,
-- which drops a dragged bar as letting go would, snap and all. then lock,
-- which closes the menus
function ConfigModeUI:PLAYER_REGEN_DISABLED()
    self:SetVisible(false)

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

-- the overlay at once, and the backdrop fading
function ConfigModeUI:SetVisible(visible)
    self.frame:SetShown(visible)

    if visible then
        self.backdrop:Show()
        self:FadeIn()
    elseif self.backdrop:IsShown() then
        self:FadeOut()
    end
end

--------------------------------------------------------------------------------
-- State - the only writers of ConfigModeUI.state, with dragging's and cycling's
-- in their sections. each marks dirty, and the refresh copies what it needs
-- into the bar snapshots. anything that writes pointed, nudge or drag ends
-- with UpdateHovered
--------------------------------------------------------------------------------

-- the dragged bar, else the nudged one, else the one under the cursor. the
-- keys follow hover, so a held one stops rather than carry on with another
-- bar, and with nothing hovered they go back to the game
function ConfigModeUI:UpdateHovered()
    local state = self.state
    local hovered = state.drag and state.drag.bar or state.nudge.bar or state.pointed

    if hovered == state.hovered then
        return
    end

    state.hovered = hovered
    self.nudgeKeys:Stop()
    self.keyboardFrame:EnableKeyboard(hovered ~= nil)
    self:MarkDirty()
end

-- the cursor came onto a bar, or off every bar (nil)
function ConfigModeUI:SetPointed(bar)
    self.state.pointed = bar
    self:UpdateHovered()
end

-- only if it's on bar, so the bar a cycle moved off can't clear it
function ConfigModeUI:ClearPointed(bar)
    if self.state.pointed == bar then
        self:SetPointed(nil)
    end
end

-- a bar's top left from the screen's top left, as nudging and dropping show
-- it. undocked: the move broke it away from its group
local function getPositionText(bar, undocked)
    local x, y = bar:GetPixelPosition()
    local text = ('(%d, %d)'):format(x, y)

    if undocked then
        return L.Undocked .. ' ' .. text
    end

    return text
end

-- moves the bar, and starts or restarts its window, so it keeps hover once
-- the move takes it out from under the cursor. the move marks dirty. not mid
-- drag, where it would fight StartMoving
function ConfigModeUI:NudgeBar(bar, dx, dy)
    if not bar or self.state.drag then
        return
    end

    local nudge = self.state.nudge
    local undocked = bar:MoveByPixels(dx, dy)

    self:StartFlash(bar, getPositionText(bar, undocked))

    nudge.bar = bar
    nudge.endTime = GetTime() + NUDGE_WINDOW_SECONDS
    self:UpdateHovered()
end

-- the window ran out (OnUpdate), or a drag or cycle took over: hover goes
-- back to the bar under the cursor
function ConfigModeUI:StopNudging()
    self.state.nudge.bar = nil
    self:UpdateHovered()
end

-- only the menu events call this, and StopInteractions leaves it alone:
-- menus close on their own
function ConfigModeUI:SetSelected(bar, selected)
    self.state.selected[bar] = selected or nil
    self:MarkDirty()
end

-- feedback on a change: text on the bar's label for a moment. preview leaves
-- its fill off too, so the change (opacity) shows. one at a time, so a new
-- one replaces it and restarts the time. OnUpdate stops it once that's up
function ConfigModeUI:StartFlash(bar, text, preview)
    local flash = self.state.flash

    flash.bar = bar
    flash.text = text
    flash.preview = preview or false
    flash.endTime = GetTime() + FLASH_SECONDS

    self:MarkDirty()
end

function ConfigModeUI:StopFlash()
    local flash = self.state.flash

    if flash.bar then
        flash.bar = nil
        flash.text = nil
        self:MarkDirty()
    end
end

-- hiding (combat included), or bars recreated: what's under way stops, a drag
-- as letting go would, and nothing's hovered. the drag first, since dropping
-- a bar flashes where it landed
function ConfigModeUI:StopInteractions()
    self:StopDrag()
    self:StopFlash()
    self:StopNudging()
    self:SetPointed(nil)
end

--------------------------------------------------------------------------------
-- Dragging - one bar at a time, so what it can snap to is shared
--------------------------------------------------------------------------------

-- gathered as a drag starts
local dragTargets = {}
local dragLines = { screenXs = {}, screenYs = {} }
local dragGridXs = {}
local dragGridYs = {}

-- reused for each snap worked out
local dragRect = {}
local dragSnap = {}

-- whether the dragged bar has left where it started, so a click can be told
-- from a move
local function hasDragMoved(drag)
    local bar = drag.bar

    return bar:GetLeft() ~= drag.startLeft or bar:GetBottom() ~= drag.startBottom
end

-- where the dragged bar would land, as getPositionText shows a bar
local function getDragPositionText(bar, snap)
    if not snap then
        return getPositionText(bar)
    end

    local _, parentHeight = bar:GetParentPixelSize()
    local _, _, _, height = bar:GetPixelRect()

    return ('(%d, %d)'):format(snap.left, Round(parentHeight - (snap.bottom + height)))
end

-- the bar becomes the hovered one, and any nudge window ends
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

    self:StopNudging()

    bar:StartMoving()
end

-- each frame (OnUpdate), but only works when the cursor moves or the skip
-- modifier changes. the first real move takes the bar out of its group, and
-- not before, so a click on a docked bar doesn't split it for a frame. after
-- that the snap guides and position follow the cursor, outside the refresh
function ConfigModeUI:UpdateDrag()
    local drag = self.state.drag
    local x, y = GetCursorPosition()
    local skipSnap = IsModifiedClick('DOMINOS_IGNORE_STICKY_FRAMES')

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

-- drops the bar where it would snap, and flashes where it landed. a click
-- that didn't move it doesn't snap or dock it, but stopping re-anchors it to
-- its parent, so it gets back what it had. then hover goes back to the
-- pointed bar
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
        self:StartFlash(bar, getPositionText(bar))
    else
        bar:RestorePlacement()
    end

    self.state.drag = nil
    self:UpdateHovered()
    self:MarkDirty()
end

-- other bars, hidden ones (ghosts) included, that have had a rect and aren't
-- docked under the dragged one (they move with it)
local function isDragTarget(barSnapshot, dragged)
    return barSnapshot ~= dragged
        and Addon.BarSnapshots:HasRect(barSnapshot)
        and not Addon.BarSnapshots:IsDockedUnder(barSnapshot, dragged)
end

-- what the dragged bar can snap to: other bars' snapshots, and the screen's
-- and grid's lines. read fresh, since the last refresh may not have run since
-- something moved. a refresh mid drag keeps the bar snapshots current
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

    -- the grid only snaps while it's shown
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

-- where the dragged bar would snap if dropped now, or nothing: Sticky Bars
-- off, the skip modifier (alt) held, or nothing in reach
function ConfigModeUI:GetDragSnap(bar)
    if not ParentAddon:Sticky() or IsModifiedClick('DOMINOS_IGNORE_STICKY_FRAMES') then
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
-- Bar actions - what the drag frames ask for, so they never write a bar
-- themselves. the bar's events mark dirty, and a flash shows what changed
--------------------------------------------------------------------------------

function ConfigModeUI:ToggleBarShown(bar)
    if bar:FrameIsShown() then
        bar:HideFrame()
        self:StartFlash(bar, L.Hidden)
    else
        bar:ShowFrame()
        self:StartFlash(bar, L.Shown)
    end
end

-- a step up or down (direction 1 or -1). the bar shows without its fill for
-- a moment, so the change can be seen
function ConfigModeUI:StepBarOpacity(bar, direction)
    local opacity = Clamp(bar:GetFrameAlpha() + OPACITY_STEP * direction, 0, 1)

    bar:SetFrameAlpha(opacity)
    self:StartFlash(bar, ('%s %s'):format(FormatPercentage(opacity, true), OPACITY), true)
end

function ConfigModeUI:OpenBarMenu(bar)
    bar:ShowMenu()
end

--------------------------------------------------------------------------------
-- Actions
--------------------------------------------------------------------------------

function ConfigModeUI:FadeIn()
    if self.fadeOutSequence:IsPlaying() then
        self.fadeOutSequence:Stop()
    end

    if not self.fadeInSequence:IsPlaying() then
        self.fadeInSequence:Play()
    end
end

function ConfigModeUI:FadeOut()
    if self.fadeInSequence:IsPlaying() then
        self.fadeInSequence:Stop()
    end

    if not self.fadeOutSequence:IsPlaying() then
        self.fadeOutSequence:Play()
    end
end

-- something changed that can touch more than one bar's overlay (a move, a
-- dock, hiding, a resize, hover). they're all redrawn next frame, once,
-- however many changes came in. harmless while hidden: showing marks it too
function ConfigModeUI:MarkDirty()
    if self.dirty then
        return
    end

    self.dirty = true
    RunNextFrame(self.onRefreshDue)
end

-- a bar was made or freed. the next OnUpdate rebuilds the drag frames, once
-- the change is done: this fires partway through a module unloading or
-- loading its bars. harmless while hidden: showing acquires them anyway
function ConfigModeUI:MarkBarsChanged()
    self.barsChanged = true
end

-- a bar's rect in pixels. GetRect lays out anything pending, so there's no
-- IsRectValid check first: it reports a resize the GetRect would resolve. a
-- bar with no rect, or no size, keeps the last one it had. returns whether it
-- got one
local function readBarSnapshot(barSnapshot)
    local left, bottom, width, height = barSnapshot.bar:GetPixelRect()
    local resolved = left ~= nil and width > 0 and height > 0

    if resolved then
        barSnapshot.left = left
        barSnapshot.bottom = bottom
        barSnapshot.width = width
        barSnapshot.height = height
    end

    barSnapshot.resolved = resolved

    return resolved
end

-- read every bar, work out the groups, and draw every drag frame from those.
-- a redraw that comes due once hidden does nothing
function ConfigModeUI:Refresh()
    self.dirty = false

    if not self.frame:IsShown() then
        return
    end

    local resolved = self:ReadBarSnapshots()

    Addon.BarSnapshots:Build(self.barSnapshots)

    -- the level and fill don't need rects, so render either way
    for _, dragFrame in ipairs(self.activeDragFrames) do
        dragFrame:Render()
    end

    self:RetryIfUnresolved(resolved)
end

-- fill every bar snapshot from its bar and the state, and link each to its
-- host. returns whether every bar had a rect
function ConfigModeUI:ReadBarSnapshots()
    local barSnapshots = self.barSnapshots
    local state = self.state
    local flash = state.flash
    local dragged = state.drag and state.drag.moved and state.drag.bar
    local resolved = true

    for _, barSnapshot in ipairs(barSnapshots) do
        local bar = barSnapshot.bar
        local flashed = flash.bar == bar

        if not readBarSnapshot(barSnapshot) then
            resolved = false
        end

        barSnapshot.shown = bar:FrameIsShown()
        barSnapshot.layer = bar:GetDisplayLayer()
        barSnapshot.level = bar:GetDisplayLevel()
        barSnapshot.hovered = state.hovered == bar
        barSnapshot.selected = state.selected[bar] or false
        barSnapshot.flashText = flashed and flash.text or nil
        barSnapshot.preview = flashed and flash.preview
        barSnapshot.dragged = dragged == bar
    end

    -- each bar's host, as the model docks it (see Frame:GetDockHost): where
    -- it's actually attached, and saved as. so what's drawn grouped is what
    -- nudging, placement and linked opacity treat as docked
    for _, barSnapshot in ipairs(barSnapshots) do
        barSnapshot.host = self:GetBarSnapshot(barSnapshot.bar:GetDockHost())
    end

    -- once it's moved, the dragged bar has left its group, whatever GetPoint
    -- says mid drag
    if dragged then
        self:GetBarSnapshot(dragged).host = nil
    end

    return resolved
end

-- a bar just created or shown can have no rect yet, so refresh again next
-- frame. for RETRY_SECONDS, but no longer, so a rect that never comes can't
-- refresh forever
function ConfigModeUI:RetryIfUnresolved(resolved)
    if resolved then
        self.retryUntil = nil
        return
    end

    local now = GetTime()

    if not self.retryUntil then
        self.retryUntil = now + RETRY_SECONDS
    end

    if now < self.retryUntil then
        self:MarkDirty()
    end
end

--------------------------------------------------------------------------------
-- Cycling - reaching covered bars
--------------------------------------------------------------------------------

-- the drag frames under the cursor, topmost first by their own order, so
-- raising one for the moment doesn't change where it sits in the cycle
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

-- the next bar down (or up, wheeling up) under the cursor becomes the pointed
-- one, and so the hovered one, which raises it, and takes the tooltip. moving
-- off it puts it back. ends any nudge window. not mid drag, which keeps hover
-- on the dragged bar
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
        if dragFrame.owner == self.state.hovered then
            index = i
            break
        end
    end

    local step = delta < 0 and 1 or -1
    local nextDragFrame = dragFrames[(index - 1 + step) % count + 1]

    self.state.pointed = nextDragFrame.owner
    self:StopNudging()

    nextDragFrame:ShowTooltip()
end

--------------------------------------------------------------------------------
-- Keyboard - the nudge keys move the hovered bar. the keys in input.lua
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
    local aId = a.owner.id
    local bId = b.owner.id
    local aNumbered = type(aId) == 'number'

    if aNumbered ~= (type(bId) == 'number') then
        return aNumbered
    end

    if aNumbered then
        return aId < bId
    end

    return tostring(aId) < tostring(bId)
end

-- a pooled frame can come back on a different bar than last time, so its bar
-- snapshot is reset onto the new one. nothing reads its old size: drawing goes
-- by the bar snapshot
function ConfigModeUI:AcquireDragFrames()
    local activeDragFrames = self.activeDragFrames

    for _, bar in ParentAddon.Frame:GetAll() do
        local dragFrame = self.dragFramePool:Acquire()

        dragFrame:SetOwner(bar)
        tinsert(activeDragFrames, dragFrame)
    end

    -- in a fixed order, so the bar that draws a seam doesn't change between
    -- sessions (see BarSnapshots:Build)
    table.sort(activeDragFrames, compareBarIds)

    for _, dragFrame in ipairs(activeDragFrames) do
        local barSnapshot = dragFrame.barSnapshot

        Addon.BarSnapshots:Reset(barSnapshot, dragFrame.owner)
        tinsert(self.barSnapshots, barSnapshot)
        self.barSnapshotsByBar[dragFrame.owner] = barSnapshot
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

-- bars were made or freed while shown. what's under way stops first, so a
-- drag ends on the bars it started with (Place won't dock onto a freed one)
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

-- the bar as the last refresh read it, or nothing for a frame that isn't a
-- bar
function ConfigModeUI:GetBarSnapshot(bar)
    return self.barSnapshotsByBar[bar]
end

--------------------------------------------------------------------------------
-- exports
--------------------------------------------------------------------------------

Addon.ConfigModeUI = ConfigModeUI
