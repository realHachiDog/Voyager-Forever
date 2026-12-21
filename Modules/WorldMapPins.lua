-- Voyager: Forever - Modules/WorldMapPins.lua
-- Native Blizzard World Map dock pins (zone & continent maps) with live 1-second ticking hover tooltips
-- and Left-Click jump to the destination zone. Automatically yields to OpenMap when installed.

local _, VF = ...
VF.WorldMapPins = {}
local Pins = VF.WorldMapPins

local pinPool = {}
local activePins = {}
local mapHooked = false
local canvasHooked = false
local scaleHooked = false
local hoveredPin = nil
local hoverTicker = nil

local function GetCanvasScale()
    local sc = WorldMapFrame and WorldMapFrame.ScrollContainer
    if sc and sc.GetCanvasScale then
        local ok, s = pcall(sc.GetCanvasScale, sc)
        if ok and type(s) == "number" and s > 0 then
            return math.max(0.5, math.min(4.0, s))
        end
    end
    return 1
end

local function UpdatePinTooltip(pin)
    if not pin or not pin._dock or not GameTooltip:IsOwned(pin) then
        hoveredPin = nil
        return
    end
    local d = pin._dock
    local L = VF.L
    GameTooltip:ClearLines()
    GameTooltip:AddLine("|cffE5B842" .. (d.from or "") .. " " .. VF.ARROW_ICON_GOLD .. " " .. (d.to or "") .. "|r")

    local arrSec, depSec, isTimed, _, _, ageSec = VF.Transit:GetNextArrival(d.serviceId, d.side)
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

    if d.destMapId then
        GameTooltip:AddLine("|cffA0AEC0" .. L["PIN_CLICK_HINT"] .. "|r")
    end
    GameTooltip:Show()
end

local function GetOrCreatePin(parent, index)
    if pinPool[index] then return pinPool[index] end
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(30, 30)
    -- Blizzard's MapCanvas detail/fog tiles & POIs sit at FrameLevel 2000+; place pins cleanly above tiles (2350)
    b:SetFrameLevel(2350)

    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(24, 24)
    bg:SetPoint("CENTER")
    bg:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
    bg:SetVertexColor(0.04, 0.06, 0.10, 0.55)

    local tex = b:CreateTexture(nil, "OVERLAY")
    tex:SetAllPoints(b)
    b.icon = tex

    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetSize(28, 28)
    hl:SetPoint("CENTER")
    hl:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
    hl:SetVertexColor(0.95, 0.80, 0.30, 0.25)
    hl:SetBlendMode("ADD")

    b:SetScript("OnEnter", function(self)
        if not self._dock then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        hoveredPin = self
        UpdatePinTooltip(self)
        if not hoverTicker and C_Timer and C_Timer.NewTicker then
            hoverTicker = C_Timer.NewTicker(1.0, function()
                if hoveredPin and hoveredPin:IsShown() then
                    UpdatePinTooltip(hoveredPin)
                else
                    hoveredPin = nil
                    if hoverTicker then
                        hoverTicker:Cancel()
                        hoverTicker = nil
                    end
                end
            end)
        end
    end)
    b:SetScript("OnLeave", function(self)
        if hoveredPin == self then hoveredPin = nil end
        if hoverTicker then
            hoverTicker:Cancel()
            hoverTicker = nil
        end
        GameTooltip:Hide()
    end)
    b:SetScript("OnClick", function(self)
        if IsShiftKeyDown and IsShiftKeyDown() and self._dock and VF.NavBridge and VF.NavBridge:IsAvailable() then
            VF.NavBridge:NavigateToService(self._dock.serviceId, self._dock.side, self._dock.to)
            return
        end
        if self._dock and self._dock.destMapId and WorldMapFrame and WorldMapFrame.SetMapID then
            WorldMapFrame:SetMapID(self._dock.destMapId)
        end
    end)

    pinPool[index] = b
    return b
end

-- Resolves normalized (0..1, 0..1) position on the currently viewed map (supports both Zone AND Continent maps!)
local function GetDockMapPosition(mapID, dockInfo)
    if not dockInfo then return nil, nil end
    if dockInfo[5] == mapID and dockInfo[6] and dockInfo[7] then
        return dockInfo[6] / 100, dockInfo[7] / 100
    end
    -- Continent-level projection via C_Map.GetMapPosFromWorldPos
    if C_Map and C_Map.GetMapPosFromWorldPos and dockInfo[2] ~= nil and dockInfo[3] and dockInfo[4] then
        local wVec = (CreateVector2D and CreateVector2D(dockInfo[3], dockInfo[4])) or { x = dockInfo[3], y = dockInfo[4] }
        local ok, _, mPos = pcall(C_Map.GetMapPosFromWorldPos, dockInfo[2], wVec, mapID)
        if ok and mPos then
            local mx, my = (mPos.GetXY and mPos:GetXY()) or mPos.x, mPos.y
            if type(mx) == "number" and type(my) == "number" and mx > 0.01 and mx < 0.99 and my > 0.01 and my < 0.99 then
                return mx, my
            end
        end
    end
    return nil, nil
end

function Pins:Refresh()
    for _, p in ipairs(activePins) do p:Hide() end
    wipe(activePins)

    -- Automatically yield to OpenMap when installed so icons never duplicate
    if _G.OpenMapAPI then return end
    if VF.db and VF.db.settings and VF.db.settings.showWorldMapPins == false then return end
    if not (WorldMapFrame and WorldMapFrame:IsShown() and WorldMapFrame.GetCanvas) then return end

    local mapID = WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
    if not mapID then return end
    local canvas = WorldMapFrame:GetCanvas()
    if not canvas then return end
    if not canvasHooked then
        canvasHooked = true
        canvas:HookScript("OnSizeChanged", function()
            if WorldMapFrame and WorldMapFrame:IsShown() then Pins:Refresh() end
        end)
    end
    if not scaleHooked and WorldMapFrame.ScrollContainer and WorldMapFrame.ScrollContainer.OnCanvasScaleChanged then
        scaleHooked = true
        hooksecurefunc(WorldMapFrame.ScrollContainer, "OnCanvasScaleChanged", function()
            if WorldMapFrame and WorldMapFrame:IsShown() then Pins:Refresh() end
        end)
    end
    local cw, ch = canvas:GetWidth(), canvas:GetHeight()
    if not cw or not ch or cw <= 0 or ch <= 0 then return end

    local invScale = 1 / GetCanvasScale()
    local pinLevel = math.max(2350, (canvas:GetFrameLevel() or 10) + 50)

    local idx = 0
    for _, tr in ipairs((VF.Data and VF.Data.Transports) or {}) do
        if tr.kind ~= "tram" then
            local sides = {}
            if tr.a then
                local ax, ay = GetDockMapPosition(mapID, tr.a)
                if ax and ay then
                    sides[#sides + 1] = { side = "a", x = ax, y = ay, from = tr.a[1], to = tr.b and tr.b[1], destMapId = tr.b and tr.b[5] }
                end
            end
            if not tr.oneWay and tr.b then
                local bx, by = GetDockMapPosition(mapID, tr.b)
                if bx and by then
                    sides[#sides + 1] = { side = "b", x = bx, y = by, from = tr.b[1], to = tr.a and tr.a[1], destMapId = tr.a and tr.a[5] }
                end
            end
            for _, sd in ipairs(sides) do
                idx = idx + 1
                local pin = GetOrCreatePin(canvas, idx)
                pin._dock = { serviceId = tr.id, side = sd.side, from = sd.from, to = sd.to, destMapId = sd.destMapId }
                local atlasName = (tr.kind == "zeppelin" or tr.kind == "airship") and "vehicle-air-horde" or "Ships_CargoShip-Map"
                local fallbackTex = (tr.kind == "zeppelin" or tr.kind == "airship")
                    and "Interface\\Vehicles\\SeatIndicator\\Vehicle-HordeZeppelin"
                    or  "Interface\\Icons\\INV_Misc_Spyglass_02"
                if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlasName) then
                    pin.icon:SetAtlas(atlasName, false)
                else
                    pin.icon:SetTexture(fallbackTex)
                    pin.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                end
                pin:SetScale(invScale)
                pin:SetFrameLevel(pinLevel)
                pin:ClearAllPoints()
                pin:SetPoint("CENTER", canvas, "TOPLEFT", sd.x * cw, -sd.y * ch)
                pin:Show()
                activePins[#activePins + 1] = pin
            end
        end
    end
end

-- ============================================================================
-- Circular World Map Top-Left Timetable Button (Docked below Pin button)
-- Left: Local | Right: All | Ctrl+Click: Settings
-- ============================================================================
local worldMapBtn = nil

local function PlaceWorldMapButton()
    if not worldMapBtn or not WorldMapFrame then return end
    if VF.db and VF.db.settings and VF.db.settings.showWorldMapButton == false then
        worldMapBtn:Hide()
        return
    end
    worldMapBtn:Show()
    local viewport = WorldMapFrame.ScrollContainer or WorldMapFrame
    worldMapBtn:SetFrameStrata(WorldMapFrame:GetFrameStrata() or "HIGH")
    worldMapBtn:SetFrameLevel((viewport:GetFrameLevel() or 10) + 35)
    local gatherLiteBtn = _G.GatherLiteWorldmapButton
    worldMapBtn:ClearAllPoints()
    if gatherLiteBtn and gatherLiteBtn:IsShown() then
        worldMapBtn:SetPoint("TOPLEFT", gatherLiteBtn, "BOTTOMLEFT", 0, -2)
    else
        -- Directly underneath Blizzard's top-left Pin button inside the map viewport
        worldMapBtn:SetPoint("TOPLEFT", viewport, "TOPLEFT", 4, -38)
    end
end
Pins.RefreshButton = PlaceWorldMapButton

local function EnsureWorldMapButton()
    if worldMapBtn or not WorldMapFrame then return end
    local viewport = WorldMapFrame.ScrollContainer or WorldMapFrame
    local b = CreateFrame("Button", "VoyagerForeverWorldMapButton", viewport)
    b:SetSize(30, 30)
    b:SetFrameStrata("HIGH")
    b:SetFrameLevel((viewport:GetFrameLevel() or 10) + 25)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(20, 20)
    bg:SetPoint("CENTER", 0, 0)
    bg:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
    bg:SetVertexColor(0.06, 0.08, 0.14, 0.95)

    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetSize(17, 17)
    icon:SetPoint("CENTER", 0, 0)
    if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("Ships_CargoShip-Map") then
        icon:SetAtlas("Ships_CargoShip-Map", false)
    else
        icon:SetTexture("Interface\\Icons\\INV_Misc_Spyglass_02")
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end

    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetSize(52, 52)
    border:SetPoint("TOPLEFT", -1, 1)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    hl:SetBlendMode("ADD")

    b:SetScript("OnClick", function(_, btn)
        if IsControlKeyDown and IsControlKeyDown() then
            if VF.Settings and VF.Settings.Toggle then VF.Settings:Toggle() end
            return
        end
        if not VF.TimetableCard then return end
        if IsShiftKeyDown and IsShiftKeyDown() then
            VF.TimetableCard:Toggle("fav")
            return
        end
        if btn == "RightButton" then
            VF.TimetableCard:Toggle("all")
        else
            VF.TimetableCard:Toggle("local")
        end
    end)

    b:SetScript("OnEnter", function(self)
        local L = VF.L
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("|cffE5B842Voyager:|r |cff66CCFF" .. L["TIMETABLE_TITLE"] .. "|r")
        GameTooltip:AddLine("|cff38D975" .. L["BTN_CLICK_LOCAL"] .. "|r")
        GameTooltip:AddLine("|cff66CCFF" .. L["BTN_CLICK_ALL"] .. "|r")
        GameTooltip:AddLine("|cffF6AD55" .. (L["BTN_SHIFT_FAV"] or "Shift-Click: Favorites") .. "|r")
        GameTooltip:AddLine("|cffE5B842" .. L["BTN_CTRL_SETTINGS"] .. "|r")
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)

    worldMapBtn = b
    PlaceWorldMapButton()
end

VF:RegisterGameEvent("PLAYER_LOGIN", function()
    if mapHooked or not WorldMapFrame then return end
    mapHooked = true
    EnsureWorldMapButton()
    WorldMapFrame:HookScript("OnShow", function()
        EnsureWorldMapButton()
        PlaceWorldMapButton()
        Pins:Refresh()
    end)
    if WorldMapFrame.OnMapChanged then
        hooksecurefunc(WorldMapFrame, "OnMapChanged", function() Pins:Refresh() end)
    end
end)
