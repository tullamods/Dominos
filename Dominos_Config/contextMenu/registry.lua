-- the options shared by bars' context menus, by name. definitions are tables
-- of widget settings; get, set, available, enabled, min, max and items are a
-- method name on the bar or a function of the bar, and min, max and items can
-- also be plain values. softLimits is explained in controls/slider.lua

local _, Addon = ...
local ParentAddon = Addon:GetParent()
local L = Addon:GetLocale()

local MAX_BAR_HEIGHT_PIXELS = 64

-- combines the left to right and top to bottom settings into the direction
-- buttons fill the grid in
local LAYOUT_DIRECTION_ITEMS = {
    { value = "TOPLEFT", text = L.LayoutRightDown, leftToRight = true, topToBottom = true },
    { value = "TOPRIGHT", text = L.LayoutLeftDown, leftToRight = false, topToBottom = true },
    { value = "BOTTOMLEFT", text = L.LayoutRightUp, leftToRight = true, topToBottom = false },
    { value = "BOTTOMRIGHT", text = L.LayoutLeftUp, leftToRight = false, topToBottom = false }
}

-- common show state macro conditionals, so that people don't need to write
-- them by hand
local SHOW_PRESET_ITEMS = {
    { value = "ALWAYS", text = L.ShowAlways, conditions = "" },
    { value = "NEVER", text = L.ShowNever, conditions = "hide" },
    { value = "COMBAT", text = L.ShowInCombat, conditions = "[combat]show;hide" },
    { value = "NOCOMBAT", text = L.ShowOutOfCombat, conditions = "[nocombat]show;hide" },
    { value = "TARGET", text = L.ShowWithTarget, conditions = "[@target,exists]show;hide" },
    { value = "COMBAT_OR_TARGET", text = L.ShowInCombatOrWithTarget, conditions = "[combat][@target,exists]show;hide" },
    { value = "NOMOUNT", text = L.ShowNotMounted, conditions = "[nomounted]show;hide" }
}

local SHOW_PRESET_CUSTOM = { value = "CUSTOM", text = L.ShowCustom }

local function getShowPreset(bar)
    local conditions = bar:GetUserDisplayConditions() or ""

    for _, item in ipairs(SHOW_PRESET_ITEMS) do
        if item.conditions == conditions then
            return item
        end
    end

    return SHOW_PRESET_CUSTOM
end

-- layout settings have no effect on a bar that can only have one button
local function canHaveMultipleButtons(bar)
    return bar:MaxLength() > 1
end

-- width and height are shown as screen pixels but stored in ui units, so the
-- same stored size shows a different number when the bar's scale changes
local function toPixels(bar, uiUnits)
    return Round(uiUnits * bar:GetEffectiveScale() / PixelUtil.GetPixelToUIUnitFactor())
end

local function fromPixels(bar, pixels)
    return ParentAddon:PixelsToUI(bar, pixels)
end

local Controls = {}

-- the General panel
Controls.ColumnsSlider = {
    type = 'slider',
    name = L.NumColumns,
    available = canHaveMultipleButtons,
    min = 1,
    max = 'MaxColumns',
    get = 'NumColumns',
    set = 'SetColumns'
}

Controls.SpacingSlider = {
    type = 'slider',
    name = L.Spacing,
    available = canHaveMultipleButtons,
    min = -16,
    max = 32,
    softLimits = true,
    get = 'GetSpacing',
    set = 'SetSpacing'
}

Controls.RowOffsetSlider = {
    type = 'slider',
    name = L.RowOffset,
    available = canHaveMultipleButtons,
    min = function(bar) return -bar:GetRowOffsetLimit() end,
    max = 'GetRowOffsetLimit',
    softLimits = true,
    get = 'GetRowOffset',
    set = 'SetRowOffset'
}

Controls.RowSpacingSlider = {
    type = 'slider',
    name = L.RowSpacing,
    available = canHaveMultipleButtons,
    min = function(bar) return -bar:GetRowSpacingLimit() end,
    max = 'GetRowSpacingLimit',
    softLimits = true,
    get = 'GetRowSpacing',
    set = 'SetRowSpacing'
}

Controls.PaddingSlider = {
    type = 'slider',
    name = L.Padding,
    min = -16,
    max = 32,
    softLimits = true,
    get = 'GetPadding',
    set = 'SetPadding'
}

Controls.ScaleSlider = {
    type = 'slider',
    name = L.Scale,
    min = 50,
    max = 200,
    get = function(bar) return Round(bar:GetFrameScale() * 100) end,
    set = function(bar, value) bar:SetFrameScale(value / 100) end
}

Controls.OpacitySlider = {
    type = 'slider',
    name = L.Opacity,
    get = function(bar) return Round(bar:GetFrameAlpha() * 100) end,
    set = function(bar, value) bar:SetFrameAlpha(value / 100) end
}

Controls.WidthSlider = {
    type = 'slider',
    name = L.Width,
    min = 1,
    max = function() return (GetPhysicalScreenSize()) end,
    softLimits = true,
    get = function(bar) return toPixels(bar, bar:GetDesiredWidth()) end,
    set = function(bar, value) bar:SetDesiredWidth(fromPixels(bar, value)) end
}

Controls.HeightSlider = {
    type = 'slider',
    name = L.Height,
    min = 1,
    max = MAX_BAR_HEIGHT_PIXELS,
    softLimits = true,
    get = function(bar) return toPixels(bar, bar:GetDesiredHeight()) end,
    set = function(bar, value) bar:SetDesiredHeight(fromPixels(bar, value)) end
}

-- the Visibility panel
Controls.ShowPresetDropdown = {
    type = 'dropdown',
    name = L.Preset,
    -- custom is only listed while the bar's conditions match no preset, to
    -- describe what is in the custom conditions box. it can't be picked
    items = function(bar)
        if getShowPreset(bar) == SHOW_PRESET_CUSTOM then
            local items = { unpack(SHOW_PRESET_ITEMS) }
            tinsert(items, SHOW_PRESET_CUSTOM)
            return items
        end

        return SHOW_PRESET_ITEMS
    end,
    get = function(bar)
        return getShowPreset(bar).value
    end,
    set = function(bar, value)
        for _, item in ipairs(SHOW_PRESET_ITEMS) do
            if item.value == value then
                bar:SetUserDisplayConditions(item.conditions)
                return
            end
        end
    end
}

Controls.ShowStatesText = {
    type = 'text',
    name = L.CustomConditions,
    tooltip = L.ShowStatesDescription,
    numLines = 3,
    -- a malformed conditional parses to nil. appending a catch-all clause (;_)
    -- means a well formed one always returns something, even if nothing matches
    validate = function(text)
        return text == '' or SecureCmdOptionParse(text .. ';_') ~= nil
    end,
    get = 'GetUserDisplayConditions',
    set = 'SetUserDisplayConditions'
}

Controls.FadedOpacitySlider = {
    type = 'slider',
    name = L.FadedOpacity,
    tooltip = L.FadedOpacityTooltip,
    get = function(bar) return Round(bar:GetFadeMultiplier() * 100) end,
    set = function(bar, value) bar:SetFadeMultiplier(value / 100) end
}

Controls.FadeInDelaySlider = {
    type = 'slider',
    name = L.FadeInDelay,
    min = 0,
    max = 5,
    softLimits = true,
    step = 0.1,
    get = function(bar) return Round(bar:GetFadeInDelay() * 10) / 10 end,
    set = function(bar, value) bar:SetFadeInDelay(value) end
}

Controls.FadeInTimeSlider = {
    type = 'slider',
    name = L.FadeInTime,
    min = 0.1,
    max = 5,
    softLimits = true,
    step = 0.1,
    get = function(bar) return Round(bar:GetFadeInDuration() * 10) / 10 end,
    set = function(bar, value) bar:SetFadeInDuration(value) end
}

Controls.FadeOutDelaySlider = {
    type = 'slider',
    name = L.FadeOutDelay,
    min = 0,
    max = 5,
    softLimits = true,
    step = 0.1,
    get = function(bar) return Round(bar:GetFadeOutDelay() * 10) / 10 end,
    set = function(bar, value) bar:SetFadeOutDelay(value) end
}

Controls.FadeOutTimeSlider = {
    type = 'slider',
    name = L.FadeOutTime,
    min = 0.1,
    max = 5,
    softLimits = true,
    step = 0.1,
    get = function(bar) return Round(bar:GetFadeOutDuration() * 10) / 10 end,
    set = function(bar, value) bar:SetFadeOutDuration(value) end
}

-- the Advanced panel
Controls.LayoutDirectionDropdown = {
    type = 'dropdown',
    name = L.LayoutDirection,
    available = canHaveMultipleButtons,
    items = LAYOUT_DIRECTION_ITEMS,
    get = function(bar)
        local leftToRight = bar:GetLeftToRight()
        local topToBottom = bar:GetTopToBottom()

        for _, item in ipairs(LAYOUT_DIRECTION_ITEMS) do
            if item.leftToRight == leftToRight and item.topToBottom == topToBottom then
                return item.value
            end
        end
    end,
    set = function(bar, value)
        for _, item in ipairs(LAYOUT_DIRECTION_ITEMS) do
            if item.value == value then
                bar:SetLeftToRight(item.leftToRight)
                bar:SetTopToBottom(item.topToBottom)
                return
            end
        end
    end
}

Controls.ClickThroughCheck = {
    type = 'check',
    name = L.ClickThrough,
    available = 'CanClickThrough',
    get = 'GetClickThrough',
    set = 'SetClickThrough'
}

Controls.ShowInOverrideUICheck = {
    type = 'check',
    name = L.ShowInOverrideUI,
    available = 'CanShowInOverrideUI',
    get = 'GetShowInOverrideUI',
    set = 'SetShowInOverrideUI'
}

Controls.ShowInPetBattleUICheck = {
    type = 'check',
    name = L.ShowInPetBattleUI,
    available = 'CanShowInPetBattleUI',
    get = 'GetShowInPetBattleUI',
    set = 'SetShowInPetBattleUI'
}

-- headers in the Advanced panel that other menus insert controls next to
Controls.BehaviorHeader = {
    type = 'header',
    name = 'Behavior'
}

Controls.DrawOrderHeader = {
    type = 'header',
    name = 'DrawOrder'
}

Controls.FrameStrataDropdown = {
    type = 'dropdown',
    name = L.FrameStrata,
    items = {
        { value = "BACKGROUND", text = L["FrameStrata_BACKGROUND"] },
        { value = "LOW", text = L["FrameStrata_LOW"] },
        { value = "MEDIUM", text = L["FrameStrata_MEDIUM"] },
        { value = "HIGH", text = L["FrameStrata_HIGH"] }
    },
    get = 'GetDisplayLayer',
    set = 'SetDisplayLayer'
}

Controls.FrameLevelSlider = {
    type = 'slider',
    name = L.FrameLevel,
    min = 1,
    max = 200,
    get = 'GetDisplayLevel',
    set = 'SetDisplayLevel'
}

-- fonts, for bars with Get/SetFontID, Get/SetFontSize and Get/SetFontOutline.
-- the default entry is the stock font
Controls.FontDropdown = {
    type = 'font',
    name = L.Font,
    default = DEFAULT,
    get = 'GetFontID',
    set = 'SetFontID'
}

Controls.FontOutlineDropdown = {
    type = 'dropdown',
    name = L.FontOutline,
    items = {
        { value = '', text = L.FontOutline_NONE },
        { value = 'OUTLINE', text = L.FontOutline_OUTLINE },
        { value = 'THICKOUTLINE', text = L.FontOutline_THICKOUTLINE }
    },
    get = 'GetFontOutline',
    set = 'SetFontOutline'
}

Controls.FontSizeSlider = {
    type = 'slider',
    name = L.FontSize,
    min = 6,
    max = 32,
    softLimits = true,
    get = 'GetFontSize',
    set = 'SetFontSize'
}

Addon.Controls = Controls
