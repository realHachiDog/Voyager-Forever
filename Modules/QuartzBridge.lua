-- Voyager: Forever - Modules/QuartzBridge.lua
-- Optional Quartz (Quartz3) display bridge.
--
-- When Quartz is loaded and the "useQuartzBars" setting is enabled:
--   * Boat / Zeppelin / Airship / Deeprun Tram ride + dock countdowns are pushed into
--     Quartz's Mirror module as external timers (Mirror.ExternalTimers, the documented
--     hook that Quartz's own /qt Timer module uses).
--   * Flight Master durations are shown on the Quartz Player cast bar through the
--     Quartz Flight module (Flight:BeginFlight), exactly like Quartz's InFlight support.
--   * Voyager's own floating bar is suppressed for anything Quartz displays.
-- Untimed routes, World Refresh warnings, or a missing/disabled Quartz module always fall
-- back to the built-in Voyager bar. Quartz is looked up lazily at runtime: no libraries are
-- bundled, and nothing changes when Quartz is not installed.

local _, VF = ...
local Bar = VF.TimerBar
if not Bar or not Bar.UpdateMulti or not Bar.Hide then return end

VF.QuartzBridge = {}
local QB = VF.QuartzBridge

local origUpdateMulti = Bar.UpdateMulti
local origHide = Bar.Hide

local DRIFT_TOLERANCE = 2.5 -- seconds; ignore +/-1s integer rounding jitter from the engines
local FLASH_DURATION  = 6   -- seconds; "Arriving now!" notice after a ride ends

local ICONS = {
    boat     = "Interface\\Icons\\INV_Misc_Spyglass_03",
    zeppelin = "Interface\\Icons\\INV_Misc_Spyglass_03",
    airship  = "Interface\\Icons\\INV_Misc_Spyglass_03",
    tram     = "Interface\\Icons\\INV_Misc_PocketWatch_01",
    flight   = "Interface\\Icons\\Ability_Mount_Gryphon_01",
    default  = "Interface\\Icons\\INV_Misc_PocketWatch_01",
}

-- Same palette as the native bar (UI/TransitTimerBar.lua ApplyBarVisuals)
local COLORS = {
    boarding = { 0.22, 0.85, 0.46 },
    riding   = { 0.24, 0.68, 0.96 },
    waiting  = { 0.90, 0.72, 0.25 },
}

local activeTimers = {}  -- [timerName] = { endTime = n, colorKey = s, flash = bool }
local flightState  = nil -- { endTime = n, mode = "cast"|"mirror", duration = obj, name = s }
local tramPill     = nil
local pendingPill  = nil
local pillAnchorScheduled = false

-- ---------------------------------------------------------------------------
-- Quartz lookup helpers
-- ---------------------------------------------------------------------------
local function IsBridgeEnabled()
    local s = VF.db and VF.db.settings
    return not (s and s.useQuartzBars == false)
end

local function GetSharedMedia()
    local LS = rawget(_G, "LibStub")
    if type(LS) ~= "table" then return nil end
    local ok, media = pcall(LS, "LibSharedMedia-3.0", true)
    if ok and type(media) == "table" then return media end
    return nil
end

local function GetQuartz()
    local LS = rawget(_G, "LibStub")
    if type(LS) ~= "table" then return nil end
    local AceAddon = LS("AceAddon-3.0", true)
    if not AceAddon or not AceAddon.GetAddon then return nil end
    local ok, Q = pcall(AceAddon.GetAddon, AceAddon, "Quartz3", true)
    if not ok or type(Q) ~= "table" then return nil end
    return Q
end

local function GetEnabledModule(Q, name)
    if not Q or not Q.GetModule then return nil end
    local ok, mod = pcall(Q.GetModule, Q, name, true)
    if not ok or type(mod) ~= "table" then return nil end
    if mod.IsEnabled and not mod:IsEnabled() then return nil end
    return mod
end

local function GetMirror(Q)
    local m = GetEnabledModule(Q, "Mirror")
    if m and type(m.ExternalTimers) == "table" and m.UpdateBars then return m end
    return nil
end

function QB:IsAvailable()
    return IsBridgeEnabled() and GetQuartz() ~= nil
end

-- ---------------------------------------------------------------------------
-- Mirror external timers
-- NOTE: Mirror.ExternalTimers has an auto-creating __index metamethod, so ONLY
-- rawget/rawset are used here (a plain read would insert an empty, invalid entry).
-- ---------------------------------------------------------------------------
local function SetMirrorTimer(mirror, name, startTime, endTime, icon, color)
    rawset(mirror.ExternalTimers, name, {
        startTime = startTime,
        endTime   = endTime,
        icon      = icon,
        color     = color,
    })
end

local function RemoveMirrorTimer(mirror, name)
    if mirror and rawget(mirror.ExternalTimers, name) then
        rawset(mirror.ExternalTimers, name, nil)
        return true
    end
    return false
end

local function PickColorKey(item)
    if item.isBoarding then return "boarding" end
    if item.isRiding then return "riding" end
    return "waiting"
end

local function GetShortBoardingTag()
    local fmt = VF.L and VF.L["BOARDING_FMT"]
    if type(fmt) ~= "string" or fmt == "" then
        return "Boarding"
    end
    local tag = string.match(fmt, "^(.-)[!]") or string.match(fmt, "^(.-)\239\188\129") or fmt
    tag = string.gsub(tag, "^\194\161", "")
    tag = string.gsub(tag, "^%s+", "")
    tag = string.gsub(tag, "%s+$", "")
    if tag == "" then return "Boarding" end
    return tag
end

local function FormatMirrorTitle(item)
    local title = item.title or ""
    if item.isBoarding and item.remainingSec ~= nil then
        return title .. " [" .. GetShortBoardingTag() .. "]"
    end
    return title
end

-- ---------------------------------------------------------------------------
-- Quartz-styled Deeprun Tram Platform Status Pill
-- ---------------------------------------------------------------------------
local function EnsureTramPill()
    if tramPill then return tramPill end
    local p = CreateFrame("Frame", "VoyagerQuartzTramPill", UIParent, "BackdropTemplate")
    p:SetFrameStrata("MEDIUM")
    p:EnableMouse(false)
    p:SetBackdrop({
        bgFile   = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = 1,
        tile     = true,
        tileSize = 16,
    })
    p:SetBackdropColor(0, 0, 0, 0.85)

    local fill = p:CreateTexture(nil, "ARTWORK")
    fill:SetPoint("TOPLEFT", p, "TOPLEFT", 1, -1)
    fill:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -1, 1)
    p.fill = fill

    local txt = p:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    txt:SetPoint("CENTER", p, "CENTER", 0, 0)
    p.text = txt

    p:Hide()
    tramPill = p
    return p
end

local function HideTramPill()
    pendingPill = nil
    if tramPill then
        tramPill:Hide()
    end
end

local function FindMirrorAnchor(mdb)
    local bar1 = rawget(_G, "QuartzMirrorBar1")
    local lastVisible = nil
    for i = 1, 8 do
        local bar = rawget(_G, "QuartzMirrorBar" .. tostring(i))
        if bar and bar.IsShown and bar:IsShown() then
            lastVisible = bar
        end
    end
    if mdb and mdb.mirroranchor == "free" then
        if mdb.mirrorgrowdirection == "down" then
            return bar1, "BOTTOM", "TOP", 1
        end
        return bar1, "TOP", "BOTTOM", -1
    end
    local pos = (mdb and mdb.mirrorposition) or "topleft"
    if pos == "top" or pos == "topleft" or pos == "topright" or pos == "leftup" or pos == "rightup" then
        return (lastVisible or bar1), "BOTTOM", "TOP", 1
    end
    return (lastVisible or bar1), "TOP", "BOTTOM", -1
end

local function ApplyTramPill(Q, mirror, text, isSwap)
    local pill = EnsureTramPill()
    local mdb = mirror and mirror.db and mirror.db.profile
    local Player = GetEnabledModule(Q, "Player")
    local scale = (Player and Player.db and Player.db.profile and Player.db.profile.scale) or 1
    local media = GetSharedMedia()

    local tex = "Interface\\TargetingFrame\\UI-StatusBar"
    if media and mdb and mdb.mirrortexture then
        local okT, fetched = pcall(media.Fetch, media, "statusbar", mdb.mirrortexture)
        if okT and type(fetched) == "string" and fetched ~= "" then
            tex = fetched
        end
    end
    pill.fill:SetTexture(tex)

    local fontSize = math.max(10, ((mdb and mdb.mirrorfontsize) or 11) - 1)
    local fontPath = nil
    if media and mdb and mdb.mirrorfont then
        local okF, fetched = pcall(media.Fetch, media, "font", mdb.mirrorfont)
        if okF and type(fetched) == "string" and fetched ~= "" then
            fontPath = fetched
        end
    end
    if fontPath then
        pill.text:SetFont(fontPath, fontSize)
    else
        local curFont, _, curFlags = pill.text:GetFont()
        if curFont then
            pill.text:SetFont(curFont, fontSize, curFlags)
        end
    end
    pill.text:SetTextColor(1, 1, 1)
    pill.text:SetShadowColor(0, 0, 0, 1)
    pill.text:SetShadowOffset(0.8, -0.8)
    pill.text:SetText(text)

    if isSwap then
        pill.fill:SetVertexColor(0.75, 0.16, 0.16, 0.92)
        pill:SetBackdropBorderColor(0.96, 0.30, 0.30, 0.95)
    else
        pill.fill:SetVertexColor(0.14, 0.58, 0.30, 0.90)
        pill:SetBackdropBorderColor(0.22, 0.85, 0.46, 0.95)
    end

    local w = math.max((mdb and mdb.mirrorwidth) or 200, math.ceil((pill.text:GetStringWidth() or 180) + 18))
    local h = math.max(18, math.floor(((mdb and mdb.mirrorheight) or 16) * 0.88))
    pill:SetSize(w, h)
    pill:SetScale(scale)
    pill:SetAlpha((mdb and mdb.mirroralpha) or 1)

    local anchorBar, selfPoint, relPoint, dirSign = FindMirrorAnchor(mdb)
    if anchorBar and anchorBar.IsShown and anchorBar:IsShown() then
        local gap = math.max(2, ((mdb and mdb.mirrorspacing) or 1) + 1) * dirSign
        pill:ClearAllPoints()
        pill:SetPoint(selfPoint, anchorBar, relPoint, 0, gap)
        pill:Show()
    else
        pill:Hide()
    end
end

local function UpdateTramPill(Q, mirror, items, s)
    local first = items and #items == 1 and items[1] or nil
    if not first or first.isRefreshWarning or not first.subPillText or first.subPillText == "" or s.showTramPlatformPill == false then
        HideTramPill()
        return
    end
    pendingPill = {
        text   = first.subPillText,
        isSwap = first.subPillIsSwap and true or false,
    }
    ApplyTramPill(Q, mirror, pendingPill.text, pendingPill.isSwap)
    if C_Timer and C_Timer.After and not pillAnchorScheduled then
        pillAnchorScheduled = true
        C_Timer.After(0, function()
            pillAnchorScheduled = false
            if not pendingPill or not IsBridgeEnabled() then return end
            local qNow = GetQuartz()
            local mNow = GetMirror(qNow)
            if not qNow or not mNow then
                HideTramPill()
                return
            end
            ApplyTramPill(qNow, mNow, pendingPill.text, pendingPill.isSwap)
        end)
    end
end

-- ---------------------------------------------------------------------------
-- Clearing
-- ---------------------------------------------------------------------------
local function StopFlight(Q)
    if not flightState then return end
    local st = flightState
    flightState = nil
    Q = Q or GetQuartz()
    if not Q then return end
    if st.mode == "cast" then
        local Player = Q.GetModule and select(2, pcall(Q.GetModule, Q, "Player", true))
        local pb = type(Player) == "table" and Player.Bar
        -- Only fade the cast bar if it is still running OUR flight timer (never cut a real spell cast)
        if pb and pb.duration == st.duration and (pb.casting or pb.channeling) then
            pb.casting, pb.channeling = nil, nil
            pb.fadeOut = true
            pb.stopTime = GetTime()
        end
    elseif st.mode == "mirror" and st.name then
        local mirror = GetMirror(Q)
        if RemoveMirrorTimer(mirror, st.name) then mirror:UpdateBars() end
    end
end

local function ClearTransitTimers(Q, includeFlash)
    if not next(activeTimers) then return end
    local mirror = GetMirror(Q or GetQuartz())
    local changed = false
    local now = GetTime()
    for name, st in pairs(activeTimers) do
        if includeFlash or not st.flash or st.endTime <= now then
            if RemoveMirrorTimer(mirror, name) then changed = true end
            activeTimers[name] = nil
        end
    end
    if changed then mirror:UpdateBars() end
end

function QB:ClearAll()
    HideTramPill()
    if not next(activeTimers) and not flightState then return end
    local Q = GetQuartz()
    ClearTransitTimers(Q, true)
    StopFlight(Q)
end

-- ---------------------------------------------------------------------------
-- Routing
-- ---------------------------------------------------------------------------
local function RouteTransitItems(mirror, items)
    local now = GetTime()
    local seen = {}
    local hasRealTimer = false
    local changed = false

    for _, item in ipairs(items) do
        local title = item.title or ""
        local icon = ICONS[item.kind or ""] or ICONS.default
        if item.remainingSec == nil then
            -- One-shot "Arriving now!" notice (ride just ended)
            local name = title .. ": " .. (item.caption or "")
            seen[name] = true
            if not activeTimers[name] then
                SetMirrorTimer(mirror, name, now, now + FLASH_DURATION, icon, COLORS.boarding)
                activeTimers[name] = { endTime = now + FLASH_DURATION, colorKey = "boarding", flash = true }
                changed = true
            end
        else
            local rem = math.max(0, tonumber(item.remainingSec) or 0)
            if rem == 0 and item.isBoarding then
                rem = 0.5
            end
            if rem > 0 then
                hasRealTimer = true
                local name = FormatMirrorTitle(item)
                local total = math.max(rem, tonumber(item.totalDuration) or rem)
                local newEnd = now + rem
                local colorKey = PickColorKey(item)
                local cur = activeTimers[name]
                seen[name] = true
                if not cur or cur.flash or cur.colorKey ~= colorKey
                    or math.abs(cur.endTime - newEnd) > DRIFT_TOLERANCE
                    or not rawget(mirror.ExternalTimers, name) then
                    SetMirrorTimer(mirror, name, newEnd - total, newEnd, icon, COLORS[colorKey])
                    activeTimers[name] = { endTime = newEnd, colorKey = colorKey }
                    changed = true
                end
            end
        end
    end

    for name, st in pairs(activeTimers) do
        local expiredFlash = st.flash and (hasRealTimer or st.endTime <= now)
        if (not st.flash and not seen[name]) or expiredFlash then
            RemoveMirrorTimer(mirror, name)
            activeTimers[name] = nil
            changed = true
        end
    end

    if changed then mirror:UpdateBars() end
end

local function IsInFlightLoaded()
    if C_AddOns and C_AddOns.IsAddOnLoaded then
        return C_AddOns.IsAddOnLoaded("InFlight") and true or false
    end
    return rawget(_G, "InFlight") ~= nil
end

-- Returns true when Quartz is now displaying the flight
local function HandleFlight(Q, item)
    if item.isUnknownDuration then return false end
    local rem = math.max(0, tonumber(item.remainingSec) or 0)
    if rem <= 0 then return flightState ~= nil end
    local now = GetTime()
    local newEnd = now + rem
    if flightState and math.abs(flightState.endTime - newEnd) <= DRIFT_TOLERANCE then
        return true
    end
    local destName = item.destName or item.title or ""

    -- 1) Preferred: Quartz Flight module -> Player cast bar (same path Quartz uses for InFlight)
    local Player = GetEnabledModule(Q, "Player")
    local Flight = GetEnabledModule(Q, "Flight")
    if Player and Player.Bar and Flight and Flight.BeginFlight and not IsInFlightLoaded()
        and C_DurationUtil and C_DurationUtil.CreateDuration then
        local ok = pcall(Flight.BeginFlight, Flight, rem, destName)
        if ok and Player.Bar.duration then
            if flightState and flightState.mode == "mirror" then StopFlight(Q) end
            flightState = { endTime = newEnd, mode = "cast", duration = Player.Bar.duration }
            return true
        end
    end

    -- 2) Fallback: a Mirror external timer
    local mirror = GetMirror(Q)
    if mirror then
        local name = item.title or destName
        local total = math.max(rem, tonumber(item.totalDuration) or rem)
        if flightState and flightState.name and flightState.name ~= name then
            RemoveMirrorTimer(mirror, flightState.name)
        end
        SetMirrorTimer(mirror, name, newEnd - total, newEnd, ICONS.flight, COLORS.riding)
        mirror:UpdateBars()
        flightState = { endTime = newEnd, mode = "mirror", name = name }
        return true
    end
    return false
end

-- ---------------------------------------------------------------------------
-- TimerBar wrappers
-- ---------------------------------------------------------------------------
function Bar:UpdateMulti(items)
    if not items or #items == 0 then return end
    if not IsBridgeEnabled() then
        QB:ClearAll()
        return origUpdateMulti(self, items)
    end
    local Q = GetQuartz()
    if not Q then
        HideTramPill()
        return origUpdateMulti(self, items)
    end

    local s = (VF.db and VF.db.settings) or {}
    local first = items[1]

    if first.kind == "flight" then
        ClearTransitTimers(Q, true)
        HideTramPill()
        if s.showFlightTimer ~= false and HandleFlight(Q, first) then
            return origHide(self, true)
        end
        StopFlight(Q)
        return origUpdateMulti(self, items)
    end

    StopFlight(Q)

    -- Same visibility rules as the native bar; the native path then hides itself
    local blocked = (s.showTimerBar == false) or (not first.isRiding and s.showDockCountdown == false)
    local mirror = GetMirror(Q)
    if blocked or first.isRefreshWarning or not mirror then
        ClearTransitTimers(Q, false)
        HideTramPill()
        return origUpdateMulti(self, items)
    end

    local quartzItems, nativeItems = {}, {}
    for _, item in ipairs(items) do
        if item.isUntimed or item.noSchedule then
            nativeItems[#nativeItems + 1] = item
        else
            quartzItems[#quartzItems + 1] = item
        end
    end

    RouteTransitItems(mirror, quartzItems)
    if #nativeItems > 0 then
        HideTramPill()
        return origUpdateMulti(self, nativeItems)
    end
    UpdateTramPill(Q, mirror, quartzItems, s)
    return origHide(self, true)
end

function Bar:Hide(force)
    if force or not (VF._testBarUntil and GetTime() < VF._testBarUntil) then
        HideTramPill()
        if next(activeTimers) or flightState then
            local Q = GetQuartz()
            ClearTransitTimers(Q, false) -- keep the short "Arriving now!" notice alive
            StopFlight(Q)
        end
    end
    return origHide(self, force)
end
