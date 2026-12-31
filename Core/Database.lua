-- Voyager: Forever - Core/Database.lua
-- Account-Wide Shared SavedVariables (Zero-Packet Alt Sync across characters on the same ruleset)

local _, VF = ...
VF.Database = {}
local Database = VF.Database

local MAX_GOSSIP_SEEN = 300
local MAX_SIGHTING_AGE = 21600 -- 6 hours local retention (P2P relay stays capped at 2h)

function Database:Init()
    VoyagerForeverDB = VoyagerForeverDB or {}
    local db = VoyagerForeverDB
    db.version = db.version or 1
    db.sightings = db.sightings or {}
    db.gossipSeen = db.gossipSeen or {}
    db.driftSamples = db.driftSamples or {}
    db.flightTimes = db.flightTimes or {}
    db.favorites = db.favorites or {}
    db.peerBook = db.peerBook or {}
    db.probedPeers = db.probedPeers or {}
    db.settings = db.settings or {}
    local DEFAULTS = {
        showTimerBar          = true,
        showDockCountdown     = true,
        showUntimedBar        = false,
        showTramPlatformPill  = true,
        showFlightTimer       = true,
        showFlightTooltip     = true,
        useQuartzBars         = true,
        showFavoritesHUD      = false,
        showWorldMapPins      = true,
        showOpenMapTooltips   = true,
        showMinimapPierBadges = true,
        showTramMinimapTracks = true,
        showWorldMapButton    = true,
        showMinimapButton     = true,
        showTimetableOnLogin  = false,
        uiFrameStyle          = "modern",
        uiColorTheme          = "voyager",
        skinElvUI             = true,
        enableInFlightCompat  = true,
        enableNavClick        = true,
        showSeasonalEffects   = true,
        seasonalThemeOverride = "auto",
        enableP2PSync          = true,
        enablePublicYellSync   = true,
        enableWhisperDiscovery = true,
        enableExternalHarvest  = true,
        arrivalSound          = "boat_dock",
        departureSoundLeadSec = 20,
        flightLandingSound    = "off",
        language              = "AUTO",
        debug                 = false,
    }
    for k, v in pairs(DEFAULTS) do
        if db.settings[k] == nil then db.settings[k] = v end
    end

    VF.db = db
    if VF.ApplyLocale then VF:ApplyLocale() end
    self:PruneExpired()
end

function Database:GetSightingsTable()
    if not VF.db then self:Init() end
    local rs = VF:GetRulesetKey()
    VF.db.sightings[rs] = VF.db.sightings[rs] or {}
    return VF.db.sightings[rs]
end

function Database:GetSighting(routeId)
    if not routeId then return nil end
    local tbl = self:GetSightingsTable()
    local s = tbl[routeId]
    if not s or not s.seenAt then return nil end
    local age = GetServerTime() - s.seenAt
    if age < -120 or age > MAX_SIGHTING_AGE then
        return nil
    end
    return s
end

function Database:SaveSighting(routeId, epochMs, seenAt, tier, verified, oHash4)
    if not routeId or not epochMs then return end
    local tbl = self:GetSightingsTable()
    tbl[routeId] = {
        epochMs  = epochMs,
        seenAt   = seenAt or GetServerTime(),
        tier     = tier or 3,
        verified = verified and true or false,
        oHash4   = oHash4 or "",
    }
end

function Database:PruneExpired()
    if not VF.db then return end
    local now = GetServerTime()
    -- Prune sightings older than 2h hard TTL
    for _, rsTbl in pairs(VF.db.sightings or {}) do
        for rId, s in pairs(rsTbl) do
            if not s or not s.seenAt or (now - s.seenAt) > MAX_SIGHTING_AGE then
                rsTbl[rId] = nil
            end
        end
    end
    -- Prune persisted gossipSeen (older than 30 min) and enforce 300-entry cap
    local seen = VF.db.gossipSeen or {}
    local list = {}
    for key, ts in pairs(seen) do
        if type(ts) == "number" and (now - ts) <= 1800 then
            list[#list + 1] = { k = key, t = ts }
        else
            seen[key] = nil
        end
    end
    if #list > MAX_GOSSIP_SEEN then
        table.sort(list, function(a, b) return a.t > b.t end)
        for i = MAX_GOSSIP_SEEN + 1, #list do
            seen[list[i].k] = nil
        end
    end

    -- Prune peerBook (21d TTL, 200 cap per scope) & probedPeers (30d TTL, 3000 cap per scope)
    local function PruneScopedTimestamps(root, ttlSec, maxCount)
        if type(root) ~= "table" then return end
        for _, scopeTbl in pairs(root) do
            if type(scopeTbl) == "table" then
                local items = {}
                for k, ts in pairs(scopeTbl) do
                    if type(ts) == "number" and (now - ts) <= ttlSec then
                        items[#items + 1] = { k = k, t = ts }
                    else
                        scopeTbl[k] = nil
                    end
                end
                if #items > maxCount then
                    table.sort(items, function(a, b) return a.t > b.t end)
                    for i = maxCount + 1, #items do
                        scopeTbl[items[i].k] = nil
                    end
                end
            end
        end
    end
    PruneScopedTimestamps(VF.db.peerBook, 21 * 86400, 200)
    PruneScopedTimestamps(VF.db.probedPeers, 30 * 86400, 3000)
end

function Database:GetPeerScopeKey()
    local faction = (UnitFactionGroup and UnitFactionGroup("player")) or "Neutral"
    return VF:GetRulesetKey() .. ":" .. tostring(faction)
end

function Database:GetPeerBook()
    if not VF.db then self:Init() end
    VF.db.peerBook = VF.db.peerBook or {}
    local scope = self:GetPeerScopeKey()
    VF.db.peerBook[scope] = VF.db.peerBook[scope] or {}
    return VF.db.peerBook[scope]
end

function Database:GetProbedPeers()
    if not VF.db then self:Init() end
    VF.db.probedPeers = VF.db.probedPeers or {}
    local scope = self:GetPeerScopeKey()
    VF.db.probedPeers[scope] = VF.db.probedPeers[scope] or {}
    return VF.db.probedPeers[scope]
end

function Database:HasGossipSeen(key, cooldownSec)
    if not VF.db or not VF.db.gossipSeen or not key then return false end
    local ts = VF.db.gossipSeen[key]
    if not ts then return false end
    return (GetServerTime() - ts) < (cooldownSec or 900)
end

function Database:MarkGossipSeen(key)
    if not VF.db or not key then return end
    VF.db.gossipSeen = VF.db.gossipSeen or {}
    VF.db.gossipSeen[key] = GetServerTime()
end

VF:RegisterGameEvent("ADDON_LOADED", function(addonName)
    if addonName == VF.ADDON_NAME then
        Database:Init()
    end
end)
