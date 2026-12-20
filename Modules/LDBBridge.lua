-- Voyager: Forever - Modules/LDBBridge.lua
-- Optional LibDataBroker-1.1 data object for Titan Panel, ChocolateBar, Bazooka,
-- ElvUI DataText, and any other LDB display addon.
-- Zero bundled libraries: detected lazily at PLAYER_LOGIN via LibStub.

local _, VF = ...
VF.LDBBridge = {}
local LDB = VF.LDBBridge

local dataObj = nil
local ticker  = nil

local function ShortLabel(s)
    if type(s) ~= "string" then return "" end
    local out = string.match(s, "^([^,%(]+)") or s
    out = string.gsub(out, "^%s+", "")
    out = string.gsub(out, "%s+$", "")
    return out
end

local function CollectFavorites(limit)
    local results = {}
    local favs = VF.db and VF.db.favorites
    local transports = VF.Data and VF.Data.Transports
    if type(favs) ~= "table" or type(transports) ~= "table" or not VF.Transit then
        return results
    end

    for _, tr in ipairs(transports) do
        if tr and tr.id then
            local sides = {}
            if tr.a then
                sides[#sides + 1] = { side = "a", from = tr.a[1], to = (tr.b and tr.b[1]) or "" }
            end
            if tr.b and not tr.oneWay then
                sides[#sides + 1] = { side = "b", from = tr.b[1], to = (tr.a and tr.a[1]) or "" }
            end
            for _, sd in ipairs(sides) do
                local favKey = tr.id .. ":" .. sd.side
                if favs[favKey] == true then
                    local arrSec, depSec, isTimed = VF.Transit:GetNextArrival(tr.id, sd.side)
                    results[#results + 1] = {
                        id         = tr.id,
                        kind       = tr.kind,
                        side       = sd.side,
                        from       = sd.from,
                        to         = sd.to,
                        arrSec     = arrSec,
                        depSec     = depSec,
                        isTimed    = isTimed and true or false,
                        isBoarding = (isTimed and arrSec == 0) and true or false,
                    }
                end
            end
        end
    end

    table.sort(results, function(a, b)
        if a.isTimed ~= b.isTimed then return a.isTimed end
        local ta = a.isBoarding and 0 or (a.arrSec or 999999)
        local tb = b.isBoarding and 0 or (b.arrSec or 999999)
        if ta ~= tb then return ta < tb end
        return (a.to or "") < (b.to or "")
    end)

    if limit and #results > limit then
        local trimmed = {}
        for i = 1, limit do trimmed[i] = results[i] end
        return trimmed
    end
    return results
end

local function UpdateLDBText()
    if not dataObj then return end
    local L = VF.L

    -- Priority 1: Active ride
    if VF.Transit and VF.Transit.activeRideServiceId and VF.Transit.activeRideDestName then
        local arrSec, _, isTimed = VF.Transit:GetNextArrival(VF.Transit.activeRideServiceId, VF.Transit.activeRideDestSide or "b")
        local dest = ShortLabel(VF.Transit.activeRideDestName)
        if isTimed and arrSec ~= nil then
            dataObj.text = "|cff38D975" .. dest .. " " .. VF:FormatTime(arrSec) .. "|r"
        else
            dataObj.text = "|cff38D975" .. dest .. " (" .. (L["STATUS_ONBOARD"] or "On board!") .. ")|r"
        end
        return
    end

    -- Priority 2: First timed local city transport
    if VF.Transit and VF.Transit.GetLocalCityTransports then
        local list = VF.Transit:GetLocalCityTransports()
        if type(list) == "table" then
            for _, item in ipairs(list) do
                if item and item.isTimed then
                    local dest = ShortLabel(item.to)
                    if item.isBoarding then
                        dataObj.text = "|cff38D975" .. dest .. " " .. VF:FormatTime(item.depSec or 0) .. "|r"
                    else
                        dataObj.text = "|cff66CCFF" .. dest .. " " .. VF:FormatTime(item.arrSec or 0) .. "|r"
                    end
                    return
                end
            end
        end
    end

    -- Priority 3: Soonest timed favorited transport
    local favList = CollectFavorites(6)
    for _, item in ipairs(favList) do
        if item.isTimed then
            local dest = ShortLabel(item.to)
            if item.isBoarding then
                dataObj.text = "|cff38D975" .. dest .. " " .. VF:FormatTime(item.depSec or 0) .. "|r"
            else
                dataObj.text = "|cff66CCFF" .. dest .. " " .. VF:FormatTime(item.arrSec or 0) .. "|r"
            end
            return
        end
    end

    dataObj.text = "Voyager"
end
LDB.Refresh = UpdateLDBText

local function OnLDBClick(_, btn)
    if IsControlKeyDown and IsControlKeyDown() then
        if VF.Settings and VF.Settings.Toggle then VF.Settings:Toggle() end
        return
    end
    if not VF.TimetableCard or not VF.TimetableCard.Toggle then return end
    if IsShiftKeyDown and IsShiftKeyDown() then
        VF.TimetableCard:Toggle("fav")
        return
    end
    if btn == "RightButton" then
        VF.TimetableCard:Toggle("all")
    else
        VF.TimetableCard:Toggle("local")
    end
end

local function AddRouteLine(tt, item)
    local L = VF.L
    local left = "|cffE2E8F0" .. (item.from or "") .. "|r " .. VF.ARROW_ICON .. " |cffFFFFFF" .. (item.to or "") .. "|r"
    local right
    if item.isTimed then
        if item.isBoarding then
            right = "|cff38D975" .. VF:FormatTime(item.depSec or 0) .. "|r"
        else
            right = "|cff66CCFF" .. VF:FormatTime(item.arrSec or 0) .. "|r"
        end
    else
        right = "|cff8892A0" .. (L["NO_DATA"] or "No timetable data") .. "|r"
    end
    tt:AddDoubleLine(left, right)
end

local function OnLDBTooltipShow(tt)
    if not tt then return end
    local L = VF.L
    tt:AddLine("|cffE5B842Voyager:|r |cff66CCFF" .. (L["TIMETABLE_TITLE"] or "City Timetable") .. "|r")

    local localList = (VF.Transit and VF.Transit.GetLocalCityTransports and VF.Transit:GetLocalCityTransports()) or {}
    if #localList > 0 then
        local maxRows = math.min(6, #localList)
        for i = 1, maxRows do
            AddRouteLine(tt, localList[i])
        end
    else
        local favList = CollectFavorites(6)
        if #favList > 0 then
            for i = 1, #favList do
                AddRouteLine(tt, favList[i])
            end
        else
            tt:AddLine("|cff8892A0" .. (L["TIMETABLE_EMPTY"] or "No boats, zeppelins, airships, or trams near your current zone.") .. "|r", nil, nil, nil, true)
        end
    end

    tt:AddLine(" ")
    tt:AddLine("|cff38D975" .. (L["BTN_CLICK_LOCAL"] or "Left-Click: Local City Timetable") .. "|r")
    tt:AddLine("|cff66CCFF" .. (L["BTN_CLICK_ALL"] or "Right-Click: World Timetable (All)") .. "|r")
    tt:AddLine("|cffF6AD55" .. (L["BTN_SHIFT_FAV"] or "Shift-Click: Favorites") .. "|r")
    tt:AddLine("|cffE5B842" .. (L["BTN_CTRL_SETTINGS"] or "Ctrl+Click: Settings") .. "|r")
end

local function InitLDB()
    if dataObj then return end
    local LS = rawget(_G, "LibStub")
    if type(LS) ~= "table" and type(LS) ~= "function" then return end
    local ok, ldb = pcall(LS, "LibDataBroker-1.1", true)
    if not ok or type(ldb) ~= "table" or type(ldb.NewDataObject) ~= "function" then return end

    local okNew, obj = pcall(ldb.NewDataObject, ldb, "VoyagerForever", {
        type          = "data source",
        label         = "Voyager",
        text          = "Voyager",
        icon          = "Interface\\Icons\\INV_Misc_Spyglass_02",
        OnClick       = OnLDBClick,
        OnTooltipShow = OnLDBTooltipShow,
    })
    if not okNew or not obj then return end
    dataObj = obj

    UpdateLDBText()
    if not ticker and C_Timer and C_Timer.NewTicker then
        ticker = C_Timer.NewTicker(2.0, UpdateLDBText)
    end
    if VF.On then
        VF:On("TIMETABLE_UPDATED", UpdateLDBText)
    end
end

VF:RegisterGameEvent("PLAYER_LOGIN", InitLDB)
VF:RegisterGameEvent("PLAYER_ENTERING_WORLD", UpdateLDBText)
VF:RegisterGameEvent("ZONE_CHANGED_NEW_AREA", UpdateLDBText)
