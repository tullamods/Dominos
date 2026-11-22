--[[
	localization.tw.lua
	zhTW (convert from zhCN)
		xuxianhe@gmail.com
        yaroot##gmail#com
		
	
	2020/5/7 New translations by 彩虹ui https://www.facebook.com/rainbowui/
	2019/10/5 New translations by Kal.L
	Triditional Chinese 繁體中文
]]

local L = LibStub('AceLocale-3.0'):NewLocale('Dominos-Config', 'zhTW')
if not L then return end

L.ActionBarBehavior = "快捷列行為"
L.ActionButtonLookAndFeel = "快捷列按鈕外觀"
L.BagBarShowBags = "顯示更換背包欄位"
L.BagBarShowKeyRing = "顯示鑰匙圈"
L.Bar = "快捷列 %d"
L.ClickThrough = "啟用點擊穿透"
L.CopyProfile = "複製設定檔..."
L.EnterBindingMode = "設定快捷鍵..."
L.EnterConfigMode = "設定快捷列..."
L.ExtraBarShowBlizzardTexture = "顯示暴雪預設材質"
L.FadedOpacity = "淡出透明度"
L.FrameStrata = "框架層級"
L.FrameStrata_MEDIUM = "中"
L.FrameLevel = "框架層數"
L.Layout = "外觀"
L.LinkedOpacity = "吸附的快捷列繼承相同的透明度"
L.Modifiers = "輔助鍵"
-- L.None = _G.NONE
-- L.Opacity = _G.OPACITY
L.Padding = "內距"
L.Paging = "切換"
L.PossessBar = "載具/操控列使用"
L.PossessBarDesc = "在某些首領戰中和操控敵人時，要在哪個快捷列上要顯示特殊技能。"
L.Profiles = "設定檔"
L.QuickPaging = "快速切換"
L.RCUPlayer = "自己"
L.ResetProfile = "重置設定檔..."
L.RightClickUnit = "右鍵點擊的目標是"
-- L.Save = _G.SAVE
L.Scale = "縮放大小"
L.Set = "設定"
L.ShowBindingText = "顯示快捷鍵文字"
L.ShowCountText = "顯示物品數量文字"
L.ShowEquippedItemBorders = "已裝備的物品顯示邊框"
L.ShowInOverrideUI = "在載具上時要顯示"
L.ShowInPetBattleUI = "寵物戰鬥時要顯示"
L.ShowMacroText = "顯示巨集文字"
L.ShowMinimapButton = "顯示小地圖按鈕"
L.ShowOverrideUI = "使用遊戲內建的載具介面"
L.ShowOverrideUIDesc = "駕駛車輛或其他相關情況時，顯示暴雪預設的載具介面。"
L.ShowStates = "顯示條件 - 可輸入巨集指令，例如:\n [combat][harm,nodead]show;hide"
L.ShowTooltips = "顯示滑鼠提示"
L.Spacing = "間距"
L.State_HARM = "敵方"
L.State_HELP = "友方"
L.State_NOTARGET = "沒有目標"
L.State_SHIELD = "已裝備盾牌"
L.StickyBars = "磁吸式對齊"
L.ThemeActionButtons = "套用達美樂的按鈕外觀主題 (需要重新載入)"
L.ThemeActionButtonsDesc = "啟用時，會對快捷列按鈕套用一些自訂的樣式調整。停用時則保持原樣。"
L.Visibility = "顯示/隱藏"

L.State_META = IsMacClient() and 'CMD鍵' or 'Meta鍵'

L.ParentAddonName = "達美樂快捷列 "
L.Width = '寬度'
L.Height = '高度'
L.Font = '字體'
L.Texture = '材質'

-- config mode
L.ConfigMode = '快捷列配置模式'
L.ConfigModeHelp = '<拖曳> 任何條列移動位置  <右鍵> 進行設定。  <中鍵> 或 <Shift+右鍵> 切換顯示/隱藏'
L.HideBar = '<中鍵 或 Shift+右鍵> 隱藏'
L.KeyboardMovementTip = "使用移動按鍵來調整位置。"
L.SetAlpha = '<滑鼠滾輪> 設定透明度 (|cffffffff%d|r)'
L.ShowBar = '<中鍵 或 Shift+右鍵> 顯示'
L.ShowConfig = '<右鍵> 進行設定'
L.Shown = "已顯示"
