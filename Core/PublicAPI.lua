-- Voyager: Forever - Core/PublicAPI.lua
-- Strictly read-only public Lua API (_G.VoyagerForeverAPI v1) for WeakAuras, OpenMap, Guild Ledger, and companion addons.
-- External callers can NEVER inject sightings or trigger network broadcasts. All returned tables are fresh shallow copies.

local _, VF = ...

local API_VERSION = 1
local ALLOWED_EVENTS = {
    FT_TIMETABLE_UPDATED = true,
    FT_CALIBRATED        = true,
    FT_BOARDING_STARTED  = true,
    FT_FAVORITES_UPDATED = true,
}

local callbacks = {}

local function ShallowCopy(src)
    if type(src) ~= "table" then return src end
    local dst = {}
    for k, v in pairs(src) do
        dst[k] = v
    end
    return dst
end

local function FireExternal(event, ...)
    local list = callbacks[event]
    if not list then return end
    for i = 1, #list do
        pcall(list[i], event, ...)
    end
end

-- Bridge internal events to external allowlisted callbacks
VF:On("TIMETABLE_UPDATED", function(routeId) FireExternal("FT_TIMETABLE_UPDATED", routeId) end)
VF:On("CALIBRATED",        function(routeId) FireExternal("FT_CALIBRATED", routeId) end)
VF:On("BOARDING_STARTED",  function(serviceId, side) FireExternal("FT_BOARDING_STARTED", serviceId, side) end)
VF:On("FAVORITES_UPDATED", function(favKey, isFav) FireExternal("FT_FAVORITES_UPDATED", favKey, isFav) end)

local API = {}

function API:GetVersion()
    return VF.version or "1.0.0"
end

function API:GetAPIVersion()
    return API_VERSION
end

function API:GetNextArrival(serviceId, side)
    if not (VF.Transit and VF.Transit.GetNextArrival) then
        return nil, nil, false, nil, nil
    end
    return VF.Transit:GetNextArrival(serviceId, side or "a")
end

function API:GetRouteState(routeId)
    if type(routeId) ~= "string" then return nil end
    local route = VF.Data and VF.Data.TransitRoutes and VF.Data.TransitRoutes[routeId]
    local s = VF.Database and VF.Database:GetSighting(routeId)
    if not route or not s then return nil end
    local nowMs = GetServerTime() * 1000
    local phase = (nowMs - s.epochMs) % route.period
    local isDocked = false
    local departInSec = nil
    for _, stop in ipairs(route.stops or {}) do
        local stay = (stop[2] - stop[1]) % route.period
        local since = (phase - stop[1]) % route.period
        if since < stay then
            isDocked = true
            departInSec = math.floor((stay - since) / 1000 + 0.5)
            break
        end
    end
    return {
        routeId     = routeId,
        kind        = route.kind,
        periodMs    = route.period,
        epochMs     = s.epochMs,
        seenAt      = s.seenAt,
        ageSec      = math.max(0, GetServerTime() - s.seenAt),
        trustTier   = s.tier,
        verified    = s.verified and true or false,
        isDocked    = isDocked,
        departInSec = departInSec,
    }
end

function API:GetLocalDepartures()
    if not (VF.Transit and VF.Transit.GetLocalCityTransports) then return {} end
    local raw = VF.Transit:GetLocalCityTransports()
    local copy = {}
    for i = 1, #raw do
        copy[i] = ShallowCopy(raw[i])
    end
    return copy
end

function API:GetAllServices()
    local out = {}
    local list = VF.Data and VF.Data.Transports or {}
    for i = 1, #list do
        local tr = list[i]
        out[i] = {
            id      = tr.id,
            kind    = tr.kind,
            faction = tr.faction,
            from    = tr.a and tr.a[1] or "",
            to      = tr.b and tr.b[1] or "",
            oneWay  = tr.oneWay and true or false,
            circuit = tr.circuit and true or false,
            nextLeg = tr.nextLeg,
        }
    end
    return out
end

function API:GetCaption(serviceId, side)
    if not (VF.Transit and VF.Transit.GetCaption) then return "" end
    return VF.Transit:GetCaption(serviceId, side or "a")
end

function API:IsFavorite(serviceId, side)
    if type(serviceId) ~= "string" then return false end
    local key = serviceId .. ":" .. (side or "a")
    return (VF.db and VF.db.favorites and VF.db.favorites[key] == true) and true or false
end

function API:GetFavorites()
    local out = {}
    local favs = VF.db and VF.db.favorites
    local list = VF.Data and VF.Data.Transports
    if not favs or not list then return out end
    for i = 1, #list do
        local tr = list[i]
        local dirs = { { side = "a", from = tr.a and tr.a[1] or "", to = tr.b and tr.b[1] or "" } }
        if not tr.oneWay and tr.b then
            dirs[2] = { side = "b", from = tr.b[1] or "", to = tr.a and tr.a[1] or "" }
        end
        for _, d in ipairs(dirs) do
            local key = tr.id .. ":" .. d.side
            if favs[key] == true then
                local arrSec, depSec, isTimed, tier, bestRouteId, ageSec
                if VF.Transit and VF.Transit.GetNextArrival then
                    arrSec, depSec, isTimed, tier, bestRouteId, ageSec = VF.Transit:GetNextArrival(tr.id, d.side)
                end
                local caption = (VF.Transit and VF.Transit.GetCaption) and VF.Transit:GetCaption(tr.id, d.side) or ""
                out[#out + 1] = {
                    key         = key,
                    serviceId   = tr.id,
                    side        = d.side,
                    kind        = tr.kind,
                    from        = d.from,
                    to          = d.to,
                    isTimed     = isTimed and true or false,
                    isBoarding  = (isTimed and arrSec == 0) and true or false,
                    arrSec      = arrSec,
                    depSec      = depSec,
                    trustTier   = tier,
                    bestRouteId = bestRouteId,
                    ageSec      = ageSec,
                    caption     = caption,
                }
            end
        end
    end
    return out
end

function API:RegisterCallback(event, fn)
    if not ALLOWED_EVENTS[event] or type(fn) ~= "function" then return false end
    callbacks[event] = callbacks[event] or {}
    for i = 1, #callbacks[event] do
        if callbacks[event][i] == fn then return true end
    end
    callbacks[event][#callbacks[event] + 1] = fn
    return true
end

function API:UnregisterCallback(event, fn)
    local list = callbacks[event]
    if not list or type(fn) ~= "function" then return false end
    for i = #list, 1, -1 do
        if list[i] == fn then
            table.remove(list, i)
            return true
        end
    end
    return false
end

_G.VoyagerForeverAPI = API
-- Alias for compatibility with ForeverTransitAPI consumers
if not _G.ForeverTransitAPI then
    _G.ForeverTransitAPI = API
end
