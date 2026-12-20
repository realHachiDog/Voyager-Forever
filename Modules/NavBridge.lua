-- Voyager: Forever - Modules/NavBridge.lua
-- Optional click-to-navigate bridge using ONLY GuildLedger_Nav (via GuildLedgerAPI)
-- or Polestar_Nav (via Blizzard User Waypoint, which Polestar routes automatically).
-- Never implements its own navigation and never integrates with TomTom.

local _, VF = ...
VF.NavBridge = {}
local Nav = VF.NavBridge

function Nav:GetProvider()
    local glf = rawget(_G, "GuildLedgerAPI")
    if type(glf) == "table" and type(glf.SetWaypoint) == "function" then
        return "guildledger", "GuildLedger"
    end

    local hasPolestar = false
    if C_AddOns and C_AddOns.IsAddOnLoaded then
        hasPolestar = (C_AddOns.IsAddOnLoaded("Polestar") or C_AddOns.IsAddOnLoaded("Polestar_Nav")) and true or false
    end
    if not hasPolestar and rawget(_G, "Polestar_NavEngine") ~= nil then
        hasPolestar = true
    end
    if hasPolestar then
        return "polestar", "Polestar"
    end

    return nil, nil
end

function Nav:IsAvailable()
    if VF.db and VF.db.settings and VF.db.settings.enableNavClick == false then
        return false
    end
    return self:GetProvider() ~= nil
end

function Nav:ResolveDockCoords(serviceId, side)
    if not serviceId then return nil end
    local transports = VF.Data and VF.Data.Transports
    if type(transports) ~= "table" then return nil end
    for i = 1, #transports do
        local tr = transports[i]
        if tr and tr.id == serviceId then
            local dock = (side == "b" and tr.b) or tr.a
            if type(dock) == "table" then
                return dock[5], dock[6], dock[7], dock[1]
            end
            return nil
        end
    end
    return nil
end

function Nav:NavigateToService(serviceId, side, destName)
    local provider, providerName = self:GetProvider()
    if not provider then return false end

    local mapId, x, y, stationName = self:ResolveDockCoords(serviceId, side)
    if not (mapId and x and y) then return false end

    local label = (stationName or "") .. ((destName and destName ~= "") and (" -> " .. destName) or "")
    if provider == "guildledger" then
        local glf = rawget(_G, "GuildLedgerAPI")
        local ok, res = pcall(glf.SetWaypoint, glf, mapId, x, y, label)
        if not ok or res == false then return false end
    elseif provider == "polestar" then
        if not (C_Map and C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates) then
            return false
        end
        local nx, ny = x / 100, y / 100
        if nx < 0 or nx > 1 or ny < 0 or ny > 1 then return false end
        local pt = UiMapPoint.CreateFromCoordinates(mapId, nx, ny)
        if not pt then return false end
        C_Map.SetUserWaypoint(pt)
        if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
            C_SuperTrack.SetSuperTrackedUserWaypoint(true)
        end
    end

    local fmt = (VF.L and VF.L["NAV_WAYPOINT_SET_FMT"]) or "Navigation set (%s): %s"
    VF:Print(string.format(fmt, providerName, label))
    return true
end
