--------------------------------------------------------------------------------
-- Backdrop - Darkens the screen behind config mode
--------------------------------------------------------------------------------

local _, Addon = ...

local BackdropMixin = {}

-- unless it's in or on its way. a layout load mustn't replay it
function BackdropMixin:FadeIn()
    if self:IsShown() and not self.FadeOutAnim:IsPlaying() then
        return
    end

    self.FadeOutAnim:Stop()
    self:Show()
    self.FadeInAnim:Play()
end

-- then hides
function BackdropMixin:FadeOut()
    if not self:IsShown() or self.FadeOutAnim:IsPlaying() then
        return
    end

    self.FadeInAnim:Stop()
    self.FadeOutAnim:Play()
end

--------------------------------------------------------------------------------
-- Exports
--------------------------------------------------------------------------------

Addon.BackdropMixin = BackdropMixin

-- for shell.xml: only newer clients' xml can name a mixin on the addon table
DominosConfigModeBackdropMixin = BackdropMixin
