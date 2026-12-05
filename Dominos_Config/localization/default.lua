-------------------------------------------------------------------------------
-- Dominos Config Localization
-- English (Default)
-------------------------------------------------------------------------------

local L = LibStub("AceLocale-3.0"):NewLocale("Dominos-Config", "enUS", true)

-- general options
L.ActionBarBehavior = "Action Bar Behavior"
L.ActionBarNumber = HUD_EDIT_MODE_ACTION_BAR_LABEL
L.ActionBarSize = "Action Bar Size"
L.ActionBarSizeCustom = "Custom (%dx%d)"
L.ActionBarSizeDesc = "Changes your action bar layout"
L.ActionBarSizeValue = "%dx%d"
L.ActionButtonLookAndFeel = "Action Button Look & Feel"
L.EnterBindingMode = "Bind Keys..."
L.EnterConfigMode = "Configure Bars..."
L.LinkedOpacity = "Docked Bars Inherit Visibility"
L.LinkedOpacityTooltip = "When enabled, docked bars inherit the visibility and opacity settings of the bar they're attached to"
L.ManageActions = "Manage Actions..."
L.OutOfCombat = HUD_EDIT_MODE_SETTING_ACTION_BAR_VISIBLE_SETTING_OUT_OF_COMBAT
L.PossessBar = "Override Bar"
L.PossessBarDesc = "What action bar to display special actions on when possessing an enemy and in certain encounters"
L.RCUFocus = FOCUS
L.RCUPlayer = "Self"
L.RCUToT = SHOW_TARGET_OF_TARGET_TEXT
L.RightClickUnit = "Right Click Target"
L.ShowBindingText = "Show Binding Text"
L.ShowCountText = "Show Count Text"
L.ShowEmptyButtons = HUD_EDIT_MODE_SETTING_ACTION_BAR_ALWAYS_SHOW_BUTTONS
L.ShowEquippedItemBorders = "Show Equipped Item Borders"
L.ShowMacroText = "Show Macro Text"
L.ShowMinimapButton = "Show Minimap Button"
L.ShowOverrideUI = "Use Blizzard Override Action Bar"
L.ShowOverrideUIDesc = "Display the Blizzard override UI when piloting a vehicle, and other situations"
L.ShowSpellAnimations = "Show Spell Animations"
L.ShowSpellGlows = "Show Spell Overlay Glows"
L.ShowTooltips = "Show Tooltips"
L.ShowTotemRecall = "Show Totemic Recall"
L.ShowTotems = "Show Totem Slots"
L.SplitTotemBars = "Split Totem Bars"
L.StickyBars = HUD_EDIT_MODE_ENABLE_SNAP
L.ThemeActionButtons = "Theme Action Buttons (Requires Reload)"
L.ThemeActionButtonsDesc = "Applies some custom style adjustments to action buttons when enabled, and leave them untouched when not"

-- action button coloring
L.Color = COLOR
L.Colors = COLORS

-- profiles
L.CopyProfile = "Copy Profile..."
L.Profiles = "Profiles"
L.ResetProfile = "Reset Profile..."
L.Set = "Set"

-- bar menus
L.Advanced = ADVANCED_LABEL
L.Appearance = APPEARANCE_LABEL
L.Bar = "Bar %d"
L.Behavior = "Behavior"
L.ClickThrough = "Enable Click Through"
L.Header_Bar = "Bar"
L.Header_Text = "Text"
L.Border = "Border"
L.Content = "Content"
L.Show = SHOW
L.Style = "Style"
L.BorderSize = "Size"
L.ColorResetTip = "Right click or Shift click to reset"
L.DrawOrder = "Draw Order"
L.Enable = ENABLE
L.FadedOpacity = "Faded Opacity"
L.FadedOpacityTooltip = "Opacity when the mouse isn't over the bar, as a percentage of its normal opacity. Show conditions with an opacity value take priority."
L.FadeInDelay = "Fade In Delay (s)"
L.FadeInTime = "Fade In Time (s)"
L.FadeOutDelay = "Fade Out Delay (s)"
L.FadeOutTime = "Fade Out Time (s)"
L.Font = "Font"
L.FontOutline = "Font Outline"
L.FontOutline_NONE = NONE
L.FontOutline_OUTLINE = "Thin"
L.FontOutline_THICKOUTLINE = "Thick"
L.FontSize = "Font Size"
L.FrameLevel = "Frame Level"
L.FrameStrata = "Frame Strata"
L.FrameStrata_BACKGROUND = BACKGROUND
L.FrameStrata_HIGH = HIGH
L.FrameStrata_LOW = LOW
L.FrameStrata_MEDIUM = "Medium"
L.General = GENERAL
L.Height = "Height"
L.Layout = "Layout"
L.LayoutDirection = HUD_EDIT_MODE_SETTING_MICRO_MENU_ORDER or "Order"
L.LayoutLeftDown = "Top Right"
L.LayoutLeftUp = "Bottom Right"
L.LayoutRightDown = "Top Left"
L.LayoutRightUp = "Bottom Left"
L.MouseoverFading = "Mouseover Fading"
L.NumButtons = "# of Buttons"
L.NumColumns = HUD_EDIT_MODE_SETTING_ACTION_BAR_NUM_COLUMNS
L.Opacity = OPACITY
L.Padding = "Padding"
L.Preset = "Preset"
L.RowOffset = "Row Offset"
L.RowSpacing = "Row Spacing"
L.Scale = "Scale"
L.Spacing = "Spacing"
L.Texture = "Texture"
L.Visibility = "Visibility"
L.Width = "Width"

-- bar specific
L.BagBarShowBags = "Show Bag Slots"
L.BagBarShowKeyRing = "Show Keyring"
L.ExtraBarShowBlizzardTexture = "Show Blizzard Texture"
L.ShowInOverrideUI = "Show With Override UI"
L.ShowInPetBattleUI = "Show With Pet Battle UI"

-- show states
L.CustomConditions = "Macro Conditionals"
L.ShowAlways = HUD_EDIT_MODE_SETTING_ACTION_BAR_VISIBLE_SETTING_ALWAYS
L.ShowCustom = CUSTOM
L.ShowInCombat = HUD_EDIT_MODE_SETTING_ACTION_BAR_VISIBLE_SETTING_IN_COMBAT
L.ShowInCombatOrWithTarget = "In Combat or With Target"
L.ShowNever = HUD_EDIT_MODE_SETTING_ACTION_BAR_VISIBLE_SETTING_HIDDEN
L.ShowNotMounted = "When Not Mounted"
L.ShowOutOfCombat = HUD_EDIT_MODE_SETTING_ACTION_BAR_VISIBLE_SETTING_OUT_OF_COMBAT
L.ShowStates = "Show States"
L.ShowStatesDescription = "Enter a macro conditional that results in show, hide, or an opacity value from 0 to 100. For example: [combat]100;50"
L.ShowWithTarget = "With Target"

-- paging
L.BarInState = "%s in %s"
L.BarState = "%s: %s"
L.Modifiers = "Modifiers"
L.Paging = "Paging"
L.PagingClear = "Clear"
L.PagingUnavailable = "%s (unavailable)"
L.PagingUnset = "Unset"
L.QuickPaging = "Quick Paging"
L.Targeting = BINDING_HEADER_TARGETING

-- action book
L.ActionBook = "Action Book"
L.ShowWithSpellbook = "Show with Spellbook"

-- config mode
-- left out of short bar names, space separated
L.ShortNameSkippedWords = "Bar Bars"
L.AlignmentGridSpacing = "Grid Spacing"
L.AlignmentGridSpacingTooltip = "How far apart grid lines are."
L.SkipSnapTip = "Hold %s while dragging to place without snapping"
L.CycleBarsTip = "Shift scroll to cycle between bars under the cursor"
L.ConfigMode = 'Configuration Mode'
L.ConfigModeHelp = 'Drag any bar to move it. Right click or Shift click to configure. Middle click or Shift right click to toggle visibility.'
L.Hidden = HUD_EDIT_MODE_SETTING_ACTION_BAR_VISIBLE_SETTING_HIDDEN
L.HideBar = 'Middle click or Shift right click to hide'
L.KeyboardMovementTip = 'Use movement or arrow keys to adjust position. Hold Shift to move in larger increments'
L.SetAlpha = 'Mouse wheel to set opacity (|cffffffff%d|r)'
L.ShowAlignmentGrid = HUD_EDIT_MODE_SHOW_GRID
L.ShowBar = 'Middle click or Shift right click to show'
L.ShowConfig = 'Right click or Shift click to configure'
L.Shown = "Shown"
L.Undocked = 'Undocked'

-- paging states
L.State_DRAGONRIDING = GENERIC_TRAIT_FRAME_DRAGONRIDING_TITLE
L.State_HARM = "Harm"
L.State_HELP = "Help"
L.State_NOTARGET = "No Target"
L.State_SHIELD = "Shield Equipped"

-- derived translations
L.State_ALTSHIFT = strjoin("-", ALT_KEY_TEXT, SHIFT_KEY_TEXT)
L.State_CTRLALT = strjoin("-", CTRL_KEY_TEXT, ALT_KEY_TEXT)
L.State_CTRLALTSHIFT = strjoin("-", CTRL_KEY_TEXT, ALT_KEY_TEXT, SHIFT_KEY_TEXT)
L.State_CTRLSHIFT = strjoin("-", CTRL_KEY_TEXT, SHIFT_KEY_TEXT)
L.State_META = IsMacClient() and 'CMD Key' or 'Meta Key'
