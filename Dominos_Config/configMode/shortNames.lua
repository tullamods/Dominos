--------------------------------------------------------------------------------
-- Short Names - short forms for bar names too wide for their bar, that
-- differ from every other bar's
--------------------------------------------------------------------------------

local _, Addon = ...
local L = Addon:GetLocale()

local ShortNames = {}

-- one utf-8 character, so localized names don't split mid character
local CHARACTER = '[%z\1-\127\194-\244][\128-\191]*'

-- words short forms leave out, since nearly every bar has them
local SKIPPED_WORDS = {}

for word in L.ShortNameSkippedWords:gmatch('%S+') do
    SKIPPED_WORDS[word:lower()] = true
end

local function getWords(name)
    local words = {}

    for word in name:gmatch('%S+') do
        if not SKIPPED_WORDS[word:lower()] then
            tinsert(words, word)
        end
    end

    -- a name made only of skipped words keeps them
    if #words == 0 then
        for word in name:gmatch('%S+') do
            tinsert(words, word)
        end
    end

    return words
end

local function firstCharacters(word, count)
    local result = ''
    local taken = 0

    for character in word:gmatch(CHARACTER) do
        result = result .. character
        taken = taken + 1

        if taken == count then
            break
        end
    end

    return result
end

-- a number stays whole, so numbered bars stay apart
local function getInitial(word)
    if tonumber(word) then
        return word
    end

    return firstCharacters(word, 1)
end

-- the short forms a name can take, tried in order until one doesn't clash
-- with another bar's:
-- 1. the first two letters ("Pet Bar" -> "Pe")
-- 2. the initials of the first two words ("Action Bar 1" -> "A1")
-- 3. more of the first word ("Act", "Acti", ...)
local function getShortNames(name)
    local words = getWords(name)
    local first = words[1]
    local shortNames = {}

    local function add(shortName)
        if shortName ~= shortNames[#shortNames] then
            tinsert(shortNames, shortName)
        end
    end

    add(firstCharacters(first, 2))

    if #words > 1 then
        add(getInitial(first) .. getInitial(words[2]))
    end

    for count = 3, strlenutf8(first) do
        add(firstCharacters(first, count))
    end

    return shortNames
end

-- short forms for a set of names, as name -> short. names that clash move on
-- to their next short form, until none do or they run out
function ShortNames:Get(names)
    local candidates = {}
    local picks = {}

    for _, name in ipairs(names) do
        candidates[name] = getShortNames(name)
        picks[name] = 1
    end

    while true do
        local counts = {}

        for name, pick in pairs(picks) do
            local shortName = candidates[name][pick]

            counts[shortName] = (counts[shortName] or 0) + 1
        end

        local changed = false

        for name, pick in pairs(picks) do
            local shortName = candidates[name][pick]

            if counts[shortName] > 1 and candidates[name][pick + 1] then
                picks[name] = pick + 1
                changed = true
            end
        end

        if not changed then
            break
        end
    end

    local shortNames = {}

    for name, pick in pairs(picks) do
        shortNames[name] = candidates[name][pick]
    end

    return shortNames
end

--------------------------------------------------------------------------------
-- Exports
--------------------------------------------------------------------------------

Addon.ShortNames = ShortNames
