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

local function ShowRowAgeTooltip(self)
    local d = self._tipData
    if not d or not GameTooltip then return end
    local L = VF.L
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("|cffE5B842" .. (d.title or "") .. "|r", 1, 1, 1)
    if d.isTimed and d.ageSec then
        local mins = math.floor(d.ageSec / 60)
        local ageLabel = (mins < 1 and L["AGE_JUST_NOW"])
            or (d.ageSec >= 2700 and string.format(L["AGE_STALE_FMT"], mins) or string.format(L["AGE_FRESH_FMT"], mins))
        local tierLabel = (d.tier == 1 and L["TIER_LOCAL"]) or (d.tier == 2 and L["TIER_TRUSTED"]) or L["TIER_PUBLIC"]
        local ageColor = (d.ageSec >= 2700) and "|cffF6AD55" or "|cff38D975"
        GameTooltip:AddLine(string.format("%s%s|r  |cff94A3B8(%s)|r", ageColor, ageLabel, tierLabel))
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("|cffE5B842" .. (L["AGE_TIP_TITLE"] or "Measurement Age & Accuracy") .. "|r")
        if d.ageSec >= 2700 then
            GameTooltip:AddLine(L["AGE_TIP_STALE"] or "", 0.96, 0.72, 0.40, true)
        else
            GameTooltip:AddLine(L["AGE_TIP_FRESH"] or "", 0.45, 0.90, 0.60, true)
        end
        GameTooltip:AddLine(L["AGE_TIP_TTL"] or "", 0.78, 0.84, 0.92, true)
    else
        GameTooltip:AddLine(L["AGE_TIP_UNTIMED"] or "", 0.72, 0.78, 0.86, true)
    end
    GameTooltip:Show()
end

local function HideRowAgeTooltip()
    if GameTooltip then GameTooltip:Hide() end
end

local function GetOrCreateLocalRow(index)
    if localRows[index] then return localRows[index] end
    local row = CreateFrame("Frame", nil, cardFrame, "BackdropTemplate")
    row:SetSize(LOCAL_WIDTH - 16, ROW_HEIGHT - 4)
    row:EnableMouse(true)
    row:SetScript("OnEnter", ShowRowAgeTooltip)
    row:SetScript("OnLeave", HideRowAgeTooltip)
    row:SetScript("OnMouseUp", function(_, btn)
        if btn == "RightButton" then cardFrame:Hide() end
    end)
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
    row:EnableMouse(true)
    row:SetScript("OnEnter", ShowRowAgeTooltip)
    row:SetScript("OnLeave", HideRowAgeTooltip)
    row:SetScript("OnMouseUp", function(_, btn)
        if btn == "RightButton" then cardFrame:Hide() end
    end)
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
            hdr._tipData = nil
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
                    local arrSec, depSec, isTimed, tier, bestRouteId, ageSec = VF.Transit:GetNextArrival(tr.id, d.side)
                    row._tipData = {
                        title   = string.format("%s -> %s", d.from, d.to),
                        isTimed = isTimed,
                        ageSec  = ageSec,
                        tier    = tier,
                    }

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
        row._tipData = {
            title   = string.format("%s -> %s", item.from or kindLabel, item.to or ""),
            isTimed = item.isTimed,
            ageSec  = item.ageSec,
            tier    = item.tier,
        }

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
-- Categorized Modular Settings Panel (Ctrl+Click / /vf settings)
-- + Native Blizzard Settings -> AddOns ("Kiegészítők") Canvas Panel
-- ============================================================================
VF.Settings = {}
local VFSettings = VF.Settings
local settingsFrame = nil
local settingsChecks = {}
local blizzSettingsChecks = {}

local SETTING_SECTIONS = {
    {
        col = 1,
        titleKey = "SET_SEC_TIMERS",
        items = {
            { key = "showTimerBar",         labelKey = "SET_TIMER_BAR",      tipKey = "SET_TIMER_BAR_TIP",      default = true,
              onChange = function(v) if not v and VF.TimerBar and not (UnitOnTaxi and UnitOnTaxi("player")) then VF.TimerBar:Hide() end end },
            { key = "showDockCountdown",    labelKey = "SET_DOCK_TIMER",     tipKey = "SET_DOCK_TIMER_TIP",     default = true,
              onChange = function(v) if not v and VF.TimerBar and VF.Transit and not VF.Transit.activeRideServiceId and not (UnitOnTaxi and UnitOnTaxi("player")) then VF.TimerBar:Hide() end end },
            { key = "showUntimedBar",       labelKey = "SET_UNTIMED_BAR",    tipKey = "SET_UNTIMED_BAR_TIP",    default = false },
            { key = "showTramPlatformPill", labelKey = "SET_TRAM_PILL",      tipKey = "SET_TRAM_PILL_TIP",      default = true },
            { key = "showFlightTimer",      labelKey = "SET_FLIGHT_TIMER",   tipKey = "SET_FLIGHT_TIMER_TIP",   default = true,
              onChange = function(v) if not v and VF.TimerBar and UnitOnTaxi and UnitOnTaxi("player") then VF.TimerBar:Hide() end end },
            { key = "showFlightTooltip",    labelKey = "SET_FLIGHT_TOOLTIP", tipKey = "SET_FLIGHT_TOOLTIP_TIP", default = true },
        },
    },
    {
        col = 1,
        titleKey = "SET_SEC_UI",
        items = {
            { key = "showWorldMapButton",   labelKey = "SET_WORLD_MAP_BTN",  tipKey = "SET_WORLD_MAP_BTN_TIP",  default = true,
              onChange = function() if VF.WorldMapPins and VF.WorldMapPins.RefreshButton then VF.WorldMapPins.RefreshButton() end end },
            { key = "showMinimapButton",    labelKey = "SET_MINIMAP_BTN",    tipKey = "SET_MINIMAP_BTN_TIP",    default = true,
              onChange = function(v) if minimapBtn then if v then minimapBtn:Show() else minimapBtn:Hide() end end end },
            { key = "showTimetableOnLogin", labelKey = "SET_SHOW_ON_LOGIN",  tipKey = "SET_SHOW_ON_LOGIN_TIP",  default = false },
        },
    },
    {
        col = 2,
        titleKey = "SET_SEC_MAPS",
        items = {
            { key = "showWorldMapPins",      labelKey = "SET_WORLD_MAP_PINS",   tipKey = "SET_WORLD_MAP_PINS_TIP",   default = true,
              onChange = function() if VF.WorldMapPins then VF.WorldMapPins:Refresh() end end },
            { key = "showOpenMapTooltips",   labelKey = "SET_OPENMAP_TOOLTIPS", tipKey = "SET_OPENMAP_TOOLTIPS_TIP", default = true },
            { key = "showMinimapPierBadges", labelKey = "SET_MINIMAP_PIERS",    tipKey = "SET_MINIMAP_PIERS_TIP",    default = true },
            { key = "showTramMinimapTracks", labelKey = "SET_TRAM_MINIMAP",     tipKey = "SET_TRAM_MINIMAP_TIP",     default = true },
        },
    },
    {
        col = 2,
        titleKey = "SET_SEC_SYNC",
        isDangerZone = true,
        warnKey = "SET_SYNC_WARN_INLINE",
        items = {
            { key = "enableP2PSync",         labelKey = "SET_P2P_SYNC",         tipKey = "SET_P2P_SYNC_TIP",         confirmDisableKey = "SET_SYNC_CONFIRM_P2P", default = true },
            { key = "enableExternalHarvest", labelKey = "SET_EXTERNAL_HARVEST", tipKey = "SET_EXTERNAL_HARVEST_TIP", confirmDisableKey = "SET_SYNC_CONFIRM_EXT", default = true },
        },
    },
}

local function GetSettingValue(def)
    local s = VF.db and VF.db.settings
    if s and s[def.key] ~= nil then
        return s[def.key] and true or false
    end
    return def.default ~= false
end

local function SyncAllSettingCheckboxes()
    for _, sec in ipairs(SETTING_SECTIONS) do
        for _, def in ipairs(sec.items) do
            local val = GetSettingValue(def)
            if settingsChecks[def.key] then
                settingsChecks[def.key]:SetChecked(val)
            end
            if blizzSettingsChecks[def.key] then
                blizzSettingsChecks[def.key]:SetChecked(val)
            end
        end
    end
end

local function ApplySettingToggle(def, checked, bypassConfirm)
    if (not checked) and (not bypassConfirm) and def.confirmDisableKey and StaticPopupDialogs and StaticPopup_Show then
        -- Revert checkbox until user explicitly confirms in the Danger Zone popup
        SyncAllSettingCheckboxes()
        local L = VF.L
        StaticPopupDialogs["VOYAGER_CONFIRM_DISABLE_SYNC"] = {
            text = "|cffF56565" .. (L[def.labelKey] or def.key) .. "|r\n\n" .. (L[def.confirmDisableKey] or ""),
            button1 = L["BTN_DISABLE_ANYWAY"] or "Disable Anyway",
            button2 = L["BTN_KEEP_ENABLED"] or "Keep Enabled",
            OnAccept = function(_, data)
                if data then ApplySettingToggle(data, false, true) end
            end,
            timeout = 0,
            whileDead = true,
            hideOnEscape = true,
            preferredIndex = 3,
        }
        StaticPopup_Show("VOYAGER_CONFIRM_DISABLE_SYNC", nil, nil, def)
        return
    end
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

local function AttachSettingTooltip(widget, def)
    if not def.tipKey then return end
    widget:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        local L = VF.L
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("|cffE5B842" .. (L[def.labelKey] or def.key) .. "|r", 1, 1, 1)
        GameTooltip:AddLine(L[def.tipKey] or "", 0.85, 0.90, 0.95, true)
        GameTooltip:Show()
    end)
    widget:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)
end

local function PopulateCategorizedSettings(parent, checkMap, startY, col1X, col2X, colW, rowH, cbSize, labelFont)
    local L = VF.L
    local colY = { [1] = startY, [2] = startY }

    for _, sec in ipairs(SETTING_SECTIONS) do
        local c = sec.col
        local x = (c == 1) and col1X or col2X
        local y = colY[c]

        -- Danger Zone subtle crimson backdrop card
        local secStartY = y
        if sec.isDangerZone then
            local dzH = 26 + (#sec.items * rowH) + (sec.warnKey and 26 or 6)
            local dzBg = CreateFrame("Frame", nil, parent, "BackdropTemplate")
            dzBg:SetPoint("TOPLEFT", parent, "TOPLEFT", x - 6, secStartY + 4)
            dzBg:SetSize(colW + 12, dzH)
            dzBg:SetBackdrop({
                bgFile   = "Interface\\Buttons\\WHITE8x8",
                edgeFile = "Interface\\Buttons\\WHITE8x8",
                edgeSize = 1,
            })
            dzBg:SetBackdropColor(0.22, 0.06, 0.06, 0.35)
            dzBg:SetBackdropBorderColor(0.85, 0.25, 0.25, 0.55)
            dzBg:SetFrameLevel(math.max(1, parent:GetFrameLevel()))
        end

        -- Section Header
        local secTitle = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        secTitle:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
        if sec.isDangerZone then
            secTitle:SetText("|cffF56565! " .. string.upper(L[sec.titleKey] or "") .. "|r")
        else
            secTitle:SetText("|cffE5B842" .. string.upper(L[sec.titleKey] or "") .. "|r")
        end

        local secLine = parent:CreateTexture(nil, "ARTWORK")
        secLine:SetHeight(1)
        secLine:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y - 16)
        secLine:SetWidth(colW)
        if sec.isDangerZone then
            secLine:SetColorTexture(0.90, 0.30, 0.30, 0.45)
        else
            secLine:SetColorTexture(0.85, 0.68, 0.25, 0.35)
        end

        y = y - 22

        for _, def in ipairs(sec.items) do
            local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
            cb:SetSize(cbSize, cbSize)
            cb:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)

            local lbl = parent:CreateFontString(nil, "OVERLAY", labelFont)
            lbl:SetPoint("LEFT", cb, "RIGHT", 4, 0)
            lbl:SetWidth(colW - cbSize - 8)
            lbl:SetJustifyH("LEFT")
            lbl:SetWordWrap(false)
            lbl:SetText(L[def.labelKey] or def.key)

            -- Transparent hit area covering both checkbox and label for easy clicking & hover tooltip
            local hit = CreateFrame("Button", nil, parent)
            hit:SetPoint("LEFT", cb, "RIGHT", 0, 0)
            hit:SetSize(colW - cbSize - 4, cbSize)
            hit:SetScript("OnClick", function()
                cb:Click()
            end)

            cb:SetScript("OnClick", function(self)
                ApplySettingToggle(def, self:GetChecked() and true or false)
            end)

            AttachSettingTooltip(cb, def)
            AttachSettingTooltip(hit, def)

            checkMap[def.key] = cb
            y = y - rowH
        end

        if sec.warnKey and L[sec.warnKey] then
            local warnFS = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            warnFS:SetPoint("TOPLEFT", parent, "TOPLEFT", x + 2, y - 2)
            warnFS:SetWidth(colW - 4)
            warnFS:SetJustifyH("LEFT")
            warnFS:SetText("|cffF6AD55" .. L[sec.warnKey] .. "|r")
            y = y - 24
        end

        colY[c] = y - 12
    end

    return math.min(colY[1], colY[2])
end

local function CreateSettingsFrame()
    if settingsFrame then return settingsFrame end
    local L = VF.L
    local f = CreateFrame("Frame", "VoyagerForeverSettingsFrame", UIParent, "BackdropTemplate")
    f:SetSize(610, 424)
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
    f:SetBackdropColor(0.06, 0.08, 0.12, 0.97)
    f:SetBackdropBorderColor(0.85, 0.68, 0.25, 0.85)
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)

    local hdr = f:CreateTexture(nil, "ARTWORK")
    hdr:SetPoint("TOPLEFT", 1, -1)
    hdr:SetPoint("TOPRIGHT", -1, -1)
    hdr:SetHeight(30)
    hdr:SetColorTexture(0.10, 0.13, 0.20, 0.96)

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("LEFT", hdr, "LEFT", 12, 0)
    title:SetText("|cffE5B842" .. L["SETTINGS_TITLE"] .. "|r  |cff94A3B8v" .. (VF.VERSION or "1.0.0") .. "|r")

    local closeBtn = CreateFrame("Button", nil, f)
    closeBtn:SetSize(22, 22)
    closeBtn:SetPoint("RIGHT", hdr, "RIGHT", -6, 0)
    local closeTxt = closeBtn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    closeTxt:SetPoint("CENTER")
    closeTxt:SetText("|cffA0AEC0x|r")
    closeBtn:SetScript("OnClick", function() f:Hide() end)

    local sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sub:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -38)
    sub:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, -38)
    sub:SetJustifyH("LEFT")
    sub:SetText("|cff94A3B8" .. (L["SET_SUBTITLE"] or "") .. "|r")

    PopulateCategorizedSettings(f, settingsChecks, -62, 14, 314, 282, 28, 24, "GameFontHighlightSmall")

    local resetBtn = CreateFrame("Button", nil, f, "BackdropTemplate")
    resetBtn:SetSize(210, 26)
    resetBtn:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 76, 14)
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

    local wizBtn = CreateFrame("Button", nil, f, "BackdropTemplate")
    wizBtn:SetSize(210, 26)
    wizBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -76, 14)
    wizBtn:SetBackdrop({
        bgFile   = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = 1,
    })
    wizBtn:SetBackdropColor(0.14, 0.12, 0.08, 0.95)
    wizBtn:SetBackdropBorderColor(0.85, 0.68, 0.25, 0.80)
    local wTxt = wizBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    wTxt:SetPoint("CENTER")
    wTxt:SetText("|cffE5B842" .. (L["SET_RUN_WIZARD"] or "Run Welcome Wizard") .. "|r")
    wizBtn:SetScript("OnClick", function()
        f:Hide()
        if VF.Onboarding and VF.Onboarding.Show then VF.Onboarding:Show() end
    end)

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
    sub:SetWidth(580)
    sub:SetJustifyH("LEFT")
    sub:SetText("|cffA0AEC0" .. (L["SET_SUBTITLE"] or L["SETTINGS_TITLE"]) .. "|r")

    local div = panel:CreateTexture(nil, "ARTWORK")
    div:SetHeight(1)
    div:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, -62)
    div:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -16, -62)
    div:SetColorTexture(0.85, 0.68, 0.25, 0.35)

    local bottomY = PopulateCategorizedSettings(panel, blizzSettingsChecks, -78, 16, 316, 284, 30, 26, "GameFontHighlightSmall")

    local resetBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    resetBtn:SetSize(210, 26)
    resetBtn:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, bottomY - 6)
    resetBtn:SetText(L["SET_RESET_POS"])
    resetBtn:SetScript("OnClick", ResetAllPositions)

    local wizBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    wizBtn:SetSize(210, 26)
    wizBtn:SetPoint("LEFT", resetBtn, "RIGHT", 14, 0)
    wizBtn:SetText(L["SET_RUN_WIZARD"] or "Run Welcome Wizard")
    wizBtn:SetScript("OnClick", function()
        if VF.Onboarding and VF.Onboarding.Show then VF.Onboarding:Show() end
    end)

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

-- ============================================================================
-- First-Run Welcome / Onboarding Wizard (3 Stylish Mode Cards + Early Adopter Note)
-- ============================================================================
VF.Onboarding = {}
local Onboarding = VF.Onboarding
local onboardFrame = nil
local selectedPreset = "both"

local PRESET_CARDS = {
    {
        id       = "transit",
        titleKey = "ONBOARD_OPT_TRANSIT_T",
        descKey  = "ONBOARD_OPT_TRANSIT_D",
        icon     = "Interface\\Icons\\INV_Misc_Spyglass_03",
        accent   = { 0.40, 0.80, 1.00 },
    },
    {
        id          = "both",
        titleKey    = "ONBOARD_OPT_BOTH_T",
        descKey     = "ONBOARD_OPT_BOTH_D",
        icon        = "Interface\\Icons\\INV_Misc_Map_01",
        accent      = { 0.90, 0.72, 0.26 },
        recommended = true,
    },
    {
        id       = "flight",
        titleKey = "ONBOARD_OPT_FLIGHT_T",
        descKey  = "ONBOARD_OPT_FLIGHT_D",
        icon     = "Interface\\Icons\\Ability_Mount_Gryphon_01",
        accent   = { 0.22, 0.85, 0.46 },
    },
}

local function GetCharOnboardKey()
    return (VF.GetPlayerFullName and VF:GetPlayerFullName()) or ((UnitName and UnitName("player") or "Player") .. "-" .. (GetRealmName and GetRealmName() or "Realm"))
end

local function MarkOnboardingDoneForChar()
    if not VF.db then return end
    VF.db.onboardingDoneByChar = VF.db.onboardingDoneByChar or {}
    VF.db.onboardingDoneByChar[GetCharOnboardKey()] = true
end

local function IsOnboardingDoneForChar()
    if not VF.db then return false end
    return VF.db.onboardingDoneByChar and VF.db.onboardingDoneByChar[GetCharOnboardKey()] == true
end

local function ApplyOnboardingPreset(presetId)
    if not VF.db then return end
    VF.db.settings = VF.db.settings or {}
    local s = VF.db.settings
    if presetId == "transit" then
        s.showTimerBar          = true
        s.showDockCountdown     = true
        s.showTramPlatformPill  = true
        s.showWorldMapPins      = true
        s.showOpenMapTooltips   = true
        s.showMinimapPierBadges = true
        s.showTramMinimapTracks = true
        s.showWorldMapButton    = true
        s.showFlightTimer       = false
        s.showFlightTooltip     = false
    elseif presetId == "flight" then
        s.showTimerBar          = false
        s.showDockCountdown     = false
        s.showTramPlatformPill  = false
        s.showWorldMapPins      = false
        s.showOpenMapTooltips   = false
        s.showMinimapPierBadges = false
        s.showTramMinimapTracks = false
        s.showWorldMapButton    = false
        s.showFlightTimer       = true
        s.showFlightTooltip     = true
    else -- "both"
        s.showTimerBar          = true
        s.showDockCountdown     = true
        s.showTramPlatformPill  = true
        s.showWorldMapPins      = true
        s.showOpenMapTooltips   = true
        s.showMinimapPierBadges = true
        s.showTramMinimapTracks = true
        s.showWorldMapButton    = true
        s.showFlightTimer       = true
        s.showFlightTooltip     = true
    end
    MarkOnboardingDoneForChar()
    SyncAllSettingCheckboxes()
    if VF.WorldMapPins then
        if VF.WorldMapPins.Refresh then VF.WorldMapPins:Refresh() end
        if VF.WorldMapPins.RefreshButton then VF.WorldMapPins.RefreshButton() end
    end
    if not s.showTimerBar and VF.TimerBar and not (UnitOnTaxi and UnitOnTaxi("player")) then
        VF.TimerBar:Hide()
    end
end

local function CreateOnboardingFrame()
    if onboardFrame then return onboardFrame end
    local L = VF.L

    local f = CreateFrame("Frame", "VoyagerForeverOnboardingFrame", UIParent, "BackdropTemplate")
    f:SetSize(640, 444)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 30)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetBackdrop({
        bgFile   = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = 1,
    })
    f:SetBackdropColor(0.05, 0.07, 0.11, 0.98)
    f:SetBackdropBorderColor(0.85, 0.68, 0.25, 0.90)
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    if UISpecialFrames then
        table.insert(UISpecialFrames, "VoyagerForeverOnboardingFrame")
    end

    -- Smooth GPU Fade-In & Fade-Out
    local fadeIn = f:CreateAnimationGroup()
    local aIn = fadeIn:CreateAnimation("Alpha")
    aIn:SetFromAlpha(0); aIn:SetToAlpha(1); aIn:SetDuration(0.28); aIn:SetSmoothing("OUT")
    fadeIn:SetScript("OnFinished", function() f:SetAlpha(1) end)
    f.fadeInAnim = fadeIn

    local fadeOut = f:CreateAnimationGroup()
    local aOut = fadeOut:CreateAnimation("Alpha")
    aOut:SetFromAlpha(1); aOut:SetToAlpha(0); aOut:SetDuration(0.22); aOut:SetSmoothing("IN")
    fadeOut:SetScript("OnFinished", function() f:Hide(); f:SetAlpha(1) end)
    f.fadeOutAnim = fadeOut

    -- Header Bar
    local hdr = f:CreateTexture(nil, "ARTWORK")
    hdr:SetPoint("TOPLEFT", 1, -1)
    hdr:SetPoint("TOPRIGHT", -1, -1)
    hdr:SetHeight(40)
    hdr:SetColorTexture(0.09, 0.12, 0.19, 0.98)

    local hdrIcon = f:CreateTexture(nil, "OVERLAY")
    hdrIcon:SetSize(24, 24)
    hdrIcon:SetPoint("LEFT", hdr, "LEFT", 14, 0)
    hdrIcon:SetTexture("Interface\\Icons\\INV_Misc_PocketWatch_01")
    hdrIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("LEFT", hdrIcon, "RIGHT", 10, 0)
    title:SetText("|cffE5B842" .. (L["ONBOARD_TITLE"] or "Welcome to Voyager: Forever!") .. "|r")

    local badge = CreateFrame("Frame", nil, f, "BackdropTemplate")
    badge:SetSize(118, 20)
    badge:SetPoint("RIGHT", hdr, "RIGHT", -34, 0)
    badge:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
    badge:SetBackdropColor(0.20, 0.16, 0.06, 0.95)
    badge:SetBackdropBorderColor(0.85, 0.68, 0.25, 0.80)
    local badgeTxt = badge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    badgeTxt:SetPoint("CENTER")
    badgeTxt:SetText("|cffE5B842" .. (L["ONBOARD_BADGE"] or "EARLY ADOPTER") .. "|r")

    local closeBtn = CreateFrame("Button", nil, f)
    closeBtn:SetSize(22, 22)
    closeBtn:SetPoint("RIGHT", hdr, "RIGHT", -8, 0)
    local closeTxt = closeBtn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    closeTxt:SetPoint("CENTER")
    closeTxt:SetText("|cffA0AEC0x|r")
    closeBtn:SetScript("OnClick", function()
        MarkOnboardingDoneForChar()
        f.fadeOutAnim:Play()
    end)

    -- Early Adopter Welcome Text Box
    local welcomeBox = CreateFrame("Frame", nil, f, "BackdropTemplate")
    welcomeBox:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -52)
    welcomeBox:SetPoint("TOPRIGHT", f, "TOPRIGHT", -18, -52)
    welcomeBox:SetHeight(100)
    welcomeBox:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
    welcomeBox:SetBackdropColor(0.08, 0.11, 0.17, 0.85)
    welcomeBox:SetBackdropBorderColor(0.24, 0.32, 0.45, 0.55)

    local welcomeTxt = welcomeBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    welcomeTxt:SetPoint("TOPLEFT", welcomeBox, "TOPLEFT", 14, -10)
    welcomeTxt:SetPoint("BOTTOMRIGHT", welcomeBox, "BOTTOMRIGHT", -14, 10)
    welcomeTxt:SetJustifyH("LEFT")
    welcomeTxt:SetJustifyV("MIDDLE")
    welcomeTxt:SetSpacing(3)
    welcomeTxt:SetText(L["ONBOARD_WELCOME"] or "")

    -- Mode Selector Prompt
    local chooseTxt = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    chooseTxt:SetPoint("TOPLEFT", welcomeBox, "BOTTOMLEFT", 2, -14)
    chooseTxt:SetText("|cffE5B842" .. (L["ONBOARD_CHOOSE"] or "Choose how you would like to use Voyager:") .. "|r")

    -- 3 Stylish Mode Cards
    local cardFrames = {}
    local function UpdateCardSelection()
        for _, cf in ipairs(cardFrames) do
            local isSel = (cf._presetId == selectedPreset)
            local ac = cf._accent
            if isSel then
                cf:SetBackdropColor(0.11, 0.15, 0.23, 0.98)
                cf:SetBackdropBorderColor(ac[1], ac[2], ac[3], 1.0)
                cf.iconBorder:SetBackdropBorderColor(ac[1], ac[2], ac[3], 1.0)
                cf.checkMark:Show()
            else
                cf:SetBackdropColor(0.07, 0.09, 0.14, 0.92)
                cf:SetBackdropBorderColor(0.22, 0.28, 0.38, 0.65)
                cf.iconBorder:SetBackdropBorderColor(0.30, 0.36, 0.48, 0.70)
                cf.checkMark:Hide()
            end
        end
    end

    local cardW, cardH, gap = 192, 184, 14
    local startX = 18
    for idx, def in ipairs(PRESET_CARDS) do
        local c = CreateFrame("Button", nil, f, "BackdropTemplate")
        c:SetSize(cardW, cardH)
        c:SetPoint("TOPLEFT", chooseTxt, "BOTTOMLEFT", (idx - 1) * (cardW + gap) - 2, -10)
        c:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 2 })
        c._presetId = def.id
        c._accent = def.accent

        -- Artwork Icon Frame
        local iconBox = CreateFrame("Frame", nil, c, "BackdropTemplate")
        iconBox:SetSize(48, 48)
        iconBox:SetPoint("TOP", c, "TOP", 0, -18)
        iconBox:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 2 })
        iconBox:SetBackdropColor(0, 0, 0, 1)
        c.iconBorder = iconBox

        local ico = iconBox:CreateTexture(nil, "ARTWORK")
        ico:SetPoint("TOPLEFT", 2, -2)
        ico:SetPoint("BOTTOMRIGHT", -2, 2)
        ico:SetTexture(def.icon)
        ico:SetTexCoord(0.08, 0.92, 0.08, 0.92)

        if def.recommended then
            local recPill = CreateFrame("Frame", nil, c, "BackdropTemplate")
            recPill:SetSize(96, 16)
            recPill:SetPoint("TOP", c, "TOP", 0, 7)
            recPill:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
            recPill:SetBackdropColor(0.24, 0.19, 0.05, 1.0)
            recPill:SetBackdropBorderColor(0.90, 0.72, 0.26, 1.0)
            local recTxt = recPill:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            recTxt:SetPoint("CENTER")
            recTxt:SetText("|cffE5B842" .. (L["ONBOARD_RECOMMENDED"] or "RECOMMENDED") .. "|r")
        end

        local cTitle = c:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        cTitle:SetPoint("TOP", iconBox, "BOTTOM", 0, -10)
        cTitle:SetWidth(cardW - 16)
        cTitle:SetJustifyH("CENTER")
        cTitle:SetText("|cffffffff" .. (L[def.titleKey] or def.id) .. "|r")

        local cDesc = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        cDesc:SetPoint("TOP", cTitle, "BOTTOM", 0, -6)
        cDesc:SetWidth(cardW - 18)
        cDesc:SetJustifyH("CENTER")
        cDesc:SetSpacing(2)
        cDesc:SetText("|cffA0AEC0" .. (L[def.descKey] or "") .. "|r")

        local chk = c:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        chk:SetPoint("TOPRIGHT", c, "TOPRIGHT", -8, -6)
        chk:SetText("|cff38D975*|r")
        c.checkMark = chk

        c:SetScript("OnEnter", function(self)
            if self._presetId ~= selectedPreset then
                self:SetBackdropBorderColor(self._accent[1], self._accent[2], self._accent[3], 0.55)
            end
        end)
        c:SetScript("OnLeave", function()
            UpdateCardSelection()
        end)
        c:SetScript("OnClick", function(self)
            selectedPreset = self._presetId
            UpdateCardSelection()
        end)

        cardFrames[idx] = c
    end
    UpdateCardSelection()

    -- Footer Hint + Primary Start Button
    local hint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hint:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 20, 48)
    hint:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -20, 48)
    hint:SetJustifyH("CENTER")
    hint:SetText("|cff7A889B" .. (L["ONBOARD_HINT"] or "") .. "|r")

    local startBtn = CreateFrame("Button", nil, f, "BackdropTemplate")
    startBtn:SetSize(200, 30)
    startBtn:SetPoint("BOTTOM", f, "BOTTOM", 0, 12)
    startBtn:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
    startBtn:SetBackdropColor(0.22, 0.17, 0.05, 0.98)
    startBtn:SetBackdropBorderColor(0.92, 0.75, 0.28, 1.0)
    local startTxt = startBtn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    startTxt:SetPoint("CENTER")
    startTxt:SetText("|cffFFF4D0" .. (L["ONBOARD_START"] or "Get Started") .. "|r")
    startBtn:SetScript("OnEnter", function(self) self:SetBackdropColor(0.30, 0.23, 0.07, 1.0) end)
    startBtn:SetScript("OnLeave", function(self) self:SetBackdropColor(0.22, 0.17, 0.05, 0.98) end)
    startBtn:SetScript("OnClick", function()
        ApplyOnboardingPreset(selectedPreset)
        f.fadeOutAnim:Play()
    end)

    f:Hide()
    onboardFrame = f
    return f
end

function Onboarding:Show()
    local f = CreateOnboardingFrame()
    if f.fadeOutAnim and f.fadeOutAnim:IsPlaying() then f.fadeOutAnim:Stop() end
    f:SetAlpha(0)
    f:Show()
    if f.fadeInAnim then f.fadeInAnim:Play() else f:SetAlpha(1) end
end

VF:RegisterGameEvent("PLAYER_LOGIN", function()
    CreateMinimapButton()
    RegisterBlizzardSettingsPanel()
    if VF.db and VF.db.settings and VF.db.settings.showTimetableOnLogin == true then
        C_Timer.After(1.5, function()
            Card:Show("local")
        end)
    end
    if VF.db and not IsOnboardingDoneForChar() then
        C_Timer.After(2.5, function()
            if not (InCombatLockdown and InCombatLockdown()) then
                Onboarding:Show()
            end
        end)
    end
end)
