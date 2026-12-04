-- Voyager: Forever - Modules/OpenMapBridge.lua
-- Optional OpenMapAPI v5 Integration:
-- 1. Live 1-second ticking timetable injected into OpenMap Boat & Zeppelin hover tooltips.
-- 2. Star-able "Voyager: Forever" -> "City Timetable" toggle in OpenMap's Show menu.
-- Strictly zero-taint (all hook flags stored in file-local Lua variables; never writes onto Blizzard frames).

local _, VF = ...
VF.OpenMapBridge = {}
local Bridge = VF.OpenMapBridge

local initialized = false
local tooltipHooked = false
local activeTooltip = nil
local activeMatch = nil
local tooltipTicker = nil

local ZONE_ALIASES = {
    ["elwynn forest"]    = { "stormwind", "stormwind harbor" },
    ["stormwind city"]   = { "stormwind", "stormwind harbor" },
    ["stormwind"]        = { "stormwind", "stormwind harbor" },
    ["wetlands"]         = { "menethil", "menethil harbor" },
    ["darkshore"]        = { "auberdine" },
    ["teldrassil"]       = { "rut'theran", "rut'theran village", "darnassus" },
    ["dustwallow marsh"] = { "theramore" },
    ["stranglethorn"]    = { "booty bay", "grom'gol" },
    ["the barrens"]      = { "ratchet" },
    ["durotar"]          = { "orgrimmar" },
    ["tirisfal glades"]  = { "undercity" },
    ["hillsbrad"]        = { "southshore" },
    ["feralas"]          = { "feathermoon", "forgotten coast" },
    ["tanaris"]          = { "steamwheedle" },
    ["mulgore"]          = { "mulgore" },
    ["alterac"]          = { "dalaran" },
}

local function SideMatchesZone(sideName, zoneText)
    if not sideName or not zoneText or zoneText == "" then return false end
    local sLow = string.lower(sideName)
    local zLow = string.lower(zoneText)
    if string.find(zLow, sLow, 1, true) or string.find(sLow, zLow, 1, true) then
        return true
    end
    for k, aliases in pairs(ZONE_ALIASES) do
        if string.find(zLow, k, 1, true) then
            for _, al in ipairs(aliases) do
                if string.find(sLow, al, 1, true) then return true end
            end
        end
    end
    return false
end

local function MatchTooltipToTransport(tt)
    if not tt or not tt.GetName then return nil end
    local name = tt:GetName()
    local line1 = _G[name .. "TextLeft1"]
    local titleText = line1 and line1:GetText()
    if not titleText or titleText == "" then return nil end
    local lowTitle = string.lower(titleText)

    -- Collect full tooltip text to identify boat/zeppelin/airship destination
    local fullText = lowTitle
    for i = 2, math.min(6, tt:NumLines() or 0) do
        local fs = _G[name .. "TextLeft" .. i]
        local txt = fs and fs:GetText()
        if txt then fullText = fullText .. " " .. string.lower(txt) end
    end

    if not (string.find(fullText, "boat", 1, true) or string.find(fullText, "zeppelin", 1, true)
        or string.find(fullText, "airship", 1, true) or string.find(fullText, "ship", 1, true)
        or string.find(fullText, "dock", 1, true) or string.find(fullText, "harbor", 1, true)) then
        return nil
    end

    local mapZone = ""
    if WorldMapFrame and WorldMapFrame.GetMapID and C_Map and C_Map.GetMapInfo then
        local mapID = WorldMapFrame:GetMapID()
        local mi = mapID and C_Map.GetMapInfo(mapID)
        if mi and mi.name then mapZone = mi.name end
    end

    for _, tr in ipairs((VF.Data and VF.Data.Transports) or {}) do
        if tr.kind ~= "tram" and tr.a and tr.b then
            local aLow = string.lower(tr.a[1] or "")
            local bLow = string.lower(tr.b[1] or "")
            local matchB = (bLow ~= "" and string.find(fullText, bLow, 1, true))
            local matchA = (aLow ~= "" and string.find(fullText, aLow, 1, true))
            if matchB and (SideMatchesZone(tr.a[1], mapZone) or not tr.oneWay) then
                return { tr = tr, side = "a" }
            elseif matchA and not tr.oneWay and SideMatchesZone(tr.b[1], mapZone) then
                return { tr = tr, side = "b" }
            end
        end
    end
    return nil
end

local function RefreshLiveTooltipLine()
    if not activeTooltip or not activeMatch or not activeTooltip:IsShown() then
        activeTooltip, activeMatch = nil, nil
        return
    end
    local tr = activeMatch.tr
    local side = activeMatch.side
    local arrSec, depSec, isTimed, _, _, ageSec = VF.Transit:GetNextArrival(tr.id, side)
    local caption
    if isTimed then
        if arrSec == 0 then
            caption = "|cff38D975" .. string.format(VF.L["BOARDING_FMT"], VF:FormatTime(depSec or 0)) .. "|r"
        else
            caption = "|cff66CCFF" .. string.format(VF.L["ARRIVES_DEPARTS_FMT"], VF:FormatTime(arrSec), VF:FormatTime(depSec or arrSec)) .. "|r"
        end
        if ageSec and ageSec >= 2700 then
            caption = caption .. " |cffF6AD55(" .. math.floor(ageSec / 60) .. "m)|r"
        end
    else
        caption = "|cff8892A0" .. VF.L["NO_DATA"] .. "|r"
    end

    if activeMatch.lineFS then
        activeMatch.lineFS:SetText(caption)
        activeTooltip:Show()
    end
end

local function HookGameTooltip()
    if tooltipHooked or not GameTooltip then return end
    tooltipHooked = true

    GameTooltip:HookScript("OnShow", function(tt)
        if not (WorldMapFrame and WorldMapFrame:IsShown()) then return end
        local match = MatchTooltipToTransport(tt)
        if not match then return end
        tt:AddLine(" ")
        tt:AddLine("|cffE5B842Voyager: Forever|r")
        tt:AddLine("...")
        local lineIdx = tt:NumLines()
        match.lineFS = _G[tt:GetName() .. "TextLeft" .. lineIdx]
        activeTooltip = tt
        activeMatch = match
        RefreshLiveTooltipLine()
        if not tooltipTicker and C_Timer and C_Timer.NewTicker then
            tooltipTicker = C_Timer.NewTicker(1.0, RefreshLiveTooltipLine)
        end
    end)

    GameTooltip:HookScript("OnHide", function(tt)
        if tt == activeTooltip then
            activeTooltip, activeMatch = nil, nil
        end
    end)
end

function Bridge:Init()
    if initialized then return end
    local api = _G.OpenMapAPI
    if not api then return end
    initialized = true

    HookGameTooltip()

    if type(api.RegisterShowMenuToggle) == "function" then
        pcall(api.RegisterShowMenuToggle, api, {
            id       = "voyager_timetable",
            section  = "Voyager: Forever",
            label    = VF.L["OPENMAP_TOGGLE_TIMETABLE"],
            get      = function() return _G.VoyagerForeverTimetableCard and _G.VoyagerForeverTimetableCard:IsShown() or false end,
            set      = function(val)
                if val then VF.TimetableCard:Show() else VF.TimetableCard:Hide() end
            end,
        })
    end
end

VF:RegisterGameEvent("PLAYER_LOGIN", function()
    C_Timer.After(2, function() Bridge:Init() end)
end)
