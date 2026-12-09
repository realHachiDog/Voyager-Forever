-- Voyager: Forever - UI/SeasonalFX.lua
-- Modular pixel-art seasonal effects: New Year's Fireworks, Spring Day/Night, Summer Day/Night.
local _, VF = ...

-- ============================================================================
-- Effective Season Override Helper (reads /vf season override OR persistent Settings dropdown)
-- ============================================================================
function VF:GetSeasonOverride()
    if VF._debugSeasonOverride ~= nil then
        return VF._debugSeasonOverride
    end
    local saved = VF.db and VF.db.settings and VF.db.settings.seasonalThemeOverride
    if type(saved) == "string" and saved ~= "" then
        return saved
    end
    return "auto"
end

-- ============================================================================
-- Realistic 1px Ballistic New Year's Fireworks Engine (Dec 31 - Jan 2)
-- True drag + gravity parabolas, 1px rocket & spark trails, and glitter fade.
-- Zero CPU when idle: OnUpdate detaches automatically once all sparks extinguish!
-- ============================================================================
function VF:IsNewYearActive()
    if VF.db and VF.db.settings and VF.db.settings.showSeasonalEffects == false then
        return false
    end
    local ov = VF:GetSeasonOverride()
    if ov == "off" then return false end
    if ov == "newyear" then return true end
    if ov and ov ~= "auto" then return false end
    if not date then return false end
    local t = date("*t")
    if not t then return false end
    return (t.month == 12 and t.day == 31) or (t.month == 1 and t.day <= 2)
end

local FIREWORK_PALETTES = {
    { { 1.00, 0.84, 0.30 }, { 1.00, 0.96, 0.78 } }, -- Gold / Champagne
    { { 0.24, 0.88, 1.00 }, { 0.76, 0.97, 1.00 } }, -- Cyan / Ice Blue
    { { 1.00, 0.32, 0.78 }, { 1.00, 0.76, 0.94 } }, -- Magenta / Rose
    { { 0.28, 0.96, 0.54 }, { 0.78, 1.00, 0.86 } }, -- Emerald / Mint
    { { 1.00, 0.42, 0.22 }, { 1.00, 0.84, 0.44 } }, -- Crimson / Amber
    { { 0.62, 0.30, 1.00 }, { 0.88, 0.78, 1.00 } }, -- Royal Violet / Lavender
    { { 0.24, 0.48, 1.00 }, { 0.76, 0.88, 1.00 } }, -- Sapphire / Cobalt Blue
    { { 1.00, 0.18, 0.26 }, { 1.00, 0.78, 0.80 } }, -- Ruby Red / Blush
    { { 0.76, 0.84, 0.96 }, { 1.00, 1.00, 1.00 } }, -- Titanium Silver / Diamond
    { { 0.72, 1.00, 0.22 }, { 0.94, 1.00, 0.76 } }, -- Electric Lime / Lemon
}

function VF:AttachFireworks(targetFrame, opts)
    opts = opts or {}
    local stripH = opts.stripH or 132
    local padX = opts.padX or 36
    local drainOnHide = opts.drainOnHide and true or false
    local maxPool = opts.poolSize or 1100
    local sparksPerBurst = opts.sparks or 26
    local launchInterval = opts.interval or 2.1
    local maxSalvo = opts.maxSalvo or 8

    local host = CreateFrame("Frame", nil, drainOnHide and UIParent or targetFrame)
    host:SetFrameStrata(targetFrame:GetFrameStrata() or "MEDIUM")
    host:SetFrameLevel((targetFrame:GetFrameLevel() or 10) + 4)
    host:SetPoint("BOTTOMLEFT", targetFrame, "TOPLEFT", -padX, -2)
    host:SetPoint("BOTTOMRIGHT", targetFrame, "TOPRIGHT", padX, -2)
    host:SetHeight(stripH)
    host:EnableMouse(false)
    host:Hide()

    -- Pre-allocated 1px/2px pixel-snapped texture pool (0 GC allocations during animation!)
    local pool = {}
    for i = 1, maxPool do
        local tex = host:CreateTexture(nil, "OVERLAY")
        tex:SetTexture("Interface\\Buttons\\WHITE8x8")
        tex:SetBlendMode("ADD")
        if tex.SetSnapToPixelGrid then tex:SetSnapToPixelGrid(true) end
        if tex.SetTexelSnappingBias then tex:SetTexelSnappingBias(0) end
        tex:Hide()
        pool[i] = {
            tex = tex,
            active = false,
            kind = 0, -- 1=rocket, 2=spark, 3=trail, 4=flash
            x = 0,
            y = 0,
            vx = 0,
            vy = 0,
            age = 0,
            life = 1,
            drag = 1,
            grav = 0,
            r = 1,
            g = 1,
            b = 1,
            a0 = 1,
            sz = 1,
            twinkle = false,
            trailAcc = 0,
            pal = nil,
        }
    end

    local poolCursor = 1
    local function Acquire()
        for _ = 1, maxPool do
            local p = pool[poolCursor]
            poolCursor = (poolCursor % maxPool) + 1
            if not p.active then
                p.active = true
                return p
            end
        end
        return nil
    end

    local function SpawnTrailDot(x, y, r, g, b, alpha, life, sz)
        local p = Acquire()
        if not p then return end
        p.kind = 3
        p.x, p.y = x, y
        p.vx, p.vy = 0, -4
        p.age, p.life = 0, life
        p.drag, p.grav = 0.96, 8
        p.r, p.g, p.b, p.a0 = r, g, b, alpha
        p.sz = sz or 1
        p.twinkle = false
        p.tex:SetTexture("Interface\\Buttons\\WHITE8x8")
        p.tex:SetSize(p.sz, p.sz)
        p.tex:SetVertexColor(r, g, b, alpha)
        p.tex:ClearAllPoints()
        p.tex:SetPoint("CENTER", host, "BOTTOMLEFT", x, y)
        p.tex:Show()
    end

    local function ExplodeAt(bx, by, pal)
        local c1, c2 = pal[1], pal[2]

        -- Soft core flash
        local fl = Acquire()
        if fl then
            fl.kind = 4
            fl.x, fl.y = bx, by
            fl.vx, fl.vy = 0, 0
            fl.age, fl.life = 0, 0.28
            fl.drag, fl.grav = 1, 0
            fl.r, fl.g, fl.b, fl.a0 = c2[1], c2[2], c2[3], 0.85
            fl.sz = 20
            fl.twinkle = false
            fl.tex:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
            fl.tex:SetSize(20, 20)
            fl.tex:SetVertexColor(fl.r, fl.g, fl.b, fl.a0)
            fl.tex:ClearAllPoints()
            fl.tex:SetPoint("CENTER", host, "BOTTOMLEFT", bx, by)
            fl.tex:Show()
        end

        -- 2-ring spherical burst (outer willow/chrysanthemum + inner glittering core)
        local outerN = math.floor(sparksPerBurst * 0.68)
        local innerN = sparksPerBurst - outerN
        for i = 1, sparksPerBurst do
            local sp = Acquire()
            if not sp then break end
            local isInner = (i > outerN)
            local idx = isInner and (i - outerN) or i
            local tot = isInner and innerN or outerN
            local angle = ((idx - 1) / math.max(1, tot)) * (math.pi * 2) + (math.random() - 0.5) * 0.28
            local speed = (isInner and (30 + math.random() * 18) or (54 + math.random() * 28)) * (stripH / 128)
            local col = (isInner or (i % 4 == 0)) and c2 or c1

            sp.kind = 2
            sp.x, sp.y = bx, by
            sp.vx = math.cos(angle) * speed
            sp.vy = math.sin(angle) * speed + 8 -- slight upward lift for natural bloom
            sp.age = 0
            sp.life = isInner and (1.25 + math.random() * 0.45) or (1.65 + math.random() * 0.65)
            sp.drag = 0.968 -- realistic air resistance so sparks decelerate smoothly!
            sp.grav = 34    -- gentle, graceful gravity droop
            sp.r, sp.g, sp.b = col[1], col[2], col[3]
            sp.a0 = 1.0
            sp.sz = isInner and 1.2 or 1.6
            sp.twinkle = (i % 2 == 0)
            sp.trailAcc = 0
            sp.tex:SetTexture("Interface\\Buttons\\WHITE8x8")
            sp.tex:SetSize(sp.sz, sp.sz)
            sp.tex:SetVertexColor(sp.r, sp.g, sp.b, 1.0)
            sp.tex:ClearAllPoints()
            sp.tex:SetPoint("CENTER", host, "BOTTOMLEFT", bx, by)
            sp.tex:Show()
        end
    end

    local running = false
    local nextLaunchAcc = 0
    local nextLaunchTarget = 0.2
    local queuedLaunches = {}

    local function LaunchRocket()
        local rk = Acquire()
        if not rk then return end
        local frameW = math.max(120, targetFrame:GetWidth() or 270)
        local startX = padX + 20 + math.random() * math.max(20, frameW - 40)
        local targetH = stripH * (0.56 + math.random() * 0.26)
        local grav = 68
        local flightTime = 0.62 + math.random() * 0.22
        -- Exact initial vertical velocity to reach apex cleanly at flightTime: v0 = h/t + 0.5*g*t
        local vy0 = (targetH / flightTime) + (0.5 * grav * flightTime)
        local vx0 = -18 + math.random() * 36
        local pal = FIREWORK_PALETTES[math.random(1, #FIREWORK_PALETTES)]

        rk.kind = 1
        rk.x, rk.y = startX, 0
        rk.vx, rk.vy = vx0, vy0
        rk.age = 0
        rk.life = flightTime
        rk.drag = 0.995
        rk.grav = grav
        rk.r, rk.g, rk.b, rk.a0 = pal[2][1], pal[2][2], pal[2][3], 1.0
        rk.sz = 2
        rk.trailAcc = 0
        rk.pal = pal
        rk.tex:SetTexture("Interface\\Buttons\\WHITE8x8")
        rk.tex:SetSize(1.5, 4)
        rk.tex:SetVertexColor(rk.r, rk.g, rk.b, 1.0)
        rk.tex:ClearAllPoints()
        rk.tex:SetPoint("CENTER", host, "BOTTOMLEFT", startX, 0)
        rk.tex:Show()
    end

    local function OnUpdate(_, elapsed)
        local dt = math.min(0.05, elapsed or 0.016)
        if running then
            if not targetFrame:IsShown() then
                running = false
                for qi = #queuedLaunches, 1, -1 do queuedLaunches[qi] = nil end
            else
                -- Fire any staggered rockets remaining in the current salvo
                for qi = #queuedLaunches, 1, -1 do
                    queuedLaunches[qi] = queuedLaunches[qi] - dt
                    if queuedLaunches[qi] <= 0 then
                        table.remove(queuedLaunches, qi)
                        LaunchRocket()
                    end
                end
                nextLaunchAcc = nextLaunchAcc + dt
                if nextLaunchAcc >= nextLaunchTarget then
                    nextLaunchAcc = 0
                    -- Random salvo of 1..maxSalvo rockets (up to 8-rocket grand finales!)
                    local count = math.random(1, maxSalvo)
                    LaunchRocket()
                    local stagger = 0
                    for k = 2, count do
                        stagger = stagger + 0.08 + math.random() * 0.22
                        queuedLaunches[#queuedLaunches + 1] = stagger
                    end
                    nextLaunchTarget = launchInterval * (0.75 + math.random() * 0.65) + (count - 1) * 0.25
                end
            end
        end

        local anyActive = false
        local dragScale = dt * 60
        for i = 1, maxPool do
            local p = pool[i]
            if p.active then
                p.age = p.age + dt
                if p.age >= p.life then
                    p.active = false
                    p.tex:Hide()
                    if p.kind == 1 and p.pal then
                        ExplodeAt(p.x, p.y, p.pal)
                        anyActive = true
                    end
                else
                    anyActive = true
                    local t = p.age / p.life
                    if p.kind == 4 then
                        -- Core flash expands briefly and fades smoothly
                        local a = p.a0 * (1 - t) * (1 - t)
                        local s = p.sz * (0.65 + t * 0.75)
                        p.tex:SetSize(s, s)
                        p.tex:SetVertexColor(p.r, p.g, p.b, a)
                    else
                        -- True ballistic step (exponential drag + gravity)
                        if p.drag < 1 then
                            local d = p.drag ^ dragScale
                            p.vx = p.vx * d
                            p.vy = p.vy * d
                        end
                        p.vy = p.vy - p.grav * dt
                        p.x = p.x + p.vx * dt
                        p.y = p.y + p.vy * dt

                        -- Spawn crisp 1px trails behind rising rockets and bright sparks
                        if p.kind == 1 then
                            p.trailAcc = p.trailAcc + dt
                            if p.trailAcc >= 0.028 then
                                p.trailAcc = 0
                                SpawnTrailDot(p.x, p.y, 1.0, 0.86, 0.52, 0.65, 0.24, 1)
                            end
                        elseif p.kind == 2 and t < 0.72 then
                            p.trailAcc = p.trailAcc + dt
                            if p.trailAcc >= 0.055 then
                                p.trailAcc = 0
                                SpawnTrailDot(p.x, p.y, p.r, p.g, p.b, 0.42 * (1 - t), 0.26, 1)
                            end
                        end

                        local a = p.a0 * (1 - t)
                        if p.kind == 2 then
                            a = (t < 0.55) and p.a0 or (p.a0 * ((1 - t) / 0.45) ^ 1.4)
                            if p.twinkle and t > 0.45 then
                                local flick = 0.55 + 0.45 * math.sin(p.age * 34 + i)
                                a = a * flick
                            end
                        end
                        p.tex:SetVertexColor(p.r, p.g, p.b, math.max(0, math.min(1, a)))
                        p.tex:ClearAllPoints()
                        p.tex:SetPoint("CENTER", host, "BOTTOMLEFT", p.x, p.y)
                    end
                end
            end
        end

        if not running and not anyActive then
            host:SetScript("OnUpdate", nil)
            host:Hide()
        end
    end

    local ctrl = {}
    function ctrl:Stop()
        running = false
        host:SetScript("OnUpdate", nil)
        for i = 1, maxPool do
            pool[i].active = false
            pool[i].tex:Hide()
        end
        host:Hide()
    end

    function ctrl:Drain()
        running = false
        if not drainOnHide then
            self:Stop()
        end
    end

    function ctrl:Start()
        if not VF:IsNewYearActive() or not targetFrame:IsShown() then
            self:Stop()
            return
        end
        host:Show()
        if running then return end
        running = true
        nextLaunchAcc = 0
        nextLaunchTarget = 0.12
        host:SetScript("OnUpdate", OnUpdate)
    end

    return ctrl
end

-- ============================================================================
-- Day/Night & Seasonal Pixel-Art Effects Engine:
-- Spring Day   (Mar-May, 06:00-19:59): wind-rippled grass meadow, wildflowers, interactive bees & butterflies
-- Spring Night (Mar-May, 20:00-05:59): moonlit lily-pad pond, asymmetric cattails & 7-layer glowing fireflies
-- Summer Day   (Jun-Aug, 06:00-19:59): pixel sand dune, hybrid palms, clouds & mouse-kickable beach ball
-- Summer Night (Jun-Aug, 06:00-05:59): 1px scout tent, 1px live particle campfire, pines & starry sky
-- Autumn Day   (Sep-Nov, 06:00-19:59): pixel pumpkins, interactive hedgehog (apple/pear/leaf) & autumn leaf carpet
-- Autumn Night (Sep-Nov, 20:00-05:59): moonlit pumpkins, interactive hedgehog, wet leaf carpet & pixel rain
-- Halloween    (Oct 18 - Nov 2): pure pixel-art medieval Hallowed candles & hanging bats
-- Zero CPU when idle: OnUpdate detaches automatically whenever inactive or hidden!
-- ============================================================================
function VF:GetSpringMode()
    if VF.db and VF.db.settings and VF.db.settings.showSeasonalEffects == false then
        return nil
    end
    local ov = VF:GetSeasonOverride()
    if ov == "off" then return nil end
    if ov == "springday" then return "springday" end
    if ov == "springnight" then return "springnight" end
    if ov == "summerday" then return "summerday" end
    if ov == "summernight" then return "summernight" end
    if ov == "autumnday" then return "autumnday" end
    if ov == "autumnnight" then return "autumnnight" end
    if ov == "halloween" then return "halloween" end

    local hr = (date and date("*t") and date("*t").hour) or 12
    local isDay = (hr >= 6 and hr < 20)

    if ov == "spring" then return isDay and "springday" or "springnight" end
    if ov == "summer" then return isDay and "summerday" or "summernight" end
    if ov == "autumn" then return isDay and "autumnday" or "autumnnight" end
    if ov and ov ~= "auto" then return nil end

    if not date then return nil end
    local t = date("*t")
    if not t then return nil end
    if t.month >= 3 and t.month <= 5 then
        return isDay and "springday" or "springnight"
    elseif t.month >= 6 and t.month <= 8 then
        return isDay and "summerday" or "summernight"
    elseif (t.month == 10 and t.day >= 18) or (t.month == 11 and t.day <= 2) then
        return "halloween"
    elseif t.month >= 9 and t.month <= 11 then
        return isDay and "autumnday" or "autumnnight"
    end
    return nil
end

local STAR_COLORS = {
    { 1.00, 1.00, 1.00 }, -- Crisp starlight white
    { 0.78, 0.90, 1.00 }, -- Cool ice-blue star
    { 1.00, 0.94, 0.76 }, -- Warm pale gold star
    { 0.86, 0.82, 1.00 }, -- Soft lavender star
}

local FIREFLY_COLORS = {
    { 0.85, 1.00, 0.35 }, -- Warm Elwynn lime-gold
    { 1.00, 0.90, 0.42 }, -- Golden firefly
    { 0.42, 0.96, 0.78 }, -- Teldrassil wisp mint
}

-- Shared crisp pixel-snapped WHITE8x8 helpers (keeps per-closure upvalues well below Lua 5.1's 60 limit)
local function MakePixelTex(parent, w, h, r, g, b, a, layer)
    local tx = parent:CreateTexture(nil, layer or "OVERLAY")
    tx:SetTexture("Interface\\Buttons\\WHITE8x8")
    if tx.SetSnapToPixelGrid then tx:SetSnapToPixelGrid(true) end
    if tx.SetTexelSnappingBias then tx:SetTexelSnappingBias(0) end
    tx:SetSize(w, h)
    tx:SetVertexColor(r, g, b, a or 1)
    return tx
end

local function BuildPixelSprite(parent, px, mask, palette, layer)
    local rows = #mask
    local cols = #mask[1]
    local sf = CreateFrame("Frame", nil, parent)
    sf:SetSize(cols * px, rows * px)
    local pixels = {}
    for r = 1, rows do
        local line = mask[r]
        for c = 1, cols do
            local ch = string.sub(line, c, c)
            local col = palette[ch]
            if col then
                local tx = MakePixelTex(sf, px, px, col[1], col[2], col[3], col[4] or 1.0, layer or "ARTWORK")
                tx:SetPoint("TOPLEFT", sf, "TOPLEFT", (c - 1) * px, -(r - 1) * px)
                pixels[#pixels + 1] = { tex = tx, ch = ch, base = col }
            end
        end
    end
    return sf, pixels
end

-- ============================================================================
-- Official Halloween Builder (Oct 18 - Nov 2):
-- Top: Medieval Dripping Candle Clusters (Golden Ratio 38.2% composition,
--      8-layer smooth radial gradient fade-out behind crisp pixel flames,
--      clickless mouse-snuff toggles Warm Medieval <-> Hallowed Green-Blue!)
-- Bottom: Detailed Upside-Down Hanging Pixel Bats (9x11 hanging, 15x8 flying,
--      blinking amber eyes, autonomous flights & clickless mouse scare!)
-- Uniform PX = 2 pure Lua WHITE8x8 pixel art, Zero TGA, < 20 upvalues!
-- ============================================================================
local function CreateHalloweenCandlesBats(host, targetFrame, padX, drainOnHide, SpawnTrail, getBottomAnchor)
    local PX = 2
    local BOT_H = 84
    local MAX_BATS = 5
    local S = {
        prevTopMX = nil,
        prevTopMY = nil,
        prevBotMX = nil,
        prevBotMY = nil,
        curAnchor = nil,
        lastAnchorTop = nil,
        lastAnchorBot = nil,
        lastAnchorW = nil,
        lastBotLeft = nil,
        lastBotY = nil,
        draining = false,
        drainAge = 0,
        topAlpha = 1.0,
        showFade = 1.0,
    }

    local topGroup = CreateFrame("Frame", nil, host)
    topGroup:SetAllPoints(host)
    topGroup:Hide()

    local botHost = CreateFrame("Frame", nil, drainOnHide and UIParent or targetFrame)
    botHost:SetFrameStrata(targetFrame:GetFrameStrata() or "MEDIUM")
    botHost:SetFrameLevel((targetFrame:GetFrameLevel() or 10) + 12)
    botHost:SetPoint("TOPLEFT", targetFrame, "BOTTOMLEFT", -(padX + 28), 2)
    botHost:SetPoint("TOPRIGHT", targetFrame, "BOTTOMRIGHT", padX + 28, 2)
    botHost:SetHeight(BOT_H)
    botHost:EnableMouse(false)
    botHost:Hide()

    -- Candle clusters: left, right, and Golden-Ratio (38.2% from left) inner pair on wide cards
    local CANDLE_CLUSTERS = {
        {
            side = "left",
            offX = 34,
            wideOnly = false,
            trayW = 32,
            candles = {
                { dx = -10, h = 18, w = 6, drip = 4 },
                { dx = 0,   h = 28, w = 6, drip = 6 },
                { dx = 10,  h = 14, w = 6, drip = 3 },
            },
        },
        {
            side = "right",
            offX = -34,
            wideOnly = false,
            trayW = 32,
            candles = {
                { dx = -10, h = 16, w = 6, drip = 3 },
                { dx = 0,   h = 26, w = 6, drip = 5 },
                { dx = 10,  h = 12, w = 6, drip = 2 },
            },
        },
        {
            side = "golden",
            offX = 0,
            wideOnly = true,
            trayW = 24,
            candles = {
                { dx = -5, h = 20, w = 6, drip = 5 },
                { dx = 5,  h = 12, w = 6, drip = 3 },
            },
        },
    }

    -- 8 concentric ultra-faint radial rings create a smooth gradient fade-out strictly BEHIND the flame!
    local HALO_LAYERS = {
        { sz = 36, a = 0.011 },
        { sz = 30, a = 0.014 },
        { sz = 25, a = 0.018 },
        { sz = 20, a = 0.023 },
        { sz = 16, a = 0.030 },
        { sz = 12, a = 0.038 },
        { sz = 9,  a = 0.046 },
        { sz = 6,  a = 0.052 },
    }

    local clusters, allCandles = {}, {}
    for clIdx, cSpec in ipairs(CANDLE_CLUSTERS) do
        local cf = CreateFrame("Frame", nil, topGroup)
        cf:SetSize(cSpec.trayW + 8, 54)
        cf:SetFrameLevel((topGroup:GetFrameLevel() or 14) + 2)

        local trayBase = MakePixelTex(cf, cSpec.trayW, 2, 0.14, 0.15, 0.19, 0.98, "ARTWORK")
        trayBase:SetPoint("BOTTOM", cf, "BOTTOM", 0, 1)
        local trayRim = MakePixelTex(cf, cSpec.trayW - 4, 2, 0.28, 0.30, 0.36, 0.98, "ARTWORK")
        trayRim:SetPoint("BOTTOM", cf, "BOTTOM", 0, 3)
        local puddle1 = MakePixelTex(cf, 4, 2, 0.78, 0.71, 0.56, 0.95, "OVERLAY")
        puddle1:SetPoint("BOTTOM", cf, "BOTTOM", -math.floor(cSpec.trayW * 0.28), 3)
        local puddle2 = MakePixelTex(cf, 4, 2, 0.72, 0.64, 0.49, 0.95, "OVERLAY")
        puddle2:SetPoint("BOTTOM", cf, "BOTTOM", math.floor(cSpec.trayW * 0.26), 3)

        local clObj = { spec = cSpec, frame = cf, candles = {} }
        for k, cd in ipairs(cSpec.candles) do
            local cw, ch, baseY = cd.w, cd.h, 4
            local bodyL = MakePixelTex(cf, 2, ch, 0.56, 0.49, 0.37, 1.0, "ARTWORK")
            bodyL:SetPoint("BOTTOM", cf, "BOTTOM", cd.dx - 2, baseY)
            local bodyM = MakePixelTex(cf, 2, ch, 0.84, 0.77, 0.62, 1.0, "ARTWORK")
            bodyM:SetPoint("BOTTOM", cf, "BOTTOM", cd.dx, baseY)
            local bodyR = MakePixelTex(cf, 2, ch, 0.74, 0.66, 0.51, 1.0, "ARTWORK")
            bodyR:SetPoint("BOTTOM", cf, "BOTTOM", cd.dx + 2, baseY)
            local lip = MakePixelTex(cf, cw, 2, 0.95, 0.90, 0.77, 1.0, "OVERLAY")
            lip:SetPoint("BOTTOM", cf, "BOTTOM", cd.dx, baseY + ch - 2)
            local dripSide = ((k + clIdx) % 2 == 0) and -2 or 2
            local drip = MakePixelTex(cf, 2, cd.drip * 2, 0.92, 0.86, 0.72, 0.96, "OVERLAY")
            drip:SetPoint("TOP", cf, "BOTTOM", cd.dx + dripSide, baseY + ch - 2)
            local wick = MakePixelTex(cf, 2, 2, 0.14, 0.12, 0.12, 1.0, "OVERLAY")
            wick:SetPoint("BOTTOM", cf, "BOTTOM", cd.dx, baseY + ch)

            -- Multi-layer soft radial gradient glow strictly on BACKGROUND (never washes out the flame!)
            local haloRings = {}
            for rIdx, hl in ipairs(HALO_LAYERS) do
                local ring = cf:CreateTexture(nil, "BACKGROUND", nil, -6)
                ring:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
                ring:SetBlendMode("ADD")
                ring:SetSize(hl.sz, hl.sz)
                ring:SetPoint("CENTER", cf, "BOTTOM", cd.dx, baseY + ch + 5)
                haloRings[rIdx] = { tex = ring, sz = hl.sz, a = hl.a }
            end

            -- Crisp dancing pixel flame strictly on OVERLAY sublevel +4 so it pops cleanly above glow!
            local fBase = MakePixelTex(cf, 4, 2, 1.0, 0.48, 0.10, 0.98, "OVERLAY")
            fBase:SetDrawLayer("OVERLAY", 4)
            local fMid = MakePixelTex(cf, 4, 4, 1.0, 0.82, 0.20, 1.00, "OVERLAY")
            fMid:SetDrawLayer("OVERLAY", 5)
            local fCore = MakePixelTex(cf, 2, 2, 1.0, 0.99, 0.88, 1.00, "OVERLAY")
            fCore:SetDrawLayer("OVERLAY", 6)
            local fTip = MakePixelTex(cf, 2, 2, 1.0, 0.56, 0.12, 0.94, "OVERLAY")
            fTip:SetDrawLayer("OVERLAY", 5)

            local candleObj = {
                dx = cd.dx,
                topY = baseY + ch,
                wick = wick,
                haloRings = haloRings,
                fBase = fBase,
                fMid = fMid,
                fCore = fCore,
                fTip = fTip,
                state = "warm",
                wasHallowed = false,
                reigniteTimer = 0,
                smokeTimer = 0,
                smokeAcc = 0,
                emberTimer = 0,
                igniteFlash = 0,
                snuffCd = 0,
                phase = (clIdx * 2.1 + k * 1.47),
                freq = 5.4 + (k % 3) * 1.3 + clIdx * 0.4,
            }
            clObj.candles[#clObj.candles + 1] = candleObj
            allCandles[#allCandles + 1] = candleObj
        end
        clusters[clIdx] = clObj
    end

    -- Bigger, richly detailed pixel-art bats (PX = 2, 9x11 hanging = 18x22px, 15x8 flying = 30x16px)
    local BAT_PAL = {
        d = { 0.07, 0.06, 0.11 }, -- midnight outline
        b = { 0.18, 0.15, 0.25 }, -- deep smoky plum-black fur/body
        f = { 0.30, 0.26, 0.42 }, -- soft dark-lavender chest/ear fur highlight
        w = { 0.36, 0.30, 0.50 }, -- leathery violet-slate wing membrane
        v = { 0.48, 0.42, 0.64 }, -- wing-bone rib highlight
        e = { 1.00, 0.70, 0.18 }, -- glowing amber-gold eyes
        c = { 0.68, 0.65, 0.74 }, -- pale gripping claws
    }
    -- Hanging Upside-Down Bat (9x11 = 18x22px: claws, ribbed cloak wings, blinking eyes, pointy ears!)
    local BAT_HANG_MASK = {
        "  dc cd  ",
        "  dbbbd  ",
        " dbwfwbd ",
        "dbvwwwvbd",
        "dbvwbvwbd",
        "dbvwwwvbd",
        " dbwfwbd ",
        " ddbbbdd ",
        " dfebefd ",
        " dfd dfd ",
        "  d   d  ",
    }
    -- Flying Bat - Wings UP (15x8 = 30x16px: scalloped wings, wing ribs, pointy ears, TWO eyes!)
    local BAT_FLY_UP_MASK = {
        "dd           dd",
        "dvd         dvd",
        "dwwd  d d  dwwd",
        "dvwwddfbfddwwvd",
        " dwwwdebedwwwd ",
        "  dwwddbddwwd  ",
        "   dd dfd dd   ",
        "      ddd      ",
    }
    -- Flying Bat - Wings DOWN (15x8 = 30x16px: downstroke wings, scalloped edge, TWO eyes!)
    local BAT_FLY_DN_MASK = {
        "     d   d     ",
        "    ddfbfdd    ",
        "   dddebeddd   ",
        "  dwwwbbbwwwd  ",
        " dvwwddbddwwvd ",
        "dwwd d d d dwwd",
        "dvd         dvd",
        "dd           dd",
    }

    local bats = {}
    for bIdx = 1, MAX_BATS do
        local bf = CreateFrame("Frame", nil, botHost)
        bf:SetSize(30, 22)
        bf:SetFrameLevel((botHost:GetFrameLevel() or 14) + 2)
        local hangF, hangPix = BuildPixelSprite(bf, PX, BAT_HANG_MASK, BAT_PAL, "OVERLAY")
        hangF:SetPoint("TOP", bf, "TOP", 0, 0)
        local flyUpF = BuildPixelSprite(bf, PX, BAT_FLY_UP_MASK, BAT_PAL, "OVERLAY")
        flyUpF:SetPoint("CENTER", bf, "CENTER", 0, 0); flyUpF:Hide()
        local flyDnF = BuildPixelSprite(bf, PX, BAT_FLY_DN_MASK, BAT_PAL, "OVERLAY")
        flyDnF:SetPoint("CENTER", bf, "CENTER", 0, 0); flyDnF:Hide()

        local eyePix = {}
        for _, hp in ipairs(hangPix) do
            if hp.ch == "e" then eyePix[#eyePix + 1] = hp end
        end
        bats[bIdx] = {
            frame = bf,
            hangF = hangF,
            flyUpF = flyUpF,
            flyDnF = flyDnF,
            eyePix = eyePix,
            state = "hanging",
            homeX = nil,
            x = 80,
            y = BOT_H - 1,
            vx = 0,
            vy = 0,
            phase = bIdx * 1.9,
            flapTimer = 0,
            flapUp = true,
            stateTimer = 4.0 + bIdx * 2.3,
            blinkTimer = 2.0 + bIdx * 1.1,
            blinkDur = 0,
            drainFade = 1.0,
            fadeIn = 1.0,
            retiring = false,
        }
    end

    local MIN_BAT_GAP = 28 -- Hanging bat is 18px wide -> guaranteed >= 10px breathing room!
    local function PickRandomPerchX(selfIdx, batMinX, batSpan, activeBats)
        local bestX = batMinX + math.random() * batSpan
        local bestMinDist = -1
        for _ = 1, 28 do
            local cand = batMinX + math.random() * batSpan
            local minDist = 9999
            for j = 1, activeBats do
                if j ~= selfIdx then
                    local ob = bats[j]
                    if ob.homeX and (ob.state == "hanging" or ob.state == "returning") then
                        local d = math.abs(cand - ob.homeX)
                        if d < minDist then minDist = d end
                    end
                end
            end
            if minDist >= MIN_BAT_GAP then
                return cand
            end
            if minDist > bestMinDist then
                bestMinDist = minDist
                bestX = cand
            end
        end
        return bestX
    end

    local function SyncBottomAnchor(fw, triggerFlutter)
        local anchor = (getBottomAnchor and getBottomAnchor()) or targetFrame
        if not anchor or not anchor:IsShown() then anchor = targetFrame end
        local curTop = targetFrame.GetTop and targetFrame:GetTop() or nil
        local curBot = anchor.GetBottom and anchor:GetBottom() or nil
        local curW = (anchor.GetWidth and anchor:GetWidth()) or fw or 270
        local wasDragged = (curTop and S.lastAnchorTop and math.abs(curTop - S.lastAnchorTop) > 2)
        local changed = (anchor ~= S.curAnchor)
            or (curBot and S.lastAnchorBot and math.abs(curBot - S.lastAnchorBot) > 3)
            or (curW and S.lastAnchorW and math.abs(curW - S.lastAnchorW) > 8)

        if not changed then
            if curTop then S.lastAnchorTop = curTop end
            if curBot then S.lastAnchorBot = curBot end
            if curW then S.lastAnchorW = curW end
            local bl = botHost.GetLeft and botHost:GetLeft()
            local bb = botHost.GetBottom and botHost:GetBottom()
            if bl and bb then S.lastBotLeft, S.lastBotY = bl, bb end
            return
        end

        -- Use cached PREVIOUS frame's screen coords (before WoW layout engine shifted botHost on SetSize!)
        local oldLeft = S.lastBotLeft or (botHost.GetLeft and botHost:GetLeft() or nil)
        local oldBot  = S.lastBotY or (botHost.GetBottom and botHost:GetBottom() or nil)

        botHost:ClearAllPoints()
        botHost:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", -(padX + 28), 2)
        botHost:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", padX + 28, 2)
        botHost:SetHeight(BOT_H)

        local newLeft   = botHost.GetLeft and botHost:GetLeft() or nil
        local newBot    = botHost.GetBottom and botHost:GetBottom() or nil

        S.curAnchor     = anchor
        S.lastAnchorTop = curTop
        S.lastAnchorBot = curBot
        S.lastAnchorW   = curW
        if newLeft and newBot then S.lastBotLeft, S.lastBotY = newLeft, newBot end

        if triggerFlutter and (not wasDragged) and oldLeft and oldBot and newLeft and newBot then
            local activeBats = (curW >= 330) and MAX_BATS or 3
            for bIdx = 1, activeBats do
                local b = bats[bIdx]
                if b.state == "hanging" or b.state == "returning" or b.state == "circling" or b.state == "relocating" then
                    -- Keep bat at its exact PREVIOUS bottom edge in screen space, then fly to the NEW bottom!
                    local sx = oldLeft + b.x
                    local sy = oldBot + ((b.state == "hanging") and (b.y - 11) or b.y)
                    b.x = sx - newLeft
                    b.y = math.max(-420, math.min(BOT_H + 420, sy - newBot))
                    local dir = ((bIdx % 2 == 0) and 1 or -1)
                    b.state = "relocating"
                    b.vx = dir * (30 + math.random() * 28)
                    b.vy = -(10 + math.random() * 14)
                    b.stateTimer = 0.24 + math.random() * 0.24
                    b.flapTimer = 0
                    -- Immediately place frame at old screen coords so there is ZERO 1-frame snap!
                    b.hangF:Hide(); b.flyUpF:Show(); b.flyDnF:Hide()
                    b.frame:ClearAllPoints()
                    b.frame:SetPoint("CENTER", botHost, "BOTTOMLEFT", b.x, b.y)
                end
            end
        end
    end

    local api = {}
    function api:Hide()
        S.draining = false
        S.topAlpha = 1.0
        topGroup:SetAlpha(1.0)
        topGroup:Hide()
        botHost:Hide()
    end

    function api:Show()
        S.draining = false
        S.drainAge = 0
        S.topAlpha = 1.0
        S.showFade = 0.0
        topGroup:SetAlpha(0.0)
        topGroup:Show()
        botHost:Show()
        S.curAnchor = nil
        S.lastAnchorTop = nil
        S.lastAnchorBot = nil
        S.lastAnchorW = nil
        S.lastBotLeft = nil
        S.lastBotY = nil
        S.prevTopMX, S.prevTopMY = nil, nil
        S.prevBotMX, S.prevBotMY = nil, nil
        local fw = math.max(120, targetFrame:GetWidth() or 270)
        SyncBottomAnchor(fw, false)
        for _, cd in ipairs(allCandles) do
            cd.state = "warm"; cd.wasHallowed = false
            cd.reigniteTimer = 0; cd.smokeTimer = 0
            cd.emberTimer = 0; cd.igniteFlash = 0; cd.snuffCd = 0
        end
        local anchorW = (S.curAnchor and S.curAnchor.GetWidth and S.curAnchor:GetWidth()) or fw
        local initMinX = padX + 28 + 20
        local initSpan = math.max(40, anchorW - 40)
        local initActive = (anchorW >= 330) and MAX_BATS or 3
        for _, b in ipairs(bats) do b.homeX = nil end
        for bIdx, b in ipairs(bats) do
            b.homeX = PickRandomPerchX(bIdx, initMinX, initSpan, initActive)
            b.x = b.homeX
            b.y = BOT_H - 1
            b.stateTimer = 3.5 + bIdx * 2.4
            b.blinkTimer = 1.5 + bIdx * 1.2
            b.blinkDur = 0
            b.drainFade = 1.0
            b.fadeIn = 1.0
            if bIdx <= initActive then
                b.state = "hanging"
                b.retiring = false
                b.frame:SetAlpha(0.0)
                b.frame:Show()
            else
                b.state = "away"
                b.retiring = true
                b.frame:SetAlpha(0.0)
                b.frame:Hide()
            end
        end
    end

    function api:ResumeFromDrain()
        local oldLeft = botHost.GetLeft and botHost:GetLeft()
        local oldBot  = botHost.GetBottom and botHost:GetBottom()
        S.draining    = false
        S.drainAge    = 0
        S.showFade    = math.max(0.05, S.topAlpha or 0)
        S.topAlpha    = 1.0
        topGroup:SetAlpha(S.showFade)
        topGroup:Show()
        botHost:Show()

        S.curAnchor = nil
        S.lastAnchorTop = nil
        S.lastAnchorBot = nil
        S.lastAnchorW = nil
        local fw = math.max(120, targetFrame:GetWidth() or 270)
        SyncBottomAnchor(fw, false)

        local newLeft    = botHost.GetLeft and botHost:GetLeft()
        local newBot     = botHost.GetBottom and botHost:GetBottom()
        local anchorW    = (S.curAnchor and S.curAnchor.GetWidth and S.curAnchor:GetWidth()) or fw
        local botHostW   = anchorW + (padX + 28) * 2
        local batMinX    = padX + 28 + 20
        local batSpan    = math.max(40, anchorW - 40)
        local activeBats = (anchorW >= 330) and MAX_BATS or 3

        for _, b in ipairs(bats) do b.homeX = nil end
        for bIdx, b in ipairs(bats) do
            if bIdx <= activeBats then
                b.retiring = false
                b.homeX = PickRandomPerchX(bIdx, batMinX, batSpan, activeBats)
                if b.frame:IsShown() and b.state ~= "away" and oldLeft and oldBot and newLeft and newBot then
                    -- Wheel right around from its exact mid-air spot and swoop back onto the bar!
                    b.x = (oldLeft + b.x) - newLeft
                    b.y = math.max(-240, math.min(BOT_H + 240, (oldBot + b.y) - newBot))
                    b.fadeIn = math.max(0.08, b.frame:GetAlpha() or 0.35)
                    b.state = "returning"
                    b.frame:ClearAllPoints()
                    b.frame:SetPoint("CENTER", botHost, "BOTTOMLEFT", b.x, b.y)
                else
                    -- Already faded away -> glide smoothly back in from the dark edge!
                    local fromLeft = (bIdx % 2 == 1)
                    b.x = fromLeft and 6 or (botHostW - 6)
                    b.y = 14 + math.random() * 28
                    b.fadeIn = 0.0
                    b.state = "returning"
                    b.frame:SetAlpha(0.0)
                    b.frame:ClearAllPoints()
                    b.frame:SetPoint("CENTER", botHost, "BOTTOMLEFT", b.x, b.y)
                    b.frame:Show()
                end
            else
                b.retiring = true
                if b.state ~= "flying_away" then
                    b.state = "away"
                    b.frame:Hide()
                end
            end
        end
    end

    function api:FlutterBats()
        if S.draining then return end
        local fw = math.max(120, targetFrame:GetWidth() or 270)
        SyncBottomAnchor(fw, true)
        for bIdx, b in ipairs(bats) do
            if b.frame:IsShown() and b.state == "hanging" then
                b.y = b.y - 11
                local dir = (bIdx % 2 == 0) and 1 or -1
                b.state = "relocating"
                b.vx = dir * (28 + math.random() * 26)
                b.vy = -(12 + math.random() * 14)
                b.stateTimer = 0.28 + math.random() * 0.26
                b.flapTimer = 0
            end
        end
    end

    function api:Drain()
        if S.draining then return end
        S.draining = true
        S.drainAge = 0
        -- Pin botHost to UIParent at its current screen spot so bats finish flying away after the toast hides!
        local l = botHost.GetLeft and botHost:GetLeft()
        local bt = botHost.GetBottom and botHost:GetBottom()
        local w = botHost.GetWidth and botHost:GetWidth()
        if l and bt and w and w > 0 then
            botHost:ClearAllPoints()
            botHost:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", l, bt)
            botHost:SetSize(w, BOT_H)
        end
        -- Every visible bat takes off and flies away into fade-out!
        local halfW = (w or 300) * 0.5
        for bIdx, b in ipairs(bats) do
            if b.frame:IsShown() and b.state ~= "away" then
                if b.state == "hanging" then
                    b.y = b.y - 11
                end
                local dir = (b.x >= halfW) and 1 or -1
                if math.abs(b.x - halfW) < 18 then dir = (bIdx % 2 == 0) and 1 or -1 end
                b.state = "flying_away"
                b.vx = dir * (48 + math.random() * 36)
                b.vy = -(16 + math.random() * 20)
                b.stateTimer = 0
                b.drainFade = 1.0
            end
        end
    end

    function api:UpdateDrain(dt)
        S.drainAge = S.drainAge + dt
        -- Smoothly fade out top candles in sync with the toast bar's 0.35s fade-out
        if S.topAlpha > 0 then
            S.topAlpha = math.max(0, S.topAlpha - dt / 0.35)
            topGroup:SetAlpha(S.topAlpha)
            if S.topAlpha <= 0 then topGroup:Hide() end
        end
        local botHostW = math.max(120, botHost:GetWidth() or 300)
        local anyAlive = (S.topAlpha > 0)
        for _, b in ipairs(bats) do
            if b.frame:IsShown() and b.state ~= "away" then
                b.hangF:Hide()
                b.flapTimer = b.flapTimer + dt
                if b.flapTimer >= 0.08 then
                    b.flapTimer = 0; b.flapUp = not b.flapUp
                end
                if b.flapUp then
                    b.flyUpF:Show(); b.flyDnF:Hide()
                else
                    b.flyUpF:Hide(); b.flyDnF:Show()
                end
                b.phase = b.phase + dt * 2.6
                b.stateTimer = b.stateTimer + dt
                b.vy = b.vy + 26 * dt
                b.x = b.x + b.vx * dt
                b.y = b.y + (b.vy + math.sin(b.phase * 4.5) * 16) * dt
                b.drainFade = math.max(0, 1.0 - (b.stateTimer / 1.45))
                local edgeDist = math.min(b.x + 16, botHostW - b.x + 16, b.y + 16)
                local alpha = b.drainFade * math.max(0, math.min(1, edgeDist / 24))
                if alpha <= 0.02 or b.stateTimer >= 1.55 then
                    b.state = "away"
                    b.frame:Hide()
                else
                    b.frame:SetAlpha(alpha)
                    b.frame:ClearAllPoints()
                    b.frame:SetPoint("CENTER", botHost, "BOTTOMLEFT", b.x, b.y)
                    anyAlive = true
                end
            end
        end
        return anyAlive and (S.drainAge < 2.2)
    end

    function api:Update(dt, fw, gustPower)
        -- Smooth fade-in on Show() in sync with card / toast entrance
        if S.showFade < 1.0 then
            S.showFade = math.min(1.0, S.showFade + dt / 0.28)
            topGroup:SetAlpha(S.showFade)
        end
        -- 1. Top Candles + Clickless Snuff Toggle (Warm Medieval <-> Hallowed Green-Blue!)
        local tmx, tmy, tmvx, tmvy = nil, nil, 0, 0
        if GetCursorPosition and topGroup.GetLeft and topGroup.GetBottom then
            local sc = topGroup:GetEffectiveScale() or 1
            local cx, cy = GetCursorPosition()
            tmx = (cx / sc) - (topGroup:GetLeft() or 0)
            tmy = (cy / sc) - (topGroup:GetBottom() or 0)
            tmvx = S.prevTopMX and ((tmx - S.prevTopMX) / math.max(0.008, dt)) or 0
            tmvy = S.prevTopMY and ((tmy - S.prevTopMY) / math.max(0.008, dt)) or 0
            S.prevTopMX, S.prevTopMY = tmx, tmy
        end
        local cursorSpeed = math.sqrt(tmvx * tmvx + tmvy * tmvy)

        for _, cl in ipairs(clusters) do
            local sp = cl.spec
            if sp.wideOnly and fw < 330 then
                cl.frame:Hide()
            else
                cl.frame:Show()
                local ax
                if sp.side == "left" then
                    ax = padX + sp.offX
                elseif sp.side == "right" then
                    ax = padX + fw + sp.offX
                else
                    -- Photographic Golden Ratio (38.2% from left edge!)
                    ax = padX + math.floor(fw * 0.382) + sp.offX
                end
                cl.frame:ClearAllPoints()
                cl.frame:SetPoint("BOTTOM", topGroup, "BOTTOMLEFT", ax, 0)

                for _, cd in ipairs(cl.candles) do
                    if cd.snuffCd > 0 then cd.snuffCd = cd.snuffCd - dt end
                    local fx, fy = ax + cd.dx, cd.topY + 5

                    if cd.state ~= "snuffed" and cd.snuffCd <= 0 and tmx and tmy then
                        local dx, dy = tmx - fx, tmy - fy
                        if (dx * dx + dy * dy) < 144 and cursorSpeed > 14 then
                            cd.wasHallowed = (cd.state == "hallowed")
                            cd.state = "snuffed"
                            cd.reigniteTimer = 3.2 + math.random() * 1.8
                            cd.smokeTimer = 2.0; cd.smokeAcc = 0
                            cd.emberTimer = 0.65; cd.snuffCd = 0.45
                            local pushVx = math.max(-22, math.min(22, tmvx * 0.08))
                            for s = 1, 3 do
                                local sr, sg, sb = 0.66, 0.70, 0.78
                                if cd.wasHallowed then sr, sg, sb = 0.36, 0.86, 0.78 end
                                SpawnTrail(fx + (s - 2) * 2, fy + 1, sr, sg, sb, 0.68, 0.95 + s * 0.15, 16 + s * 3,
                                    pushVx)
                            end
                        end
                    end

                    if cd.state == "snuffed" then
                        cd.fBase:Hide(); cd.fMid:Hide(); cd.fCore:Hide(); cd.fTip:Hide()
                        for _, hr in ipairs(cd.haloRings) do hr.tex:Hide() end
                        if cd.emberTimer > 0 then
                            cd.emberTimer = cd.emberTimer - dt
                            local ea = math.max(0, cd.emberTimer / 0.65)
                            if cd.wasHallowed then
                                cd.wick:SetVertexColor(0.20 + 0.10 * ea, 0.20 + 0.72 * ea, 0.20 + 0.64 * ea, 1.0)
                            else
                                cd.wick:SetVertexColor(0.18 + 0.82 * ea, 0.14 + 0.34 * ea, 0.12, 1.0)
                            end
                        else
                            cd.wick:SetVertexColor(0.14, 0.12, 0.12, 1.0)
                        end
                        if cd.smokeTimer > 0 then
                            cd.smokeTimer = cd.smokeTimer - dt
                            cd.smokeAcc = cd.smokeAcc + dt
                            if cd.smokeAcc >= 0.14 then
                                cd.smokeAcc = 0
                                local sr, sg, sb = 0.62, 0.66, 0.74
                                if cd.wasHallowed then sr, sg, sb = 0.34, 0.84, 0.76 end
                                SpawnTrail(fx, fy - 1, sr, sg, sb, 0.50 * math.min(1, cd.smokeTimer), 1.15, 14, 0)
                            end
                        end
                        -- Reignite after delay: Warm -> Hallowed, Hallowed -> Normal Warm!
                        cd.reigniteTimer = cd.reigniteTimer - dt
                        if cd.reigniteTimer <= 0 then
                            local nextHallowed = not cd.wasHallowed
                            cd.state = nextHallowed and "hallowed" or "warm"
                            cd.igniteFlash = 0.55; cd.snuffCd = 0.55
                            local sr, sg, sb = 1.00, 0.76, 0.22
                            if nextHallowed then sr, sg, sb = 0.26, 1.00, 0.84 end
                            for _ = 1, 5 do
                                SpawnTrail(fx + (-4 + math.random() * 8), fy + math.random() * 4, sr, sg, sb, 0.90,
                                    0.65 + math.random() * 0.35, 20 + math.random() * 14, -8 + math.random() * 16)
                            end
                        end
                    else
                        cd.phase = cd.phase + dt * cd.freq
                        if cd.igniteFlash > 0 then cd.igniteFlash = math.max(0, cd.igniteFlash - dt) end
                        local sway = math.sin(cd.phase) * 1.1 + math.sin(cd.phase * 2.3) * 0.6 + gustPower * 2.4
                        local stretch = (math.sin(cd.phase * 1.7) > 0.25) and 2 or 0
                        local flick = 0.86 + 0.10 * math.sin(cd.phase * 1.9) + 0.04 * math.cos(cd.phase * 3.7)
                        local tipX, midX = math.floor(sway + 0.5), math.floor(sway * 0.45 + 0.5)

                        cd.wick:SetVertexColor(0.16, 0.13, 0.12, 1.0)
                        cd.fBase:ClearAllPoints(); cd.fBase:SetPoint("BOTTOM", cl.frame, "BOTTOM", cd.dx, cd.topY + 1)
                        cd.fMid:ClearAllPoints(); cd.fMid:SetPoint("BOTTOM", cl.frame, "BOTTOM", cd.dx + midX,
                            cd.topY + 2)
                        cd.fCore:ClearAllPoints(); cd.fCore:SetPoint("BOTTOM", cl.frame, "BOTTOM", cd.dx + midX,
                            cd.topY + 3)
                        cd.fTip:ClearAllPoints(); cd.fTip:SetPoint("BOTTOM", cl.frame, "BOTTOM", cd.dx + tipX,
                            cd.topY + 6 + stretch)
                        cd.fBase:Show(); cd.fMid:Show(); cd.fCore:Show(); cd.fTip:Show()

                        local boost = cd.igniteFlash / 0.55
                        local isHal = (cd.state == "hallowed")
                        local gr, gg, gb, gScale
                        if isHal then
                            cd.fBase:SetVertexColor(0.08, 0.78 * flick, 0.64 * flick, 0.98)
                            cd.fMid:SetVertexColor(0.28, 1.00 * flick, 0.86 * flick, 1.00)
                            cd.fCore:SetVertexColor(0.88, 1.00, 0.98, 1.00)
                            cd.fTip:SetVertexColor(0.16, 0.92 * flick, 0.80 * flick, 0.94)
                            gr, gg, gb = 0.14, 0.90, 0.76
                            gScale = (0.95 + boost * 0.75) * flick
                            if math.random() < (dt * 0.85) then
                                SpawnTrail(fx + tipX, fy + 4, 0.28, 0.98, 0.84, 0.65, 0.75, 16, 0)
                            end
                        else
                            cd.fBase:SetVertexColor(1.00 * flick, 0.44 * flick, 0.08, 0.98)
                            cd.fMid:SetVertexColor(1.00 * flick, 0.82 * flick, 0.20, 1.00)
                            cd.fCore:SetVertexColor(1.00, 0.99, 0.88, 1.00)
                            cd.fTip:SetVertexColor(1.00 * flick, 0.56 * flick, 0.12, 0.94)
                            gr, gg, gb = 1.00, 0.56, 0.14
                            gScale = (0.85 + boost * 0.65) * flick
                        end
                        -- Soft 8-layer radial gradient fade-out strictly behind the flame
                        local szBoost = 1 + boost * 0.28
                        for _, hr in ipairs(cd.haloRings) do
                            hr.tex:ClearAllPoints()
                            hr.tex:SetPoint("CENTER", cl.frame, "BOTTOM", cd.dx + midX, cd.topY + 5)
                            hr.tex:SetSize(hr.sz * szBoost, hr.sz * szBoost)
                            hr.tex:SetVertexColor(gr, gg, gb, hr.a * gScale)
                            hr.tex:Show()
                        end
                    end
                end
            end
        end

        -- 2. Bottom Detailed Upside-Down Hanging Pixel Bats + Clickless Mouse Scare!
        SyncBottomAnchor(fw, true)
        local anchorW = (S.curAnchor and S.curAnchor.GetWidth and S.curAnchor:GetWidth()) or fw
        local bmx, bmy, bmvx = nil, nil, 0
        if GetCursorPosition and botHost.GetLeft and botHost.GetBottom then
            local sc = botHost:GetEffectiveScale() or 1
            local cx, cy = GetCursorPosition()
            bmx = (cx / sc) - (botHost:GetLeft() or 0)
            bmy = (cy / sc) - (botHost:GetBottom() or 0)
            bmvx = S.prevBotMX and ((bmx - S.prevBotMX) / math.max(0.008, dt)) or 0
            S.prevBotMX, S.prevBotMY = bmx, bmy
        end

        local botHostW = anchorW + (padX + 28) * 2
        local batMinX = padX + 28 + 20
        local batSpan = math.max(40, anchorW - 40)
        local activeBats = (anchorW >= 330) and MAX_BATS or 3

        for bIdx = 1, MAX_BATS do
            local b = bats[bIdx]
            if bIdx > activeBats then
                -- Extra bats on wide->narrow shrink fly away into smooth fade-out instead of vanishing!
                if b.state ~= "away" and b.state ~= "flying_away" then
                    if b.frame:IsShown() then
                        if b.state == "hanging" then b.y = b.y - 11 end
                        local dir = (bIdx % 2 == 0) and 1 or -1
                        b.state = "flying_away"
                        b.retiring = true
                        b.vx = dir * (46 + math.random() * 28)
                        b.vy = -(16 + math.random() * 14)
                        b.stateTimer = 0
                    else
                        b.state = "away"
                        b.retiring = true
                        b.frame:Hide()
                    end
                elseif b.state == "flying_away" then
                    b.retiring = true
                end
            elseif b.retiring then
                -- Narrow->wide expansion: extra bats glide in smoothly from the dark edges with fade-in!
                b.retiring = false
                local fromLeft = (bIdx % 2 == 1)
                b.x = fromLeft and 8 or (botHostW - 8)
                b.y = 14 + math.random() * 28
                b.vx = fromLeft and 42 or -42; b.vy = 14
                b.fadeIn = 0.0
                b.homeX = PickRandomPerchX(bIdx, batMinX, batSpan, activeBats)
                b.state = "returning"
                b.frame:SetAlpha(0.0)
                b.frame:Show()
            end

            if bIdx <= activeBats or b.state == "flying_away" then
                if bIdx <= activeBats and ((not b.homeX) or (b.state == "hanging" and (b.homeX < batMinX - 2 or b.homeX > batMinX + batSpan + 2))) then
                    b.homeX = PickRandomPerchX(bIdx, batMinX, batSpan, activeBats)
                end
                b.phase = b.phase + dt * 2.2

                if b.state == "hanging" then
                    b.frame:Show(); b.hangF:Show(); b.flyUpF:Hide(); b.flyDnF:Hide()
                    b.x = b.homeX + math.sin(b.phase * 0.65) * 0.9
                    b.y = BOT_H - 1
                    b.fadeIn = math.min(1.0, (b.fadeIn or 1.0) + dt / 0.45)
                    b.frame:SetAlpha(b.fadeIn * S.showFade)
                    b.frame:ClearAllPoints()
                    b.frame:SetPoint("TOP", botHost, "BOTTOMLEFT", b.x, b.y)

                    if b.blinkDur > 0 then
                        b.blinkDur = b.blinkDur - dt
                        for _, ep in ipairs(b.eyePix) do ep.tex:SetVertexColor(0.18, 0.15, 0.25, 1.0) end
                    else
                        for _, ep in ipairs(b.eyePix) do ep.tex:SetVertexColor(ep.base[1], ep.base[2], ep.base[3], 1.0) end
                        b.blinkTimer = b.blinkTimer - dt
                        if b.blinkTimer <= 0 then
                            b.blinkDur = 0.16; b.blinkTimer = 3.2 + math.random() * 4.5
                        end
                    end

                    local scared = false
                    if bmx and bmy then
                        local dx, dy = bmx - b.x, bmy - (b.y - 11)
                        if (dx * dx + dy * dy) < 676 then
                            scared = true
                            local fleeDir = (math.abs(bmvx) > 20) and ((bmvx >= 0) and 1 or -1) or ((dx > 0) and -1 or 1)
                            b.state = "flying_away"
                            b.y = b.y - 11
                            b.vx = fleeDir * (58 + math.random() * 34)
                            b.vy = -(22 + math.random() * 18)
                            b.stateTimer = 0; b.flapTimer = 0
                        end
                    end

                    if not scared then
                        b.stateTimer = b.stateTimer - dt
                        if b.stateTimer <= 0 then
                            local dir = (math.random() < 0.5) and -1 or 1
                            b.y = b.y - 11
                            if math.random() < 0.45 then
                                b.state = "flying_away"
                                b.vx = dir * (40 + math.random() * 28)
                                b.vy = -(16 + math.random() * 14)
                                b.stateTimer = 0
                            else
                                b.state = "circling"
                                b.vx = dir * (36 + math.random() * 22)
                                b.vy = -(20 + math.random() * 12)
                                b.stateTimer = 2.0 + math.random() * 1.6
                            end
                        end
                    end
                elseif b.state == "flying_away" then
                    b.frame:Show(); b.hangF:Hide()
                    b.flapTimer = b.flapTimer + dt
                    if b.flapTimer >= 0.085 then
                        b.flapTimer = 0; b.flapUp = not b.flapUp
                    end
                    if b.flapUp then
                        b.flyUpF:Show(); b.flyDnF:Hide()
                    else
                        b.flyUpF:Hide(); b.flyDnF:Show()
                    end
                    b.stateTimer = b.stateTimer + dt
                    b.vy = b.vy + 20 * dt
                    b.x = b.x + b.vx * dt
                    b.y = b.y + (b.vy + math.sin(b.phase * 4.5) * 16) * dt
                    -- Guaranteed smooth fade-out in ALL 4 directions + time-based fade!
                    local timeFade = math.max(0, 1.0 - math.max(0, (b.stateTimer - 0.35) / 1.15))
                    local edgeDist = math.min(b.x + 12, botHostW - b.x + 12, b.y + 12, BOT_H + 16 - b.y)
                    local edgeFade = math.max(0, math.min(1, edgeDist / 34))
                    local alpha = (b.fadeIn or 1.0) * S.showFade * timeFade * edgeFade
                    if alpha <= 0.02 or b.stateTimer >= 1.60 then
                        b.state = "away"
                        b.stateTimer = 4.5 + math.random() * 5.0
                        b.frame:SetAlpha(0.0)
                        b.frame:Hide()
                    else
                        b.frame:SetAlpha(alpha)
                        b.frame:ClearAllPoints()
                        b.frame:SetPoint("CENTER", botHost, "BOTTOMLEFT", b.x, b.y)
                    end
                elseif b.state == "circling" then
                    b.frame:Show(); b.hangF:Hide()
                    b.flapTimer = b.flapTimer + dt
                    if b.flapTimer >= 0.10 then
                        b.flapTimer = 0; b.flapUp = not b.flapUp
                    end
                    if b.flapUp then
                        b.flyUpF:Show(); b.flyDnF:Hide()
                    else
                        b.flyUpF:Hide(); b.flyDnF:Show()
                    end
                    b.stateTimer = b.stateTimer - dt
                    if b.x < 28 then
                        b.vx = math.abs(b.vx)
                    elseif b.x > botHostW - 28 then
                        b.vx = -math.abs(b.vx)
                    end
                    if b.y < 20 then
                        b.vy = math.abs(b.vy) * 0.8 + 8
                    elseif b.y > BOT_H - 26 then
                        b.vy = -math.abs(b.vy) * 0.8 - 6
                    end
                    b.x = b.x + b.vx * dt
                    b.y = b.y + (b.vy + math.sin(b.phase * 4.0) * 14) * dt
                    b.frame:SetAlpha(S.showFade)
                    b.frame:ClearAllPoints()
                    b.frame:SetPoint("CENTER", botHost, "BOTTOMLEFT", b.x, b.y)
                    if b.stateTimer <= 0 then
                        b.homeX = PickRandomPerchX(bIdx, batMinX, batSpan, activeBats)
                        b.fadeIn = 1.0
                        b.state = "returning"
                    end
                elseif b.state == "away" then
                    b.frame:Hide()
                    if not b.retiring then
                        b.stateTimer = b.stateTimer - dt
                        if b.stateTimer <= 0 then
                            local fromLeft = (math.random() < 0.5)
                            b.x = fromLeft and 6 or (botHostW - 6)
                            b.y = 14 + math.random() * 28
                            b.vx = fromLeft and 42 or -42; b.vy = 14
                            b.fadeIn = 0.0
                            b.homeX = PickRandomPerchX(bIdx, batMinX, batSpan, activeBats)
                            b.state = "returning"
                            b.frame:SetAlpha(0.0)
                            b.frame:ClearAllPoints()
                            b.frame:SetPoint("CENTER", botHost, "BOTTOMLEFT", b.x, b.y)
                            b.frame:Show()
                        end
                    end
                elseif b.state == "relocating" then
                    -- Startled takeoff flutter after tab switch or toast-stack change, then seeks NEW bottom edge!
                    b.frame:Show(); b.hangF:Hide()
                    b.flapTimer = b.flapTimer + dt
                    if b.flapTimer >= 0.085 then
                        b.flapTimer = 0; b.flapUp = not b.flapUp
                    end
                    if b.flapUp then
                        b.flyUpF:Show(); b.flyDnF:Hide()
                    else
                        b.flyUpF:Hide(); b.flyDnF:Show()
                    end
                    b.stateTimer = b.stateTimer - dt
                    b.x = b.x + b.vx * dt
                    b.y = b.y + (b.vy + math.sin(b.phase * 4.5) * 14) * dt
                    b.frame:SetAlpha(S.showFade)
                    b.frame:ClearAllPoints()
                    b.frame:SetPoint("CENTER", botHost, "BOTTOMLEFT", b.x, b.y)
                    if b.stateTimer <= 0 then
                        b.homeX = PickRandomPerchX(bIdx, batMinX, batSpan, activeBats)
                        b.fadeIn = 1.0
                        b.state = "returning"
                    end
                elseif b.state == "returning" then
                    b.frame:Show(); b.hangF:Hide()
                    b.flapTimer = b.flapTimer + dt
                    if b.flapTimer >= 0.095 then
                        b.flapTimer = 0; b.flapUp = not b.flapUp
                    end
                    if b.flapUp then
                        b.flyUpF:Show(); b.flyDnF:Hide()
                    else
                        b.flyUpF:Hide(); b.flyDnF:Show()
                    end
                    b.fadeIn = math.min(1.0, (b.fadeIn or 1.0) + dt / 0.65)
                    local dx, dy = b.homeX - b.x, (BOT_H - 11) - b.y
                    local dist = math.sqrt(dx * dx + dy * dy)
                    if dist < 5 then
                        b.state = "hanging"; b.stateTimer = 6.5 + math.random() * 8.0
                        b.x = b.homeX; b.y = BOT_H - 1
                        b.fadeIn = 1.0
                    else
                        local spd = math.min(185, math.max(38, dist * 2.4))
                        b.x = b.x + (dx / dist) * spd * dt
                        b.y = b.y + ((dy / dist) * spd + math.sin(b.phase * 4.2) * 8) * dt
                        b.frame:SetAlpha(b.fadeIn * S.showFade)
                        b.frame:ClearAllPoints()
                        b.frame:SetPoint("CENTER", botHost, "BOTTOMLEFT", b.x, b.y)
                    end
                end
            end
        end
    end

    return api
end

-- ============================================================================
-- Autumn Builder (Sep-Nov, outside Oct 18 - Nov 2 Halloween):
-- Left: 2 overlapping ribbed pixel pumpkins | Right: 1 plump pixel pumpkin
-- Interactive Hedgehog: hover either pumpkin -> pumpkin rustles -> 1 hedgehog
-- scurries out carrying a random Apple, Pear, or Maple Leaf to hide behind the
-- opposite pumpkin! Block its path with the mouse cursor -> it turns around!
-- Day (06:00-19:59): tumbling autumn leaves + wind gusts + leaf bed
-- Night (20:00-05:59): cool moonlit tint + diagonal 1px pixel rain & splashes!
-- Uniform PX = 2 pure Lua WHITE8x8 pixel art, Zero TGA, < 20 upvalues!
-- ============================================================================
local AUTUMN_LEAF_COLORS = {
    { 0.86, 0.22, 0.12 }, -- deep maple crimson
    { 0.94, 0.44, 0.12 }, -- burnt autumn orange
    { 0.96, 0.72, 0.18 }, -- warm ochre gold
    { 0.72, 0.30, 0.10 }, -- russet oak brown
}

local function MirrorMask(mask)
    local out = {}
    for r = 1, #mask do
        out[r] = string.reverse(mask[r])
    end
    return out
end

-- Run-length horizontal merger: 100% pixel-identical 1px detail with ~4x fewer GPU textures!
local function BuildPixelSpriteRLE(parent, px, mask, palette, layer)
    local rows = #mask
    local cols = #mask[1]
    local sf = CreateFrame("Frame", nil, parent)
    sf:SetSize(cols * px, rows * px)
    local pixels = {}
    for r = 1, rows do
        local line = mask[r]
        local c = 1
        while c <= cols do
            local ch = string.sub(line, c, c)
            local col = palette[ch]
            if col then
                local runEnd = c
                while runEnd < cols and string.sub(line, runEnd + 1, runEnd + 1) == ch do
                    runEnd = runEnd + 1
                end
                local runLen = runEnd - c + 1
                local tx = MakePixelTex(sf, runLen * px, px, col[1], col[2], col[3], col[4] or 1.0, layer or "ARTWORK")
                tx:SetPoint("TOPLEFT", sf, "TOPLEFT", (c - 1) * px, -(r - 1) * px)
                pixels[#pixels + 1] = { tex = tx, ch = ch, base = col }
                c = runEnd + 1
            else
                c = c + 1
            end
        end
    end
    return sf, pixels
end

local function CreateAutumnPumpkinsHedgehog(host, targetFrame, padX, stripH, SpawnTrail)
    local PX = 2
    local S = {
        isNight = false,
        hogState = "hidden", -- "hidden" or "walking"
        hogX = 60,
        hogDir = 1,          -- 1 = right, -1 = left
        hogItem = 1,         -- 1 = apple, 2 = pear, 3 = maple leaf
        hogStepTimer = 0,
        hogStepA = true,
        hogCd = 0,
        turnCd = 0,
        hopTimer = 0,
        leftShake = 0,
        rightShake = 0,
        leftHoverCd = 0,
        rightHoverCd = 0,
        gustCooldown = 5.0,
        gustTimer = 0,
        gustDur = 1.6,
        gustPeak = 0.7,
        gustPower = 0,
        showFade = 1.0,
    }

    local root = CreateFrame("Frame", nil, host)
    root:SetAllPoints(host)
    root:Hide()

    local backPumpkinF = CreateFrame("Frame", nil, root)
    backPumpkinF:SetAllPoints(root)
    backPumpkinF:SetFrameLevel((root:GetFrameLevel() or 14) + 2)

    local hogLayer = CreateFrame("Frame", nil, root)
    hogLayer:SetAllPoints(root)
    hogLayer:SetFrameLevel((root:GetFrameLevel() or 14) + 3) -- strictly BEHIND front pumpkins so it hides behind them!

    local frontPumpkinF = CreateFrame("Frame", nil, root)
    frontPumpkinF:SetAllPoints(root)
    frontPumpkinF:SetFrameLevel((root:GetFrameLevel() or 14) + 4)

    -- 1. Visually Verified Stardew-Style PX=2 Pumpkins (rich 5-rib volume, olive curved stem, cozy colored outlines!)
    local PUMPKIN_PAL = {
        d = { 0.18, 0.07, 0.03 }, -- cozy dark chocolate outline
        a = { 0.54, 0.17, 0.04 }, -- deep underside & rim shadow orange
        k = { 0.69, 0.26, 0.05 }, -- subtle warm rib groove
        o = { 0.89, 0.41, 0.08 }, -- vibrant classic pumpkin orange
        l = { 0.97, 0.57, 0.16 }, -- sunlit upper orange
        h = { 1.00, 0.76, 0.33 }, -- glossy top waxy highlight
        c = { 0.19, 0.28, 0.10 }, -- dark olive stem green
        g = { 0.32, 0.49, 0.16 }, -- olive stem green
        v = { 0.49, 0.71, 0.24 }, -- bright vine leaf green
        u = { 0.26, 0.14, 0.04 }, -- golden gourd warm outline
        z = { 0.53, 0.31, 0.05 }, -- golden gourd bottom shadow
        r = { 0.67, 0.43, 0.09 }, -- golden gourd subtle rib
        y = { 0.91, 0.68, 0.17 }, -- harvest gold body
        b = { 0.99, 0.86, 0.40 }, -- sunlit gold highlight
    }
    -- Left Front Hero Pumpkin (22x17 @ PX=2 = 44x34px: big, plump, tall enough to hide the hedgehog completely!)
    local PUMPKIN_HERO_MASK = {
        "          ccv         ",
        "         cgcgv        ",
        "         cgcd         ",
        "       ddcggcdd       ",
        "    ddddkkllkkdddd    ",
        "   doolkollhllkoodd   ",
        "  doolkolhhhhllkload  ",
        " dollkoolhhhhlloolkad ",
        " dollkoolhhhhlloolkad ",
        " dolkkoolhhlllloolkaad",
        " dookkoolllllloollkaad",
        " dookkoollllllooolkaad",
        " daokkoolllllooolkaaad",
        "  daokkoolllooolkaaad ",
        "   daokkkolooookaaad  ",
        "    ddaaakkkkaaaadd   ",
        "       dddddddddd     ",
    }
    -- Left Back Overlapping Golden Harvest Gourd (16x13 @ PX=2 = 32x26px)
    local PUMPKIN_SMALL_MASK = {
        "       cg       ",
        "      cggc      ",
        "    uuugguuu    ",
        "  uuyyryybyyuu  ",
        " uyyryybbbyryyu ",
        "uyyryybbbyyryyzu",
        "uyyryybbyyyryyzu",
        "uyyryyyyyyyryyzu",
        "uzyryyyyyyyryzzu",
        " uzyryyyyyryzzu ",
        "  uzyyryyryzzu  ",
        "   uuzzrrzzuu   ",
        "     uuuuuu     ",
    }
    -- Right Single Plump Pumpkin (20x16 @ PX=2 = 40x32px)
    local PUMPKIN_RIGHT_MASK = {
        "       vcc          ",
        "      vgcgc         ",
        "        cgd         ",
        "      ddcggcdd      ",
        "   ddddkkllkkdddd   ",
        "  doolkollhllkoodd  ",
        " dollkolhhhhllkload ",
        "dolkoolhhhhlloolkaad",
        "dolkoolhhhhlloolkaad",
        "dookkoolllllloolkaad",
        "dookkoolllllooolkaad",
        "daokkoollllooolkaaad",
        " daokkoollooolkaaad ",
        "  daokkkkoooookaad  ",
        "   ddaaakkkkaaaadd  ",
        "      dddddddddd    ",
    }

    local allArtPixels = {}
    local function RegisterPixels(list)
        for _, p in ipairs(list) do allArtPixels[#allArtPixels + 1] = p end
    end

    local leftFrontP, p1 = BuildPixelSpriteRLE(frontPumpkinF, PX, PUMPKIN_HERO_MASK, PUMPKIN_PAL, "OVERLAY")
    local leftBackP, p2 = BuildPixelSpriteRLE(backPumpkinF, PX, PUMPKIN_SMALL_MASK, PUMPKIN_PAL, "ARTWORK")
    local rightP, p3 = BuildPixelSpriteRLE(frontPumpkinF, PX, PUMPKIN_RIGHT_MASK, PUMPKIN_PAL, "OVERLAY")
    RegisterPixels(p1); RegisterPixels(p2); RegisterPixels(p3)

    -- 2. Visually Verified Adorable Stardew-Style PX=2 Walking Hedgehog (15x10 = 30x20px) + Apple / Pear / Maple Leaf!
    local HOG_PAL = {
        d = { 0.16, 0.10, 0.08 }, -- cozy dark espresso outline
        q = { 0.41, 0.25, 0.15 }, -- rich chestnut quill body
        u = { 0.54, 0.35, 0.20 }, -- mid warm quill brown
        p = { 0.72, 0.53, 0.34 }, -- warm tan quill tips
        e = { 0.64, 0.45, 0.32 }, -- cute rounded little ear
        f = { 0.95, 0.82, 0.68 }, -- soft warm cream-peach face & snout
        m = { 0.99, 0.91, 0.81 }, -- bright cute cheek highlight
        n = { 0.09, 0.07, 0.09 }, -- glossy dark eye & cute round nose
        k = { 0.91, 0.60, 0.57 }, -- cute rosy blush pixel!
    }
    -- Facing RIGHT (15x10 @ PX=2 = 30x20px): plump low-snout woodland hedgehog with rosy cheek & staggered spines!
    local HOG_WALK_A_R = {
        "    d d d      ",
        "  ddpupupdd    ",
        " dpuqupuqupd   ",
        "dqupuqupuqudd  ",
        "dqququpuquqded ",
        "dqupuququufmfdd",
        "dqquququqffnfmd",
        " dqqqqqqffkfffn",
        "  dddddddddddd ",
        "   dd      dd  ",
    }
    local HOG_WALK_B_R = {
        "    d d d      ",
        "  ddpupupdd    ",
        " dpuqupuqupd   ",
        "dqupuqupuqudd  ",
        "dqququpuquqded ",
        "dqupuququufmfdd",
        "dqquququqffnfmd",
        " dqqqqqqffkfffn",
        "  dddddddddddd ",
        "     dd  dd    ",
    }
    local ITEM_PAL = {
        d = { 0.23, 0.09, 0.05 }, -- warm colored outline
        t = { 0.41, 0.24, 0.10 }, -- brown stem
        g = { 0.33, 0.76, 0.24 }, -- bright green leaf
        a = { 0.64, 0.09, 0.09 }, -- deep apple shade
        r = { 0.93, 0.17, 0.16 }, -- vivid red apple
        w = { 1.00, 0.88, 0.85 }, -- crisp apple specular shine
        s = { 0.53, 0.62, 0.13 }, -- pear olive shade
        y = { 0.81, 0.88, 0.21 }, -- ripe golden-green pear
        j = { 0.99, 0.99, 0.58 }, -- sunlit pear highlight
        c = { 0.84, 0.20, 0.09 }, -- deep crimson maple center
        o = { 0.97, 0.52, 0.13 }, -- burnt orange maple mid
        m = { 1.00, 0.83, 0.23 }, -- golden maple tips
    }
    -- 7x7 @ PX=2 = 14x14px Glossy Red Apple!
    local APPLE_MASK = {
        "   tg  ",
        " ddtdd ",
        "drwrrrd",
        "drrrrrd",
        "drrrrad",
        " draad ",
        "  ddd  ",
    }
    -- 6x7 @ PX=2 = 12x14px Ripe Golden-Green Pear!
    local PEAR_MASK = {
        "  tg  ",
        " dyd  ",
        " djyd ",
        "djyysd",
        "dyyysd",
        " dyssd",
        "  ddd ",
    }
    -- 7x7 @ PX=2 = 14x14px Crisp Autumn Maple Leaf!
    local LEAF_MASK = {
        "   m   ",
        " d o d ",
        "dmocomd",
        "docccod",
        " doccd ",
        "  dtd  ",
        "   t   ",
    }

    local hogWrap = CreateFrame("Frame", nil, hogLayer)
    hogWrap:SetSize(30, 30)
    hogWrap:Hide()

    local hogAR, ha1 = BuildPixelSpriteRLE(hogWrap, PX, HOG_WALK_A_R, HOG_PAL, "OVERLAY")
    local hogBR, ha2 = BuildPixelSpriteRLE(hogWrap, PX, HOG_WALK_B_R, HOG_PAL, "OVERLAY")
    local hogAL, ha3 = BuildPixelSpriteRLE(hogWrap, PX, MirrorMask(HOG_WALK_A_R), HOG_PAL, "OVERLAY")
    local hogBL, ha4 = BuildPixelSpriteRLE(hogWrap, PX, MirrorMask(HOG_WALK_B_R), HOG_PAL, "OVERLAY")
    RegisterPixels(ha1); RegisterPixels(ha2); RegisterPixels(ha3); RegisterPixels(ha4)
    for _, hf in ipairs({ hogAR, hogBR, hogAL, hogBL }) do
        hf:SetPoint("BOTTOM", hogWrap, "BOTTOM", 0, 0)
        hf:Hide()
    end

    local backItems = {}
    for idx, mask in ipairs({ APPLE_MASK, PEAR_MASK, LEAF_MASK }) do
        local fR, pxR = BuildPixelSpriteRLE(hogWrap, PX, mask, ITEM_PAL, "OVERLAY")
        local fL, pxL = BuildPixelSpriteRLE(hogWrap, PX, MirrorMask(mask), ITEM_PAL, "OVERLAY")
        RegisterPixels(pxR); RegisterPixels(pxL)
        fR:SetPoint("BOTTOM", hogWrap, "BOTTOM", -4, 15)
        fL:SetPoint("BOTTOM", hogWrap, "BOTTOM", 4, 15)
        fR:Hide(); fL:Hide()
        backItems[idx] = { R = fR, L = fL }
    end

    -- Dedicated Lush Autumn Leaf Carpet Pool (56 evenly distributed ground leaves — 4x denser, works Day AND Night!)
    local BED_COUNT = 56
    local leafBedF = CreateFrame("Frame", nil, root)
    leafBedF:SetAllPoints(root)
    leafBedF:SetFrameLevel((frontPumpkinF:GetFrameLevel() or 17) + 1)
    local leafBed = {}
    for i = 1, BED_COUNT do
        local col = AUTUMN_LEAF_COLORS[((i - 1) % #AUTUMN_LEAF_COLORS) + 1]
        local w = ((i % 3) == 0) and 2 or 3
        local h = ((i % 2) == 0) and 2 or 1
        local tx = MakePixelTex(leafBedF, w, 1, col[1], col[2], col[3], 0.94, "OVERLAY")
        tx:Hide()
        local jit = ((((i * 37) % 100) / 100) - 0.5) * 0.72
        leafBed[i] = {
            tex = tx,
            r = col[1],
            g = col[2],
            b = col[3],
            w = w,
            h = h,
            jit = jit,
            homeY = 1.1 + ((i * 7) % 4) * 0.85, -- plush overlapping 1.1..3.65px autumn carpet!
            x = 0,
            y = 1.5,
            vx = 0,
            vy = 0,
            airborne = false,
            phase = (i * 1.37) % (math.pi * 2),
            freq = 3.2 + (i % 5) * 0.45,
            liftThreshold = 0.42 + ((i * 29) % 100) / 100 * 0.54,
            kickCd = 0,
        }
    end

    local function ApplyTint(isNight)
        local tr = isNight and 0.74 or 1.00
        local tg = isNight and 0.78 or 1.00
        local tb = isNight and 0.92 or 1.00
        for _, px in ipairs(allArtPixels) do
            px.tex:SetVertexColor(px.base[1] * tr, px.base[2] * tg, px.base[3] * tb, 1.0)
        end
    end

    local function SpawnAutumnLeaf(p, fw, randomY)
        local col = AUTUMN_LEAF_COLORS[math.random(1, #AUTUMN_LEAF_COLORS)]
        p.r, p.g, p.b = col[1], col[2], col[3]
        p.x = padX - 16 + math.random() * (fw * 0.95)
        p.y = randomY and (4 + math.random() * (stripH - 8)) or (stripH - 1)
        p.vx = 4 + math.random() * 7
        p.vy = -(14 + math.random() * 10)
        p.phase = math.random() * math.pi * 2
        p.freq = 1.6 + math.random() * 1.6
        p.sway = 13 + math.random() * 11
        p.w = (math.random() < 0.45) and 2 or 3
        p.h = (math.random() < 0.55) and 2 or 1
        p.age = 0
        p.resting = false
        p.blownAway = false
        p.restAge = 0
        p.liftThreshold = 0.28 + math.random() * 0.65
        p.glow:Hide()
        p.core:SetBlendMode("BLEND")
        p.core:SetSize(p.w, p.h)
        p.core:SetVertexColor(p.r, p.g, p.b, 0.94)
        p.core:Show()
    end

    local function SpawnRaindrop(p, fw, randomY)
        p.r, p.g, p.b = 0.62, 0.78, 0.94
        p.x = padX - 24 + math.random() * (fw + 32)
        p.y = randomY and (4 + math.random() * (stripH - 6)) or (stripH + math.random() * 12)
        p.vx = 26 + math.random() * 14
        p.vy = -(160 + math.random() * 65)
        p.w = 1
        p.h = (math.random() < 0.5) and 6 or 8
        p.resting = false
        p.blownAway = false
        p.glow:Hide()
        p.core:SetBlendMode("ADD")
        p.core:SetSize(p.w, p.h)
        p.core:SetVertexColor(p.r, p.g, p.b, 0.52)
        p.core:Show()
    end

    local function ShowHedgehogSprite()
        hogAR:Hide(); hogBR:Hide(); hogAL:Hide(); hogBL:Hide()
        if S.hogDir == 1 then
            if S.hogStepA then hogAR:Show() else hogBR:Show() end
        else
            if S.hogStepA then hogAL:Show() else hogBL:Show() end
        end
        for i = 1, #backItems do
            backItems[i].R:Hide(); backItems[i].L:Hide()
        end
        local bi = backItems[S.hogItem]
        if bi then
            if S.hogDir == 1 then bi.R:Show() else bi.L:Show() end
        end
    end

    local api = {}
    function api:Hide()
        root:Hide()
        hogWrap:Hide()
        S.hogState = "hidden"
        for i = 1, BED_COUNT do leafBed[i].tex:Hide() end
    end

    function api:Show(isNight, fw, items, count)
        S.isNight = isNight and true or false
        S.hogState = "hidden"
        S.hogCd = 0
        S.turnCd = 0
        S.hopTimer = 0
        S.leftShake = 0
        S.rightShake = 0
        S.leftHoverCd = 0
        S.rightHoverCd = 0
        S.gustCooldown = 4.5
        S.gustTimer = 0
        S.gustPower = 0
        S.showFade = 0.0
        ApplyTint(S.isNight)
        hogWrap:Hide()
        root:SetAlpha(0.0)
        root:Show()
        local span = math.max(40, fw - 8)
        local initBed = (fw >= 300) and BED_COUNT or 40
        for i = 1, BED_COUNT do
            local lf = leafBed[i]
            lf.airborne = false
            lf.vx, lf.vy = 0, 0
            lf.kickCd = 0
            local denom = (i <= initBed) and initBed or BED_COUNT
            local slotFrac = math.max(0.015, math.min(0.985, (i - 0.5 + lf.jit) / denom))
            lf.x = padX + 4 + slotFrac * span
            lf.y = lf.homeY
            lf.tex:SetSize(lf.w, 1)
            lf.tex:ClearAllPoints()
            lf.tex:SetPoint("CENTER", leafBedF, "BOTTOMLEFT", lf.x, lf.y)
            if i <= initBed then lf.tex:Show() else lf.tex:Hide() end
        end
        for i = 1, count do
            if S.isNight then
                SpawnRaindrop(items[i], fw, true)
            else
                SpawnAutumnLeaf(items[i], fw, true)
            end
        end
    end

    function api:Update(dt, fw, windPhase, items, count)
        if S.showFade < 1.0 then
            S.showFade = math.min(1.0, S.showFade + dt / 0.25)
            root:SetAlpha(S.showFade)
        end

        -- Variable autumn breeze gusts (blows leaves & slants rain!)
        if S.gustTimer > 0 then
            S.gustTimer = S.gustTimer - dt
            S.gustPower = math.sin((1 - math.max(0, S.gustTimer / S.gustDur)) * math.pi) * S.gustPeak
        else
            S.gustPower = 0
            S.gustCooldown = S.gustCooldown - dt
            if S.gustCooldown <= 0 then
                S.gustDur = 1.5 + math.random() * 1.0
                S.gustPeak = 0.38 + math.random() * 0.62
                S.gustTimer = S.gustDur
                S.gustCooldown = 5.0 + math.random() * 4.5
            end
        end

        local hostW = fw + padX * 2
        local leftX = padX + 34
        local rightX = padX + fw - 32

        -- Pumpkin rustle/wiggle animation
        local leftOffX, rightOffX = 0, 0
        if S.leftShake > 0 then
            S.leftShake = math.max(0, S.leftShake - dt)
            local u = 1 - (S.leftShake / 0.34)
            leftOffX = math.sin(u * math.pi * 6) * 2.5 * (1 - u)
        end
        if S.rightShake > 0 then
            S.rightShake = math.max(0, S.rightShake - dt)
            local u = 1 - (S.rightShake / 0.34)
            rightOffX = math.sin(u * math.pi * 6) * 2.5 * (1 - u)
        end
        if S.leftHoverCd > 0 then S.leftHoverCd = S.leftHoverCd - dt end
        if S.rightHoverCd > 0 then S.rightHoverCd = S.rightHoverCd - dt end
        if S.hogCd > 0 then S.hogCd = S.hogCd - dt end
        if S.turnCd > 0 then S.turnCd = S.turnCd - dt end

        -- Position 2 overlapping pumpkins on Left, 1 plump pumpkin on Right
        leftFrontP:ClearAllPoints()
        leftFrontP:SetPoint("BOTTOM", frontPumpkinF, "BOTTOMLEFT", leftX + leftOffX, 1)
        leftBackP:ClearAllPoints()
        leftBackP:SetPoint("BOTTOM", backPumpkinF, "BOTTOMLEFT", leftX + 24 + leftOffX * 0.85, 1)
        rightP:ClearAllPoints()
        rightP:SetPoint("BOTTOM", frontPumpkinF, "BOTTOMLEFT", rightX + rightOffX, 1)

        -- Cursor position in host space (clickless pumpkin hover + hedgehog path blocking!)
        local mx, my = nil, nil
        if GetCursorPosition and root.GetLeft and root.GetBottom then
            local sc = root:GetEffectiveScale() or 1
            local cx, cy = GetCursorPosition()
            mx = (cx / sc) - (root:GetLeft() or 0)
            my = (cy / sc) - (root:GetBottom() or 0)
        end

        -- Trigger pumpkin rustle & spawn 1 hedgehog when cursor hovers either pumpkin!
        if mx and my and my >= -2 and my <= 36 then
            local onLeft = (math.abs(mx - (leftX + 10)) <= 28)
            local onRight = (math.abs(mx - rightX) <= 22)
            if onLeft and S.leftHoverCd <= 0 then
                S.leftShake = 0.34
                S.leftHoverCd = 0.9
                if S.hogState == "hidden" and S.hogCd <= 0 then
                    S.hogState = "walking"
                    S.hogDir = 1
                    S.hogX = leftX + 6
                    S.hogItem = math.random(1, 3) -- random: apple, pear, or maple leaf!
                    S.hogStepTimer = 0
                    S.hogStepA = true
                    S.turnCd = 0.45
                    S.hopTimer = 0
                    ShowHedgehogSprite()
                    hogWrap:Show()
                end
            elseif onRight and S.rightHoverCd <= 0 then
                S.rightShake = 0.34
                S.rightHoverCd = 0.9
                if S.hogState == "hidden" and S.hogCd <= 0 then
                    S.hogState = "walking"
                    S.hogDir = -1
                    S.hogX = rightX - 4
                    S.hogItem = math.random(1, 3) -- random: apple, pear, or maple leaf!
                    S.hogStepTimer = 0
                    S.hogStepA = true
                    S.turnCd = 0.45
                    S.hopTimer = 0
                    ShowHedgehogSprite()
                    hogWrap:Show()
                end
            end
        end

        -- Animate the scurrying Hedgehog!
        if S.hogState == "walking" then
            -- If cursor is placed directly in front of the hedgehog's path -> startled turnaround!
            if mx and my and S.turnCd <= 0 and my >= -4 and my <= 34 then
                local ahead = (mx - S.hogX) * S.hogDir
                if ahead > 2 and ahead < 26 then
                    S.hogDir = -S.hogDir
                    S.turnCd = 0.55
                    S.hopTimer = 0.18
                    ShowHedgehogSprite()
                end
            end

            S.hogX = S.hogX + S.hogDir * 46 * dt
            S.hogStepTimer = S.hogStepTimer + dt
            if S.hogStepTimer >= 0.11 then
                S.hogStepTimer = 0
                S.hogStepA = not S.hogStepA
                ShowHedgehogSprite()
            end

            local hopY = 0
            if S.hopTimer > 0 then
                S.hopTimer = math.max(0, S.hopTimer - dt)
                hopY = math.sin((S.hopTimer / 0.18) * math.pi) * 4
            end

            -- Hide cleanly behind destination pumpkin upon arrival!
            if (S.hogDir == 1 and S.hogX >= rightX - 2) then
                S.hogState = "hidden"
                S.hogCd = 0.45
                S.rightShake = 0.24
                hogWrap:Hide()
            elseif (S.hogDir == -1 and S.hogX <= leftX + 4) then
                S.hogState = "hidden"
                S.hogCd = 0.45
                S.leftShake = 0.24
                hogWrap:Hide()
            else
                hogWrap:ClearAllPoints()
                hogWrap:SetPoint("BOTTOM", hogLayer, "BOTTOMLEFT", S.hogX, 1 + hopY)
                hogWrap:Show()
            end
        end

        -- Dedicated Ground Leaf Carpet (works BOTH Day & Night!):
        -- 4x denser evenly distributed leaf bed that the hedgehog kicks up & that flutters evenly back down!
        local span = math.max(40, fw - 8)
        local activeBed = (fw >= 300) and BED_COUNT or 40
        local tr = S.isNight and 0.76 or 1.00
        local tg = S.isNight and 0.80 or 1.00
        local tb = S.isNight and 0.92 or 1.00
        for i = 1, BED_COUNT do
            local lf = leafBed[i]
            if i > activeBed then
                lf.tex:Hide()
            else
                local slotFrac = math.max(0.015, math.min(0.985, (i - 0.5 + lf.jit) / activeBed))
                local homeX = padX + 4 + slotFrac * span
                if lf.kickCd > 0 then lf.kickCd = lf.kickCd - dt end
                if not lf.airborne then
                    -- Keep resting leaves evenly spread across full card width (adapts smoothly on resize!)
                    lf.x = lf.x + (homeX - lf.x) * math.min(1, dt * 8)
                    lf.y = lf.homeY
                    local hogKick = (S.hogState == "walking") and (lf.kickCd <= 0) and (math.abs(lf.x - S.hogX) < 12)
                    if hogKick then
                        -- Hedgehog paws kick leaves up into a lively fluttering spray!
                        lf.airborne = true
                        lf.kickCd = 0.45
                        lf.vx = -S.hogDir * (14 + math.random() * 20) + (-6 + math.random() * 12)
                        lf.vy = 20 + math.random() * 18
                    elseif (not S.isNight) and (S.gustPower >= lf.liftThreshold) and (lf.kickCd <= 0) then
                        -- Daytime wind gusts swirl a subset of ground leaves up, then they settle cleanly back!
                        lf.airborne = true
                        lf.kickCd = 1.6
                        lf.vx = 18 + math.random() * 24
                        lf.vy = 16 + math.random() * 18
                    end
                    lf.tex:SetSize(lf.w, 1)
                    lf.tex:SetVertexColor(lf.r * tr, lf.g * tg, lf.b * tb, 0.94 * S.showFade)
                    lf.tex:ClearAllPoints()
                    lf.tex:SetPoint("CENTER", leafBedF, "BOTTOMLEFT", lf.x, lf.y)
                    lf.tex:Show()
                else
                    -- Graceful fluttering arc in gravity + gentle horizontal drift back toward even homeX slot!
                    lf.phase = lf.phase + dt * lf.freq
                    local grav = S.isNight and 58 or 46
                    lf.vy = math.max(-22, lf.vy - grav * dt)
                    lf.vx = lf.vx * (0.95 ^ (dt * 60))
                    -- Gentle homing pull while descending so leaves ALWAYS settle evenly distributed across the ground!
                    local homePull = (lf.vy < 6) and ((homeX - lf.x) * 2.1) or 0
                    lf.x = lf.x + (lf.vx + homePull + math.cos(lf.phase) * 9) * dt
                    lf.y = lf.y + (lf.vy + math.sin(lf.phase * 2) * 3.5) * dt

                    if lf.x < padX + 3 then
                        lf.x = padX + 3; lf.vx = math.abs(lf.vx) * 0.4
                    elseif lf.x > padX + fw - 3 then
                        lf.x = padX + fw - 3; lf.vx = -math.abs(lf.vx) * 0.4
                    end

                    if lf.y <= lf.homeY and lf.vy <= 0 then
                        -- Settle smoothly back into its even spot on the ground with zero snap!
                        lf.airborne = false
                        lf.y = lf.homeY
                        lf.vx, lf.vy = 0, 0
                        lf.tex:SetSize(lf.w, 1)
                    else
                        local tiltH = (math.abs(math.sin(lf.phase)) > 0.40) and lf.h or 1
                        lf.tex:SetSize(lf.w, tiltH)
                    end
                    lf.tex:SetVertexColor(lf.r * tr, lf.g * tg, lf.b * tb, 0.94 * S.showFade)
                    lf.tex:ClearAllPoints()
                    lf.tex:SetPoint("CENTER", leafBedF, "BOTTOMLEFT", lf.x, lf.y)
                    lf.tex:Show()
                end
            end
        end

        -- Weather Layer: Day = Tumbling Sky Autumn Leaves | Night = Diagonal Pixel Rain & Splashes!
        if not S.isNight then
            local gentleBreeze = math.sin(windPhase) * 7
            local gustVx = S.gustPower * 84
            local restingCount = 0
            local maxResting = math.floor(count * 0.30)
            for i = 1, count do
                if items[i].resting then restingCount = restingCount + 1 end
            end

            for i = 1, count do
                local p = items[i]
                p.age = p.age + dt
                if p.resting then
                    p.restAge = p.restAge + dt
                    -- Kick up leaves if wind gust hits OR if our scurrying hedgehog trots right through them!
                    local hogKick = (S.hogState == "walking") and (math.abs(p.x - S.hogX) < 11)
                    if hogKick then
                        p.resting = false
                        p.blownAway = true
                        p.vx = -S.hogDir * (14 + math.random() * 16)
                        p.vy = 14 + math.random() * 14
                    elseif S.gustPower >= p.liftThreshold then
                        p.resting = false
                        p.blownAway = true
                        p.vx = 40 + math.random() * 44
                        p.vy = 16 + math.random() * 24
                    elseif p.restAge >= 14 then
                        p.resting = false
                        p.blownAway = true
                        p.vx = 26 + math.random() * 20
                        p.vy = 10 + math.random() * 12
                    end
                else
                    p.phase = p.phase + dt * (p.blownAway and (p.freq * 2.0) or p.freq)
                    if p.blownAway then
                        p.vy = p.vy - 18 * dt + S.gustPower * 16 * dt
                        p.x = p.x + (p.vx + gustVx * 0.65) * dt
                        p.y = p.y + (p.vy + math.sin(p.phase) * 12) * dt
                    else
                        p.x = p.x + (p.vx + gentleBreeze + gustVx + math.cos(p.phase) * p.sway) * dt
                        p.y = p.y + (p.vy + math.sin(p.phase * 2) * 3.5 + S.gustPower * 7) * dt
                    end
                    local tiltH = (math.abs(math.sin(p.phase)) > 0.42) and p.h or 1
                    p.core:SetSize(p.w, tiltH)

                    if (not p.blownAway) and restingCount < maxResting and S.gustPower < 0.35 and p.y <= 1.6 and p.x >= padX + 4 and p.x <= (padX + fw - 4) then
                        p.y = 1.2 + (i % 2) * 0.8
                        p.resting = true
                        p.restAge = 0
                        restingCount = restingCount + 1
                        p.core:SetSize(p.w, 1)
                        p.core:SetVertexColor(p.r, p.g, p.b, 0.94 * S.showFade)
                    elseif p.y < -4 or p.y > stripH + 10 or p.x > hostW + 6 or p.x < -16 then
                        SpawnAutumnLeaf(p, fw, false)
                    else
                        local topFade = math.min(1, (stripH - p.y) / 14)
                        local edgeFade = (p.x > hostW - 18) and math.max(0, (hostW - p.x) / 18) or 1
                        p.core:SetVertexColor(p.r, p.g, p.b, 0.92 * topFade * edgeFade * S.showFade)
                    end
                    p.core:ClearAllPoints()
                    p.core:SetPoint("CENTER", host, "BOTTOMLEFT", p.x, p.y)
                end
            end
        else
            -- Autumn Night: Crisp diagonal 1px pixel rain + bouncing splash droplets along the top edge!
            local rainWind = S.gustPower * 42
            for i = 1, count do
                local p = items[i]
                p.x = p.x + (p.vx + rainWind) * dt
                p.y = p.y + p.vy * dt
                if p.y <= 2.0 then
                    if p.x >= padX + 2 and p.x <= padX + fw - 2 and math.random() < 0.55 then
                        -- Cute 1px raindrop splash droplets bouncing off the top border!
                        SpawnTrail(p.x - 1, 2.5, 0.72, 0.86, 1.00, 0.72, 0.28, 28 + math.random() * 14,
                            -(10 + math.random() * 14))
                        SpawnTrail(p.x + 1, 2.5, 0.72, 0.86, 1.00, 0.72, 0.28, 26 + math.random() * 14,
                            (10 + math.random() * 14))
                    end
                    SpawnRaindrop(p, fw, false)
                elseif p.x > hostW + 12 or p.x < -28 then
                    SpawnRaindrop(p, fw, false)
                else
                    local topFade = math.min(1, (stripH - p.y) / 16)
                    p.core:SetVertexColor(p.r, p.g, p.b, 0.50 * topFade * S.showFade)
                    p.core:ClearAllPoints()
                    p.core:SetPoint("CENTER", host, "BOTTOMLEFT", p.x, p.y)
                end
            end
        end
    end

    return api
end

-- ============================================================================
-- Summer Day V2 Test Builder (/vf season summerday2):
-- Aligned 100% to the cozy Stardew / Halloween PX = 2 pixel-art language!
-- Warm outlined sand dune + seashells/starfish + lush Stardew-outlined swaying
-- palm trees + outlined glossy interactive mouse-kickable beach ball + clouds!
-- ============================================================================
local function CreateSummerBeachV2(host, targetFrame, padX, stripH)
    local PX = 2
    local S = {
        lastW = 0,
        ballX = 110,
        ballY = 0,
        ballVx = 0,
        ballVy = 0,
        ballRot = 0,
        kickCd = 0,
        prevMX = nil,
        prevMY = nil,
        gustCooldown = 4.0,
        gustTimer = 0,
        gustDur = 1.8,
        gustPeak = 0.7,
        gustPower = 0,
        showFade = 1.0,
    }

    local root = CreateFrame("Frame", nil, host)
    root:SetAllPoints(host)
    root:Hide()

    local cloudF = CreateFrame("Frame", nil, root)
    cloudF:SetAllPoints(root)
    cloudF:SetFrameLevel((root:GetFrameLevel() or 14) + 1)

    local sandF = CreateFrame("Frame", nil, root)
    sandF:SetAllPoints(root)
    sandF:SetFrameLevel((root:GetFrameLevel() or 14) + 2)

    local palmF = CreateFrame("Frame", nil, root)
    palmF:SetAllPoints(root)
    palmF:SetFrameLevel((root:GetFrameLevel() or 14) + 3)

    local ballF = CreateFrame("Frame", nil, root)
    ballF:SetSize(16, 16)
    ballF:SetFrameLevel((root:GetFrameLevel() or 14) + 6)

    -- 1. Stardew-Style PX=2 Sand Dune Strip (warm outline + golden body + sunlit highlight + coral starfish/shells!)
    local sandCols, sandRims, sandAccents = {}, {}, {}
    local function RebuildSand(fw)
        local rw = math.max(120, math.floor(fw + 0.5))
        if rw == S.lastW then return end
        S.lastW = rw
        local numBins = math.floor((rw - 2) / PX)
        for i = 1, numBins do
            local frac = (i - 0.5) / math.max(1, numBins)
            local edge = math.min(i - 1, numBins - i)
            local taper = (edge < 7) and math.sin((edge / 7) * (math.pi * 0.5)) or 1.0
            local h = math.max(2,
                math.floor(((4.4 + math.sin(frac * math.pi * 3.0 + 0.3) * 1.6 + math.cos(frac * math.pi * 6.5) * 0.8) * taper) +
                0.5))

            local col = sandCols[i]
            if not col then
                col = MakePixelTex(sandF, PX, 4, 0.88, 0.71, 0.38, 0.98, "ARTWORK")
                sandCols[i] = col
            end
            col:ClearAllPoints()
            col:SetPoint("BOTTOMLEFT", sandF, "BOTTOMLEFT", padX + 1 + (i - 1) * PX, 1)
            col:SetSize(PX, h)
            col:Show()

            local rim = sandRims[i]
            if not rim then
                rim = MakePixelTex(sandF, PX, 2, 1.00, 0.92, 0.62, 0.98, "OVERLAY")
                sandRims[i] = rim
            end
            rim:ClearAllPoints()
            rim:SetPoint("BOTTOMLEFT", sandF, "BOTTOMLEFT", padX + 1 + (i - 1) * PX, 1 + h)
            rim:SetSize(PX, 2)
            rim:Show()
        end
        for i = numBins + 1, #sandCols do
            sandCols[i]:Hide()
            if sandRims[i] then sandRims[i]:Hide() end
        end
        local accCount = math.max(6, math.floor(rw / 42))
        for i = 1, accCount do
            local ac = sandAccents[i]
            if not ac then
                ac = MakePixelTex(sandF, 2, 2, 1, 1, 1, 0.96, "OVERLAY")
                sandAccents[i] = ac
            end
            local ax = padX + 16 + (((i * 61) % 100) / 100) * math.max(20, rw - 32)
            local ay = 2 + (i % 2) * 2
            if i % 3 == 0 then
                ac:SetVertexColor(0.95, 0.38, 0.28, 0.96) -- tiny coral starfish speck!
            elseif i % 3 == 1 then
                ac:SetVertexColor(0.99, 0.95, 0.88, 0.95) -- cream seashell
            else
                ac:SetVertexColor(0.68, 0.48, 0.22, 0.92) -- warm sand pebble
            end
            ac:ClearAllPoints()
            ac:SetPoint("BOTTOMLEFT", sandF, "BOTTOMLEFT", ax, ay)
            ac:Show()
        end
        for i = accCount + 1, #sandAccents do sandAccents[i]:Hide() end
    end

    -- 2. Hybrid Summer 1 x Summer 2 Pixel Palm Trees:
    -- Summer 1's iconic tall, sweeping 6-frond parabolic arches & individual wind-flutter physics,
    -- upgraded with Summer 2's cozy Stardew dark-colored pixel outlines, sunlit lime rim & coconuts!
    local PALM_SPECS = {
        { side = "right", offX = -40, scale = 1.00, lean = -1, seed = 0.0, wideOnly = false },
        { side = "right", offX = -18, scale = 0.72, lean = 1,  seed = 1.9, wideOnly = false },
        { side = "left",  offX = 28,  scale = 0.82, lean = 1,  seed = 3.4, wideOnly = true },
    }
    local FROND_TEMPLATES = {
        { dir = -1, reach = 29, arch = 9,  droop = 19, fill = { 0.16, 0.56, 0.22 }, hi = { 0.28, 0.72, 0.28 }, phase = 0.0 },
        { dir = -1, reach = 25, arch = 15, droop = 15, fill = { 0.24, 0.72, 0.28 }, hi = { 0.44, 0.86, 0.34 }, phase = 1.0 },
        { dir = -1, reach = 18, arch = 19, droop = 10, fill = { 0.34, 0.82, 0.34 }, hi = { 0.58, 0.94, 0.42 }, phase = 2.1 },
        { dir = 1,  reach = 19, arch = 19, droop = 11, fill = { 0.34, 0.82, 0.34 }, hi = { 0.58, 0.94, 0.42 }, phase = 0.6 },
        { dir = 1,  reach = 26, arch = 15, droop = 16, fill = { 0.24, 0.72, 0.28 }, hi = { 0.44, 0.86, 0.34 }, phase = 1.7 },
        { dir = 1,  reach = 30, arch = 8,  droop = 20, fill = { 0.16, 0.56, 0.22 }, hi = { 0.28, 0.72, 0.28 }, phase = 2.8 },
    }
    local palms = {}
    for idx, sp in ipairs(PALM_SPECS) do
        local sc = sp.scale
        local pf = CreateFrame("Frame", nil, palmF)
        pf:SetAllPoints(palmF)
        local trunk = {}
        local segCount = math.max(8, math.floor(13 * sc + 0.5))
        for i = 1, segCount do
            local frac = (i - 1) / math.max(1, segCount - 1)
            local bodyW = math.max(2, math.floor((5.5 - frac * 2.5) * sc + 0.5))
            if bodyW % 2 == 1 then bodyW = bodyW + 1 end
            local isLight = (i % 2 == 0)
            local outline = MakePixelTex(pf, bodyW + 2, 4, 0.26, 0.14, 0.06, 1.0, "ARTWORK")
            local fill = MakePixelTex(pf, bodyW, 2,
                isLight and 0.80 or 0.60,
                isLight and 0.56 or 0.38,
                isLight and 0.29 or 0.18, 1.0, "OVERLAY")
            trunk[i] = {
                out = outline,
                fill = fill,
                dx = math.floor(sp.lean * (frac * frac) * 9 * sc + 0.5),
                dy = 3 + (i - 1) * 3,
            }
        end
        local cocoSz = math.max(4, math.floor(4 * sc + 0.5))
        local c1o    = MakePixelTex(pf, cocoSz + 2, cocoSz + 2, 0.18, 0.09, 0.04, 1.0, "ARTWORK")
        local c1     = MakePixelTex(pf, cocoSz, cocoSz, 0.42, 0.24, 0.11, 1.0, "OVERLAY")
        local c2o    = MakePixelTex(pf, cocoSz + 2, cocoSz + 2, 0.18, 0.09, 0.04, 1.0, "ARTWORK")
        local c2     = MakePixelTex(pf, cocoSz, cocoSz, 0.50, 0.30, 0.14, 1.0, "OVERLAY")

        local fronds = {}
        for fIdx, fd in ipairs(FROND_TEMPLATES) do
            local segs = {}
            for k = 1, 7 do
                local frac    = k / 7
                local stemW   = math.max(2, math.floor(3 * sc + 0.5))
                local leafH   = (k >= 2 and k <= 6) and
                math.max(2, math.floor((3.5 + math.sin(frac * math.pi) * 4.5) * sc)) or 2
                -- Stardew dark-green pixel outline behind each frond segment & leaf blade!
                local stemOut = MakePixelTex(pf, stemW + 2, 4, 0.09, 0.24, 0.10, 0.98, "BACKGROUND")
                local leafOut = MakePixelTex(pf, 4, leafH + 2, 0.09, 0.24, 0.10, 0.96, "BACKGROUND")
                local stem    = MakePixelTex(pf, stemW, 2, fd.hi[1], fd.hi[2], fd.hi[3], 1.0, "OVERLAY")
                local leaf    = MakePixelTex(pf, 2, leafH, fd.fill[1], fd.fill[2], fd.fill[3], 0.98, "ARTWORK")
                segs[k]       = { stemOut = stemOut, leafOut = leafOut, stem = stem, leaf = leaf }
            end
            fronds[fIdx] = { def = fd, segs = segs }
        end
        palms[idx] = {
            spec = sp,
            frame = pf,
            trunk = trunk,
            c1o = c1o,
            c1 = c1,
            c2o = c2o,
            c2 = c2,
            fronds = fronds,
            crownH = 3 + segCount * 3,
            crownLeanX = math.floor(sp.lean * 9 * sc + 0.5),
        }
    end

    -- 3. Outlined Glossy PX=2 Interactive Beach Ball (8x8 = 16x16px, Stardew dark-colored rim!)
    local BALL2_MASK = {
        "  dddd  ",
        " d1122d ",
        "d142233d",
        "d112233d",
        "d222333d",
        "d223331d",
        " d3311d ",
        "  dddd  ",
    }
    local ballPixels = {}
    for r = 1, 8 do
        local ln = BALL2_MASK[r]
        for c = 1, 8 do
            local ch = string.sub(ln, c, c)
            if ch ~= " " then
                local tx = MakePixelTex(ballF, PX, PX, 1, 1, 1, 1, "OVERLAY")
                tx:SetPoint("TOPLEFT", ballF, "TOPLEFT", (c - 1) * PX, -(r - 1) * PX)
                ballPixels[#ballPixels + 1] = { tex = tx, ch = ch }
            end
        end
    end
    local function UpdateBallColors(rotStep)
        local stripes = {
            { 0.96, 0.24, 0.24 }, -- vibrant coral red
            { 0.99, 0.99, 0.98 }, -- crisp white
            { 0.20, 0.66, 0.98 }, -- tropical ocean blue
            { 1.00, 0.84, 0.20 }, -- sunny gold
        }
        for _, bp in ipairs(ballPixels) do
            if bp.ch == "d" then
                bp.tex:SetVertexColor(0.22, 0.18, 0.26, 0.95)
            elseif bp.ch == "4" then
                bp.tex:SetVertexColor(1.00, 1.00, 0.96, 1.00)
            else
                local ci = ((tonumber(bp.ch) + rotStep - 1) % 4) + 1
                local c = stripes[ci]
                bp.tex:SetVertexColor(c[1], c[2], c[3], 1.0)
            end
        end
    end
    UpdateBallColors(0)

    -- 4. Clean Stardew-Style PX=2 Fluffy White Clouds (with soft sky-blue under-shading!)
    local CLOUD_PAL = {
        w = { 1.00, 1.00, 1.00, 0.92 },
        s = { 0.84, 0.90, 0.98, 0.88 },
    }
    local CLOUD2_MASKS = {
        {
            "    wwww    ",
            "  wwwwwwww  ",
            " wwwwwwwwww ",
            "wwwwwwwwwwww",
            " ssssssssss ",
        },
        {
            "   wwww   ",
            " wwwwwwww ",
            "wwwwwwwwww",
            " ssssssss ",
        },
    }
    local clouds = {}
    for cIdx = 1, 3 do
        local mask = CLOUD2_MASKS[((cIdx - 1) % #CLOUD2_MASKS) + 1]
        local cf, cpix = BuildPixelSpriteRLE(cloudF, PX, mask, CLOUD_PAL, "ARTWORK")
        clouds[cIdx] = {
            frame = cf,
            pixels = cpix,
            x = 0,
            y = 62,
            vx = 2.6 + cIdx * 0.65,
            wideOnly = (cIdx == 3),
        }
    end

    local function SpawnSunMote(p, fw, randomAge)
        p.r, p.g, p.b = 1.00, 0.93, 0.56
        p.x = padX + 10 + math.random() * math.max(20, fw - 20)
        p.y = 14 + math.random() * math.max(20, stripH - 26)
        p.vx = 4 + math.random() * 6
        p.vy = -1.5 + math.random() * 3
        p.phase = math.random() * math.pi * 2
        p.freq = 1.0 + math.random() * 1.2
        p.life = 4.0 + math.random() * 3.5
        p.age = randomAge and (math.random() * p.life) or 0
        p.glow:Hide()
        p.core:SetBlendMode("ADD")
        p.core:SetSize(1, 1)
        p.core:Show()
    end

    local api = {}
    function api:Hide()
        root:Hide()
    end

    function api:Show(fw, items, count)
        root:Show()
        S.lastW = 0
        S.showFade = 0.0
        root:SetAlpha(0.0)
        RebuildSand(fw)
        S.ballX = padX + math.floor(fw * 0.45)
        S.ballY, S.ballVx, S.ballVy, S.kickCd = 0, 0, 0, 0
        S.prevMX, S.prevMY = nil, nil
        for cIdx, cl in ipairs(clouds) do
            cl.x = padX + math.floor((cIdx - 0.5) * (fw / 3))
            cl.y = math.max(58, stripH - 32 + ((cIdx % 2) * 14))
        end
        local moteCap = math.min(count, 14)
        for i = 1, count do
            if i <= moteCap then
                SpawnSunMote(items[i], fw, true)
            else
                items[i].glow:Hide()
                items[i].core:Hide()
            end
        end
    end

    function api:Update(dt, fw, windPhase, items, count)
        if S.showFade < 1.0 then
            S.showFade = math.min(1.0, S.showFade + dt / 0.25)
            root:SetAlpha(S.showFade)
        end
        if S.gustTimer > 0 then
            S.gustTimer = S.gustTimer - dt
            S.gustPower = math.sin((1 - math.max(0, S.gustTimer / S.gustDur)) * math.pi) * S.gustPeak
        else
            S.gustPower = 0
            S.gustCooldown = S.gustCooldown - dt
            if S.gustCooldown <= 0 then
                S.gustDur = 1.6 + math.random() * 1.0
                S.gustPeak = 0.45 + math.random() * 0.55
                S.gustTimer = S.gustDur
                S.gustCooldown = 3.6 + math.random() * 3.5
            end
        end

        RebuildSand(fw)

        -- Animate Hybrid Summer 1 x Summer 2 Palms (sweeping 6-frond arches + Stardew dark-green pixel outlines!)
        for _, pt in ipairs(palms) do
            local sp = pt.spec
            if sp.wideOnly and fw < 330 then
                pt.frame:Hide()
            else
                pt.frame:Show()
                local sc = sp.scale
                local baseX = (sp.side == "right") and (padX + fw + sp.offX) or (padX + sp.offX)
                local sway = (math.sin(windPhase * 1.4 + sp.seed) * 0.9 + S.gustPower * 2.5) * sc
                for i, seg in ipairs(pt.trunk) do
                    local bend = ((i - 1) / math.max(1, #pt.trunk - 1)) * sway
                    seg.out:ClearAllPoints()
                    seg.out:SetPoint("BOTTOM", pt.frame, "BOTTOMLEFT", baseX + seg.dx + bend, seg.dy - 1)
                    seg.fill:ClearAllPoints()
                    seg.fill:SetPoint("BOTTOM", pt.frame, "BOTTOMLEFT", baseX + seg.dx + bend, seg.dy)
                end
                local crownX = baseX + pt.crownLeanX + sway
                local crownY = pt.crownH
                pt.c1o:ClearAllPoints(); pt.c1o:SetPoint("CENTER", pt.frame, "BOTTOMLEFT", crownX - 2 * sc, crownY - 2)
                pt.c1:ClearAllPoints(); pt.c1:SetPoint("CENTER", pt.frame, "BOTTOMLEFT", crownX - 2 * sc, crownY - 2)
                pt.c2o:ClearAllPoints(); pt.c2o:SetPoint("CENTER", pt.frame, "BOTTOMLEFT", crownX + 2 * sc, crownY - 3)
                pt.c2:ClearAllPoints(); pt.c2:SetPoint("CENTER", pt.frame, "BOTTOMLEFT", crownX + 2 * sc, crownY - 3)

                for _, fr in ipairs(pt.fronds) do
                    local fd = fr.def
                    local flutterY = (math.sin(windPhase * 2.5 + fd.phase + sp.seed) * 1.5 + math.sin(windPhase * 6.8 + fd.phase + sp.seed) * (0.9 + S.gustPower * 2.6)) *
                    sc
                    local windPushX = S.gustPower * 5.2 * sc
                    local windLiftY = S.gustPower * ((fd.dir == -1) and 3.4 or -2.0) * sc
                    for k = 1, #fr.segs do
                        local frac = k / #fr.segs
                        local fx = crownX + (fd.dir * fd.reach * sc * frac) + (windPushX * frac * frac)
                        local fy = crownY + (fd.arch * sc * frac) - (fd.droop * sc * frac * frac) +
                        ((flutterY + windLiftY) * frac * frac)
                        local seg = fr.segs[k]
                        local lx = fx + (S.gustPower * 1.6 * frac)
                        seg.stemOut:ClearAllPoints(); seg.stemOut:SetPoint("CENTER", pt.frame, "BOTTOMLEFT", fx, fy)
                        seg.stem:ClearAllPoints(); seg.stem:SetPoint("CENTER", pt.frame, "BOTTOMLEFT", fx, fy)
                        seg.leafOut:ClearAllPoints(); seg.leafOut:SetPoint("TOP", pt.frame, "BOTTOMLEFT", lx, fy + 1)
                        seg.leaf:ClearAllPoints(); seg.leaf:SetPoint("TOP", pt.frame, "BOTTOMLEFT", lx, fy)
                    end
                end
            end
        end

        -- Clickless Mouse-Kickable Outlined Beach Ball!
        local minBallX = padX + ((fw >= 330) and 48 or 14)
        local maxBallX = math.max(minBallX + 30, padX + fw - 64)
        if S.kickCd > 0 then S.kickCd = S.kickCd - dt end
        if GetCursorPosition and root.GetLeft and root.GetBottom then
            local sc = root:GetEffectiveScale() or 1
            local cx, cy = GetCursorPosition()
            local mx = (cx / sc) - (root:GetLeft() or 0)
            local my = (cy / sc) - (root:GetBottom() or 0)
            local mvx = S.prevMX and ((mx - S.prevMX) / math.max(0.008, dt)) or 0
            local mvy = S.prevMY and ((my - S.prevMY) / math.max(0.008, dt)) or 0
            S.prevMX, S.prevMY = mx, my
            local dx, dy = S.ballX - mx, (S.ballY + 9) - my
            local dSq = dx * dx + dy * dy
            if dSq < 225 and S.kickCd <= 0 then
                local dist = math.max(1, math.sqrt(dSq))
                S.ballVx = math.max(-160, math.min(160, (dx / dist) * 45 + math.max(-180, math.min(180, mvx * 0.45))))
                S.ballVy = math.min(155, math.max(48, (dy / dist) * 40 + math.max(0, math.min(160, mvy * 0.45))))
                S.kickCd = 0.14
            end
        end
        if S.ballY <= 0.1 and S.ballVy <= 0 then
            S.ballY, S.ballVy = 0, 0
            S.ballVx = S.ballVx * (0.93 ^ (dt * 60))
            if math.abs(S.ballVx) < 1.2 then S.ballVx = 0 end
        else
            S.ballVy = S.ballVy - 185 * dt
            S.ballY = S.ballY + S.ballVy * dt
            if S.ballY < 0 then
                S.ballY = 0
                S.ballVy = (math.abs(S.ballVy) > 22) and (-S.ballVy * 0.56) or 0
            elseif S.ballY > stripH - 18 then
                S.ballY = stripH - 18
                S.ballVy = -math.abs(S.ballVy) * 0.5
            end
        end
        S.ballX = S.ballX + S.ballVx * dt
        if S.ballX < minBallX then
            S.ballX = minBallX; S.ballVx = math.abs(S.ballVx) * 0.72
        elseif S.ballX > maxBallX then
            S.ballX = maxBallX; S.ballVx = -math.abs(S.ballVx) * 0.72
        end
        S.ballRot = S.ballRot + S.ballVx * dt * 0.14
        UpdateBallColors(math.floor(S.ballRot))
        ballF:ClearAllPoints()
        ballF:SetPoint("BOTTOM", root, "BOTTOMLEFT", S.ballX, 5 + S.ballY)

        -- Steady slow fluffy white clouds
        local cMinX, cMaxX = padX - 10, padX + fw + 10
        for _, cl in ipairs(clouds) do
            if cl.wideOnly and fw < 330 then
                cl.frame:Hide()
            else
                cl.frame:Show()
                cl.x = cl.x + cl.vx * dt
                if cl.x > cMaxX then
                    cl.x = cMinX
                    cl.y = math.max(58, stripH - 32 + math.random() * 18)
                end
                local ca = math.min(math.min(1, math.max(0, (cl.x - cMinX) / 34)),
                    math.min(1, math.max(0, (cMaxX - cl.x) / 34)))
                cl.frame:SetAlpha(ca)
                cl.frame:ClearAllPoints()
                cl.frame:SetPoint("CENTER", cloudF, "BOTTOMLEFT", cl.x, cl.y)
            end
        end

        -- Subtle sunlit dust motes
        local moteCap = math.min(count, 14)
        for i = 1, moteCap do
            local p = items[i]
            p.age = p.age + dt
            if p.age >= p.life then
                SpawnSunMote(p, fw, false)
            else
                p.x = p.x + (p.vx + S.gustPower * 18) * dt
                p.y = p.y + (p.vy + math.sin(p.age * p.freq + p.phase) * 3) * dt
                p.core:ClearAllPoints()
                p.core:SetPoint("CENTER", host, "BOTTOMLEFT", p.x, p.y)
                p.core:SetVertexColor(p.r, p.g, p.b, math.sin((p.age / p.life) * math.pi) * 0.55)
            end
        end
    end

    return api
end

-- ============================================================================
-- Summer Night Builder (Jun-Aug, 20:00-05:59):
-- Moonlit twilight grass strip + swaying PX=2 cattail reeds (gyekeny) +
-- Pixel Fireflies with 5-layer smooth radial gradient fade-out glow (matching
-- the Halloween candle bloom!), sparkling dust trails & clickless mouse swirl!
-- ============================================================================
local function CreateSummerNightFireflies(host, targetFrame, padX, stripH, SpawnTrail)
    local PX = 2
    local MAX_FLIES = 18
    local S = {
        lastW = 0,
        showFade = 1.0,
        prevMX = nil,
        prevMY = nil,
    }

    local root = CreateFrame("Frame", nil, host)
    root:SetAllPoints(host)
    root:Hide()

    local grassF = CreateFrame("Frame", nil, root)
    grassF:SetAllPoints(root)
    grassF:SetFrameLevel((root:GetFrameLevel() or 14) + 1)

    local reedF = CreateFrame("Frame", nil, root)
    reedF:SetAllPoints(root)
    reedF:SetFrameLevel((root:GetFrameLevel() or 14) + 2)

    local flyF = CreateFrame("Frame", nil, root)
    flyF:SetAllPoints(root)
    flyF:SetFrameLevel((root:GetFrameLevel() or 14) + 3)

    -- 1. Taller 10px Layered Moonlit Pond + Lush Sloped Reedbanks + Floating Lily Pads (PX = 2)
    local bankCols, bankMids, bankTips, bankCaps = {}, {}, {}, {}
    local LILY_SPECS = {
        { frac = 0.23, w = 14, flower = true,  seed = 0.4 },
        { frac = 0.64, w = 10, flower = false, seed = 2.1 },
        { frac = 0.80, w = 12, flower = true,  seed = 4.3 },
    }
    local lilyPads = {}
    for idx, ls in ipairs(LILY_SPECS) do
        local pf = CreateFrame("Frame", nil, grassF)
        pf:SetSize(ls.w + 4, 14)
        pf:SetFrameLevel((grassF:GetFrameLevel() or 15) + 1)
        local padShad = MakePixelTex(pf, ls.w + 2, 2, 0.03, 0.09, 0.14, 0.90, "ARTWORK")
        padShad:SetPoint("BOTTOM", pf, "BOTTOM", 0, 0)
        local padBase = MakePixelTex(pf, ls.w, 2, 0.15, 0.42, 0.26, 0.98, "ARTWORK")
        padBase:SetPoint("BOTTOM", pf, "BOTTOM", 0, 2)
        local padTop = MakePixelTex(pf, ls.w - 4, 2, 0.25, 0.56, 0.34, 0.96, "OVERLAY")
        padTop:SetPoint("BOTTOM", pf, "BOTTOM", 0, 4)
        local flOuter, flInner, flCore
        if ls.flower then
            flOuter = MakePixelTex(pf, 6, 2, 0.88, 0.52, 0.68, 0.96, "OVERLAY")
            flOuter:SetPoint("BOTTOM", pf, "BOTTOM", 0, 6)
            flInner = MakePixelTex(pf, 4, 2, 0.98, 0.78, 0.86, 0.98, "OVERLAY")
            flInner:SetDrawLayer("OVERLAY", 1)
            flInner:SetPoint("BOTTOM", pf, "BOTTOM", 0, 8)
            flCore = MakePixelTex(pf, 2, 2, 1.00, 0.94, 0.62, 1.00, "OVERLAY")
            flCore:SetDrawLayer("OVERLAY", 2)
            flCore:SetPoint("BOTTOM", pf, "BOTTOM", 0, 6)
        end
        lilyPads[idx] = { frame = pf, spec = ls, flOuter = flOuter, flInner = flInner, flCore = flCore }
    end

    -- Stationary breathing moonlight water glints (gentle in-place shimmer & vertical depth twinkle, NO conveyor scrolling!)
    local RIPPLE_SPECS = {
        { frac = 0.14, y = 9, baseW = 6,  freq = 1.6, phase = 0.4, aMax = 0.42 },
        { frac = 0.36, y = 7, baseW = 8,  freq = 1.2, phase = 1.7, aMax = 0.38 },
        { frac = 0.48, y = 9, baseW = 10, freq = 1.4, phase = 2.9, aMax = 0.48 },
        { frac = 0.49, y = 5, baseW = 6,  freq = 1.9, phase = 0.9, aMax = 0.32 },
        { frac = 0.51, y = 3, baseW = 4,  freq = 1.5, phase = 4.1, aMax = 0.24 },
        { frac = 0.72, y = 8, baseW = 8,  freq = 1.3, phase = 3.5, aMax = 0.36 },
        { frac = 0.88, y = 6, baseW = 6,  freq = 1.8, phase = 5.2, aMax = 0.34 },
    }
    local ripples = {}
    for i, rs in ipairs(RIPPLE_SPECS) do
        local rt = MakePixelTex(grassF, rs.baseW, 1.5, 0.54, 0.82, 1.00, 0.40, "OVERLAY")
        rt:SetBlendMode("ADD")
        rt:Hide()
        ripples[i] = { tex = rt, spec = rs }
    end

    local function RebuildMeadow(fw)
        local rw = math.max(120, math.floor(fw + 0.5))
        if rw == S.lastW then return end
        S.lastW        = rw
        local numBins  = math.floor((rw - 2) / PX)
        local bankBins = math.max(18, math.min(28, math.floor(numBins * 0.24)))
        S.pondLeft     = padX + 1 + bankBins * PX
        S.pondRight    = padX + 1 + (numBins - bankBins) * PX

        for i = 1, numBins do
            local distL = i - 1
            local distR = numBins - i
            local isBank = (distL < bankBins) or (distR < bankBins)

            local col = bankCols[i]
            if not col then
                col = MakePixelTex(grassF, PX, 4, 0.05, 0.16, 0.13, 0.98, "ARTWORK")
                bankCols[i] = col
            end
            local mid = bankMids[i]
            if not mid then
                mid = MakePixelTex(grassF, PX, 4, 0.07, 0.16, 0.33, 0.97, "ARTWORK")
                bankMids[i] = mid
            end
            local tip = bankTips[i]
            if not tip then
                tip = MakePixelTex(grassF, PX, 2, 0.14, 0.34, 0.24, 0.96, "OVERLAY")
                bankTips[i] = tip
            end
            local cap = bankCaps[i]
            if not cap then
                cap = MakePixelTex(grassF, PX, 2, 0.21, 0.46, 0.31, 0.94, "OVERLAY")
                bankCaps[i] = cap
            end

            local bx = padX + 1 + (i - 1) * PX
            if isBank then
                local bankDist = (distL < bankBins) and distL or distR
                local innerDist = bankBins - bankDist -- 1 at water's edge, growing inward
                local tOuter = (bankDist < 4) and math.sin((bankDist / 4) * (math.pi * 0.5)) or 1.0
                local tInner = (innerDist < 7) and (0.45 + 0.55 * (innerDist / 7)) or 1.0
                local tuft = ((i % 2 == 0) and 2 or 0) + ((i % 3 == 0) and 2 or 0) + ((i % 5 == 0) and 2 or 0)
                local gh = math.max(6, math.floor(((10 + tuft) * tOuter * tInner) / 2 + 0.5) * 2)
                -- Gentle shoreline slope right where grass meets the 10px pond
                if innerDist <= 2 then gh = math.min(gh, 6 + innerDist * 2) end

                col:ClearAllPoints()
                col:SetPoint("BOTTOMLEFT", grassF, "BOTTOMLEFT", bx, 1)
                col:SetSize(PX, gh)
                col:SetVertexColor(0.05, 0.16, 0.13, 0.98)
                col:Show()

                mid:Hide()

                tip:ClearAllPoints()
                tip:SetPoint("BOTTOMLEFT", grassF, "BOTTOMLEFT", bx, 1 + gh)
                tip:SetSize(PX, 2)
                tip:SetVertexColor(0.14, 0.34, 0.24, 0.96)
                tip:Show()

                if (i % 2 == 0) and innerDist > 2 and tOuter > 0.5 then
                    cap:ClearAllPoints()
                    cap:SetPoint("BOTTOMLEFT", grassF, "BOTTOMLEFT", bx, 3 + gh)
                    cap:Show()
                else
                    cap:Hide()
                end
            else
                -- Taller 10px layered moonlit night pond: deep abyss (4px) + indigo body (4px) + moonlit surface (2px)
                col:ClearAllPoints()
                col:SetPoint("BOTTOMLEFT", grassF, "BOTTOMLEFT", bx, 1)
                col:SetSize(PX, 4)
                col:SetVertexColor(0.04, 0.09, 0.20, 0.97)
                col:Show()

                mid:ClearAllPoints()
                mid:SetPoint("BOTTOMLEFT", grassF, "BOTTOMLEFT", bx, 5)
                mid:SetSize(PX, 4)
                mid:SetVertexColor(0.07, 0.16, 0.33, 0.96)
                mid:Show()

                tip:ClearAllPoints()
                tip:SetPoint("BOTTOMLEFT", grassF, "BOTTOMLEFT", bx, 9)
                tip:SetSize(PX, 2)
                tip:SetVertexColor(0.13, 0.30, 0.52, 0.95)
                tip:Show()

                cap:Hide()
            end
        end
        for i = numBins + 1, #bankCols do
            bankCols[i]:Hide()
            if bankMids[i] then bankMids[i]:Hide() end
            if bankTips[i] then bankTips[i]:Hide() end
            if bankCaps[i] then bankCaps[i]:Hide() end
        end
    end

    -- 2. Natural Asymmetric Cattail Reedbeds (Left: 2 cattails + 6 blades, Right: 3 cattails + 5 blades)
    --    Leaning cattail heads are built from 4 stepped slices so they tilt naturally along the stem curve!
    local REED_SPECS = {
        -- Left bank (2 naturally tilted cattails + 6 varied arching reed blades)
        { side = "left",  offX = 9,   h = 19, hasCat = false, lean = -1.25, seed = 0.2 },
        { side = "left",  offX = 14,  h = 25, hasCat = false, lean = -0.85, seed = 0.7 },
        { side = "left",  offX = 19,  h = 31, hasCat = true,  lean = -0.75, seed = 1.3 },
        { side = "left",  offX = 24,  h = 21, hasCat = false, lean = -0.25, seed = 1.9 },
        { side = "left",  offX = 28,  h = 24, hasCat = false, lean = 0.30,  seed = 2.6 },
        { side = "left",  offX = 32,  h = 36, hasCat = true,  lean = 0.55,  seed = 3.2 },
        { side = "left",  offX = 38,  h = 23, hasCat = false, lean = 0.95,  seed = 3.8 },
        { side = "left",  offX = 44,  h = 17, hasCat = false, lean = 1.25,  seed = 4.4 },
        -- Right bank (3 staggered cattails + 5 arching blades — organic & asymmetric!)
        { side = "right", offX = -9,  h = 21, hasCat = false, lean = 1.25,  seed = 4.9 },
        { side = "right", offX = -15, h = 28, hasCat = true,  lean = 0.85,  seed = 5.4 },
        { side = "right", offX = -21, h = 24, hasCat = false, lean = 0.35,  seed = 0.5 },
        { side = "right", offX = -26, h = 37, hasCat = true,  lean = -0.10, seed = 1.2 },
        { side = "right", offX = -32, h = 26, hasCat = false, lean = -0.65, seed = 2.1 },
        { side = "right", offX = -37, h = 23, hasCat = true,  lean = -0.95, seed = 2.9 },
        { side = "right", offX = -42, h = 20, hasCat = false, lean = -1.10, seed = 3.6 },
        { side = "right", offX = -46, h = 16, hasCat = false, lean = -1.28, seed = 4.2 },
    }
    local reeds = {}
    for idx, sp in ipairs(REED_SPECS) do
        local rf = CreateFrame("Frame", nil, reedF)
        rf:SetAllPoints(reedF)
        local segCount = math.max(5, math.floor(sp.h / 3))
        local segs = {}
        for k = 1, segCount do
            local frac = (k - 1) / math.max(1, segCount - 1)
            local out  = MakePixelTex(rf, 4, 4, 0.03, 0.09, 0.08, 0.86, "ARTWORK")
            local st   = MakePixelTex(rf, 2, 4,
                0.08 + frac * 0.13,
                0.24 + frac * 0.28,
                0.16 + frac * 0.16, 0.98, "ARTWORK")
            st:SetDrawLayer("ARTWORK", 2)
            segs[k] = { out = out, tex = st, dy = 8 + (k - 1) * 3, dx = sp.lean * (frac * frac) * 6.0 }
        end
        local catSlices, catTip1, catTip2, bladeTip1, bladeTip2
        local tiltStep = (sp.lean >= 0.45) and 1 or ((sp.lean <= -0.45) and -1 or 0)
        if sp.hasCat then
            catSlices = {}
            for s = 1, 4 do
                local outS = MakePixelTex(rf, 6, 4, 0.14, 0.07, 0.05, 0.98, "ARTWORK")
                outS:SetDrawLayer("ARTWORK", 3)
                local bodyS = MakePixelTex(rf, 4, 2, 0.42, 0.22, 0.12, 0.99, "OVERLAY")
                local hiS = nil
                if s == 2 or s == 3 then
                    hiS = MakePixelTex(rf, 2, 2, 0.56, 0.32, 0.17, 0.96, "OVERLAY")
                    hiS:SetDrawLayer("OVERLAY", 1)
                end
                catSlices[s] = { out = outS, body = bodyS, hi = hiS, idx = s - 1 }
            end
            catTip1 = MakePixelTex(rf, 2, 2, 0.22, 0.46, 0.30, 0.96, "OVERLAY")
            catTip2 = MakePixelTex(rf, 2, 2, 0.20, 0.42, 0.28, 0.92, "OVERLAY")
        else
            bladeTip1 = MakePixelTex(rf, 2, 2, 0.25, 0.54, 0.34, 0.96, "OVERLAY")
            bladeTip2 = MakePixelTex(rf, 2, 2, 0.20, 0.44, 0.28, 0.92, "OVERLAY")
        end
        reeds[idx] = {
            spec = sp,
            frame = rf,
            segs = segs,
            tiltStep = tiltStep,
            catSlices = catSlices,
            catTip1 = catTip1,
            catTip2 = catTip2,
            bladeTip1 = bladeTip1,
            bladeTip2 = bladeTip2,
            topH = 8 + segCount * 3,
            topDx = sp.lean * 6.0,
        }
    end

    -- 3. Pixel-Art Fireflies with 7-Layer Smooth Radial Gradient Fade-Out Glow (matching Halloween Candle bloom!)
    local FLY_HALO_LAYERS = {
        { sz = 32, a = 0.011 },
        { sz = 26, a = 0.015 },
        { sz = 20, a = 0.021 },
        { sz = 15, a = 0.029 },
        { sz = 11, a = 0.039 },
        { sz = 8,  a = 0.052 },
        { sz = 5,  a = 0.066 },
    }
    local flies = {}
    for i = 1, MAX_FLIES do
        local rings = {}
        for rIdx, hl in ipairs(FLY_HALO_LAYERS) do
            local ring = flyF:CreateTexture(nil, "BACKGROUND", nil, -6)
            ring:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
            ring:SetBlendMode("ADD")
            ring:SetSize(hl.sz, hl.sz)
            ring:Hide()
            rings[rIdx] = { tex = ring, sz = hl.sz, a = hl.a }
        end
        -- Tiny dark silhouette body + fluttering pixel wing glint beside the glowing golden lantern pixel!
        local body = MakePixelTex(flyF, 2, 2, 0.12, 0.14, 0.16, 0.85, "ARTWORK")
        body:Hide()
        local wing = MakePixelTex(flyF, 2, 1, 0.72, 0.84, 0.90, 0.55, "ARTWORK")
        wing:Hide()
        -- Crisp 2x2 glowing firefly lantern core strictly on OVERLAY (+5)
        local core = MakePixelTex(flyF, 2, 2, 1.0, 0.98, 0.82, 1.0, "OVERLAY")
        core:SetDrawLayer("OVERLAY", 5)
        core:Hide()
        -- Soft warm reflection shimmer on the moonlit pond directly beneath low-flying fireflies!
        local refl = MakePixelTex(grassF, 6, 1.5, 0.92, 1.00, 0.45, 0.0, "OVERLAY")
        refl:SetBlendMode("ADD")
        refl:Hide()

        flies[i] = {
            rings = rings,
            body = body,
            wing = wing,
            core = core,
            refl = refl,
            x = 80,
            y = 24,
            vx = 0,
            vy = 0,
            r = 0.92,
            g = 1.00,
            b = 0.42,
            phase = 0,
            freq = 1.0,
            sway = 10,
            pulseFreq = 1.4,
            age = 0,
            life = 7.0,
            trailAcc = 0,
            flare = 0,
        }
    end

    local function SpawnFly(fl, fw, randomAge)
        local col = FIREFLY_COLORS[math.random(1, #FIREFLY_COLORS)]
        fl.r, fl.g, fl.b = col[1], col[2], col[3]
        fl.x = padX + 10 + math.random() * math.max(20, fw - 20)
        fl.y = 8 + math.random() * math.max(20, stripH - 22)
        fl.vx = -7 + math.random() * 14
        fl.vy = -3.5 + math.random() * 7
        fl.phase = math.random() * math.pi * 2
        fl.freq = 0.75 + math.random() * 0.9
        fl.sway = 9 + math.random() * 11
        fl.pulseFreq = 0.85 + math.random() * 1.1
        fl.life = 6.0 + math.random() * 5.0
        fl.age = randomAge and (math.random() * fl.life) or 0
        fl.trailAcc = 0
        fl.flare = 0
    end

    local api = {}
    function api:Hide()
        root:Hide()
        for i = 1, MAX_FLIES do
            local fl = flies[i]
            fl.body:Hide(); fl.wing:Hide(); fl.core:Hide(); fl.refl:Hide()
            for _, hr in ipairs(fl.rings) do hr.tex:Hide() end
        end
    end

    function api:Show(fw, items, count)
        root:Show()
        S.lastW = 0
        S.showFade = 0.0
        S.prevMX, S.prevMY = nil, nil
        root:SetAlpha(0.0)
        RebuildMeadow(fw)
        for i = 1, count do
            items[i].glow:Hide()
            items[i].core:Hide()
        end
        for i = 1, MAX_FLIES do
            SpawnFly(flies[i], fw, true)
        end
    end

    function api:Update(dt, fw, windPhase)
        if S.showFade < 1.0 then
            S.showFade = math.min(1.0, S.showFade + dt / 0.28)
            root:SetAlpha(S.showFade)
        end
        RebuildMeadow(fw)

        -- Gently bob lily pads & animate stationary breathing moonlit water glints across the taller pond!
        local pLeft = S.pondLeft or (padX + 44)
        local pRight = S.pondRight or (padX + fw - 44)
        local pSpan = math.max(24, pRight - pLeft)
        for _, lp in ipairs(lilyPads) do
            local ls = lp.spec
            local lx = pLeft + ls.frac * pSpan
            if lx > pLeft + 8 and lx < pRight - 8 then
                local bob = (math.sin(windPhase * 1.4 + ls.seed) > 0.35) and 1 or 0
                lp.frame:ClearAllPoints()
                lp.frame:SetPoint("BOTTOM", grassF, "BOTTOMLEFT", lx, 7 + bob)
                lp.frame:Show()
            else
                lp.frame:Hide()
            end
        end
        for _, rp in ipairs(ripples) do
            local rs = rp.spec
            local wave = math.sin(windPhase * rs.freq + rs.phase)
            local breath = 0.5 + 0.5 * math.sin(windPhase * (rs.freq * 0.72) + rs.phase * 1.6)
            local rx = pLeft + rs.frac * pSpan + wave * 2.2
            local rw = math.max(2, rs.baseW + wave * 2.4)
            if rx - rw * 0.5 > pLeft + 2 and rx + rw * 0.5 < pRight - 2 then
                rp.tex:SetSize(rw, 1.5)
                rp.tex:ClearAllPoints()
                rp.tex:SetPoint("CENTER", grassF, "BOTTOMLEFT", rx, rs.y)
                rp.tex:SetVertexColor(0.54, 0.82, 1.00, rs.aMax * (0.18 + 0.82 * breath * breath) * S.showFade)
                rp.tex:Show()
            else
                rp.tex:Hide()
            end
        end

        -- Gently sway asymmetric reedbeds & tilted stepped cattail heads in the warm night breeze
        for _, rd in ipairs(reeds) do
            local sp = rd.spec
            local baseX = (sp.side == "left") and (padX + sp.offX) or (padX + fw + sp.offX)
            local sway = math.sin(windPhase * 1.15 + sp.seed) * 2.2
            for k, seg in ipairs(rd.segs) do
                local bend = ((k - 1) / math.max(1, #rd.segs - 1)) * sway
                local sx = baseX + seg.dx + bend
                seg.out:ClearAllPoints()
                seg.out:SetPoint("BOTTOM", rd.frame, "BOTTOMLEFT", sx, seg.dy)
                seg.tex:ClearAllPoints()
                seg.tex:SetPoint("BOTTOM", rd.frame, "BOTTOMLEFT", sx, seg.dy)
            end
            local tx = baseX + rd.topDx + sway
            local ty = rd.topH - 1
            if rd.catSlices then
                local ts = rd.tiltStep
                for _, sl in ipairs(rd.catSlices) do
                    local sx = tx + sl.idx * ts
                    local sy = ty + sl.idx * 2
                    sl.out:ClearAllPoints(); sl.out:SetPoint("BOTTOM", rd.frame, "BOTTOMLEFT", sx, sy - 1)
                    sl.body:ClearAllPoints(); sl.body:SetPoint("BOTTOM", rd.frame, "BOTTOMLEFT", sx, sy)
                    if sl.hi then
                        sl.hi:ClearAllPoints()
                        sl.hi:SetPoint("BOTTOM", rd.frame, "BOTTOMLEFT", sx - 1, sy)
                    end
                end
                rd.catTip1:ClearAllPoints()
                rd.catTip1:SetPoint("BOTTOM", rd.frame, "BOTTOMLEFT", tx + 4 * ts, ty + 8)
                rd.catTip2:ClearAllPoints()
                rd.catTip2:SetPoint("BOTTOM", rd.frame, "BOTTOMLEFT", tx + 5 * ts, ty + 10)
            else
                local tipSign = (sp.lean >= 0) and 1 or -1
                rd.bladeTip1:ClearAllPoints()
                rd.bladeTip1:SetPoint("BOTTOM", rd.frame, "BOTTOMLEFT", tx + tipSign * 2, ty)
                rd.bladeTip2:ClearAllPoints()
                rd.bladeTip2:SetPoint("BOTTOM", rd.frame, "BOTTOMLEFT", tx + tipSign * 4, ty - 2)
            end
        end

        -- Clickless cursor swirl detection!
        local mx, my, mvx, mvy = nil, nil, 0, 0
        if GetCursorPosition and root.GetLeft and root.GetBottom then
            local sc = root:GetEffectiveScale() or 1
            local cx, cy = GetCursorPosition()
            mx = (cx / sc) - (root:GetLeft() or 0)
            my = (cy / sc) - (root:GetBottom() or 0)
            mvx = S.prevMX and ((mx - S.prevMX) / math.max(0.008, dt)) or 0
            mvy = S.prevMY and ((my - S.prevMY) / math.max(0.008, dt)) or 0
            S.prevMX, S.prevMY = mx, my
        end
        local mSpd = math.sqrt(mvx * mvx + mvy * mvy)

        local hostW = fw + padX * 2
        local activeFlies = (fw >= 330) and MAX_FLIES or 11
        for i = 1, MAX_FLIES do
            local fl = flies[i]
            if i > activeFlies then
                fl.body:Hide(); fl.wing:Hide(); fl.core:Hide(); fl.refl:Hide()
                for _, hr in ipairs(fl.rings) do hr.tex:Hide() end
            else
                fl.age = fl.age + dt
                if fl.age >= fl.life then
                    SpawnFly(fl, fw, false)
                end
                fl.phase = fl.phase + dt * fl.freq
                if fl.flare > 0 then fl.flare = math.max(0, fl.flare - dt * 1.6) end

                -- Gentle mouse breeze swirl: brushing through fireflies flares them up & swirls golden stardust!
                if mx and my and mSpd > 16 then
                    local dx, dy = fl.x - mx, fl.y - my
                    local dSq = dx * dx + dy * dy
                    if dSq < 784 then -- 28px swirl radius
                        fl.vx = math.max(-68, math.min(68, fl.vx + mvx * 0.18 + (dx * 0.9)))
                        fl.vy = math.max(-44, math.min(44, fl.vy + mvy * 0.18 + (dy * 0.7)))
                        fl.flare = 1.0
                    end
                end
                -- Smoothly damp excited velocity back to gentle summer-night drift
                fl.vx = fl.vx * (0.97 ^ (dt * 60))
                fl.vy = fl.vy * (0.97 ^ (dt * 60))

                local moveVx = fl.vx + math.cos(fl.phase) * fl.sway
                local moveVy = fl.vy + math.sin(fl.phase * 1.35) * (fl.sway * 0.55)
                fl.x = fl.x + moveVx * dt
                fl.y = fl.y + moveVy * dt

                if fl.x < 10 then
                    fl.x = 10; fl.vx = math.abs(fl.vx) + 4
                elseif fl.x > hostW - 10 then
                    fl.x = hostW - 10; fl.vx = -math.abs(fl.vx) - 4
                end
                if fl.y < 12 then
                    fl.y = 12; fl.vy = math.abs(fl.vy) + 3
                elseif fl.y > stripH - 12 then
                    fl.y = stripH - 12; fl.vy = -math.abs(fl.vy) - 3
                end

                local u = fl.age / fl.life
                local env = (u < 0.18) and (u / 0.18) or ((u > 0.78) and ((1 - u) / 0.22) or 1.0)
                local pulse = 0.18 + 0.82 * ((0.5 + 0.5 * math.sin(fl.age * fl.pulseFreq * math.pi + i)) ^ 1.4)
                local a = math.min(1.0, env * (pulse + fl.flare * 0.55)) * S.showFade

                -- Delicate 1px golden stardust trail when glowing brightly or swirled!
                if a > 0.50 then
                    fl.trailAcc = fl.trailAcc + dt
                    local rate = (fl.flare > 0.2) and 0.055 or 0.15
                    if fl.trailAcc >= rate then
                        fl.trailAcc = 0
                        SpawnTrail(fl.x, fl.y, fl.r, fl.g, fl.b, a * 0.65, 0.55, -5, -moveVx * 0.15)
                    end
                end

                local bodyDx = (moveVx >= 0) and -2 or 2
                fl.body:ClearAllPoints()
                fl.body:SetPoint("CENTER", flyF, "BOTTOMLEFT", fl.x + bodyDx, fl.y + 1)
                fl.body:SetVertexColor(0.12, 0.15, 0.18, env * 0.78 * S.showFade)
                fl.body:Show()

                -- Subtle fluttering 1px pixel wing glint above the firefly body
                local flapY = (math.sin(fl.age * 26 + i * 2.1) > 0) and 2.5 or 1.5
                fl.wing:ClearAllPoints()
                fl.wing:SetPoint("CENTER", flyF, "BOTTOMLEFT", fl.x + bodyDx, fl.y + flapY)
                fl.wing:SetVertexColor(0.76, 0.88, 0.95, env * (0.28 + a * 0.35) * S.showFade)
                fl.wing:Show()

                fl.core:ClearAllPoints()
                fl.core:SetPoint("CENTER", flyF, "BOTTOMLEFT", fl.x, fl.y)
                fl.core:SetVertexColor(
                    math.min(1, 0.60 + fl.r * 0.40),
                    math.min(1, 0.65 + fl.g * 0.35),
                    math.min(1, 0.45 + fl.b * 0.45),
                    math.min(1, a * 1.05)
                )
                fl.core:Show()

                -- Silky 7-layer radial gradient fade-out glow strictly behind the firefly!
                local szScale = 0.85 + a * 0.35 + fl.flare * 0.25
                for _, hr in ipairs(fl.rings) do
                    hr.tex:ClearAllPoints()
                    hr.tex:SetPoint("CENTER", flyF, "BOTTOMLEFT", fl.x, fl.y)
                    hr.tex:SetSize(hr.sz * szScale, hr.sz * szScale)
                    hr.tex:SetVertexColor(fl.r, fl.g, fl.b, hr.a * a * (1.0 + fl.flare * 0.5))
                    hr.tex:Show()
                end

                -- Shimmering warm firefly reflection on the dark pond water directly underneath!
                if fl.x > pLeft + 4 and fl.x < pRight - 4 and fl.y < 52 and a > 0.15 then
                    local hFade = 1 - ((fl.y - 12) / 40)
                    local rWave = math.sin(windPhase * 3.1 + i * 1.9)
                    local ry = math.max(2, math.min(9, 10 - (fl.y - 12) * 0.20))
                    fl.refl:SetSize(4 + hFade * 4 + rWave * 1.5, 1.5)
                    fl.refl:ClearAllPoints()
                    fl.refl:SetPoint("CENTER", grassF, "BOTTOMLEFT", fl.x + rWave * 1.2, ry)
                    fl.refl:SetVertexColor(fl.r, fl.g, fl.b, a * hFade * 0.42 * S.showFade)
                    fl.refl:Show()
                else
                    fl.refl:Hide()
                end
            end
        end
    end

    return api
end

-- ============================================================================
-- Spring Day V2 Test Builder (/vf season springday2):
-- Wind-rippled lush spring grass meadow (PX = 2) + swaying wildflowers
-- (daisy, crimson tulip, golden buttercup, lavender violet) + interactive
-- pixel bumblebees & colorful butterflies that visit flowers and dart away
-- when disturbed by the mouse cursor + floating dandelion fluff!
-- ============================================================================
local function CreateSpringMeadowV2(host, targetFrame, padX, stripH, SpawnTrail)
    local PX = 2
    local S = {
        lastW = 0,
        numBins = 0,
        showFade = 1.0,
        gustCooldown = 4.2,
        gustTimer = 0,
        gustDur = 1.6,
        gustPeak = 0.7,
        gustPower = 0,
        prevMX = nil, prevMY = nil,
    }

    local root = CreateFrame("Frame", nil, host)
    root:SetAllPoints(host)
    root:Hide()

    local grassF = CreateFrame("Frame", nil, root)
    grassF:SetAllPoints(root)
    grassF:SetFrameLevel((root:GetFrameLevel() or 14) + 1)

    local flowerF = CreateFrame("Frame", nil, root)
    flowerF:SetAllPoints(root)
    flowerF:SetFrameLevel((root:GetFrameLevel() or 14) + 2)

    local bugF = CreateFrame("Frame", nil, root)
    bugF:SetAllPoints(root)
    bugF:SetFrameLevel((root:GetFrameLevel() or 14) + 3)

    -- Shared sprite mirror helper (for left/right-facing bees!)
    local function MirrorMask(mask)
        local out = {}
        for r = 1, #mask do out[r] = string.reverse(mask[r]) end
        return out
    end

    -- 1. Full-Width Lush Wind-Rippled Spring Grass Meadow (PX = 2)
    local grassBins = {}
    local function RebuildGrass(fw)
        local rw = math.max(120, math.floor(fw + 0.5))
        if rw == S.lastW then return end
        S.lastW = rw
        local numBins = math.floor((rw - 2) / PX)
        S.numBins = numBins
        for i = 1, numBins do
            local edge = math.min(i - 1, numBins - i)
            local taper = (edge < 5) and math.sin((edge / 5) * (math.pi * 0.5)) or 1.0
            local tuft = ((i % 2 == 0) and 2 or 0) + ((i % 3 == 0) and 2 or 0) + ((i % 5 == 0) and 2 or 0)
            local gh = math.max(4, math.floor(((6 + tuft) * taper) / 2 + 0.5) * 2)
            local hasCap = ((i % 2 == 0) and edge > 3)
            local b = grassBins[i]
            if not b then
                local col = MakePixelTex(grassF, PX, 4, 0.15, 0.39, 0.14, 0.98, "ARTWORK")
                local tip = MakePixelTex(grassF, PX, 2, 0.30, 0.65, 0.20, 0.97, "OVERLAY")
                local cap = MakePixelTex(grassF, PX, 2, 0.48, 0.82, 0.28, 0.95, "OVERLAY")
                cap:SetDrawLayer("OVERLAY", 1)
                b = { col = col, tip = tip, cap = cap }
                grassBins[i] = b
            end
            b.bx = padX + 1 + (i - 1) * PX
            b.gh = gh
            b.hasCap = hasCap
            b.col:ClearAllPoints()
            b.col:SetPoint("BOTTOMLEFT", grassF, "BOTTOMLEFT", b.bx, 1)
            b.col:SetSize(PX, gh)
            b.col:Show()
            b.tip:Show()
            if hasCap then b.cap:Show() else b.cap:Hide() end
        end
        for i = numBins + 1, #grassBins do
            grassBins[i].col:Hide()
            grassBins[i].tip:Hide()
            grassBins[i].cap:Hide()
        end
    end

    -- 2. Handcrafted PX = 2 Spring Wildflowers (Daisy, Crimson Tulip, Golden Buttercup, Lavender)
    local FLOWER_PAL = {
        d = { 0.12, 0.26, 0.08 },
        g = { 0.24, 0.56, 0.18 },
        l = { 0.44, 0.78, 0.26 },
        w = { 0.98, 0.99, 1.00 },
        s = { 0.76, 0.84, 0.92 },
        y = { 1.00, 0.84, 0.16 },
        a = { 0.88, 0.56, 0.06 },
        r = { 0.94, 0.22, 0.28 },
        p = { 1.00, 0.54, 0.58 },
        k = { 0.48, 0.08, 0.14 },
        v = { 0.62, 0.44, 0.96 },
        b = { 0.86, 0.78, 1.00 },
        u = { 0.28, 0.16, 0.52 },
        o = { 1.00, 0.70, 0.10 },
        h = { 1.00, 0.95, 0.48 },
        n = { 0.48, 0.26, 0.04 },
    }
    local FLOWER_MASKS = {
        daisy = {
            "  w  ",
            " wsw ",
            "wsysw",
            " wsw ",
            "  w  ",
        },
        tulip = {
            " k k ",
            "kpprk",
            "kprrk",
            " krrk",
            "  dg ",
        },
        buttercup = {
            " nhn ",
            "nhohn",
            "noaon",
            " non ",
            "  g  ",
        },
        lavender = {
            "  u  ",
            " ubu ",
            "ubvbu",
            " uvu ",
            "  g  ",
        },
    }
    -- 11 organically clumped wildflowers (pairs & trios with varied heights; 6 on narrow bars, 11 on wide cards!)
    local FLOWER_SPECS = {
        { frac = 0.07, h = 19, kind = "tulip",     seed = 0.3, wideOnly = false },
        { frac = 0.12, h = 12, kind = "buttercup", seed = 1.1, wideOnly = true  },
        { frac = 0.17, h = 15, kind = "daisy",     seed = 1.9, wideOnly = false },
        { frac = 0.30, h = 21, kind = "lavender",  seed = 2.6, wideOnly = false },
        { frac = 0.35, h = 13, kind = "daisy",     seed = 3.2, wideOnly = true  },
        { frac = 0.51, h = 14, kind = "buttercup", seed = 3.9, wideOnly = false },
        { frac = 0.57, h = 20, kind = "tulip",     seed = 4.4, wideOnly = true  },
        { frac = 0.62, h = 12, kind = "lavender",  seed = 5.0, wideOnly = true  },
        { frac = 0.77, h = 16, kind = "daisy",     seed = 5.6, wideOnly = false },
        { frac = 0.86, h = 21, kind = "tulip",     seed = 0.8, wideOnly = false },
        { frac = 0.92, h = 12, kind = "buttercup", seed = 2.1, wideOnly = true  },
    }
    local flowers = {}
    for idx, fs in ipairs(FLOWER_SPECS) do
        local ff = CreateFrame("Frame", nil, flowerF)
        ff:SetAllPoints(flowerF)
        local segCount = math.max(5, math.floor(fs.h / 2))
        local segs = {}
        for k = 1, segCount do
            local st = MakePixelTex(ff, 2, 2, 0.20, 0.52, 0.16, 0.98, "ARTWORK")
            segs[k] = { tex = st, dy = 4 + (k - 1) * 2 }
        end
        local leafL = MakePixelTex(ff, 2, 2, 0.36, 0.72, 0.22, 0.96, "ARTWORK")
        local leafR = MakePixelTex(ff, 2, 2, 0.36, 0.72, 0.22, 0.96, "ARTWORK")
        local head = BuildPixelSpriteRLE(ff, PX, FLOWER_MASKS[fs.kind], FLOWER_PAL, "OVERLAY")
        flowers[idx] = {
            spec = fs, frame = ff, segs = segs, leafL = leafL, leafR = leafR, head = head,
            topX = 0, topY = 20, visible = true, rustle = 0, pollenCd = 0, occupiedBy = nil,
        }
    end

    -- 3. Interactive Pixel Bumblebees (2-frame, L/R) & Vibrant Spring Butterflies (2-frame, 3 color morphs!)
    local BEE_PAL = {
        k = { 0.14, 0.10, 0.08 },
        y = { 1.00, 0.82, 0.14 },
        h = { 1.00, 0.96, 0.56 },
        w = { 0.92, 0.98, 1.00, 0.90 },
        c = { 0.68, 0.86, 0.98, 0.72 },
    }
    local BEE_UP_R = {
        "  wc  ",
        "  ww  ",
        " kykky",
        "khykyk",
        " kyyk ",
    }
    local BEE_DN_R = {
        "      ",
        " kcw  ",
        " kykky",
        "khykyk",
        " kyyk ",
    }

    -- Directional 3/4-Profile 4-Frame Butterflies (facing RIGHT, mirrored LEFT; near bright wing + shaded far wing!)
    local BF_PALS = {
        { k = { 0.10, 0.14, 0.24 }, d = { 0.14, 0.46, 0.78 }, m = { 0.28, 0.78, 1.00 }, h = { 0.74, 0.96, 1.00 }, w = { 1.00, 1.00, 1.00 } }, -- Morpho Sky-Blue
        { k = { 0.22, 0.10, 0.04 }, d = { 0.76, 0.30, 0.05 }, m = { 1.00, 0.56, 0.10 }, h = { 1.00, 0.86, 0.32 }, w = { 1.00, 0.98, 0.88 } }, -- Monarch Orange-Gold
        { k = { 0.24, 0.18, 0.04 }, d = { 0.78, 0.64, 0.10 }, m = { 1.00, 0.90, 0.22 }, h = { 1.00, 0.99, 0.68 }, w = { 1.00, 1.00, 0.96 } }, -- Brimstone Lemon
    }
    local BF_FRAMES_R = {
        -- Frame 1: Wings HIGH (swept upright & back — perched/upstroke silhouette!)
        {
            " mm  d   ",
            "mhm dmd  ",
            "mwm dmd  ",
            " mmkdmkk ",
            "  mmk    ",
            "   m     ",
            "         ",
        },
        -- Frame 2: Wings MID-UP (opening gracefully in 3/4 perspective!)
        {
            "         ",
            "mmm   dd ",
            "mhwm dmd ",
            " mmmkkmd ",
            "  mkkmd  ",
            "  mm     ",
            "         ",
        },
        -- Frame 3: Wings SPREAD / GLIDING (wide downstroke, forewing & hindwing!)
        {
            "         ",
            "         ",
            " mmm kdd ",
            "mhwmkkmd ",
            " mmmkkdd ",
            "  mm  d  ",
            "         ",
        },
        -- Frame 4: Wings LOW (swept downward beneath thorax!)
        {
            "         ",
            "         ",
            "     kk  ",
            "  mmkkd  ",
            " mhwmmd  ",
            "  mmm d  ",
            "   mm    ",
        },
    }
    -- 6-step ping-pong cycle for silky fluid wingbeats: 1 -> 2 -> 3 -> 4 -> 3 -> 2
    local BF_CYCLE = { 1, 2, 3, 4, 3, 2 }

    local BUG_SPECS = {
        { kind = "bee",       palIdx = 1, wideOnly = false },
        { kind = "butterfly", palIdx = 1, wideOnly = false },
        { kind = "bee",       palIdx = 1, wideOnly = false },
        { kind = "butterfly", palIdx = 2, wideOnly = false },
        { kind = "butterfly", palIdx = 3, wideOnly = true  },
        { kind = "bee",       palIdx = 1, wideOnly = true  },
    }
    local bugs = {}
    for idx, bs in ipairs(BUG_SPECS) do
        local wrap = CreateFrame("Frame", nil, bugF)
        wrap:SetSize(18, 14)
        wrap:Hide()
        local fA, fB, fAL, fBL, framesR, framesL
        if bs.kind == "bee" then
            fA  = BuildPixelSpriteRLE(wrap, PX, BEE_UP_R, BEE_PAL, "OVERLAY")
            fB  = BuildPixelSpriteRLE(wrap, PX, BEE_DN_R, BEE_PAL, "OVERLAY")
            fAL = BuildPixelSpriteRLE(wrap, PX, MirrorMask(BEE_UP_R), BEE_PAL, "OVERLAY")
            fBL = BuildPixelSpriteRLE(wrap, PX, MirrorMask(BEE_DN_R), BEE_PAL, "OVERLAY")
            for _, sp in ipairs({ fA, fB, fAL, fBL }) do
                sp:SetPoint("CENTER", wrap, "CENTER", 0, 0)
                sp:Hide()
            end
        else
            local pal = BF_PALS[bs.palIdx] or BF_PALS[1]
            framesR, framesL = {}, {}
            for k = 1, 4 do
                local sr = BuildPixelSpriteRLE(wrap, PX, BF_FRAMES_R[k], pal, "OVERLAY")
                local sl = BuildPixelSpriteRLE(wrap, PX, MirrorMask(BF_FRAMES_R[k]), pal, "OVERLAY")
                sr:SetPoint("CENTER", wrap, "CENTER", 0, 0); sr:Hide()
                sl:SetPoint("CENTER", wrap, "CENTER", 0, 0); sl:Hide()
                framesR[k] = sr
                framesL[k] = sl
            end
        end
        bugs[idx] = {
            spec = bs, wrap = wrap, fA = fA, fB = fB, fAL = fAL, fBL = fBL,
            framesR = framesR, framesL = framesL, lastFrame = nil,
            x = 80, y = 38, vx = 0, vy = 0, dir = 1,
            state = "flying", targetFlower = nil, perchTimer = 0, spookTimer = 0,
            roamTimer = 0, roamPhase = idx * 1.9, roamCx = 120, roamCy = 52, roamRx = 46, roamRy = 16,
            flapPhase = idx * 1.3, bobPhase = idx * 2.1,
        }
    end

    -- Release any flower claimed/occupied by bugIdx
    local function ReleaseFlower(bugIdx)
        for _, fl in ipairs(flowers) do
            if fl.occupiedBy == bugIdx then fl.occupiedBy = nil end
        end
    end

    -- Pick a visible flower NOT currently occupied or targeted by any other bug! (Guaranteed max 1 bug/flower!)
    local function PickFreeFlower(bugIdx, excludeIdx)
        local choices = {}
        for i, fl in ipairs(flowers) do
            if fl.visible and i ~= excludeIdx and (fl.occupiedBy == nil or fl.occupiedBy == bugIdx) then
                local claimed = false
                for j, other in ipairs(bugs) do
                    if j ~= bugIdx and other.targetFlower == i and other.state ~= "roaming" then
                        claimed = true; break
                    end
                end
                if not claimed then choices[#choices + 1] = i end
            end
        end
        if #choices == 0 then return nil end
        return choices[math.random(1, #choices)]
    end

    local function StartButterflyRoam(bg, fw)
        bg.state = "roaming"
        bg.targetFlower = nil
        bg.roamTimer = 3.8 + math.random() * 4.2
        bg.roamPhase = math.random() * math.pi * 2
        bg.roamCx = padX + fw * (0.22 + math.random() * 0.56)
        bg.roamCy = math.min(stripH - 22, 42 + math.random() * 24)
        bg.roamRx = math.min(fw * 0.34, 42 + math.random() * 34)
        bg.roamRy = 12 + math.random() * 10
    end

    local function SpawnFluff(p, fw, randomX)
        p.r, p.g, p.b = 0.98, 0.99, 0.90
        p.x = randomX and (padX + math.random() * fw) or (padX - 12)
        p.y = 14 + math.random() * math.max(20, stripH - 24)
        p.vx = 10 + math.random() * 14
        p.vy = -1.5 + math.random() * 4.5
        p.phase = math.random() * math.pi * 2
        p.freq = 1.2 + math.random() * 1.4
        p.w = (math.random() < 0.65) and 1.5 or 2
        p.glow:Hide()
        p.core:SetBlendMode("ADD")
        p.core:SetSize(p.w, p.w)
        p.core:SetVertexColor(p.r, p.g, p.b, 0.45)
        p.core:Show()
    end

    local api = {}
    function api:Hide()
        root:Hide()
        for _, bg in ipairs(bugs) do bg.wrap:Hide() end
    end
    function api:Show(fw, items, count)
        root:Show()
        S.lastW = 0
        S.showFade = 0.0
        S.gustCooldown = 3.8
        S.gustTimer = 0
        S.gustPower = 0
        S.prevMX, S.prevMY = nil, nil
        root:SetAlpha(0.0)
        RebuildGrass(fw)
        for _, fl in ipairs(flowers) do
            fl.visible = (not fl.spec.wideOnly) or (fw >= 300)
            fl.topX = padX + fw * fl.spec.frac
            fl.topY = 4 + fl.spec.h + 6
            fl.rustle = 0
            fl.pollenCd = 0
            fl.occupiedBy = nil
        end
        for idx, bg in ipairs(bugs) do
            bg.x = padX + 20 + math.random() * math.max(20, fw - 40)
            bg.y = 28 + math.random() * math.max(16, stripH - 42)
            bg.vx, bg.vy = 0, 0
            bg.spookTimer = 0
            bg.perchTimer = 0
            if bg.spec.kind == "butterfly" then
                StartButterflyRoam(bg, fw)
                bg.roamTimer = 2.0 + math.random() * 4.5
            else
                bg.state = "flying"
                bg.targetFlower = PickFreeFlower(idx, nil)
            end
        end
        local fluffN = math.min(count, 14)
        for i = 1, count do
            if i <= fluffN then
                SpawnFluff(items[i], fw, true)
            else
                items[i].glow:Hide()
                items[i].core:Hide()
            end
        end
    end
    function api:Update(dt, fw, windPhase, items, count)
        if S.showFade < 1.0 then
            S.showFade = math.min(1.0, S.showFade + dt / 0.28)
            root:SetAlpha(S.showFade)
        end
        RebuildGrass(fw)

        -- Periodic warm spring gusts that sweep a dramatic shimmering wave across the grass!
        if S.gustTimer > 0 then
            S.gustTimer = S.gustTimer - dt
            S.gustPower = math.sin((1 - math.max(0, S.gustTimer / S.gustDur)) * math.pi) * S.gustPeak
        else
            S.gustPower = 0
            S.gustCooldown = S.gustCooldown - dt
            if S.gustCooldown <= 0 then
                S.gustDur = 1.6 + math.random() * 1.1
                S.gustPeak = 0.45 + math.random() * 0.55
                S.gustTimer = S.gustDur
                S.gustCooldown = 4.5 + math.random() * 4.0
            end
        end

        -- Clickless cursor detection (disturbs bees/butterflies & ripples nearby grass/flowers!)
        local mx, my, mvx, mvy = nil, nil, 0, 0
        if GetCursorPosition and root.GetLeft and root.GetBottom then
            local sc = root:GetEffectiveScale() or 1
            local cx, cy = GetCursorPosition()
            mx = (cx / sc) - (root:GetLeft() or 0)
            my = (cy / sc) - (root:GetBottom() or 0)
            mvx = S.prevMX and ((mx - S.prevMX) / math.max(0.008, dt)) or 0
            mvy = S.prevMY and ((my - S.prevMY) / math.max(0.008, dt)) or 0
            S.prevMX, S.prevMY = mx, my
        end
        local mSpd = math.sqrt(mvx * mvx + mvy * mvy)
        local mOnGrass = (mx and my and my >= -4 and my <= 26 and mSpd > 14)

        -- 1. Traveling Wind Ripples across the full Spring Grass Meadow!
        local gustBend = S.gustPower * 3.0
        for i = 1, S.numBins do
            local b = grassBins[i]
            local wave = math.sin(i * 0.24 - windPhase * 2.8)
            local bend = wave * 1.6 + gustBend
            if mOnGrass then
                local gdx = b.bx - mx
                if math.abs(gdx) < 22 then
                    local push = (1 - math.abs(gdx) / 22)
                    bend = bend + ((mvx >= 0) and (push * 3.5) or (-push * 3.5))
                end
            end
            b.tip:ClearAllPoints()
            b.tip:SetPoint("BOTTOMLEFT", grassF, "BOTTOMLEFT", b.bx + bend * 0.65, 1 + b.gh)
            if b.hasCap then
                b.cap:ClearAllPoints()
                b.cap:SetPoint("BOTTOMLEFT", grassF, "BOTTOMLEFT", b.bx + bend * 1.35, 3 + b.gh)
            end
        end

        -- 2. Gently Swaying Wildflowers (tracking the exact wind wave + mouse brush rustle!)
        for _, fl in ipairs(flowers) do
            local fs = fl.spec
            fl.visible = (not fs.wideOnly) or (fw >= 300)
            if not fl.visible then
                fl.frame:Hide()
            else
                fl.frame:Show()
                local baseX = padX + fw * fs.frac
                if fl.pollenCd > 0 then fl.pollenCd = fl.pollenCd - dt end
                if fl.rustle > 0 then fl.rustle = math.max(0, fl.rustle - dt * 2.2) end
                if mx and my and mSpd > 18 and my >= 2 and my <= 32 and math.abs(mx - baseX) < 16 then
                    fl.rustle = 1.0
                    if fl.pollenCd <= 0 then
                        fl.pollenCd = 0.55
                        for _ = 1, 3 do
                            SpawnTrail(fl.topX + (-3 + math.random() * 6), fl.topY + 2, 1.00, 0.94, 0.55, 0.85, 0.65, 10 + math.random() * 14, -10 + math.random() * 20)
                        end
                    end
                end
                local fWave = math.sin((fs.frac * 18) - windPhase * 2.4 + fs.seed)
                local sway = fWave * 2.4 + gustBend * 1.1 + math.sin(windPhase * 22 + fs.seed) * fl.rustle * 3.0
                local segN = #fl.segs
                for k, seg in ipairs(fl.segs) do
                    local f = (k - 1) / math.max(1, segN - 1)
                    seg.tex:ClearAllPoints()
                    seg.tex:SetPoint("BOTTOM", fl.frame, "BOTTOMLEFT", baseX + f * f * sway, seg.dy)
                end
                fl.leafL:ClearAllPoints()
                fl.leafL:SetPoint("BOTTOM", fl.frame, "BOTTOMLEFT", baseX - 2 + sway * 0.22, 9)
                fl.leafR:ClearAllPoints()
                fl.leafR:SetPoint("BOTTOM", fl.frame, "BOTTOMLEFT", baseX + 2 + sway * 0.30, 11)

                fl.topX = baseX + sway
                fl.topY = 4 + segN * 2 + 2
                fl.head:ClearAllPoints()
                fl.head:SetPoint("BOTTOM", fl.frame, "BOTTOMLEFT", fl.topX, fl.topY - 3)
            end
        end

        -- 3. Interactive Bees & Butterflies (max 1 bug/flower, butterflies soar & circle gracefully before landing!)
        local hostW = fw + padX * 2
        for idx, bg in ipairs(bugs) do
            local bs = bg.spec
            if bs.wideOnly and fw < 300 then
                ReleaseFlower(idx)
                bg.targetFlower = nil
                bg.wrap:Hide()
            else
                bg.wrap:Show()
                local isBee = (bs.kind == "bee")
                bg.bobPhase = bg.bobPhase + dt * (isBee and 7.5 or 3.6)

                -- Clickless Mouse Disturbance! Startles perched OR flying bees & butterflies!
                if mx and my then
                    local dx, dy = bg.x - mx, bg.y - my
                    local dSq = dx * dx + dy * dy
                    if dSq < 900 and (mSpd > 8 or bg.state == "perched") then -- 30px disturbance radius
                        local dist = math.max(4, math.sqrt(dSq))
                        local escSpd = isBee and 105 or 88
                        ReleaseFlower(idx)
                        local prevF = bg.targetFlower
                        bg.vx = (dx / dist) * escSpd + mvx * 0.12
                        bg.vy = math.max(24, (dy / dist) * escSpd + 28)
                        bg.state = "spooked"
                        bg.spookTimer = 0.72 + math.random() * 0.30
                        bg.targetFlower = isBee and PickFreeFlower(idx, prevF) or nil
                        SpawnTrail(bg.x, bg.y, 1.00, 0.94, 0.56, 0.85, 0.45, 8, -bg.vx * 0.15)
                    end
                end

                if bg.state == "spooked" then
                    bg.spookTimer = bg.spookTimer - dt
                    -- Frantic zigzag evasion away from the cursor!
                    bg.vx = bg.vx * (0.96 ^ (dt * 60))
                    bg.vy = bg.vy * (0.95 ^ (dt * 60)) + math.sin(bg.bobPhase * 2.4) * 24 * dt
                    bg.x = bg.x + bg.vx * dt
                    bg.y = bg.y + bg.vy * dt
                    if bg.spookTimer <= 0 then
                        if isBee then
                            bg.state = "flying"
                            bg.targetFlower = PickFreeFlower(idx, bg.targetFlower)
                        else
                            StartButterflyRoam(bg, fw)
                        end
                    end
                elseif bg.state == "roaming" then
                    -- Butterflies soar & circle in dreamy wide figure-8 loops before choosing a flower!
                    bg.roamTimer = bg.roamTimer - dt
                    bg.roamPhase = bg.roamPhase + dt * 1.15
                    local goalX = bg.roamCx + math.sin(bg.roamPhase) * bg.roamRx
                    local goalY = bg.roamCy + math.sin(bg.roamPhase * 2.0) * bg.roamRy
                    local gx, gy = goalX - bg.x, goalY - bg.y
                    local dist = math.max(1, math.sqrt(gx * gx + gy * gy))
                    local desiredVx = (gx / dist) * 34 + S.gustPower * 14
                    local desiredVy = (gy / dist) * 26 + math.sin(bg.bobPhase) * 14
                    bg.vx = bg.vx + (desiredVx - bg.vx) * math.min(1, dt * 2.8)
                    bg.vy = bg.vy + (desiredVy - bg.vy) * math.min(1, dt * 2.8)
                    bg.x = bg.x + bg.vx * dt
                    bg.y = bg.y + bg.vy * dt
                    if bg.roamTimer <= 0 then
                        local freeF = PickFreeFlower(idx, nil)
                        if freeF then
                            bg.targetFlower = freeF
                            bg.state = "flying"
                        else
                            bg.roamTimer = 2.0
                        end
                    end
                elseif bg.state == "perched" then
                    local tf = bg.targetFlower and flowers[bg.targetFlower]
                    if not tf or not tf.visible then
                        ReleaseFlower(idx)
                        if isBee then
                            bg.state = "flying"
                            bg.targetFlower = PickFreeFlower(idx, nil)
                        else
                            StartButterflyRoam(bg, fw)
                        end
                    else
                        bg.perchTimer = bg.perchTimer - dt
                        -- Ride smoothly on the swaying blossom!
                        bg.x = tf.topX
                        bg.y = tf.topY + (isBee and 7 or 9) + (isBee and math.sin(bg.bobPhase) * 0.8 or 0)
                        bg.vx, bg.vy = 0, 0
                        if bg.perchTimer <= 0 then
                            local prevF = bg.targetFlower
                            ReleaseFlower(idx)
                            bg.vy = isBee and 22 or 28
                            bg.vx = (-18 + math.random() * 36)
                            if isBee then
                                bg.state = "flying"
                                bg.targetFlower = PickFreeFlower(idx, prevF)
                            else
                                StartButterflyRoam(bg, fw)
                            end
                        end
                    end
                else
                    -- Graceful flight toward exclusive destination flower!
                    local tf = bg.targetFlower and flowers[bg.targetFlower]
                    if not tf or not tf.visible or (tf.occupiedBy ~= nil and tf.occupiedBy ~= idx) then
                        local nextF = PickFreeFlower(idx, bg.targetFlower)
                        if nextF then
                            bg.targetFlower = nextF
                            tf = flowers[nextF]
                        else
                            if not isBee then StartButterflyRoam(bg, fw) end
                            tf = nil
                        end
                    end
                    if tf then
                        local goalX = tf.topX
                        local goalY = tf.topY + (isBee and 8 or 10)
                        local gx, gy = goalX - bg.x, goalY - bg.y
                        local dist = math.sqrt(gx * gx + gy * gy)
                        if dist < 6 and (tf.occupiedBy == nil or tf.occupiedBy == idx) then
                            tf.occupiedBy = idx
                            bg.state = "perched"
                            bg.perchTimer = isBee and (1.6 + math.random() * 2.2) or (2.0 + math.random() * 2.8)
                        else
                            local cruise = isBee and 44 or 32
                            local arcLift = (dist > 28) and (isBee and 12 or 22) or 0
                            local desiredVx = (gx / math.max(1, dist)) * cruise + S.gustPower * 16
                            local desiredVy = ((gy + arcLift) / math.max(1, dist)) * cruise + math.sin(bg.bobPhase) * (isBee and 12 or 18)
                            bg.vx = bg.vx + (desiredVx - bg.vx) * math.min(1, dt * (isBee and 4.5 or 3.0))
                            bg.vy = bg.vy + (desiredVy - bg.vy) * math.min(1, dt * (isBee and 4.5 or 3.0))
                            bg.x = bg.x + bg.vx * dt
                            bg.y = bg.y + bg.vy * dt
                        end
                    end
                end

                -- Keep inside sky bounds cleanly
                if bg.x < 12 then bg.x = 12; bg.vx = math.abs(bg.vx) + 12
                elseif bg.x > hostW - 12 then bg.x = hostW - 12; bg.vx = -math.abs(bg.vx) - 12 end
                if bg.y < 14 then bg.y = 14; bg.vy = math.abs(bg.vy) + 10
                elseif bg.y > stripH - 12 then bg.y = stripH - 12; bg.vy = -math.abs(bg.vy) - 10 end

                if math.abs(bg.vx) > 3 then
                    bg.dir = (bg.vx >= 0) and 1 or -1
                end

                -- Wing animation cadence (fast buzz for bees, silky 6-step ping-pong 3/4 flutter for butterflies!)
                if isBee then
                    local flapRate = (bg.state == "spooked") and 34 or ((bg.state == "perched") and 14 or 24)
                    bg.flapPhase = bg.flapPhase + dt * flapRate
                    local wingUp = (math.sin(bg.flapPhase) >= 0)
                    bg.fA:Hide(); bg.fB:Hide(); bg.fAL:Hide(); bg.fBL:Hide()
                    if bg.dir == 1 then
                        if wingUp then bg.fA:Show() else bg.fB:Show() end
                    else
                        if wingUp then bg.fAL:Show() else bg.fBL:Show() end
                    end
                else
                    local frameIdx
                    if bg.state == "perched" then
                        -- Slowly breathe wings between folded-upright (1) and half-open (2) while resting on a flower!
                        bg.flapPhase = bg.flapPhase + dt * 1.8
                        frameIdx = (math.sin(bg.flapPhase) >= 0.15) and 1 or 2
                    else
                        local stepRate = (bg.state == "spooked") and 22.0 or 11.5
                        bg.flapPhase = bg.flapPhase + dt * stepRate
                        local cyc = (math.floor(bg.flapPhase) % #BF_CYCLE) + 1
                        frameIdx = BF_CYCLE[cyc]
                    end
                    local desired = (bg.dir == 1) and bg.framesR[frameIdx] or bg.framesL[frameIdx]
                    if bg.lastFrame ~= desired then
                        if bg.lastFrame then bg.lastFrame:Hide() end
                        if desired then desired:Show() end
                        bg.lastFrame = desired
                    end
                end

                bg.wrap:ClearAllPoints()
                bg.wrap:SetPoint("CENTER", bugF, "BOTTOMLEFT", bg.x, bg.y)
            end
        end

        -- 4. Delicate floating spring dandelion fluff / sunlit motes drifting in the breeze!
        local fluffN = math.min(count, 14)
        for i = 1, fluffN do
            local p = items[i]
            p.phase = p.phase + dt * p.freq
            p.x = p.x + (p.vx + S.gustPower * 48 + math.cos(p.phase) * 5) * dt
            p.y = p.y + (p.vy + math.sin(p.phase * 1.4) * 6 + S.gustPower * 8) * dt
            if p.x > hostW + 6 or p.y > stripH + 6 or p.y < 10 then
                SpawnFluff(p, fw, false)
            else
                local edgeA = math.min(1, math.min(p.x / 18, (hostW - p.x) / 18))
                local tw = 0.25 + 0.35 * (0.5 + 0.5 * math.sin(p.phase * 1.7))
                p.core:SetVertexColor(p.r, p.g, p.b, tw * math.max(0, edgeA) * S.showFade)
                p.core:ClearAllPoints()
                p.core:SetPoint("CENTER", host, "BOTTOMLEFT", p.x, p.y)
            end
        end
    end

    return api
end

-- ============================================================================
-- Summer Night V2 Test Builder (/vf season summernight2):
-- Cozy Camping Diorama (PX = 2): Peaked A-frame tent (clickless lantern
-- ON/OFF hover), stone-ring crackling campfire with 8-layer clipped radial
-- bloom (clickless stoke -> ember shower!), warm firelit grass bounce,
-- mossy sitting log, moonlit pine trees with firelit rim, twinkling summer
-- stars & occasional shooting star!
-- ============================================================================
local function CreateSummerNightCampfireV2(host, targetFrame, padX, stripH, SpawnTrail)
    local PX = 2
    local S = {
        lastW = 0,
        numBins = 0,
        showFade = 1.0,
        tentLit = true,
        tentCd = 0,
        stoke = 0,
        stokeCd = 0,
        flamePhase = 0,
        emberAcc = 0,
        smokeAcc = 0,
        prevMX = nil, prevMY = nil,
        meteorActive = false,
        meteorX = 0, meteorY = 0, meteorVx = 0, meteorVy = 0,
        meteorAge = 0, meteorLife = 0.55, meteorTrailAcc = 0, meteorCd = 4.5,
    }

    local root = CreateFrame("Frame", nil, host)
    root:SetAllPoints(host)
    root:Hide()

    -- Clipped halo layer strictly inside host so silky campfire bloom NEVER bleeds over card header text!
    local haloF = CreateFrame("Frame", nil, root)
    haloF:SetAllPoints(root)
    haloF:SetFrameLevel((root:GetFrameLevel() or 14) + 1)
    if haloF.SetClipsChildren then haloF:SetClipsChildren(true) end

    local grassF = CreateFrame("Frame", nil, root)
    grassF:SetAllPoints(root)
    grassF:SetFrameLevel((root:GetFrameLevel() or 14) + 2)

    local propF = CreateFrame("Frame", nil, root)
    propF:SetAllPoints(root)
    propF:SetFrameLevel((root:GetFrameLevel() or 14) + 3)

    local flameF = CreateFrame("Frame", nil, root)
    flameF:SetAllPoints(root)
    flameF:SetFrameLevel((root:GetFrameLevel() or 14) + 4)

    -- 1. Forest Clearing Grass Strip with Live Flickering Warm Campfire Bounce!
    local grassBins = {}
    local function RebuildClearing(fw)
        local rw = math.max(120, math.floor(fw + 0.5))
        if rw == S.lastW then return end
        S.lastW = rw
        local numBins = math.floor((rw - 2) / PX)
        S.numBins = numBins
        for i = 1, numBins do
            local edge = math.min(i - 1, numBins - i)
            local taper = (edge < 5) and math.sin((edge / 5) * (math.pi * 0.5)) or 1.0
            local tuft = ((i % 2 == 0) and 2 or 0) + ((i % 3 == 0) and 2 or 0)
            local gh = math.max(4, math.floor(((5 + tuft) * taper) / 2 + 0.5) * 2)
            local b = grassBins[i]
            if not b then
                local col = MakePixelTex(grassF, PX, 4, 0.06, 0.16, 0.14, 0.98, "ARTWORK")
                local tip = MakePixelTex(grassF, PX, 2, 0.12, 0.30, 0.22, 0.96, "OVERLAY")
                b = { col = col, tip = tip }
                grassBins[i] = b
            end
            b.bx = padX + 1 + (i - 1) * PX
            b.gh = gh
            b.col:ClearAllPoints()
            b.col:SetPoint("BOTTOMLEFT", grassF, "BOTTOMLEFT", b.bx, 1)
            b.col:SetSize(PX, gh)
            b.col:Show()
            b.tip:ClearAllPoints()
            b.tip:SetPoint("BOTTOMLEFT", grassF, "BOTTOMLEFT", b.bx, 1 + gh)
            b.tip:SetSize(PX, 2)
            b.tip:Show()
        end
        for i = numBins + 1, #grassBins do
            grassBins[i].col:Hide()
            grassBins[i].tip:Hide()
        end
    end

    -- 2. Razor-Sharp 1px Centered Classic Scout A-Frame Tent (Lit & Dark Variants, RLE row-batched!)
    local function BuildScoutTent1px(parent, isLit)
        local tf = CreateFrame("Frame", nil, parent)
        tf:SetSize(50, 31)
        local H = 27
        local cx = 25
        local function PickCol(row, dx, halfW, doorHalf)
            local isEdge = (math.abs(dx) == halfW) or (row == H) or (row == 0)
            local inDoor = (row >= 9) and (math.abs(dx) <= doorHalf) and (row < H)
            local isFlap = (row >= 9) and ((math.abs(dx) == doorHalf + 1) or (math.abs(dx) == doorHalf + 2)) and (row < H)
            if isEdge then return "k", 0.14, 0.11, 0.08 end
            if inDoor then
                if isLit then
                    local distL = math.sqrt(dx * dx + (row - 14) * (row - 14))
                    if distL < 2.2 then return "w", 1.00, 0.96, 0.72
                    elseif distL < 4.8 then return "y", 1.00, 0.80, 0.34
                    elseif distL < 9.0 then return "g", 0.90, 0.52, 0.16
                    else return "o", 0.68, 0.34, 0.10 end
                else
                    return "d", 0.08, 0.07, 0.09
                end
            end
            if isFlap then
                if dx > 0 then return "f1", 0.82, 0.68, 0.44 else return "f2", 0.66, 0.52, 0.32 end
            end
            if dx > 0 then
                if dx > halfW - 3 then return "r1", 0.86, 0.66, 0.38 else return "r2", 0.68, 0.50, 0.28 end
            else
                if dx < -halfW + 4 then return "l1", 0.34, 0.25, 0.16 else return "l2", 0.50, 0.36, 0.21 end
            end
        end
        for row = 0, H do
            local halfW = math.floor((row / H) * 19 + 0.5)
            local doorHalf = (row >= 9) and math.floor(((row - 9) / (H - 9)) * 7 + 0.5) or -1
            local yBot = (H - row) + 1
            local dx = -halfW
            while dx <= halfW do
                local key, r, g, b = PickCol(row, dx, halfW, doorHalf)
                local run = 1
                while (dx + run) <= halfW do
                    local nk = PickCol(row, dx + run, halfW, doorHalf)
                    if nk ~= key then break end
                    run = run + 1
                end
                local tx = MakePixelTex(tf, run, 1, r, g, b, 1.0, "ARTWORK")
                tx:SetPoint("BOTTOMLEFT", tf, "BOTTOMLEFT", cx + dx, yBot)
                dx = dx + run
            end
        end
        -- Crossed wooden tent poles neatly above peak
        for _, pt in ipairs({ { -2, H + 3 }, { -1, H + 2 }, { 1, H + 2 }, { 2, H + 3 } }) do
            local ptx = MakePixelTex(tf, 1, 1, 0.54, 0.36, 0.18, 1.0, "ARTWORK")
            ptx:SetPoint("BOTTOMLEFT", tf, "BOTTOMLEFT", cx + pt[1], pt[2])
        end
        -- Crisp 1px staked guy-ropes on left & right!
        for k = 0, 5 do
            local rl = MakePixelTex(tf, 1, 1, 0.60, 0.54, 0.42, 0.72, "ARTWORK")
            rl:SetPoint("BOTTOMLEFT", tf, "BOTTOMLEFT", cx - (18 + k), 6 - k)
            local rr = MakePixelTex(tf, 1, 1, 0.60, 0.54, 0.42, 0.72, "ARTWORK")
            rr:SetPoint("BOTTOMLEFT", tf, "BOTTOMLEFT", cx + (18 + k), 6 - k)
        end
        local stL = MakePixelTex(tf, 1, 2, 0.45, 0.30, 0.16, 1.0, "ARTWORK")
        stL:SetPoint("BOTTOMLEFT", tf, "BOTTOMLEFT", cx - 24, 0)
        local stR = MakePixelTex(tf, 1, 2, 0.45, 0.30, 0.16, 1.0, "ARTWORK")
        stR:SetPoint("BOTTOMLEFT", tf, "BOTTOMLEFT", cx + 24, 0)
        return tf
    end
    local tentLitF  = BuildScoutTent1px(propF, true)
    local tentDarkF = BuildScoutTent1px(propF, false)
    tentDarkF:Hide()

    -- Soft 4-layer doorway lantern glow spilling gently from the lit tent!
    local tentHaloRings = {}
    for idx, hr in ipairs({
        { sz = 36, a = 0.012 },
        { sz = 26, a = 0.020 },
        { sz = 18, a = 0.030 },
        { sz = 11, a = 0.042 },
    }) do
        local ring = haloF:CreateTexture(nil, "BACKGROUND", nil, -6)
        ring:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
        ring:SetBlendMode("ADD")
        ring:SetSize(hr.sz, hr.sz)
        tentHaloRings[idx] = { tex = ring, sz = hr.sz, a = hr.a }
    end

    -- 3. Razor-Sharp 1px Stone-Ring & Crossed-Log Fire Pit + Live 1px Fluid-Particle Campfire!
    local fireBaseF = CreateFrame("Frame", nil, propF)
    fireBaseF:SetSize(28, 12)
    do
        local fcx = 14
        -- Subtle dark ash bed & crossed firewood logs
        local ash = MakePixelTex(fireBaseF, 22, 2, 0.22, 0.24, 0.30, 0.96, "ARTWORK")
        ash:SetPoint("BOTTOMLEFT", fireBaseF, "BOTTOMLEFT", fcx - 11, 1)
        for k = 0, 8 do
            local lgL = MakePixelTex(fireBaseF, 2, 2, 0.42, 0.23, 0.11, 0.98, "ARTWORK")
            lgL:SetPoint("BOTTOMLEFT", fireBaseF, "BOTTOMLEFT", fcx - 11 + k, 7 - math.floor(k * 0.5))
            local lgR = MakePixelTex(fireBaseF, 2, 2, 0.48, 0.27, 0.13, 0.98, "ARTWORK")
            lgR:SetPoint("BOTTOMLEFT", fireBaseF, "BOTTOMLEFT", fcx + 9 - k, 7 - math.floor(k * 0.5))
        end
        -- Glowing red-orange coal core nestled between the crossed logs
        local coals = MakePixelTex(fireBaseF, 12, 3, 0.92, 0.32, 0.06, 0.96, "ARTWORK")
        coals:SetDrawLayer("ARTWORK", 2)
        coals:SetPoint("BOTTOMLEFT", fireBaseF, "BOTTOMLEFT", fcx - 6, 3)
        -- 5 individual rounded camp stones with warm firelit upper rims
        for _, sx in ipairs({ -10, -5, 0, 5, 10 }) do
            local st = MakePixelTex(fireBaseF, 4, 3, 0.38, 0.40, 0.46, 0.98, "OVERLAY")
            st:SetPoint("BOTTOMLEFT", fireBaseF, "BOTTOMLEFT", fcx + sx - 2, 1)
            local rim = MakePixelTex(fireBaseF, 2, 1, 0.76, 0.62, 0.48, 0.96, "OVERLAY")
            rim:SetDrawLayer("OVERLAY", 1)
            rim:SetPoint("BOTTOMLEFT", fireBaseF, "BOTTOMLEFT", fcx + sx - 1, 3)
        end
    end

    -- 8 concentric ultra-faint radial rings strictly BEHIND the flames (matching Halloween candle bloom!)
    local FIRE_HALO_LAYERS = {
        { sz = 88, a = 0.008 },
        { sz = 72, a = 0.011 },
        { sz = 58, a = 0.015 },
        { sz = 46, a = 0.020 },
        { sz = 36, a = 0.026 },
        { sz = 27, a = 0.034 },
        { sz = 19, a = 0.042 },
        { sz = 13, a = 0.050 },
    }
    local fireHaloRings = {}
    for idx, hl in ipairs(FIRE_HALO_LAYERS) do
        local ring = haloF:CreateTexture(nil, "BACKGROUND", nil, -6)
        ring:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
        ring:SetBlendMode("ADD")
        ring:SetSize(hl.sz, hl.sz)
        fireHaloRings[idx] = { tex = ring, sz = hl.sz, a = hl.a }
    end

    -- True 1px Live Fluid-Particle Campfire Pool (76 pre-allocated 1px/2px particles, 0 GC!)
    local FIRE_PCOUNT = 76
    local firePool = {}
    for i = 1, FIRE_PCOUNT do
        local ftx = MakePixelTex(flameF, 1, 1, 1.00, 0.80, 0.24, 0.95, "OVERLAY")
        ftx:SetBlendMode("ADD")
        ftx:Hide()
        firePool[i] = {
            tex = ftx, dx = 0, dy = 4, vx = 0, vy = 32,
            age = 0, life = 0.6, seed = i * 1.618,
        }
    end
    local function ResetFireParticle(fp, randomAge)
        local spread = (math.random() - math.random()) * 7.5 -- triangular center-weighted distribution!
        fp.dx = spread
        fp.dy = 4 + math.random() * 2.5
        fp.vx = -spread * 0.45 + (-3 + math.random() * 6)
        fp.vy = 26 + math.random() * 19
        fp.life = 0.42 + math.random() * 0.36
        fp.age = randomAge and (math.random() * fp.life) or 0
        if randomAge then
            local u = fp.age / fp.life
            fp.dy = 4 + u * 21
            fp.dx = fp.dx * (1 - u * 0.72)
        end
    end

    -- 4. Mossy Sitting Log Bench + Tall Majestic Forest Pine Trees (42x62px & 30x46px) with Warm Firelit Rim!
    local LOG_PAL = {
        k = { 0.10, 0.08, 0.06 },
        d = { 0.28, 0.16, 0.09 },
        b = { 0.44, 0.26, 0.14 },
        h = { 0.66, 0.44, 0.22 },
        r = { 0.78, 0.60, 0.36 },
        m = { 0.20, 0.40, 0.18 },
    }
    local LOG_MASK = {
        " kkkkkkkkkk ",
        "krkhhhmhhhhk",
        "krkbbbbbbbbk",
        "krkddddddddk",
        " kkkkkkkkkk ",
    }
    local logF = BuildPixelSpriteRLE(propF, PX, LOG_MASK, LOG_PAL, "ARTWORK")

    local PINE_PAL = {
        k = { 0.04, 0.08, 0.10 },
        d = { 0.07, 0.16, 0.17 },
        g = { 0.12, 0.27, 0.23 },
        l = { 0.20, 0.40, 0.30 },
        f = { 0.50, 0.38, 0.20 },
        t = { 0.22, 0.13, 0.08 },
        b = { 0.40, 0.23, 0.12 },
    }
    local PINE_TALL_MASK = {
        "          k          ",
        "         klk         ",
        "        kflgk        ",
        "        kggdk        ",
        "       kflggdk       ",
        "       kggdddk       ",
        "      kflggdddk      ",
        "     kflggdddddk     ",
        "      kggdddddk      ",
        "     kflggdddddk     ",
        "    kflggdddddddk    ",
        "   kflggdddddddddk   ",
        "    kggdddddddddk    ",
        "   kflggdddddddddk   ",
        "  kflggdddddddddddk  ",
        " kflggdddddddddddddk ",
        "  kggdddddddddddddk  ",
        "  kflggdddddddddddk  ",
        " kflggdddddddddddddk ",
        "kflggdddddddddddddddk",
        "kggdddddddddddddddddk",
        " kggdddddddddddddddk ",
        "kflggdddddddddddddddk",
        "kggdddddddddddddddddk",
        " kkkkkkkkkkkkkkkkkkk ",
        "        kbbtk        ",
        "        kbbtk        ",
        "        kbbtk        ",
        "        kbbtk        ",
        "       kbbtttk       ",
        "       kkkkkkk       ",
    }
    local PINE_SMALL_MASK = {
        "       k       ",
        "      klk      ",
        "     kflgk     ",
        "     kggdk     ",
        "    kflggdk    ",
        "    kggdddk    ",
        "   kflggdddk   ",
        "  kflggdddddk  ",
        "   kggdddddk   ",
        "  kflggdddddk  ",
        " kflggdddddddk ",
        "  kggdddddddk  ",
        " kflggdddddddk ",
        "kflggdddddddddk",
        "kggdddddddddddk",
        " kggdddddddddk ",
        "kflggdddddddddk",
        "kggdddddddddddk",
        " kkkkkkkkkkkkk ",
        "     kbbtk     ",
        "     kbbtk     ",
        "     kbbtk     ",
        "     kkkkk     ",
    }
    local pineTallF  = BuildPixelSpriteRLE(propF, PX, PINE_TALL_MASK,  PINE_PAL, "ARTWORK")
    local pineSmallF = BuildPixelSpriteRLE(propF, PX, PINE_SMALL_MASK, PINE_PAL, "ARTWORK")

    -- High Summer Night Shooting Star (1px head + trail via SpawnTrail!)
    local meteorTex = MakePixelTex(flameF, 2, 2, 1.00, 0.98, 0.88, 1.0, "OVERLAY")
    meteorTex:SetBlendMode("ADD")
    meteorTex:Hide()

    local function SpawnHighStar(p, fw)
        local col = STAR_COLORS[math.random(1, #STAR_COLORS)]
        p.r, p.g, p.b = col[1], col[2], col[3]
        p.x = padX + 8 + math.random() * math.max(20, fw - 16)
        p.y = 38 + math.random() * math.max(18, stripH - 46)
        p.phase = math.random() * math.pi * 2
        p.pulseFreq = 0.7 + math.random() * 1.8
        p.w = (math.random() < 0.80) and 1 or 1.5
        p.glow:Hide()
        p.core:SetBlendMode("ADD")
        p.core:SetSize(p.w, p.w)
        p.core:ClearAllPoints()
        p.core:SetPoint("CENTER", host, "BOTTOMLEFT", p.x, p.y)
        p.core:SetVertexColor(p.r, p.g, p.b, 0.4)
        p.core:Show()
    end

    local api = {}
    function api:Hide()
        root:Hide()
        meteorTex:Hide()
        S.meteorActive = false
    end
    function api:Show(fw, items, count)
        root:Show()
        S.lastW = 0
        S.showFade = 0.0
        S.stoke = 0
        S.stokeCd = 0
        S.tentCd = 0
        S.emberAcc = 0
        S.smokeAcc = 0
        S.prevMX, S.prevMY = nil, nil
        S.meteorActive = false
        S.meteorCd = 3.5 + math.random() * 3.5
        meteorTex:Hide()
        root:SetAlpha(0.0)
        RebuildClearing(fw)
        if S.tentLit then tentLitF:Show(); tentDarkF:Hide() else tentLitF:Hide(); tentDarkF:Show() end
        for i = 1, FIRE_PCOUNT do
            ResetFireParticle(firePool[i], true)
        end
        local starN = math.min(count, 18)
        for i = 1, count do
            if i <= starN then
                SpawnHighStar(items[i], fw)
            else
                items[i].glow:Hide()
                items[i].core:Hide()
            end
        end
    end
    function api:Update(dt, fw, windPhase, items, count)
        if S.showFade < 1.0 then
            S.showFade = math.min(1.0, S.showFade + dt / 0.28)
            root:SetAlpha(S.showFade)
        end
        RebuildClearing(fw)

        local tentX = padX + 36
        local fireX = padX + math.max(92, math.floor(fw * 0.42))
        local logX  = fireX + 48
        local pine1X = padX + fw - 48
        local pine2X = padX + fw - 18

        -- Position static pixel props cleanly along the forest clearing
        tentLitF:ClearAllPoints();  tentLitF:SetPoint("BOTTOM", propF, "BOTTOMLEFT", tentX, 2)
        tentDarkF:ClearAllPoints(); tentDarkF:SetPoint("BOTTOM", propF, "BOTTOMLEFT", tentX, 2)
        fireBaseF:ClearAllPoints(); fireBaseF:SetPoint("BOTTOM", propF, "BOTTOMLEFT", fireX, 1)
        if fw >= 270 then
            logF:ClearAllPoints(); logF:SetPoint("BOTTOM", propF, "BOTTOMLEFT", logX, 2)
            logF:Show()
        else
            logF:Hide()
        end
        pineTallF:ClearAllPoints(); pineTallF:SetPoint("BOTTOM", propF, "BOTTOMLEFT", pine1X, 2)
        pineTallF:Show()
        if fw >= 225 then
            pineSmallF:ClearAllPoints(); pineSmallF:SetPoint("BOTTOM", propF, "BOTTOMLEFT", pine2X, 2)
            pineSmallF:Show()
        else
            pineSmallF:Hide()
        end

        -- Clickless Cursor Interactions: Brush Tent -> Toggle Lantern | Brush Campfire -> Stoke & Ember Shower!
        if S.tentCd > 0 then S.tentCd = S.tentCd - dt end
        if S.stokeCd > 0 then S.stokeCd = S.stokeCd - dt end
        if S.stoke > 0 then S.stoke = math.max(0, S.stoke - dt * 0.95) end

        local mx, my, mvx, mvy = nil, nil, 0, 0
        if GetCursorPosition and root.GetLeft and root.GetBottom then
            local sc = root:GetEffectiveScale() or 1
            local cx, cy = GetCursorPosition()
            mx = (cx / sc) - (root:GetLeft() or 0)
            my = (cy / sc) - (root:GetBottom() or 0)
            mvx = S.prevMX and ((mx - S.prevMX) / math.max(0.008, dt)) or 0
            mvy = S.prevMY and ((my - S.prevMY) / math.max(0.008, dt)) or 0
            S.prevMX, S.prevMY = mx, my
        end
        local mSpd = math.sqrt(mvx * mvx + mvy * mvy)
        if mx and my and mSpd > 14 then
            -- Tent lantern toggle!
            if S.tentCd <= 0 and my >= 0 and my <= 32 and math.abs(mx - tentX) <= 22 then
                S.tentLit = not S.tentLit
                S.tentCd = 0.85
                if S.tentLit then tentLitF:Show(); tentDarkF:Hide() else tentLitF:Hide(); tentDarkF:Show() end
            end
            -- Campfire stoke -> dramatic ember spark shower!
            if S.stokeCd <= 0 and my >= 0 and my <= 34 and math.abs(mx - fireX) <= 18 then
                S.stoke = 1.0
                S.stokeCd = 0.55
                for _ = 1, 10 do
                    local vx = -22 + math.random() * 44 + mvx * 0.08
                    local vy = 26 + math.random() * 34
                    local isHot = (math.random() < 0.45)
                    SpawnTrail(
                        fireX + (-5 + math.random() * 10),
                        16 + math.random() * 8,
                        1.00, isHot and 0.88 or 0.54, isHot and 0.34 or 0.10,
                        0.95, 0.90 + math.random() * 0.65, vy, vx
                    )
                end
            end
        end

        -- Warm Flickering Campfire Math (drives flames, 8-layer halo, AND warm grass firelight bounce!)
        local flk = 0.84 + 0.16 * math.sin(windPhase * 11.3) * math.cos(windPhase * 7.1)
        local sway = math.sin(windPhase * 4.2) * 1.4

        -- 1. Update live warm firelight bounce on the forest clearing grass around the campfire!
        for i = 1, S.numBins do
            local b = grassBins[i]
            local distF = math.abs(b.bx - fireX)
            local warm = math.max(0, 1 - (distF / (70 * (0.95 + S.stoke * 0.25)))) * flk
            if S.tentLit then
                local distT = math.abs(b.bx - (tentX + 8))
                warm = math.min(1, warm + math.max(0, 1 - (distT / 26)) * 0.32)
            end
            b.col:SetVertexColor(0.06 + warm * 0.30, 0.16 + warm * 0.15, 0.14 - warm * 0.06, 0.98)
            b.tip:SetVertexColor(0.12 + warm * 0.48, 0.30 + warm * 0.22, 0.22 - warm * 0.10, 0.96)
        end

        -- 2. Live 1px Fluid-Particle Campfire (buoyant rising flames, S-curve turbulence, mouse-breeze bend & blackbody cooling!)
        local mWindPush = 0
        if mx and my and mSpd > 16 and my >= 0 and my <= 40 and math.abs(mx - fireX) <= 24 then
            mWindPush = math.max(-36, math.min(36, mvx * 0.20))
        end
        for i = 1, FIRE_PCOUNT do
            local fp = firePool[i]
            fp.age = fp.age + dt
            if fp.age >= fp.life then
                ResetFireParticle(fp, false)
            end
            local u = fp.age / fp.life
            local riseMult = 1.0 + S.stoke * 0.50
            fp.dy = fp.dy + fp.vy * riseMult * dt
            -- Natural S-curve wave pinch pulling outer flame particles smoothly inward as they rise!
            local targetDx = math.sin(u * 5.2 - windPhase * 5.0 + fp.seed) * (2.4 * u) + sway * u
            fp.dx = fp.dx + (fp.vx + (targetDx - fp.dx) * (3.2 + u * 2.8) + mWindPush * u) * dt
            fp.vx = fp.vx * (0.92 ^ (dt * 60))

            local r, g, b, a, sz
            if u < 0.24 then
                -- Incandescent pale butter-yellow core nestled in the logs
                r, g, b = 1.00, 0.95, 0.68
                a = 0.94
                sz = 2
            elseif u < 0.50 then
                -- Vibrant golden-amber flame body
                local t = (u - 0.24) / 0.26
                r, g, b = 1.00, 0.95 - t * 0.26, 0.68 - t * 0.54
                a = 0.90
                sz = (i % 2 == 0) and 2 or 1.5
            elseif u < 0.78 then
                -- Blazing campfire orange curling tongues
                local t = (u - 0.50) / 0.28
                r, g, b = 1.00 - t * 0.04, 0.69 - t * 0.35, 0.14 - t * 0.08
                a = 0.85 * (1 - t * 0.25)
                sz = (u < 0.62 and (i % 3 == 0)) and 1.5 or 1
            else
                -- Razor-sharp 1px crimson-red flame tips pinching off into embers!
                local t = (u - 0.78) / 0.22
                r, g, b = 0.96 - t * 0.24, 0.34 - t * 0.22, 0.06 - t * 0.03
                a = 0.65 * (1 - t)
                sz = 1
            end

            fp.tex:SetSize(sz, sz)
            fp.tex:SetVertexColor(r, g, b, a * S.showFade)
            fp.tex:ClearAllPoints()
            fp.tex:SetPoint("CENTER", flameF, "BOTTOMLEFT", fireX + fp.dx, fp.dy)
            fp.tex:Show()
        end

        -- 3. Silky 8-Layer Clipped Campfire Radial Bloom + Tent Doorway Lantern Halo
        local haloScale = (0.94 + 0.10 * flk) * (1.0 + S.stoke * 0.26)
        for _, hr in ipairs(fireHaloRings) do
            hr.tex:ClearAllPoints()
            hr.tex:SetPoint("CENTER", haloF, "BOTTOMLEFT", fireX + sway * 0.35, 17)
            hr.tex:SetSize(hr.sz * haloScale, hr.sz * haloScale)
            hr.tex:SetVertexColor(1.00, 0.54, 0.12, hr.a * flk * (1.0 + S.stoke * 0.42) * S.showFade)
            hr.tex:Show()
        end
        for _, hr in ipairs(tentHaloRings) do
            if S.tentLit then
                local tFlk = 0.90 + 0.10 * math.sin(windPhase * 5.2 + 1.4)
                hr.tex:ClearAllPoints()
                hr.tex:SetPoint("CENTER", haloF, "BOTTOMLEFT", tentX, 13)
                hr.tex:SetSize(hr.sz, hr.sz)
                hr.tex:SetVertexColor(1.00, 0.70, 0.24, hr.a * tFlk * S.showFade)
                hr.tex:Show()
            else
                hr.tex:Hide()
            end
        end

        -- 4. Vivid, Crisp 1px Rising Ember Sparks & Subtle Woodsmoke Wisps!
        S.emberAcc = S.emberAcc + dt
        if S.emberAcc >= (S.stoke > 0.1 and 0.09 or 0.19) then
            S.emberAcc = 0
            local hot = (math.random() < 0.55)
            SpawnTrail(
                fireX + (-5 + math.random() * 10),
                18 + math.random() * 8,
                1.00, hot and 0.90 or 0.58, hot and 0.38 or 0.12,
                0.98, 1.35 + math.random() * 0.85, 20 + math.random() * 16, -7 + math.random() * 16
            )
        end
        S.smokeAcc = S.smokeAcc + dt
        if S.smokeAcc >= 0.42 then
            S.smokeAcc = 0
            SpawnTrail(
                fireX + (-2 + math.random() * 4),
                24,
                0.56, 0.60, 0.68,
                0.24, 1.6 + math.random() * 0.6, 13 + math.random() * 6, 4 + math.random() * 6
            )
        end

        -- 5. Twinkling High Summer Night Stars + Occasional Dreamy Shooting Star!
        local starN = math.min(count, 18)
        for i = 1, starN do
            local p = items[i]
            p.phase = p.phase + dt * p.pulseFreq
            local tw = 0.14 + 0.86 * (0.5 + 0.5 * math.sin(p.phase)) ^ 1.8
            p.core:SetVertexColor(p.r, p.g, p.b, tw * S.showFade)
        end

        local hostW = fw + padX * 2
        if S.meteorActive then
            S.meteorAge = S.meteorAge + dt
            if S.meteorAge >= S.meteorLife or S.meteorY < 32 or S.meteorX < 4 or S.meteorX > hostW - 4 then
                S.meteorActive = false
                meteorTex:Hide()
                S.meteorCd = 5.0 + math.random() * 5.5
            else
                S.meteorX = S.meteorX + S.meteorVx * dt
                S.meteorY = S.meteorY + S.meteorVy * dt
                local mt = S.meteorAge / S.meteorLife
                local ma = (mt < 0.15) and (mt / 0.15) or (1 - ((mt - 0.15) / 0.85))
                meteorTex:ClearAllPoints()
                meteorTex:SetPoint("CENTER", flameF, "BOTTOMLEFT", S.meteorX, S.meteorY)
                meteorTex:SetVertexColor(1.00, 0.98, 0.88, math.max(0, ma) * S.showFade)
                S.meteorTrailAcc = S.meteorTrailAcc + dt
                if S.meteorTrailAcc >= 0.018 then
                    S.meteorTrailAcc = 0
                    SpawnTrail(S.meteorX, S.meteorY, 0.86, 0.94, 1.00, math.max(0, ma * 0.72), 0.30, 0, 0)
                end
            end
        else
            S.meteorCd = S.meteorCd - dt
            if S.meteorCd <= 0 then
                local dir = (math.random() < 0.75) and 1 or -1
                S.meteorActive = true
                S.meteorX = (dir == 1) and (padX + math.random() * (fw * 0.45)) or (padX + fw * (0.55 + math.random() * 0.45))
                S.meteorY = stripH * (0.72 + math.random() * 0.24)
                S.meteorVx = dir * (140 + math.random() * 70)
                S.meteorVy = -(44 + math.random() * 30)
                S.meteorAge = 0
                S.meteorLife = 0.46 + math.random() * 0.24
                S.meteorTrailAcc = 0
                meteorTex:Show()
            end
        end
    end

    return api
end

function VF:AttachSpringEffect(targetFrame, opts)
    opts = opts or {}
    local stripH = opts.stripH or 110
    local padX = opts.padX or 28
    local count = opts.count or 24
    local drainOnHide = opts.drainOnHide and true or false
    local getBottomAnchor = opts.getBottomAnchor

    local host = CreateFrame("Frame", nil, drainOnHide and UIParent or targetFrame)
    host:SetFrameStrata(targetFrame:GetFrameStrata() or "MEDIUM")
    host:SetFrameLevel((targetFrame:GetFrameLevel() or 10) + 4)
    host:SetPoint("BOTTOMLEFT", targetFrame, "TOPLEFT", -padX, -2)
    host:SetPoint("BOTTOMRIGHT", targetFrame, "TOPRIGHT", padX, -2)
    host:SetHeight(stripH)
    host:EnableMouse(false)
    host:Hide()

    local items = {}
    for i = 1, count do
        local glow = host:CreateTexture(nil, "ARTWORK")
        glow:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
        glow:SetBlendMode("ADD")
        glow:Hide()

        local core = host:CreateTexture(nil, "OVERLAY")
        core:SetTexture("Interface\\Buttons\\WHITE8x8")
        core:SetBlendMode("BLEND")
        if core.SetSnapToPixelGrid then core:SetSnapToPixelGrid(true) end
        if core.SetTexelSnappingBias then core:SetTexelSnappingBias(0) end
        core:Hide()

        items[i] = {
            glow = glow,
            core = core,
            x = 0,
            y = 0,
            vx = 0,
            vy = 0,
            phase = 0,
            freq = 1,
            sway = 10,
            age = 0,
            life = 5,
            resting = false,
            restAge = 0,
            liftThreshold = 0.5,
            blownAway = false,
            r = 1,
            g = 1,
            b = 1,
            w = 2,
            h = 2,
            pulseFreq = 2.5,
            trailAcc = 0,
        }
    end

    -- Crisp 1px trail pool (used for pollen, firefly dust, rising campfire embers, candle smoke & rain splashes!)
    local trailPoolSize = count * 3
    local trails = {}
    for i = 1, trailPoolSize do
        local tTex = host:CreateTexture(nil, "OVERLAY")
        tTex:SetTexture("Interface\\Buttons\\WHITE8x8")
        tTex:SetBlendMode("ADD")
        if tTex.SetSnapToPixelGrid then tTex:SetSnapToPixelGrid(true) end
        if tTex.SetTexelSnappingBias then tTex:SetTexelSnappingBias(0) end
        tTex:SetSize(1, 1)
        tTex:Hide()
        trails[i] = { tex = tTex, active = false, x = 0, y = 0, age = 0, life = 0.45, r = 1, g = 1, b = 1, a0 = 0.5, vy = -3 }
    end

    local function SpawnSparkleTrail(x, y, r, g, b, a0, life, vy, vx)
        for i = 1, trailPoolSize do
            local tr = trails[i]
            if not tr.active then
                tr.active = true
                tr.x, tr.y = x, y
                tr.age, tr.life = 0, life or (0.42 + math.random() * 0.25)
                tr.r, tr.g, tr.b, tr.a0 = r, g, b, a0
                tr.vy = vy or -3
                tr.vx = vx or 0
                tr.tex:SetVertexColor(r, g, b, a0)
                tr.tex:ClearAllPoints()
                tr.tex:SetPoint("CENTER", host, "BOTTOMLEFT", x, y)
                tr.tex:Show()
                return
            end
        end
    end

    local hw    = CreateHalloweenCandlesBats(host, targetFrame, padX, drainOnHide, SpawnSparkleTrail, getBottomAnchor)
    local aut   = CreateAutumnPumpkinsHedgehog(host, targetFrame, padX, stripH, SpawnSparkleTrail)
    local sum2  = CreateSummerBeachV2(host, targetFrame, padX, stripH)
    local snf   = CreateSummerNightFireflies(host, targetFrame, padX, stripH, SpawnSparkleTrail) -- Official Spring Night (Firefly Pond)
    local spr2  = CreateSpringMeadowV2(host, targetFrame, padX, stripH, SpawnSparkleTrail)       -- Official Spring Day (Meadow & Butterflies)
    local camp2 = CreateSummerNightCampfireV2(host, targetFrame, padX, stripH, SpawnSparkleTrail) -- Official Summer Night (Campfire & Tent)

    local running = false
    local draining = false
    local activeMode = nil
    local windPhase = 0
    local gustCooldown = 6.0
    local gustTimer = 0
    local gustDur = 1.6
    local gustPeak = 0.7
    local gustPower = 0

    local function OnUpdate(_, elapsed)
        local dt = math.min(0.05, elapsed or 0.016)
        if draining then
            for i = 1, trailPoolSize do
                local tr = trails[i]
                if tr.active then
                    tr.age = tr.age + dt
                    if tr.age >= tr.life then
                        tr.active = false; tr.tex:Hide()
                    else
                        local u = tr.age / tr.life
                        tr.x = tr.x + ((tr.vx or 0) + math.sin(tr.age * 5.2 + i) * 6) * dt
                        tr.y = tr.y + (tr.vy or 14) * dt
                        tr.tex:SetVertexColor(tr.r, tr.g, tr.b, tr.a0 * (1 - u) * (1 - u))
                        tr.tex:ClearAllPoints()
                        tr.tex:SetPoint("CENTER", host, "BOTTOMLEFT", tr.x, tr.y)
                    end
                end
            end
            if not hw:UpdateDrain(dt) then
                draining = false
                running = false
                activeMode = nil
                hw:Hide()
                host:SetScript("OnUpdate", nil)
                host:Hide()
            end
            return
        end
        if not running or not targetFrame:IsShown() then
            host:SetScript("OnUpdate", nil)
            host:Hide()
            hw:Hide()
            aut:Hide()
            sum2:Hide()
            snf:Hide()
            spr2:Hide()
            camp2:Hide()
            running = false
            return
        end

        windPhase = windPhase + dt * 0.75
        local fw = math.max(120, targetFrame:GetWidth() or 270)

        if activeMode == "springday" then
            -- Spring Day: Wind-rippled grass meadow, wildflowers, interactive bees & butterflies + pollen trails!
            for i = 1, trailPoolSize do
                local tr = trails[i]
                if tr.active then
                    tr.age = tr.age + dt
                    if tr.age >= tr.life then
                        tr.active = false
                        tr.tex:Hide()
                    else
                        local u = tr.age / tr.life
                        tr.x = tr.x + (tr.vx or 0) * dt
                        tr.y = tr.y + (tr.vy or 6) * dt
                        tr.tex:SetVertexColor(tr.r, tr.g, tr.b, tr.a0 * (1 - u) * (1 - u))
                        tr.tex:ClearAllPoints()
                        tr.tex:SetPoint("CENTER", host, "BOTTOMLEFT", tr.x, tr.y)
                    end
                end
            end
            spr2:Update(dt, fw, windPhase, items, count)
        elseif activeMode == "springnight" then
            -- Spring Night: Moonlit lily-pad pond, asymmetric cattails & 7-layer glowing fireflies!
            for i = 1, trailPoolSize do
                local tr = trails[i]
                if tr.active then
                    tr.age = tr.age + dt
                    if tr.age >= tr.life then
                        tr.active = false
                        tr.tex:Hide()
                    else
                        local fade = 1 - (tr.age / tr.life)
                        tr.x = tr.x + (tr.vx or 0) * dt
                        tr.y = tr.y + (tr.vy or -4) * dt
                        tr.tex:SetVertexColor(tr.r, tr.g, tr.b, tr.a0 * fade * fade)
                        tr.tex:ClearAllPoints()
                        tr.tex:SetPoint("CENTER", host, "BOTTOMLEFT", tr.x, tr.y)
                    end
                end
            end
            snf:Update(dt, fw, windPhase)
        elseif activeMode == "summerday" then
            sum2:Update(dt, fw, windPhase, items, count)
        elseif activeMode == "summernight" then
            -- Summer Night: 1px scout tent, 1px live particle campfire, pines, rising embers & shooting star!
            for i = 1, trailPoolSize do
                local tr = trails[i]
                if tr.active then
                    tr.age = tr.age + dt
                    if tr.age >= tr.life then
                        tr.active = false
                        tr.tex:Hide()
                    else
                        local u = tr.age / tr.life
                        local swayX = (tr.vy and tr.vy > 0) and (math.sin(tr.age * 4.8 + i) * 7) or 0
                        tr.x = tr.x + ((tr.vx or 0) + swayX) * dt
                        tr.y = tr.y + (tr.vy or 0) * dt
                        tr.tex:SetVertexColor(tr.r, tr.g, tr.b, tr.a0 * (1 - u) * (1 - u))
                        tr.tex:ClearAllPoints()
                        tr.tex:SetPoint("CENTER", host, "BOTTOMLEFT", tr.x, tr.y)
                    end
                end
            end
            camp2:Update(dt, fw, windPhase, items, count)
        elseif activeMode == "halloween" then
            if gustTimer > 0 then
                gustTimer = gustTimer - dt
                gustPower = math.sin((1 - math.max(0, gustTimer / gustDur)) * math.pi) * gustPeak
            else
                gustPower = 0
                gustCooldown = gustCooldown - dt
                if gustCooldown <= 0 then
                    gustDur = 1.4 + math.random() * 1.0
                    gustPeak = 0.35 + math.random() * 0.55
                    gustTimer = gustDur
                    gustCooldown = 4.0 + math.random() * 4.5
                end
            end
            for i = 1, trailPoolSize do
                local tr = trails[i]
                if tr.active then
                    tr.age = tr.age + dt
                    if tr.age >= tr.life then
                        tr.active = false
                        tr.tex:Hide()
                    else
                        local u = tr.age / tr.life
                        tr.x = tr.x + ((tr.vx or 0) + math.sin(tr.age * 5.2 + i) * 6) * dt
                        tr.y = tr.y + (tr.vy or 14) * dt
                        local fade = (1 - u) * (1 - u)
                        tr.tex:SetVertexColor(tr.r, tr.g, tr.b, tr.a0 * fade)
                        tr.tex:ClearAllPoints()
                        tr.tex:SetPoint("CENTER", host, "BOTTOMLEFT", tr.x, tr.y)
                    end
                end
            end
            hw:Update(dt, fw, gustPower)
        elseif activeMode == "autumnday" or activeMode == "autumnnight" then
            if activeMode == "autumnnight" then
                -- Parabolic gravity splash droplets for autumn pixel rain!
                for i = 1, trailPoolSize do
                    local tr = trails[i]
                    if tr.active then
                        tr.age = tr.age + dt
                        if tr.age >= tr.life or tr.y < 0.5 then
                            tr.active = false
                            tr.tex:Hide()
                        else
                            local u = tr.age / tr.life
                            tr.vy = (tr.vy or 24) - 180 * dt
                            tr.x = tr.x + (tr.vx or 0) * dt
                            tr.y = tr.y + tr.vy * dt
                            tr.tex:SetVertexColor(tr.r, tr.g, tr.b, tr.a0 * (1 - u))
                            tr.tex:ClearAllPoints()
                            tr.tex:SetPoint("CENTER", host, "BOTTOMLEFT", tr.x, tr.y)
                        end
                    end
                end
            end
            aut:Update(dt, fw, windPhase, items, count)
        end
    end

    local ctrl = {}
    function ctrl:Stop()
        running = false
        draining = false
        activeMode = nil
        hw:Hide()
        aut:Hide()
        sum2:Hide()
        snf:Hide()
        spr2:Hide()
        camp2:Hide()
        host:SetScript("OnUpdate", nil)
        for i = 1, count do
            items[i].glow:Hide()
            items[i].core:Hide()
        end
        for i = 1, trailPoolSize do
            trails[i].active = false
            trails[i].tex:Hide()
        end
        host:Hide()
    end

    function ctrl:FlutterBats()
        if running and (not draining) and activeMode == "halloween" then
            hw:FlutterBats()
        end
    end

    function ctrl:Drain()
        if running and activeMode == "halloween" and drainOnHide then
            if not draining then
                draining = true
                hw:Drain()
            end
            return
        end
        self:Stop()
    end

    function ctrl:Start()
        local mode = VF:GetSpringMode()
        if not mode or not targetFrame:IsShown() then
            self:Stop()
            return
        end
        host:Show()
        if running and (not draining) and activeMode == mode then return end
        local wasDrainingHalloween = (draining and activeMode == "halloween" and mode == "halloween")
        draining = false
        activeMode = mode
        running = true
        gustCooldown = 5.5
        gustTimer = 0
        gustPeak = 0.7
        gustPower = 0
        if not wasDrainingHalloween then
            for i = 1, trailPoolSize do
                trails[i].active = false
                trails[i].tex:Hide()
            end
        end
        local fw = math.max(120, targetFrame:GetWidth() or 270)
        if mode == "springday" then
            hw:Hide(); aut:Hide(); sum2:Hide(); snf:Hide(); camp2:Hide()
            spr2:Show(fw, items, count)
        elseif mode == "springnight" then
            hw:Hide(); aut:Hide(); sum2:Hide(); spr2:Hide(); camp2:Hide()
            snf:Show(fw, items, count)
        elseif mode == "summerday" then
            hw:Hide(); aut:Hide(); snf:Hide(); spr2:Hide(); camp2:Hide()
            sum2:Show(fw, items, count)
        elseif mode == "summernight" then
            hw:Hide(); aut:Hide(); sum2:Hide(); snf:Hide(); spr2:Hide()
            camp2:Show(fw, items, count)
        elseif mode == "halloween" then
            aut:Hide(); sum2:Hide(); snf:Hide(); spr2:Hide(); camp2:Hide()
            for i = 1, count do
                items[i].glow:Hide()
                items[i].core:Hide()
            end
            if wasDrainingHalloween then
                hw:ResumeFromDrain()
            else
                hw:Show()
            end
        elseif mode == "autumnday" or mode == "autumnnight" then
            hw:Hide(); sum2:Hide(); snf:Hide(); spr2:Hide(); camp2:Hide()
            aut:Show(mode == "autumnnight", fw, items, count)
        else
            hw:Hide(); aut:Hide(); sum2:Hide(); snf:Hide(); spr2:Hide(); camp2:Hide()
        end
        host:SetScript("OnUpdate", OnUpdate)
    end

    return ctrl
end
