-- Voyager: Forever - UI/TransitTimerBar.lua
-- Smooth draggable Ride & Platform Timer Bar with Deeprun Tram Track 1/2 Platform Status Pill.

local _, VF = ...
VF.TimerBar = {}
local Bar = VF.TimerBar

local barFrame = nil
local extraBars = {}

local function CreateSubBar(parent, idx)
    if extraBars[idx] then return extraBars[idx] end
    local sf = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    sf:SetSize(270, 40)
    sf:SetPoint("TOP", parent, "TOP", 0, -((idx - 1) * 44))
    if VF.Theme and VF.Theme.ApplyWindowBackdrop then
        VF.Theme:ApplyWindowBackdrop(sf, "bar")
    else
        sf:SetBackdrop({
            bgFile   = "Interface\\Buttons\\WHITE8x8",
            edgeFile = "Interface\\Buttons\\WHITE8x8",
            edgeSize = 1,
        })
        sf:SetBackdropColor(0.06, 0.08, 0.12, 0.90)
        sf:SetBackdropBorderColor(0.30, 0.72, 0.95, 0.80)
    end

    sf.title = sf:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    sf.title:SetPoint("TOPLEFT", sf, "TOPLEFT", 8, -4)
    sf.title:SetPoint("TOPRIGHT", sf, "TOPRIGHT", -8, -4)
    sf.title:SetJustifyH("LEFT")
    sf.title:SetWordWrap(false)

    local sb = CreateFrame("StatusBar", nil, sf)
    sb:SetPoint("BOTTOMLEFT", sf, "BOTTOMLEFT", 6, 5)
    sb:SetPoint("BOTTOMRIGHT", sf, "BOTTOMRIGHT", -6, 5)
    sb:SetHeight(15)
    sb:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    sb:SetMinMaxValues(0, 1)
    sb:SetValue(0)
    sf.bar = sb

    local sbBg = sb:CreateTexture(nil, "BACKGROUND")
    sbBg:SetAllPoints(sb)
    sbBg:SetColorTexture(0.12, 0.15, 0.22, 0.85)

    sf.caption = sb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sf.caption:SetPoint("CENTER", sb, "CENTER", 0, 0)

    -- Smooth Fade-In / Fade-Out for stacked sub-bars when transitioning between main pier & branch
    local fi = sf:CreateAnimationGroup()
    local fia = fi:CreateAnimation("Alpha")
    fia:SetFromAlpha(0); fia:SetToAlpha(1); fia:SetDuration(0.25); fia:SetSmoothing("OUT")
    fi:SetScript("OnFinished", function() sf:SetAlpha(1) end)
    sf.fadeInAnim = fi

    local fo = sf:CreateAnimationGroup()
    local foa = fo:CreateAnimation("Alpha")
    foa:SetFromAlpha(1); foa:SetToAlpha(0); foa:SetDuration(0.25); foa:SetSmoothing("IN")
    fo:SetScript("OnFinished", function() sf:Hide(); sf:SetAlpha(1) end)
    sf.fadeOutAnim = fo

    sf:Hide()
    VF:ApplyFontToHierarchy(sf)
    extraBars[idx] = sf
    return sf
end

local function ApplyBarVisuals(targetFrame, info)
    targetFrame.title:SetText(info.title or "")
    targetFrame.caption:SetText(info.caption or "")

    local frac = info.progress
    if frac == nil then
        local total = math.max(1, info.totalDuration or 60)
        local rem = math.max(0, info.remainingSec or 0)
        frac = math.max(0, math.min(1, 1.0 - (rem / total)))
    end
    targetFrame.bar:SetValue(frac)

    local tc = (VF.Theme and VF.Theme.GetColors and VF.Theme:GetColors()) or nil
    local isBlizz = (VF.Theme and VF.Theme.GetFrameStyle and VF.Theme:GetFrameStyle() == "blizzard")
    local function setBorder(r, g, b, a)
        if isBlizz then
            targetFrame:SetBackdropBorderColor(0.45 + 0.55 * r, 0.45 + 0.55 * g, 0.45 + 0.55 * b, 1)
        else
            targetFrame:SetBackdropBorderColor(r, g, b, a)
        end
    end

    if info.isUntimed then
        targetFrame.bar:SetStatusBarColor(0.45, 0.50, 0.58, 0.75)
        setBorder(0.45, 0.50, 0.58, 0.75)
    elseif info.isBoarding then
        targetFrame.bar:SetStatusBarColor(0.22, 0.85, 0.46, 0.95)
        setBorder(0.22, 0.85, 0.46, 0.85)
    elseif info.isRiding then
        local bc = (tc and tc.bar) or { 0.24, 0.68, 0.96, 0.95 }
        targetFrame.bar:SetStatusBarColor(bc[1], bc[2], bc[3], bc[4] or 0.95)
        setBorder(bc[1], bc[2], bc[3], 0.85)
    else
        local ac = (tc and tc.accent) or { 0.90, 0.72, 0.25, 0.95 }
        targetFrame.bar:SetStatusBarColor(ac[1], ac[2], ac[3], 0.95)
        setBorder(ac[1], ac[2], ac[3], 0.85)
    end
end

local function CreateBarFrame()
    if barFrame then return barFrame end
    local f = CreateFrame("Frame", "VoyagerForeverTimerBar", UIParent, "BackdropTemplate")
    f:SetSize(270, 42)
    f:SetFrameStrata("MEDIUM")
    f:SetFrameLevel(10)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    if VF.Theme and VF.Theme.ApplyWindowBackdrop then
        VF.Theme:ApplyWindowBackdrop(f, "bar")
    else
        f:SetBackdrop({
            bgFile   = "Interface\\Buttons\\WHITE8x8",
            edgeFile = "Interface\\Buttons\\WHITE8x8",
            edgeSize = 1,
        })
        f:SetBackdropColor(0.06, 0.08, 0.12, 0.90)
        f:SetBackdropBorderColor(0.30, 0.72, 0.95, 0.80)
    end

    if VF.db and VF.db.barPos then
        local p = VF.db.barPos
        f:SetPoint(p.point or "TOP", UIParent, p.relPoint or "TOP", p.x or 0, p.y or -120)
    else
        f:SetPoint("TOP", UIParent, "TOP", 0, -120)
    end

    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local pt, _, relPt, x, y = self:GetPoint()
        if VF.db then VF.db.barPos = { point = pt, relPoint = relPt, x = x, y = y } end
    end)

    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.title:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -5)
    f.title:SetPoint("TOPRIGHT", f, "TOPRIGHT", -8, -5)
    f.title:SetJustifyH("LEFT")
    f.title:SetWordWrap(false)

    local sb = CreateFrame("StatusBar", nil, f)
    sb:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 6, 6)
    sb:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -6, 6)
    sb:SetHeight(16)
    sb:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    sb:SetMinMaxValues(0, 1)
    sb:SetValue(0)
    f.bar = sb

    local sbBg = sb:CreateTexture(nil, "BACKGROUND")
    sbBg:SetAllPoints(sb)
    sbBg:SetColorTexture(0.12, 0.15, 0.22, 0.85)

    f.caption = sb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.caption:SetPoint("CENTER", sb, "CENTER", 0, 0)

    -- Prominent World Refresh Warning Banner fontstrings (shown ONLY during active shard refresh)
    f.warnTitle = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    local wtFont, _, wtFlags = f.warnTitle:GetFont()
    if wtFont then f.warnTitle:SetFont(wtFont, 14, wtFlags) end
    f.warnTitle:SetPoint("TOP", f, "TOP", 0, -10)
    f.warnTitle:SetJustifyH("CENTER")
    f.warnTitle:SetWordWrap(false)
    f.warnTitle:Hide()

    f.warnSub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    local wsFont, _, wsFlags = f.warnSub:GetFont()
    if wsFont then f.warnSub:SetFont(wsFont, 14, wsFlags) end
    f.warnSub:SetPoint("BOTTOM", f, "BOTTOM", 0, 10)
    f.warnSub:SetJustifyH("CENTER")
    f.warnSub:SetWordWrap(false)
    f.warnSub:Hide()

    -- Deeprun Tram Platform Status Pill attached directly below the bar
    local pill = CreateFrame("Frame", nil, f, "BackdropTemplate")
    pill:SetPoint("TOP", f, "BOTTOM", 0, -4)
    pill:SetSize(270, 22)
    if VF.Theme and VF.Theme.ApplyWindowBackdrop then
        VF.Theme:ApplyWindowBackdrop(pill, "compact")
    else
        pill:SetBackdrop({
            bgFile   = "Interface\\Buttons\\WHITE8x8",
            edgeFile = "Interface\\Buttons\\WHITE8x8",
            edgeSize = 1,
        })
        pill:SetBackdropColor(0.06, 0.08, 0.12, 0.92)
    end
    pill.text = pill:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    pill.text:SetPoint("CENTER", pill, "CENTER", 0, 0)
    pill:Hide()
    f.pill = pill

    -- Smooth GPU-accelerated Fade-In & Fade-Out animations
    local fadeIn = f:CreateAnimationGroup()
    local fiAlpha = fadeIn:CreateAnimation("Alpha")
    fiAlpha:SetFromAlpha(0)
    fiAlpha:SetToAlpha(1)
    fiAlpha:SetDuration(0.35)
    fiAlpha:SetSmoothing("OUT")
    fadeIn:SetScript("OnFinished", function() f:SetAlpha(1) end)
    f.fadeInAnim = fadeIn

    local fadeOut = f:CreateAnimationGroup()
    local foAlpha = fadeOut:CreateAnimation("Alpha")
    foAlpha:SetFromAlpha(1)
    foAlpha:SetToAlpha(0)
    foAlpha:SetDuration(0.35)
    foAlpha:SetSmoothing("IN")
    fadeOut:SetScript("OnFinished", function()
        f:Hide()
        f:SetAlpha(1)
    end)
    f.fadeOutAnim = fadeOut

    -- ========================================================================
    -- GPU-Accelerated Seasonal Snowfall on Timer Bar (0 Lua OnUpdate!)
    -- Top flakes accumulate a sleek 1px corner-tapered snowdrift, while
    -- background flakes pass seamlessly BEHIND the bar and fade out BELOW it!
    -- ========================================================================
    do
        local TOP_H = 64
        local BELOW_H = 92
        local BAR_W = 270
        local LAND_COUNT = 16
        local PASS_COUNT = 16
        local SNOW_COLORS = {
            { 0.92, 0.97, 1.00, 0.84 },
            { 0.72, 0.88, 1.00, 0.70 },
            { 1.00, 1.00, 1.00, 0.80 },
        }

        -- Above-bar strip parented to UIParent so mid-air flakes finish falling & fading after f hides!
        local topStrip = CreateFrame("Frame", nil, UIParent)
        topStrip:SetFrameStrata("MEDIUM")
        topStrip:SetPoint("BOTTOMLEFT", f, "TOPLEFT", 1, -1)
        topStrip:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", -1, -1)
        topStrip:SetHeight(TOP_H)
        topStrip:SetFrameLevel(12)
        topStrip:SetClipsChildren(true)
        topStrip:EnableMouse(false)
        topStrip:Hide()

        -- Behind-bar & below-bar strip parented to UIParent (strictly BEHIND f at FrameLevel 5!)
        local behindStrip = CreateFrame("Frame", nil, UIParent)
        behindStrip:SetFrameStrata("MEDIUM")
        behindStrip:SetPoint("TOPLEFT", f, "TOPLEFT", -36, TOP_H)
        behindStrip:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 36, -BELOW_H)
        behindStrip:SetFrameLevel(5)
        behindStrip:SetClipsChildren(true)
        behindStrip:EnableMouse(false)
        behindStrip:Hide()

        -- Snowdrift stays parented to f so it fades out smoothly together with the bar!
        local snowDrift = CreateFrame("Frame", nil, f)
        snowDrift:SetPoint("BOTTOMLEFT", f, "TOPLEFT", 1, -1)
        snowDrift:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", -1, -1)
        snowDrift:SetHeight(12)
        snowDrift:SetFrameLevel(11)
        snowDrift:SetClipsChildren(true)
        snowDrift:EnableMouse(false)

        local snowCols, snowHeights = {}, {}
        local snowBinCount = 0
        local curBarW = BAR_W
        local lastSnowW = 0
        local landFlakes, passFlakes = {}, {}
        local drainHideTimer = nil

        local function GetBarW()
            return math.max(100, math.floor((f:GetWidth() or BAR_W) + 0.5))
        end

        local barFw = VF.AttachFireworks and VF:AttachFireworks(f, { stripH = 114, sparks = 22, poolSize = 1050, maxSalvo = 8, padX = 34, interval = 2.2, drainOnHide = true }) or nil
        local barSpr = VF.AttachSpringEffect and VF:AttachSpringEffect(f, {
            stripH = 84, count = 44, padX = 22, drainOnHide = true,
            getBottomAnchor = function()
                local bottom = f
                local bestIdx = 1
                for idx, sf in pairs(extraBars) do
                    if idx > bestIdx and sf:IsShown() and not (sf.fadeOutAnim and sf.fadeOutAnim:IsPlaying()) then
                        bestIdx = idx
                        bottom = sf
                    end
                end
                if bestIdx == 1 and f.pill and f.pill:IsShown() then
                    return f.pill
                end
                return bottom
            end,
        }) or nil

        local function IsWinterActive()
            if VF.db and VF.db.settings and VF.db.settings.showSeasonalEffects == false then
                return false
            end
            if (VF.IsNewYearActive and VF:IsNewYearActive()) or (VF.GetSpringMode and VF:GetSpringMode()) then
                return false
            end
            local ov = (VF.GetSeasonOverride and VF:GetSeasonOverride()) or VF._debugSeasonOverride
            if ov == "off" then return false end
            if ov == "winter" then return true end
            if ov and ov ~= "auto" then return false end
            if not date then return false end
            local t = date("*t")
            return t and (t.month == 12 or t.month == 1)
        end

        local function GetSnowCap(b)
            local edgeDist = math.min(b - 1, snowBinCount - b)
            local taperBins = 18
            local taper = 1.0
            if edgeDist < taperBins then
                taper = math.sin((edgeDist / taperBins) * (math.pi * 0.5))
            end
            local baseCap = 5.5 + math.sin(b * 0.065) * 1.4 + math.cos(b * 0.031) * 0.9
            return baseCap * taper
        end

        local function UpdateSnowCol(idx)
            local col = snowCols[idx]
            if not col then return end
            local h = snowHeights[idx] or 0
            if h <= 0.15 then col:Hide(); return end
            col:SetHeight(h)
            local alpha = math.min(0.95, 0.55 + (h / 7.5) * 0.40)
            col:SetVertexColor(0.93, 0.97, 1.00, alpha)
            col:Show()
        end

        local function DepositSnowAtX(landX)
            if not snowDrift:IsShown() or snowBinCount <= 0 then return end
            local stripW = math.max(1, curBarW - 2)
            local idx = math.floor((landX / stripW) * snowBinCount) + 1
            idx = math.max(1, math.min(snowBinCount, idx))
            local radius = 18
            for offset = -radius, radius do
                local b = idx + offset
                if b >= 1 and b <= snowBinCount then
                    local t = offset / radius
                    local w = 0.42 * math.exp(-3.2 * t * t)
                    local nh = math.min(GetSnowCap(b), (snowHeights[b] or 0) + w)
                    if nh ~= snowHeights[b] then
                        snowHeights[b] = nh
                        UpdateSnowCol(b)
                    end
                end
            end
            local lo = math.max(2, idx - radius)
            local hi = math.min(snowBinCount - 1, idx + radius)
            for b = lo, hi do
                local avg = ((snowHeights[b - 1] or 0) + (snowHeights[b] or 0) * 2 + (snowHeights[b + 1] or 0)) * 0.25
                snowHeights[b] = math.min(GetSnowCap(b), avg)
                UpdateSnowCol(b)
            end
        end

        local function InitSnowDrift(resetHeights)
            curBarW = GetBarW()
            local stripW = math.max(1, curBarW - 2)
            snowBinCount = stripW
            for i = 1, snowBinCount do
                local col = snowCols[i]
                if not col then
                    col = snowDrift:CreateTexture(nil, "ARTWORK")
                    col:SetTexture("Interface\\Buttons\\WHITE8x8")
                    if col.SetSnapToPixelGrid then col:SetSnapToPixelGrid(true) end
                    if col.SetTexelSnappingBias then col:SetTexelSnappingBias(0) end
                    snowCols[i] = col
                end
                col:ClearAllPoints()
                col:SetPoint("BOTTOMLEFT", snowDrift, "BOTTOMLEFT", i - 1, 0)
                col:SetWidth(1)
                if resetHeights then snowHeights[i] = 0 end
                UpdateSnowCol(i)
            end
            for i = snowBinCount + 1, #snowCols do
                snowCols[i]:Hide()
            end
            snowDrift:Show()
        end

        local function StopBarSnow()
            if drainHideTimer then drainHideTimer:Cancel(); drainHideTimer = nil end
            for i = 1, #landFlakes do if landFlakes[i].ag then landFlakes[i].ag:Stop() end; landFlakes[i].tex:Hide() end
            for i = 1, #passFlakes do if passFlakes[i].ag then passFlakes[i].ag:Stop() end; passFlakes[i].tex:Hide() end
        end

        local function DrainBarSnow()
            if barFw then barFw:Drain() end
            if barSpr then
                if barSpr.Drain then barSpr:Drain() else barSpr:Stop() end
            end
            -- Let already-visible mid-air flakes finish their current fall & natural fade-out; stop unstarted ones
            local anyDraining = false
            for _, list in ipairs({ landFlakes, passFlakes }) do
                for i = 1, #list do
                    local p = list[i]
                    if p and p.ag then
                        p.draining = true
                        p.ag:SetLooping("NONE")
                        if p.ag:IsPlaying() and p.tr and (p.tr:GetProgress() or 0) > 0 then
                            anyDraining = true
                        else
                            p.ag:Stop()
                            p.tex:Hide()
                        end
                    end
                end
            end
            if drainHideTimer then drainHideTimer:Cancel(); drainHideTimer = nil end
            if not anyDraining then
                topStrip:Hide(); behindStrip:Hide()
            elseif C_Timer and C_Timer.NewTimer then
                drainHideTimer = C_Timer.NewTimer(7.5, function()
                    drainHideTimer = nil
                    if not f:IsShown() then
                        StopBarSnow()
                        topStrip:Hide(); behindStrip:Hide()
                    end
                end)
            end
        end

        local function StartBarSnow(resetDrift)
            StopBarSnow()
            if VF.IsNewYearActive and VF:IsNewYearActive() then
                topStrip:Hide(); behindStrip:Hide(); snowDrift:Hide()
                if barSpr then barSpr:Stop() end
                if barFw then barFw:Start() end
                return
            end
            if VF.GetSpringMode and VF:GetSpringMode() then
                topStrip:Hide(); behindStrip:Hide(); snowDrift:Hide()
                if barFw then barFw:Stop() end
                if barSpr then barSpr:Start() end
                return
            end
            if barFw then barFw:Stop() end
            if barSpr then barSpr:Stop() end
            if not IsWinterActive() then
                topStrip:Hide(); behindStrip:Hide(); snowDrift:Hide()
                return
            end
            topStrip:Show(); behindStrip:Show()
            InitSnowDrift(resetDrift ~= false)
            lastSnowW = curBarW

            local stripW = math.max(20, curBarW - 2)
            -- 1. Landing flakes (above bar -> land on top edge & build snowdrift)
            for i = 1, LAND_COUNT do
                local p = landFlakes[i]
                if not p then
                    local tex = topStrip:CreateTexture(nil, "OVERLAY")
                    tex:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
                    local ag = tex:CreateAnimationGroup()
                    ag:SetLooping("REPEAT")
                    local tr = ag:CreateAnimation("Translation"); tr:SetOrder(1)
                    local aIn = ag:CreateAnimation("Alpha"); aIn:SetOrder(1); aIn:SetFromAlpha(0); aIn:SetToAlpha(1)
                    local aOut = ag:CreateAnimation("Alpha"); aOut:SetOrder(1); aOut:SetFromAlpha(1); aOut:SetToAlpha(0)
                    p = { tex = tex, ag = ag, tr = tr, aIn = aIn, aOut = aOut, landX = 0, dx = 0, draining = false }
                    ag:SetScript("OnLoop", function()
                        if p.draining or not f:IsShown() then return end
                        DepositSnowAtX(p.landX)
                        local sw = math.max(20, curBarW - 2)
                        local newX = 6 + math.random() * (sw - 12)
                        p.landX = math.max(4, math.min(sw - 4, newX + p.dx))
                        p.tex:ClearAllPoints()
                        p.tex:SetPoint("TOPLEFT", topStrip, "TOPLEFT", newX, -2)
                    end)
                    ag:SetScript("OnFinished", function()
                        if p.draining then p.tex:Hide() end
                    end)
                    landFlakes[i] = p
                end
                p.draining = false
                p.ag:SetLooping("REPEAT")
                local xPos = 6 + ((i - 0.5) / LAND_COUNT) * (stripW - 12)
                local sz = 2.2 + (((i * 23) % 11) / 10) * 1.8
                local col = SNOW_COLORS[((i - 1) % #SNOW_COLORS) + 1]
                local dur = 3.2 + (((i * 17) % 13) / 12) * 2.6
                local dx = -10 + (((i * 29) % 17) / 16) * 24
                local delay = (((i * 41) % 23) / 23) * dur
                p.dx = dx
                p.landX = math.max(4, math.min(stripW - 4, xPos + dx))
                p.tex:ClearAllPoints()
                p.tex:SetPoint("TOPLEFT", topStrip, "TOPLEFT", xPos, -2)
                p.tex:SetSize(sz, sz)
                p.tex:SetBlendMode("ADD")
                p.tex:SetVertexColor(col[1], col[2], col[3], col[4])
                p.tex:SetAlpha(0)
                p.tex:Show()
                p.tr:SetOffset(dx, -(TOP_H - 3))
                p.tr:SetDuration(dur); p.tr:SetStartDelay(delay)
                p.aIn:SetDuration(dur * 0.25); p.aIn:SetStartDelay(delay)
                p.aOut:SetDuration(dur * 0.35); p.aOut:SetStartDelay(delay + dur * 0.65)
                if f:IsShown() then p.ag:Play() end
            end

            -- 2. Pass-through flakes (start above, glide BEHIND the bar, emerge BELOW it & fade out!)
            local fullW = curBarW + 72
            local fullDrop = TOP_H + (f:GetHeight() or 42) + BELOW_H - 12
            for i = 1, PASS_COUNT do
                local sp = passFlakes[i]
                if not sp then
                    local tex = behindStrip:CreateTexture(nil, "ARTWORK")
                    tex:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
                    local ag = tex:CreateAnimationGroup()
                    ag:SetLooping("REPEAT")
                    local tr = ag:CreateAnimation("Translation"); tr:SetOrder(1)
                    local aIn = ag:CreateAnimation("Alpha"); aIn:SetOrder(1); aIn:SetFromAlpha(0); aIn:SetToAlpha(1)
                    local aOut = ag:CreateAnimation("Alpha"); aOut:SetOrder(1); aOut:SetFromAlpha(1); aOut:SetToAlpha(0)
                    sp = { tex = tex, ag = ag, tr = tr, aIn = aIn, aOut = aOut, draining = false }
                    ag:SetScript("OnLoop", function()
                        if sp.draining or not f:IsShown() then return end
                        local fw = curBarW + 72
                        local newX = 12 + math.random() * (fw - 24)
                        sp.tex:ClearAllPoints()
                        sp.tex:SetPoint("TOPLEFT", behindStrip, "TOPLEFT", newX, -4)
                    end)
                    ag:SetScript("OnFinished", function()
                        if sp.draining then sp.tex:Hide() end
                    end)
                    passFlakes[i] = sp
                end
                sp.draining = false
                sp.ag:SetLooping("REPEAT")
                local xPos = 12 + ((i - 0.5) / PASS_COUNT) * (fullW - 24)
                local sz = 2.0 + (((i * 19) % 11) / 10) * 2.0
                local col = SNOW_COLORS[((i - 1) % #SNOW_COLORS) + 1]
                local dur = 5.2 + (((i * 13) % 11) / 10) * 3.4
                local dx = -16 + (((i * 31) % 17) / 16) * 32
                local delay = (((i * 37) % 19) / 19) * dur
                sp.tex:ClearAllPoints()
                sp.tex:SetPoint("TOPLEFT", behindStrip, "TOPLEFT", xPos, -4)
                sp.tex:SetSize(sz, sz)
                sp.tex:SetBlendMode("ADD")
                sp.tex:SetVertexColor(col[1], col[2], col[3], col[4] * 0.80)
                sp.tex:SetAlpha(0)
                sp.tex:Show()
                sp.tr:SetOffset(dx, -fullDrop)
                sp.tr:SetDuration(dur); sp.tr:SetStartDelay(delay)
                sp.aIn:SetDuration(dur * 0.16); sp.aIn:SetStartDelay(delay)
                sp.aOut:SetDuration(dur * 0.34); sp.aOut:SetStartDelay(delay + dur * 0.66)
                if f:IsShown() then sp.ag:Play() end
            end
        end

        f._behindStrip = behindStrip
        f._belowBaseH = BELOW_H
        f._refreshBarSnow = StartBarSnow
        if f.fadeOutAnim then
            f.fadeOutAnim:HookScript("OnPlay", function()
                if barSpr and barSpr.Drain then barSpr:Drain() end
            end)
        end
        f:HookScript("OnShow", function() StartBarSnow(true) end)
        f:HookScript("OnHide", DrainBarSnow)
        f:HookScript("OnSizeChanged", function(_, w)
            local rw = math.floor((w or 0) + 0.5)
            if f:IsShown() and math.abs(rw - lastSnowW) > 2 then
                StartBarSnow(true)
            end
        end)
    end

    f:Hide()
    VF:ApplyFontToHierarchy(f)
    barFrame = f
    return f
end

function Bar:UpdateMulti(items)
    if not items or #items == 0 then return end
    local s = (VF.db and VF.db.settings) or {}
    local first = items[1]
    if first.kind == "flight" then
        if s.showFlightTimer == false then
            self:Hide()
            return
        end
    else
        if s.showTimerBar == false then
            self:Hide()
            return
        end
        if not first.isRiding and s.showDockCountdown == false then
            self:Hide()
            return
        end
    end
    local f = CreateBarFrame()

    -- Smoothly fade out any extra stacked bars no longer needed (e.g. stepping from Main Pier onto a Branch)
    for idx, sf in pairs(extraBars) do
        if idx > #items and sf:IsShown() then
            if sf.fadeInAnim and sf.fadeInAnim:IsPlaying() then sf.fadeInAnim:Stop() end
            if sf.fadeOutAnim and not sf.fadeOutAnim:IsPlaying() then
                sf.fadeOutAnim:Play()
            elseif not sf.fadeOutAnim then
                sf:Hide()
            end
        end
    end

    -- Primary bar (item #1) or prominent World Refresh Warning Banner
    if first.isRefreshWarning then
        f.title:Hide()
        f.bar:Hide()
        f.pill:Hide()
        f.warnTitle:SetText(first.title or "")
        f.warnSub:SetText(first.caption or "")
        f.warnTitle:Show()
        f.warnSub:Show()
        local w1 = f.warnTitle:GetStringWidth() or 0
        local w2 = f.warnSub:GetStringWidth() or 0
        f:SetSize(math.max(360, math.ceil(math.max(w1, w2)) + 34), 56)
        f:SetBackdropColor(0.14, 0.08, 0.03, 0.94)
        f:SetBackdropBorderColor(0.96, 0.68, 0.25, 0.95)
    else
        f.warnTitle:Hide()
        f.warnSub:Hide()
        f.title:Show()
        f.bar:Show()
        f:SetSize(270, 42)
        f:SetBackdropColor(0.06, 0.08, 0.12, 0.90)
        ApplyBarVisuals(f, first)
    end
    if f._behindStrip and f._belowBaseH then
        local extraStackH = first.isRefreshWarning and 0 or (math.max(0, #items - 1) * 46)
        f._behindStrip:ClearAllPoints()
        f._behindStrip:SetPoint("TOPLEFT", f, "TOPLEFT", -36, 64)
        f._behindStrip:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 36, -(f._belowBaseH + extraStackH))
    end

    -- Extra stacked bars (items #2..N, e.g. Auberdine 3-boat pier!)
    if not first.isRefreshWarning then
        for i = 2, #items do
            local sf = CreateSubBar(f, i)
            ApplyBarVisuals(sf, items[i])
            local wasHidden = (not sf:IsShown()) or (sf.fadeOutAnim and sf.fadeOutAnim:IsPlaying())
            if sf.fadeOutAnim and sf.fadeOutAnim:IsPlaying() then sf.fadeOutAnim:Stop() end
            if wasHidden then
                sf:SetAlpha(0)
                sf:Show()
                if sf.fadeInAnim then sf.fadeInAnim:Play() else sf:SetAlpha(1) end
            end
        end
    end

    if (not first.isRefreshWarning) and #items == 1 and first.subPillText and first.subPillText ~= "" and s.showTramPlatformPill ~= false then
        f.pill:ClearAllPoints()
        f.pill:SetPoint("TOP", f, "BOTTOM", 0, -4)
        if first.subPillIsSwap then
            f.pill:SetBackdropBorderColor(0.96, 0.30, 0.30, 0.85)
            f.pill.text:SetText("|cffF56565" .. first.subPillText .. "|r")
        else
            f.pill:SetBackdropBorderColor(0.22, 0.85, 0.46, 0.80)
            f.pill.text:SetText("|cff38D975" .. first.subPillText .. "|r")
        end
        f.pill:SetWidth(math.max(270, (f.pill.text:GetStringWidth() or 240) + 20))
        f.pill:Show()
    else
        f.pill:Hide()
    end

    local wasFadingOut = (f.fadeOutAnim and f.fadeOutAnim:IsPlaying())
    local wasHiddenOrFadingOut = (not f:IsShown()) or wasFadingOut
    if wasFadingOut then
        f.fadeOutAnim:Stop()
    end
    if wasHiddenOrFadingOut then
        f:SetAlpha(0)
        f:Show()
        if f.fadeInAnim then f.fadeInAnim:Play() else f:SetAlpha(1) end
        if wasFadingOut and f._refreshBarSnow then
            f._refreshBarSnow(false)
        end
    elseif not f:IsShown() then
        f:SetAlpha(1)
        f:Show()
    end
end

function Bar:Update(info)
    if not info then return end
    self:UpdateMulti({ info })
end

function Bar:Hide(force)
    if not force and VF._testBarUntil and GetTime() < VF._testBarUntil then return end
    if not barFrame or not barFrame:IsShown() then return end
    if barFrame.fadeOutAnim and barFrame.fadeOutAnim:IsPlaying() then return end
    if barFrame.fadeInAnim and barFrame.fadeInAnim:IsPlaying() then
        barFrame.fadeInAnim:Stop()
    end
    if barFrame.fadeOutAnim then
        barFrame.fadeOutAnim:Play()
    else
        barFrame:Hide()
    end
end

function Bar:ResetPosition()
    if barFrame then
        barFrame:ClearAllPoints()
        barFrame:SetPoint("TOP", UIParent, "TOP", 0, -120)
    end
end

-- ============================================================================
-- Deeprun Tram (Instance 369) Minimap Track 1 / Track 2 Rail & Badge Overlay
-- Track 1 (North, closer to exit): x = 4.6 | Track 2 (South): x = -45.4
-- ============================================================================
local tramMMFrame = nil
local tramMMBadges = nil
local MINIMAP_INDOOR_RADII = { [0] = 150, [1] = 120, [2] = 90, [3] = 60, [4] = 40, [5] = 25 }

local function GetMinimapViewRadius()
    if C_Minimap and C_Minimap.GetViewRadius then
        local r = C_Minimap.GetViewRadius()
        if r and r > 0 then return r end
    end
    local zoom = (Minimap and Minimap.GetZoom and Minimap:GetZoom()) or 0
    return MINIMAP_INDOOR_RADII[zoom] or 90
end

local function ClipSegmentToCircle(x1, y1, x2, y2, r2)
    local dx, dy = x2 - x1, y2 - y1
    local a = dx * dx + dy * dy
    if a < 1e-6 then
        if (x1 * x1 + y1 * y1) <= r2 then return x1, y1, x2, y2 end
        return nil
    end
    local b = 2 * (x1 * dx + y1 * dy)
    local c = (x1 * x1 + y1 * y1) - r2
    local disc = b * b - 4 * a * c
    if disc < 0 then return nil end
    local sq = math.sqrt(disc)
    local t1 = math.max(0, (-b - sq) / (2 * a))
    local t2 = math.min(1, (-b + sq) / (2 * a))
    if t1 >= t2 then return nil end
    return x1 + t1 * dx, y1 + t1 * dy, x1 + t2 * dx, y1 + t2 * dy
end

local function CreateTramBadge(parent, numText)
    local b = CreateFrame("Frame", nil, parent)
    b:SetSize(18, 18)
    b:EnableMouse(false)

    local ring = b:CreateTexture(nil, "ARTWORK")
    ring:SetAllPoints()
    ring:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
    ring:SetVertexColor(0.22, 0.96, 0.50, 0.95)
    b.bg = ring

    local fill = b:CreateTexture(nil, "ARTWORK", nil, 1)
    fill:SetPoint("TOPLEFT", 2, -2)
    fill:SetPoint("BOTTOMRIGHT", -2, 2)
    fill:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
    fill:SetVertexColor(0.05, 0.08, 0.14, 0.95)

    local txt = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    txt:SetPoint("CENTER", b, "CENTER", 0, 0)
    txt:SetText(numText)
    b.txt = txt
    b:Hide()
    return b
end

local function CreateTramLine(parent)
    local out = parent:CreateLine(nil, "ARTWORK", nil, -1)
    out:SetTexture("Interface\\Buttons\\WHITE8x8")
    out:SetThickness(5.0)
    out:SetVertexColor(0.04, 0.06, 0.10, 0.85)
    out:Hide()

    local line = parent:CreateLine(nil, "ARTWORK", nil, 0)
    line:SetTexture("Interface\\Buttons\\WHITE8x8")
    line:SetThickness(2.6)
    line:Hide()
    return out, line
end

local function EnsureTramMinimapOverlay()
    if tramMMFrame or not Minimap then return end
    tramMMFrame = CreateFrame("Frame", nil, Minimap)
    tramMMFrame:SetAllPoints(Minimap)
    tramMMFrame:SetFrameLevel((Minimap:GetFrameLevel() or 5) + 8)
    tramMMFrame:EnableMouse(false)
    tramMMFrame:Hide()

    local out1, line1 = CreateTramLine(tramMMFrame)
    local out2, line2 = CreateTramLine(tramMMFrame)
    tramMMBadges = {
        t1 = CreateTramBadge(tramMMFrame, "1"),
        t2 = CreateTramBadge(tramMMFrame, "2"),
        out1 = out1, line1 = line1,
        out2 = out2, line2 = line2,
    }

    local elapsedAcc = 0
    tramMMFrame:SetScript("OnUpdate", function(self, elapsed)
        elapsedAcc = elapsedAcc + elapsed
        if elapsedAcc < 0.08 then return end
        elapsedAcc = 0

        if VF.db and VF.db.settings and VF.db.settings.showTramMinimapTracks == false then
            tramMMBadges.t1:Hide(); tramMMBadges.t2:Hide()
            tramMMBadges.out1:Hide(); tramMMBadges.line1:Hide()
            tramMMBadges.out2:Hide(); tramMMBadges.line2:Hide()
            return
        end
        if not UnitPosition then self:Hide(); return end
        local ok, px, py, _, inst = pcall(UnitPosition, "player")
        if not ok or inst ~= 369 or type(px) ~= "number" or type(py) ~= "number" then
            tramMMBadges.t1:Hide(); tramMMBadges.t2:Hide()
            tramMMBadges.out1:Hide(); tramMMBadges.line1:Hide()
            tramMMBadges.out2:Hide(); tramMMBadges.line2:Hide()
            self:Hide()
            return
        end

        local isSW = (py >= 1250)
        local platY = isSW and 2500.0 or 22.0
        local railY1 = isSW and 2435.0 or -15.0
        local railY2 = isSW and 2530.0 or 78.0
        local mmRadius = (Minimap:GetWidth() or 140) * 0.5
        local viewRadius = GetMinimapViewRadius()
        if viewRadius <= 0 then return end
        local scale = mmRadius / viewRadius
        local clipR2 = (mmRadius - 4) * (mmRadius - 4)
        local maxR2 = (mmRadius - 10) * (mmRadius - 10)

        local isRotating = GetCVar and GetCVar("rotateMinimap") == "1"
        local facing = (isRotating and GetPlayerFacing and GetPlayerFacing()) or 0
        local cosF = isRotating and math.cos(facing) or 1
        local sinF = isRotating and math.sin(facing) or 0

        local function ToMM(wx, wy)
            local sx = (py - wy) * scale
            local sy = (wx - px) * scale
            if isRotating then
                return sx * cosF + sy * sinF, -sx * sinF + sy * cosF
            end
            return sx, sy
        end

        local nextRouteId = nil
        if VF.Transit and VF.Transit.GetNextArrival then
            local _, _, isTimed, _, bestRouteId = VF.Transit:GetNextArrival("tram-stormwind-ironforge", isSW and "a" or "b")
            if isTimed then nextRouteId = bestRouteId end
        end

        local tracks = {
            { badge = tramMMBadges.t1, out = tramMMBadges.out1, line = tramMMBadges.line1, wx = 4.6,   id = "tram-176080" },
            { badge = tramMMBadges.t2, out = tramMMBadges.out2, line = tramMMBadges.line2, wx = -45.4, id = "tram-176082" },
        }
        for _, t in ipairs(tracks) do
            local r, g, b
            if nextRouteId == nil then
                r, g, b = 0.35, 0.78, 0.96
            elseif nextRouteId == t.id then
                r, g, b = 0.22, 0.96, 0.50 -- Bright emerald green: arriving next / boarding
            else
                r, g, b = 0.96, 0.26, 0.26 -- Vivid red: other track
            end

            local ax, ay = ToMM(t.wx, railY1)
            local bx, by = ToMM(t.wx, railY2)
            local x1, y1, x2, y2 = ClipSegmentToCircle(ax, ay, bx, by, clipR2)
            if x1 then
                t.out:SetStartPoint("CENTER", Minimap, x1, y1)
                t.out:SetEndPoint("CENTER", Minimap, x2, y2)
                t.out:Show()
                t.line:SetVertexColor(r, g, b, 0.92)
                t.line:SetStartPoint("CENTER", Minimap, x1, y1)
                t.line:SetEndPoint("CENTER", Minimap, x2, y2)
                t.line:Show()
            else
                t.out:Hide()
                t.line:Hide()
            end

            local sx, sy = ToMM(t.wx, platY)
            if (sx * sx + sy * sy) <= maxR2 then
                t.badge:ClearAllPoints()
                t.badge:SetPoint("CENTER", Minimap, "CENTER", sx, sy)
                t.badge.bg:SetVertexColor(r, g, b, 1.0)
                t.badge.txt:SetTextColor(r, g, b)
                t.badge:Show()
            else
                t.badge:Hide()
            end
        end
    end)
end

local function CheckTramMinimapZone()
    C_Timer.After(0.5, function()
        if not UnitPosition then return end
        local ok, _, _, _, inst = pcall(UnitPosition, "player")
        if ok and inst == 369 then
            EnsureTramMinimapOverlay()
            if tramMMFrame then tramMMFrame:Show() end
        elseif tramMMFrame then
            tramMMFrame:Hide()
        end
    end)
end

VF:RegisterGameEvent("PLAYER_ENTERING_WORLD", CheckTramMinimapZone)
VF:RegisterGameEvent("ZONE_CHANGED_NEW_AREA", CheckTramMinimapZone)

-- ============================================================================
-- Multi-Hub Numbered Pier Minimap Badges (Auberdine 1/2/3 & Menethil 1/2)
-- ============================================================================
local HUB_PIER_GROUPS = {
    {
        inst = 1, cx = 6500, cy = 800, radius = 500,
        piers = {
            { num = "1", wx = 6406.2, wy = 823.1, serviceId = "boat-auberdine-menethil",  side = "a", label = "Menethil Harbor (" .. VF.ARROW_ICON .. " Southshore)" },
            { num = "2", wx = 6548.3, wy = 942.2, serviceId = "boat-stormwind-auberdine", side = "b", label = "Stormwind Harbor" },
            { num = "3", wx = 6594.4, wy = 759.8, serviceId = "boat-auberdine-ruttheran", side = "a", label = "Rut'theran Village" },
        },
    },
    {
        inst = 0, cx = -3810, cy = -640, radius = 500,
        piers = {
            { num = "1", wx = -3709.5, wy = -575.1, serviceId = "boat-menethil-southshore", side = "a", label = "Southshore (" .. VF.ARROW_ICON .. " Auberdine)" },
            { num = "2", wx = -3905.2, wy = -585.8, serviceId = "boat-menethil-theramore",  side = "a", label = "Theramore" },
        },
    },
    {
        inst = 1, cx = 1344, cy = -4650, radius = 350,
        piers = {
            { num = "1", wx = 1331.0, wy = -4649.6, serviceId = "zeppelin-orgrimmar-undercity", side = "a", label = "Undercity", kind = "zeppelin" },
            { num = "2", wx = 1354.0, wy = -4642.7, serviceId = "zeppelin-orgrimmar-gromgol",   side = "a", label = "Grom'gol",  kind = "zeppelin" },
        },
    },
    {
        inst = 0, cx = 2060, cy = 265, radius = 350,
        piers = {
            { num = "1", wx = 2064.0, wy = 288.6, serviceId = "zeppelin-orgrimmar-undercity", side = "b", label = "Orgrimmar", kind = "zeppelin" },
            { num = "2", wx = 2054.7, wy = 241.6, serviceId = "zeppelin-undercity-gromgol",   side = "a", label = "Grom'gol",  kind = "zeppelin" },
        },
    },
    {
        inst = 0, cx = -12430, cy = 212, radius = 350,
        piers = {
            { num = "1", wx = -12441.2, wy = 215.2, serviceId = "zeppelin-orgrimmar-gromgol", side = "b", label = "Orgrimmar", kind = "zeppelin" },
            { num = "2", wx = -12417.8, wy = 208.2, serviceId = "zeppelin-undercity-gromgol", side = "b", label = "Undercity", kind = "zeppelin" },
        },
    },
}
local hubMMFrame = nil
local hubBadges = nil
local hoveredHubBadge = nil
local hoveredHubPier = nil
local hubTooltipTicker = nil

local function RefreshHubBadgeTooltip()
    if not hoveredHubBadge or not hoveredHubPier or not GameTooltip:IsOwned(hoveredHubBadge) then
        hoveredHubBadge, hoveredHubPier = nil, nil
        if hubTooltipTicker then
            hubTooltipTicker:Cancel()
            hubTooltipTicker = nil
        end
        return
    end
    local L = VF.L
    local p = hoveredHubPier
    GameTooltip:ClearLines()
    local kindLbl = (p.kind == "zeppelin") and L["KIND_ZEPPELIN"] or L["KIND_BOAT"]
    GameTooltip:AddLine(string.format("|cffE5B842[%s]|r |cffFFFFFF%s %s %s|r", p.num, kindLbl, VF.ARROW_ICON, p.label))
    if VF.Transit and VF.Transit.GetNextArrival then
        local arrSec, depSec, isTimed, _, _, ageSec = VF.Transit:GetNextArrival(p.serviceId, p.side)
        if isTimed and arrSec ~= nil then
            if arrSec == 0 then
                GameTooltip:AddLine("|cff38D975" .. string.format(L["BOARDING_FMT"], VF:FormatTime(depSec or 0)) .. "|r")
            else
                GameTooltip:AddLine("|cff66CCFF" .. string.format(L["ARRIVES_DEPARTS_FMT"], VF:FormatTime(arrSec), VF:FormatTime(depSec or arrSec)) .. "|r")
            end
            if ageSec then
                local mins = math.floor(ageSec / 60)
                if mins < 1 then
                    GameTooltip:AddLine("|cff68D391" .. L["AGE_JUST_NOW"] .. "|r")
                elseif ageSec >= 7200 then
                    GameTooltip:AddLine("|cffF87171" .. string.format(L["AGE_VERY_OLD_FMT"] or "Rough (~%dh ago)", math.max(2, math.floor(ageSec / 3600))) .. "|r")
                elseif ageSec >= 2700 then
                    GameTooltip:AddLine("|cffF6AD55" .. string.format(L["AGE_STALE_FMT"], mins) .. "|r")
                else
                    GameTooltip:AddLine("|cff68D391" .. string.format(L["AGE_FRESH_FMT"], mins) .. "|r")
                end
            end
        else
            GameTooltip:AddLine("|cff8892A0" .. L["NO_DATA"] .. "|r")
        end
    end
    GameTooltip:Show()
end

local function EnsureHubMinimapOverlay()
    if hubMMFrame or not Minimap then return end
    hubMMFrame = CreateFrame("Frame", nil, Minimap)
    hubMMFrame:SetAllPoints(Minimap)
    hubMMFrame:SetFrameLevel((Minimap:GetFrameLevel() or 5) + 8)
    hubMMFrame:EnableMouse(false)
    hubBadges = {}
    for i = 1, 4 do
        local b = CreateTramBadge(hubMMFrame, tostring(i))
        b:EnableMouse(true)
        b:SetScript("OnEnter", function(self)
            if not self._pierData then return end
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            hoveredHubBadge = self
            hoveredHubPier = self._pierData
            RefreshHubBadgeTooltip()
            if not hubTooltipTicker and C_Timer and C_Timer.NewTicker then
                hubTooltipTicker = C_Timer.NewTicker(1.0, RefreshHubBadgeTooltip)
            end
        end)
        b:SetScript("OnLeave", function(self)
            if hoveredHubBadge == self then
                hoveredHubBadge, hoveredHubPier = nil, nil
            end
            GameTooltip:Hide()
        end)
        hubBadges[i] = b
    end

    local acc = 0
    hubMMFrame:SetScript("OnUpdate", function(_, elapsed)
        acc = acc + elapsed
        if acc < 0.12 then return end
        acc = 0

        if VF.db and VF.db.settings and VF.db.settings.showMinimapPierBadges == false then
            for i = 1, #hubBadges do hubBadges[i]:Hide() end
            return
        end
        if not UnitPosition then return end
        local ok, px, py, _, inst = pcall(UnitPosition, "player")
        if not ok or type(px) ~= "number" or type(py) ~= "number" then
            for i = 1, #hubBadges do hubBadges[i]:Hide() end
            return
        end

        local activeGroup = nil
        for _, grp in ipairs(HUB_PIER_GROUPS) do
            if grp.inst == inst then
                local dcx, dcy = px - grp.cx, py - grp.cy
                if (dcx * dcx + dcy * dcy) <= (grp.radius * grp.radius) then
                    activeGroup = grp
                    break
                end
            end
        end
        if not activeGroup then
            for i = 1, #hubBadges do hubBadges[i]:Hide() end
            return
        end

        local mmRadius = (Minimap:GetWidth() or 140) * 0.5
        local viewRadius = GetMinimapViewRadius()
        if viewRadius <= 0 then return end
        local scale = mmRadius / viewRadius
        local maxR2 = (mmRadius - 8) * (mmRadius - 8)
        local isRotating = GetCVar and GetCVar("rotateMinimap") == "1"
        local facing = (isRotating and GetPlayerFacing and GetPlayerFacing()) or 0
        local cosF = isRotating and math.cos(facing) or 1
        local sinF = isRotating and math.sin(facing) or 0

        for i = 1, #hubBadges do
            local p = activeGroup.piers[i]
            local badge = hubBadges[i]
            if p then
                local sx = (py - p.wy) * scale
                local sy = (p.wx - px) * scale
                if isRotating then
                    sx, sy = sx * cosF + sy * sinF, -sx * sinF + sy * cosF
                end
                if (sx * sx + sy * sy) <= maxR2 then
                    local r, g, b = 0.90, 0.72, 0.25
                    if VF.Transit and VF.Transit.GetNextArrival then
                        local arrSec, _, isTimed = VF.Transit:GetNextArrival(p.serviceId, p.side)
                        if isTimed then
                            if arrSec == 0 then r, g, b = 0.22, 0.96, 0.50
                            else r, g, b = 0.35, 0.80, 1.00 end
                        end
                    end
                    badge._pierData = p
                    badge.txt:SetText(p.num)
                    badge:ClearAllPoints()
                    badge:SetPoint("CENTER", Minimap, "CENTER", sx, sy)
                    badge.bg:SetVertexColor(r, g, b, 1.0)
                    badge.txt:SetTextColor(r, g, b)
                    badge:Show()
                else
                    badge:Hide()
                end
            else
                badge:Hide()
            end
        end
    end)
end

VF:RegisterGameEvent("PLAYER_LOGIN", function()
    EnsureHubMinimapOverlay()
end)

-- ============================================================================
-- TEMPORARY DEV TOOL: Live /vf poly Minimap Preview (remove with /vf poly)
-- ============================================================================
local polyMMFrame = nil
local polyMMLines = {}
local polyMMDots = {}

local function GetPolyMMLine(idx)
    if polyMMLines[idx] then return polyMMLines[idx] end
    local l = polyMMFrame:CreateLine(nil, "OVERLAY")
    l:SetTexture("Interface\\Buttons\\WHITE8x8")
    l:SetThickness(2.2)
    l:Hide()
    polyMMLines[idx] = l
    return l
end

local function GetPolyMMDot(idx)
    if polyMMDots[idx] then return polyMMDots[idx] end
    local d = CreateFrame("Frame", nil, polyMMFrame)
    d:SetSize(13, 13)
    d:EnableMouse(false)
    local bg = d:CreateTexture(nil, "ARTWORK")
    bg:SetAllPoints()
    bg:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
    bg:SetVertexColor(0.22, 0.96, 0.50, 0.95)
    local txt = d:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    txt:SetPoint("CENTER", 0, 0)
    txt:SetText(tostring(idx))
    d.txt = txt
    d:Hide()
    polyMMDots[idx] = d
    return d
end

local function EnsurePolyMinimapPreview()
    if polyMMFrame or not Minimap then return end
    polyMMFrame = CreateFrame("Frame", nil, Minimap)
    polyMMFrame:SetAllPoints(Minimap)
    polyMMFrame:SetFrameLevel((Minimap:GetFrameLevel() or 5) + 12)
    polyMMFrame:EnableMouse(false)

    local acc = 0
    polyMMFrame:SetScript("OnUpdate", function(_, elapsed)
        acc = acc + elapsed
        if acc < 0.08 then return end
        acc = 0

        local buf = VF._polyBuf
        if not buf or #buf == 0 then
            for i = 1, #polyMMLines do polyMMLines[i]:Hide() end
            for i = 1, #polyMMDots do polyMMDots[i]:Hide() end
            return
        end
        if not UnitPosition then return end
        local ok, px, py, _, inst = pcall(UnitPosition, "player")
        if not ok or type(px) ~= "number" or type(py) ~= "number" or buf[1][3] ~= inst then
            for i = 1, #polyMMLines do polyMMLines[i]:Hide() end
            for i = 1, #polyMMDots do polyMMDots[i]:Hide() end
            return
        end

        local mmRadius = (Minimap:GetWidth() or 140) * 0.5
        local viewRadius = GetMinimapViewRadius()
        if viewRadius <= 0 then return end
        local scale = mmRadius / viewRadius
        local clipR2 = (mmRadius - 3) * (mmRadius - 3)
        local maxR2 = (mmRadius - 6) * (mmRadius - 6)
        local isRotating = GetCVar and GetCVar("rotateMinimap") == "1"
        local facing = (isRotating and GetPlayerFacing and GetPlayerFacing()) or 0
        local cosF = isRotating and math.cos(facing) or 1
        local sinF = isRotating and math.sin(facing) or 0

        local function ToMM(wx, wy)
            local sx = (py - wy) * scale
            local sy = (wx - px) * scale
            if isRotating then
                return sx * cosF + sy * sinF, -sx * sinF + sy * cosF
            end
            return sx, sy
        end

        local n = #buf
        local mmPts = {}
        for i = 1, n do
            local sx, sy = ToMM(buf[i][1], buf[i][2])
            mmPts[i] = { sx, sy }
            local dot = GetPolyMMDot(i)
            if (sx * sx + sy * sy) <= maxR2 then
                dot:ClearAllPoints()
                dot:SetPoint("CENTER", Minimap, "CENTER", sx, sy)
                dot:Show()
            else
                dot:Hide()
            end
        end
        for i = n + 1, #polyMMDots do polyMMDots[i]:Hide() end

        local lineIdx = 0
        for i = 1, n - 1 do
            local x1, y1, x2, y2 = ClipSegmentToCircle(mmPts[i][1], mmPts[i][2], mmPts[i + 1][1], mmPts[i + 1][2], clipR2)
            if x1 then
                lineIdx = lineIdx + 1
                local l = GetPolyMMLine(lineIdx)
                l:SetVertexColor(0.22, 0.96, 0.50, 0.95) -- Neon green perimeter edge
                l:SetStartPoint("CENTER", Minimap, x1, y1)
                l:SetEndPoint("CENTER", Minimap, x2, y2)
                l:Show()
            end
        end
        -- Preview closing edge (last -> first) in cyan when >= 3 points
        if n >= 3 then
            local x1, y1, x2, y2 = ClipSegmentToCircle(mmPts[n][1], mmPts[n][2], mmPts[1][1], mmPts[1][2], clipR2)
            if x1 then
                lineIdx = lineIdx + 1
                local l = GetPolyMMLine(lineIdx)
                l:SetVertexColor(0.35, 0.82, 1.00, 0.65) -- Cyan closing preview
                l:SetStartPoint("CENTER", Minimap, x1, y1)
                l:SetEndPoint("CENTER", Minimap, x2, y2)
                l:Show()
            end
        end
        for i = lineIdx + 1, #polyMMLines do polyMMLines[i]:Hide() end
    end)
end

VF:RegisterGameEvent("PLAYER_LOGIN", function()
    if VF.Theme and VF.Theme.RegisterListener then
        VF.Theme:RegisterListener(function()
            if barFrame and VF.Theme.ApplyWindowBackdrop then
                VF.Theme:ApplyWindowBackdrop(barFrame, "bar")
                if barFrame.pill then
                    VF.Theme:ApplyWindowBackdrop(barFrame.pill, "compact")
                end
                for _, sf in pairs(extraBars) do
                    VF.Theme:ApplyWindowBackdrop(sf, "bar")
                end
            end
        end)
    end
    if VF.ENABLE_POLY_DEV_TOOL then
        EnsurePolyMinimapPreview()
    end
end)
