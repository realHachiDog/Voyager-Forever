-- Voyager: Forever - Core/TransitEngine.lua
-- Standalone Transit Engine: consensus-clustering local calibration, schedule math,
-- /vf drift millisecond period telemetry, and live ride/platform observer.

local _, VF = ...
VF.Transit = {}
local Transit = VF.Transit

local DOCK_DETECTION_RADIUS = 38
local AGREE = 4000
local AGREE_LIFT = 1000
local FRESH_THRESHOLD_SEC = 2700 -- 45 min

local docks = {}
local lastPos = nil
local lastSpeed = 0
local rideSamples = {}
local timedRides = {}
local lastBoardingSignal = {}
local lastDepartSoundSignal = {}

-- High-Precision Sub-Millisecond Server Clock (strictly GetServerTime(), never local time())
local serverTimeOffset = nil
local lastServerSec = nil

local function GetServerTimeMs()
    local s = (GetServerTime and GetServerTime()) or 0
    local g = (GetTime and GetTime()) or 0
    if not serverTimeOffset or (lastServerSec and s > lastServerSec) then
        serverTimeOffset = s - g
        lastServerSec = s
    elseif not lastServerSec then
        lastServerSec = s
        serverTimeOffset = s - g
    end
    return math.floor((g + serverTimeOffset) * 1000 + 0.5)
end
Transit.GetServerTimeMs = GetServerTimeMs

local function isSecret(v)
    return v ~= nil and issecretvalue ~= nil and issecretvalue(v) and true or false
end

local function GetPlayerWorldPos()
    if UnitPosition then
        local ok, x, y, z, inst = pcall(UnitPosition, "player")
        if ok and type(x) == "number" and type(y) == "number" and not isSecret(x) and not isSecret(y) then
            return x, y, (type(z) == "number" and not isSecret(z)) and z or 0, inst
        end
    end
    return nil, nil, nil, nil
end

local function GetPlayerOwnSpeed()
    if InCombatLockdown and InCombatLockdown() then return 0 end
    if not GetUnitSpeed then return 0 end
    local ok, s = pcall(GetUnitSpeed, "player")
    if not ok or type(s) ~= "number" or isSecret(s) then return 0 end
    return s
end

local function GetPlayerWorldSpeed(ux, uy, uz, uinst)
    local now = GetTime()
    if not lastPos or lastPos.inst ~= uinst then
        lastPos = { x = ux, y = uy, z = uz or 0, inst = uinst, time = now }
        lastSpeed = 0
        return 0
    end
    local dt = now - lastPos.time
    if dt < 0.25 then return lastSpeed end
    local dx = ux - lastPos.x
    local dy = uy - lastPos.y
    local dz = (uz or 0) - (lastPos.z or 0)
    lastSpeed = math.sqrt(dx * dx + dy * dy + dz * dz) / dt
    lastPos = { x = ux, y = uy, z = uz or 0, inst = uinst, time = now }
    return lastSpeed
end

-- ============================================================================
-- Geometric Phase & Consensus-Clustering Calibration
-- ============================================================================
local function phases(route, map, x, y, z, out)
    out = out or {}
    -- Tight 28 yd corridor prevents neighboring zeppelin towers/platforms (e.g. Org->UC vs Org->STV) from cross-contaminating!
    local near = (route.kind == "lift" and 12 or 28)
    local nearSq = near * near
    local frames = route and route.frames
    if not frames or #frames < 2 then return out end

    for i = 1, #frames - 1 do
        local a, b = frames[i], frames[i + 1]
        if a[3] == map and (a[6] or 0) == 0 then
            local dx = b[4] - a[4]
            local dy = b[5] - a[5]
            local dz, oz = 0, 0
            if z and a[7] and b[7] then
                dz = b[7] - a[7]
                oz = z - a[7]
            end
            local lenSq = dx * dx + dy * dy + dz * dz
            if lenSq > 0 then
                local t = math.min(1, math.max(0, ((x - a[4]) * dx + (y - a[5]) * dy + oz * dz) / lenSq))
                if t > 0 and t < 1 then
                    local px = a[4] + t * dx - x
                    local py = a[5] + t * dy - y
                    local pz = t * dz - oz
                    if px * px + py * py + pz * pz <= nearSq then
                        out[#out + 1] = a[2] + t * (b[1] - a[2])
                    end
                end
            end
        end
    end
    return out
end

local function fitEpoch(route, samples)
    if not route or not route.period or not samples or #samples == 0 then return nil, 0 end
    local period, offsets = route.period, {}
    local fit = route.fit or {}
    local agree = (route.kind == "lift" and AGREE_LIFT or AGREE)
    for _, sample in ipairs(samples) do
        if sample.phases then
            for _, p in ipairs(sample.phases) do
                offsets[#offsets + 1] = { offset = (sample.now - p) % period, now = sample.now }
            end
        end
    end
    local best, support = nil, 0
    for _, center in ipairs(offsets) do
        local members, sum, first, last = 0, 0, 999999999999, -999999999999
        for _, other in ipairs(offsets) do
            local delta = (other.offset - center.offset + period / 2) % period - period / 2
            if delta <= agree / 2 and delta >= -agree / 2 then
                members = members + 1
                sum = sum + delta
                if other.now < first then first = other.now end
                if other.now > last then last = other.now end
            end
        end
        if members > support and (last - first) >= (fit.span or 25000) then
            best = (center.offset + sum / members) % period
            support = members
        end
    end
    if support < (fit.samples or 8) then return nil, support end
    return best, support
end

local function visit(period, stop, phase)
    local arrive = stop[1]
    local stay = (stop[2] - arrive) % period
    local since = (phase - arrive) % period
    if since < stay then
        return 0, stay - since
    end
    local arriveIn = (arrive - phase) % period
    return arriveIn, arriveIn + stay
end

local SIDES = { a = "a", b = "b", top = "a", bottom = "b" }

local TRAM_SISTER_ROUTE = {
    ["tram-176080"] = "tram-176082",
    ["tram-176082"] = "tram-176080",
}

local function soonest(s, side, nowMs, preOverride)
    local from = SIDES[side] or "a"
    local preSec = (preOverride ~= nil) and preOverride or (s.pre or 0)
    local t = nowMs + (preSec * 1000)
    local routes = VF.Data and VF.Data.TransitRoutes
    local bestD, bestA, bestRouteId, bestTier, bestAge
    for _, part in ipairs(s.routes or {}) do
        local rId = part.route
        local route = routes and routes[rId]
        local anchor = route and VF.Database and VF.Database:GetSighting(rId)
        if (not anchor or not anchor.epochMs) and TRAM_SISTER_ROUTE[rId] and VF.Database then
            anchor = VF.Database:GetSighting(TRAM_SISTER_ROUTE[rId])
        end
        if anchor and anchor.epochMs then
            local phase = (t - anchor.epochMs) % route.period
            for _, i in ipairs(part[from] or {}) do
                local stop = route.stops and route.stops[i]
                if stop then
                    local arriveIn, departIn = visit(route.period, stop, phase)
                    if not bestD or departIn < bestD then
                        bestD = departIn
                        bestA = arriveIn
                        bestRouteId = rId
                        bestTier = anchor.tier
                        bestAge = math.max(0, GetServerTime() - (anchor.seenAt or 0))
                    end
                end
            end
        end
    end
    return bestD, bestA, bestRouteId, bestTier, bestAge
end

-- ============================================================================
-- /vf drift Telemetry (Measures real per-cycle ms drift between Tier 1 rides)
-- ============================================================================
function Transit:RecordDriftObservation(routeId, epochMs, seenAt)
    if not VF.db then return end
    local route = VF.Data and VF.Data.TransitRoutes and VF.Data.TransitRoutes[routeId]
    if not route or not route.period or route.period <= 0 then return end
    VF.db.driftSamples = VF.db.driftSamples or {}
    local prev = VF.db.driftSamples[routeId]
    if prev and prev.seenAt and prev.epochMs then
        local dtSec = seenAt - prev.seenAt
        if dtSec >= 3600 and dtSec <= 28800 then
            local cycles = dtSec / (route.period / 1000)
            local dMs = (epochMs - prev.epochMs + route.period / 2) % route.period - route.period / 2
            -- Ignore server restarts (> 35s jump)
            if math.abs(dMs) < 35000 and cycles >= 1 then
                local msPerCycle = dMs / cycles
                prev.lastMsPerCycle = msPerCycle
                prev.lastDtSec = dtSec
                prev.lastDeltaMs = dMs
                prev.recommendedPeriod = math.floor(route.period + msPerCycle + 0.5)
            end
        end
    end
    VF.db.driftSamples[routeId] = VF.db.driftSamples[routeId] or {}
    VF.db.driftSamples[routeId].epochMs = epochMs
    VF.db.driftSamples[routeId].seenAt = seenAt
end

function Transit:PrintDriftReport()
    local samples = VF.db and VF.db.driftSamples
    local found = false
    if samples then
        for routeId, d in pairs(samples) do
            if d.lastMsPerCycle then
                found = true
                local route = VF.Data and VF.Data.TransitRoutes and VF.Data.TransitRoutes[routeId]
                local curP = route and route.period or 0
                VF:Print(string.format("%s: %+.1f ms/cycle (delta %+.1fs over %.1fh) | period %d -> %d ms",
                    routeId, d.lastMsPerCycle, (d.lastDeltaMs or 0) / 1000, (d.lastDtSec or 0) / 3600,
                    curP, d.recommendedPeriod or curP))
            end
        end
    end
    if not found then
        VF:Print(VF.L["DRIFT_NONE"])
    end
end

-- ============================================================================
-- Public Schedule Queries
-- ============================================================================
function Transit:GetNextArrival(serviceId, side)
    side = side or "a"
    local s = VF.Data and VF.Data.TransitServices and VF.Data.TransitServices[serviceId]
    if s then
        local preOverride = nil
        if serviceId == "tram-stormwind-ironforge" then
            local _, _, _, inst = GetPlayerWorldPos()
            if inst == 369 then preOverride = 0 end
        end
        local d, a, rId, tier, age = soonest(s, side, GetServerTimeMs(), preOverride)
        if d then
            local arrSec = math.max(0, math.floor((a / 1000) + 0.5))
            local depSec = math.max(0, math.floor((d / 1000) + 0.5))
            return arrSec, depSec, true, tier, rId, age
        end
    end
    local avgWait = (s and s.wait and s.wait[side]) or 68
    return avgWait, avgWait + 15, false, nil, nil, nil
end

function Transit:GetCaption(serviceId, side)
    local L = VF.L
    local arrSec, depSec, isTimed = self:GetNextArrival(serviceId, side)
    if not isTimed then
        return L["NO_DATA"]
    end
    if arrSec == 0 then
        return string.format(L["BOARDING_FMT"], VF:FormatTime(depSec or 15))
    end
    return string.format(L["ARRIVES_DEPARTS_FMT"], VF:FormatTime(arrSec), VF:FormatTime(depSec or arrSec))
end

-- ============================================================================
-- Dock Index & Local City Departures
-- ============================================================================
function Transit:BuildDockIndex()
    docks = {}
    for _, t in ipairs((VF.Data and VF.Data.Transports) or {}) do
        if t.a then
            docks[#docks + 1] = {
                serviceId = t.id, kind = t.kind or "boat", side = "a",
                stationName = t.a[1], destinationName = (t.b and t.b[1]) or VF.L["DESTINATION_DEFAULT"],
                continent = t.a[2], wx = t.a[3], wy = t.a[4], mapId = t.a[5],
                dockX = t.a[6], dockY = t.a[7], waitSec = t.waitA or 180, rideSec = t.ab or 120,
                circuit = t.circuit, nextLeg = t.nextLeg, faction = t.faction or 3,
            }
        end
        if t.b and not t.oneWay then
            docks[#docks + 1] = {
                serviceId = t.id, kind = t.kind or "boat", side = "b",
                stationName = t.b[1], destinationName = (t.a and t.a[1]) or VF.L["DESTINATION_DEFAULT"],
                continent = t.b[2], wx = t.b[3], wy = t.b[4], mapId = t.b[5],
                dockX = t.b[6], dockY = t.b[7], waitSec = t.waitB or 180, rideSec = t.ba or 120,
                faction = t.faction or 3,
            }
        end
    end
end

-- ============================================================================
-- 4-Point Pier Polygon Zones (Precision Fade-In on Pier, Multi-Boat & Branches)
-- ============================================================================
local PIER_ZONES = {
    {
        name = "Stormwind Harbor",
        inst = 0,
        services = {
            { serviceId = "boat-stormwind-auberdine", side = "a" },
        },
        pts = { {-8616.9, 1238.0}, {-8588.9, 1253.0}, {-8632.0, 1338.2}, {-8659.3, 1323.7} },
    },
    {
        name = "Auberdine [1] Menethil",
        inst = 1,
        services = {
            { serviceId = "boat-auberdine-menethil", side = "a", badge = "[1] " },
        },
        pts = { {6487.2, 787.9}, {6416.3, 810.4}, {6421.5, 827.7}, {6492.8, 805.3} },
    },
    {
        name = "Auberdine [2] Stormwind",
        inst = 1,
        services = {
            { serviceId = "boat-stormwind-auberdine", side = "b", badge = "[2] " },
        },
        pts = { {6493.0, 804.7}, {6535.1, 932.3}, {6552.8, 926.4}, {6510.9, 800.2} },
    },
    {
        name = "Auberdine [3] Rut'theran",
        inst = 1,
        services = {
            { serviceId = "boat-auberdine-ruttheran", side = "a", badge = "[3] " },
        },
        pts = { {6511.2, 799.9}, {6585.7, 776.4}, {6580.1, 758.5}, {6505.3, 782.5} },
    },
    {
        name = "Auberdine (Main Pier)",
        inst = 1,
        services = {
            { serviceId = "boat-auberdine-menethil",  side = "a", badge = "[1] " },
            { serviceId = "boat-stormwind-auberdine", side = "b", badge = "[2] " },
            { serviceId = "boat-auberdine-ruttheran", side = "a", badge = "[3] " },
        },
        pts = { {6411.2, 559.9}, {6493.4, 805.2}, {6510.6, 799.9}, {6428.2, 554.2} },
    },
    {
        name = "Rut'theran Village (Seg 1)",
        inst = 1,
        services = { { serviceId = "boat-auberdine-ruttheran", side = "b" } },
        pts = { {8667.8, 980.4}, {8631.9, 995.9}, {8637.0, 1006.7}, {8672.3, 991.4} },
    },
    {
        name = "Rut'theran Village (Seg 2)",
        inst = 1,
        services = { { serviceId = "boat-auberdine-ruttheran", side = "b" } },
        pts = { {8632.2, 996.1}, {8597.4, 1006.4}, {8600.8, 1017.8}, {8637.5, 1006.5} },
    },
    {
        name = "Rut'theran Village (Seg 3)",
        inst = 1,
        services = { { serviceId = "boat-auberdine-ruttheran", side = "b" } },
        pts = { {8597.4, 1006.4}, {8544.3, 1015.5}, {8546.0, 1027.6}, {8600.7, 1017.8} },
    },
    {
        name = "Menethil [1] Southshore/Auberdine (Seg 1)",
        inst = 0,
        services = { { serviceId = "boat-menethil-southshore", side = "a", badge = "[1] " } },
        pts = { {-3743.5, -708.9}, {-3787.0, -633.2}, {-3770.4, -623.2}, {-3723.9, -696.7} },
    },
    {
        name = "Menethil [1] Southshore/Auberdine (Seg 2)",
        inst = 0,
        services = { { serviceId = "boat-menethil-southshore", side = "a", badge = "[1] " } },
        pts = { {-3758.8, -642.9}, {-3770.4, -623.2}, {-3718.5, -594.4}, {-3708.4, -611.8} },
    },
    {
        name = "Menethil [1] Southshore/Auberdine (Seg 3)",
        inst = 0,
        services = { { serviceId = "boat-menethil-southshore", side = "a", badge = "[1] " } },
        pts = { {-3737.6, -604.4}, {-3751.8, -580.1}, {-3729.2, -567.4}, {-3718.5, -594.3} },
    },
    {
        name = "Menethil [1] Southshore/Auberdine (Seg 4)",
        inst = 0,
        services = { { serviceId = "boat-menethil-southshore", side = "a", badge = "[1] " } },
        pts = { {-3720.5, -591.2}, {-3716.7, -589.0}, {-3729.3, -567.4}, {-3733.9, -570.0} },
    },
    {
        name = "Menethil [2] Theramore (Seg 1)",
        inst = 0,
        services = { { serviceId = "boat-menethil-theramore", side = "a", badge = "[2] " } },
        pts = { {-3837.2, -765.6}, {-3926.3, -620.2}, {-3907.9, -608.7}, {-3818.7, -755.6} },
    },
    {
        name = "Menethil [2] Theramore (Seg 2)",
        inst = 0,
        services = { { serviceId = "boat-menethil-theramore", side = "a", badge = "[2] " } },
        pts = { {-3906.7, -608.1}, {-3858.3, -579.4}, {-3847.6, -597.8}, {-3897.1, -626.3} },
    },
    {
        name = "Menethil [2] Theramore (Seg 3)",
        inst = 0,
        services = { { serviceId = "boat-menethil-theramore", side = "a", badge = "[2] " } },
        pts = { {-3904.9, -606.6}, {-3907.3, -602.2}, {-3887.4, -590.7}, {-3884.5, -596.1} },
    },
    {
        name = "Menethil Harbor (Main Pier)",
        inst = 0,
        services = {
            { serviceId = "boat-menethil-southshore", side = "a", badge = "[1] " },
            { serviceId = "boat-menethil-theramore",  side = "a", badge = "[2] " },
        },
        pts = { {-3722.3, -696.8}, {-3710.2, -713.8}, {-3827.9, -784.8}, {-3836.7, -766.5} },
    },
    {
        name = "Theramore Isle (Seg 1)",
        inst = 1,
        services = { { serviceId = "boat-menethil-theramore", side = "b" } },
        pts = { {-3955.1, -4744.2}, {-3934.7, -4722.7}, {-3919.8, -4738.2}, {-3940.3, -4759.3} },
    },
    {
        name = "Theramore Isle (Seg 2)",
        inst = 1,
        services = { { serviceId = "boat-menethil-theramore", side = "b" } },
        pts = { {-3940.3, -4759.3}, {-3954.0, -4775.9}, {-4052.5, -4679.3}, {-4037.8, -4664.2} },
    },
    {
        name = "Theramore Isle (Seg 3)",
        inst = 1,
        services = { { serviceId = "boat-menethil-theramore", side = "b" } },
        pts = { {-3994.5, -4733.9}, {-3999.2, -4738.1}, {-4015.0, -4723.6}, {-4010.2, -4718.6} },
    },
    {
        name = "Theramore Isle (Seg 4)",
        inst = 1,
        services = { { serviceId = "boat-menethil-theramore", side = "b" } },
        pts = { {-3997.9, -4705.2}, {-3892.8, -4595.4}, {-3877.1, -4610.1}, {-3981.5, -4719.9} },
    },
    {
        name = "Southshore",
        inst = 0,
        services = { { serviceId = "boat-southshore-auberdine", side = "a" } },
        pts = { {-1090.3, -541.6}, {-972.0, -533.5}, {-970.4, -551.1}, {-1088.7, -562.7} },
    },
    {
        name = "Valanaar Skydocks (Dalaran)",
        inst = 2991,
        services = { { serviceId = "airship-zephras-dalaran", side = "a" } },
        pts = { {1951.9, 631.8}, {1961.2, 615.9}, {1864.3, 561.0}, {1855.7, 576.6} },
    },
    {
        name = "Valanaar Skydocks (Mulgore)",
        inst = 2991,
        services = { { serviceId = "airship-zephras-mulgore", side = "a" } },
        pts = { {2004.6, 985.4}, {1957.2, 1001.2}, {1962.8, 1018.6}, {2010.9, 1001.8} },
    },
    {
        name = "Dalaran Airship Dock (Seg 1)",
        inst = 0,
        services = { { serviceId = "airship-zephras-dalaran", side = "b" } },
        pts = { {535.3, 419.9}, {481.1, 391.5}, {468.4, 430.4}, {528.8, 440.3} },
    },
    {
        name = "Dalaran Airship Dock (Seg 2)",
        inst = 0,
        services = { { serviceId = "airship-zephras-dalaran", side = "b" } },
        pts = { {528.2, 439.7}, {462.1, 473.6}, {468.1, 430.4}, {501.8, 429.6} },
    },
    {
        name = "Dalaran Airship Dock (Seg 3)",
        inst = 0,
        services = { { serviceId = "airship-zephras-dalaran", side = "b" } },
        pts = { {534.3, 420.0}, {503.8, 356.0}, {480.6, 391.4}, {507.6, 412.1} },
    },
    {
        name = "Mulgore Airship Dock (Skywatcher Plateau)",
        inst = 1,
        ordered = true,
        services = { { serviceId = "airship-zephras-mulgore", side = "b" } },
        pts = { {-795.4, 374.4}, {-750.2, 405.7}, {-741.8, 393.6}, {-786.2, 361.8} },
    },
    {
        name = "Ratchet",
        inst = 1,
        ordered = true,
        services = { { serviceId = "boat-bootybay-ratchet", side = "b" } },
        pts = { {-955.0, -3762.5}, {-990.6, -3821.1}, {-982.0, -3827.1}, {-989.7, -3836.2}, {-1007.1, -3824.4}, {-963.8, -3756.1} },
    },
    {
        name = "Booty Bay",
        inst = 0,
        ordered = true,
        services = { { serviceId = "boat-bootybay-ratchet", side = "a" } },
        pts = { {-14293.3, 513.4}, {-14309.9, 519.6}, {-14293.1, 563.7}, {-14281.7, 571.1}, {-14277.0, 569.8}, {-14274.3, 556.0} },
    },
    {
        name = "Steamwheedle Port",
        inst = 1,
        ordered = true,
        services = { { serviceId = "boat-tanaris-powderfuse", side = "a" } },
        pts = { {-6949.1, -4845.0}, {-6950.4, -4865.4}, {-6979.4, -4864.8}, {-6981.1, -4882.1}, {-6941.8, -4885.5}, {-6943.8, -4936.2}, {-6924.5, -4937.1}, {-6920.9, -4886.6}, {-6904.8, -4886.5}, {-6903.0, -4869.3}, {-6931.2, -4866.1}, {-6930.0, -4846.2} },
    },
    {
        name = "Powderfuse Port",
        inst = 0,
        ordered = true,
        services = { { serviceId = "boat-tanaris-powderfuse", side = "b" } },
        pts = { {-8231.3, -5785.6}, {-8217.9, -5759.1}, {-8254.2, -5737.7}, {-8247.0, -5725.5}, {-8209.2, -5746.6}, {-8195.0, -5718.8}, {-8184.1, -5724.7}, {-8221.4, -5791.1} },
    },
    {
        name = "Orgrimmar [1] Undercity",
        inst = 1,
        ordered = true,
        services = { { serviceId = "zeppelin-orgrimmar-undercity", side = "a", badge = "[1] " } },
        pts = { {1336.3, -4656.4}, {1319.1, -4661.8}, {1319.0, -4636.4}, {1336.9, -4644.9} },
    },
    {
        name = "Orgrimmar [2] Grom'gol",
        inst = 1,
        ordered = true,
        services = { { serviceId = "zeppelin-orgrimmar-gromgol", side = "a", badge = "[2] " } },
        pts = { {1345.9, -4642.1}, {1356.8, -4628.5}, {1372.5, -4648.3}, {1353.0, -4651.7} },
    },
    {
        name = "Orgrimmar Tower (Center)",
        inst = 1,
        ordered = true,
        services = {
            { serviceId = "zeppelin-orgrimmar-undercity", side = "a", badge = "[1] " },
            { serviceId = "zeppelin-orgrimmar-gromgol",   side = "a", badge = "[2] " },
        },
        pts = { {1345.7, -4642.6}, {1352.4, -4651.7}, {1346.7, -4658.7}, {1336.9, -4656.5}, {1337.4, -4645.5} },
    },
    {
        name = "Undercity [1] Orgrimmar",
        inst = 0,
        ordered = true,
        services = { { serviceId = "zeppelin-orgrimmar-undercity", side = "b", badge = "[1] " } },
        pts = { {2072.1, 290.1}, {2069.9, 281.1}, {2068.7, 280.7}, {2067.7, 274.2}, {2061.3, 275.4}, {2063.0, 281.9}, {2061.6, 282.6}, {2063.0, 291.7} },
    },
    {
        name = "Undercity [2] Grom'gol",
        inst = 0,
        ordered = true,
        services = { { serviceId = "zeppelin-undercity-gromgol", side = "a", badge = "[2] " } },
        pts = { {2063.8, 249.7}, {2055.3, 251.6}, {2051.6, 237.3}, {2061.5, 234.8} },
    },
    {
        name = "Undercity Tower (Center)",
        inst = 0,
        ordered = true,
        services = {
            { serviceId = "zeppelin-orgrimmar-undercity", side = "b", badge = "[1] " },
            { serviceId = "zeppelin-undercity-gromgol",   side = "a", badge = "[2] " },
        },
        pts = { {2067.0, 273.9}, {2061.4, 275.2}, {2057.1, 274.5}, {2053.0, 272.0}, {2050.4, 266.7}, {2051.5, 258.8}, {2053.0, 255.1}, {2057.9, 251.2}, {2062.7, 250.5}, {2071.1, 255.1}, {2075.9, 265.4}, {2074.2, 270.0}, {2066.8, 275.2} },
    },
    {
        name = "Grom'gol [1] Orgrimmar",
        inst = 0,
        ordered = true,
        services = { { serviceId = "zeppelin-orgrimmar-gromgol", side = "b", badge = "[1] " } },
        pts = { {-12432.9, 215.7}, {-12443.2, 232.6}, {-12457.6, 212.2}, {-12440.6, 206.8} },
    },
    {
        name = "Grom'gol [2] Undercity",
        inst = 0,
        ordered = true,
        services = { { serviceId = "zeppelin-undercity-gromgol", side = "b", badge = "[2] " } },
        pts = { {-12405.8, 193.3}, {-12423.9, 200.9}, {-12424.3, 212.4}, {-12407.7, 218.3} },
    },
    {
        name = "Grom'gol Tower (Center)",
        inst = 0,
        ordered = true,
        services = {
            { serviceId = "zeppelin-orgrimmar-gromgol", side = "b", badge = "[1] " },
            { serviceId = "zeppelin-undercity-gromgol", side = "b", badge = "[2] " },
        },
        pts = { {-12424.5, 212.6}, {-12424.2, 201.3}, {-12433.0, 198.9}, {-12439.9, 206.3}, {-12433.2, 214.9}, {-12424.5, 212.6} },
    },
}

-- Sort legacy 4-point convex quads counter-clockwise; preserve exact perimeter order for N-point (ordered = true) polygons!
local function PreparePierZones()
    for _, zone in ipairs(PIER_ZONES) do
        local pts = zone.pts
        if pts and #pts >= 3 and not zone.ordered then
            local cx, cy = 0, 0
            for i = 1, #pts do cx = cx + pts[i][1]; cy = cy + pts[i][2] end
            cx, cy = cx / #pts, cy / #pts
            table.sort(pts, function(a, b)
                return math.atan2(a[2] - cy, a[1] - cx) < math.atan2(b[2] - cy, b[1] - cx)
            end)
        end
    end
end
PreparePierZones()

local function PointInPolygon(px, py, pts)
    local inside = false
    local j = #pts
    for i = 1, #pts do
        local xi, yi = pts[i][1], pts[i][2]
        local xj, yj = pts[j][1], pts[j][2]
        if ((yi > py) ~= (yj > py)) and (px < (xj - xi) * (py - yi) / ((yj - yi) + 1e-9) + xi) then
            inside = not inside
        end
        j = i
    end
    return inside
end

local function HasExplicitPierZone(serviceId, side)
    for _, z in ipairs(PIER_ZONES) do
        for _, srv in ipairs(z.services or {}) do
            if srv.serviceId == serviceId and srv.side == side then return true end
        end
    end
    return false
end

local function FindDockEntry(serviceId, side)
    for _, d in ipairs(docks) do
        if d.serviceId == serviceId and d.side == side then return d end
    end
    return nil
end

-- Returns an array of 1..N docks active at player's current position (e.g. 3 boats on Auberdine main pier)
function Transit:GetDocksAtPlayer(maxDistance)
    maxDistance = maxDistance or DOCK_DETECTION_RADIUS
    local ux, uy, _, uinst = GetPlayerWorldPos()
    if not ux or not uy or uinst == nil then return nil end
    if uinst == 369 then
        if ux > 42.5 or (uy > 75 and uy < 2435) then
            return nil
        end
        local side = (uy >= 1250) and "a" or "b"
        return { {
            serviceId = "tram-stormwind-ironforge", kind = "tram", side = side,
            stationName = (side == "a") and "Stormwind" or "Ironforge",
            destinationName = (side == "a") and "Ironforge" or "Stormwind",
            waitSec = 59, rideSec = 59, isPierZone = true,
        } }
    end

    -- Never trigger pier HUD while swimming underneath the dock!
    if IsSwimming and IsSwimming() then return nil end

    -- 1. Precision 4-point pier polygon check (supports multi-boat piers like Auberdine!)
    for _, z in ipairs(PIER_ZONES) do
        if z.inst == uinst and PointInPolygon(ux, uy, z.pts) then
            local list = {}
            for _, srv in ipairs(z.services or {}) do
                local d = FindDockEntry(srv.serviceId, srv.side)
                if d then
                    -- Strip " (Seg N)" so walking between segments of the SAME curved pier never counts as a pier-zone change!
                    local pierGroup = string.gsub(z.name or "", "%s*%(Seg%s+%d+%)$", "")
                    list[#list + 1] = {
                        serviceId = d.serviceId, kind = d.kind, side = d.side,
                        stationName = d.stationName, destinationName = d.destinationName,
                        waitSec = d.waitSec, rideSec = d.rideSec,
                        circuit = d.circuit, nextLeg = d.nextLeg,
                        isPierZone = true, badgePrefix = srv.badge or "",
                        pierZoneName = pierGroup,
                    }
                end
            end
            if #list > 0 then return list end
        end
    end

    -- 2. Docked vessel deck check for explicit pier zones (stepping off pier onto moored boat/zeppelin while boarding!)
    for _, d in ipairs(docks) do
        if d.kind ~= "tram" and d.continent == uinst and d.wx and d.wy and HasExplicitPierZone(d.serviceId, d.side) then
            local dx, dy = ux - d.wx, uy - d.wy
            if (dx * dx + dy * dy) <= (36 * 36) then
                local arrSec, _, isTimed = self:GetNextArrival(d.serviceId, d.side)
                if isTimed and arrSec == 0 then
                    d.isPierZone = true
                    d.badgePrefix = ""
                    return { d }
                end
            end
        end
    end

    -- 3. Fallback radius check ONLY for docks that do not have an explicit pier polygon yet
    local best, bestDistSq = nil, maxDistance * maxDistance
    for _, d in ipairs(docks) do
        if d.kind ~= "tram" and d.continent == uinst and d.wx and d.wy and not HasExplicitPierZone(d.serviceId, d.side) then
            local dx, dy = ux - d.wx, uy - d.wy
            local dSq = dx * dx + dy * dy
            if dSq <= bestDistSq then
                bestDistSq = dSq
                best = d
            end
        end
    end
    if best then
        best.isPierZone = false
        best.badgePrefix = ""
        return { best }
    end
    return nil
end

function Transit:GetDockNearPlayer(maxDistance)
    local list = self:GetDocksAtPlayer(maxDistance)
    if list and list[1] then return list[1], 0 end
    return nil, nil
end

function Transit:GetLocalCityTransports()
    if VF.Gossip and VF.Gossip.MaybeRequestStale then
        VF.Gossip:MaybeRequestStale()
    end
    local results = {}
    local transports = VF.Data and VF.Data.Transports
    if not transports then return results end

    local ux, uy, _, uinst = GetPlayerWorldPos()
    if not ux or not uy or uinst == nil then return results end

    local currentMapId = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local realZone = string.lower((GetRealZoneText and GetRealZoneText()) or "")
    local subZone  = string.lower((GetSubZoneText and GetSubZoneText()) or "")
    local lowerZone = realZone .. " " .. subZone

    -- Language-independent capital city mapIDs (prevents 1000 yd bleed on all non-English clients!)
    local HUB_MAP_MATCHES = {
        [1453] = { ["stormwind harbor"] = true, ["stormwind"] = true }, -- Stormwind City
        [1455] = { ["ironforge"] = true },                              -- Ironforge
        [1454] = { ["orgrimmar"] = true },                              -- Orgrimmar
        [1458] = { ["undercity"] = true },                              -- Undercity
        [1457] = { ["rut'theran village"] = true },                     -- Darnassus
    }
    -- Unambiguous hub zones: match strictly by terminal name (no 1000 yd bleed from neighboring zones!)
    local HUB_ZONE_MATCHES = {
        ["stormwind city"]        = { ["stormwind harbor"] = true, ["stormwind"] = true },
        ["stormwind"]             = { ["stormwind harbor"] = true, ["stormwind"] = true },
        ["ironforge"]             = { ["ironforge"] = true },
        ["orgrimmar"]             = { ["orgrimmar"] = true },
        ["undercity"]             = { ["undercity"] = true },
        ["booty bay"]             = { ["booty bay"] = true },
        ["ratchet"]               = { ["ratchet"] = true },
        ["menethil harbor"]       = { ["menethil harbor"] = true },
        ["theramore isle"]        = { ["theramore"] = true },
        ["auberdine"]             = { ["auberdine"] = true },
        ["rut'theran village"]    = { ["rut'theran village"] = true },
        ["darnassus"]             = { ["rut'theran village"] = true },
        ["southshore"]            = { ["southshore"] = true },
        ["grom'gol base camp"]    = { ["grom'gol"] = true },
        ["feathermoon stronghold"]= { ["feathermoon stronghold"] = true },
        ["steamwheedle port"]     = { ["steamwheedle port"] = true },
    }
    local activeHubTerminals = (currentMapId and HUB_MAP_MATCHES[currentMapId])
        or HUB_ZONE_MATCHES[subZone] or HUB_ZONE_MATCHES[realZone]

    local playerFactionBit = 3
    if UnitFactionGroup then
        local fac = UnitFactionGroup("player")
        if fac == "Alliance" then playerFactionBit = 1 elseif fac == "Horde" then playerFactionBit = 2 end
    end

    local isMounted = (IsMounted and IsMounted()) and true or false
    local effectiveSpeed = isMounted and 14.0 or 7.0
    local ownSpd = GetPlayerOwnSpeed()
    if ownSpd > 1.0 then effectiveSpeed = ownSpd end

    for _, tr in ipairs(transports) do
        local trFaction = tr.faction or 3
        if trFaction == 3 or trFaction == playerFactionBit then
            local isLocalA, distA = false, 0
            if tr.a and tr.a[2] == uinst then
                distA = math.sqrt((ux - tr.a[3])^2 + (uy - tr.a[4])^2)
                local nameA = string.lower(tr.a[1] or "")
                if activeHubTerminals then
                    isLocalA = activeHubTerminals[nameA] and true or false
                elseif (distA <= 1000) or (nameA ~= "" and string.find(lowerZone, nameA, 1, true)) then
                    isLocalA = true
                end
            end
            local isLocalB, distB = false, 0
            if not tr.oneWay and tr.b and tr.b[2] == uinst then
                distB = math.sqrt((ux - tr.b[3])^2 + (uy - tr.b[4])^2)
                local nameB = string.lower(tr.b[1] or "")
                if activeHubTerminals then
                    isLocalB = activeHubTerminals[nameB] and true or false
                elseif (distB <= 1000) or (nameB ~= "" and string.find(lowerZone, nameB, 1, true)) then
                    isLocalB = true
                end
            end
            if tr.kind == "tram" and (uinst == 369 or string.find(lowerZone, "deeprun", 1, true)) then
                if uy >= 1250 then isLocalA, distA = true, 0 else isLocalB, distB = true, 0 end
            end

            local depSide, depInfo, arrInfo, dist
            local isThisActiveRide = (self.activeRideServiceId == tr.id)
            if isThisActiveRide and self.activeRideDestSide then
                -- While riding, ALWAYS display the actual destination we are heading toward (never flip halfway!)
                if self.activeRideDestSide == "b" and tr.b then
                    depSide, depInfo, arrInfo, dist = "a", tr.a, tr.b, distB
                elseif self.activeRideDestSide == "a" and tr.a then
                    depSide, depInfo, arrInfo, dist = "b", tr.b, tr.a, distA
                end
            end
            if not depSide then
                if tr.oneWay then
                    if isLocalA then depSide, depInfo, arrInfo, dist = "a", tr.a, tr.b, distA end
                elseif isLocalA and (not isLocalB or distA <= distB) then
                    depSide, depInfo, arrInfo, dist = "a", tr.a, tr.b, distA
                elseif isLocalB then
                    depSide, depInfo, arrInfo, dist = "b", tr.b, tr.a, distB
                end
            end

            if depSide and depInfo and arrInfo then
                -- While on board, query arrival at the DESTINATION side (opposite of depSide)
                local querySide = depSide
                if isThisActiveRide and not tr.oneWay then
                    querySide = (depSide == "a") and "b" or "a"
                end
                local arrSec, depSec, isTimed, tier, bestRouteId, ageSec = self:GetNextArrival(tr.id, querySide)
                local walkSec = math.ceil(dist / effectiveSpeed)
                local L = VF.L
                local statusColor, statusText = "gray", L["NO_DATA"]
                if self.activeRideServiceId and self.activeRideServiceId == tr.id then
                    statusColor, statusText = "cyan", L["STATUS_ONBOARD"]
                elseif isTimed and arrSec ~= nil then
                    local deadlineSec = depSec or (arrSec + 60)
                    if arrSec == 0 then
                        local rem = depSec or 15
                        if walkSec <= (rem - 3) then statusColor, statusText = "green", L["STATUS_BOARDING_CATCH"]
                        elseif walkSec <= rem then statusColor, statusText = "yellow", L["STATUS_BOARDING_HURRY"]
                        else statusColor, statusText = "red", L["STATUS_BOARDING_NOW"] end
                    else
                        if walkSec <= arrSec then statusColor, statusText = "green", L["STATUS_COMFORTABLE"]
                        elseif walkSec <= (deadlineSec - 8) then statusColor, statusText = "green", L["STATUS_WAIT_AT_DOCK"]
                        elseif walkSec <= deadlineSec then statusColor, statusText = "yellow", L["STATUS_HURRY"]
                        else statusColor, statusText = "red", L["STATUS_MISSED"] end
                    end
                end
                local toLabel = arrInfo[1]
                if tr.circuit and tr.nextLeg then
                    toLabel = string.format(L["CIRCUIT_FMT"], arrInfo[1], tr.nextLeg)
                end
                results[#results + 1] = {
                    id = tr.id, kind = tr.kind, side = depSide,
                    from = depInfo[1], to = toLabel,
                    distanceYards = math.floor(dist + 0.5), isDirect = (dist <= 450),
                    walkSec = walkSec, isMounted = isMounted,
                    arrSec = arrSec, depSec = depSec, isTimed = isTimed,
                    isBoarding = (isTimed and arrSec == 0),
                    isStale = (ageSec ~= nil and ageSec >= FRESH_THRESHOLD_SEC),
                    ageSec = ageSec, trustTier = tier,
                    statusColor = statusColor, statusText = statusText,
                    bestRouteId = bestRouteId,
                }
            end
        end
    end

    table.sort(results, function(x, y)
        if x.isDirect ~= y.isDirect then return x.isDirect end
        return x.distanceYards < y.distanceYards
    end)
    return results
end

-- ============================================================================
-- Local Ride Observer & Automatic Tier 1 Calibration (0.5s Loop)
-- ============================================================================
local function CompleteLocalCalibration(routeId, epochMs)
    local nowSec = GetServerTime()
    Transit:RecordDriftObservation(routeId, epochMs, nowSec)
    if VF.Gossip and VF.Gossip.OnLocalCalibration then
        VF.Gossip:OnLocalCalibration(routeId, epochMs, nowSec)
    elseif VF.Database then
        VF.Database:SaveSighting(routeId, epochMs, nowSec, 1, true, VF:Hash4(VF:GetPlayerFullName()))
        VF:Emit("CALIBRATED", routeId)
        VF:Emit("TIMETABLE_UPDATED", routeId)
    end
end

function Transit:CheckTramRide(ux, uy, uz)
    local worldSpeed = GetPlayerWorldSpeed(ux, uy, uz, 369)
    local ownSpeed = GetPlayerOwnSpeed()

    -- Tram moves at ~33.5 yd/s; foot/mount running in tunnel is 7-14 yd/s
    local isMovingOnFoot = (ownSpeed > 0 and math.abs(worldSpeed - ownSpeed) < 1.5 and worldSpeed < 16.0)
    local isTramSpeed = (worldSpeed >= 18.0) or (ownSpeed == 0 and worldSpeed >= 8.0)

    if uy > 75 and uy < 2435 and isTramSpeed and not isMovingOnFoot then
        self.tramStreak = (self.tramStreak or 0) + 1
        local lastUy = self.lastTramWy or uy
        self.lastTramWy = uy

        -- Stormwind platform is at uy ~ 2510.5 (north), Ironforge platform is at uy ~ 28.2 (south)
        if not self.tramDirection then
            if (uy - lastUy < -3) or (lastUy > 2000) then
                self.tramDirection = "Ironforge"
            elseif (uy - lastUy > 3) or (lastUy < 500) then
                self.tramDirection = "Stormwind"
            else
                self.tramDirection = (uy >= 1250) and "Ironforge" or "Stormwind"
            end
        end

        local goingToIF = (self.tramDirection == "Ironforge")
        local destName = self.tramDirection
        local trackLength = 2482.3 -- 2510.5 - 28.2
        local progress = goingToIF
            and math.min(1.0, math.max(0.0, (2510.5 - uy) / trackLength))
            or  math.min(1.0, math.max(0.0, (uy - 28.2) / trackLength))
        local remSec = math.max(1, math.floor((1.0 - progress) * 58.63 + 0.5))

        if not self.tramCalibrated and progress > 0.05 and progress < 0.95 then
            self.tramCalibrated = true
            local isTrack1 = (ux >= -20)
            local trackRouteId = isTrack1 and "tram-176080" or "tram-176082"
            local sisterRouteId = isTrack1 and "tram-176082" or "tram-176080"
            local basePhase
            if isTrack1 then
                -- tram-176080: 0..58633 = IF(28.2)->SW(2510.5), 71667..130300 = SW(2510.5)->IF(28.2)
                basePhase = goingToIF and (71667 + progress * 58633) or (progress * 58633)
            else
                -- tram-176082: 433..59067 = SW(2492.8)->IF(9.8), 71167..129800 = IF(9.8)->SW(2492.8)
                basePhase = goingToIF and (433 + progress * 58634) or (71167 + progress * 58633)
            end
            local calEpoch = (GetServerTimeMs() - math.floor(basePhase + 0.5)) % 143333
            CompleteLocalCalibration(trackRouteId, calEpoch)
            -- Both Deeprun Tram cars share the exact same server-start epoch (stops are already 180 deg opposite!).
            -- Seed sister track at tier = 2 (derived) so a direct ride on Track 1 always refreshes derived Track 2,
            -- while a direct Tier 1 ride on Track 2 itself stays protected for 30 min.
            if VF.Database then
                local existingSister = VF.Database:GetSighting(sisterRouteId)
                if not existingSister or (existingSister.tier or 3) > 1 or (GetServerTime() - (existingSister.seenAt or 0)) > 1800 then
                    VF.Database:SaveSighting(sisterRouteId, calEpoch, GetServerTime(), 2, true, VF:Hash4(VF:GetPlayerFullName()))
                    VF:Emit("TIMETABLE_UPDATED", sisterRouteId)
                end
            end
        end

        if self.tramStreak >= 2 then
            self.activeRideServiceId = "tram-stormwind-ironforge"
            self.activeRideDestSide = goingToIF and "b" or "a"
            self.activeRideDestName = destName
            self.activeRideKind = "tram"
            if VF.TimerBar and VF.TimerBar.Update then
                VF.TimerBar:Update({
                    kind = "tram", title = VF.L["KIND_TRAM"] .. " " .. VF.ARROW_ICON .. " " .. destName,
                    caption = VF:FormatTime(remSec), remainingSec = remSec, totalDuration = 59,
                    progress = progress, isRiding = true,
                })
            end
        end
        return true
    end
    if self.activeRideServiceId == "tram-stormwind-ironforge" then
        self.lastArrivalExpiry = GetTime() + 6
        self.arrivalCooldownUntil = GetTime() + 45
        self.justArrivedStation = self.activeRideDestName
        if VF.TimerBar and VF.TimerBar.Update and self.activeRideDestName then
            VF.TimerBar:Update({
                kind = "tram",
                title = VF.L["KIND_TRAM"] .. " " .. VF.ARROW_ICON .. " " .. self.activeRideDestName,
                caption = VF.L["ARRIVING_NOW"],
                progress = 1.0, isBoarding = true,
            })
        end
        self.activeRideServiceId = nil
        self.activeRideDestSide = nil
        self.activeRideDestName = nil
        self.activeRideKind = nil
    end
    self.tramDirection = nil
    self.lastTramWy = uy
    self.tramStreak = 0
    self.tramCalibrated = nil
    return false
end

function Transit:UpdateLoop()
    if InCombatLockdown and InCombatLockdown() then
        lastPos = nil
        if self.activeRideServiceId then
            self.lastCarriedAt = GetTime()
        end
        return
    end
    if UnitOnTaxi and UnitOnTaxi("player") then return end

    local ux, uy, uz, uinst = GetPlayerWorldPos()
    if not ux or not uy or uinst == nil then return end

    -- 1. Check Store-Carry-Forward displacement for isolated docks
    if VF.Gossip and VF.Gossip.CheckCarryDisplacement then
        VF.Gossip:CheckCarryDisplacement(ux, uy, uinst)
    end

    -- 2. Deeprun Tram (Instance 369)
    if uinst == 369 then
        if self:CheckTramRide(ux, uy, uz) then return end
    else
        self.tramDirection = nil
        self.lastTramWy = nil
        self.tramStreak = 0
        self.tramCalibrated = nil
    end

    -- 3. Open-world Boats, Zeppelins & Airships
    local prevX = lastPos and lastPos.x
    local prevY = lastPos and lastPos.y
    local worldSpd = GetPlayerWorldSpeed(ux, uy, uz, uinst)
    local ownSpd = GetPlayerOwnSpeed()
    local isSwimming = (IsSwimming and IsSwimming()) or (IsFalling and IsFalling())
    local isMovingOnFoot = (ownSpd > 0) and (worldSpd <= ownSpd + 2.5)
    local carried = (not isSwimming) and (worldSpd >= 9.0) and (not isMovingOnFoot)

    if carried and uinst ~= 369 then
        local routes = VF.Data and VF.Data.TransitRoutes or {}
        local services = VF.Data and VF.Data.TransitServices or {}
        local transports = VF.Data and VF.Data.Transports or {}
        local nowMs = GetServerTimeMs()
        local vx = prevX and (ux - prevX) or 0
        local vy = prevY and (uy - prevY) or 0
        for rId, route in pairs(routes) do
            if route.kind ~= "lift" and route.kind ~= "tram" then
                local p = phases(route, uinst, ux, uy, uz)
                if #p > 0 then
                    -- Resolve exact active service & destination stop (handles 3-stop circuits like Menethil->Southshore->Auberdine!)
                    local anchor = VF.Database and VF.Database:GetSighting(rId)
                    local curPhase = (anchor and anchor.epochMs) and ((nowMs - anchor.epochMs) % route.period) or p[1]
                    local nextStopIdx, bestStopWait = nil, 999999999
                    if curPhase and route.stops then
                        for sIdx, stp in ipairs(route.stops) do
                            local dt = (stp[1] - curPhase) % route.period
                            if dt > 0 and dt < bestStopWait then
                                bestStopWait = dt
                                nextStopIdx = sIdx
                            end
                        end
                    end

                    local matchedSrvId, matchedPart = nil, nil
                    for srvId, srv in pairs(services) do
                        for _, part in ipairs(srv.routes or {}) do
                            if part.route == rId then
                                if srv.circuit and nextStopIdx and part.b then
                                    for _, bIdx in ipairs(part.b) do
                                        if bIdx == nextStopIdx then
                                            matchedSrvId = srvId
                                            matchedPart = part
                                            break
                                        end
                                    end
                                elseif not srv.circuit then
                                    matchedSrvId = srvId
                                    matchedPart = part
                                end
                                if matchedSrvId then break end
                            end
                        end
                        if matchedSrvId then break end
                    end

                    if matchedSrvId then
                        self.activeRideServiceId = matchedSrvId
                        for _, tr in ipairs(transports) do
                            if tr.id == matchedSrvId then
                                -- Determine exact destination side from nextStopIdx vs part.a / part.b (100% exact on both continents!)
                                local resolvedSide = nil
                                if tr.oneWay then
                                    resolvedSide = "b"
                                elseif nextStopIdx and matchedPart then
                                    for _, bIdx in ipairs(matchedPart.b or {}) do
                                        if bIdx == nextStopIdx then resolvedSide = "b"; break end
                                    end
                                    if not resolvedSide then
                                        for _, aIdx in ipairs(matchedPart.a or {}) do
                                            if aIdx == nextStopIdx then resolvedSide = "a"; break end
                                        end
                                    end
                                end
                                if resolvedSide then
                                    self.activeRideDestSide = resolvedSide
                                end
                                -- Update live Ride Timer Bar for boats, zeppelins & airships
                                if VF.TimerBar and VF.TimerBar.Update then
                                    local dSide = self.activeRideDestSide or "b"
                                    local destDock = (dSide == "b" and tr.b) or tr.a
                                    local destName = (destDock and destDock[1]) or VF.L["DESTINATION_DEFAULT"]
                                    self.activeRideDestName = destName
                                    self.activeRideKind = tr.kind
                                    self.activeRideDestInst = destDock and destDock[2]
                                    self.activeRideDestX = destDock and destDock[3]
                                    self.activeRideDestY = destDock and destDock[4]
                                    self.lastCarriedAt = GetTime()
                                    local arrSec, isTimed
                                    if tr.circuit and bestStopWait < 999999999 then
                                        arrSec = math.max(0, math.floor(bestStopWait / 1000 + 0.5))
                                        isTimed = true
                                    else
                                        arrSec, _, isTimed = self:GetNextArrival(tr.id, dSide)
                                    end
                                    local rideTotal = (dSide == "b" and tr.ab) or tr.ba or 90
                                    local kindLabel = (tr.kind == "zeppelin" and VF.L["KIND_ZEPPELIN"])
                                        or (tr.kind == "airship" and VF.L["KIND_AIRSHIP"]) or VF.L["KIND_BOAT"]
                                    VF.TimerBar:Update({
                                        kind = tr.kind,
                                        title = kindLabel .. " " .. VF.ARROW_ICON .. " " .. destName,
                                        caption = isTimed and VF:FormatTime(arrSec or 0) or VF.L["STATUS_ONBOARD"],
                                        remainingSec = isTimed and (arrSec or 0) or rideTotal,
                                        totalDuration = math.max(rideTotal, isTimed and (arrSec or 0) or rideTotal),
                                        isRiding = true,
                                        noSchedule = (not isTimed) or nil, -- Quartz bridge: keep untimed rides on the native bar
                                    })
                                end
                                break
                            end
                        end
                    end
                    if not self.calibratedThisRide and not timedRides[rId] then
                        rideSamples[rId] = rideSamples[rId] or {}
                        rideSamples[rId][#rideSamples[rId] + 1] = { now = nowMs, phases = p }
                        -- Only calibrate if this route has the strongest continuous sample track (prevents cross-tower bleed!)
                        local myCount = #rideSamples[rId]
                        local isLeadingRoute = true
                        for otherId, otherList in pairs(rideSamples) do
                            if otherId ~= rId and #otherList > myCount then
                                isLeadingRoute = false
                                break
                            end
                        end
                        if isLeadingRoute then
                            local ep = fitEpoch(route, rideSamples[rId])
                            if ep then
                                timedRides[rId] = true
                                self.calibratedThisRide = true -- A player can physically only ride ONE vessel at a time!
                                CompleteLocalCalibration(rId, ep)
                            end
                        end
                    end
                end
            end
        end
        return
    else
        -- Active boat/zeppelin/airship arrival detection (loading-screen safe!):
        -- Never end the ride right after a continent loading screen when GetPlayerWorldSpeed briefly returns 0!
        -- Only trigger arrival when actually near the destination dock (<= 140 yd) OR after 12s stationary (e.g. Hearthstone).
        if self.activeRideServiceId and self.activeRideServiceId ~= "tram-stormwind-ironforge" then
            local distToDest = math.huge
            if self.activeRideDestInst == uinst and self.activeRideDestX and self.activeRideDestY then
                local ddx = ux - self.activeRideDestX
                local ddy = uy - self.activeRideDestY
                distToDest = math.sqrt(ddx * ddx + ddy * ddy)
            end
            local sinceCarried = GetTime() - (self.lastCarriedAt or 0)
            local reachedDest = (distToDest <= 140) and (worldSpd < 8.0)
            local abandonedRide = (sinceCarried >= 12.0)

            if not reachedDest and not abandonedRide then
                -- Still crossing the ocean / recovering from loading screen: keep ride state alive!
                return
            end

            local dest = self.activeRideDestName
            local kind = self.activeRideKind or "boat"
            if reachedDest then
                self.lastArrivalExpiry = GetTime() + 8
                self.arrivalCooldownUntil = GetTime() + 75
                self.justArrivedStation = dest
                self.justArrivedServiceId = self.activeRideServiceId
                self.arrivalPierZoneName = nil
                if dest and VF.TimerBar and VF.TimerBar.Update then
                    local kindLabel = (kind == "zeppelin" and VF.L["KIND_ZEPPELIN"])
                        or (kind == "airship" and VF.L["KIND_AIRSHIP"]) or VF.L["KIND_BOAT"]
                    VF.TimerBar:Update({
                        kind = kind,
                        title = kindLabel .. " " .. VF.ARROW_ICON .. " " .. dest,
                        caption = VF.L["ARRIVING_NOW"],
                        progress = 1.0, isBoarding = true,
                    })
                end
            end
            self.activeRideServiceId = nil
            self.activeRideDestSide = nil
            self.activeRideDestName = nil
            self.activeRideKind = nil
            self.activeRideDestInst = nil
            self.activeRideDestX = nil
            self.activeRideDestY = nil
        end
        if next(rideSamples) then rideSamples = {} end
        if next(timedRides) then timedRides = {} end
        self.calibratedThisRide = nil
    end

    -- Keep arrival banner visible without being overwritten by platform wait
    if self.lastArrivalExpiry then
        if GetTime() < self.lastArrivalExpiry then return end
        self.lastArrivalExpiry = nil
    end

    -- Transfer / Disembarkation protection:
    -- At multi-boat hubs (like Auberdine), after arriving by boat, show the OTHER connecting boats so transfers are effortless!
    -- At single-boat docks, keep HUD hidden during the 75s disembarkation cooldown.
    local inDisembarkWindow = (self.arrivalCooldownUntil and GetTime() < self.arrivalCooldownUntil)
    local dockList = self:GetDocksAtPlayer(DOCK_DETECTION_RADIUS)

    if inDisembarkWindow then
        local curZoneName = dockList and dockList[1] and dockList[1].pierZoneName or nil
        local arrivedLow = self.justArrivedStation and string.lower(self.justArrivedStation) or ""
        local hubServices = nil
        if arrivedLow == "auberdine" then
            hubServices = {
                { serviceId = "boat-auberdine-menethil",  side = "a", badge = "[1] ", sameBoat = { ["boat-southshore-auberdine"] = true } },
                { serviceId = "boat-stormwind-auberdine", side = "b", badge = "[2] " },
                { serviceId = "boat-auberdine-ruttheran", side = "a", badge = "[3] " },
            }
        elseif arrivedLow == "menethil harbor" then
            hubServices = {
                { serviceId = "boat-menethil-southshore", side = "a", badge = "[1] ", sameBoat = { ["boat-auberdine-menethil"] = true } },
                { serviceId = "boat-menethil-theramore",  side = "a", badge = "[2] " },
            }
        elseif arrivedLow == "orgrimmar" then
            hubServices = {
                { serviceId = "zeppelin-orgrimmar-undercity", side = "a", badge = "[1] " },
                { serviceId = "zeppelin-orgrimmar-gromgol",   side = "a", badge = "[2] " },
            }
        elseif arrivedLow == "undercity" then
            hubServices = {
                { serviceId = "zeppelin-orgrimmar-undercity", side = "b", badge = "[1] " },
                { serviceId = "zeppelin-undercity-gromgol",   side = "a", badge = "[2] " },
            }
        elseif arrivedLow == "grom'gol" then
            hubServices = {
                { serviceId = "zeppelin-orgrimmar-gromgol", side = "b", badge = "[1] " },
                { serviceId = "zeppelin-undercity-gromgol", side = "b", badge = "[2] " },
            }
        end

        if hubServices and dockList then
            -- Lock onto the pier branch where we stepped off; as soon as we cross into a DIFFERENT pier zone,
            -- exit Transfer Mode immediately and hand over to normal pier polygon logic!
            if curZoneName and not self.arrivalPierZoneName then
                self.arrivalPierZoneName = curZoneName
            end
            if self.arrivalPierZoneName and curZoneName and curZoneName ~= self.arrivalPierZoneName then
                self.arrivalCooldownUntil = nil
                self.justArrivedStation = nil
                self.justArrivedServiceId = nil
                self.arrivalPierZoneName = nil
                inDisembarkWindow = false
            else
                -- Still on the arrival pier: show the OTHER connecting boat(s) at this hub!
                local transfers = {}
                for _, srv in ipairs(hubServices) do
                    local isSameVessel = (srv.serviceId == self.justArrivedServiceId)
                        or (srv.sameBoat and self.justArrivedServiceId and srv.sameBoat[self.justArrivedServiceId])
                    if not isSameVessel then
                        local d = FindDockEntry(srv.serviceId, srv.side)
                        if d then
                            transfers[#transfers + 1] = {
                                serviceId = d.serviceId, kind = d.kind, side = d.side,
                                stationName = d.stationName, destinationName = d.destinationName,
                                waitSec = d.waitSec, rideSec = d.rideSec,
                                circuit = d.circuit, nextLeg = d.nextLeg,
                                isPierZone = true, badgePrefix = srv.badge or "",
                            }
                        end
                    end
                end
                dockList = (#transfers > 0) and transfers or nil
            end
        else
            if VF.TimerBar and VF.TimerBar.Hide then VF.TimerBar:Hide() end
            return
        end
    end

    -- 4. Platform / Dock wait HUD (supports 1..3 stacked bars on multi-boat piers like Auberdine!)
    if not dockList and self.justArrivedStation then
        self.justArrivedStation = nil
        self.justArrivedServiceId = nil
        self.arrivalPierZoneName = nil
    end
    if dockList and #dockList > 0 then
        if VF.Gossip and VF.Gossip.MaybeRequestStale then VF.Gossip:MaybeRequestStale() end
        local L = VF.L

        -- World Refresh (closing shard) guard: Blizzard stops sending boats/zeppelins on closing shards,
        -- so hide misleading dock countdown bars and display a prominent amber warning banner (even with NO timetable data!).
        local shardFrame = rawget(_G, "ShardTransferImminentFrame")
        if uinst ~= 369 and type(shardFrame) == "table" and shardFrame.IsShown and shardFrame:IsShown() then
            local refText = nil
            local shardFS = rawget(_G, "ShardTransferImminentFrameText")
            if type(shardFS) == "table" and shardFS.GetText then
                local okT, txt = pcall(shardFS.GetText, shardFS)
                if okT and type(txt) == "string" and txt ~= "" then
                    refText = string.match(txt, "^([^\r\n]+)") or txt
                end
            end
            if VF.TimerBar and VF.TimerBar.UpdateMulti then
                VF.TimerBar:UpdateMulti({
                    {
                        kind             = "refresh",
                        isRefreshWarning = true,
                        title            = "|cffF6AD55" .. (refText or "World Refresh") .. "|r",
                        caption          = (L and L["WORLD_REFRESH_WARN"]) or "Ships may be delayed until World Refresh finishes",
                    },
                })
            end
            return
        end

        local barItems = {}
        for _, dock in ipairs(dockList) do
            -- Only suppress the EXACT vessel we just stepped off from (never block other piers or transfer cards at the same harbor!)
            local skipJustArrived = (not inDisembarkWindow) and (#dockList == 1) and self.justArrivedServiceId
                and (dock.serviceId == self.justArrivedServiceId)
            if not skipJustArrived then
                local arrSec, depSec, isTimed, _, bestRouteId = self:GetNextArrival(dock.serviceId, dock.side)
                local allowUntimed = (VF.db and VF.db.settings and VF.db.settings.showUntimedBar == true) and true or false
                local withinShowWindow = dock.isPierZone or (arrSec == 0 or arrSec <= (dock.kind == "tram" and 80 or 50))
                if withinShowWindow and (isTimed or (dock.isPierZone and allowUntimed)) then
                    local kindName = (dock.kind == "tram" and L["KIND_TRAM"])
                        or (dock.kind == "zeppelin" and L["KIND_ZEPPELIN"])
                        or (dock.kind == "airship" and L["KIND_AIRSHIP"]) or L["KIND_BOAT"]
                    local trackLabel = ""
                    if dock.kind == "tram" then
                        if bestRouteId == "tram-176080" then trackLabel = L["TRACK_1_PAREN"]
                        elseif bestRouteId == "tram-176082" then trackLabel = L["TRACK_2_PAREN"] end
                    end
                    local isBoarding = (isTimed and arrSec == 0)
                    local remSec = isTimed and (isBoarding and (depSec or 15) or arrSec) or 0
                    local totalDur = isTimed and (isBoarding and math.max(remSec, dock.kind == "tram" and 13 or 60) or math.max(remSec, dock.waitSec or 120)) or 1
                    local caption
                    if not isTimed then
                        caption = L["NO_DATA"]
                    elseif isBoarding then
                        caption = string.format(L["BOARDING_FMT"], VF:FormatTime(remSec))
                    else
                        caption = string.format(L["ARRIVES_IN_FMT"], VF:FormatTime(remSec))
                    end

                    if isBoarding then
                        local bKey = dock.serviceId .. ":" .. dock.side
                        if not lastBoardingSignal[bKey] or (GetTime() - lastBoardingSignal[bKey]) > 60 then
                            lastBoardingSignal[bKey] = GetTime()
                            VF:Emit("BOARDING_STARTED", dock.serviceId, dock.side)
                        end
                        -- Departure warning sound: ONLY for boats, zeppelins, and airships (NOT Deeprun Tram),
                        -- ONLY while standing on a specific vessel's own pier/dock (#dockList == 1, never in shared multi-pier hubs),
                        -- at user-configured lead time (0..60s, default 20s).
                        if dock.kind ~= "tram" and (#dockList == 1) and (not inDisembarkWindow) then
                            local leadSec = (VF.db and VF.db.settings and tonumber(VF.db.settings.departureSoundLeadSec)) or 20
                            leadSec = math.max(0, math.min(60, math.floor(leadSec + 0.5)))
                            if remSec <= math.max(1, leadSec) then
                                if not lastDepartSoundSignal[bKey] or (GetTime() - lastDepartSoundSignal[bKey]) > 60 then
                                    lastDepartSoundSignal[bKey] = GetTime()
                                    if VF.PlayArrivalSound then VF:PlayArrivalSound() end
                                end
                            end
                        end
                    end

                    local subPillText, subPillIsSwap = nil, false
                    if dock.kind == "tram" and uinst == 369 then
                        local myTrack = (ux >= -20.4) and 1 or 2
                        local nextTrack = (bestRouteId == "tram-176080") and 1 or ((bestRouteId == "tram-176082") and 2 or nil)
                        if not nextTrack or myTrack == nextTrack then
                            subPillText = string.format(L["TRAM_PLATFORM_OK_FMT"], myTrack, dock.stationName, dock.destinationName)
                        else
                            subPillText = string.format(L["TRAM_PLATFORM_SWAP_FMT"], myTrack, dock.stationName, nextTrack)
                            subPillIsSwap = true
                        end
                    end

                    local prefix = (dock.badgePrefix and dock.badgePrefix ~= "") and ("|cffE5B842" .. dock.badgePrefix .. "|r") or ""
                    local nextLegTag = (dock.circuit and dock.nextLeg) and (" |cffA0AEC0(" .. VF.ARROW_ICON .. " " .. dock.nextLeg .. ")|r") or ""
                    barItems[#barItems + 1] = {
                        kind = dock.kind,
                        title = string.format("%s%s %s %s%s%s", prefix, kindName, VF.ARROW_ICON, dock.destinationName, trackLabel, nextLegTag),
                        caption = caption,
                        remainingSec = remSec,
                        totalDuration = totalDur,
                        progress = (not isTimed) and 0 or nil,
                        isWait = true,
                        isBoarding = isBoarding,
                        isUntimed = not isTimed,
                        subPillText = subPillText,
                        subPillIsSwap = subPillIsSwap,
                    }
                end
            end
        end

        if #barItems > 0 then
            if VF.TimerBar and VF.TimerBar.UpdateMulti then
                VF.TimerBar:UpdateMulti(barItems)
            elseif VF.TimerBar and VF.TimerBar.Update then
                VF.TimerBar:Update(barItems[1])
            end
            return
        end
    end

    if VF.TimerBar and VF.TimerBar.Hide then
        VF.TimerBar:Hide()
    end
end

VF:RegisterGameEvent("PLAYER_LOGIN", function()
    Transit:BuildDockIndex()
    if C_Timer and C_Timer.NewTicker then
        C_Timer.NewTicker(0.5, function()
            Transit:UpdateLoop()
        end)
    end
end)
