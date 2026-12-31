-- Voyager: Forever - UI/TimetableCard.lua
-- Draggable City Timetable Card (/vf) & Categorized Global World Timetable (/vf all)
-- Live 1s countdowns, walking/mounted ETA, catchability & "On board!" badges, and sighting freshness.

local _, VF = ...
VF.TimetableCard = {}
local Card = VF.TimetableCard

local LOCAL_WIDTH = 440
local ALL_WIDTH   = 440
local ROW_HEIGHT  = 60
local ALL_ROW_H   = 22
local CAT_HDR_H   = 22

local cardFrame = nil
local onboardFrame = nil
local favHudFrame = nil
local localRows = {}
local allEntries = {}
local ticker = nil
local currentMode = "local" -- "local" | "all"
local appearanceRefreshers = {}
local accentTextures = {}
local accentVertices = {}
local accentBorders = {}
local accentTexts = {}

local function GetAccentRGB()
    if VF.Theme and VF.Theme.GetColors then
        local c = VF.Theme:GetColors()
        if c and c.accent then
            return c.accent[1] or 0.90, c.accent[2] or 0.72, c.accent[3] or 0.26, c.accentHex or "E5B842"
        end
    end
    return 0.90, 0.72, 0.26, "E5B842"
end

local function TrackAccentTex(tex, alpha)
    local r, g, b = GetAccentRGB()
    tex:SetColorTexture(r, g, b, alpha or 1)
    accentTextures[#accentTextures + 1] = { tex = tex, a = alpha or 1 }
end

local function TrackAccentVertex(tex, alpha)
    local r, g, b = GetAccentRGB()
    tex:SetVertexColor(r, g, b, alpha or 1)
    accentVertices[#accentVertices + 1] = { tex = tex, a = alpha or 1 }
end

local function TrackAccentBorder(frame, alpha)
    local r, g, b = GetAccentRGB()
    frame:SetBackdropBorderColor(r, g, b, alpha or 1)
    accentBorders[#accentBorders + 1] = { frame = frame, a = alpha or 1 }
end

local function TrackAccentText(fs, fmtFn)
    local _, _, _, hex = GetAccentRGB()
    fs:SetText(fmtFn(hex))
    accentTexts[#accentTexts + 1] = { fs = fs, fmt = fmtFn }
end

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
    elseif ageSec >= 7200 then
        local hrs = math.max(2, math.floor(ageSec / 3600))
        return "|cffF87171" .. string.format(L["AGE_VERY_OLD_FMT"] or "Rough (~%dh ago)", hrs) .. "|r"
    elseif isStale or ageSec >= 2700 then
        return "|cffF6AD55" .. string.format(L["AGE_STALE_FMT"], mins) .. "|r"
    else
        return "|cff68D391" .. string.format(L["AGE_FRESH_FMT"], mins) .. "|r"
    end
end

local STAR_OUTLINE_TEX = "Interface\\AddOns\\VoyagerForever\\Media\\star_outline.tga"
local STAR_FILLED_TEX  = "Interface\\AddOns\\VoyagerForever\\Media\\star_filled.tga"
local CARET_DOWN_TEX   = "Interface\\AddOns\\VoyagerForever\\Media\\caret_down.tga"
local CLOSE_X_TEX      = "Interface\\AddOns\\VoyagerForever\\Media\\close_x.tga"
local SLIDERS_TEX      = "Interface\\AddOns\\VoyagerForever\\Media\\sliders.tga"

local function ApplyCloseButtonIcon(btn, size)
    local ico = btn:CreateTexture(nil, "OVERLAY")
    ico:SetSize(size or 12, size or 12)
    ico:SetPoint("CENTER")
    ico:SetTexture(CLOSE_X_TEX)
    ico:SetVertexColor(0.68, 0.74, 0.82, 0.90)
    btn:SetScript("OnEnter", function() ico:SetVertexColor(0.98, 0.42, 0.42, 1.0) end)
    btn:SetScript("OnLeave", function() ico:SetVertexColor(0.68, 0.74, 0.82, 0.90) end)
    return ico
end

-- Exact 1-physical-pixel border size so 1px Backdrop edges NEVER disappear on non-1.0 UI scales!
local function GetCrispEdgeSize(frame)
    local sc = (frame and frame.GetEffectiveScale and frame:GetEffectiveScale()) or (UIParent and UIParent:GetEffectiveScale()) or 1
    if GetPhysicalScreenSize then
        local _, sh = GetPhysicalScreenSize()
        if sh and sh > 0 and sc > 0 then
            local px = 768 / (sh * sc)
            return math.max(1, math.ceil(px * 100) / 100)
        end
    end
    return 1
end

local function IsRouteFavorite(favKey)
    return (VF.db and VF.db.favorites and VF.db.favorites[favKey] == true) and true or false
end

local function ToggleRouteFavorite(favKey)
    if not VF.db then return false end
    VF.db.favorites = VF.db.favorites or {}
    local nowFav
    if VF.db.favorites[favKey] then
        VF.db.favorites[favKey] = nil
        nowFav = false
    else
        VF.db.favorites[favKey] = true
        nowFav = true
    end
    VF:Emit("FAVORITES_UPDATED", favKey, nowFav)
    return nowFav
end

local function ResizeModeTab(b)
    if not b or not b.txt then return end
    local w = math.max(52, math.ceil((b.txt:GetStringWidth() or 36) + 16))
    b:SetWidth(w)
end

local function UpdateModeButtons()
    if not cardFrame then return end
    local L = VF.L
    cardFrame.btnLocal.txt:SetText(L["TAB_LOCAL"])
    cardFrame.btnAll.txt:SetText(L["TAB_ALL"])
    ResizeModeTab(cardFrame.btnLocal)
    ResizeModeTab(cardFrame.btnAll)

    local ar, ag, ab, aHex = GetAccentRGB()
    local function SetTabActive(btn, active, isIconTab)
        if active then
            btn:SetBackdropBorderColor(ar, ag, ab, 0.95)
            if isIconTab and btn.ico then
                btn.ico:SetTexture(STAR_FILLED_TEX)
                btn.ico:SetVertexColor(ar, ag, ab, 1.0)
            elseif btn.txt then
                btn.txt:SetTextColor(math.min(1, ar + 0.10), math.min(1, ag + 0.12), math.min(1, ab + 0.15))
            end
        else
            btn:SetBackdropBorderColor(0.28, 0.33, 0.42, 0.7)
            if isIconTab and btn.ico then
                btn.ico:SetTexture(STAR_OUTLINE_TEX)
                btn.ico:SetVertexColor(0.65, 0.70, 0.78, 0.90)
            elseif btn.txt then
                btn.txt:SetTextColor(0.65, 0.70, 0.78)
            end
        end
    end

    if currentMode == "all" then
        cardFrame.titleFS:SetText("|cff" .. aHex .. "Voyager:|r |cff66CCFF" .. L["TIMETABLE_ALL_TITLE"] .. "|r")
    elseif currentMode == "fav" then
        cardFrame.titleFS:SetText("|cff" .. aHex .. "Voyager:|r |cff66CCFF" .. (L["TIMETABLE_FAV_TITLE"] or "Favorites") .. "|r")
    else
        cardFrame.titleFS:SetText("|cff" .. aHex .. "Voyager:|r |cff66CCFF" .. L["TIMETABLE_TITLE"] .. "|r")
    end
    SetTabActive(cardFrame.btnLocal, currentMode == "local", false)
    if cardFrame.btnFav then SetTabActive(cardFrame.btnFav, currentMode == "fav", true) end
    SetTabActive(cardFrame.btnAll, currentMode == "all", false)
end

local function CreateModeTab(parent, label, onClick)
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    b:SetSize(52, 18)
    b:SetBackdrop({
        bgFile   = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = GetCrispEdgeSize(b),
    })
    b:SetBackdropColor(0.08, 0.10, 0.16, 0.92)
    b:SetBackdropBorderColor(0.28, 0.33, 0.42, 0.7)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetPoint("TOPLEFT", 1, -1)
    hl:SetPoint("BOTTOMRIGHT", -1, 1)
    TrackAccentTex(hl, 0.18)
    b.txt = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.txt:SetPoint("CENTER")
    b.txt:SetText(label)
    ResizeModeTab(b)
    b:SetScript("OnClick", onClick)
    return b
end

local function CreateCardFrame()
    if cardFrame then return cardFrame end
    local f = CreateFrame("Frame", "VoyagerForeverTimetableCard", UIParent, "BackdropTemplate")
    f:SetSize(LOCAL_WIDTH, 140)
    f:SetFrameStrata("MEDIUM")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    if VF.Theme and VF.Theme.ApplyWindowBackdrop then
        VF.Theme:ApplyWindowBackdrop(f, "window")
    else
        f:SetBackdrop({
            bgFile   = "Interface\\Buttons\\WHITE8x8",
            edgeFile = "Interface\\Buttons\\WHITE8x8",
            edgeSize = GetCrispEdgeSize(f),
        })
        f:SetBackdropColor(0.06, 0.08, 0.12, 0.94)
        f:SetBackdropBorderColor(0.85, 0.68, 0.25, 0.75)
    end

    if VF.db and VF.db.cardPos then
        local p = VF.db.cardPos
        if p.topLeftX and p.topLeftY then
            f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", p.topLeftX, p.topLeftY)
        else
            f:SetPoint(p.point or "TOPLEFT", UIParent, p.relPoint or "TOPLEFT", p.x or 80, p.y or -180)
        end
    else
        f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 80, -180)
    end

    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        -- Normalize anchor to TOPLEFT so switching Local <-> All expands ONLY downward (header stays pinned under cursor!)
        local left = self:GetLeft()
        local top = self:GetTop()
        local uiTop = UIParent:GetTop()
        if left and top and uiTop then
            local topOffset = top - uiTop
            self:ClearAllPoints()
            self:SetPoint("TOPLEFT", UIParent, "TOPLEFT", left, topOffset)
            if VF.db then VF.db.cardPos = { topLeftX = left, topLeftY = topOffset } end
        else
            local pt, _, relPt, x, y = self:GetPoint()
            if VF.db then VF.db.cardPos = { point = pt, relPoint = relPt, x = x, y = y } end
        end
    end)
    f:SetScript("OnMouseUp", function(self, btn)
        if btn == "RightButton" then Card:Hide() end
    end)

    -- Header
    local header = f:CreateTexture(nil, "ARTWORK")
    local isBlizz = (VF.Theme and VF.Theme:GetFrameStyle() == "blizzard")
    local hdrPad = isBlizz and 9 or 1
    header:SetPoint("TOPLEFT", f, "TOPLEFT", hdrPad, -hdrPad)
    header:SetPoint("TOPRIGHT", f, "TOPRIGHT", -hdrPad, -hdrPad)
    header:SetHeight(30)
    local tc = (VF.Theme and VF.Theme:GetColors()) or nil
    if tc and tc.headerBg then
        header:SetColorTexture(tc.headerBg[1], tc.headerBg[2], tc.headerBg[3], tc.headerBg[4])
    else
        header:SetColorTexture(0.10, 0.13, 0.20, 0.95)
    end
    f.headerTex = header

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("LEFT", header, "LEFT", 10, 0)
    f.titleFS = title

    local closeBtn = CreateFrame("Button", nil, f)
    closeBtn:SetSize(22, 22)
    closeBtn:SetPoint("RIGHT", header, "RIGHT", -5, 0)
    ApplyCloseButtonIcon(closeBtn, 12)
    closeBtn:SetScript("OnClick", function() Card:Hide() end)

    local setBtn = CreateFrame("Button", nil, f)
    setBtn:SetSize(22, 22)
    setBtn:SetPoint("RIGHT", closeBtn, "LEFT", -2, 0)
    local setIco = setBtn:CreateTexture(nil, "OVERLAY")
    setIco:SetSize(13, 13)
    setIco:SetPoint("CENTER")
    setIco:SetTexture(SLIDERS_TEX)
    setIco:SetVertexColor(0.68, 0.74, 0.82, 0.90)
    setBtn:SetScript("OnClick", function()
        if VF.Settings and VF.Settings.Toggle then VF.Settings:Toggle() end
    end)
    setBtn:SetScript("OnEnter", function(self)
        setIco:SetVertexColor(0.98, 0.82, 0.28, 1.0)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("|cffE5B842" .. (VF.L["SETTINGS_TITLE"] or "Voyager Settings") .. "|r")
        GameTooltip:Show()
    end)
    setBtn:SetScript("OnLeave", function()
        setIco:SetVertexColor(0.68, 0.74, 0.82, 0.90)
        GameTooltip:Hide()
    end)

    f.btnAll = CreateModeTab(f, VF.L["TAB_ALL"], function() Card:ShowMode("all") end)
    f.btnAll:SetPoint("RIGHT", setBtn, "LEFT", -5, 0)

    local favBtn = CreateFrame("Button", nil, f, "BackdropTemplate")
    favBtn:SetSize(24, 18)
    favBtn:SetPoint("RIGHT", f.btnAll, "LEFT", -4, 0)
    favBtn:SetBackdrop({
        bgFile   = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = GetCrispEdgeSize(favBtn),
    })
    favBtn:SetBackdropColor(0.08, 0.10, 0.16, 0.92)
    favBtn:SetBackdropBorderColor(0.28, 0.33, 0.42, 0.7)
    local favHl = favBtn:CreateTexture(nil, "HIGHLIGHT")
    favHl:SetPoint("TOPLEFT", 1, -1)
    favHl:SetPoint("BOTTOMRIGHT", -1, 1)
    TrackAccentTex(favHl, 0.18)
    favBtn.ico = favBtn:CreateTexture(nil, "OVERLAY")
    favBtn.ico:SetSize(12, 12)
    favBtn.ico:SetPoint("CENTER")
    favBtn.ico:SetTexture(STAR_OUTLINE_TEX)
    favBtn.ico:SetVertexColor(0.65, 0.70, 0.78, 0.90)
    favBtn:SetScript("OnClick", function() Card:ShowMode("fav") end)
    favBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("|cffE5B842" .. (VF.L["TAB_FAV"] or "Favorites") .. "|r")
        GameTooltip:Show()
    end)
    favBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f.btnFav = favBtn

    f.btnLocal = CreateModeTab(f, VF.L["TAB_LOCAL"], function() Card:ShowMode("local") end)
    f.btnLocal:SetPoint("RIGHT", f.btnFav, "LEFT", -4, 0)

    f.emptyText = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.emptyText:SetPoint("CENTER", f, "CENTER", 0, -4)
    f.emptyText:SetWidth(LOCAL_WIDTH - 32)
    f.emptyText:SetTextColor(0.65, 0.70, 0.78)
    f.emptyText:SetText(VF.L["TIMETABLE_EMPTY"])

    -- Modern custom ScrollFrame for "All" & "Favorites" modes (sleek 6px gold/slate scrollbar)
    local sf = CreateFrame("ScrollFrame", nil, f)
    if isBlizz then
        sf:SetPoint("TOPLEFT", f, "TOPLEFT", 11, -41)
        sf:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -20, 26)
    else
        sf:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -36)
        sf:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 22)
    end
    sf:EnableMouseWheel(true)
    local content = CreateFrame("Frame", nil, sf)
    content:SetSize(ALL_WIDTH - 26, 400)
    sf:SetScrollChild(content)

    local sbTrack = CreateFrame("Frame", nil, sf)
    sbTrack:SetWidth(6)
    sbTrack:SetPoint("TOPLEFT", sf, "TOPRIGHT", 3, 0)
    sbTrack:SetPoint("BOTTOMLEFT", sf, "BOTTOMRIGHT", 3, 0)
    local sbTrackBg = sbTrack:CreateTexture(nil, "BACKGROUND")
    sbTrackBg:SetAllPoints()
    sbTrackBg:SetColorTexture(0.09, 0.12, 0.19, 0.72)

    local sbThumb = CreateFrame("Button", nil, sbTrack)
    sbThumb:SetWidth(6)
    sbThumb:SetHeight(40)
    sbThumb:SetPoint("TOP", sbTrack, "TOP", 0, 0)
    local sbThumbTex = sbThumb:CreateTexture(nil, "OVERLAY")
    sbThumbTex:SetAllPoints()
    sbThumbTex:SetColorTexture(0.50, 0.60, 0.75, 0.75)

    local sbDragging = false
    local sbDragStartY, sbDragStartScroll = 0, 0

    local function UpdateModernScrollbar()
        local viewH = sf:GetHeight() or 0
        local contH = content:GetHeight() or 0
        local maxScroll = math.max(0, contH - viewH)
        if maxScroll <= 1 or viewH <= 10 then
            sf:SetVerticalScroll(0)
            sbTrack:Hide()
            return
        end
        sbTrack:Show()
        local cur = math.max(0, math.min(maxScroll, sf:GetVerticalScroll() or 0))
        sf:SetVerticalScroll(cur)
        local trackH = sbTrack:GetHeight() or viewH
        local thumbH = math.max(26, math.min(trackH, math.floor((viewH / contH) * trackH + 0.5)))
        sbThumb:SetHeight(thumbH)
        local avail = math.max(1, trackH - thumbH)
        local yOff = math.floor((cur / maxScroll) * avail + 0.5)
        sbThumb:ClearAllPoints()
        sbThumb:SetPoint("TOP", sbTrack, "TOP", 0, -yOff)
    end

    sf:SetScript("OnMouseWheel", function(_, delta)
        local viewH = sf:GetHeight() or 0
        local contH = content:GetHeight() or 0
        local maxScroll = math.max(0, contH - viewH)
        if maxScroll <= 1 then return end
        local cur = sf:GetVerticalScroll() or 0
        local nextVal = math.max(0, math.min(maxScroll, cur - delta * 36))
        sf:SetVerticalScroll(nextVal)
        UpdateModernScrollbar()
    end)

    sbThumb:SetScript("OnEnter", function()
        local r, g, b = GetAccentRGB()
        sbThumbTex:SetColorTexture(r, g, b, 0.95)
    end)
    sbThumb:SetScript("OnLeave", function()
        if not sbDragging then
            sbThumbTex:SetColorTexture(0.50, 0.60, 0.75, 0.75)
        end
    end)
    sbThumb:SetScript("OnMouseDown", function(self, btn)
        if btn ~= "LeftButton" then return end
        sbDragging = true
        local _, cy = GetCursorPosition()
        sbDragStartY = cy / (self:GetEffectiveScale() or 1)
        sbDragStartScroll = sf:GetVerticalScroll() or 0
        local r, g, b = GetAccentRGB()
        sbThumbTex:SetColorTexture(math.min(1, r + 0.08), math.min(1, g + 0.08), math.min(1, b + 0.08), 1.0)
        self:SetScript("OnUpdate", function()
            if not sbDragging then return end
            local viewH = sf:GetHeight() or 0
            local contH = content:GetHeight() or 0
            local maxScroll = math.max(0, contH - viewH)
            local trackH = sbTrack:GetHeight() or viewH
            local avail = math.max(1, trackH - (sbThumb:GetHeight() or 26))
            local _, curY = GetCursorPosition()
            local dy = sbDragStartY - (curY / (self:GetEffectiveScale() or 1))
            local nextVal = math.max(0, math.min(maxScroll, sbDragStartScroll + (dy / avail) * maxScroll))
            sf:SetVerticalScroll(nextVal)
            UpdateModernScrollbar()
        end)
    end)
    sbThumb:SetScript("OnMouseUp", function(self)
        sbDragging = false
        self:SetScript("OnUpdate", nil)
        if not self:IsMouseOver() then
            sbThumbTex:SetColorTexture(0.50, 0.60, 0.75, 0.75)
        end
    end)

    sf:SetScript("OnSizeChanged", UpdateModernScrollbar)
    sf:SetScript("OnShow", UpdateModernScrollbar)
    sf._updateScrollbar = UpdateModernScrollbar

    sf:Hide()
    f.allScroll = sf
    f.allContent = content

    f.hintText = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    if isBlizz then
        f.hintText:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 12, 11)
        f.hintText:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 11)
    else
        f.hintText:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 10, 6)
        f.hintText:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, 6)
    end
    f.hintText:SetJustifyH("CENTER")
    f.hintText:SetWordWrap(false)
    f.hintText:SetText(VF.L["TIMETABLE_HINT"])

    -- ========================================================================
    -- GPU-Accelerated Seasonal Ambient Particle Strip (0 Lua OnUpdate, C++ GPU)
    -- 92px tall strip floating above the Timetable Card + accumulating Winter snowdrift!
    -- ========================================================================
    local STRIP_H = 92
    local SEASON_THEMES = {
        winter = {
            count = 26, dirY = -88, dirXMin = -14, dirXMax = 20,
            minDur = 4.0, maxDur = 7.2, minW = 2.5, maxW = 4.5, aspect = 1.0,
            startY = -2, blend = "ADD", hasSnowDrift = true,
            colors = {
                { 0.92, 0.97, 1.00, 0.82 },
                { 0.72, 0.88, 1.00, 0.68 },
                { 1.00, 1.00, 1.00, 0.78 },
            },
        },
        spring = {
            count = 20, dirY = -86, dirXMin = 18, dirXMax = 42,
            minDur = 4.4, maxDur = 7.6, minW = 3.5, maxW = 5.5, aspect = 0.60,
            startY = -2, blend = "BLEND",
            colors = {
                { 1.00, 0.72, 0.84, 0.85 },
                { 1.00, 0.86, 0.92, 0.80 },
                { 0.96, 0.58, 0.76, 0.75 },
            },
        },
        summer = {
            count = 18, dirY = 78, dirXMin = -18, dirXMax = 18,
            minDur = 3.8, maxDur = 6.8, minW = 2.5, maxW = 4.5, aspect = 1.0,
            startY = -86, blend = "ADD",
            colors = {
                { 1.00, 0.86, 0.35, 0.85 },
                { 1.00, 0.72, 0.22, 0.75 },
                { 0.95, 1.00, 0.55, 0.70 },
            },
        },
        autumn = {
            count = 20, dirY = -88, dirXMin = -34, dirXMax = -10,
            minDur = 4.2, maxDur = 7.2, minW = 3.5, maxW = 5.5, aspect = 0.65,
            startY = -2, blend = "BLEND",
            colors = {
                { 0.96, 0.55, 0.16, 0.88 },
                { 0.88, 0.30, 0.14, 0.82 },
                { 0.98, 0.76, 0.22, 0.80 },
            },
        },
    }

    local seasonStrip = CreateFrame("Frame", nil, f)
    seasonStrip:SetPoint("BOTTOMLEFT", f, "TOPLEFT", 1, -1)
    seasonStrip:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", -1, -1)
    seasonStrip:SetHeight(STRIP_H)
    seasonStrip:SetClipsChildren(true)
    seasonStrip:EnableMouse(false)
    f.seasonStrip = seasonStrip

    -- Snowflake-driven silky-smooth 2px heightfield snowdrift with randomized landing X (0 Lua OnUpdate!)
    local snowDrift = CreateFrame("Frame", nil, seasonStrip)
    snowDrift:SetPoint("BOTTOMLEFT", seasonStrip, "BOTTOMLEFT", 0, 0)
    snowDrift:SetPoint("BOTTOMRIGHT", seasonStrip, "BOTTOMRIGHT", 0, 0)
    snowDrift:SetHeight(16)
    snowDrift:SetClipsChildren(true)
    snowDrift:EnableMouse(false)
    snowDrift:Hide()

    local snowCols = {}
    local snowHeights = {}
    local snowBinCount = 0
    local snowStripW = LOCAL_WIDTH

    local function UpdateSnowBinVisual(idx)
        local col = snowCols[idx]
        if not col then return end
        local h = snowHeights[idx] or 0
        if h <= 0.15 then
            col:Hide()
            return
        end
        col:SetHeight(h)
        local alpha = math.min(0.95, 0.55 + (h / 10.0) * 0.40)
        col:SetVertexColor(0.93, 0.97, 1.00, alpha)
        col:Show()
    end

    local function GetSnowCap(b)
        local edgeDist = math.min(b - 1, snowBinCount - b)
        local taperBins = 22 -- 22px smooth rounded curve down to 0 at both corners
        local taper = 1.0
        if edgeDist < taperBins then
            taper = math.sin((edgeDist / taperBins) * (math.pi * 0.5))
        end
        local baseCap = 8.5 + math.sin(b * 0.055) * 2.0 + math.cos(b * 0.025) * 1.4
        return baseCap * taper
    end

    local function DepositSnowAtX(landX)
        if not snowDrift:IsShown() or snowBinCount <= 0 or snowStripW <= 0 then return end
        local idx = math.floor((landX / snowStripW) * snowBinCount) + 1
        idx = math.max(1, math.min(snowBinCount, idx))
        local radius = 24 -- +-24px silky bell curve at 1px resolution
        for offset = -radius, radius do
            local b = idx + offset
            if b >= 1 and b <= snowBinCount then
                local t = offset / radius
                local w = 0.50 * math.exp(-3.2 * t * t)
                local cap = GetSnowCap(b)
                local nh = math.min(cap, (snowHeights[b] or 0) + w)
                if nh ~= snowHeights[b] then
                    snowHeights[b] = nh
                    UpdateSnowBinVisual(b)
                end
            end
        end
        -- Gentle 1-pass neighbor smoothing around landing zone
        local lo = math.max(2, idx - radius)
        local hi = math.min(snowBinCount - 1, idx + radius)
        for b = lo, hi do
            local avg = ((snowHeights[b - 1] or 0) + (snowHeights[b] or 0) * 2 + (snowHeights[b + 1] or 0)) * 0.25
            snowHeights[b] = math.min(GetSnowCap(b), avg)
            UpdateSnowBinVisual(b)
        end
    end

    local function InitSnowDrift(stripW, resetHeights)
        snowStripW = stripW
        local colW = 1
        local count = math.max(160, math.ceil(stripW / colW))
        snowBinCount = count
        for i = 1, #snowCols do
            snowCols[i]:Hide()
        end
        for i = 1, count do
            local col = snowCols[i]
            if not col then
                col = snowDrift:CreateTexture(nil, "ARTWORK")
                col:SetTexture("Interface\\Buttons\\WHITE8x8")
                if col.SetSnapToPixelGrid then col:SetSnapToPixelGrid(true) end
                if col.SetTexelSnappingBias then col:SetTexelSnappingBias(0) end
                snowCols[i] = col
            end
            col:ClearAllPoints()
            col:SetPoint("BOTTOMLEFT", snowDrift, "BOTTOMLEFT", (i - 1) * colW, 0)
            col:SetWidth(colW)
            if resetHeights then
                snowHeights[i] = 0
            end
            UpdateSnowBinVisual(i)
        end
        snowDrift:Show()
    end

    local sideStripL = CreateFrame("Frame", nil, f)
    sideStripL:SetPoint("TOPRIGHT", f, "TOPLEFT", 2, STRIP_H)
    sideStripL:SetSize(48, STRIP_H + 170)
    sideStripL:SetClipsChildren(true)
    sideStripL:EnableMouse(false)

    local sideStripR = CreateFrame("Frame", nil, f)
    sideStripR:SetPoint("TOPLEFT", f, "TOPRIGHT", -2, STRIP_H)
    sideStripR:SetSize(48, STRIP_H + 170)
    sideStripR:SetClipsChildren(true)
    sideStripR:EnableMouse(false)

    local sideParticles = {}
    local particles = {}
    local function BuildSeasonParticles(themeKey, resetDrift)
        for i = 1, #particles do
            if particles[i].ag then particles[i].ag:Stop() end
            particles[i].tex:Hide()
        end
        for i = 1, #sideParticles do
            if sideParticles[i].ag then sideParticles[i].ag:Stop() end
            sideParticles[i].tex:Hide()
        end
        local th = themeKey and SEASON_THEMES[themeKey]
        if not th then
            snowDrift:Hide()
            seasonStrip:Hide()
            sideStripL:Hide()
            sideStripR:Hide()
            return
        end
        seasonStrip:Show()
        sideStripL:Show()
        sideStripR:Show()
        local stripW = math.max(LOCAL_WIDTH, f:GetWidth() or LOCAL_WIDTH) - 2
        if th.hasSnowDrift then
            InitSnowDrift(stripW, resetDrift ~= false)
        else
            snowDrift:Hide()
        end
        for i = 1, th.count do
            local p = particles[i]
            if not p then
                local tex = seasonStrip:CreateTexture(nil, "OVERLAY")
                tex:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
                local ag = tex:CreateAnimationGroup()
                ag:SetLooping("REPEAT")
                local tr = ag:CreateAnimation("Translation")
                tr:SetOrder(1)
                local aIn = ag:CreateAnimation("Alpha")
                aIn:SetOrder(1)
                aIn:SetFromAlpha(0)
                aIn:SetToAlpha(1)
                local aOut = ag:CreateAnimation("Alpha")
                aOut:SetOrder(1)
                aOut:SetFromAlpha(1)
                aOut:SetToAlpha(0)
                p = { tex = tex, ag = ag, tr = tr, aIn = aIn, aOut = aOut, landX = 0, dx = 0, startY = -2, depositsSnow = false }
                ag:SetScript("OnLoop", function()
                    if not f:IsShown() then return end
                    if p.depositsSnow then
                        DepositSnowAtX(p.landX)
                    end
                    -- Re-randomize X position on every loop so snow falls evenly across the entire width!
                    local sw = math.max(LOCAL_WIDTH, f:GetWidth() or LOCAL_WIDTH) - 2
                    local newX = 6 + math.random() * math.max(10, sw - 12)
                    p.landX = math.max(4, math.min(sw - 4, newX + p.dx))
                    p.tex:ClearAllPoints()
                    p.tex:SetPoint("TOPLEFT", seasonStrip, "TOPLEFT", newX, p.startY)
                end)
                particles[i] = p
            end

            local frac = (i - 0.5) / th.count
            local jitter = (((i * 37) % 19) / 19 - 0.5) * (stripW / th.count) * 0.9
            local xPos = math.max(6, math.min(stripW - 6, frac * stripW + jitter))
            local w = th.minW + (((i * 23) % 11) / 10) * (th.maxW - th.minW)
            local h = w * th.aspect
            local col = th.colors[((i - 1) % #th.colors) + 1]
            local dur = th.minDur + (((i * 17) % 13) / 12) * (th.maxDur - th.minDur)
            local dx = th.dirXMin + (((i * 29) % 17) / 16) * (th.dirXMax - th.dirXMin)
            local delay = (((i * 41) % 23) / 23) * dur

            p.dx = dx
            p.startY = th.startY
            p.landX = math.max(4, math.min(stripW - 4, xPos + dx))
            p.depositsSnow = th.hasSnowDrift and true or false

            p.tex:ClearAllPoints()
            p.tex:SetPoint("TOPLEFT", seasonStrip, "TOPLEFT", xPos, th.startY)
            p.tex:SetSize(w, h)
            p.tex:SetBlendMode(th.blend)
            p.tex:SetVertexColor(col[1], col[2], col[3], col[4])
            p.tex:SetAlpha(0)
            p.tex:Show()

            p.tr:SetOffset(dx, th.dirY)
            p.tr:SetDuration(dur)
            p.tr:SetStartDelay(delay)

            p.aIn:SetDuration(dur * 0.25)
            p.aIn:SetStartDelay(delay)

            p.aOut:SetDuration(dur * 0.35)
            p.aOut:SetStartDelay(delay + dur * 0.65)

            p.ag:Stop()
            if f:IsShown() then
                p.ag:Play()
            end
        end

        -- Graceful side-drifting particles that fall past the left & right edges of the card and softly fade away
        local sideCount = 10
        local isRising = (th.dirY > 0)
        for i = 1, sideCount do
            local isLeft = (i % 2 == 1)
            local host = isLeft and sideStripL or sideStripR
            local sp = sideParticles[i]
            if not sp then
                local tex = host:CreateTexture(nil, "OVERLAY")
                tex:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
                local ag = tex:CreateAnimationGroup()
                ag:SetLooping("REPEAT")
                local tr = ag:CreateAnimation("Translation")
                tr:SetOrder(1)
                local aIn = ag:CreateAnimation("Alpha")
                aIn:SetOrder(1)
                aIn:SetFromAlpha(0)
                aIn:SetToAlpha(1)
                local aOut = ag:CreateAnimation("Alpha")
                aOut:SetOrder(1)
                aOut:SetFromAlpha(1)
                aOut:SetToAlpha(0)
                sp = { tex = tex, ag = ag, tr = tr, aIn = aIn, aOut = aOut, host = host }
                sideParticles[i] = sp
            end

            local xPos = isLeft and (14 + (((i * 19) % 13) / 12) * 28) or (6 + (((i * 23) % 13) / 12) * 28)
            local startY = isRising and -190 or -8
            local dy = isRising and 155 or -210
            local dx = (isLeft and -1 or 1) * (6 + (((i * 17) % 11) / 10) * 14)
            local w = th.minW + (((i * 29) % 11) / 10) * (th.maxW - th.minW)
            local h = w * th.aspect
            local col = th.colors[((i - 1) % #th.colors) + 1]
            local dur = (th.minDur + 2.0) + (((i * 13) % 11) / 10) * 3.2
            local delay = (((i * 31) % 19) / 19) * dur

            sp.tex:ClearAllPoints()
            sp.tex:SetPoint("TOPLEFT", host, "TOPLEFT", xPos, startY)
            sp.tex:SetSize(w, h)
            sp.tex:SetBlendMode(th.blend)
            sp.tex:SetVertexColor(col[1], col[2], col[3], col[4] * 0.85)
            sp.tex:SetAlpha(0)
            sp.tex:Show()

            sp.tr:SetOffset(dx, dy)
            sp.tr:SetDuration(dur)
            sp.tr:SetStartDelay(delay)

            sp.aIn:SetDuration(dur * 0.20)
            sp.aIn:SetStartDelay(delay)

            sp.aOut:SetDuration(dur * 0.50)
            sp.aOut:SetStartDelay(delay + dur * 0.50)

            sp.ag:Stop()
            if f:IsShown() then
                sp.ag:Play()
            end
        end
    end

    local fwCtrl = VF.AttachFireworks and VF:AttachFireworks(f, { stripH = 142, sparks = 28, poolSize = 1300, maxSalvo = 8, padX = 44, interval = 2.0 }) or nil
    local sprCtrl = VF.AttachSpringEffect and VF:AttachSpringEffect(f, { stripH = 112, count = 72, padX = 28, drainOnHide = true }) or nil
    f._sprCtrl = sprCtrl

    local function ResolveAutoSeason()
        if VF.db and VF.db.settings and VF.db.settings.showSeasonalEffects == false then
            return nil
        end
        if VF.IsNewYearActive and VF:IsNewYearActive() then return "newyear" end
        if VF.GetSpringMode and VF:GetSpringMode() then return "spring" end
        if not date then return nil end
        local t = date("*t")
        if not t then return nil end
        if t.month == 12 or t.month == 1 then return "winter" end
        return nil
    end

    f._activeSeasonKey = nil
    function Card:ApplySeasonEffect(overrideKey)
        if overrideKey ~= nil then
            VF._debugSeasonOverride = overrideKey
        end
        if VF.db and VF.db.settings and VF.db.settings.showSeasonalEffects == false then
            f._activeSeasonKey = nil
            BuildSeasonParticles(nil, true)
            if fwCtrl then fwCtrl:Stop() end
            if sprCtrl then sprCtrl:Stop() end
            return
        end
        local key = (VF.GetSeasonOverride and VF:GetSeasonOverride()) or VF._debugSeasonOverride
        if key == "off" then
            key = nil
        elseif not key or key == "auto" then
            key = ResolveAutoSeason()
        end
        f._activeSeasonKey = key
        f._lastSeasonW = math.floor((f:GetWidth() or LOCAL_WIDTH) + 0.5)
        if key == "newyear" then
            BuildSeasonParticles(nil, true)
            if sprCtrl then sprCtrl:Stop() end
            if fwCtrl then fwCtrl:Start() end
        elseif VF.GetSpringMode and VF:GetSpringMode() then
            BuildSeasonParticles(nil, true)
            if fwCtrl then fwCtrl:Stop() end
            if sprCtrl then sprCtrl:Start() end
        else
            if fwCtrl then fwCtrl:Stop() end
            if sprCtrl then sprCtrl:Stop() end
            BuildSeasonParticles(key, true)
        end
    end

    f:HookScript("OnShow", function(self)
        if not self._topLeftNormalized then
            self._topLeftNormalized = true
            local left, top, uiTop = self:GetLeft(), self:GetTop(), UIParent:GetTop()
            if left and top and uiTop then
                self:ClearAllPoints()
                self:SetPoint("TOPLEFT", UIParent, "TOPLEFT", left, top - uiTop)
            end
        end
        Card:ApplySeasonEffect()
    end)
    f:HookScript("OnHide", function()
        if fwCtrl then fwCtrl:Stop() end
        if sprCtrl then
            if sprCtrl.Drain then sprCtrl:Drain() else sprCtrl:Stop() end
        end
        for i = 1, #particles do
            if particles[i].ag then particles[i].ag:Stop() end
        end
        for i = 1, #sideParticles do
            if sideParticles[i].ag then sideParticles[i].ag:Stop() end
        end
    end)
    f:HookScript("OnSizeChanged", function(self, newW)
        if not self:IsShown() or not self._activeSeasonKey then return end
        local w = math.floor((newW or self:GetWidth() or LOCAL_WIDTH) + 0.5)
        if self._lastSeasonW and math.abs(w - self._lastSeasonW) <= 2 then
            return -- Height-only change (Local <-> All): keep snowdrift & mid-air flakes 100% untouched!
        end
        self._lastSeasonW = w
        BuildSeasonParticles(self._activeSeasonKey, false)
    end)

    -- Smooth GPU Fade-In & Fade-Out animations for Timetable Card
    local cFadeIn = f:CreateAnimationGroup()
    local cAIn = cFadeIn:CreateAnimation("Alpha")
    cAIn:SetFromAlpha(0); cAIn:SetToAlpha(1); cAIn:SetDuration(0.22); cAIn:SetSmoothing("OUT")
    cFadeIn:SetScript("OnFinished", function() f:SetAlpha(1) end)
    f.fadeInAnim = cFadeIn

    local cFadeOut = f:CreateAnimationGroup()
    local cAOut = cFadeOut:CreateAnimation("Alpha")
    cAOut:SetFromAlpha(1); cAOut:SetToAlpha(0); cAOut:SetDuration(0.22); cAOut:SetSmoothing("IN")
    cFadeOut:SetScript("OnPlay", function()
        if sprCtrl and sprCtrl.Drain then sprCtrl:Drain() end
    end)
    cFadeOut:SetScript("OnFinished", function() f:Hide(); f:SetAlpha(1) end)
    f.fadeOutAnim = cFadeOut

    f:Hide()
    VF:ApplyFontToHierarchy(f)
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
        local tierLabel = (d.tier == 1 and L["TIER_LOCAL"]) or (d.tier == 2 and L["TIER_TRUSTED"]) or L["TIER_PUBLIC"]
        local ageLabel, ageColor
        if d.ageSec >= 7200 then
            local hrs = math.max(2, math.floor(d.ageSec / 3600))
            ageLabel = string.format(L["AGE_VERY_OLD_FMT"] or "Rough (~%dh ago)", hrs)
            ageColor = "|cffF87171"
        elseif d.ageSec >= 2700 then
            ageLabel = string.format(L["AGE_STALE_FMT"], mins)
            ageColor = "|cffF6AD55"
        else
            ageLabel = (mins < 1 and L["AGE_JUST_NOW"]) or string.format(L["AGE_FRESH_FMT"], mins)
            ageColor = "|cff38D975"
        end
        GameTooltip:AddLine(string.format("%s%s|r  |cff94A3B8(%s)|r", ageColor, ageLabel, tierLabel))
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("|cffE5B842" .. (L["AGE_TIP_TITLE"] or "Measurement Age & Accuracy") .. "|r")
        if d.ageSec >= 7200 then
            GameTooltip:AddLine(L["AGE_TIP_VERY_OLD"] or "", 0.97, 0.44, 0.44, true)
        elseif d.ageSec >= 2700 then
            GameTooltip:AddLine(L["AGE_TIP_STALE"] or "", 0.96, 0.72, 0.40, true)
        else
            GameTooltip:AddLine(L["AGE_TIP_FRESH"] or "", 0.45, 0.90, 0.60, true)
        end
        GameTooltip:AddLine(L["AGE_TIP_TTL"] or "", 0.78, 0.84, 0.92, true)
    else
        GameTooltip:AddLine(L["AGE_TIP_UNTIMED"] or "", 0.72, 0.78, 0.86, true)
    end
    if d.serviceId and VF.NavBridge and VF.NavBridge:IsAvailable() then
        local _, provName = VF.NavBridge:GetProvider()
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(string.format(L["NAV_SHIFT_CLICK_TIP"] or "Shift-Click: Navigate to dock (%s)", provName or "Nav"), 0.40, 0.80, 1.0, false)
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
    row:SetScript("OnMouseUp", function(self, btn)
        if btn == "RightButton" then
            Card:Hide()
        elseif btn == "LeftButton" and IsShiftKeyDown and IsShiftKeyDown() and self._tipData and self._tipData.serviceId then
            if VF.NavBridge and VF.NavBridge:IsAvailable() then
                VF.NavBridge:NavigateToService(self._tipData.serviceId, self._tipData.side, self._tipData.to)
            end
        end
    end)
    row:SetBackdrop({
        bgFile   = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = GetCrispEdgeSize(row),
    })
    local tcRow = (VF.Theme and VF.Theme.GetColors and VF.Theme:GetColors()) or nil
    if tcRow and tcRow.rowBg then
        row:SetBackdropColor(tcRow.rowBg[1], tcRow.rowBg[2], tcRow.rowBg[3], math.max(0.60, tcRow.rowBg[4]))
    else
        row:SetBackdropColor(0.09, 0.12, 0.18, 0.85)
    end
    if tcRow and tcRow.border then
        row:SetBackdropBorderColor(tcRow.border[1], tcRow.border[2], tcRow.border[3], 0.45)
    else
        row:SetBackdropBorderColor(0.20, 0.25, 0.35, 0.65)
    end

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

    VF:ApplyFontToHierarchy(row)
    localRows[index] = row
    return row
end

local function GetOrCreateAllEntry(index)
    if allEntries[index] then return allEntries[index] end
    local row = CreateFrame("Frame", nil, cardFrame.allContent, "BackdropTemplate")
    row:SetSize(ALL_WIDTH - 26, ALL_ROW_H)
    row:EnableMouse(true)
    row:SetScript("OnEnter", ShowRowAgeTooltip)
    row:SetScript("OnLeave", HideRowAgeTooltip)
    row:SetScript("OnMouseUp", function(self, btn)
        if btn == "RightButton" then
            Card:Hide()
        elseif btn == "LeftButton" and IsShiftKeyDown and IsShiftKeyDown() and self._tipData and self._tipData.serviceId then
            if VF.NavBridge and VF.NavBridge:IsAvailable() then
                VF.NavBridge:NavigateToService(self._tipData.serviceId, self._tipData.side, self._tipData.to)
            end
        end
    end)
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()

    local starBtn = CreateFrame("Button", nil, row)
    starBtn:SetSize(16, 16)
    starBtn:SetPoint("LEFT", row, "LEFT", 4, 0)
    starBtn.ico = starBtn:CreateTexture(nil, "OVERLAY")
    starBtn.ico:SetSize(13, 13)
    starBtn.ico:SetPoint("CENTER")
    starBtn.ico:SetTexture(STAR_OUTLINE_TEX)
    starBtn:SetScript("OnClick", function(self)
        if not self._favKey then return end
        ToggleRouteFavorite(self._favKey)
        Card:Refresh()
    end)
    starBtn:SetScript("OnEnter", function(self)
        if not self._favKey then return end
        self.ico:SetVertexColor(1.0, 0.85, 0.30, 1.0)
    end)
    starBtn:SetScript("OnLeave", function(self)
        if not self._favKey then return end
        if IsRouteFavorite(self._favKey) then
            self.ico:SetVertexColor(0.98, 0.80, 0.25, 1.0)
        else
            self.ico:SetVertexColor(0.55, 0.62, 0.72, 0.65)
        end
    end)
    starBtn:Hide()
    row.starBtn = starBtn

    row.leftFS = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.leftFS:SetPoint("LEFT", row, "LEFT", 6, 0)
    row.leftFS:SetPoint("RIGHT", row, "RIGHT", -155, 0)
    row.leftFS:SetJustifyH("LEFT")
    row.leftFS:SetWordWrap(false)

    row.rightFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.rightFS:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    row.rightFS:SetJustifyH("RIGHT")

    VF:ApplyFontToHierarchy(row)
    allEntries[index] = row
    return row
end

local function RefreshAllMode(onlyFavorites)
    local L = VF.L
    for i = 1, #localRows do localRows[i]:Hide() end

    local transports = (VF.Data and VF.Data.Transports) or {}
    local tc = (VF.Theme and VF.Theme.GetColors and VF.Theme:GetColors()) or nil
    local hBg = (tc and tc.headerBg) or { 0.11, 0.14, 0.22, 0.90 }
    local rBg = (tc and tc.rowBg) or { 0.08, 0.10, 0.16, 0.72 }
    local idx = 0
    local y = 0

    for _, cat in ipairs(CATEGORIES) do
        local matchedDirs = {}
        for _, tr in ipairs(transports) do
            if cat.match(tr) then
                local dirs = { { tr = tr, side = "a", from = tr.a and tr.a[1] or "", to = tr.b and tr.b[1] or "" } }
                if not tr.oneWay and tr.b then
                    dirs[2] = { tr = tr, side = "b", from = tr.b[1] or "", to = tr.a and tr.a[1] or "" }
                end
                for _, d in ipairs(dirs) do
                    local favKey = tr.id .. ":" .. d.side
                    if (not onlyFavorites) or IsRouteFavorite(favKey) then
                        d.favKey = favKey
                        matchedDirs[#matchedDirs + 1] = d
                    end
                end
            end
        end
        if #matchedDirs > 0 then
            -- Category header row
            idx = idx + 1
            local hdr = GetOrCreateAllEntry(idx)
            hdr:ClearAllPoints()
            hdr:SetPoint("TOPLEFT", cardFrame.allContent, "TOPLEFT", 0, y)
            hdr:SetHeight(CAT_HDR_H)
            hdr.bg:SetColorTexture(
                math.min(1, hBg[1] + 0.02),
                math.min(1, hBg[2] + 0.02),
                math.min(1, hBg[3] + 0.03),
                0.92
            )
            hdr.starBtn._favKey = nil
            hdr.starBtn:Hide()
            hdr.leftFS:ClearAllPoints()
            hdr.leftFS:SetPoint("LEFT", hdr, "LEFT", 6, 0)
            hdr.leftFS:SetPoint("RIGHT", hdr, "RIGHT", -155, 0)
            hdr.leftFS:SetText(cat.color .. L[cat.labelKey] .. "|r")
            hdr.rightFS:SetText("")
            hdr._tipData = nil
            hdr:Show()
            y = y - CAT_HDR_H - 2

            for _, d in ipairs(matchedDirs) do
                local tr = d.tr
                idx = idx + 1
                local row = GetOrCreateAllEntry(idx)
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", cardFrame.allContent, "TOPLEFT", 0, y)
                row:SetHeight(ALL_ROW_H)
                row.bg:SetColorTexture(rBg[1], rBg[2], rBg[3], (idx % 2 == 0) and 0.72 or 0.45)

                local isFav = IsRouteFavorite(d.favKey)
                row.starBtn._favKey = d.favKey
                if isFav then
                    row.starBtn.ico:SetTexture(STAR_FILLED_TEX)
                    row.starBtn.ico:SetVertexColor(0.98, 0.80, 0.25, 1.0)
                else
                    row.starBtn.ico:SetTexture(STAR_OUTLINE_TEX)
                    row.starBtn.ico:SetVertexColor(0.55, 0.62, 0.72, 0.65)
                end
                row.starBtn:Show()
                row.leftFS:ClearAllPoints()
                row.leftFS:SetPoint("LEFT", row, "LEFT", 23, 0)
                row.leftFS:SetPoint("RIGHT", row, "RIGHT", -155, 0)

                local isOnBoard = VF.Transit and (VF.Transit.activeRideServiceId == tr.id)
                local arrSec, depSec, isTimed, tier, bestRouteId, ageSec = VF.Transit:GetNextArrival(tr.id, d.side)
                row._tipData = {
                    title     = string.format("%s %s %s", d.from, VF.ARROW_ICON_GOLD, d.to),
                    isTimed   = isTimed,
                    ageSec    = ageSec,
                    tier      = tier,
                    serviceId = tr.id,
                    side      = d.side,
                    to        = d.to,
                }

                local trackTag = ""
                if tr.kind == "tram" and isTimed and bestRouteId then
                    local tLabel = (bestRouteId == "tram-176080") and L["TRACK_1_PAREN"] or L["TRACK_2_PAREN"]
                    local _, _, _, aHex = GetAccentRGB()
                    trackTag = " |cff" .. aHex .. strtrim(tLabel) .. "|r"
                end
                row.leftFS:SetText(string.format("|cffE2E8F0%s|r %s |cffFFFFFF%s|r%s", d.from, VF.ARROW_ICON, d.to, trackTag))

                if isOnBoard then
                    row.rightFS:SetText("|cff66CCFF" .. L["STATUS_ONBOARD"] .. "|r")
                elseif isTimed and arrSec ~= nil then
                    local ageTag = ""
                    if ageSec and ageSec >= 7200 then
                        ageTag = " |cffF87171(" .. math.max(2, math.floor(ageSec / 3600)) .. "h)|r"
                    elseif ageSec and ageSec >= 2700 then
                        ageTag = " |cffF6AD55(" .. math.floor(ageSec / 60) .. "m)|r"
                    end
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
            y = y - 6
        end
    end

    for i = idx + 1, #allEntries do allEntries[i]:Hide() end

    if onlyFavorites and idx == 0 then
        cardFrame.allScroll:Hide()
        cardFrame.emptyText:SetText(L["TIMETABLE_FAV_EMPTY"] or "No favorite routes yet.\nOpen the All tab and click the star next to any route.")
        cardFrame.emptyText:Show()
        cardFrame:SetSize(ALL_WIDTH, 125)
        return
    end

    cardFrame.emptyText:Hide()
    cardFrame.allScroll:Show()
    cardFrame.allContent:SetHeight(math.max(100, -y + 8))
    if onlyFavorites then
        cardFrame:SetSize(ALL_WIDTH, math.min(470, math.max(140, ((VF.Theme and VF.Theme:GetFrameStyle() == "blizzard") and 46 or 36) + (-y) + 28)))
    else
        cardFrame:SetSize(ALL_WIDTH, 470)
    end
    if cardFrame.allScroll and cardFrame.allScroll._updateScrollbar then
        cardFrame.allScroll._updateScrollbar()
    end
end

function Card:Refresh()
    if not cardFrame or not cardFrame:IsShown() then return end
    UpdateModeButtons()

    local shardFrame = rawget(_G, "ShardTransferImminentFrame")
    if type(shardFrame) == "table" and shardFrame.IsShown and shardFrame:IsShown() then
        local refText = nil
        local shardFS = rawget(_G, "ShardTransferImminentFrameText")
        if type(shardFS) == "table" and shardFS.GetText then
            local okT, txt = pcall(shardFS.GetText, shardFS)
            if okT and type(txt) == "string" and txt ~= "" then
                refText = string.match(txt, "^([^\r\n]+)") or txt
            end
        end
        local warn = VF.L["WORLD_REFRESH_WARN"] or "Ships may be delayed until World Refresh finishes"
        if refText and #refText <= 28 then
            cardFrame.hintText:SetText("|cffF6AD55" .. refText .. " — " .. warn .. "|r")
        else
            cardFrame.hintText:SetText("|cffF6AD55" .. warn .. "|r")
        end
    else
        cardFrame.hintText:SetText(VF.L["TIMETABLE_HINT"])
    end

    if currentMode == "all" then
        RefreshAllMode(false)
        return
    elseif currentMode == "fav" then
        RefreshAllMode(true)
        return
    end

    cardFrame.allScroll:Hide()
    cardFrame:SetWidth(LOCAL_WIDTH)

    local list = (VF.Transit and VF.Transit:GetLocalCityTransports()) or {}
    local L = VF.L

    for i = 1, #localRows do localRows[i]:Hide() end

    if #list == 0 then
        cardFrame.emptyText:SetText(L["TIMETABLE_EMPTY"])
        cardFrame.emptyText:Show()
        cardFrame:SetHeight(115)
        return
    end
    cardFrame.emptyText:Hide()

    local isBlizz = (VF.Theme and VF.Theme:GetFrameStyle() == "blizzard")
    local rowPadX = isBlizz and 11 or 8
    local yOffset = isBlizz and -41 or -36
    local tcLocal = (VF.Theme and VF.Theme.GetColors and VF.Theme:GetColors()) or nil
    for i, item in ipairs(list) do
        local row = GetOrCreateLocalRow(i)
        row:ClearAllPoints()
        row:SetWidth(LOCAL_WIDTH - rowPadX * 2)
        row:SetPoint("TOPLEFT", cardFrame, "TOPLEFT", rowPadX, yOffset)
        if tcLocal and tcLocal.rowBg then
            row:SetBackdropColor(tcLocal.rowBg[1], tcLocal.rowBg[2], tcLocal.rowBg[3], math.max(0.60, tcLocal.rowBg[4]))
        else
            row:SetBackdropColor(0.09, 0.12, 0.18, 0.85)
        end
        if tcLocal and tcLocal.border then
            row:SetBackdropBorderColor(tcLocal.border[1], tcLocal.border[2], tcLocal.border[3], 0.45)
        else
            row:SetBackdropBorderColor(0.20, 0.25, 0.35, 0.65)
        end
        yOffset = yOffset - ROW_HEIGHT

        local kindLabel = (item.kind == "zeppelin" and L["KIND_ZEPPELIN"])
            or (item.kind == "airship" and L["KIND_AIRSHIP"])
            or (item.kind == "tram" and L["KIND_TRAM"]) or L["KIND_BOAT"]
        local trackTag = ""
        local _, _, _, aHex = GetAccentRGB()
        if item.kind == "tram" and item.isTimed and item.bestRouteId then
            local tLabel = (item.bestRouteId == "tram-176080") and L["TRACK_1_PAREN"] or L["TRACK_2_PAREN"]
            trackTag = " |cff" .. aHex .. strtrim(tLabel) .. "|r"
        end
        row.routeTitle:SetText(string.format("|cff%s%s|r %s |cffFFFFFF%s|r%s", aHex, kindLabel, VF.ARROW_ICON, item.to or "", trackTag))
        row._tipData = {
            title     = string.format("%s %s %s", item.from or kindLabel, VF.ARROW_ICON_GOLD, item.to or ""),
            isTimed   = item.isTimed,
            ageSec    = item.ageSec,
            tier      = item.trustTier or item.tier,
            serviceId = item.id,
            side      = item.side,
            to        = item.to,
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

    cardFrame:SetHeight((isBlizz and 41 or 36) + (#list * ROW_HEIGHT) + (isBlizz and 27 or 22))
end

function Card:ShowMode(mode)
    local prevMode = currentMode
    if mode == "all" or mode == "fav" then
        currentMode = mode
    else
        currentMode = "local"
    end
    local f = CreateCardFrame()
    local wasHiddenOrFading = (not f:IsShown()) or (f.fadeOutAnim and f.fadeOutAnim:IsPlaying())
    if f.fadeOutAnim and f.fadeOutAnim:IsPlaying() then
        f.fadeOutAnim:Stop()
    end
    if wasHiddenOrFading then
        f:SetAlpha(0)
        f:Show()
        if f.fadeInAnim then f.fadeInAnim:Play() else f:SetAlpha(1) end
        Card:ApplySeasonEffect()
    else
        f:SetAlpha(1)
        f:Show()
    end
    self:Refresh()
    if (not wasHiddenOrFading) and prevMode ~= currentMode and f._sprCtrl and f._sprCtrl.FlutterBats then
        f._sprCtrl:FlutterBats()
    end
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
    if not cardFrame or not cardFrame:IsShown() then return end
    if cardFrame.fadeOutAnim and cardFrame.fadeOutAnim:IsPlaying() then return end
    if cardFrame.fadeInAnim and cardFrame.fadeInAnim:IsPlaying() then
        cardFrame.fadeInAnim:Stop()
    end
    if cardFrame.fadeOutAnim then
        cardFrame.fadeOutAnim:Play()
    else
        cardFrame:Hide()
    end
end

function Card:Toggle(mode)
    local isVis = cardFrame and cardFrame:IsShown() and not (cardFrame.fadeOutAnim and cardFrame.fadeOutAnim:IsPlaying())
    if isVis and (not mode or mode == currentMode) then
        self:Hide()
    else
        self:ShowMode(mode or currentMode)
    end
end

function Card:ResetPosition()
    if cardFrame then
        cardFrame:ClearAllPoints()
        cardFrame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 80, -180)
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
        if IsShiftKeyDown and IsShiftKeyDown() then
            Card:Toggle("fav")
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
        GameTooltip:AddLine("|cffF6AD55" .. (L["BTN_SHIFT_FAV"] or "Shift-Click: Favorites") .. "|r")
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
local langDropdownButtons = {}
local allDropdownMenus = {}

local function CloseAllDropdownMenus(exceptMenu)
    for _, m in ipairs(allDropdownMenus) do
        if m and m ~= exceptMenu and m:IsShown() then
            m:Hide()
        end
    end
end

local CLIENT_LOC = (GetLocale and GetLocale()) or "enUS"
local LANGUAGE_OPTIONS = {
    { code = "AUTO", labelKey = "SET_LANG_AUTO" },
    { code = "enUS", label = "English" },
    { code = "huHU", label = "Magyar" },
    { code = "deDE", label = "Deutsch" },
    { code = "frFR", label = "Français" },
    { code = "esES", label = "Español" },
    { code = "itIT", label = "Italiano" },
    { code = "ptBR", label = "Português (BR)" },
    { code = "ruRU", label = (CLIENT_LOC == "ruRU") and "Русский" or "Russian (RU)" },
    { code = "koKR", label = (CLIENT_LOC == "koKR") and "한국어" or "Korean (KR)" },
    { code = "zhCN", label = (CLIENT_LOC == "zhCN") and "简体中文" or "Chinese (Simplified)" },
    { code = "zhTW", label = (CLIENT_LOC == "zhTW") and "繁體中文" or "Chinese (Traditional)" },
}

local function GetLanguageDisplayLabel(code)
    local L = VF.L
    for _, opt in ipairs(LANGUAGE_OPTIONS) do
        if opt.code == code then
            return opt.label or (opt.labelKey and L[opt.labelKey]) or code
        end
    end
    return L["SET_LANG_AUTO"] or "Auto (Game Client)"
end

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
            { key = "showFavoritesHUD",     labelKey = "SET_FAV_HUD",        tipKey = "SET_FAV_HUD_TIP",        default = false,
              onChange = function() if VF.FavoritesHUD and VF.FavoritesHUD.Refresh then VF.FavoritesHUD:Refresh() end end },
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
        titleKey = "SET_SEC_INTEGRATIONS",
        items = {
            { key = "useQuartzBars",        labelKey = "SET_QUARTZ_BARS",     tipKey = "SET_QUARTZ_BARS_TIP",     default = true,
              onChange = function(v) if not v and VF.QuartzBridge then VF.QuartzBridge:ClearAll() end end },
            { key = "skinElvUI",            labelKey = "SET_ELVUI_SKIN",      tipKey = "SET_ELVUI_SKIN_TIP",      default = true,
              onChange = function(v) if v and VF.ElvUISkin and VF.ElvUISkin.ApplyAll then VF.ElvUISkin:ApplyAll() end end },
            { key = "enableInFlightCompat", labelKey = "SET_INFLIGHT_COMPAT", tipKey = "SET_INFLIGHT_COMPAT_TIP", default = true },
            { key = "enableNavClick",       labelKey = "SET_NAV_CLICK",       tipKey = "SET_NAV_CLICK_TIP",       default = true },
        },
    },
    {
        col = 2,
        titleKey = "SET_SEC_SYNC",
        isDangerZone = true,
        warnKey = "SET_SYNC_WARN_INLINE",
        items = {
            { key = "enableP2PSync",          labelKey = "SET_P2P_SYNC",         tipKey = "SET_P2P_SYNC_TIP",         confirmDisableKey = "SET_SYNC_CONFIRM_P2P",     default = true },
            { key = "enablePublicYellSync",   labelKey = "SET_PUBLIC_YELL_SYNC", tipKey = "SET_PUBLIC_YELL_SYNC_TIP", confirmDisableKey = "SET_SYNC_CONFIRM_YELL",    default = true },
            { key = "enableWhisperDiscovery", labelKey = "SET_WHISPER_SYNC",     tipKey = "SET_WHISPER_SYNC_TIP",     confirmDisableKey = "SET_SYNC_CONFIRM_WHISPER", default = true },
            { key = "enableExternalHarvest",  labelKey = "SET_EXTERNAL_HARVEST", tipKey = "SET_EXTERNAL_HARVEST_TIP", confirmDisableKey = "SET_SYNC_CONFIRM_EXT",     default = true },
        },
    },
}

local SEASONAL_EFFECTS_DEF = {
    key = "showSeasonalEffects",
    labelKey = "SET_SEASONAL_SNOW",
    tipKey = "SET_SEASONAL_SNOW_TIP",
    default = true,
    onChange = function()
        if VF.TimetableCard and VF.TimetableCard.ApplySeasonEffect then VF.TimetableCard:ApplySeasonEffect() end
        if _G.VoyagerForeverTimerBar and _G.VoyagerForeverTimerBar._refreshBarSnow then _G.VoyagerForeverTimerBar._refreshBarSnow(true) end
    end,
}

local function GetSettingValue(def)
    local s = VF.db and VF.db.settings
    if s and s[def.key] ~= nil then
        return s[def.key] and true or false
    end
    return def.default ~= false
end

local soundDropdownButtons = {}
local seasonDropdownButtons = {}
local leadTimeSliders = {}

local SEASON_THEME_OPTIONS = {
    { key = "auto",        labelKey = "THEME_AUTO" },
    { key = "winter",      labelKey = "THEME_WINTER" },
    { key = "newyear",     labelKey = "THEME_NEWYEAR" },
    { key = "spring",      labelKey = "THEME_SPRING" },
    { key = "springday",   labelKey = "THEME_SPRING_DAY" },
    { key = "springnight", labelKey = "THEME_SPRING_NIGHT" },
    { key = "summer",      labelKey = "THEME_SUMMER" },
    { key = "summerday",   labelKey = "THEME_SUMMER_DAY" },
    { key = "summernight", labelKey = "THEME_SUMMER_NIGHT" },
    { key = "autumn",      labelKey = "THEME_AUTUMN" },
    { key = "autumnday",   labelKey = "THEME_AUTUMN_DAY" },
    { key = "autumnnight", labelKey = "THEME_AUTUMN_NIGHT" },
    { key = "halloween",   labelKey = "THEME_HALLOWEEN" },
}

local function GetSeasonThemeDisplayLabel(key)
    local L = VF.L
    for _, opt in ipairs(SEASON_THEME_OPTIONS) do
        if opt.key == key then
            return L[opt.labelKey] or key
        end
    end
    return L["THEME_AUTO"] or "Automatic (Current Season)"
end

local function GetArrivalSoundDisplayLabel(key)
    local L = VF.L
    local list = VF.ARRIVAL_SOUNDS or {}
    for _, opt in ipairs(list) do
        if opt.key == key then
            return opt.label or (opt.labelKey and L[opt.labelKey]) or key
        end
    end
    return L["SND_OFF"] or "Off"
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
    do
        local sVal = GetSettingValue(SEASONAL_EFFECTS_DEF)
        if settingsChecks[SEASONAL_EFFECTS_DEF.key] then
            settingsChecks[SEASONAL_EFFECTS_DEF.key]:SetChecked(sVal)
        end
        if blizzSettingsChecks[SEASONAL_EFFECTS_DEF.key] then
            blizzSettingsChecks[SEASONAL_EFFECTS_DEF.key]:SetChecked(sVal)
        end
    end
    local curLang = (VF.GetLocale and VF:GetLocale()) or "AUTO"
    local langText = GetLanguageDisplayLabel(curLang)
    for _, btn in ipairs(langDropdownButtons) do
        if btn and btn.valText then
            btn.valText:SetText(langText)
        end
    end
    for _, btn in ipairs(soundDropdownButtons) do
        if btn and btn.valText and btn._settingKey then
            local raw = VF.db and VF.db.settings and VF.db.settings[btn._settingKey]
            local cur = (type(raw) == "string" and raw) or (raw == true and "alarm_3") or btn._defaultKey or "off"
            btn.valText:SetText(GetArrivalSoundDisplayLabel(cur))
        end
    end
    local seasonalEnabled = not (VF.db and VF.db.settings and VF.db.settings.showSeasonalEffects == false)
    local curTheme = (VF.db and VF.db.settings and type(VF.db.settings.seasonalThemeOverride) == "string" and VF.db.settings.seasonalThemeOverride) or "auto"
    local themeText = GetSeasonThemeDisplayLabel(curTheme)
    for _, btn in ipairs(seasonDropdownButtons) do
        if btn and btn.valText then
            btn.valText:SetText(themeText)
            btn:SetAlpha(seasonalEnabled and 1.0 or 0.45)
        end
    end
    local leadSec = (VF.db and VF.db.settings and tonumber(VF.db.settings.departureSoundLeadSec)) or 20
    leadSec = math.max(0, math.min(60, math.floor(leadSec + 0.5)))
    for _, sl in ipairs(leadTimeSliders) do
        if sl and sl.SetValue then
            sl._syncing = true
            sl:SetValue(leadSec)
            sl._syncing = false
            if sl.valFS then sl.valFS:SetText(leadSec .. "s") end
        end
    end
end

local function CreateLanguageDropdown(parent, width)
    local L = VF.L
    local btn = CreateFrame("Button", nil, parent, "BackdropTemplate")
    btn:SetSize(width or 178, 24)
    btn:SetBackdrop({
        bgFile   = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = GetCrispEdgeSize(btn),
    })
    btn:SetBackdropColor(0.09, 0.12, 0.19, 0.96)
    btn:SetBackdropBorderColor(0.45, 0.52, 0.65, 0.85)

    local valText = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    valText:SetPoint("LEFT", btn, "LEFT", 8, 0)
    valText:SetPoint("RIGHT", btn, "RIGHT", -20, 0)
    valText:SetJustifyH("LEFT")
    valText:SetWordWrap(false)
    valText:SetText(GetLanguageDisplayLabel((VF.GetLocale and VF:GetLocale()) or "AUTO"))
    btn.valText = valText

    local arrow = btn:CreateTexture(nil, "OVERLAY")
    arrow:SetSize(11, 11)
    arrow:SetPoint("RIGHT", btn, "RIGHT", -6, 0)
    arrow:SetTexture(CARET_DOWN_TEX)
    TrackAccentVertex(arrow, 0.95)

    local menu = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    menu:SetPoint("TOPLEFT", btn, "BOTTOMLEFT", 0, -2)
    menu:SetSize(width or 178, #LANGUAGE_OPTIONS * 20 + 8)
    menu:SetFrameStrata("TOOLTIP")
    menu:SetClampedToScreen(true)
    menu:SetBackdrop({
        bgFile   = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = GetCrispEdgeSize(menu),
    })
    menu:SetBackdropColor(0.06, 0.08, 0.13, 0.98)
    TrackAccentBorder(menu, 0.85)
    menu:Hide()
    btn:HookScript("OnHide", function() menu:Hide() end)

    for i, opt in ipairs(LANGUAGE_OPTIONS) do
        local item = CreateFrame("Button", nil, menu)
        item:SetSize((width or 178) - 4, 20)
        item:SetPoint("TOPLEFT", menu, "TOPLEFT", 2, -4 - (i - 1) * 20)
        local hl = item:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        TrackAccentTex(hl, 0.22)
        local txt = item:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        txt:SetPoint("LEFT", item, "LEFT", 6, 0)
        txt:SetText(opt.label or (opt.labelKey and L[opt.labelKey]) or opt.code)
        item:SetScript("OnClick", function()
            menu:Hide()
            local prev = (VF.GetLocale and VF:GetLocale()) or "AUTO"
            if opt.code ~= prev then
                if VF.SetLocale then VF:SetLocale(opt.code) end
                SyncAllSettingCheckboxes()
                if StaticPopupDialogs and StaticPopup_Show then
                    StaticPopupDialogs["VOYAGER_LANG_RELOAD"] = {
                        text = VF.L["SET_LANG_RELOAD_MSG"] or "Interface language changed. Reload UI now?",
                        button1 = VF.L["BTN_RELOAD_UI"] or "Reload UI",
                        button2 = VF.L["BTN_LATER"] or "Later",
                        OnAccept = function()
                            if ReloadUI then ReloadUI() end
                        end,
                        timeout = 0,
                        whileDead = true,
                        hideOnEscape = true,
                        preferredIndex = 3,
                    }
                    StaticPopup_Show("VOYAGER_LANG_RELOAD")
                end
            end
        end)
    end

    allDropdownMenus[#allDropdownMenus + 1] = menu
    btn:SetScript("OnClick", function()
        if menu:IsShown() then
            menu:Hide()
        else
            CloseAllDropdownMenus(menu)
            menu:Show()
        end
    end)
    parent:HookScript("OnHide", function() menu:Hide() end)

    langDropdownButtons[#langDropdownButtons + 1] = btn
    return btn
end

local function CreateSoundDropdown(parent, width, settingKey, defaultKey, titleKey, tipKey)
    local L = VF.L
    local list = VF.ARRIVAL_SOUNDS or {}
    local btn = CreateFrame("Button", nil, parent, "BackdropTemplate")
    btn:SetSize(width or 165, 24)
    btn._settingKey = settingKey
    btn._defaultKey = defaultKey
    btn:SetBackdrop({
        bgFile   = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = GetCrispEdgeSize(btn),
    })
    btn:SetBackdropColor(0.09, 0.12, 0.19, 0.96)
    btn:SetBackdropBorderColor(0.45, 0.52, 0.65, 0.85)

    local rawSnd = VF.db and VF.db.settings and VF.db.settings[settingKey]
    local curSnd = (type(rawSnd) == "string" and rawSnd) or (rawSnd == true and "alarm_3") or defaultKey
    local valText = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    valText:SetPoint("LEFT", btn, "LEFT", 8, 0)
    valText:SetPoint("RIGHT", btn, "RIGHT", -20, 0)
    valText:SetJustifyH("LEFT")
    valText:SetWordWrap(false)
    valText:SetText(GetArrivalSoundDisplayLabel(curSnd))
    btn.valText = valText

    local arrow = btn:CreateTexture(nil, "OVERLAY")
    arrow:SetSize(11, 11)
    arrow:SetPoint("RIGHT", btn, "RIGHT", -6, 0)
    arrow:SetTexture(CARET_DOWN_TEX)
    TrackAccentVertex(arrow, 0.95)

    local menu = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    menu:SetPoint("TOPLEFT", btn, "BOTTOMLEFT", 0, -2)
    menu:SetSize(width or 165, #list * 20 + 8)
    menu:SetFrameStrata("TOOLTIP")
    menu:SetClampedToScreen(true)
    menu:SetBackdrop({
        bgFile   = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = GetCrispEdgeSize(menu),
    })
    menu:SetBackdropColor(0.06, 0.08, 0.13, 0.98)
    TrackAccentBorder(menu, 0.85)
    menu:Hide()
    btn:HookScript("OnHide", function() menu:Hide() end)

    for i, opt in ipairs(list) do
        local item = CreateFrame("Button", nil, menu)
        item:SetSize((width or 165) - 4, 20)
        item:SetPoint("TOPLEFT", menu, "TOPLEFT", 2, -4 - (i - 1) * 20)
        local hl = item:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        TrackAccentTex(hl, 0.22)
        local txt = item:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        txt:SetPoint("LEFT", item, "LEFT", 6, 0)
        txt:SetText(opt.label or (opt.labelKey and L[opt.labelKey]) or opt.key)
        item:SetScript("OnClick", function()
            menu:Hide()
            if VF.db and VF.db.settings then
                VF.db.settings[settingKey] = opt.key
            end
            SyncAllSettingCheckboxes()
            if opt.key ~= "off" and VF.PlayArrivalSound then
                VF:PlayArrivalSound(opt.key)
            end
        end)
    end

    allDropdownMenus[#allDropdownMenus + 1] = menu
    btn:SetScript("OnClick", function()
        if menu:IsShown() then
            menu:Hide()
        else
            CloseAllDropdownMenus(menu)
            menu:Show()
        end
    end)
    btn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("|cffE5B842" .. (L[titleKey] or settingKey) .. "|r")
        GameTooltip:AddLine(L[tipKey] or "", 0.85, 0.90, 0.95, true)
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    parent:HookScript("OnHide", function() menu:Hide() end)

    soundDropdownButtons[#soundDropdownButtons + 1] = btn
    return btn
end

local function CreateSeasonThemeDropdown(parent, width)
    local L = VF.L
    local w = width or 225
    local btn = CreateFrame("Button", nil, parent, "BackdropTemplate")
    btn:SetSize(w, 24)
    btn:SetBackdrop({
        bgFile   = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = GetCrispEdgeSize(btn),
    })
    btn:SetBackdropColor(0.09, 0.12, 0.19, 0.96)
    btn:SetBackdropBorderColor(0.45, 0.52, 0.65, 0.85)

    local curTheme = (VF.db and VF.db.settings and type(VF.db.settings.seasonalThemeOverride) == "string" and VF.db.settings.seasonalThemeOverride) or "auto"
    local valText = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    valText:SetPoint("LEFT", btn, "LEFT", 8, 0)
    valText:SetPoint("RIGHT", btn, "RIGHT", -20, 0)
    valText:SetJustifyH("LEFT")
    valText:SetWordWrap(false)
    valText:SetText(GetSeasonThemeDisplayLabel(curTheme))
    btn.valText = valText

    local arrow = btn:CreateTexture(nil, "OVERLAY")
    arrow:SetSize(11, 11)
    arrow:SetPoint("RIGHT", btn, "RIGHT", -6, 0)
    arrow:SetTexture(CARET_DOWN_TEX)
    TrackAccentVertex(arrow, 0.95)

    local menu = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    menu:SetPoint("BOTTOMLEFT", btn, "TOPLEFT", 0, 2)
    menu:SetSize(w, #SEASON_THEME_OPTIONS * 20 + 8)
    menu:SetFrameStrata("TOOLTIP")
    menu:SetClampedToScreen(true)
    menu:SetBackdrop({
        bgFile   = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = GetCrispEdgeSize(menu),
    })
    menu:SetBackdropColor(0.06, 0.08, 0.13, 0.98)
    TrackAccentBorder(menu, 0.85)
    menu:Hide()
    btn:HookScript("OnHide", function() menu:Hide() end)

    for i, opt in ipairs(SEASON_THEME_OPTIONS) do
        local item = CreateFrame("Button", nil, menu)
        item:SetSize(w - 4, 20)
        item:SetPoint("TOPLEFT", menu, "TOPLEFT", 2, -4 - (i - 1) * 20)
        local hl = item:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        TrackAccentTex(hl, 0.22)
        local txt = item:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        txt:SetPoint("LEFT", item, "LEFT", 6, 0)
        txt:SetPoint("RIGHT", item, "RIGHT", -4, 0)
        txt:SetJustifyH("LEFT")
        txt:SetWordWrap(false)
        txt:SetText(L[opt.labelKey] or opt.key)
        item:SetScript("OnClick", function()
            menu:Hide()
            VF._debugSeasonOverride = nil
            if VF.db and VF.db.settings then
                VF.db.settings.seasonalThemeOverride = opt.key
            end
            SyncAllSettingCheckboxes()
            if VF.TimetableCard and VF.TimetableCard.ApplySeasonEffect then
                VF.TimetableCard:ApplySeasonEffect()
            end
            if _G.VoyagerForeverTimerBar and _G.VoyagerForeverTimerBar._refreshBarSnow and _G.VoyagerForeverTimerBar:IsShown() then
                _G.VoyagerForeverTimerBar._refreshBarSnow(true)
            end
        end)
    end

    allDropdownMenus[#allDropdownMenus + 1] = menu
    btn:SetScript("OnClick", function()
        if menu:IsShown() then
            menu:Hide()
        else
            CloseAllDropdownMenus(menu)
            menu:Show()
        end
    end)
    btn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("|cffE5B842" .. (L["SET_SEASONAL_THEME"] or "Seasonal Theme") .. "|r")
        GameTooltip:AddLine(L["SET_SEASONAL_THEME_TIP"] or "", 0.85, 0.90, 0.95, true)
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    parent:HookScript("OnHide", function() menu:Hide() end)

    seasonDropdownButtons[#seasonDropdownButtons + 1] = btn
    return btn
end

local function CreateDepartureLeadSlider(parent, width)
    local L = VF.L
    local wrap = CreateFrame("Frame", nil, parent)
    wrap:SetSize((width or 120) + 34, 24)

    local sl = CreateFrame("Slider", nil, wrap, "BackdropTemplate")
    sl:SetOrientation("HORIZONTAL")
    sl:SetSize(width or 120, 12)
    sl:SetPoint("LEFT", wrap, "LEFT", 0, 0)
    sl:SetMinMaxValues(0, 60)
    sl:SetValueStep(1)
    if sl.SetObeyStepOnDrag then sl:SetObeyStepOnDrag(true) end
    sl:SetBackdrop({
        bgFile   = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = GetCrispEdgeSize(sl),
    })
    sl:SetBackdropColor(0.09, 0.12, 0.19, 0.96)
    sl:SetBackdropBorderColor(0.45, 0.52, 0.65, 0.85)

    local thumb = sl:CreateTexture(nil, "OVERLAY")
    thumb:SetSize(10, 16)
    TrackAccentTex(thumb, 0.95)
    sl:SetThumbTexture(thumb)

    local valFS = wrap:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    valFS:SetPoint("LEFT", sl, "RIGHT", 6, 0)
    valFS:SetWidth(28)
    valFS:SetJustifyH("LEFT")
    sl.valFS = valFS

    local cur = (VF.db and VF.db.settings and tonumber(VF.db.settings.departureSoundLeadSec)) or 20
    cur = math.max(0, math.min(60, math.floor(cur + 0.5)))
    sl._syncing = true
    sl:SetValue(cur)
    sl._syncing = false
    valFS:SetText(cur .. "s")

    sl:SetScript("OnValueChanged", function(self, val)
        local v = math.max(0, math.min(60, math.floor((val or 20) + 0.5)))
        if self.valFS then self.valFS:SetText(v .. "s") end
        if self._syncing then return end
        if VF.db and VF.db.settings then
            VF.db.settings.departureSoundLeadSec = v
        end
        SyncAllSettingCheckboxes()
    end)
    sl:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("|cffE5B842" .. (L["SET_DEPART_LEAD"] or "Alert Lead Time") .. "|r")
        GameTooltip:AddLine(L["SET_DEPART_LEAD_TIP"] or "Seconds before departure when the warning sound plays (0s-60s, default 20s).", 0.85, 0.90, 0.95, true)
        GameTooltip:Show()
    end)
    sl:SetScript("OnLeave", function() GameTooltip:Hide() end)

    leadTimeSliders[#leadTimeSliders + 1] = sl
    return wrap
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
    if VF.db then VF.db.cardPos = nil; VF.db.barPos = nil; VF.db.favHudPos = nil; VF.db.minimapAngle = 210 end
    Card:ResetPosition()
    if VF.TimerBar and VF.TimerBar.ResetPosition then VF.TimerBar:ResetPosition() end
    if VF.FavoritesHUD and VF.FavoritesHUD.ResetPosition then VF.FavoritesHUD:ResetPosition() end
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
            local dzH = 26 + (#sec.items * rowH) + (sec.warnKey and 40 or 8)
            local dzBg = CreateFrame("Frame", nil, parent, "BackdropTemplate")
            dzBg:SetPoint("TOPLEFT", parent, "TOPLEFT", x - 6, secStartY + 4)
            dzBg:SetSize(colW + 12, dzH)
            dzBg:SetBackdrop({
                bgFile   = "Interface\\Buttons\\WHITE8x8",
                edgeFile = "Interface\\Buttons\\WHITE8x8",
                edgeSize = GetCrispEdgeSize(dzBg),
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
            local tKey = sec.titleKey
            TrackAccentText(secTitle, function(h) return "|cff" .. h .. string.upper(L[tKey] or "") .. "|r" end)
        end

        local secLine = parent:CreateTexture(nil, "ARTWORK")
        secLine:SetHeight(1)
        secLine:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y - 16)
        secLine:SetWidth(colW)
        if sec.isDangerZone then
            secLine:SetColorTexture(0.90, 0.30, 0.30, 0.45)
        else
            TrackAccentTex(secLine, 0.55)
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
            lbl:SetWordWrap(true)
            if lbl.SetMaxLines then lbl:SetMaxLines(2) end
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

local function PopulateSeasonalSection(parent, checkMap, topY, leftX, totalW, cbSize, labelFont, lblFontObj)
    local L = VF.L
    local def = SEASONAL_EFFECTS_DEF
    local y = topY

    local secTitle = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    secTitle:SetPoint("TOPLEFT", parent, "TOPLEFT", leftX, y)
    TrackAccentText(secTitle, function(h) return "|cff" .. h .. string.upper(L[def.labelKey] or "SEASONAL UI DECORATIONS") .. "|r" end)

    local secLine = parent:CreateTexture(nil, "ARTWORK")
    secLine:SetHeight(1)
    secLine:SetPoint("TOPLEFT", parent, "TOPLEFT", leftX, y - 16)
    secLine:SetWidth(totalW)
    TrackAccentTex(secLine, 0.55)

    local rowY = y - 24

    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(cbSize, cbSize)
    cb:SetPoint("TOPLEFT", parent, "TOPLEFT", leftX, rowY)

    local lbl = parent:CreateFontString(nil, "OVERLAY", labelFont)
    lbl:SetPoint("LEFT", cb, "RIGHT", 4, 0)
    lbl:SetWidth(240)
    lbl:SetJustifyH("LEFT")
    lbl:SetWordWrap(true)
    if lbl.SetMaxLines then lbl:SetMaxLines(2) end
    lbl:SetText(L[def.labelKey] or def.key)

    local hit = CreateFrame("Button", nil, parent)
    hit:SetPoint("LEFT", cb, "RIGHT", 0, 0)
    hit:SetSize(244, cbSize)
    hit:SetScript("OnClick", function() cb:Click() end)
    cb:SetScript("OnClick", function(self)
        ApplySettingToggle(def, self:GetChecked() and true or false)
    end)
    AttachSettingTooltip(cb, def)
    AttachSettingTooltip(hit, def)
    checkMap[def.key] = cb

    local ddW = 192
    local themeDD = CreateSeasonThemeDropdown(parent, ddW)
    themeDD:SetPoint("TOPRIGHT", parent, "TOPLEFT", leftX + totalW, rowY)

    local themeLbl = parent:CreateFontString(nil, "OVERLAY", lblFontObj or "GameFontNormalSmall")
    themeLbl:SetPoint("RIGHT", themeDD, "LEFT", -8, 0)
    TrackAccentText(themeLbl, function(h) return "|cff" .. h .. (L["SET_SEASONAL_THEME"] or "Seasonal Theme") .. ":|r" end)

    return rowY - 34
end

local function GetFrameStyleLabel(styleId)
    local L = VF.L
    if styleId == "blizzard" then
        return L["THEME_STYLE_BLIZZARD"] or "Blizzard Classic"
    end
    return L["THEME_STYLE_MODERN"] or "Modern Flat"
end

local function GetColorPresetLabel(presetId)
    local L = VF.L
    if VF.Theme and VF.Theme.COLOR_PRESETS then
        for _, p in ipairs(VF.Theme.COLOR_PRESETS) do
            if p.id == presetId then
                return L[p.labelKey] or p.id
            end
        end
    end
    return L["THEME_PRESET_VOYAGER"] or "Voyager Classic"
end

local function CreateFrameStyleDropdown(parent, width)
    local L = VF.L
    local w = width or 158
    local btn = CreateFrame("Button", nil, parent, "BackdropTemplate")
    btn:SetSize(w, 24)
    btn:SetBackdrop({
        bgFile   = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = GetCrispEdgeSize(btn),
    })
    btn:SetBackdropColor(0.09, 0.12, 0.19, 0.96)
    btn:SetBackdropBorderColor(0.45, 0.52, 0.65, 0.85)

    local valText = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    valText:SetPoint("LEFT", btn, "LEFT", 8, 0)
    valText:SetPoint("RIGHT", btn, "RIGHT", -20, 0)
    valText:SetJustifyH("LEFT")
    valText:SetWordWrap(false)
    valText:SetText(GetFrameStyleLabel(VF.Theme and VF.Theme:GetFrameStyle() or "modern"))
    btn.valText = valText

    local arrow = btn:CreateTexture(nil, "OVERLAY")
    arrow:SetSize(11, 11)
    arrow:SetPoint("RIGHT", btn, "RIGHT", -6, 0)
    arrow:SetTexture(CARET_DOWN_TEX)
    TrackAccentVertex(arrow, 0.95)

    local styles = (VF.Theme and VF.Theme.FRAME_STYLES) or { { id = "modern", labelKey = "THEME_STYLE_MODERN" } }
    local menu = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    menu:SetPoint("BOTTOMLEFT", btn, "TOPLEFT", 0, 2)
    menu:SetSize(w, #styles * 20 + 8)
    menu:SetFrameStrata("TOOLTIP")
    menu:SetClampedToScreen(true)
    menu:SetBackdrop({
        bgFile   = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = GetCrispEdgeSize(menu),
    })
    menu:SetBackdropColor(0.06, 0.08, 0.13, 0.98)
    TrackAccentBorder(menu, 0.85)
    menu:Hide()
    btn:HookScript("OnHide", function() menu:Hide() end)

    for i, opt in ipairs(styles) do
        local item = CreateFrame("Button", nil, menu)
        item:SetSize(w - 4, 20)
        item:SetPoint("TOPLEFT", menu, "TOPLEFT", 2, -4 - (i - 1) * 20)
        local hl = item:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        TrackAccentTex(hl, 0.22)
        local txt = item:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        txt:SetPoint("LEFT", item, "LEFT", 6, 0)
        txt:SetPoint("RIGHT", item, "RIGHT", -4, 0)
        txt:SetJustifyH("LEFT")
        txt:SetWordWrap(false)
        txt:SetText(L[opt.labelKey] or opt.id)
        item:SetScript("OnClick", function()
            menu:Hide()
            if VF.Theme and VF.Theme.SetFrameStyle then
                VF.Theme:SetFrameStyle(opt.id)
            end
        end)
    end

    allDropdownMenus[#allDropdownMenus + 1] = menu
    btn:SetScript("OnClick", function()
        if menu:IsShown() then
            menu:Hide()
        else
            CloseAllDropdownMenus(menu)
            menu:Show()
        end
    end)

    appearanceRefreshers[#appearanceRefreshers + 1] = function()
        btn.valText:SetText(GetFrameStyleLabel(VF.Theme and VF.Theme:GetFrameStyle() or "modern"))
    end
    return btn
end

local function CreateColorThemeDropdown(parent, width)
    local L = VF.L
    local w = width or 178
    local btn = CreateFrame("Button", nil, parent, "BackdropTemplate")
    btn:SetSize(w, 24)
    btn:SetBackdrop({
        bgFile   = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = GetCrispEdgeSize(btn),
    })
    btn:SetBackdropColor(0.09, 0.12, 0.19, 0.96)
    btn:SetBackdropBorderColor(0.45, 0.52, 0.65, 0.85)

    local valText = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    valText:SetPoint("LEFT", btn, "LEFT", 8, 0)
    valText:SetPoint("RIGHT", btn, "RIGHT", -20, 0)
    valText:SetJustifyH("LEFT")
    valText:SetWordWrap(false)
    valText:SetText(GetColorPresetLabel(VF.Theme and VF.Theme:GetColorPreset() or "voyager"))
    btn.valText = valText

    local arrow = btn:CreateTexture(nil, "OVERLAY")
    arrow:SetSize(11, 11)
    arrow:SetPoint("RIGHT", btn, "RIGHT", -6, 0)
    arrow:SetTexture(CARET_DOWN_TEX)
    TrackAccentVertex(arrow, 0.95)

    local presets = (VF.Theme and VF.Theme.COLOR_PRESETS) or { { id = "voyager", labelKey = "THEME_PRESET_VOYAGER" } }
    local menu = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    menu:SetPoint("BOTTOMLEFT", btn, "TOPLEFT", 0, 2)
    menu:SetSize(w, #presets * 20 + 8)
    menu:SetFrameStrata("TOOLTIP")
    menu:SetClampedToScreen(true)
    menu:SetBackdrop({
        bgFile   = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = GetCrispEdgeSize(menu),
    })
    menu:SetBackdropColor(0.06, 0.08, 0.13, 0.98)
    TrackAccentBorder(menu, 0.85)
    menu:Hide()
    btn:HookScript("OnHide", function() menu:Hide() end)

    for i, opt in ipairs(presets) do
        local item = CreateFrame("Button", nil, menu)
        item:SetSize(w - 4, 20)
        item:SetPoint("TOPLEFT", menu, "TOPLEFT", 2, -4 - (i - 1) * 20)
        local hl = item:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        TrackAccentTex(hl, 0.22)
        local txt = item:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        txt:SetPoint("LEFT", item, "LEFT", 6, 0)
        txt:SetPoint("RIGHT", item, "RIGHT", -4, 0)
        txt:SetJustifyH("LEFT")
        txt:SetWordWrap(false)
        txt:SetText(L[opt.labelKey] or opt.id)
        item:SetScript("OnClick", function()
            menu:Hide()
            if VF.Theme and VF.Theme.SetColorPreset then
                VF.Theme:SetColorPreset(opt.id)
            end
        end)
    end

    allDropdownMenus[#allDropdownMenus + 1] = menu
    btn:SetScript("OnClick", function()
        if menu:IsShown() then
            menu:Hide()
        else
            CloseAllDropdownMenus(menu)
            menu:Show()
        end
    end)

    appearanceRefreshers[#appearanceRefreshers + 1] = function()
        btn.valText:SetText(GetColorPresetLabel(VF.Theme and VF.Theme:GetColorPreset() or "voyager"))
    end
    return btn
end

local function CreateColorSwatchButton(parent, colorKey, labelText)
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    b:SetSize(112, 22)
    b:SetBackdrop({
        bgFile   = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = GetCrispEdgeSize(b),
    })
    b:SetBackdropColor(0.09, 0.12, 0.18, 0.90)
    b:SetBackdropBorderColor(0.32, 0.38, 0.48, 0.85)

    local sw = b:CreateTexture(nil, "OVERLAY")
    sw:SetSize(14, 14)
    sw:SetPoint("LEFT", b, "LEFT", 5, 0)
    sw:SetTexture("Interface\\Buttons\\WHITE8x8")
    b.swatch = sw

    local lbl = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    lbl:SetPoint("LEFT", sw, "RIGHT", 6, 0)
    lbl:SetPoint("RIGHT", b, "RIGHT", -4, 0)
    lbl:SetJustifyH("LEFT")
    lbl:SetWordWrap(false)
    lbl:SetText(labelText)

    local function RefreshSwatch()
        if VF.Theme and VF.Theme.GetColors then
            local c = VF.Theme:GetColors()[colorKey]
            if c then
                sw:SetVertexColor(c[1] or 1, c[2] or 1, c[3] or 1, 1)
            end
        end
    end
    RefreshSwatch()

    b:SetScript("OnClick", function()
        if VF.Theme and VF.Theme.OpenColorPicker then
            VF.Theme:OpenColorPicker(colorKey, RefreshSwatch)
        end
    end)

    appearanceRefreshers[#appearanceRefreshers + 1] = RefreshSwatch
    return b
end

local function PopulateAppearanceSection(parent, topY, leftX, totalW, lblFontObj)
    local L = VF.L
    local y = topY

    local secTitle = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    secTitle:SetPoint("TOPLEFT", parent, "TOPLEFT", leftX, y)
    TrackAccentText(secTitle, function(h) return "|cff" .. h .. string.upper(L["SEC_APPEARANCE"] or "APPEARANCE & THEME") .. "|r" end)

    local secLine = parent:CreateTexture(nil, "ARTWORK")
    secLine:SetHeight(1)
    secLine:SetPoint("TOPLEFT", parent, "TOPLEFT", leftX, y - 16)
    secLine:SetWidth(totalW)
    TrackAccentTex(secLine, 0.55)

    local row1Y = y - 24
    local styleLbl = parent:CreateFontString(nil, "OVERLAY", lblFontObj or "GameFontNormalSmall")
    styleLbl:SetPoint("TOPLEFT", parent, "TOPLEFT", leftX, row1Y - 5)
    TrackAccentText(styleLbl, function(h) return "|cff" .. h .. (L["SET_FRAME_STYLE"] or "Frame Style") .. ":|r" end)
    local styleDD = CreateFrameStyleDropdown(parent, 156)
    styleDD:SetPoint("LEFT", styleLbl, "RIGHT", 8, 0)

    local presetDD = CreateColorThemeDropdown(parent, 178)
    presetDD:SetPoint("TOPRIGHT", parent, "TOPLEFT", leftX + totalW, row1Y)
    local presetLbl = parent:CreateFontString(nil, "OVERLAY", lblFontObj or "GameFontNormalSmall")
    presetLbl:SetPoint("RIGHT", presetDD, "LEFT", -8, 0)
    TrackAccentText(presetLbl, function(h) return "|cff" .. h .. (L["SET_COLOR_THEME"] or "Color Theme") .. ":|r" end)

    local row2Y = row1Y - 30
    local swatches = {
        { key = "bg",     label = L["THEME_SWATCH_BG"] or "Background" },
        { key = "border", label = L["THEME_SWATCH_BORDER"] or "Border" },
        { key = "accent", label = L["THEME_SWATCH_ACCENT"] or "Accent" },
        { key = "bar",    label = L["THEME_SWATCH_BAR"] or "Timer Bar" },
    }
    local sx = leftX
    for _, swDef in ipairs(swatches) do
        local swBtn = CreateColorSwatchButton(parent, swDef.key, swDef.label)
        swBtn:SetPoint("TOPLEFT", parent, "TOPLEFT", sx, row2Y)
        sx = sx + 118
    end

    local resetThemeBtn = CreateFrame("Button", nil, parent, "BackdropTemplate")
    resetThemeBtn:SetSize(108, 22)
    resetThemeBtn:SetPoint("TOPRIGHT", parent, "TOPLEFT", leftX + totalW, row2Y)
    resetThemeBtn:SetBackdrop({
        bgFile   = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = GetCrispEdgeSize(resetThemeBtn),
    })
    resetThemeBtn:SetBackdropColor(0.12, 0.16, 0.24, 0.95)
    resetThemeBtn:SetBackdropBorderColor(0.35, 0.45, 0.60, 0.85)
    local rtHl = resetThemeBtn:CreateTexture(nil, "HIGHLIGHT")
    rtHl:SetPoint("TOPLEFT", 1, -1)
    rtHl:SetPoint("BOTTOMRIGHT", -1, 1)
    TrackAccentTex(rtHl, 0.18)
    local rtTxt = resetThemeBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    rtTxt:SetPoint("CENTER")
    rtTxt:SetText(L["THEME_RESET_BTN"] or "Reset Theme")
    resetThemeBtn:SetScript("OnEnter", function(self)
        local ar, ag, ab = GetAccentRGB()
        self:SetBackdropBorderColor(ar, ag, ab, 0.95)
    end)
    resetThemeBtn:SetScript("OnLeave", function(self)
        self:SetBackdropBorderColor(0.35, 0.45, 0.60, 0.85)
    end)
    resetThemeBtn:SetScript("OnClick", function()
        if VF.Theme and VF.Theme.ResetTheme then
            VF.Theme:ResetTheme()
        end
    end)

    return row2Y - 32
end

local function ApplyCardThemeVisuals()
    local tc = (VF.Theme and VF.Theme.GetColors and VF.Theme:GetColors()) or nil
    local style = (VF.Theme and VF.Theme.GetFrameStyle and VF.Theme:GetFrameStyle()) or "modern"
    local isBlizz = (style == "blizzard")
    local hdrPad = isBlizz and 9 or 1

    if cardFrame then
        if VF.Theme and VF.Theme.ApplyWindowBackdrop then
            VF.Theme:ApplyWindowBackdrop(cardFrame, "window")
        end
        if cardFrame.headerTex then
            cardFrame.headerTex:ClearAllPoints()
            cardFrame.headerTex:SetPoint("TOPLEFT", cardFrame, "TOPLEFT", hdrPad, -hdrPad)
            cardFrame.headerTex:SetPoint("TOPRIGHT", cardFrame, "TOPRIGHT", -hdrPad, -hdrPad)
            if tc and tc.headerBg then
                cardFrame.headerTex:SetColorTexture(tc.headerBg[1], tc.headerBg[2], tc.headerBg[3], tc.headerBg[4])
            end
        end
        if cardFrame.allScroll then
            cardFrame.allScroll:ClearAllPoints()
            if isBlizz then
                cardFrame.allScroll:SetPoint("TOPLEFT", cardFrame, "TOPLEFT", 11, -41)
                cardFrame.allScroll:SetPoint("BOTTOMRIGHT", cardFrame, "BOTTOMRIGHT", -20, 26)
            else
                cardFrame.allScroll:SetPoint("TOPLEFT", cardFrame, "TOPLEFT", 8, -36)
                cardFrame.allScroll:SetPoint("BOTTOMRIGHT", cardFrame, "BOTTOMRIGHT", -16, 22)
            end
        end
        if cardFrame.hintText then
            cardFrame.hintText:ClearAllPoints()
            if isBlizz then
                cardFrame.hintText:SetPoint("BOTTOMLEFT", cardFrame, "BOTTOMLEFT", 12, 11)
                cardFrame.hintText:SetPoint("BOTTOMRIGHT", cardFrame, "BOTTOMRIGHT", -12, 11)
            else
                cardFrame.hintText:SetPoint("BOTTOMLEFT", cardFrame, "BOTTOMLEFT", 10, 6)
                cardFrame.hintText:SetPoint("BOTTOMRIGHT", cardFrame, "BOTTOMRIGHT", -10, 6)
            end
        end
        if cardFrame.titleFS and tc then
            cardFrame.titleFS:SetText("|cff" .. tc.accentHex .. "Voyager:|r |cffFFFFFF" .. VF.L["TIMETABLE_TITLE"] .. "|r")
        end
    end

    if settingsFrame then
        if VF.Theme and VF.Theme.ApplyWindowBackdrop then
            VF.Theme:ApplyWindowBackdrop(settingsFrame, "window")
        end
        if settingsFrame.headerTex then
            settingsFrame.headerTex:ClearAllPoints()
            settingsFrame.headerTex:SetPoint("TOPLEFT", settingsFrame, "TOPLEFT", hdrPad, -hdrPad)
            settingsFrame.headerTex:SetPoint("TOPRIGHT", settingsFrame, "TOPRIGHT", -hdrPad, -hdrPad)
            if tc and tc.headerBg then
                settingsFrame.headerTex:SetColorTexture(tc.headerBg[1], tc.headerBg[2], tc.headerBg[3], tc.headerBg[4])
            end
        end
        if settingsFrame.subText then
            settingsFrame.subText:ClearAllPoints()
            local subY = isBlizz and -43 or -38
            settingsFrame.subText:SetPoint("TOPLEFT", settingsFrame, "TOPLEFT", 16, subY)
            settingsFrame.subText:SetPoint("TOPRIGHT", settingsFrame, "TOPRIGHT", -16, subY)
        end
    end

    if onboardFrame and VF.Theme and VF.Theme.ApplyWindowBackdrop then
        VF.Theme:ApplyWindowBackdrop(onboardFrame, "window")
    end

    if favHudFrame and VF.Theme and VF.Theme.ApplyWindowBackdrop then
        VF.Theme:ApplyWindowBackdrop(favHudFrame, "compact")
    end

    for _, fn in ipairs(appearanceRefreshers) do
        pcall(fn)
    end

    local ar, ag, ab, aHex = GetAccentRGB()
    for _, entry in ipairs(accentTextures) do
        if entry.tex and entry.tex.SetColorTexture then
            entry.tex:SetColorTexture(ar, ag, ab, entry.a)
        end
    end
    for _, entry in ipairs(accentVertices) do
        if entry.tex and entry.tex.SetVertexColor then
            entry.tex:SetVertexColor(ar, ag, ab, entry.a)
        end
    end
    for _, entry in ipairs(accentBorders) do
        if entry.frame and entry.frame.SetBackdropBorderColor then
            entry.frame:SetBackdropBorderColor(ar, ag, ab, entry.a)
        end
    end
    for _, entry in ipairs(accentTexts) do
        if entry.fs and entry.fs.SetText and entry.fmt then
            entry.fs:SetText(entry.fmt(aHex))
        end
    end

    UpdateModeButtons()
    if cardFrame and cardFrame:IsShown() then
        Card:Refresh()
    end
    if favHudFrame and favHudFrame:IsShown() and VF.FavoritesHUD and VF.FavoritesHUD.Refresh then
        VF.FavoritesHUD:Refresh()
    end
end

local function CreateSettingsFrame()
    if settingsFrame then return settingsFrame end
    local L = VF.L
    local f = CreateFrame("Frame", "VoyagerForeverSettingsFrame", UIParent, "BackdropTemplate")
    f:SetSize(630, 588)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    if VF.Theme and VF.Theme.ApplyWindowBackdrop then
        VF.Theme:ApplyWindowBackdrop(f, "window")
    else
        f:SetBackdrop({
            bgFile   = "Interface\\Buttons\\WHITE8x8",
            edgeFile = "Interface\\Buttons\\WHITE8x8",
            edgeSize = GetCrispEdgeSize(f),
        })
        f:SetBackdropColor(0.06, 0.08, 0.12, 0.97)
        f:SetBackdropBorderColor(0.85, 0.68, 0.25, 0.85)
    end
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)

    local hdr = f:CreateTexture(nil, "ARTWORK")
    local isBlizz = (VF.Theme and VF.Theme:GetFrameStyle() == "blizzard")
    local hdrPad = isBlizz and 9 or 1
    hdr:SetPoint("TOPLEFT", hdrPad, -hdrPad)
    hdr:SetPoint("TOPRIGHT", -hdrPad, -hdrPad)
    hdr:SetHeight(30)
    local tc = (VF.Theme and VF.Theme:GetColors()) or nil
    if tc and tc.headerBg then
        hdr:SetColorTexture(tc.headerBg[1], tc.headerBg[2], tc.headerBg[3], tc.headerBg[4])
    else
        hdr:SetColorTexture(0.10, 0.13, 0.20, 0.96)
    end
    f.headerTex = hdr

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("LEFT", hdr, "LEFT", 12, 0)
    TrackAccentText(title, function(h) return "|cff" .. h .. L["SETTINGS_TITLE"] .. "|r  |cff94A3B8v" .. (VF.version or "1.0.1") .. "|r" end)

    local closeBtn = CreateFrame("Button", nil, f)
    closeBtn:SetSize(22, 22)
    closeBtn:SetPoint("RIGHT", hdr, "RIGHT", -6, 0)
    ApplyCloseButtonIcon(closeBtn, 12)
    closeBtn:SetScript("OnClick", function() VFSettings:Hide() end)

    local sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    local subY = isBlizz and -43 or -38
    sub:SetPoint("TOPLEFT", f, "TOPLEFT", 16, subY)
    sub:SetPoint("TOPRIGHT", f, "TOPRIGHT", -16, subY)
    sub:SetJustifyH("LEFT")
    sub:SetText("|cff94A3B8" .. (L["SET_SUBTITLE"] or "") .. "|r")
    f.subText = sub

    local catBottomY = PopulateCategorizedSettings(f, settingsChecks, -62, 16, 324, 288, 28, 24, "GameFontHighlightSmall")
    local seasonalBottomY = PopulateSeasonalSection(f, settingsChecks, catBottomY + 2, 16, 596, 24, "GameFontHighlightSmall", "GameFontNormalSmall")
    local appearanceBottomY = PopulateAppearanceSection(f, seasonalBottomY - 10, 16, 596, "GameFontNormalSmall")
    f:SetHeight(math.max(660, math.ceil(-appearanceBottomY + 138)))

    local botDiv = f:CreateTexture(nil, "ARTWORK")
    botDiv:SetHeight(GetCrispEdgeSize(f))
    botDiv:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16, 118)
    botDiv:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 118)
    TrackAccentTex(botDiv, 0.55)
    f.botDiv = botDiv

    local sndLbl = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    sndLbl:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16, 92)
    TrackAccentText(sndLbl, function(h) return "|cff" .. h .. (L["SET_ARRIVAL_SOUND"] or "Departure Sound") .. ":|r" end)
    local sndDD = CreateSoundDropdown(f, 165, "arrivalSound", "boat_dock", "SET_ARRIVAL_SOUND", "SET_ARRIVAL_SOUND_TIP")
    sndDD:SetPoint("LEFT", sndLbl, "RIGHT", 8, 0)

    local flSndLbl = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    flSndLbl:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 324, 92)
    TrackAccentText(flSndLbl, function(h) return "|cff" .. h .. (L["SET_FLIGHT_LAND_SND"] or "Flight Landing Sound") .. ":|r" end)
    local flSndDD = CreateSoundDropdown(f, 150, "flightLandingSound", "off", "SET_FLIGHT_LAND_SND", "SET_FLIGHT_LAND_SND_TIP")
    flSndDD:SetPoint("LEFT", flSndLbl, "RIGHT", 8, 0)

    local langLbl = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    langLbl:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16, 60)
    TrackAccentText(langLbl, function(h) return "|cff" .. h .. (L["SET_LANGUAGE"] or "Interface Language") .. ":|r" end)
    local langDD = CreateLanguageDropdown(f, 165)
    langDD:SetPoint("LEFT", langLbl, "RIGHT", 8, 0)

    local leadLbl = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    leadLbl:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 324, 60)
    TrackAccentText(leadLbl, function(h) return "|cff" .. h .. (L["SET_DEPART_LEAD"] or "Alert Lead Time") .. ":|r" end)
    local leadSl = CreateDepartureLeadSlider(f, 118)
    leadSl:SetPoint("LEFT", leadLbl, "RIGHT", 8, 0)

    local btnDiv = f:CreateTexture(nil, "ARTWORK")
    btnDiv:SetHeight(GetCrispEdgeSize(f))
    btnDiv:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16, 46)
    btnDiv:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 46)
    TrackAccentTex(btnDiv, 0.55)

    local resetBtn = CreateFrame("Button", nil, f, "BackdropTemplate")
    resetBtn:SetSize(210, 26)
    resetBtn:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 76, 14)
    resetBtn:SetBackdrop({
        bgFile   = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = GetCrispEdgeSize(resetBtn),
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
        edgeSize = GetCrispEdgeSize(wizBtn),
    })
    wizBtn:SetBackdropColor(0.14, 0.12, 0.08, 0.95)
    TrackAccentBorder(wizBtn, 0.80)
    local wTxt = wizBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    wTxt:SetPoint("CENTER")
    TrackAccentText(wTxt, function(h) return "|cff" .. h .. (L["SET_RUN_WIZARD"] or "Run Welcome Wizard") .. "|r" end)
    wizBtn:SetScript("OnClick", function()
        VFSettings:Hide()
        if VF.Onboarding and VF.Onboarding.Show then VF.Onboarding:Show() end
    end)

    -- Smooth GPU-accelerated Fade-In / Fade-Out
    local fi = f:CreateAnimationGroup()
    local fia = fi:CreateAnimation("Alpha")
    fia:SetFromAlpha(0); fia:SetToAlpha(1); fia:SetDuration(0.22); fia:SetSmoothing("OUT")
    fi:SetScript("OnFinished", function() f:SetAlpha(1) end)
    f.fadeInAnim = fi

    local fo = f:CreateAnimationGroup()
    local foa = fo:CreateAnimation("Alpha")
    foa:SetFromAlpha(1); foa:SetToAlpha(0); foa:SetDuration(0.22); foa:SetSmoothing("IN")
    fo:SetScript("OnFinished", function() f:Hide(); f:SetAlpha(1) end)
    f.fadeOutAnim = fo

    f:Hide()
    VF:ApplyFontToHierarchy(f)
    settingsFrame = f
    return f
end

local function RegisterBlizzardSettingsPanel()
    if VFSettings._blizzRegistered then return end
    VFSettings._blizzRegistered = true

    local L = VF.L
    local panel = CreateFrame("Frame", "VoyagerForeverBlizzOptionsPanel")
    panel.name = L["ADDON_TITLE"]

    local sf = CreateFrame("ScrollFrame", nil, panel)
    sf:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)
    sf:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -16, 4)
    sf:EnableMouseWheel(true)

    local content = CreateFrame("Frame", nil, sf)
    content:SetWidth(616)
    content:SetHeight(660)
    sf:SetScrollChild(content)

    local sbTrack = CreateFrame("Frame", nil, sf)
    sbTrack:SetWidth(6)
    sbTrack:SetPoint("TOPLEFT", sf, "TOPRIGHT", 3, -6)
    sbTrack:SetPoint("BOTTOMLEFT", sf, "BOTTOMRIGHT", 3, 6)
    local sbTrackBg = sbTrack:CreateTexture(nil, "BACKGROUND")
    sbTrackBg:SetAllPoints()
    sbTrackBg:SetColorTexture(0.09, 0.12, 0.19, 0.72)

    local sbThumb = CreateFrame("Button", nil, sbTrack)
    sbThumb:SetWidth(6)
    sbThumb:SetHeight(40)
    sbThumb:SetPoint("TOP", sbTrack, "TOP", 0, 0)
    local sbThumbTex = sbThumb:CreateTexture(nil, "OVERLAY")
    sbThumbTex:SetAllPoints()
    sbThumbTex:SetColorTexture(0.50, 0.60, 0.75, 0.75)

    local sbDragging = false
    local sbDragStartY, sbDragStartScroll = 0, 0

    local function UpdateBlizzScrollbar()
        local viewH = sf:GetHeight() or 0
        local contH = content:GetHeight() or 0
        local maxScroll = math.max(0, contH - viewH)
        if maxScroll <= 1 or viewH <= 10 then
            sf:SetVerticalScroll(0)
            sbTrack:Hide()
            return
        end
        sbTrack:Show()
        local cur = math.max(0, math.min(maxScroll, sf:GetVerticalScroll() or 0))
        sf:SetVerticalScroll(cur)
        local trackH = sbTrack:GetHeight() or viewH
        local thumbH = math.max(26, math.min(trackH, math.floor((viewH / contH) * trackH + 0.5)))
        sbThumb:SetHeight(thumbH)
        local avail = math.max(1, trackH - thumbH)
        local yOff = math.floor((cur / maxScroll) * avail + 0.5)
        sbThumb:ClearAllPoints()
        sbThumb:SetPoint("TOP", sbTrack, "TOP", 0, -yOff)
    end

    sf:SetScript("OnMouseWheel", function(_, delta)
        CloseAllDropdownMenus()
        local viewH = sf:GetHeight() or 0
        local contH = content:GetHeight() or 0
        local maxScroll = math.max(0, contH - viewH)
        if maxScroll <= 1 then return end
        local cur = sf:GetVerticalScroll() or 0
        local nextVal = math.max(0, math.min(maxScroll, cur - delta * 36))
        sf:SetVerticalScroll(nextVal)
        UpdateBlizzScrollbar()
    end)

    sbThumb:SetScript("OnEnter", function()
        local r, g, b = GetAccentRGB()
        sbThumbTex:SetColorTexture(r, g, b, 0.95)
    end)
    sbThumb:SetScript("OnLeave", function()
        if not sbDragging then
            sbThumbTex:SetColorTexture(0.50, 0.60, 0.75, 0.75)
        end
    end)
    sbThumb:SetScript("OnMouseDown", function(self, btn)
        if btn ~= "LeftButton" then return end
        sbDragging = true
        local _, cy = GetCursorPosition()
        sbDragStartY = cy / (self:GetEffectiveScale() or 1)
        sbDragStartScroll = sf:GetVerticalScroll() or 0
        local r, g, b = GetAccentRGB()
        sbThumbTex:SetColorTexture(math.min(1, r + 0.08), math.min(1, g + 0.08), math.min(1, b + 0.08), 1.0)
        self:SetScript("OnUpdate", function()
            if not sbDragging then return end
            local viewH = sf:GetHeight() or 0
            local contH = content:GetHeight() or 0
            local maxScroll = math.max(0, contH - viewH)
            local trackH = sbTrack:GetHeight() or viewH
            local avail = math.max(1, trackH - (sbThumb:GetHeight() or 26))
            local _, curY = GetCursorPosition()
            local dy = sbDragStartY - (curY / (self:GetEffectiveScale() or 1))
            local nextVal = math.max(0, math.min(maxScroll, sbDragStartScroll + (dy / avail) * maxScroll))
            sf:SetVerticalScroll(nextVal)
            UpdateBlizzScrollbar()
        end)
    end)
    sbThumb:SetScript("OnMouseUp", function(self)
        sbDragging = false
        self:SetScript("OnUpdate", nil)
        if not self:IsMouseOver() then
            sbThumbTex:SetColorTexture(0.50, 0.60, 0.75, 0.75)
        end
    end)

    sf:SetScript("OnSizeChanged", UpdateBlizzScrollbar)
    sf:SetScript("OnShow", UpdateBlizzScrollbar)

    local title = content:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    TrackAccentText(title, function(h) return "|cff" .. h .. L["ADDON_TITLE"] .. "|r  |cff94A3B8v" .. (VF.version or "1.0.1") .. "|r" end)

    local sub = content:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
    sub:SetWidth(580)
    sub:SetJustifyH("LEFT")
    sub:SetText("|cffA0AEC0" .. (L["SET_SUBTITLE"] or L["SETTINGS_TITLE"]) .. "|r")

    local div = content:CreateTexture(nil, "ARTWORK")
    div:SetHeight(1)
    div:SetPoint("TOPLEFT", content, "TOPLEFT", 16, -62)
    div:SetPoint("TOPRIGHT", content, "TOPRIGHT", -16, -62)
    TrackAccentTex(div, 0.55)

    local catBottomY = PopulateCategorizedSettings(content, blizzSettingsChecks, -78, 16, 316, 284, 30, 26, "GameFontHighlightSmall")
    local seasonalBottomY = PopulateSeasonalSection(content, blizzSettingsChecks, catBottomY + 2, 16, 584, 26, "GameFontHighlightSmall", "GameFontNormal")
    local bottomY = PopulateAppearanceSection(content, seasonalBottomY - 10, 16, 584, "GameFontNormal")

    local sndLbl = content:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    sndLbl:SetPoint("TOPLEFT", content, "TOPLEFT", 16, bottomY - 6)
    TrackAccentText(sndLbl, function(h) return "|cff" .. h .. (L["SET_ARRIVAL_SOUND"] or "Departure Sound") .. ":|r" end)
    local sndDD = CreateSoundDropdown(content, 165, "arrivalSound", "boat_dock", "SET_ARRIVAL_SOUND", "SET_ARRIVAL_SOUND_TIP")
    sndDD:SetPoint("LEFT", sndLbl, "RIGHT", 8, 0)

    local flSndLbl = content:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    flSndLbl:SetPoint("TOPLEFT", content, "TOPLEFT", 316, bottomY - 6)
    TrackAccentText(flSndLbl, function(h) return "|cff" .. h .. (L["SET_FLIGHT_LAND_SND"] or "Flight Landing Sound") .. ":|r" end)
    local flSndDD = CreateSoundDropdown(content, 155, "flightLandingSound", "off", "SET_FLIGHT_LAND_SND", "SET_FLIGHT_LAND_SND_TIP")
    flSndDD:SetPoint("LEFT", flSndLbl, "RIGHT", 8, 0)

    local langLbl = content:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    langLbl:SetPoint("TOPLEFT", content, "TOPLEFT", 16, bottomY - 38)
    TrackAccentText(langLbl, function(h) return "|cff" .. h .. (L["SET_LANGUAGE"] or "Interface Language") .. ":|r" end)
    local langDD = CreateLanguageDropdown(content, 165)
    langDD:SetPoint("LEFT", langLbl, "RIGHT", 8, 0)

    local leadLbl = content:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    leadLbl:SetPoint("TOPLEFT", content, "TOPLEFT", 316, bottomY - 38)
    TrackAccentText(leadLbl, function(h) return "|cff" .. h .. (L["SET_DEPART_LEAD"] or "Alert Lead Time") .. ":|r" end)
    local leadSl = CreateDepartureLeadSlider(content, 118)
    leadSl:SetPoint("LEFT", leadLbl, "RIGHT", 8, 0)

    local resetBtn = CreateFrame("Button", nil, content, "UIPanelButtonTemplate")
    resetBtn:SetSize(210, 26)
    resetBtn:SetPoint("TOPLEFT", content, "TOPLEFT", 16, bottomY - 72)
    resetBtn:SetText(L["SET_RESET_POS"])
    resetBtn:SetScript("OnClick", ResetAllPositions)

    local wizBtn = CreateFrame("Button", nil, content, "UIPanelButtonTemplate")
    wizBtn:SetSize(210, 26)
    wizBtn:SetPoint("LEFT", resetBtn, "RIGHT", 14, 0)
    wizBtn:SetText(L["SET_RUN_WIZARD"] or "Run Welcome Wizard")
    wizBtn:SetScript("OnClick", function()
        if VF.Onboarding and VF.Onboarding.Show then VF.Onboarding:Show() end
    end)

    content:SetHeight(math.max(660, math.ceil(-(bottomY - 116))))

    panel:SetScript("OnShow", function()
        SyncAllSettingCheckboxes()
        VF:ApplyFontToHierarchy(content)
        sf:SetVerticalScroll(0)
        UpdateBlizzScrollbar()
    end)
    panel:SetScript("OnHide", function()
        CloseAllDropdownMenus()
    end)

    VF:ApplyFontToHierarchy(content)

    if _G.Settings and _G.Settings.RegisterCanvasLayoutCategory and _G.Settings.RegisterAddOnCategory then
        local category = _G.Settings.RegisterCanvasLayoutCategory(panel, L["ADDON_TITLE"])
        category.ID = "VoyagerForever"
        _G.Settings.RegisterAddOnCategory(category)
        VFSettings.blizzCategoryID = category:GetID()
    elseif _G.InterfaceOptions_AddCategory then
        _G.InterfaceOptions_AddCategory(panel)
    end
end

function VFSettings:Show()
    local f = CreateSettingsFrame()
    SyncAllSettingCheckboxes()
    local wasHiddenOrFading = (not f:IsShown()) or (f.fadeOutAnim and f.fadeOutAnim:IsPlaying())
    if f.fadeOutAnim and f.fadeOutAnim:IsPlaying() then
        f.fadeOutAnim:Stop()
    end
    if wasHiddenOrFading then
        f:SetAlpha(0)
        f:Show()
        if f.fadeInAnim then f.fadeInAnim:Play() else f:SetAlpha(1) end
    else
        f:SetAlpha(1)
        f:Show()
    end
end

function VFSettings:Hide()
    if not settingsFrame or not settingsFrame:IsShown() then return end
    if settingsFrame.fadeOutAnim and settingsFrame.fadeOutAnim:IsPlaying() then return end
    if settingsFrame.fadeInAnim and settingsFrame.fadeInAnim:IsPlaying() then
        settingsFrame.fadeInAnim:Stop()
    end
    if settingsFrame.fadeOutAnim then
        settingsFrame.fadeOutAnim:Play()
    else
        settingsFrame:Hide()
    end
end

function VFSettings:Toggle()
    local isVis = settingsFrame and settingsFrame:IsShown() and not (settingsFrame.fadeOutAnim and settingsFrame.fadeOutAnim:IsPlaying())
    if isVis then
        self:Hide()
    else
        self:Show()
    end
end

-- ============================================================================
-- First-Run Welcome / Onboarding Wizard (3 Stylish Mode Cards + Early Adopter Note)
-- ============================================================================
VF.Onboarding = {}
local Onboarding = VF.Onboarding
onboardFrame = nil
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
    if VF.Theme and VF.Theme.ApplyWindowBackdrop then
        VF.Theme:ApplyWindowBackdrop(f, "window")
    else
        f:SetBackdrop({
            bgFile   = "Interface\\Buttons\\WHITE8x8",
            edgeFile = "Interface\\Buttons\\WHITE8x8",
            edgeSize = GetCrispEdgeSize(f),
        })
        f:SetBackdropColor(0.05, 0.07, 0.11, 0.98)
        f:SetBackdropBorderColor(0.85, 0.68, 0.25, 0.90)
    end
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
    badge:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = GetCrispEdgeSize(badge) })
    badge:SetBackdropColor(0.20, 0.16, 0.06, 0.95)
    badge:SetBackdropBorderColor(0.85, 0.68, 0.25, 0.80)
    local badgeTxt = badge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    badgeTxt:SetPoint("CENTER")
    badgeTxt:SetText("|cffE5B842" .. (L["ONBOARD_BADGE"] or "EARLY ADOPTER") .. "|r")

    local closeBtn = CreateFrame("Button", nil, f)
    closeBtn:SetSize(22, 22)
    closeBtn:SetPoint("RIGHT", hdr, "RIGHT", -8, 0)
    ApplyCloseButtonIcon(closeBtn, 12)
    closeBtn:SetScript("OnClick", function()
        MarkOnboardingDoneForChar()
        f.fadeOutAnim:Play()
    end)

    -- Early Adopter Welcome Text Box
    local welcomeBox = CreateFrame("Frame", nil, f, "BackdropTemplate")
    welcomeBox:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -52)
    welcomeBox:SetPoint("TOPRIGHT", f, "TOPRIGHT", -18, -52)
    welcomeBox:SetHeight(100)
    welcomeBox:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = GetCrispEdgeSize(welcomeBox) })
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
            recPill:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = GetCrispEdgeSize(recPill) })
            recPill:SetBackdropColor(0.24, 0.19, 0.05, 1.0)
            recPill:SetBackdropBorderColor(0.90, 0.72, 0.26, 1.0)
            local recTxt = recPill:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            recTxt:SetPoint("CENTER")
            recTxt:SetText("|cffE5B842" .. (L["ONBOARD_RECOMMENDED"] or "RECOMMENDED") .. "|r")
            recPill:SetWidth(math.max(96, math.ceil((recTxt:GetStringWidth() or 76) + 18)))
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
    startBtn:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = GetCrispEdgeSize(startBtn) })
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

    -- GPU-Accelerated Winter Snowfall & 1px Snowdrift above Onboarding Wizard (Dec - Jan)
    do
        local STRIP_H = 92
        local OB_W = 640
        local FLAKE_COUNT = 36
        local SIDE_COUNT = 12
        local SNOW_COLORS = {
            { 0.92, 0.97, 1.00, 0.84 },
            { 0.72, 0.88, 1.00, 0.70 },
            { 1.00, 1.00, 1.00, 0.80 },
        }

        local obStrip = CreateFrame("Frame", nil, f)
        obStrip:SetPoint("BOTTOMLEFT", f, "TOPLEFT", 1, -1)
        obStrip:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", -1, -1)
        obStrip:SetHeight(STRIP_H)
        obStrip:SetClipsChildren(true)
        obStrip:EnableMouse(false)

        local obSideL = CreateFrame("Frame", nil, f)
        obSideL:SetPoint("TOPRIGHT", f, "TOPLEFT", 2, STRIP_H)
        obSideL:SetSize(52, STRIP_H + 200)
        obSideL:SetClipsChildren(true)
        obSideL:EnableMouse(false)

        local obSideR = CreateFrame("Frame", nil, f)
        obSideR:SetPoint("TOPLEFT", f, "TOPRIGHT", -2, STRIP_H)
        obSideR:SetSize(52, STRIP_H + 200)
        obSideR:SetClipsChildren(true)
        obSideR:EnableMouse(false)

        local obDrift = CreateFrame("Frame", nil, obStrip)
        obDrift:SetPoint("BOTTOMLEFT", obStrip, "BOTTOMLEFT", 0, 0)
        obDrift:SetPoint("BOTTOMRIGHT", obStrip, "BOTTOMRIGHT", 0, 0)
        obDrift:SetHeight(16)
        obDrift:SetClipsChildren(true)
        obDrift:EnableMouse(false)

        local obCols, obHeights = {}, {}
        local obBinCount = OB_W - 2
        local obFlakes, obSides = {}, {}

        local function IsObWinter()
            if VF.db and VF.db.settings and VF.db.settings.showSeasonalEffects == false then return false end
            local ov = (VF.GetSeasonOverride and VF:GetSeasonOverride()) or VF._debugSeasonOverride
            if ov == "off" then return false end
            if ov == "winter" then return true end
            if ov and ov ~= "auto" then return false end
            if not date then return false end
            local t = date("*t")
            return t and (t.month == 12 or t.month == 1)
        end

        local function GetObCap(b)
            local edgeDist = math.min(b - 1, obBinCount - b)
            local taper = (edgeDist < 24) and math.sin((edgeDist / 24) * (math.pi * 0.5)) or 1.0
            return (8.5 + math.sin(b * 0.045) * 2.0 + math.cos(b * 0.022) * 1.3) * taper
        end

        local function UpdateObCol(idx)
            local col = obCols[idx]
            if not col then return end
            local h = obHeights[idx] or 0
            if h <= 0.15 then col:Hide(); return end
            col:SetHeight(h)
            col:SetVertexColor(0.93, 0.97, 1.00, math.min(0.95, 0.55 + (h / 10.0) * 0.40))
            col:Show()
        end

        local function DepositObSnow(landX)
            if not obDrift:IsShown() then return end
            local idx = math.max(1, math.min(obBinCount, math.floor((landX / obBinCount) * obBinCount) + 1))
            local radius = 24
            for offset = -radius, radius do
                local b = idx + offset
                if b >= 1 and b <= obBinCount then
                    local t = offset / radius
                    local nh = math.min(GetObCap(b), (obHeights[b] or 0) + 0.52 * math.exp(-3.2 * t * t))
                    if nh ~= obHeights[b] then obHeights[b] = nh; UpdateObCol(b) end
                end
            end
            for b = math.max(2, idx - radius), math.min(obBinCount - 1, idx + radius) do
                obHeights[b] = math.min(GetObCap(b), ((obHeights[b - 1] or 0) + (obHeights[b] or 0) * 2 + (obHeights[b + 1] or 0)) * 0.25)
                UpdateObCol(b)
            end
        end

        local function StopObSnow()
            for i = 1, #obFlakes do if obFlakes[i].ag then obFlakes[i].ag:Stop() end end
            for i = 1, #obSides do if obSides[i].ag then obSides[i].ag:Stop() end end
        end

        local function StartObSnow()
            StopObSnow()
            if not IsObWinter() then
                obStrip:Hide(); obSideL:Hide(); obSideR:Hide(); obDrift:Hide()
                return
            end
            obStrip:Show(); obSideL:Show(); obSideR:Show(); obDrift:Show()
            for i = 1, obBinCount do
                local col = obCols[i]
                if not col then
                    col = obDrift:CreateTexture(nil, "ARTWORK")
                    col:SetTexture("Interface\\Buttons\\WHITE8x8")
                    if col.SetSnapToPixelGrid then col:SetSnapToPixelGrid(true) end
                    if col.SetTexelSnappingBias then col:SetTexelSnappingBias(0) end
                    col:SetPoint("BOTTOMLEFT", obDrift, "BOTTOMLEFT", i - 1, 0)
                    col:SetWidth(1)
                    obCols[i] = col
                end
                obHeights[i] = 0
                col:Hide()
            end

            for i = 1, FLAKE_COUNT do
                local p = obFlakes[i]
                if not p then
                    local tex = obStrip:CreateTexture(nil, "OVERLAY")
                    tex:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
                    local ag = tex:CreateAnimationGroup(); ag:SetLooping("REPEAT")
                    local tr = ag:CreateAnimation("Translation"); tr:SetOrder(1)
                    local aIn = ag:CreateAnimation("Alpha"); aIn:SetOrder(1); aIn:SetFromAlpha(0); aIn:SetToAlpha(1)
                    local aOut = ag:CreateAnimation("Alpha"); aOut:SetOrder(1); aOut:SetFromAlpha(1); aOut:SetToAlpha(0)
                    p = { tex = tex, ag = ag, tr = tr, aIn = aIn, aOut = aOut, landX = 0, dx = 0 }
                    ag:SetScript("OnLoop", function()
                        if not f:IsShown() then return end
                        DepositObSnow(p.landX)
                        local newX = 8 + math.random() * (obBinCount - 16)
                        p.landX = math.max(4, math.min(obBinCount - 4, newX + p.dx))
                        p.tex:ClearAllPoints()
                        p.tex:SetPoint("TOPLEFT", obStrip, "TOPLEFT", newX, -2)
                    end)
                    obFlakes[i] = p
                end
                local xPos = 8 + ((i - 0.5) / FLAKE_COUNT) * (obBinCount - 16)
                local sz = 2.5 + (((i * 23) % 11) / 10) * 2.0
                local col = SNOW_COLORS[((i - 1) % #SNOW_COLORS) + 1]
                local dur = 4.0 + (((i * 17) % 13) / 12) * 3.2
                local dx = -14 + (((i * 29) % 17) / 16) * 34
                local delay = (((i * 41) % 23) / 23) * dur
                p.dx = dx; p.landX = math.max(4, math.min(obBinCount - 4, xPos + dx))
                p.tex:ClearAllPoints(); p.tex:SetPoint("TOPLEFT", obStrip, "TOPLEFT", xPos, -2)
                p.tex:SetSize(sz, sz); p.tex:SetBlendMode("ADD")
                p.tex:SetVertexColor(col[1], col[2], col[3], col[4]); p.tex:SetAlpha(0); p.tex:Show()
                p.tr:SetOffset(dx, -(STRIP_H - 4)); p.tr:SetDuration(dur); p.tr:SetStartDelay(delay)
                p.aIn:SetDuration(dur * 0.25); p.aIn:SetStartDelay(delay)
                p.aOut:SetDuration(dur * 0.35); p.aOut:SetStartDelay(delay + dur * 0.65)
                if f:IsShown() then p.ag:Play() end
            end

            for i = 1, SIDE_COUNT do
                local isLeft = (i % 2 == 1)
                local host = isLeft and obSideL or obSideR
                local sp = obSides[i]
                if not sp then
                    local tex = host:CreateTexture(nil, "OVERLAY")
                    tex:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
                    local ag = tex:CreateAnimationGroup(); ag:SetLooping("REPEAT")
                    local tr = ag:CreateAnimation("Translation"); tr:SetOrder(1)
                    local aIn = ag:CreateAnimation("Alpha"); aIn:SetOrder(1); aIn:SetFromAlpha(0); aIn:SetToAlpha(1)
                    local aOut = ag:CreateAnimation("Alpha"); aOut:SetOrder(1); aOut:SetFromAlpha(1); aOut:SetToAlpha(0)
                    sp = { tex = tex, ag = ag, tr = tr, aIn = aIn, aOut = aOut }
                    obSides[i] = sp
                end
                local xPos = isLeft and (14 + (((i * 19) % 13) / 12) * 30) or (6 + (((i * 23) % 13) / 12) * 30)
                local dx = (isLeft and -1 or 1) * (8 + (((i * 17) % 11) / 10) * 14)
                local sz = 2.5 + (((i * 29) % 11) / 10) * 2.0
                local col = SNOW_COLORS[((i - 1) % #SNOW_COLORS) + 1]
                local dur = 6.0 + (((i * 13) % 11) / 10) * 3.2
                local delay = (((i * 31) % 19) / 19) * dur
                sp.tex:ClearAllPoints(); sp.tex:SetPoint("TOPLEFT", host, "TOPLEFT", xPos, -8)
                sp.tex:SetSize(sz, sz); sp.tex:SetBlendMode("ADD")
                sp.tex:SetVertexColor(col[1], col[2], col[3], col[4] * 0.85); sp.tex:SetAlpha(0); sp.tex:Show()
                sp.tr:SetOffset(dx, -240); sp.tr:SetDuration(dur); sp.tr:SetStartDelay(delay)
                sp.aIn:SetDuration(dur * 0.20); sp.aIn:SetStartDelay(delay)
                sp.aOut:SetDuration(dur * 0.50); sp.aOut:SetStartDelay(delay + dur * 0.50)
                if f:IsShown() then sp.ag:Play() end
            end
        end

        f:HookScript("OnShow", StartObSnow)
        f:HookScript("OnHide", StopObSnow)
    end

    f:Hide()
    VF:ApplyFontToHierarchy(f)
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

-- ============================================================================
-- Floating Favorites HUD Bar (WeakAura-style) + Zero-Taint HUD Edit Mode Hook
-- ============================================================================
VF.FavoritesHUD = {}
local FavHUD = VF.FavoritesHUD
favHudFrame = nil
local favHudRows = {}
local favHudTicker = nil
local inEditMode = false
local FAV_HUD_W = 276
local FAV_ROW_H = 20

local function CreateFavHudFrame()
    if favHudFrame then return favHudFrame end
    local f = CreateFrame("Frame", "VoyagerForeverFavoritesHUD", UIParent, "BackdropTemplate")
    f:SetSize(FAV_HUD_W, 44)
    f:SetFrameStrata("MEDIUM")
    f:SetFrameLevel(9)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(false)
    f:RegisterForDrag("LeftButton")

    if VF.db and VF.db.favHudPos then
        local p = VF.db.favHudPos
        f:SetPoint(p.point or "TOPRIGHT", UIParent, p.relPoint or "TOPRIGHT", p.x or -220, p.y or -180)
    else
        f:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -220, -180)
    end

    f:SetScript("OnDragStart", function(self)
        if inEditMode then self:StartMoving() end
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local pt, _, relPt, x, y = self:GetPoint()
        if VF.db then VF.db.favHudPos = { point = pt, relPoint = relPt, x = x, y = y } end
    end)

    -- Blizzard Edit Mode style translucent blue mover overlay (shown ONLY during Edit Mode!)
    local em = CreateFrame("Frame", nil, f, "BackdropTemplate")
    em:SetAllPoints(f)
    em:SetFrameLevel(20)
    em:SetBackdrop({
        bgFile   = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = GetCrispEdgeSize(em),
    })
    em:SetBackdropColor(0.10, 0.34, 0.68, 0.52)
    em:SetBackdropBorderColor(0.32, 0.72, 1.00, 0.95)
    local emTxt = em:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    emTxt:SetPoint("CENTER")
    emTxt:SetText("|cffFFFFFFVoyager: " .. (VF.L["TAB_FAV"] or "Favorites") .. " HUD|r")
    em:Hide()
    f.editOverlay = em

    f:Hide()
    VF:ApplyFontToHierarchy(f)
    favHudFrame = f
    if VF.Theme and VF.Theme.ApplyWindowBackdrop then
        VF.Theme:ApplyWindowBackdrop(f, "compact")
    end
    return f
end

local function GetOrCreateFavHudRow(idx)
    if favHudRows[idx] then return favHudRows[idx] end
    local r = CreateFrame("Frame", nil, favHudFrame)
    r:SetSize(FAV_HUD_W, FAV_ROW_H)
    r.bg = r:CreateTexture(nil, "BACKGROUND")
    r.bg:SetAllPoints()
    r.bg:SetColorTexture(0.05, 0.07, 0.11, 0.74)

    r.accent = r:CreateTexture(nil, "ARTWORK")
    r.accent:SetWidth(2)
    r.accent:SetPoint("TOPLEFT", r, "TOPLEFT", 0, 0)
    r.accent:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 0, 0)

    r.star = r:CreateTexture(nil, "OVERLAY")
    r.star:SetSize(10, 10)
    r.star:SetPoint("LEFT", r, "LEFT", 6, 0)
    r.star:SetTexture(STAR_FILLED_TEX)
    r.star:SetVertexColor(0.96, 0.78, 0.25, 0.95)

    r.leftFS = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    r.leftFS:SetPoint("LEFT", r.star, "RIGHT", 5, 0)
    r.leftFS:SetPoint("RIGHT", r, "RIGHT", -78, 0)
    r.leftFS:SetJustifyH("LEFT")
    r.leftFS:SetWordWrap(false)

    r.rightFS = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.rightFS:SetPoint("RIGHT", r, "RIGHT", -6, 0)
    r.rightFS:SetJustifyH("RIGHT")

    VF:ApplyFontToHierarchy(r)
    favHudRows[idx] = r
    return r
end

local function StopFavHudTicker()
    if favHudTicker then favHudTicker:Cancel(); favHudTicker = nil end
end

function FavHUD:Refresh()
    local enabled = (VF.db and VF.db.settings and VF.db.settings.showFavoritesHUD == true)
    if not enabled and not inEditMode then
        if favHudFrame then favHudFrame:Hide() end
        StopFavHudTicker()
        return
    end
    if not enabled and inEditMode then
        if favHudFrame then favHudFrame:Hide() end
        StopFavHudTicker()
        return
    end

    local f = CreateFavHudFrame()
    local L = VF.L
    local transports = (VF.Data and VF.Data.Transports) or {}
    local tc = (VF.Theme and VF.Theme.GetColors and VF.Theme:GetColors()) or nil
    local hBg = (tc and tc.headerBg) or { 0.11, 0.14, 0.22, 0.90 }
    local rBg = (tc and tc.rowBg) or { 0.08, 0.10, 0.16, 0.72 }
    local idx = 0
    local y = 0

    for _, tr in ipairs(transports) do
        local dirs = { { side = "a", from = tr.a and tr.a[1] or "", to = tr.b and tr.b[1] or "" } }
        if not tr.oneWay and tr.b then
            dirs[2] = { side = "b", from = tr.b[1] or "", to = tr.a and tr.a[1] or "" }
        end
        for _, d in ipairs(dirs) do
            local favKey = tr.id .. ":" .. d.side
            if IsRouteFavorite(favKey) then
                idx = idx + 1
                local r = GetOrCreateFavHudRow(idx)
                r:ClearAllPoints()
                r:SetPoint("TOPLEFT", f, "TOPLEFT", 0, y)
                r.leftFS:SetText(string.format("|cffE2E8F0%s|r %s |cffFFFFFF%s|r", d.from, VF.ARROW_ICON, d.to))

                local isOnBoard = VF.Transit and (VF.Transit.activeRideServiceId == tr.id)
                local arrSec, depSec, isTimed = nil, nil, false
                if VF.Transit and VF.Transit.GetNextArrival then
                    arrSec, depSec, isTimed = VF.Transit:GetNextArrival(tr.id, d.side)
                end
                if isOnBoard then
                    r.accent:SetColorTexture(0.24, 0.68, 0.96, 0.95)
                    r.rightFS:SetText("|cff66CCFF" .. L["STATUS_ONBOARD"] .. "|r")
                elseif isTimed and arrSec ~= nil then
                    if arrSec == 0 then
                        r.accent:SetColorTexture(0.22, 0.85, 0.46, 0.95)
                        r.rightFS:SetText("|cff38D975" .. VF:FormatTime(depSec or 0) .. "|r")
                    else
                        local ar, ag, ab = GetAccentRGB()
                        r.accent:SetColorTexture(ar, ag, ab, 0.90)
                        r.rightFS:SetText("|cff66CCFF" .. VF:FormatTime(arrSec) .. "|r")
                    end
                else
                    r.accent:SetColorTexture(0.45, 0.50, 0.58, 0.65)
                    r.rightFS:SetText("|cff718096--|r")
                end
                r:Show()
                y = y - (FAV_ROW_H + 2)
            end
        end
    end

    for i = idx + 1, #favHudRows do favHudRows[i]:Hide() end

    if idx == 0 and not inEditMode then
        f:Hide()
        StopFavHudTicker()
        return
    end

    local totalH = math.max(36, idx * (FAV_ROW_H + 2) - (idx > 0 and 2 or 0))
    f:SetSize(FAV_HUD_W, totalH)
    f:EnableMouse(inEditMode)
    if inEditMode then
        f.editOverlay:Show()
    else
        f.editOverlay:Hide()
    end
    f:Show()

    if not favHudTicker and C_Timer and C_Timer.NewTicker then
        favHudTicker = C_Timer.NewTicker(1.0, function()
            if favHudFrame and favHudFrame:IsShown() then FavHUD:Refresh() end
        end)
    end
end

function FavHUD:ResetPosition()
    if favHudFrame then
        favHudFrame:ClearAllPoints()
        favHudFrame:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -220, -180)
    end
end

local editModeHooked = false
function FavHUD:Init()
    if editModeHooked then return end
    editModeHooked = true

    local function OnEditModeEnter()
        inEditMode = true
        FavHUD:Refresh()
    end
    local function OnEditModeExit()
        inEditMode = false
        FavHUD:Refresh()
    end

    if EventRegistry and EventRegistry.RegisterCallback then
        EventRegistry:RegisterCallback("EditMode.Enter", OnEditModeEnter, FavHUD)
        EventRegistry:RegisterCallback("EditMode.Exit", OnEditModeExit, FavHUD)
    elseif _G.EditModeManagerFrame and _G.EditModeManagerFrame.HookScript then
        _G.EditModeManagerFrame:HookScript("OnShow", OnEditModeEnter)
        _G.EditModeManagerFrame:HookScript("OnHide", OnEditModeExit)
    end

    VF:On("FAVORITES_UPDATED", function() FavHUD:Refresh() end)
    VF:On("TIMETABLE_UPDATED", function() if favHudFrame and favHudFrame:IsShown() then FavHUD:Refresh() end end)
    FavHUD:Refresh()
end

VF:RegisterGameEvent("PLAYER_LOGIN", function()
    if VF.Theme and VF.Theme.RegisterListener then
        VF.Theme:RegisterListener(function()
            ApplyCardThemeVisuals()
            if Card and Card.Refresh and cardFrame and cardFrame:IsShown() then
                Card:Refresh()
            end
        end)
    end
    CreateMinimapButton()
    RegisterBlizzardSettingsPanel()
    if VF.FavoritesHUD and VF.FavoritesHUD.Init then VF.FavoritesHUD:Init() end
    if VF.db and VF.db.settings and VF.db.settings.showTimetableOnLogin == true then
        C_Timer.After(1.5, function()
            Card:ShowMode("local")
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
