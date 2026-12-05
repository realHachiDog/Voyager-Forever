-- Voyager: Forever - UI/TimetableCard.lua
-- Draggable City Timetable Card (/vf) & Categorized Global World Timetable (/vf all)
-- Live 1s countdowns, walking/mounted ETA, catchability & "On board!" badges, and sighting freshness.

local _, VF = ...
VF.TimetableCard = {}
local Card = VF.TimetableCard

local LOCAL_WIDTH = 380
local ALL_WIDTH   = 440
local ROW_HEIGHT  = 60
local ALL_ROW_H   = 22
local CAT_HDR_H   = 22

local cardFrame = nil
local localRows = {}
local allEntries = {}
local ticker = nil
local currentMode = "local" -- "local" | "all"

local STATUS_COLORS = {
    cyan   = { 0.40, 0.82, 1.00 },
    green  = { 0.22, 0.85, 0.46 },
    yellow = { 0.95, 0.78, 0.25 },
    red    = { 0.95, 0.36, 0.36 },
    gray   = { 0.62, 0.66, 0.74 },
}

local CATEGORIES = {
    { key = "ALLIANCE_BOAT",  labelKey = "CAT_ALLIANCE_BOATS",  color = "|cff4DA6FF", match = function(tr) return tr.kind == "boat" and tr.faction == 1 end },
    { key = "HORDE_ZEPPELIN", labelKey = "CAT_HORDE_ZEPPELINS", color = "|cffF56565", match = function(tr) return tr.kind == "zeppelin" and tr.faction == 2 end },
    { key = "NEUTRAL_BOAT",   labelKey = "CAT_NEUTRAL_BOATS",   color = "|cffE5B842", match = function(tr) return tr.kind == "boat" and (tr.faction or 3) == 3 end },
    { key = "AIRSHIP",        labelKey = "CAT_AIRSHIPS",        color = "|cffB794F4", match = function(tr) return tr.kind == "airship" end },
    { key = "TRAM",           labelKey = "CAT_TRAM",            color = "|cff38D975", match = function(tr) return tr.kind == "tram" end },
}

local function FormatAgeBadge(ageSec, isStale)
    local L = VF.L
    if not ageSec then return "" end
    local mins = math.floor(ageSec / 60)
    if mins < 1 then
        return "|cff38D975" .. L["AGE_JUST_NOW"] .. "|r"
    elseif isStale then
        return "|cffF6AD55" .. string.format(L["AGE_STALE_FMT"], mins) .. "|r"
    else
        return "|cff68D391" .. string.format(L["AGE_FRESH_FMT"], mins) .. "|r"
    end
end

local function UpdateModeButtons()
    if not cardFrame then return end
    local L = VF.L
    if currentMode == "all" then
        cardFrame.titleFS:SetText("|cffE5B842Voyager:|r |cff66CCFF" .. L["TIMETABLE_ALL_TITLE"] .. "|r")
        cardFrame.btnLocal:SetBackdropBorderColor(0.28, 0.33, 0.42, 0.7)
        cardFrame.btnLocal.txt:SetTextColor(0.65, 0.70, 0.78)
        cardFrame.btnAll:SetBackdropBorderColor(0.85, 0.68, 0.25, 0.95)
        cardFrame.btnAll.txt:SetTextColor(1, 0.88, 0.45)
    else
        cardFrame.titleFS:SetText("|cffE5B842Voyager:|r |cff66CCFF" .. L["TIMETABLE_TITLE"] .. "|r")
        cardFrame.btnLocal:SetBackdropBorderColor(0.85, 0.68, 0.25, 0.95)
        cardFrame.btnLocal.txt:SetTextColor(1, 0.88, 0.45)
        cardFrame.btnAll:SetBackdropBorderColor(0.28, 0.33, 0.42, 0.7)
        cardFrame.btnAll.txt:SetTextColor(0.65, 0.70, 0.78)
    end
end

local function CreateModeTab(parent, label, onClick)
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    b:SetSize(52, 18)
    b:SetBackdrop({
        bgFile   = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = 1,
    })
    b:SetBackdropColor(0.08, 0.10, 0.16, 0.92)
    b:SetBackdropBorderColor(0.28, 0.33, 0.42, 0.7)
    b.txt = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.txt:SetPoint("CENTER")
    b.txt:SetText(label)
    b:SetScript("OnClick", onClick)
    return b
end

local function CreateCardFrame()
    if cardFrame then return cardFrame end
    local f = CreateFrame("Frame", "VoyagerForeverTimetableCard", UIParent, "BackdropTemplate")
    f:SetSize(LOCAL_WIDTH, 140)
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetBackdrop({
        bgFile   = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = 1,
    })
    f:SetBackdropColor(0.06, 0.08, 0.12, 0.94)
    f:SetBackdropBorderColor(0.85, 0.68, 0.25, 0.75)

    if VF.db and VF.db.cardPos then
        local p = VF.db.cardPos
        f:SetPoint(p.point or "CENTER", UIParent, p.relPoint or "CENTER", p.x or 0, p.y or 100)
    else
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
    end

    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local pt, _, relPt, x, y = self:GetPoint()
        if VF.db then VF.db.cardPos = { point = pt, relPoint = relPt, x = x, y = y } end
    end)
    f:SetScript("OnMouseUp", function(self, btn)
        if btn == "RightButton" then Card:Hide() end
    end)

    -- Header
    local header = f:CreateTexture(nil, "ARTWORK")
    header:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    header:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
    header:SetHeight(30)
    header:SetColorTexture(0.10, 0.13, 0.20, 0.95)

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("LEFT", header, "LEFT", 10, 0)
    f.titleFS = title

    local closeBtn = CreateFrame("Button", nil, f)
    closeBtn:SetSize(22, 22)
    closeBtn:SetPoint("RIGHT", header, "RIGHT", -5, 0)
    local closeTxt = closeBtn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    closeTxt:SetPoint("CENTER")
    closeTxt:SetText("|cffA0AEC0x|r")
    closeBtn:SetScript("OnClick", function() Card:Hide() end)

    f.btnAll = CreateModeTab(f, VF.L["TAB_ALL"], function() Card:ShowMode("all") end)
    f.btnAll:SetPoint("RIGHT", closeBtn, "LEFT", -6, 0)

    f.btnLocal = CreateModeTab(f, VF.L["TAB_LOCAL"], function() Card:ShowMode("local") end)
    f.btnLocal:SetPoint("RIGHT", f.btnAll, "LEFT", -4, 0)

    f.emptyText = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.emptyText:SetPoint("CENTER", f, "CENTER", 0, -4)
    f.emptyText:SetWidth(LOCAL_WIDTH - 32)
    f.emptyText:SetTextColor(0.65, 0.70, 0.78)
    f.emptyText:SetText(VF.L["TIMETABLE_EMPTY"])

    -- ScrollFrame for "All" mode
    local sf = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -36)
    sf:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -28, 22)
    local content = CreateFrame("Frame", nil, sf)
    content:SetSize(ALL_WIDTH - 36, 400)
    sf:SetScrollChild(content)
    sf:Hide()
    f.allScroll = sf
    f.allContent = content

    f.hintText = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.hintText:SetPoint("BOTTOM", f, "BOTTOM", 0, 6)
    f.hintText:SetText(VF.L["TIMETABLE_HINT"])

    f:Hide()
    cardFrame = f
    UpdateModeButtons()
    return f
end

local function GetOrCreateLocalRow(index)
    if localRows[index] then return localRows[index] end
    local row = CreateFrame("Frame", nil, cardFrame, "BackdropTemplate")
    row:SetSize(LOCAL_WIDTH - 16, ROW_HEIGHT - 4)
    row:SetBackdrop({
        bgFile   = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = 1,
    })
    row:SetBackdropColor(0.09, 0.12, 0.18, 0.85)
    row:SetBackdropBorderColor(0.20, 0.25, 0.35, 0.65)

    row.routeTitle = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.routeTitle:SetPoint("TOPLEFT", row, "TOPLEFT", 8, -6)
    row.routeTitle:SetPoint("RIGHT", row, "RIGHT", -135, 0)
    row.routeTitle:SetJustifyH("LEFT")
    row.routeTitle:SetWordWrap(false)

    row.timeText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.timeText:SetPoint("TOPRIGHT", row, "TOPRIGHT", -8, -6)
    row.timeText:SetJustifyH("RIGHT")

    row.etaText = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.etaText:SetPoint("TOPLEFT", row.routeTitle, "BOTTOMLEFT", 0, -4)
    row.etaText:SetPoint("RIGHT", row, "RIGHT", -145, 0)
    row.etaText:SetJustifyH("LEFT")
    row.etaText:SetWordWrap(false)

    row.statusText = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.statusText:SetPoint("TOPRIGHT", row.timeText, "BOTTOMRIGHT", 0, -4)
    row.statusText:SetJustifyH("RIGHT")

    row.ageText = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.ageText:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 8, 5)
    row.ageText:SetJustifyH("LEFT")

    localRows[index] = row
    return row
end

local function GetOrCreateAllEntry(index)
    if allEntries[index] then return allEntries[index] end
    local row = CreateFrame("Frame", nil, cardFrame.allContent, "BackdropTemplate")
    row:SetSize(ALL_WIDTH - 40, ALL_ROW_H)
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()

    row.leftFS = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.leftFS:SetPoint("LEFT", row, "LEFT", 6, 0)
    row.leftFS:SetPoint("RIGHT", row, "RIGHT", -155, 0)
    row.leftFS:SetJustifyH("LEFT")
    row.leftFS:SetWordWrap(false)

    row.rightFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.rightFS:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    row.rightFS:SetJustifyH("RIGHT")

    allEntries[index] = row
    return row
end

local function RefreshAllMode()
    local L = VF.L
    for i = 1, #localRows do localRows[i]:Hide() end
    cardFrame.emptyText:Hide()
    cardFrame.allScroll:Show()
    cardFrame:SetSize(ALL_WIDTH, 470)

    local transports = (VF.Data and VF.Data.Transports) or {}
    local idx = 0
    local y = 0

    for _, cat in ipairs(CATEGORIES) do
        local matched = {}
        for _, tr in ipairs(transports) do
            if cat.match(tr) then matched[#matched + 1] = tr end
        end
        if #matched > 0 then
            -- Category header row
            idx = idx + 1
            local hdr = GetOrCreateAllEntry(idx)
            hdr:ClearAllPoints()
            hdr:SetPoint("TOPLEFT", cardFrame.allContent, "TOPLEFT", 0, y)
            hdr:SetHeight(CAT_HDR_H)
            hdr.bg:SetColorTexture(0.11, 0.14, 0.22, 0.90)
            hdr.leftFS:SetText(cat.color .. L[cat.labelKey] .. "|r")
            hdr.rightFS:SetText("")
            hdr:Show()
            y = y - CAT_HDR_H - 2

            for _, tr in ipairs(matched) do
                local dirs = { { side = "a", from = tr.a and tr.a[1] or "", to = tr.b and tr.b[1] or "" } }
                if not tr.oneWay and tr.b then
                    dirs[2] = { side = "b", from = tr.b[1] or "", to = tr.a and tr.a[1] or "" }
                end
                for _, d in ipairs(dirs) do
                    idx = idx + 1
                    local row = GetOrCreateAllEntry(idx)
                    row:ClearAllPoints()
                    row:SetPoint("TOPLEFT", cardFrame.allContent, "TOPLEFT", 0, y)
                    row:SetHeight(ALL_ROW_H)
                    row.bg:SetColorTexture(0.08, 0.10, 0.16, (idx % 2 == 0) and 0.72 or 0.45)

                    local isOnBoard = VF.Transit and (VF.Transit.activeRideServiceId == tr.id)
                    local arrSec, depSec, isTimed, _, bestRouteId, ageSec = VF.Transit:GetNextArrival(tr.id, d.side)

                    local trackTag = ""
                    if tr.kind == "tram" and isTimed and bestRouteId then
                        local tLabel = (bestRouteId == "tram-176080") and L["TRACK_1_PAREN"] or L["TRACK_2_PAREN"]
                        trackTag = " |cffE5B842" .. strtrim(tLabel) .. "|r"
                    end
                    row.leftFS:SetText(string.format("|cffE2E8F0%s|r |cff718096->|r |cffFFFFFF%s|r%s", d.from, d.to, trackTag))

                    if isOnBoard then
                        row.rightFS:SetText("|cff66CCFF" .. L["STATUS_ONBOARD"] .. "|r")
                    elseif isTimed and arrSec ~= nil then
                        local ageTag = (ageSec and ageSec >= 2700) and (" |cffF6AD55(" .. math.floor(ageSec / 60) .. "m)|r") or ""
                        if arrSec == 0 then
                            row.rightFS:SetText("|cff38D975" .. string.format(L["DEPARTS_IN_FMT"], VF:FormatTime(depSec or 0)) .. "|r" .. ageTag)
                        else
                            row.rightFS:SetText("|cff66CCFF" .. string.format(L["ARRIVES_IN_FMT"], VF:FormatTime(arrSec)) .. "|r" .. ageTag)
                        end
                    else
                        row.rightFS:SetText("|cff718096" .. L["NO_DATA"] .. "|r")
                    end
                    row:Show()
                    y = y - ALL_ROW_H - 1
                end
            end
            y = y - 6
        end
    end

    for i = idx + 1, #allEntries do allEntries[i]:Hide() end
    cardFrame.allContent:SetHeight(math.max(100, -y + 8))
end

function Card:Refresh()
    if not cardFrame or not cardFrame:IsShown() then return end
    UpdateModeButtons()

    if currentMode == "all" then
        RefreshAllMode()
        return
    end

    cardFrame.allScroll:Hide()
    cardFrame:SetWidth(LOCAL_WIDTH)

    local list = (VF.Transit and VF.Transit:GetLocalCityTransports()) or {}
    local L = VF.L

    for i = 1, #localRows do localRows[i]:Hide() end

    if #list == 0 then
        cardFrame.emptyText:Show()
        cardFrame:SetHeight(115)
        return
    end
    cardFrame.emptyText:Hide()

    local yOffset = -36
    for i, item in ipairs(list) do
        local row = GetOrCreateLocalRow(i)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", cardFrame, "TOPLEFT", 8, yOffset)
        yOffset = yOffset - ROW_HEIGHT

        local kindLabel = (item.kind == "zeppelin" and L["KIND_ZEPPELIN"])
            or (item.kind == "airship" and L["KIND_AIRSHIP"])
            or (item.kind == "tram" and L["KIND_TRAM"]) or L["KIND_BOAT"]
        local trackTag = ""
        if item.kind == "tram" and item.isTimed and item.bestRouteId then
            local tLabel = (item.bestRouteId == "tram-176080") and L["TRACK_1_PAREN"] or L["TRACK_2_PAREN"]
            trackTag = " |cffE5B842" .. strtrim(tLabel) .. "|r"
        end
        row.routeTitle:SetText(string.format("|cffE5B842%s|r -> |cffFFFFFF%s|r%s", kindLabel, item.to or "", trackTag))

        if item.isTimed then
            if item.isBoarding then
                row.timeText:SetText("|cff38D975" .. string.format(L["DEPARTS_IN_FMT"], VF:FormatTime(item.depSec or 0)) .. "|r")
            else
                row.timeText:SetText("|cff66CCFF" .. string.format(L["ARRIVES_IN_FMT"], VF:FormatTime(item.arrSec or 0)) .. "|r")
            end
        else
            row.timeText:SetText("|cff8892A0" .. L["NO_DATA"] .. "|r")
        end

        local etaFmt = item.isMounted and L["MOUNT_ETA_FMT"] or L["WALK_ETA_FMT"]
        row.etaText:SetText(string.format(etaFmt, VF:FormatTime(item.walkSec or 0), item.distanceYards or 0))

        local sc = STATUS_COLORS[item.statusColor] or STATUS_COLORS.gray
        row.statusText:SetTextColor(sc[1], sc[2], sc[3])
        row.statusText:SetText(item.statusText or "")

        row.ageText:SetText(FormatAgeBadge(item.ageSec, item.isStale))
        row:Show()
    end

    cardFrame:SetHeight(36 + (#list * ROW_HEIGHT) + 22)
end

function Card:ShowMode(mode)
    currentMode = (mode == "all") and "all" or "local"
    local f = CreateCardFrame()
    f:Show()
    self:Refresh()
    if not ticker and C_Timer and C_Timer.NewTicker then
        ticker = C_Timer.NewTicker(1.0, function()
            if cardFrame and cardFrame:IsShown() then Card:Refresh() end
        end)
    end
end

function Card:Show()
    self:ShowMode(currentMode)
end

function Card:Hide()
    if cardFrame then cardFrame:Hide() end
end

function Card:Toggle(mode)
    if cardFrame and cardFrame:IsShown() and (not mode or mode == currentMode) then
        self:Hide()
    else
        self:ShowMode(mode or currentMode)
    end
end

function Card:ResetPosition()
    if cardFrame then
        cardFrame:ClearAllPoints()
        cardFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
    end
end

-- ============================================================================
-- Draggable Circular Minimap Shortcut Button (Left: Local | Right: All)
-- ============================================================================
local minimapBtn = nil

local function UpdateMinimapBtnPos()
    if not minimapBtn or not Minimap then return end
    local angle = (VF.db and VF.db.minimapAngle) or 210
    local rad = math.rad(angle)
    local r = ((Minimap:GetWidth() or 140) * 0.5) + 8
    minimapBtn:ClearAllPoints()
    minimapBtn:SetPoint("CENTER", Minimap, "CENTER", math.cos(rad) * r, math.sin(rad) * r)
end

local function CreateMinimapButton()
    if minimapBtn or not Minimap then return end
    local b = CreateFrame("Button", "VoyagerForeverMinimapButton", Minimap)
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")

    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(20, 20)
    bg:SetPoint("CENTER", 0, 0)
    bg:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
    bg:SetVertexColor(0.06, 0.08, 0.14, 0.95)

    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetSize(18, 18)
    icon:SetPoint("CENTER", 0, 0)
    if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("Ships_CargoShip-Map") then
        icon:SetAtlas("Ships_CargoShip-Map", false)
    else
        icon:SetTexture("Interface\\Icons\\INV_Misc_Spyglass_02")
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end

    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT", 0, 0)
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
        if btn == "RightButton" then
            Card:Toggle("all")
        else
            Card:Toggle("local")
        end
    end)

    b:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local cx, cy = GetCursorPosition()
            local sc = Minimap:GetEffectiveScale()
            local deg = math.deg(math.atan2((cy / sc) - my, (cx / sc) - mx))
            if VF.db then VF.db.minimapAngle = deg end
            UpdateMinimapBtnPos()
        end)
    end)
    b:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
    end)

    b:SetScript("OnEnter", function(self)
        local L = VF.L
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("|cffE5B842Voyager:|r |cff66CCFFForever|r")
        GameTooltip:AddLine("|cff38D975" .. L["BTN_CLICK_LOCAL"] .. "|r")
        GameTooltip:AddLine("|cff66CCFF" .. L["BTN_CLICK_ALL"] .. "|r")
        GameTooltip:AddLine("|cffE5B842" .. L["BTN_CTRL_SETTINGS"] .. "|r")
        GameTooltip:AddLine("|cffA0AEC0" .. L["BTN_DRAG_HINT"] .. "|r")
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)

    minimapBtn = b
    UpdateMinimapBtnPos()
    if VF.db and VF.db.settings and VF.db.settings.showMinimapButton == false then
        minimapBtn:Hide()
    end
end

-- ============================================================================
-- Compact Settings Panel (Ctrl+Click on Map/Minimap button or /vf settings)
-- + Native Blizzard Settings -> AddOns ("Kiegészítők") Canvas Panel
-- ============================================================================
VF.Settings = {}
local VFSettings = VF.Settings
local settingsFrame = nil
local settingsChecks = {}
local blizzSettingsChecks = {}

local SETTING_DEFS = {
    { key = "showTimerBar",          labelKey = "SET_TIMER_BAR",      onChange = function(v) if not v and VF.TimerBar then VF.TimerBar:Hide() end end },
    { key = "showFlightTimer",       labelKey = "SET_FLIGHT_TIMER",   onChange = function(v) if not v and VF.TimerBar and UnitOnTaxi and UnitOnTaxi("player") then VF.TimerBar:Hide() end end },
    { key = "showTramMinimapTracks", labelKey = "SET_TRAM_MINIMAP" },
    { key = "showWorldMapPins",      labelKey = "SET_WORLD_MAP_PINS", onChange = function() if VF.WorldMapPins then VF.WorldMapPins:Refresh() end end },
    { key = "showWorldMapButton",    labelKey = "SET_WORLD_MAP_BTN",  onChange = function() if VF.WorldMapPins and VF.WorldMapPins.RefreshButton then VF.WorldMapPins.RefreshButton() end end },
    { key = "showMinimapButton",     labelKey = "SET_MINIMAP_BTN",    onChange = function(v) if minimapBtn then if v then minimapBtn:Show() else minimapBtn:Hide() end end end },
}

local function SyncAllSettingCheckboxes()
    local s = (VF.db and VF.db.settings) or {}
    for _, def in ipairs(SETTING_DEFS) do
        local val = (s[def.key] ~= false)
        if settingsChecks[def.key] then
            settingsChecks[def.key]:SetChecked(val)
        end
        if blizzSettingsChecks[def.key] then
            blizzSettingsChecks[def.key]:SetChecked(val)
        end
    end
end

local function ApplySettingToggle(def, checked)
    if VF.db and VF.db.settings then
        VF.db.settings[def.key] = checked
    end
    SyncAllSettingCheckboxes()
    if def.onChange then def.onChange(checked) end
end

local function ResetAllPositions()
    if VF.db then VF.db.cardPos = nil; VF.db.barPos = nil; VF.db.minimapAngle = 210 end
    Card:ResetPosition()
    if VF.TimerBar and VF.TimerBar.ResetPosition then VF.TimerBar:ResetPosition() end
    UpdateMinimapBtnPos()
    VF:Print(VF.L["CMD_RESET_DONE"])
end

local function CreateSettingsFrame()
    if settingsFrame then return settingsFrame end
    local L = VF.L
    local f = CreateFrame("Frame", "VoyagerForeverSettingsFrame", UIParent, "BackdropTemplate")
    f:SetSize(320, 268)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetBackdrop({
        bgFile   = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = 1,
    })
    f:SetBackdropColor(0.06, 0.08, 0.12, 0.96)
    f:SetBackdropBorderColor(0.85, 0.68, 0.25, 0.85)
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)

    local hdr = f:CreateTexture(nil, "ARTWORK")
    hdr:SetPoint("TOPLEFT", 1, -1)
    hdr:SetPoint("TOPRIGHT", -1, -1)
    hdr:SetHeight(28)
    hdr:SetColorTexture(0.10, 0.13, 0.20, 0.96)

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("LEFT", hdr, "LEFT", 10, 0)
    title:SetText("|cffE5B842" .. L["SETTINGS_TITLE"] .. "|r")

    local closeBtn = CreateFrame("Button", nil, f)
    closeBtn:SetSize(22, 22)
    closeBtn:SetPoint("RIGHT", hdr, "RIGHT", -5, 0)
    local closeTxt = closeBtn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    closeTxt:SetPoint("CENTER")
    closeTxt:SetText("|cffA0AEC0x|r")
    closeBtn:SetScript("OnClick", function() f:Hide() end)

    local y = -38
    for _, def in ipairs(SETTING_DEFS) do
        local cb = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
        cb:SetSize(24, 24)
        cb:SetPoint("TOPLEFT", f, "TOPLEFT", 12, y)
        local lbl = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        lbl:SetPoint("LEFT", cb, "RIGHT", 4, 0)
        lbl:SetText(L[def.labelKey])
        cb:SetScript("OnClick", function(self)
            ApplySettingToggle(def, self:GetChecked() and true or false)
        end)
        settingsChecks[def.key] = cb
        y = y - 30
    end

    local resetBtn = CreateFrame("Button", nil, f, "BackdropTemplate")
    resetBtn:SetSize(220, 24)
    resetBtn:SetPoint("BOTTOM", f, "BOTTOM", 0, 12)
    resetBtn:SetBackdrop({
        bgFile   = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = 1,
    })
    resetBtn:SetBackdropColor(0.12, 0.16, 0.24, 0.95)
    resetBtn:SetBackdropBorderColor(0.35, 0.45, 0.60, 0.85)
    local rTxt = resetBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    rTxt:SetPoint("CENTER")
    rTxt:SetText(L["SET_RESET_POS"])
    resetBtn:SetScript("OnClick", ResetAllPositions)

    f:Hide()
    settingsFrame = f
    return f
end

local function RegisterBlizzardSettingsPanel()
    if VFSettings._blizzRegistered then return end
    VFSettings._blizzRegistered = true

    local L = VF.L
    local panel = CreateFrame("Frame", "VoyagerForeverBlizzOptionsPanel")
    panel.name = L["ADDON_TITLE"]

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("|cffE5B842" .. L["ADDON_TITLE"] .. "|r  |cff94A3B8v" .. (VF.VERSION or "1.0.0") .. "|r")

    local sub = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
    sub:SetText("|cffA0AEC0" .. L["SETTINGS_TITLE"] .. "|r")

    local div = panel:CreateTexture(nil, "ARTWORK")
    div:SetHeight(1)
    div:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, -56)
    div:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -16, -56)
    div:SetColorTexture(0.85, 0.68, 0.25, 0.35)

    local y = -72
    for _, def in ipairs(SETTING_DEFS) do
        local cb = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
        cb:SetSize(26, 26)
        cb:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, y)
        local lbl = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        lbl:SetPoint("LEFT", cb, "RIGHT", 6, 0)
        lbl:SetText(L[def.labelKey])
        cb:SetScript("OnClick", function(self)
            ApplySettingToggle(def, self:GetChecked() and true or false)
        end)
        blizzSettingsChecks[def.key] = cb
        y = y - 34
    end

    local resetBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    resetBtn:SetSize(220, 26)
    resetBtn:SetPoint("TOPLEFT", panel, "TOPLEFT", 18, y - 14)
    resetBtn:SetText(L["SET_RESET_POS"])
    resetBtn:SetScript("OnClick", ResetAllPositions)

    panel:SetScript("OnShow", function()
        SyncAllSettingCheckboxes()
    end)

    if _G.Settings and _G.Settings.RegisterCanvasLayoutCategory and _G.Settings.RegisterAddOnCategory then
        local category = _G.Settings.RegisterCanvasLayoutCategory(panel, L["ADDON_TITLE"])
        category.ID = "VoyagerForever"
        _G.Settings.RegisterAddOnCategory(category)
        VFSettings.blizzCategoryID = category:GetID()
    elseif _G.InterfaceOptions_AddCategory then
        _G.InterfaceOptions_AddCategory(panel)
    end
end

function VFSettings:Toggle()
    local f = CreateSettingsFrame()
    if f:IsShown() then
        f:Hide()
        return
    end
    SyncAllSettingCheckboxes()
    f:Show()
end

VF:RegisterGameEvent("PLAYER_LOGIN", function()
    CreateMinimapButton()
    RegisterBlizzardSettingsPanel()
end)
