-- Voyager: Forever - Modules/OpenMapBridge.lua
-- Optional OpenMapAPI v5 Integration:
-- 1. Live 1-second ticking timetable injected into OpenMap Boat, Zeppelin & Airship hover tooltips.
-- 2. Star-able "Voyager: Forever" -> "City Timetable" toggle in OpenMap's Show menu.
-- Strictly zero-taint (all hook flags stored in file-local Lua variables; never writes onto Blizzard frames).

local _, VF = ...
VF.OpenMapBridge = {}
local Bridge = VF.OpenMapBridge

local OWNER = "VoyagerForever"
local initialized = false
local tooltipHooked = false
local isInjectingTooltip = false
local tooltipTicker = nil
local activeTooltipState = nil -- { tr = ..., side = ..., lineIdx = ... }
local zoneNameCache = {}

local function IsSecret(v)
    local fn = rawget(_G, "issecretvalue")
    return fn and fn(v) or false
end

-- Maps city/harbor uiMapIDs to the outdoor zone names OpenMap displays in "To <Zone>" tooltips
local ZONE_ALIASES = {
    [1453] = { "elwynn forest", "stormwind", "stormwind city", "stormwind harbor" },
    [1411] = { "durotar", "orgrimmar" },
    [1420] = { "tirisfal glades", "undercity", "brill" },
    [1438] = { "teldrassil", "rut'theran", "darnassus" },
    [1437] = { "wetlands", "menethil", "menethil harbor" },
    [1445] = { "dustwallow marsh", "theramore" },
    [1439] = { "darkshore", "auberdine" },
    [1434] = { "stranglethorn", "stranglethorn vale", "booty bay", "grom'gol" },
    [1413] = { "barrens", "the barrens", "ratchet" },
    [1424] = { "hillsbrad", "hillsbrad foothills", "southshore" },
    [1446] = { "tanaris", "steamwheedle", "gadgetzan" },
    [1444] = { "feralas", "feathermoon", "forgotten coast" },
    [1416] = { "alterac", "dalaran", "hillsbrad" },
    [1412] = { "mulgore", "thunder bluff" },
}

local function GetOpenMapAPI()
    local api = rawget(_G, "OpenMapAPI")
    if type(api) == "table" and tonumber(api.major) == 1 then
        return api
    end
    return nil
end

local function GetMapNameCached(uiMapID)
    if not uiMapID then return "" end
    if zoneNameCache[uiMapID] ~= nil then return zoneNameCache[uiMapID] end
    local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(uiMapID)
    local n = (info and info.name) or ""
    zoneNameCache[uiMapID] = n
    return n
end

local function BuildCountdownLine(tr, side)
    local arrSec, depSec, isTimed, _, _, ageSec = VF.Transit:GetNextArrival(tr.id, side)
    if isTimed and arrSec ~= nil then
        local caption
        if arrSec <= 0 then
            caption = "|cff38D975" .. string.format(VF.L["BOARDING_FMT"], VF:FormatTime(depSec or 0)) .. "|r"
        else
            caption = "|cff66CCFF" .. string.format(VF.L["ARRIVES_DEPARTS_FMT"], VF:FormatTime(arrSec), VF:FormatTime(depSec or arrSec)) .. "|r"
        end
        if ageSec and ageSec >= 7200 then
            caption = caption .. " |cffF87171(" .. math.max(2, math.floor(ageSec / 3600)) .. "h)|r"
        elseif ageSec and ageSec >= 2700 then
            caption = caption .. " |cffF6AD55(" .. math.floor(ageSec / 60) .. "m)|r"
        end
        return caption
    end
    local rideSec = (side == "b") and (tr.ba or tr.ab or 90) or (tr.ab or 90)
    local waitDef = (side == "b") and (tr.waitB or tr.waitA or 150) or (tr.waitA or 150)
    return string.format("|cff8892A0%s (%s / ~%s)|r", VF.L["NO_DATA"], VF:FormatTime(rideSec), VF:FormatTime(waitDef))
end

local function StopTooltipTicker()
    if tooltipTicker then
        tooltipTicker:Cancel()
        tooltipTicker = nil
    end
    activeTooltipState = nil
end

local function MatchTransportForTooltip(kindHint, line2, cursorMapID)
    local transports = VF.Data and VF.Data.Transports
    if not transports or not line2 or line2 == "" then return nil, nil end
    local low2 = string.lower(line2)

    local function SideMatchesText(side, txt)
        if not side then return false end
        local dockLow = string.lower(side[1] or "")
        local zLow = string.lower(GetMapNameCached(side[5]))
        if dockLow ~= "" and string.find(txt, dockLow, 1, true) then return true end
        if zLow ~= "" and string.find(txt, zLow, 1, true) then return true end
        local aliases = side[5] and ZONE_ALIASES[side[5]]
        if aliases then
            for _, al in ipairs(aliases) do
                if string.find(txt, al, 1, true) then return true end
            end
        end
        return false
    end

    local cursorZoneLow = cursorMapID and string.lower(GetMapNameCached(cursorMapID)) or ""
    local function SideMatchesCursor(side)
        if not side or not cursorMapID then return false end
        if side[5] == cursorMapID then return true end
        if cursorZoneLow ~= "" and SideMatchesText(side, cursorZoneLow) then return true end
        return false
    end

    -- 1. Prefer exact cursor zone (including city/outdoor aliases like Stormwind <-> Elwynn Forest) + destination match
    for _, tr in ipairs(transports) do
        if tr.kind ~= "tram" and (not kindHint or tr.kind == kindHint) and tr.a and tr.b then
            if SideMatchesCursor(tr.a) and SideMatchesText(tr.b, low2) then
                return tr, "a"
            end
            if not tr.oneWay and SideMatchesCursor(tr.b) and SideMatchesText(tr.a, low2) then
                return tr, "b"
            end
        end
    end

    -- 2. Fallback: route line hover ("Wetlands - Dustwallow Marsh") where both sides appear in line2
    for _, tr in ipairs(transports) do
        if tr.kind ~= "tram" and (not kindHint or tr.kind == kindHint) and tr.a and tr.b then
            if SideMatchesText(tr.a, low2) and SideMatchesText(tr.b, low2) then
                return tr, "a"
            end
        end
    end

    -- 3. Fallback: single destination match
    for _, tr in ipairs(transports) do
        if tr.kind ~= "tram" and (not kindHint or tr.kind == kindHint) and tr.a and tr.b then
            if SideMatchesText(tr.b, low2) then return tr, "a" end
            if not tr.oneWay and SideMatchesText(tr.a, low2) then return tr, "b" end
        end
    end
    return nil, nil
end

local function HookGameTooltip(api)
    if tooltipHooked or not GameTooltip or not GameTooltip.HookScript then return end
    tooltipHooked = true

    GameTooltip:HookScript("OnHide", function()
        StopTooltipTicker()
    end)

    GameTooltip:HookScript("OnShow", function(tt)
        if isInjectingTooltip then return end
        StopTooltipTicker()
        if VF.db and VF.db.settings and VF.db.settings.showOpenMapTooltips == false then return end
        if not (WorldMapFrame and WorldMapFrame:IsShown()) then return end

        local line1FS = _G["GameTooltipTextLeft1"]
        local line2FS = _G["GameTooltipTextLeft2"]
        local line1 = line1FS and line1FS:GetText()
        local line2 = line2FS and line2FS:GetText()
        if not line1 or not line2 or IsSecret(line1) or IsSecret(line2) then return end
        if type(line1) ~= "string" or type(line2) ~= "string" then return end

        local low1 = string.lower(line1)
        local kindHint = nil
        local BOAT_KEYS = {
            boat = true, ship = true, ferry = true,
            ["hajó"] = true, schiff = true, boot = true,
            bateau = true, navire = true, barco = true, nave = true,
            ["корабль"] = true, ["судно"] = true,
            ["배"] = true, ["선박"] = true, ["船"] = true, ["轮船"] = true, ["輪船"] = true,
        }
        local ZEP_KEYS = {
            zeppelin = true, dirigeable = true, ["zepelín"] = true, zepelim = true,
            ["дирижабль"] = true, ["비행선"] = true, ["飞艇"] = true, ["飛艇"] = true,
        }
        local AIR_KEYS = {
            airship = true, ["léghajó"] = true, luftschiff = true,
            ["aéronef"] = true, dirigible = true, aeronave = true,
            ["воздушный корабль"] = true, ["飞船"] = true, ["飛船"] = true,
        }
        if BOAT_KEYS[low1] then
            kindHint = "boat"
        elseif ZEP_KEYS[low1] then
            kindHint = "zeppelin"
        elseif AIR_KEYS[low1] then
            kindHint = "airship"
        elseif VF.Locales then
            for _, loc in pairs(VF.Locales) do
                if type(loc) == "table" then
                    if loc.KIND_BOAT and string.lower(loc.KIND_BOAT) == low1 then kindHint = "boat"; break end
                    if loc.KIND_ZEPPELIN and string.lower(loc.KIND_ZEPPELIN) == low1 then kindHint = "zeppelin"; break end
                    if loc.KIND_AIRSHIP and string.lower(loc.KIND_AIRSHIP) == low1 then kindHint = "airship"; break end
                end
            end
        end
        if not kindHint then
            return
        end

        -- Avoid duplicate injection if already added
        local numLines = tt:NumLines() or 0
        for i = 1, numLines do
            local fs = _G["GameTooltipTextLeft" .. i]
            local txt = fs and fs:GetText()
            if txt and not IsSecret(txt) and type(txt) == "string" and string.find(txt, "Voyager: Forever", 1, true) then
                return
            end
        end

        local cursorMapID = nil
        if api and api.CursorPosition and api.MapAt then
            local ok, u, v = pcall(api.CursorPosition)
            if ok and u and v then
                local okM, mid = pcall(api.MapAt, u, v)
                if okM and mid then cursorMapID = mid end
            end
        elseif WorldMapFrame and WorldMapFrame.GetMapID then
            cursorMapID = WorldMapFrame:GetMapID()
        end

        local tr, side = MatchTransportForTooltip(kindHint, line2, cursorMapID)
        if not tr then return end

        local fromName = (side == "b") and tr.b[1] or tr.a[1]
        local toName   = (side == "b") and tr.a[1] or tr.b[1]

        isInjectingTooltip = true
        tt:AddLine(" ")
        tt:AddLine(string.format("|cffE5B842Voyager: Forever|r — |cffffffff%s %s %s|r", fromName, VF.ARROW_ICON, toName))
        tt:AddLine(BuildCountdownLine(tr, side))
        local countdownIdx = tt:NumLines()
        tt:Show()
        isInjectingTooltip = false

        activeTooltipState = { tr = tr, side = side, lineIdx = countdownIdx }
        if C_Timer and C_Timer.NewTicker then
            tooltipTicker = C_Timer.NewTicker(1.0, function()
                if not activeTooltipState or not GameTooltip or not GameTooltip:IsShown() then
                    StopTooltipTicker()
                    return
                end
                local fs = _G["GameTooltipTextLeft" .. activeTooltipState.lineIdx]
                if fs and fs.SetText then
                    fs:SetText(BuildCountdownLine(activeTooltipState.tr, activeTooltipState.side))
                else
                    StopTooltipTicker()
                end
            end)
        end
    end)
end

function Bridge:Init()
    if initialized then return end
    local api = GetOpenMapAPI()
    if not api then return end
    initialized = true

    HookGameTooltip(api)

    if type(api.RegisterMenuToggle) == "function" then
        pcall(api.RegisterMenuToggle, OWNER, {
            id      = "voyager_timetable",
            tab     = "show",
            section = "Voyager: Forever",
            label   = VF.L["OPENMAP_TOGGLE_TIMETABLE"],
            icon    = "Interface\\Icons\\INV_Misc_PocketWatch_01",
            get     = function() return _G.VoyagerForeverTimetableCard and _G.VoyagerForeverTimetableCard:IsShown() or false end,
            set     = function(val)
                if val then VF.TimetableCard:Show() else VF.TimetableCard:Hide() end
            end,
            grey    = false,
        })
    end
end

VF:RegisterGameEvent("PLAYER_LOGIN", function()
    C_Timer.After(2, function() Bridge:Init() end)
end)
