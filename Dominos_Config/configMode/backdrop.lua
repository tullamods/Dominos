--------------------------------------------------------------------------------
-- Backdrop - darkens the screen while config mode's up (Backdrop in
-- shell.xml), and holds the alignment grid. the only thing that fades, so
-- nothing that repaints can go on it (see README.md)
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
