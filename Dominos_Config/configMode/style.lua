--------------------------------------------------------------------------------
-- Style - config mode's draw order, all in one place: hidden bars below shown
-- ones, each by its bar's strata and level, then the raised bar, then the
-- snap guides
--------------------------------------------------------------------------------

local _, Addon = ...

local Style = {}

Style.STRATA = 'DIALOG'

-- by the bar's strata. display levels (up to 200) go on top, so strata don't
-- overlap. hidden bars go below every shown one
Style.HIDDEN_STRATA_LEVELS = { BACKGROUND = 0, LOW = 200, MEDIUM = 400, HIGH = 600 }
Style.SHOWN_STRATA_LEVELS = { BACKGROUND = 1000, LOW = 2000, MEDIUM = 3000, HIGH = 4000 }

-- focused or selected bars come forward, so nothing covers them
Style.RAISED_LEVEL = 5000

Style.SNAP_LEVEL = Style.RAISED_LEVEL + 1

-- the level when nothing raises it
function Style:GetBaseFrameLevel(barSnapshot)
    local strataLevels = barSnapshot.shown and self.SHOWN_STRATA_LEVELS or self.HIDDEN_STRATA_LEVELS

    return strataLevels[barSnapshot.strata] + barSnapshot.level
end

--------------------------------------------------------------------------------
-- Exports
--------------------------------------------------------------------------------

Addon.Style = Style
