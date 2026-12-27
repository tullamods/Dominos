-- Translates action slot addresses into Blizzard's action slots.
--
-- Action bars and paging work in addresses: bar N covers the addresses right
-- after bar N - 1, and paging moves a bar to other addresses. The map reorders
-- Blizzard's slots so that those addresses line up with Blizzard's own bars
-- (bar 2 is Blizzard's Action Bar 2), followed by everything else a bar can
-- page to: the main bar's pages, totems, and gamepad storage.
--
-- Addresses whose slots can't hold actions on this client map to slot 0, so
-- they show as empty instead of something unexpected. The map also names
-- addresses, and lists them in labeled regions, for anything that shows slots to
-- players.
--
--   Addresses  Slots      Blizzard's page
--   ---------  ---------  --------------------------------------------------
--   1-12       1-12       Action Bar 1
--   13-24      61-72      Action Bar 2
--   25-36      49-60      Action Bar 3
--   37-48      25-36      Action Bar 4
--   49-60      37-48      Action Bar 5
--   61-72      145-156    Action Bar 6
--   73-84      157-168    Action Bar 7
--   85-96      169-180    Action Bar 8
--   97-108     13-24      Action Page 2
--   109-156    73-120     Bonus Bars 1-4
--   157-168    121-132    Bonus Bar 5 (Skyriding on retail)
--   169-180    133-144    Totems: one set of 4 per summon spell, in the totem
--                         bar's order: earth, fire, water, air
--                         (Cata, Wrath and Forever only)
--   181-264    181-264    Gamepad Pages 1-3: a D-pad, then LT, RT and LT + RT,
--                         each a D-pad and buttons (gamepad UI only)
--   265-304    265-304    Gamepad Stance Bars 1-5: a D-pad and buttons each
--   305-360    305-360    Unused: assumed to be 7 more gamepad bars
--
-- Bars cover addresses 1-168. The rest is only reached by paging. What the
-- player's bars cover is named by bar, and the rest by Blizzard's pages. So with
-- 14 bars of 12, 109-120 is "Action Bar 10", and with 8 it's "Bonus Bar 1".
local AddonName, Addon = ...
local L = LibStub('AceLocale-3.0'):GetLocale(AddonName)

--------------------------------------------------------------------------------
-- Constants
--------------------------------------------------------------------------------

local NUM_ADDRESSES = 360

-- Blizzard's pages, by address page: Action Bars 1-8, then the pages they don't
-- show, with totems last, past the bars. later pages are the same in both
local ACTION_BAR_PAGES = { 1, 6, 5, 3, 4, 13, 14, 15, 2, 7, 8, 9, 10, 11, 12 }
local TOTEM_PAGE = 12

-- the rest go by page number, since Blizzard's bar numbers can clash with the
-- player's
local SPECIAL_PAGE_NAMES = {
    [7] = L.BonusBarRegion:format(1),
    [8] = L.BonusBarRegion:format(2),
    [9] = L.BonusBarRegion:format(3),
    [10] = L.BonusBarRegion:format(4),
    [11] = Addon:IsGameType('standard') and L.SkyridingRegion or L.BonusBarRegion:format(5),
    [TOTEM_PAGE] = L.TotemsRegion,
}

-- in slot order. each group goes left, top, right, bottom
local GAMEPAD_BAR_KEYS = { 'PADDLEFT', 'PADDUP', 'PADDRIGHT', 'PADDDOWN', 'PAD3', 'PAD4', 'PAD2', 'PAD1' }

-- by game type, not class, so it's the same for every character
local HAS_TOTEM_BAR = Addon:IsGameType('cata', 'wrath', 'forever')

-- also an address, since it's past the action pages
local FIRST_GAMEPAD_SLOT = C_GamepadUI
    and C_GamepadUI.GetFirstGamepadActionStorageSlotIndex
    and C_GamepadUI.GetFirstGamepadActionStorageSlotIndex()

--------------------------------------------------------------------------------
-- State
--------------------------------------------------------------------------------

---Where a button is, in Dominos' order
---@alias ActionAddress integer

---@alias ActionSlot integer

---A run of addresses to show players
---@class ActionSlotRegion
---@field section string
---@field label? string
---@field start ActionAddress
---@field length integer
---@field groupSize? integer keeps every this many addresses together

---@type table<ActionAddress, ActionSlot>
local availableSlots = {}

---@type table<ActionSlot, ActionAddress>
local addresses = {}

-- the rest is rebuilt by update, when the bar count or length changes:

---@type table<ActionAddress, string>
local addressNames

---By first address. Also names a gamepad bar's face buttons, which are part of a
---region
---@type table<ActionAddress, string>
local regionNames

---In address order
---@type ActionSlotRegion[]
local regions

---@type integer?
local builtBarCount

---@type integer?
local builtBarLength

--------------------------------------------------------------------------------
-- Slots
--------------------------------------------------------------------------------

local function isPageAvailable(page)
    if page == TOTEM_PAGE then
        return HAS_TOTEM_BAR
    end

    return page <= #ACTION_BAR_PAGES or FIRST_GAMEPAD_SLOT ~= nil
end

-- totem sets are stored fire first, but Blizzard's totem bar shows earth first
local function getTotemPageIndex(index)
    local totem = (index - 1) % NUM_MULTI_CAST_BUTTONS_PER_PAGE + 1

    return index - totem + SHAMAN_TOTEM_PRIORITIES[totem]
end

for address = 1, NUM_ADDRESSES do
    local addressPage = math.ceil(address / NUM_ACTIONBAR_BUTTONS)
    local page = ACTION_BAR_PAGES[addressPage] or addressPage
    local index = (address - 1) % NUM_ACTIONBAR_BUTTONS + 1

    if page == TOTEM_PAGE and HAS_TOTEM_BAR then
        index = getTotemPageIndex(index)
    end

    local slot = (page - 1) * NUM_ACTIONBAR_BUTTONS + index

    addresses[slot] = address

    if isPageAvailable(page) then
        availableSlots[address] = slot
    end
end

--------------------------------------------------------------------------------
-- Names and regions
--------------------------------------------------------------------------------

local function addRegion(section, label, start, length, groupSize)
    regions[#regions + 1] = {
        section = section,
        label = label,
        start = start,
        length = length,
        groupSize = groupSize
    }
end

-- must match ActionBar:GetBaseOffset
local function addBars(count, length)
    for bar = 1, count do
        local barName = L.ActionBarDisplayName:format(bar)
        local offset = (bar - 1) * length

        regionNames[offset + 1] = barName

        for index = 1, length do
            addressNames[offset + index] = L.BarButton:format(barName, index)
        end

        addRegion(L.ActionBarsRegion, barName, offset + 1, length)
    end
end

local function addTotemSets(address)
    for set = 1, NUM_MULTI_CAST_PAGES do
        local name = C_Spell.GetSpellName(TOTEM_MULTI_CAST_SUMMON_SPELLS[set]) or L.TotemSetRegion:format(set)

        regionNames[address] = name

        for index = 1, NUM_MULTI_CAST_BUTTONS_PER_PAGE do
            -- Blizzard numbers these in the totem bar's order
            local button = (set - 1) * NUM_MULTI_CAST_BUTTONS_PER_PAGE + index
            local totemName = _G['BINDING_NAME_MULTICASTACTIONBUTTON' .. button] or index

            addressNames[address + index - 1] = L.TotemSlotName:format(name, totemName)
        end

        addRegion(L.TotemsRegion, name, address, NUM_MULTI_CAST_BUTTONS_PER_PAGE, NUM_MULTI_CAST_BUTTONS_PER_PAGE)

        address = address + NUM_MULTI_CAST_BUTTONS_PER_PAGE
    end
end

-- a bar can end partway through a page, which then keeps its slot numbers but not
-- its start
local function addRemainingPages(first)
    for addressPage = math.ceil(first / NUM_ACTIONBAR_BUTTONS), #ACTION_BAR_PAGES do
        local page = ACTION_BAR_PAGES[addressPage]
        local name = SPECIAL_PAGE_NAMES[page] or L.ActionPageRegion:format(page)
        local offset = (addressPage - 1) * NUM_ACTIONBAR_BUTTONS
        local firstIndex = math.max(first - offset, 1)

        if firstIndex == 1 then
            regionNames[offset + 1] = name
        end

        for index = firstIndex, NUM_ACTIONBAR_BUTTONS do
            addressNames[offset + index] = L.RegionSlotName:format(name, index)
        end

        if page ~= TOTEM_PAGE then
            addRegion(L.ActionPagesRegion, name, offset + firstIndex, NUM_ACTIONBAR_BUTTONS - firstIndex + 1)
        elseif HAS_TOTEM_BAR then
            addTotemSets(offset + 1)
        end
    end
end

-- in the player's controller style: A, or Cross
local function getKeyName(key)
    return GetBindingText(key, true)
end

-- keyFormat adds a key to the name: "Gamepad Page 1 - LT + X"
local function addGamepadRegion(address, length, section, label, name, keyFormat)
    local groupSize = Constants.GamepadActionBarConstants.NUM_SLOTS_PER_GAMEPAD_ACTION_BAR_GROUP

    regionNames[address] = name

    if length > groupSize then
        regionNames[address + groupSize] = keyFormat:format(name, L.GamepadFaceRegion)
    end

    for index = 1, length do
        addressNames[address + index - 1] = keyFormat:format(name, getKeyName(GAMEPAD_BAR_KEYS[index]))
    end

    addRegion(section, label, address, length, groupSize)

    return address + length
end

local function addGamepadStorage()
    local K = Constants.GamepadActionBarConstants
    local groupSize = K.NUM_SLOTS_PER_GAMEPAD_ACTION_BAR_GROUP
    local barSize = K.NUM_SLOTS_PER_GAMEPAD_ACTION_BAR
    local address = FIRST_GAMEPAD_SLOT

    local lt = getKeyName('PADLTRIGGER')
    local rt = getKeyName('PADRTRIGGER')
    local modifiers = { lt, rt, L.GamepadModifiersRegion:format(lt, rt) }

    -- without a modifier, it's D-pad only: the face buttons are reserved for UI
    -- actions
    for i = 1, K.NUM_STANDARD_PAGES_PER_GAMEPAD_ACTION_BAR_PAGE_UNIT do
        local page = L.GamepadPageRegion:format(i)

        address = addGamepadRegion(address, groupSize, page, nil, page, L.GamepadBarKeys)

        for _, modifier in ipairs(modifiers) do
            local name = L.GamepadBarKeys:format(page, modifier)

            address = addGamepadRegion(address, barSize, page, modifier, name, L.GamepadModifiersRegion)
        end
    end

    for i = 1, K.NUM_GAMEPAD_STANCE_ACTION_BARS do
        local bar = L.GamepadStanceBarRegion:format(i)

        address = addGamepadRegion(address, barSize, L.GamepadStanceBarsRegion, bar, bar, L.GamepadBarKeys)
    end

    return address
end

-- assumed to be more gamepad storage
local function addUnused(first)
    local K = Constants.GamepadActionBarConstants
    local groupSize = K.NUM_SLOTS_PER_GAMEPAD_ACTION_BAR_GROUP
    local barSize = K.NUM_SLOTS_PER_GAMEPAD_ACTION_BAR

    for address = first, NUM_ADDRESSES, barSize do
        local length = math.min(barSize, NUM_ADDRESSES - address + 1)

        addRegion(L.UnusedRegion, L.SlotName:format(address), address, length, groupSize)
    end
end

-- the profile isn't there at load, so this waits for the first use
local function update()
    local count = Addon:NumBars()
    local length = Addon:GetActionBarLength()
    if count == builtBarCount and length == builtBarLength then
        return
    end

    builtBarCount = count
    builtBarLength = length
    addressNames = {}
    regionNames = {}
    regions = {}

    addBars(count, length)
    addRemainingPages(count * length + 1)

    if FIRST_GAMEPAD_SLOT then
        local firstUnused = addGamepadStorage()

        addUnused(firstUnused)
    end
end

--------------------------------------------------------------------------------
-- API
--------------------------------------------------------------------------------

local ActionSlotMap = {}

-- 0 if unavailable or out of range
function ActionSlotMap:GetSlot(address)
    return availableSlots[address] or 0
end

function ActionSlotMap:GetAddress(slot)
    return addresses[slot]
end

-- "Action Bar 10 Button 3", or "Slot 305" if it has no name
function ActionSlotMap:GetAddressName(address)
    update()

    return addressNames[address] or L.SlotName:format(address)
end

-- the address's name if no region starts there
function ActionSlotMap:GetRegionName(address)
    update()

    return regionNames[address] or self:GetAddressName(address)
end

-- a new table when they change. don't modify
function ActionSlotMap:GetRegions()
    update()

    return regions
end

function ActionSlotMap:GetNumAddresses()
    return NUM_ADDRESSES
end

Addon.ActionSlotMap = ActionSlotMap
