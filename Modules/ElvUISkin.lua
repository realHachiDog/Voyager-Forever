-- Voyager: Forever - Modules/ElvUISkin.lua
-- Optional runtime ElvUI / Tukui skinning (zero bundled libraries).
-- If neither ElvUI nor Tukui is loaded, this module does nothing.

local _, VF = ...
local ElvUI_Global = rawget(_G, "ElvUI")
local Tukui_Global = rawget(_G, "Tukui")
if not ElvUI_Global and not Tukui_Global then return end

VF.ElvUISkin = {}
local Skin = VF.ElvUISkin

local skinnedTimerBar = false
local hooksInstalled = false

local function IsSkinEnabled()
    local s = VF.db and VF.db.settings
    if s and s.skinElvUI == false then return false end
    -- Respect explicit user Frame Style or Color Theme choices
    if s and ((s.uiFrameStyle and s.uiFrameStyle ~= "modern") or (s.uiColorTheme and s.uiColorTheme ~= "voyager")) then
        return false
    end
    return true
end

local function GetPalette()
    local elv = rawget(_G, "ElvUI")
    if type(elv) == "table" and type(elv[1]) == "table" then
        local E = elv[1]
        local media = E.media
        local bg = (media and media.backdropfadecolor) or { 0.06, 0.06, 0.06, 0.85 }
        local border = (media and media.bordercolor) or { 0.10, 0.10, 0.10, 1.0 }
        local tex = (media and media.normTex) or nil
        return bg, border, tex
    end

    local tuk = rawget(_G, "Tukui")
    if type(tuk) == "table" then
        local T = tuk[1]
        local C = tuk[2]
        local gen = C and C.General
        local bg = (gen and gen.BackdropColor) or { 0.06, 0.06, 0.06, 0.85 }
        local border = (gen and gen.BorderColor) or { 0.15, 0.15, 0.15, 1.0 }
        local tex = nil
        if type(T) == "table" and type(T.GetTexture) == "function" then
            local ok, fetched = pcall(T.GetTexture, T, "Blank")
            if ok and type(fetched) == "string" then tex = fetched end
        end
        return bg, border, tex
    end

    return nil, nil, nil
end

local function ApplyBackdropColors(frame, bg, border)
    if not frame or not frame.SetBackdropColor then return end
    frame:SetBackdropColor(bg[1] or 0.06, bg[2] or 0.06, bg[3] or 0.06, bg[4] or 0.85)
    if frame.SetBackdropBorderColor and border then
        frame:SetBackdropBorderColor(border[1] or 0.1, border[2] or 0.1, border[3] or 0.1, border[4] or 1)
    end
end

function Skin:ApplyAll()
    if not IsSkinEnabled() then return end
    local bg, border, tex = GetPalette()
    if not bg then return end

    local card = rawget(_G, "VoyagerForeverTimetableCard")
    if card then
        ApplyBackdropColors(card, bg, border)
    end

    local settings = rawget(_G, "VoyagerForeverSettingsFrame")
    if settings then
        ApplyBackdropColors(settings, bg, border)
    end

    local timerBar = rawget(_G, "VoyagerForeverTimerBar")
    if timerBar then
        ApplyBackdropColors(timerBar, bg, border)
        if tex and timerBar.bar and timerBar.bar.SetStatusBarTexture then
            timerBar.bar:SetStatusBarTexture(tex)
        end
        if timerBar.pill then
            ApplyBackdropColors(timerBar.pill, bg, nil)
        end
        skinnedTimerBar = true
    end

    local favHud = rawget(_G, "VoyagerForeverFavHUD")
    if favHud then
        ApplyBackdropColors(favHud, bg, border)
    end
end

local function InstallHooks()
    if hooksInstalled then return end
    hooksInstalled = true

    if VF.TimerBar and VF.TimerBar.UpdateMulti and hooksecurefunc then
        hooksecurefunc(VF.TimerBar, "UpdateMulti", function()
            if not skinnedTimerBar and IsSkinEnabled() and rawget(_G, "VoyagerForeverTimerBar") then
                Skin:ApplyAll()
            end
        end)
    end

    if VF.TimetableCard and hooksecurefunc then
        if VF.TimetableCard.Show then
            hooksecurefunc(VF.TimetableCard, "Show", function()
                if IsSkinEnabled() then Skin:ApplyAll() end
            end)
        end
        if VF.TimetableCard.ShowSettings then
            hooksecurefunc(VF.TimetableCard, "ShowSettings", function()
                if IsSkinEnabled() then Skin:ApplyAll() end
            end)
        end
    end
end

VF:RegisterGameEvent("PLAYER_LOGIN", function()
    InstallHooks()
    if C_Timer and C_Timer.After then
        C_Timer.After(0.5, function()
            Skin:ApplyAll()
        end)
    else
        Skin:ApplyAll()
    end
end)
