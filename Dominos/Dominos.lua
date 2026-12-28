-- Dominos.lua - The main driver for Dominos
local AddonName, AddonTable = ...
local Addon = LibStub('AceAddon-3.0'):NewAddon(AddonTable, AddonName, 'AceEvent-3.0', 'AceConsole-3.0')
local L = LibStub('AceLocale-3.0'):GetLocale(AddonName)
local KeyBound = LibStub('LibKeyBound-1.0')

local ADDON_VERSION = C_AddOns.GetAddOnMetadata(AddonName, 'Version')
local ADDON_WEBSITE = C_AddOns.GetAddOnMetadata(AddonName, 'X-Website') or AddonName
local CONFIG_ADDON_NAME = AddonName .. '_Config'
local BINDINGS_VERSION = 3

-- setup custom callbacks
Addon.callbacks = LibStub('CallbackHandler-1.0'):New(Addon)

-- how many action buttons we support, and what button to map keybinding presses
Addon.ACTION_BUTTON_COUNT = 14 * NUM_ACTIONBAR_BUTTONS

-- see https://warcraft.wiki.gg/wiki/WOW_PROJECT_ID
local GAME_TYPE
if type(GetGameType) == 'function' then
    GAME_TYPE = GetGameType()
elseif WOW_PROJECT_ID == WOW_PROJECT_MAINLINE then
    GAME_TYPE = 'standard'
elseif WOW_PROJECT_ID == WOW_PROJECT_CAMELOT then
    GAME_TYPE = 'forever'
elseif WOW_PROJECT_ID == WOW_PROJECT_CLASSIC then
    GAME_TYPE = 'vanilla'
elseif WOW_PROJECT_ID == WOW_PROJECT_BURNING_CRUSADE_CLASSIC then
    GAME_TYPE = 'tbc'
elseif WOW_PROJECT_ID == WOW_PROJECT_WRATH_CLASSIC then
    GAME_TYPE = 'wrath'
elseif WOW_PROJECT_ID == WOW_PROJECT_CATACLYSM_CLASSIC then
    GAME_TYPE = 'cata'
elseif WOW_PROJECT_ID == WOW_PROJECT_MISTS_CLASSIC then
    GAME_TYPE = 'mists'
else
    GAME_TYPE = 'unknown'
end

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------

function Addon:OnInitialize()
    if C_InputInterfaceStyle and C_InputInterfaceStyle.GetCurrentStyle() == Enum.InputDeviceInterfaceType.Gamepad then
        self:DisableForSession()
        return
    end

    local problem = self:GetSavedVariablesProblem()
    if problem then
        self:DisableForSession(problem)
        return
    end

    -- setup db
    self:CreateDatabase()
    self:UpgradeDatabase()

    -- register keybound callbacks
    KeyBound.RegisterCallback(self, 'LIBKEYBOUND_ENABLED')
    KeyBound.RegisterCallback(self, 'LIBKEYBOUND_DISABLED')

    -- debounce UPDATE_BINDINGS call
    self.UPDATE_BINDINGS = self:Debounce(self.UPDATE_BINDINGS, 0.1, self)
end

function Addon:OnEnable()
    self:MigrateBindings()
    self:RegisterEvent('UPDATE_BINDINGS')
    self:RegisterEvent("GAME_PAD_ACTIVE_CHANGED", "UPDATE_BINDINGS")
    self:RegisterEvent('PLAYER_REGEN_ENABLED')

    if C_HouseEditor then
        self:RegisterEvent('HOUSE_EDITOR_MODE_CHANGED', 'UpdateOverrideBindings')
    end

    self:Load()
end

-- configuration events
function Addon:OnUpgradeAddon(oldVersion, newVersion)
    self:Printf(L.Updated, ADDON_VERSION, GAME_TYPE)
end

-- binding events
function Addon:UPDATE_BINDINGS()
    self.Frame:ForEach('ForButtons', 'UpdateHotkeys')
    self:UpdateOverrideBindings()
end

function Addon:UpdateOverrideBindings()
    if InCombatLockdown() then
        self.overrideBindingsPending = true
    else
        self.overrideBindingsPending = nil
        self.Frame:ForEach('ForButtons', 'UpdateOverrideBindings')
    end
end

function Addon:PLAYER_REGEN_ENABLED()
    if self.overrideBindingsPending then
        self:UpdateOverrideBindings()
    end
end

function Addon:LIBKEYBOUND_ENABLED()
    self.Frame:ForEach('KEYBOUND_ENABLED')
end

function Addon:LIBKEYBOUND_DISABLED()
    self.Frame:ForEach('KEYBOUND_DISABLED')
end

-- profile events
function Addon:OnNewProfile(msg, db, name)
    self:Printf(L.ProfileCreated, name)
end

function Addon:OnProfileDeleted(msg, db, name)
    self:Printf(L.ProfileDeleted, name)
end

function Addon:OnProfileChanged(msg, db, name)
    self:Printf(L.ProfileLoaded, name)
    self:Load()
end

function Addon:OnProfileCopied(msg, db, name)
    self:Printf(L.ProfileCopied, name)
    self:Reload()
end

function Addon:OnProfileReset(msg, db)
    self:Printf(L.ProfileReset, db:GetCurrentProfile())
    self:Reload()
end

function Addon:OnProfileShutdown(msg, db, name)
    self:Unload()
end

--------------------------------------------------------------------------------
-- Layout Lifecycle
--------------------------------------------------------------------------------

-- Load is called when the addon is first enabled, and also whenever a profile
-- is loaded
function Addon:Load()
    self.callbacks:Fire('LAYOUT_LOADING')

    local function module_load(module, id)
        if not self.db.profile.modules[id] then
            return
        end

        -- once
        local f = module.OnFirstLoad
        if type(f) == 'function' then
            f(module)
            module.OnFirstLoad = nil
        end

        f = module.Load
        if type(f) == 'function' then
            f(module)
        end
    end

    for id, module in self:IterateModules() do
        local success, msg = pcall(module_load, module, id)
        if not success then
            self:Printf('Failed to load %s\n%s', module:GetName(), msg)
        end
    end

    self:GetModule('ButtonThemer'):Reskin()

    self.callbacks:Fire('LAYOUT_LOADED')
end

-- unload is called when we're switching profiles
function Addon:Unload()
    self.callbacks:Fire('LAYOUT_UNLOADING')

    local function module_unload(module, id)
        if not self.db.profile.modules[id] then
            return
        end

        local f = module.Unload
        if type(f) == 'function' then
            f(module)
        end
    end

    -- unload any module stuff
    for id, module in self:IterateModules() do
        local success, msg = pcall(module_unload, module, id)
        if not success then
            self:Printf('Failed to unload %s\n%s', module:GetName(), msg)
        end
    end

    self.callbacks:Fire('LAYOUT_UNLOADED')
end

function Addon:Reload()
    self:Unload()
    self:Load()
end

--------------------------------------------------------------------------------
-- Database Setup
--------------------------------------------------------------------------------

function Addon:GetSavedVariablesProblem()
    if not self.savedVariablesMigrated then
        return L.SavedVariablesNotMigrated:format(ADDON_WEBSITE)
    end

    -- also catches LoadSavedVariablesFirst not applying
    local sv = _G[AddonName .. 'DB']
    local version = type(sv) == 'table' and type(sv.global) == 'table' and sv.global.configVersion

    if type(version) ~= 'number' then
        return
    elseif version < self.DB_SCHEMA_VERSION then
        return L.SavedVariablesNotMigrated:format(ADDON_WEBSITE)
    elseif version > self.DB_SCHEMA_VERSION then
        return L.SavedVariablesTooNew
    end
end

-- leaves the saved variables untouched. code at file load still runs, so it
-- can't read self.db. read settings in Load, OnFirstLoad, or on LAYOUT_LOADED
function Addon:DisableForSession(message)
    self:SetEnabledState(false)

    -- for modules created later (Dominos_Cast, etc). SetDefaultModuleState
    -- can't be used once modules exist, but NewModule reads this field
    self.defaultModuleState = false

    for _, module in self:IterateModules() do
        module:SetEnabledState(false)
    end

    if message then
        print(('|cffff2020%s:|r %s'):format(AddonName, message))
    end
end

-- db actions
function Addon:CreateDatabase()
    local dbName = AddonName .. 'DB'
    local dbDefaults = self:GetDatabaseDefaults()
    local defaultProfileName = UnitClass('player')
    local db = LibStub('AceDB-3.0'):New(dbName, dbDefaults, defaultProfileName)

    local LibDualSpec = LibStub('LibDualSpec-1.0', true)

    if LibDualSpec then
        LibDualSpec:EnhanceDatabase(db, dbName)
    end

    db.RegisterCallback(self, 'OnNewProfile')
    db.RegisterCallback(self, 'OnProfileChanged')
    db.RegisterCallback(self, 'OnProfileCopied')
    db.RegisterCallback(self, 'OnProfileDeleted')
    db.RegisterCallback(self, 'OnProfileReset')
    db.RegisterCallback(self, 'OnProfileShutdown')

    self.db = db
end

function Addon:GetDatabaseDefaults()
    return {
        profile = {
            possessBar = self:IsGameType("vanilla") and "pet" or 1,
            -- if true, applies a default dominos skin to buttons
            -- when masque is not enabled
            applyButtonTheme = true,
            sticky = true,
            linkedOpacity = false,
            showEmptyButtons = false,
            showMacroText = true,
            showBindingText = true,
            showCounts = true,
            showEquippedItemBorders = true,
            showTooltips = true,
            showTooltipsCombat = true,
            showSpellGlows = true,
            showSpellAnimations = true,
            splitTotemBars = false,
            useOverrideUI = not self:IsGameType('vanilla'),

            ab = {
                -- Blizzard's action bars 1-8
                count = 8,
                length = NUM_ACTIONBAR_BUTTONS,
                rightClickUnit = "player"
            },

            -- spacing in screen pixels, unset until picked (see
            -- GetAlignmentGridSpacing). the old size (a line count) is ignored
            alignmentGrid = {
                enabled = not self:IsGameType("standard")
            },

            frames = {
            },

            minimap = {
                hide = false
            },

            -- what modules are enabled
            -- module[id] = enabled
            modules = { ['**'] = true }
        },

        global = {
            showActionBookWithSpellbook = true,

            -- feature flag: whether or not to directly use Blizzard's
            -- keybinding handlers. these are needed for Press and Hold casting
            -- support, but historically have made the codepath much more
            -- subject to taint.
            useBlizzardKeybindHandlers = true
        }
    }
end

function Addon:UpgradeDatabase()
    -- new databases
    if self.db.global.configVersion == nil then
        self.db.global.configVersion = self.DB_SCHEMA_VERSION
    end

    local addonVersion = self.db.global.addonVersion
    if addonVersion ~= ADDON_VERSION then
        self:OnUpgradeAddon(addonVersion, ADDON_VERSION)
        self.db.global.addonVersion = ADDON_VERSION
    end
end

-- migrate legacy bindings from LeftButton to HOTKEY
function Addon:MigrateBindings()
    local bindingSet = GetCurrentBindingSet()
    local dbIndex = bindingSet == 2 and "char" or "global"

    if self.db[dbIndex].bindingsVersion == BINDINGS_VERSION then return end

    --- @param command string the command to bind keys to
    --- @param ... string all the keys to remap
    --- @return boolean
    local function setBindings(command, ...)
        local saved = false

        for i = 1, select("#", ...) do
            if SetBinding(select(i, ...), command) then
                saved = true
            end
        end

        return saved
    end

    local legacy = 'CLICK ' .. AddonName .. 'ActionButton%d:LeftButton'
    local modern = 'CLICK ' .. AddonName .. 'ActionButton%d:HOTKEY'
    local migrated = false

    for i = 1, Addon.ACTION_BUTTON_COUNT do
        if setBindings(modern:format(i), GetBindingKey(legacy:format(i))) then
            migrated = true
        end
    end

    if migrated then
        SaveBindings(bindingSet)
    end

    self.db[dbIndex].bindingsVersion = BINDINGS_VERSION
end

--------------------------------------------------------------------------------
-- Profiles
--------------------------------------------------------------------------------

-- profile actions
function Addon:SaveProfile(name)
    local toCopy = self.db:GetCurrentProfile()
    if name and name ~= toCopy then
        self.db:SetProfile(name)
        self.db:CopyProfile(toCopy)
    end
end

function Addon:SetProfile(name)
    local profile = self:MatchProfile(name)
    if profile and profile ~= self.db:GetCurrentProfile() then
        self.db:SetProfile(profile)
    else
        self:Printf(L.InvalidProfile, name or 'null')
    end
end

function Addon:DeleteProfile(name)
    local profile = self:MatchProfile(name)
    if profile and profile ~= self.db:GetCurrentProfile() then
        self.db:DeleteProfile(profile)
    else
        self:Print(L.CantDeleteCurrentProfile)
    end
end

function Addon:CopyProfile(name)
    if name and name ~= self.db:GetCurrentProfile() then
        self.db:CopyProfile(name)
    end
end

function Addon:ResetProfile()
    self.db:ResetProfile()
end

function Addon:ListProfiles()
    self:Print(L.AvailableProfiles)

    local current = self.db:GetCurrentProfile()
    for _, k in ipairs(self.db:GetProfiles()) do
        if k == current then
            print(' - ' .. k, 1, 1, 0)
        else
            print(' - ' .. k)
        end
    end
end

function Addon:MatchProfile(name)
    name = name:lower()

    local nameRealm = name .. ' - ' .. GetRealmName():lower()
    local match

    for _, k in ipairs(self.db:GetProfiles()) do
        local key = k:lower()
        if key == name then
            return k
        elseif key == nameRealm then
            match = k
        end
    end

    return match
end

--------------------------------------------------------------------------------
-- Configuration UI
--------------------------------------------------------------------------------

function Addon:ShowOptionsFrame()
    if not self:IsConfigAddonEnabled() then
        return false
    end

    if self:LoadConfigAddon() then
        local dialog = LibStub('AceConfigDialog-3.0')

        dialog:Open(AddonName)
        dialog:SelectGroup(AddonName, "general")

        return true
    end

    return false
end

function Addon:ShowContextMenu(bar)
    if self:IsConfigAddonEnabled() and self:LoadConfigAddon() then
        self.Options.ContextMenus:Open(bar)
    end
end

-- no menu's open until the config addon loads
function Addon:HideContextMenu(bar)
    if self.Options then
        self.Options.ContextMenus:Close(bar)
    end
end

-- the action book, beside anchor if given
function Addon:ShowActionBook(anchor)
    if self:IsConfigAddonEnabled() and self:LoadConfigAddon() then
        self.Options:ShowActionBook(anchor)
    end
end

-- closes it, if it's beside anchor
function Addon:HideActionBook(anchor)
    if self.Options then
        self.Options:HideActionBook(anchor)
    end
end

function Addon:ToggleActionBook()
    if self:IsConfigAddonEnabled() and self:LoadConfigAddon() then
        self.Options:ToggleActionBook()
    end
end

function Addon:IsConfigAddonEnabled()
    local player = UnitName('player')

    return C_AddOns.GetAddOnEnableState(CONFIG_ADDON_NAME, player) > 0
end

function Addon:LoadConfigAddon()
    if not C_AddOns.IsAddOnLoaded(CONFIG_ADDON_NAME) then
        return C_AddOns.LoadAddOn(CONFIG_ADDON_NAME)
    end

    return true
end

--------------------------------------------------------------------------------
-- Configuration API
--------------------------------------------------------------------------------

-- frame settings

function Addon:SetFrameSets(id, sets)
    id = tonumber(id) or id

    self.db.profile.frames[id] = sets

    return self.db.profile.frames[id]
end

function Addon:GetFrameSets(id)
    return self.db.profile.frames[tonumber(id) or id]
end

-- binding mode
function Addon:SetBindingMode(enable)
    if enable and (not self:IsBindingModeEnabled()) then
        self:SetLock(true)
        KeyBound:Activate()
    elseif (not enable) and self:IsBindingModeEnabled() then
        KeyBound:Deactivate()
    end
end

function Addon:IsBindingModeEnabled()
    return KeyBound:IsShown()
end

function Addon:ToggleBindingMode()
    self:SetBindingMode(not self:IsBindingModeEnabled())
end

--------------------------------------------------------------------------------
-- frame commands
--------------------------------------------------------------------------------

-- sizing. Bars share ACTION_BUTTON_COUNT buttons: count * length can't be more
function Addon:SetActionBarSize(count, length)
    length = Clamp(floor(length), 1, self.ACTION_BUTTON_COUNT)
    count = Clamp(floor(count), 1, floor(self.ACTION_BUTTON_COUNT / length))

    local ab = self.db.profile.ab
    if count ~= ab.count or length ~= ab.length then
        ab.count = count
        ab.length = length
        self.callbacks:Fire('ACTIONBAR_COUNT_UPDATED', count)
    end
end

function Addon:NumBars()
    return self.db.profile.ab.count
end

function Addon:GetActionBarLength()
    return self.db.profile.ab.length
end

-- scale
function Addon:ScaleFrames(...)
    local numArgs = select('#', ...)
    local scale = tonumber(select(numArgs, ...))

    if scale and scale > 0 and scale <= 10 then
        for i = 1, numArgs - 1 do
            self.Frame:ForFrame(select(i, ...), 'SetFrameScale', scale)
        end
    end
end

-- columns
function Addon:SetColumnsForFrames(...)
    local numArgs = select('#', ...)
    local cols = tonumber(select(numArgs, ...))

    if cols then
        for i = 1, numArgs - 1 do
            self.Frame:ForFrame(select(i, ...), 'SetColumns', cols)
        end
    end
end

-- spacing
function Addon:SetSpacingForFrame(...)
    local numArgs = select('#', ...)
    local spacing = tonumber(select(numArgs, ...))

    if spacing then
        for i = 1, numArgs - 1 do
            self.Frame:ForFrame(select(i, ...), 'SetSpacing', spacing)
        end
    end
end

-- padding
function Addon:SetPaddingForFrames(...)
    local numArgs = select('#', ...)
    local pW, pH = select(numArgs - 1, ...)

    if tonumber(pW) and tonumber(pH) then
        for i = 1, numArgs - 2 do
            self.Frame:ForFrame(select(i, ...), 'SetPadding', tonumber(pW), tonumber(pH))
        end
    end
end

function Addon:ShowFrames(...)
    for i = 1, select('#', ...) do
        self.Frame:ForFrame(select(i, ...), 'ShowFrame')
    end
end

function Addon:HideFrames(...)
    for i = 1, select('#', ...) do
        self.Frame:ForFrame(select(i, ...), 'HideFrame')
    end
end

function Addon:ToggleFrames(...)
    for i = 1, select('#', ...) do
        self.Frame:ForFrame(select(i, ...), 'ToggleFrame')
    end
end

function Addon:SetOpacityForFrames(...)
    local numArgs = select('#', ...)
    local alpha = tonumber(select(numArgs, ...))

    if alpha and alpha >= 0 and alpha <= 1 then
        for i = 1, numArgs - 1 do
            self.Frame:ForFrame(select(i, ...), 'SetFrameAlpha', alpha)
        end
    end
end

function Addon:SetFadeForFrames(...)
    local numArgs = select('#', ...)
    local alpha = tonumber(select(numArgs, ...))

    if alpha and alpha >= 0 and alpha <= 1 then
        for i = 1, numArgs - 1 do
            self.Frame:ForFrame(select(i, ...), 'SetFadeMultiplier', alpha)
        end
    end
end

function Addon:SetClickThroughForFrames(...)
    local numArgs = select('#', ...)
    local enable = select(numArgs - 1, ...)

    for i = 1, numArgs - 2 do
        self.Frame:ForFrame(select(i, ...), 'SetClickThrough', tonumber(enable) == 1)
    end
end

--------------------------------------------------------------------------------
-- button features
--------------------------------------------------------------------------------

-- binding text
function Addon:SetShowBindingText(enable)
    enable = enable and true

    self.db.profile.showBindingText = enable
    self.Frame:ForEach('SetShowBindingText', enable)
end

function Addon:ShowingBindingText()
    return self.db.profile.showBindingText
end

-- show counts toggle
function Addon:SetShowCounts(enable)
    enable = enable and true

    self.db.profile.showCounts = enable
    self.Frame:ForEach('SetShowCounts', enable)
end

function Addon:ShowingCounts()
    return self.db.profile.showCounts
end

-- equipped item borders
function Addon:SetShowEquippedItemBorders(enable)
    enable = enable and true

    self.db.profile.showEquippedItemBorders = enable
    self.Frame:ForEach('SetShowEquippedItemBorders', enable)
end

function Addon:ShowingEquippedItemBorders()
    return self.db.profile.showEquippedItemBorders
end

-- empty button display
function Addon:SetShowEmptyButtons(enable)
    enable = enable and true

    self.db.profile.showEmptyButtons = enable and true
    self.Frame:ForEach('SetShowEmptyButtons', enable)
end

function Addon:ShowingEmptyButtons()
    return self.db.profile.showEmptyButtons and true
end

-- macro text
function Addon:SetShowMacroText(enable)
    enable = enable and true

    self.db.profile.showMacroText = enable
    self.Frame:ForEach('SetShowMacroText', enable)
end

function Addon:ShowingMacroText()
    return self.db.profile.showMacroText
end

-- spell animations
function Addon:SetShowSpellAnimations(enable)
    enable = enable and true

    self.db.profile.showSpellAnimations = enable
    self.callbacks:Fire("SHOW_SPELL_ANIMATIONS_CHANGED", enable)
end

function Addon:ShowingSpellAnimations()
    return self.db.profile.showSpellAnimations
end

-- spell overlay glows
function Addon:SetShowSpellGlows(enable)
    enable = enable and true

    self.db.profile.showSpellGlows = enable
    self.callbacks:Fire("SHOW_SPELL_GLOWS_CHANGED", enable)
end

function Addon:ShowingSpellGlows()
    return self.db.profile.showSpellGlows
end

-- tooltips
function Addon:SetShowTooltips(enable)
    self.db.profile.showTooltips = enable and true
    self:GetModule('Tooltips'):SetShowTooltips(enable)
end

function Addon:ShowingTooltips()
    return self.db.profile.showTooltips
end

function Addon:SetShowCombatTooltips(enable)
    self.db.profile.showTooltipsCombat = enable and true
    self:GetModule('Tooltips'):SetShowTooltipsInCombat(enable)
end

function Addon:ShowingTooltipsInCombat()
    return self.db.profile.showTooltipsCombat
end

-- right click selfcast
function Addon:SetRightClickUnit(unit)
    self.db.profile.ab.rightClickUnit = unit
    self.Frame:ForEach('SetRightClickUnit', unit)
end

function Addon:GetRightClickUnit()
    return self.db.profile.ab.rightClickUnit
end

-- button theming toggle
function Addon:SetThemeButtons(enable)
    self.db.profile.applyButtonTheme = enable and true
    self:GetModule('ButtonThemer'):Reskin()
end

function Addon:ThemingButtons()
    return self.db.profile.applyButtonTheme
end

function Addon:SetSplitTotemBars(enable)
    enable = enable and true or false

    if enable ~= self.db.profile.splitTotemBars then
        self.db.profile.splitTotemBars = enable
        self.callbacks:Fire('SPLIT_TOTEM_BARS_CHANGED', enable)
    end
end

function Addon:SplittingTotemBars()
    return self.db.profile.splitTotemBars
end

--------------------------------------------------------------------------------
-- override/vehicle ui
--------------------------------------------------------------------------------

-- override action bar selection
function Addon:SetOverrideBar(id)
    local prevBar = self:GetOverrideBar()

    self.db.profile.possessBar = id
    local newBar = self:GetOverrideBar()

    prevBar:UpdateOverrideBar()
    newBar:UpdateOverrideBar()

    self.callbacks:Fire('OVERRIDE_BAR_UPDATED', newBar)
end

function Addon:GetOverrideBar()
    return self.Frame:Get(self.db.profile.possessBar)
end

function Addon:SetUseOverrideUI(enable)
    self.db.profile.useOverrideUI = enable and true
    self.callbacks:Fire("USE_OVERRRIDE_UI_CHANGED", self:UsingOverrideUI())
end

function Addon:UsingOverrideUI()
    return self.db.profile.useOverrideUI and not self:IsGameType('vanilla')
end

--------------------------------------------------------------------------------
-- configuration mode settings
--------------------------------------------------------------------------------

-- configuration mode toggle
Addon.locked = true

function Addon:SetLock(locked)
    if InCombatLockdown() and (not locked) then
        return
    end

    if locked and (not self:Locked()) then
        self.locked = true
        self.callbacks:Fire('CONFIG_MODE_DISABLED')
    elseif (not locked) and self:Locked() then
        self.locked = false
        self:LoadConfigAddon()
        self.callbacks:Fire('CONFIG_MODE_ENABLED')
    end
end

function Addon:Locked()
    return self.locked
end

function Addon:ToggleLockedFrames()
    self:SetLock(not self:Locked())
end

-- sticky bars
function Addon:SetSticky(enable)
    self.db.profile.sticky = enable and true

    if not enable then
        self.Frame:ForEach('Place')
    end
end

function Addon:Sticky()
    return self.db.profile.sticky
end

-- minimap button
function Addon:SetShowMinimap(enable)
    self.db.profile.minimap.hide = not enable
    self:GetModule('Launcher'):Update()
end

function Addon:ShowingMinimap()
    return not self.db.profile.minimap.hide
end

function Addon:SetShowActionBookWithSpellbook(enable)
    self.db.global.showActionBookWithSpellbook = enable and true or false
end

function Addon:ShowingActionBookWithSpellbook()
    return self.db.global.showActionBookWithSpellbook
end

function Addon:UsingBlizzardKeybindHandlers()
    return self.db.global.useBlizzardKeybindHandlers
end

-- linked opacity
function Addon:SetLinkedOpacity(enable)
    self.db.profile.linkedOpacity = enable and true

    self.Frame:ForEach('UpdateMouseoverWatch')
    self.Frame:ForEach('UpdateAlpha')
end

function Addon:IsLinkedOpacityEnabled()
    return self.db.profile.linkedOpacity
end

-- alignment grid
function Addon:SetAlignmentGridEnabled(enable)
    self.db.profile.alignmentGrid.enabled = enable
    self.callbacks:Fire('ALIGNMENT_GRID_ENABLED', self:GetAlignmentGridEnabled())
end

function Addon:GetAlignmentGridEnabled()
    return self.db.profile.alignmentGrid.enabled and true
end

-- alignment grid - spacing, in screen pixels: any multiple of the step from
-- the min to the max. nothing under 32: with an 8px snap range, a denser grid
-- snaps everywhere, which is just rounding
Addon.ALIGNMENT_GRID_MIN_SPACING = 32
Addon.ALIGNMENT_GRID_MAX_SPACING = 256
Addon.ALIGNMENT_GRID_SPACING_STEP = 2

function Addon:IsAlignmentGridSpacing(spacing)
    return type(spacing) == 'number'
        and spacing >= self.ALIGNMENT_GRID_MIN_SPACING
        and spacing <= self.ALIGNMENT_GRID_MAX_SPACING
        and spacing % self.ALIGNMENT_GRID_SPACING_STEP == 0
end

-- until one's picked, about 17-22 rows whatever the resolution
local function getDefaultAlignmentGridSpacing()
    local _, height = GetPhysicalScreenSize()

    if height >= 1600 then
        return 128
    end

    return 64
end

-- a typed 33 becomes 34, rather than falling back to the default
function Addon:SetAlignmentGridSpacing(spacing)
    spacing = tonumber(spacing)

    if spacing then
        local step = self.ALIGNMENT_GRID_SPACING_STEP

        spacing = Round(spacing / step) * step
        spacing = Clamp(spacing, self.ALIGNMENT_GRID_MIN_SPACING, self.ALIGNMENT_GRID_MAX_SPACING)
    end

    -- only a change is saved. a control showing the current spacing (the help
    -- dialog's slider calls this when it's set to it) would otherwise save the
    -- default, and the profile would stop following the resolution
    if spacing == self:GetAlignmentGridSpacing() then
        return
    end

    self.db.profile.alignmentGrid.spacing = spacing
    self.callbacks:Fire('ALIGNMENT_GRID_SPACING_CHANGED', self:GetAlignmentGridSpacing())
end

function Addon:GetAlignmentGridSpacing()
    local spacing = tonumber(self.db.profile.alignmentGrid.spacing)

    if self:IsAlignmentGridSpacing(spacing) then
        return spacing
    end

    return getDefaultAlignmentGridSpacing()
end

--------------------------------------------------------------------------------
-- Utility Methods
--------------------------------------------------------------------------------

-- display the current addon build being used
function Addon:PrintVersion()
    self:Printf('%s-%s', ADDON_VERSION, GAME_TYPE)
end

-- check if we're running the addon on one of a given set of wow versions
function Addon:IsGameType(...)
    local build = GAME_TYPE

    for i = 1, select('#', ...) do
        if build == select(i, ...):lower() then
            return true
        end
    end

    return false
end

function Addon.OnLaunch(_, button)
    if button == 'LeftButton' then
        if IsShiftKeyDown() then
            Addon:ToggleBindingMode()
        else
            Addon:ToggleLockedFrames()
        end
    elseif button == 'RightButton' then
        Addon:ShowOptionsFrame()
    end
end

-- expose Dominos as a global
_G[AddonName] = Addon
