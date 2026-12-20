-- Voyager: Forever - Modules/FlightTracker.lua
-- Standalone Flight Master Timer Bar (with GPU Fade-In/Fade-Out), Taxi Map hover duration tooltips,
-- multi-hop Dijkstra estimation from Data/FlightPaths.lua, and automatic exact flight-time learning.

local _, VF = ...
VF.FlightTracker = {}
local Flight = VF.FlightTracker

local adjGraph = nil
local nameToNodeIds = nil
local hooksInstalled = false

local taxiSlots = {}
local currentTaxiOrigin = nil
local activeFlight = nil -- { fromId, toId, from, to, startTime, clickedAt, duration, isExact, airborne }
local flightTicker = nil

local function NormName(s)
    if type(s) ~= "string" then return "" end
    local low = string.lower(strtrim(s))
    local short = string.match(low, "^([^,]+)") or low
    return low, strtrim(short)
end

local function BuildFlightGraph()
    if adjGraph then return end
    adjGraph = {}
    nameToNodeIds = {}

    local nodes = (VF.Data and VF.Data.TaxiNodes) or {}
    local legs  = (VF.Data and (VF.Data.Flights or VF.Data.TaxiLegs)) or {}
    local speed = (VF.Data and VF.Data.FLIGHT_SPEED) or 30
    local hopPen = (VF.Data and VF.Data.FLIGHT_HOP_PENALTY) or 2

    for _, n in ipairs(nodes) do
        local id, name = n[1], n[9]
        if id and name then
            local full, short = NormName(name)
            nameToNodeIds[full] = nameToNodeIds[full] or {}
            nameToNodeIds[full][#nameToNodeIds[full] + 1] = id
            if short ~= full then
                nameToNodeIds[short] = nameToNodeIds[short] or {}
                nameToNodeIds[short][#nameToNodeIds[short] + 1] = id
            end
        end
    end

    for i = 1, #legs - 2, 3 do
        local u, v, dist = legs[i], legs[i + 1], legs[i + 2]
        if u and v and dist and dist > 0 then
            local sec = (dist / speed) + hopPen
            adjGraph[u] = adjGraph[u] or {}
            adjGraph[u][v] = sec
        end
    end
end

local function ShortestFlightSec(fromIds, toSet)
    if not fromIds or not toSet or not adjGraph then return nil end
    local dist = {}
    local visited = {}
    for _, sid in ipairs(fromIds) do
        dist[sid] = 0
    end

    while true do
        local u, best = nil, math.huge
        for id, d in pairs(dist) do
            if not visited[id] and d < best then
                best = d
                u = id
            end
        end
        if not u then break end
        if toSet[u] then
            return math.floor(best + 0.5)
        end
        visited[u] = true
        local edges = adjGraph[u]
        if edges then
            for v, w in pairs(edges) do
                if not visited[v] then
                    local nd = best + w
                    if not dist[v] or nd < dist[v] then
                        dist[v] = nd
                    end
                end
            end
        end
    end
    return nil
end

local function LookupNodeIds(rawName)
    if not nameToNodeIds then BuildFlightGraph() end
    local full, short = NormName(rawName)
    return nameToNodeIds[full] or nameToNodeIds[short]
end

local function FlightKey(fromName, toName)
    local _, fs = NormName(fromName)
    local _, ts = NormName(toName)
    return fs .. "->" .. ts
end

local function IsInFlightCompatEnabled()
    local s = VF.db and VF.db.settings
    return not (s and s.enableInFlightCompat == false)
end

local function IsInFlightActive()
    if not IsInFlightCompatEnabled() then return false end
    if C_AddOns and C_AddOns.IsAddOnLoaded then
        if C_AddOns.IsAddOnLoaded("InFlight") then return true end
    end
    return rawget(_G, "InFlight") ~= nil
end

local function LookupInFlightDuration(fromName, toName)
    local db = rawget(_G, "InFlightDB")
    if type(db) ~= "table" then return nil end
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    if not faction then return nil end
    local _, fs = NormName(fromName)
    local _, ts = NormName(toName)
    if fs == "" or ts == "" then return nil end

    local roots = {
        db.global and db.global[faction],
        db.profiles and db.profiles[faction],
        db[faction],
    }
    for i = 1, 3 do
        local fTbl = roots[i]
        if type(fTbl) == "table" then
            for fk, dests in pairs(fTbl) do
                if type(fk) == "string" and type(dests) == "table" then
                    local _, fkShort = NormName(fk)
                    if fkShort == fs then
                        for tk, val in pairs(dests) do
                            if type(tk) == "string" and type(val) == "number" and val >= 5 and val <= 1800 then
                                local _, tkShort = NormName(tk)
                                if tkShort == ts then
                                    return math.floor(val + 0.5)
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return nil
end

-- Returns: durationSec (number|nil), isExact (boolean)
function Flight:EstimateDuration(fromName, toName, fromId, toId)
    -- 1. Check exact self-learned duration in Account-wide SavedVariables
    if fromName and toName and fromName ~= "" and toName ~= "" then
        local learned = VF.db and VF.db.flightTimes and VF.db.flightTimes[FlightKey(fromName, toName)]
        if type(learned) == "number" and learned >= 5 then
            return learned, true
        end
    end

    -- 1b. Read-only fallback to InFlightDB learned flight durations if available
    if IsInFlightCompatEnabled() and fromName and toName and fromName ~= "" and toName ~= "" then
        local inFlightDur = LookupInFlightDuration(fromName, toName)
        if inFlightDur then
            return inFlightDur, true
        end
    end

    -- 2. Compute multi-hop duration via Dijkstra on Data/FlightPaths.lua (VF.Data.Flights)
    BuildFlightGraph()
    local fromIds = fromId and { fromId } or (fromName and LookupNodeIds(fromName))
    local toIds   = toId and { toId } or (toName and LookupNodeIds(toName))
    if fromIds and toIds then
        local toSet = {}
        for _, tid in ipairs(toIds) do toSet[tid] = true end
        local sec = ShortestFlightSec(fromIds, toSet)
        if sec and sec > 0 then
            return sec, false
        end
    end

    -- Fallback: if exact nodeIDs didn't connect (e.g. custom node), retry by name
    if (fromId or toId) and fromName and toName then
        local fNameIds = LookupNodeIds(fromName)
        local tNameIds = LookupNodeIds(toName)
        if fNameIds and tNameIds then
            local toSet = {}
            for _, tid in ipairs(tNameIds) do toSet[tid] = true end
            local sec = ShortestFlightSec(fNameIds, toSet)
            if sec and sec > 0 then
                return sec, false
            end
        end
    end
    return nil, false
end

local function CacheTaxiMapNodes()
    for k in pairs(taxiSlots) do taxiSlots[k] = nil end
    currentTaxiOrigin = nil

    -- 1. Modern C_TaxiMap nodeIDs (WoW 16001)
    local mapID = GetTaxiMapID and GetTaxiMapID()
    if mapID and C_TaxiMap and C_TaxiMap.GetAllTaxiNodes then
        local ok, list = pcall(C_TaxiMap.GetAllTaxiNodes, mapID)
        if ok and type(list) == "table" then
            for i = 1, #list do
                local info = list[i]
                if type(info) == "table" and info.slotIndex then
                    taxiSlots[info.slotIndex] = {
                        id = info.nodeID,
                        name = info.name,
                    }
                end
            end
        end
    end

    -- 2. Scan classic slot API & capture CURRENT origin before player clicks
    local num = (NumTaxiNodes and NumTaxiNodes()) or 0
    for i = 1, num do
        local nodeType = TaxiNodeGetType and TaxiNodeGetType(i)
        local name = TaxiNodeName and TaxiNodeName(i)
        local existing = taxiSlots[i]
        taxiSlots[i] = {
            id   = existing and existing.id or nil,
            name = name or (existing and existing.name) or nil,
            type = nodeType,
        }
        if nodeType == "CURRENT" then
            currentTaxiOrigin = taxiSlots[i]
        end
    end
end

local function FindCurrentTaxiNode()
    if currentTaxiOrigin and (currentTaxiOrigin.name or currentTaxiOrigin.id) then
        return currentTaxiOrigin
    end
    if NumTaxiNodes and TaxiNodeGetType and TaxiNodeName then
        local n = NumTaxiNodes() or 0
        for i = 1, n do
            if TaxiNodeGetType(i) == "CURRENT" then
                return { id = taxiSlots[i] and taxiSlots[i].id, name = TaxiNodeName(i) }
            end
        end
    end
    return nil
end

local function StopFlightTicker()
    if flightTicker then
        flightTicker:Cancel()
        flightTicker = nil
    end
end

local function UpdateActiveFlight()
    if not activeFlight then
        StopFlightTicker()
        return
    end
    if VF.db and VF.db.settings and VF.db.settings.showFlightTimer == false then
        if VF.TimerBar and VF.TimerBar.Hide then VF.TimerBar:Hide() end
        return
    end

    local onTaxi = (UnitOnTaxi and UnitOnTaxi("player")) and true or false
    local now = GetTime()

    if onTaxi then
        if not activeFlight.airborne then
            activeFlight.airborne = true
            activeFlight.startTime = now
            if IsInFlightActive() and VF.TimerBar and VF.TimerBar.Hide then
                VF.TimerBar:Hide()
            end
        end
        if IsInFlightActive() then
            -- Yield the flight bar to InFlight (or Quartz+InFlight) to avoid duplicate bars,
            -- while still learning the exact duration on landing and playing flightLandingSound.
            return
        end
        local elapsed = now - activeFlight.startTime
        local dur = activeFlight.duration
        local shortDest = string.match(activeFlight.to or "", "^([^,]+)") or activeFlight.to or VF.L["DESTINATION_DEFAULT"]
        local title = VF.L["KIND_FLIGHT"] .. " " .. VF.ARROW_ICON .. " " .. shortDest
        local caption, remSec, progress
        if dur and dur > 0 then
            remSec = math.max(0, math.floor((dur - elapsed) + 0.5))
            progress = math.min(1.0, math.max(0.0, elapsed / dur))
            caption = (activeFlight.isExact and "" or "~") .. VF:FormatTime(remSec)
        else
            remSec = math.floor(elapsed + 0.5)
            progress = 0.5
            caption = VF:FormatTime(remSec)
        end
        if VF.TimerBar and VF.TimerBar.Update then
            VF.TimerBar:Update({
                kind = "flight",
                title = title,
                caption = caption,
                remainingSec = remSec,
                totalDuration = dur or 120,
                progress = progress,
                isRiding = true,
                destName = shortDest,
                isUnknownDuration = not (dur and dur > 0),
            })
        end
    else
        if activeFlight.airborne then
            -- Landed! Save exact measured duration (guard against aborted/disconnected flights < 50% of estimate)
            local totalElapsed = math.floor((now - activeFlight.startTime) + 0.5)
            local estDur = activeFlight.duration
            local validFlight = (not estDur) or (totalElapsed >= estDur * 0.5)
            if totalElapsed >= 8 and validFlight and activeFlight.from and activeFlight.to and VF.db then
                VF.db.flightTimes = VF.db.flightTimes or {}
                VF.db.flightTimes[FlightKey(activeFlight.from, activeFlight.to)] = totalElapsed
            end
            activeFlight = nil
            StopFlightTicker()
            if VF.TimerBar and VF.TimerBar.Hide then VF.TimerBar:Hide() end
            if VF.db and VF.db.settings and VF.PlayArrivalSound then
                local snd = VF.db.settings.flightLandingSound
                if snd and snd ~= "off" and snd ~= false then
                    VF:PlayArrivalSound(snd == true and "alarm_3" or snd)
                end
            end
        elseif (now - activeFlight.clickedAt) > 6 then
            -- Flight never started (e.g. not enough copper or cancelled)
            activeFlight = nil
            StopFlightTicker()
        end
    end
end

local function OnTakeTaxiNode(slot)
    if VF.db and VF.db.settings and VF.db.settings.showFlightTimer == false then return end
    if not slot then return end

    local origin = FindCurrentTaxiNode()
    local cachedDest = taxiSlots[slot]
    local fromName = origin and origin.name or nil
    local fromId   = origin and origin.id or nil
    local toName   = (cachedDest and cachedDest.name) or (TaxiNodeName and TaxiNodeName(slot)) or nil
    local toId     = cachedDest and cachedDest.id or nil
    if not toName or toName == "" then return end

    local dur, isExact = Flight:EstimateDuration(fromName, toName, fromId, toId)
    activeFlight = {
        fromId    = fromId,
        toId      = toId,
        from      = fromName,
        to        = toName,
        duration  = dur,
        isExact   = isExact,
        clickedAt = GetTime(),
        startTime = GetTime(),
        airborne  = false,
    }
    StopFlightTicker()
    if C_Timer and C_Timer.NewTicker then
        flightTicker = C_Timer.NewTicker(0.25, UpdateActiveFlight)
    end
end

local function OnTaxiNodeHover(button)
    if VF.db and VF.db.settings and VF.db.settings.showFlightTooltip == false then return end
    if not button or not button.GetID or not TaxiNodeGetType or not TaxiNodeName then return end
    local slot = button:GetID()
    if not slot then return end
    local nodeType = TaxiNodeGetType(slot)
    if nodeType ~= "REACHABLE" and nodeType ~= "DISTANT" then return end

    local origin = FindCurrentTaxiNode()
    local cachedDest = taxiSlots[slot]
    local fromName = origin and origin.name or nil
    local fromId   = origin and origin.id or nil
    local toName   = (cachedDest and cachedDest.name) or TaxiNodeName(slot)
    local toId     = cachedDest and cachedDest.id or nil
    if (not fromName and not fromId) or (not toName and not toId) or (fromName and fromName == toName) then return end

    local sec, isExact = Flight:EstimateDuration(fromName, toName, fromId, toId)
    if sec and sec > 0 and GameTooltip and GameTooltip:IsShown() then
        local L = VF.L
        local timeStr = (isExact and "" or "~") .. VF:FormatTime(sec)
        local color = isExact and "|cff38D975" or "|cff66CCFF"
        GameTooltip:AddLine(string.format("|cffE5B842%s:|r %s%s|r", L["FLIGHT_TIME_LABEL"], color, timeStr))
        GameTooltip:Show()
    end
end

function Flight:Init()
    if hooksInstalled then return end
    hooksInstalled = true
    BuildFlightGraph()

    VF:RegisterGameEvent("TAXIMAP_OPENED", CacheTaxiMapNodes)

    if type(TakeTaxiNode) == "function" then
        hooksecurefunc("TakeTaxiNode", OnTakeTaxiNode)
    end
    if type(TaxiNodeOnButtonEnter) == "function" then
        hooksecurefunc("TaxiNodeOnButtonEnter", OnTaxiNodeHover)
    end
end

VF:RegisterGameEvent("PLAYER_LOGIN", function()
    Flight:Init()
end)
