--[[
	Localization_zhCN.lua
	2008/12/4 Modified by xuxianhe@gmail.com
    Sep 9. 2012     yaroot##gmail#com
--]]

local AddonName = ...
local L = LibStub('AceLocale-3.0'):NewLocale(AddonName, 'zhCN')
if not L then return end

L.AlertsBarDisplayName = "警报"
L.AvailableProfiles = '可用配置'
L.BarDisplayName = "%s 条"
L.BindingEnterTip = '<Shift+左键> 进入绑定模式'
L.BindingExitTip = '<Shift+左键> 退出绑定模式'
L.CantDeleteCurrentProfile = '不能删除当前正在使用的配置'
L.ConfigDesc = '设置模式开关'
L.ConfigEnterTip = '<左键> 进入设置模式'
L.ConfigExitTip = '<左键> 退出设置模式'
L.CopyDesc = '从 <profile> 复制设置'
L.DeleteDesc = '删除 <profile>'
L.HideFramesDesc = '隐藏 <frameList>'
L.InvalidProfile = '无效的配置 "%s"'
L.ListDesc = '列出所有配置'
L.PrintVersionDesc = '显示当前版本'
L.ProfileCopied = '已复制配置"%s"的设置到当前配置'
L.ProfileCreated = '建立新配置 "%s"'
L.ProfileDeleted = '删除配置 "%s"'
L.ProfileLoaded = '配置设置为 "%s"'
L.ProfileReset = '重置配置 "%s"'
L.QueueStatusBarDisplayName = "任务状态条"
L.ResetDesc = '返回默认设置'
L.RollBarDisplayName = "Rolls"
L.SaveDesc = '保存当前配置为 <profile>'
L.SetAlphaDesc = '透明度 <frameList>'
L.SetColsDesc = '列 <frameList>'
L.SetDesc = '配置切换为 <profile>'
L.SetFadeDesc = '遮罩透明度 <frameList>'
L.SetPadDesc = '填充 <frameList>'
L.SetScaleDesc = '缩放 <frameList>'
L.SetSpacingDesc = '间隔 <frameList>'
L.ShowFramesDesc = '显示 <frameList>'
L.ShowOptionsTip = '<右键> 显示设置菜单'
L.TipRollBar = '在团队中显示物品掷点面板'
L.ToggleFramesDesc = '开关 <frameList>'
L.Updated = '升级到 v%s'
