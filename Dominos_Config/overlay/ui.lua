--------------------------------------------------------------------------------
-- Overlay UI Parent - frame that owns the configuration UI
--------------------------------------------------------------------------------

local _, Addon = ...
local ParentAddon = Addon:GetParent()

local BACKGROUND_COLOR = _G.CreateColor(0, 0, 0, 0.7)
local GRID_COLOR = _G.CreateColor(0.4, 0.4, 0.4, 0.5)

-- #731abc
local GRID_HIGHLIGHT_COLOR = _G.CreateColor(0.451, 0.102, 0.737, 0.5)

local GRID_LINE_THICKNESS = 2

local OverlayUI = Addon:NewModule('OverlayUI', 'AceEvent-3.0')

-- bar -> true, for bars with their menu open
OverlayUI.editing = {}

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------

function OverlayUI:OnInitialize()
    self.frame = _G.CreateFrame('Frame', nil, _G.UIParent)

    self.frame:SetFrameStrata('BACKGROUND')
    self.frame:EnableMouse(false)
    self.frame:SetAllPoints(self.frame:GetParent())
    self.frame:Hide()

    -- the background to use when showing the overlay
    local bg = self.frame:CreateTexture(nil, "BACKGROUND")

    bg:SetColorTexture(BACKGROUND_COLOR:GetRGBA())
    bg:SetAllPoints(self.frame)

    self.bg = bg

    -- a fade in for when showing
    local fadeInSequence = self.frame:CreateAnimationGroup()

    local fadeIn = fadeInSequence:CreateAnimation('Alpha')

    fadeIn:SetFromAlpha(0)
    fadeIn:SetToAlpha(1)
    fadeIn:SetSmoothing('IN')
    fadeIn:SetDuration(0.2)

    self.fadeInSequence = fadeInSequence

    -- add a fade effect when hiding
    local fadeOutSequence = self.frame:CreateAnimationGroup()

    fadeOutSequence:SetScript('OnFinished', function() self:OnFadeOutFinished() end)

    local fadeOut = fadeOutSequence:CreateAnimation('Alpha')

    fadeOut:SetFromAlpha(1)
    fadeOut:SetToAlpha(0)
    fadeOut:SetSmoothing('OUT')
    fadeOut:SetDuration(0.2)

    self.fadeOutSequence = fadeOutSequence

    self.frame:SetScript("OnShow", function() self:OnShow() end)
    self.frame:SetScript("OnHide", function() self:OnHide() end)
    self.frame:SetScript("OnSizeChanged", function() self:OnSizeChanged() end)

    Addon.HelpDialog:OnLoad(self.frame)
end

function OverlayUI:OnEnable()
    self:RegisterEvent('PLAYER_REGEN_DISABLED')

    ParentAddon.RegisterCallback(self, 'ALIGNMENT_GRID_ENABLED')
    ParentAddon.RegisterCallback(self, 'ALIGNMENT_GRID_SIZE_CHANGED')
    ParentAddon.RegisterCallback(self, 'CONFIG_MODE_ENABLED')
    ParentAddon.RegisterCallback(self, 'CONFIG_MODE_DISABLED')
    ParentAddon.RegisterCallback(self, 'LAYOUT_UNLOADED')
    ParentAddon.RegisterCallback(self, 'LAYOUT_LOADED')
    ParentAddon.RegisterCallback(self, 'ACTIONBARS_UPDATED')
    ParentAddon.RegisterCallback(self, 'BAR_DISPLAY_LAYER_UPDATED', 'OnBarDisplayLevelChanged')
    ParentAddon.RegisterCallback(self, 'BAR_DISPLAY_LEVEL_UPDATED', 'OnBarDisplayLevelChanged')
    ParentAddon.RegisterCallback(self, 'CONTEXT_MENU_SHOWN')
    ParentAddon.RegisterCallback(self, 'CONTEXT_MENU_HIDDEN')

    self:SetVisible(not (ParentAddon:Locked() or _G.InCombatLockdown()))
end

function OverlayUI:OnShow()
    self:UpdateGrid()
    self:ShowDragFrames()
    self:MarkDirty()
end

function OverlayUI:OnHide()
    self:CancelRefresh()
    self:HideDragFrames()
end

function OverlayUI:OnSizeChanged()
    if ParentAddon:GetAlignmentGridEnabled() then
        self:DrawGrid()
    end

    -- the ui scale changed, so pixel sizes did too
    self:MarkDirty()
end

function OverlayUI:OnFadeOutFinished()
    self.frame:Hide()
    self:HideDragFrames()
end

function OverlayUI:OnBarDisplayLevelChanged(msg, bar)
    local activeDragFrames = self.activeDragFrames

    if activeDragFrames then
        for i = #activeDragFrames, 1, -1 do
            if activeDragFrames[i].owner == bar then
                activeDragFrames[i]:UpdateFrameLevel()
            end
        end
    end
end

-- bars with their menu open are being edited
function OverlayUI:CONTEXT_MENU_SHOWN(_, bar)
    self.editing[bar] = true
    self:MarkDirty()
end

function OverlayUI:CONTEXT_MENU_HIDDEN(_, bar)
    self.editing[bar] = nil
    self:MarkDirty()
end

function OverlayUI:CONFIG_MODE_ENABLED()
    self:SetVisible(not _G.InCombatLockdown())
end

function OverlayUI:CONFIG_MODE_DISABLED()
    self:SetVisible(false)
end

-- combat leaves config mode for good, rather than pausing it. coming back on
-- its own once combat ends would be a surprise. this fires just before
-- lockdown starts, so leaving is still allowed
function OverlayUI:PLAYER_REGEN_DISABLED()
    ParentAddon:SetLock(true)
end

function OverlayUI:ALIGNMENT_GRID_ENABLED()
    self:UpdateGrid()
end

function OverlayUI:ALIGNMENT_GRID_SIZE_CHANGED()
    if ParentAddon:GetAlignmentGridEnabled() then
        self:DrawGrid()
    end
end

function OverlayUI:LAYOUT_LOADED()
    if not (ParentAddon:Locked() or _G.InCombatLockdown()) then
        self.frame:Show()
    end
end

function OverlayUI:LAYOUT_UNLOADED()
    self.frame:Hide()
end

-- action bars were recreated, so drag frames need new owners
function OverlayUI:ACTIONBARS_UPDATED()
    if self.frame:IsShown() then
        self:HideDragFrames()
        self:ShowDragFrames()
    end
end

function OverlayUI:OnVisibilityChanged(visible)
    if visible then
        self.frame:Show()
        self:FadeIn()
    else
        self:FadeOut()
    end
end

--------------------------------------------------------------------------------
-- Properties
--------------------------------------------------------------------------------

function OverlayUI:SetVisible(visible)
    if self.visible ~= visible then
        self:OnVisibilityChanged(visible)
    end
end

function OverlayUI:GetFrame()
    return self.frame
end

--------------------------------------------------------------------------------
-- Actions
--------------------------------------------------------------------------------

function OverlayUI:FadeIn()
    if self.fadeOutSequence:IsPlaying() then
        self.fadeOutSequence:Stop()
    end

    if not self.fadeInSequence:IsPlaying() then
        self.fadeInSequence:Play()
    end
end

function OverlayUI:FadeOut()
    if self.fadeInSequence:IsPlaying() then
        self.fadeInSequence:Stop()
    end

    if not self.fadeOutSequence:IsPlaying() then
        self.fadeOutSequence:Play()
    end
end

-- something changed that can touch more than one bar's overlay (a move, a
-- dock, hiding, a resize). refresh them all on the next frame, once rects have
-- resolved and however many changes came in
function OverlayUI:MarkDirty()
    if self.refreshTimer then
        return
    end

    self.refreshTimer = _G.C_Timer.NewTimer(0, function() self:Refresh() end)
end

function OverlayUI:CancelRefresh()
    if self.refreshTimer then
        self.refreshTimer:Cancel()
        self.refreshTimer = nil
    end
end

function OverlayUI:Refresh()
    self.refreshTimer = nil

    local activeDragFrames = self.activeDragFrames
    if not activeDragFrames then
        return
    end

    for _, dragFrame in ipairs(activeDragFrames) do
        dragFrame:UpdateState()
        dragFrame:SetSelected(self.editing[dragFrame.owner] or false)
    end

    self:UpdateGroups()

    for _, dragFrame in ipairs(activeDragFrames) do
        dragFrame:Render()
    end
end

-- docked groups: a bar and everything docked under it. docking counts every
-- bar, shown or hidden, since a hidden host still moves its group. outlines
-- merge between bars that are both shown or both hidden (ghosts), so a ghost
-- splits a shown group where it sits, and the other way around. a selected
-- bar gets its own full outline, so it's clear which one is edited
function OverlayUI:UpdateGroups()
    local activeDragFrames = self.activeDragFrames
    local dragFramesByOwner = {}

    for _, dragFrame in ipairs(activeDragFrames) do
        dragFramesByOwner[dragFrame.owner] = dragFrame
    end

    -- each bar's host, from where the bar is actually attached, not its saved
    -- anchor: that's what moves together, and a saved anchor can fail to
    -- resolve while the bar is still attached
    local hosts = {}

    -- the same, where both are shown or both hidden: what outlines merge over
    local mergeHosts = {}
    local hovered

    for _, dragFrame in ipairs(activeDragFrames) do
        local _, relFrame = dragFrame.owner:GetPoint(1)
        local host = relFrame and dragFramesByOwner[relFrame]

        if host then
            hosts[dragFrame] = host

            if dragFrame:IsOwnerShown() == host:IsOwnerShown() then
                mergeHosts[dragFrame] = host
            end
        end

        if dragFrame:IsFocused() then
            hovered = dragFrame
        end
    end

    -- in a docked group: docked to a bar, or has bars docked to it
    local grouped = {}

    for dragFrame, host in pairs(hosts) do
        grouped[dragFrame] = true
        grouped[host] = true
    end

    local function getMergeRoot(dragFrame)
        while mergeHosts[dragFrame] do
            dragFrame = mergeHosts[dragFrame]
        end

        return dragFrame
    end

    -- the hovered bar and everything docked under it: what a drag would move.
    -- they merge on their own, apart from the rest of the group
    local function isHighlighted(dragFrame)
        while dragFrame do
            if dragFrame == hovered then
                return true
            end

            dragFrame = hosts[dragFrame]
        end

        return false
    end

    for i, dragFrame in ipairs(activeDragFrames) do
        local neighbors = {}
        local seamNeighbors = {}
        local highlighted = isHighlighted(dragFrame)

        if not dragFrame:IsSelected() then
            local root = getMergeRoot(dragFrame)

            for j, other in ipairs(activeDragFrames) do
                local sameGroup = other ~= dragFrame
                    and other:IsOwnerShown() == dragFrame:IsOwnerShown()
                    and not other:IsSelected()
                    and getMergeRoot(other) == root
                    and isHighlighted(other) == highlighted

                if sameGroup then
                    tinsert(neighbors, other.frame)

                    if j < i then
                        tinsert(seamNeighbors, other.frame)
                    end
                end
            end
        end

        dragFrame:SetGroup({
            neighbors = neighbors,
            seamNeighbors = seamNeighbors,
            highlighted = highlighted,
            grouped = grouped[dragFrame] or false,
            -- the top of a group: others dock to it, and it docks to nothing
            host = (grouped[dragFrame] and not hosts[dragFrame]) or false
        })
    end
end

function OverlayUI:UpdateGrid()
    if ParentAddon:GetAlignmentGridEnabled() then
        self:DrawGrid()
    else
        self:ClearGrid()
    end
end

local function SetLinePoint(line, point, relFrame, relPoint, x, y)
    if PixelUtil then
        PixelUtil.SetPoint(line, point, relFrame, relPoint, x, y)
    else
        line:SetPoint(point, relFrame, relPoint, x, y)
    end
end

local function SetLineWidth(line, width)
    if PixelUtil then
        PixelUtil.SetWidth(line, width, 1)
    else
        line:SetWidth(width)
    end
end

local function SetLineHeight(line, height)
    if PixelUtil then
        PixelUtil.SetHeight(line, height, 1)
    else
        line:SetHeight(height)
    end
end

function OverlayUI:DrawGrid()
    self:ClearGrid()

    local parent = self.frame
    local cx, cy = parent:GetCenter()
	local spacing = (parent:GetHeight() / ParentAddon:GetAlignmentGridSize())

    -- draw center lines
    local cvLine = self:AcquireGridLine()
    cvLine:SetColorTexture(GRID_HIGHLIGHT_COLOR:GetRGBA())
    SetLineWidth(cvLine, GRID_LINE_THICKNESS)
    SetLinePoint(cvLine, 'TOP', parent, 'TOPLEFT', cx, 0)
    SetLinePoint(cvLine, 'BOTTOM', parent, 'BOTTOMLEFT', cx, 0)

    local chLine = self:AcquireGridLine()
    chLine:SetColorTexture(GRID_HIGHLIGHT_COLOR:GetRGBA())
    SetLineHeight(chLine, GRID_LINE_THICKNESS)
    SetLinePoint(chLine, 'LEFT', parent, 'BOTTOMLEFT', 0, cy)
    SetLinePoint(chLine, 'RIGHT', parent, 'BOTTOMRIGHT', 0, cy)

    -- draw vertical lines
    for x = spacing, cx, spacing do
        local line = self:AcquireGridLine()
        line:SetColorTexture(GRID_COLOR:GetRGBA())
        SetLineWidth(line, GRID_LINE_THICKNESS)
        SetLinePoint(line, 'TOP', parent, 'TOPLEFT', cx + x, 0)
        SetLinePoint(line, 'BOTTOM', parent, 'BOTTOMLEFT', cx + x, 0)

        line = self:AcquireGridLine()
        line:SetColorTexture(GRID_COLOR:GetRGBA())
        SetLineWidth(line, GRID_LINE_THICKNESS)
        SetLinePoint(line, 'TOP', parent, 'TOPLEFT', cx - x, 0)
        SetLinePoint(line, 'BOTTOM', parent, 'BOTTOMLEFT', cx - x, 0)
    end

    -- draw horizontal lines
    for y = spacing, cy, spacing do
        local line = self:AcquireGridLine()
        line:SetColorTexture(GRID_COLOR:GetRGBA())
        SetLineHeight(line, GRID_LINE_THICKNESS)
        SetLinePoint(line, 'LEFT', parent, 'BOTTOMLEFT', 0, cy + y)
        SetLinePoint(line, 'RIGHT', parent, 'BOTTOMRIGHT', 0, cy + y)

        line = self:AcquireGridLine()
        line:SetColorTexture(GRID_COLOR:GetRGBA())
        SetLineHeight(line, GRID_LINE_THICKNESS)
        SetLinePoint(line, 'LEFT', parent, 'BOTTOMLEFT', 0, cy - y)
        SetLinePoint(line, 'RIGHT', parent, 'BOTTOMRIGHT', 0, cy - y)
    end
end

function OverlayUI:ClearGrid()
    local activeLines = self.activeGridLines

    if activeLines then
        for i = #activeLines, 1, -1 do
            self:ReleaseGridLine(activeLines[i])
            activeLines[i] = nil
        end
    end
end

function OverlayUI:AcquireGridLine()
    local inactiveLines = self.inactiveGridLines

    -- restore
    local line = inactiveLines and inactiveLines[#inactiveLines]
    if line then
        inactiveLines[#inactiveLines] = nil
    else
        line = self.frame:CreateTexture(nil, 'BACKGROUND', nil, 7)
    end

    -- add
    local activeLines = self.activeGridLines
    if activeLines then
        activeLines[#activeLines+1] = line
    else
        self.activeGridLines = { line }
    end

    line:Show()
    return line
end

function OverlayUI:ReleaseGridLine(line)
    line:ClearAllPoints()
    line:Hide()

    local inactiveLines = self.inactiveGridLines
    if inactiveLines then
        inactiveLines[#inactiveLines+1] = line
    else
        self.inactiveGridLines = { line }
    end
end

function OverlayUI:ShowDragFrames()
    for _, frame in ParentAddon.Frame:GetAll() do
        self:AcquireDragFrame():SetOwner(frame)
    end

    self:UpdateShortNames()
end

-- short names have to differ from every other bar's, so they're worked out
-- together
function OverlayUI:UpdateShortNames()
    local activeDragFrames = self.activeDragFrames
    if not activeDragFrames then
        return
    end

    local names = {}

    for _, dragFrame in ipairs(activeDragFrames) do
        tinsert(names, dragFrame.name)
    end

    local shortNames = Addon:ShortenNames(names)

    for _, dragFrame in ipairs(activeDragFrames) do
        dragFrame:SetShortName(shortNames[dragFrame.name])
    end
end

function OverlayUI:HideDragFrames()
    local activeDragFrames = self.activeDragFrames

    if activeDragFrames then
        for i = #activeDragFrames, 1, -1 do
            self:ReleaseDragFrame(activeDragFrames[i])
            activeDragFrames[i] = nil
        end
    end
end

function OverlayUI:AcquireDragFrame()
    local inactiveDragFrames = self.inactiveDragFrames

    -- restore
    local frame = inactiveDragFrames and inactiveDragFrames[#inactiveDragFrames]
    if frame then
        inactiveDragFrames[#inactiveDragFrames] = nil
    else
        frame = Addon.DragFrame:Create(self.frame)
    end

    -- add
    local activeDragFrames = self.activeDragFrames
    if activeDragFrames then
        activeDragFrames[#activeDragFrames+1] = frame
    else
        self.activeDragFrames = { frame }
    end

    return frame
end

function OverlayUI:ReleaseDragFrame(frame)
    frame:SetOwner(nil)

    local inactiveFrames = self.inactiveDragFrames
    if inactiveFrames then
        inactiveFrames[#inactiveFrames+1] = frame
    else
        self.inactiveDragFrames = { frame }
    end
end

--------------------------------------------------------------------------------
-- exports
--------------------------------------------------------------------------------

Addon.OverlayUI = OverlayUI
