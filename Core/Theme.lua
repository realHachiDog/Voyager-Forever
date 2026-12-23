-- Voyager: Forever - Core/Theme.lua
-- Frame Style ("modern" | "blizzard") + Color Presets + Custom ColorPickerFrame (Zero External Libraries)

local _, VF = ...
VF.Theme = {}
local Theme = VF.Theme

local listeners = {}

Theme.FRAME_STYLES = {
    { id = "modern",   labelKey = "THEME_STYLE_MODERN" },
    { id = "blizzard", labelKey = "THEME_STYLE_BLIZZARD" },
}

Theme.COLOR_PRESETS = {
    {
        id       = "voyager",
        labelKey = "THEME_PRESET_VOYAGER",
        bg       = { 0.06, 0.08, 0.12, 0.94 },
        border   = { 0.85, 0.68, 0.25, 0.75 },
        accent   = { 0.90, 0.72, 0.26, 1.00 },
        bar      = { 0.24, 0.68, 0.96, 0.95 },
    },
    {
        id       = "class",
        labelKey = "THEME_PRESET_CLASS",
        dynamic  = "class",
        bg       = { 0.06, 0.07, 0.10, 0.94 },
        border   = { 0.85, 0.68, 0.25, 0.80 },
        accent   = { 0.90, 0.72, 0.26, 1.00 },
        bar      = { 0.24, 0.68, 0.96, 0.95 },
    },
    {
        id       = "alliance",
        labelKey = "THEME_PRESET_ALLIANCE",
        bg       = { 0.04, 0.07, 0.15, 0.94 },
        border   = { 0.94, 0.78, 0.24, 0.85 },
        accent   = { 0.94, 0.78, 0.24, 1.00 },
        bar      = { 0.18, 0.54, 0.96, 0.95 },
    },
    {
        id       = "horde",
        labelKey = "THEME_PRESET_HORDE",
        bg       = { 0.10, 0.05, 0.06, 0.94 },
        border   = { 0.78, 0.18, 0.18, 0.85 },
        accent   = { 0.92, 0.36, 0.28, 1.00 },
        bar      = { 0.82, 0.20, 0.20, 0.95 },
    },
    {
        id       = "obsidian",
        labelKey = "THEME_PRESET_OBSIDIAN",
        bg       = { 0.05, 0.05, 0.07, 0.95 },
        border   = { 0.45, 0.52, 0.62, 0.80 },
        accent   = { 0.80, 0.86, 0.94, 1.00 },
        bar      = { 0.45, 0.72, 0.95, 0.95 },
    },
    {
        id       = "emerald",
        labelKey = "THEME_PRESET_EMERALD",
        bg       = { 0.04, 0.09, 0.07, 0.94 },
        border   = { 0.24, 0.74, 0.48, 0.82 },
        accent   = { 0.42, 0.88, 0.58, 1.00 },
        bar      = { 0.22, 0.78, 0.48, 0.95 },
    },
    {
        id       = "parchment",
        labelKey = "THEME_PRESET_PARCHMENT",
        bg       = { 0.13, 0.09, 0.06, 0.94 },
        border   = { 0.78, 0.58, 0.30, 0.85 },
        accent   = { 0.95, 0.78, 0.42, 1.00 },
        bar      = { 0.86, 0.58, 0.24, 0.95 },
    },
    {
        id       = "custom",
        labelKey = "THEME_PRESET_CUSTOM",
        isCustom = true,
    },
}

local function CopyRGBA(c, fallback)
    local src = (type(c) == "table") and c or fallback
    return {
        math.max(0, math.min(1, tonumber(src[1]) or 0)),
        math.max(0, math.min(1, tonumber(src[2]) or 0)),
        math.max(0, math.min(1, tonumber(src[3]) or 0)),
        math.max(0, math.min(1, tonumber(src[4]) or 1)),
    }
end

local function Clamp01(v)
    if v < 0 then return 0 end
    if v > 1 then return 1 end
    return v
end

local function RGBToHex(c)
    local r = math.floor(Clamp01(c[1] or 0) * 255 + 0.5)
    local g = math.floor(Clamp01(c[2] or 0) * 255 + 0.5)
    local b = math.floor(Clamp01(c[3] or 0) * 255 + 0.5)
    return string.format("%02X%02X%02X", r, g, b)
end

local function GetPlayerClassRGB()
    if not UnitClass then return 0.90, 0.72, 0.26 end
    local _, classFile = UnitClass("player")
    if not classFile then return 0.90, 0.72, 0.26 end
    if C_ClassColor and C_ClassColor.GetClassColor then
        local c = C_ClassColor.GetClassColor(classFile)
        if c and c.r and c.g and c.b then
            return c.r, c.g, c.b
        end
    end
    local rcc = (CUSTOM_CLASS_COLORS or RAID_CLASS_COLORS)
    if rcc and rcc[classFile] then
        local c = rcc[classFile]
        return c.r or 0.90, c.g or 0.72, c.b or 0.26
    end
    return 0.90, 0.72, 0.26
end

local function FindPreset(id)
    for _, p in ipairs(Theme.COLOR_PRESETS) do
        if p.id == id then return p end
    end
    return Theme.COLOR_PRESETS[1]
end

local function EnsureSettings()
    if VF.db and VF.db.settings then return VF.db.settings end
    return nil
end

function Theme:GetFrameStyle()
    local s = EnsureSettings()
    local style = s and s.uiFrameStyle
    if style == "blizzard" then return "blizzard" end
    return "modern"
end

function Theme:GetColorPreset()
    local s = EnsureSettings()
    local id = s and s.uiColorTheme or "voyager"
    for _, p in ipairs(Theme.COLOR_PRESETS) do
        if p.id == id then return id end
    end
    return "voyager"
end

function Theme:GetColors()
    local presetId = self:GetColorPreset()
    local def = Theme.COLOR_PRESETS[1]
    local p = FindPreset(presetId)
    local bg, border, accent, bar

    if p.isCustom then
        local s = EnsureSettings()
        local cc = s and s.customThemeColors
        bg     = CopyRGBA(cc and cc.bg,     def.bg)
        border = CopyRGBA(cc and cc.border, def.border)
        accent = CopyRGBA(cc and cc.accent, def.accent)
        bar    = CopyRGBA(cc and cc.bar,    def.bar)
    elseif p.dynamic == "class" then
        local cr, cg, cb = GetPlayerClassRGB()
        bg     = CopyRGBA(p.bg, def.bg)
        border = { cr, cg, cb, 0.85 }
        accent = { cr, cg, cb, 1.00 }
        bar    = { cr, cg, cb, 0.95 }
    else
        bg     = CopyRGBA(p.bg,     def.bg)
        border = CopyRGBA(p.border, def.border)
        accent = CopyRGBA(p.accent, def.accent)
        bar    = CopyRGBA(p.bar,    def.bar)
    end

    local headerBg = {
        Clamp01(bg[1] + 0.04),
        Clamp01(bg[2] + 0.05),
        Clamp01(bg[3] + 0.07),
        Clamp01(math.min(1, bg[4] + 0.02)),
    }
    local rowBg = {
        Clamp01(bg[1] + 0.03),
        Clamp01(bg[2] + 0.04),
        Clamp01(bg[3] + 0.06),
        Clamp01(math.max(0.45, bg[4] - 0.09)),
    }

    return {
        bg        = bg,
        border    = border,
        accent    = accent,
        accentHex = RGBToHex(accent),
        bar       = bar,
        headerBg  = headerBg,
        rowBg     = rowBg,
    }
end

function Theme:SetFrameStyle(styleId)
    local s = EnsureSettings()
    if not s then return end
    s.uiFrameStyle = (styleId == "blizzard") and "blizzard" or "modern"
    self:ApplyAll()
end

function Theme:SetColorPreset(presetId)
    local s = EnsureSettings()
    if not s then return end
    local found = FindPreset(presetId)
    if found.isCustom and type(s.customThemeColors) ~= "table" then
        local cur = self:GetColors()
        s.customThemeColors = {
            bg     = CopyRGBA(cur.bg),
            border = CopyRGBA(cur.border),
            accent = CopyRGBA(cur.accent),
            bar    = CopyRGBA(cur.bar),
        }
    end
    s.uiColorTheme = found.id
    self:ApplyAll()
end

function Theme:SetCustomColor(key, r, g, b, a)
    local s = EnsureSettings()
    if not s then return end
    if key ~= "bg" and key ~= "border" and key ~= "accent" and key ~= "bar" then return end
    if type(s.customThemeColors) ~= "table" then
        local cur = self:GetColors()
        s.customThemeColors = {
            bg     = CopyRGBA(cur.bg),
            border = CopyRGBA(cur.border),
            accent = CopyRGBA(cur.accent),
            bar    = CopyRGBA(cur.bar),
        }
    end
    local prev = s.customThemeColors[key] or { 0.5, 0.5, 0.5, 1.0 }
    local alpha = (a ~= nil) and Clamp01(a) or (prev[4] or 1.0)
    s.customThemeColors[key] = { Clamp01(r), Clamp01(g), Clamp01(b), alpha }
    s.uiColorTheme = "custom"
    self:ApplyAll()
end

function Theme:ResetTheme()
    local s = EnsureSettings()
    if not s then return end
    s.uiFrameStyle = "modern"
    s.uiColorTheme = "voyager"
    s.customThemeColors = nil
    self:ApplyAll()
end

function Theme:ApplyWindowBackdrop(frame, kind)
    if not frame or not frame.SetBackdrop then return end
    local style = self:GetFrameStyle()
    local presetId = self:GetColorPreset()
    local colors = self:GetColors()

    if style == "blizzard" then
        if kind == "bar" or kind == "compact" then
            frame:SetBackdrop({
                bgFile   = "Interface\\Buttons\\WHITE8x8",
                edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                tile     = true,
                tileSize = 16,
                edgeSize = 14,
                insets   = { left = 4, right = 4, top = 4, bottom = 4 },
            })
        else
            frame:SetBackdrop({
                bgFile   = "Interface\\Buttons\\WHITE8x8",
                edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
                tile     = true,
                tileSize = 32,
                edgeSize = 28,
                insets   = { left = 8, right = 8, top = 8, bottom = 8 },
            })
        end
        frame:SetBackdropColor(colors.bg[1], colors.bg[2], colors.bg[3], colors.bg[4])
        if presetId == "voyager" then
            frame:SetBackdropBorderColor(1, 1, 1, 1)
        else
            frame:SetBackdropBorderColor(
                0.55 + 0.45 * colors.border[1],
                0.55 + 0.45 * colors.border[2],
                0.55 + 0.45 * colors.border[3],
                1
            )
        end
    else
        local edgeSize = 1
        if frame.GetEffectiveScale then
            local eff = frame:GetEffectiveScale()
            if eff and eff > 0 then
                edgeSize = math.max(0.5, 1 / eff)
            end
        end
        frame:SetBackdrop({
            bgFile   = "Interface\\Buttons\\WHITE8x8",
            edgeFile = "Interface\\Buttons\\WHITE8x8",
            edgeSize = edgeSize,
        })
        frame:SetBackdropColor(colors.bg[1], colors.bg[2], colors.bg[3], colors.bg[4])
        frame:SetBackdropBorderColor(colors.border[1], colors.border[2], colors.border[3], colors.border[4])
    end
end

function Theme:OpenColorPicker(colorKey, onChanged)
    if not ColorPickerFrame then return end
    local cur = self:GetColors()
    local prev = CopyRGBA(cur[colorKey], { 0.90, 0.72, 0.26, 1.0 })
    local hasOpacity = (colorKey == "bg" or colorKey == "border")

    local function applyPicked(r, g, b, a)
        Theme:SetCustomColor(colorKey, r, g, b, a)
        if onChanged then pcall(onChanged) end
    end

    if ColorPickerFrame.SetupColorPickerAndShow then
        local info = {
            r          = prev[1],
            g          = prev[2],
            b          = prev[3],
            opacity    = hasOpacity and prev[4] or 1.0,
            hasOpacity = hasOpacity,
            swatchFunc = function()
                local r, g, b = ColorPickerFrame:GetColorRGB()
                local a = prev[4]
                if hasOpacity and ColorPickerFrame.GetColorAlpha then
                    a = ColorPickerFrame:GetColorAlpha()
                end
                applyPicked(r, g, b, a)
            end,
            opacityFunc = function()
                local r, g, b = ColorPickerFrame:GetColorRGB()
                local a = prev[4]
                if ColorPickerFrame.GetColorAlpha then
                    a = ColorPickerFrame:GetColorAlpha()
                end
                applyPicked(r, g, b, a)
            end,
            cancelFunc = function()
                applyPicked(prev[1], prev[2], prev[3], prev[4])
            end,
        }
        ColorPickerFrame:SetupColorPickerAndShow(info)
    else
        ColorPickerFrame:SetColorRGB(prev[1], prev[2], prev[3])
        ColorPickerFrame.hasOpacity = hasOpacity
        ColorPickerFrame.opacity = hasOpacity and (1 - prev[4]) or 0
        ColorPickerFrame.previousValues = { prev[1], prev[2], prev[3], prev[4] }
        ColorPickerFrame.func = function()
            local r, g, b = ColorPickerFrame:GetColorRGB()
            local a = hasOpacity and (1 - (OpacitySliderFrame and OpacitySliderFrame:GetValue() or 0)) or prev[4]
            applyPicked(r, g, b, a)
        end
        ColorPickerFrame.opacityFunc = ColorPickerFrame.func
        ColorPickerFrame.cancelFunc = function(restore)
            local rr = restore and restore[1] or prev[1]
            local rg = restore and restore[2] or prev[2]
            local rb = restore and restore[3] or prev[3]
            local ra = restore and restore[4] or prev[4]
            applyPicked(rr, rg, rb, ra)
        end
        ColorPickerFrame:Hide()
        ColorPickerFrame:Show()
    end
end

function Theme:RegisterListener(fn)
    if type(fn) ~= "function" then return end
    listeners[#listeners + 1] = fn
end

function Theme:ApplyAll()
    for _, fn in ipairs(listeners) do
        pcall(fn)
    end
    if VF.ElvUISkin and VF.ElvUISkin.ApplyAll then
        pcall(VF.ElvUISkin.ApplyAll, VF.ElvUISkin)
    end
end
