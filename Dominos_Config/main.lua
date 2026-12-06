local AddonName, AddonTable = ...
local Addon = LibStub('AceAddon-3.0'):NewAddon(AddonTable, AddonName, 'AceEvent-3.0', 'AceConsole-3.0')
local ParentAddonName = C_AddOns.GetAddOnDependencies(AddonName)
local ParentAddon = LibStub('AceAddon-3.0'):GetAddon(ParentAddonName)

--------------------------------------------------------------------------------
-- Interface Options Menu
--------------------------------------------------------------------------------

Addon.optionsMenuPanels = { }

function Addon:OnEnable()
    ParentAddon.callbacks:Fire('OPTIONS_MENU_LOADING', self)

    -- register ace config options
    LibStub('AceConfig-3.0'):RegisterOptionsTable(
        ParentAddonName,
        function()
            local options = {
                type = 'group',
                name = ParentAddonName,
                childGroups = "tab",
                args = {}
            }

            for _, panel in self:GetOptionsPanels() do
                if panel.options then
                    options.args[panel.key] = panel.options
                end
            end

            return options
        end
    )


    ParentAddon.callbacks:Fire('OPTIONS_MENU_LOADED', self)
end

-- shows the first options panel frame we have
function Addon:ShowPrimaryOptionsPanel()
    local dialog = LibStub('AceConfigDialog-3.0')

    dialog:Open(ParentAddonName)
    dialog:SelectGroup(ParentAddonName, self.optionsMenuPanels[1].key)
end

function Addon:AddOptionsPanelOptions(key, options)
    return table.insert(self.optionsMenuPanels, {key = key, options = options})
end

function Addon:AddOptionsPanelFrame(key, frame)
    return table.insert(self.optionsMenuPanels, {key = key, frame = frame})
end

function Addon:GetOptionsPanels()
    return ipairs(self.optionsMenuPanels)
end

--------------------------------------------------------------------------------
-- Utility Methods
--------------------------------------------------------------------------------

function Addon:GetParent()
    return ParentAddon
end

function Addon:GetLocale()
    return LibStub("AceLocale-3.0"):GetLocale(ParentAddonName .. '-Config')
end

function Addon:IsGameType(...)
    return ParentAddon:IsGameType(...)
end

-- snap to whole pixels. mists, tbc, and vanilla lack it
local function roundToPixels(region)
    if region.SetRoundLayoutToNearestPixel then
        region:SetRoundLayoutToNearestPixel(true)
    end
end

-- a texture drawn at whole screen pixels, so edges stay sharp at any ui scale
function Addon:CreateCrispTexture(parent, layer, subLevel)
    local texture = parent:CreateTexture(nil, layer, nil, subLevel)

    texture:SetSnapToPixelGrid(false)
    texture:SetTexelSnappingBias(0)
    roundToPixels(texture)

    return texture
end

-- UIParent's size in whole pixels. bars are all on UIParent, so it's what
-- they move within, and what snapping and the grid line up to
function Addon:GetScreenPixelSize()
    local pixel = ParentAddon:PixelsToUI(UIParent, 1)

    return Round(UIParent:GetWidth() / pixel), Round(UIParent:GetHeight() / pixel)
end

-- a top left, from the screen's top left, as config mode shows it
function Addon:FormatPositionText(x, y, undocked)
    local text = ('(%d, %d)'):format(x, y)

    if undocked then
        return self:GetLocale().Undocked .. ' ' .. text
    end

    return text
end

function Addon:GetBarPositionText(bar, undocked)
    local x, y = bar:GetPixelPosition()

    return self:FormatPositionText(x, y, undocked)
end

-- a line a pixel thick, at pixels from the parent's left if vertical, else
-- from its bottom. from and to bound it, or it runs the parent's length.
-- pixel: one pixel in ui units
function Addon:PlacePixelLine(line, parent, vertical, at, pixel, from, to)
    local offset = at * pixel

    line:ClearAllPoints()

    if vertical then
        if from then
            line:SetPoint('BOTTOMLEFT', parent, 'BOTTOMLEFT', offset, from * pixel)
            line:SetHeight((to - from) * pixel)
        else
            line:SetPoint('TOPLEFT', parent, 'TOPLEFT', offset, 0)
            line:SetPoint('BOTTOMLEFT', parent, 'BOTTOMLEFT', offset, 0)
        end

        line:SetWidth(pixel)
    else
        if from then
            line:SetPoint('BOTTOMLEFT', parent, 'BOTTOMLEFT', from * pixel, offset)
            line:SetWidth((to - from) * pixel)
        else
            line:SetPoint('BOTTOMLEFT', parent, 'BOTTOMLEFT', 0, offset)
            line:SetPoint('BOTTOMRIGHT', parent, 'BOTTOMRIGHT', 0, offset)
        end

        line:SetHeight(pixel)
    end
end

-- a line fills the pixel after its position, so one on the screen's right or
-- top edge would sit just off screen. pulled back inside
function Addon:KeepPixelLineOnScreen(at, size)
    return Clamp(at, 0, size - 1)
end

--------------------------------------------------------------------------------
-- Exports
--------------------------------------------------------------------------------

ParentAddon.Options = Addon
