-- Voyager: Forever - Core/Init.lua
local ADDON_NAME, VF = ...
_G.VoyagerForever = VF

local legacyGetAddOnMetadata = rawget(_G, "GetAddOnMetadata")
local tocVersion = (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON_NAME, "Version"))
    or (legacyGetAddOnMetadata and legacyGetAddOnMetadata(ADDON_NAME, "Version"))
VF.version = (tocVersion and tocVersion ~= "" and tocVersion) or "1.0.6"
VF.ADDON_NAME = ADDON_NAME
VF.PREFIX = "VYF1"
VF.ARROW_ICON = "|TInterface\\AddOns\\VoyagerForever\\Media\\caret_right.tga:10:10:0:-1:64:64:0:64:0:64:165:185:210|t"
VF.ARROW_ICON_GOLD = "|TInterface\\AddOns\\VoyagerForever\\Media\\caret_right.tga:10:10:0:-1:64:64:0:64:0:64:229:184:66|t"

-- Built-in WoW SoundKitIDs for optional dock arrival alerts (0 external audio files)
VF.ARRIVAL_SOUNDS = {
    { key = "off",       soundId = 0,     labelKey = "SND_OFF" },
    { key = "boat_dock", soundId = 5495,  label = "Boat Docking Warning" },
    { key = "alarm_2",   soundId = 12867, label = "Alarm Clock 2" },
    { key = "alarm_3",   soundId = 12889, label = "Alarm Clock 3" },
    { key = "map_ping",  soundId = 3175,  label = "Map Ping" },
    { key = "bell_toll", soundId = 7234,  label = "Dwarf / Gnome Bell" },
}

function VF:PlayArrivalSound(overrideKey)
    local key = overrideKey or (VF.db and VF.db.settings and VF.db.settings.arrivalSound) or "boat_dock"
    if key == "off" then return end
    for _, opt in ipairs(VF.ARRIVAL_SOUNDS) do
        if opt.key == key and opt.soundId and opt.soundId > 0 then
            if PlaySound then
                pcall(PlaySound, opt.soundId, "Master")
            end
            return
        end
    end
end

-- Locale initialization (defaults to client locale if available, else enUS; supports saved override)
local LOCALE_FALLBACKS = { enGB = "enUS", esMX = "esES" }
local clientLocale = (GetLocale and GetLocale()) or "enUS"
clientLocale = LOCALE_FALLBACKS[clientLocale] or clientLocale
local baseLocale = (VF.Locales and VF.Locales["enUS"]) or {}
local activeLocale = (VF.Locales and VF.Locales[clientLocale]) or baseLocale
VF.L = setmetatable({}, {
    __index = function(_, k)
        return activeLocale[k] or baseLocale[k] or k
    end,
})

function VF:GetLocale()
    local saved = VF.db and VF.db.settings and VF.db.settings.language
    if saved and saved ~= "" and saved ~= "AUTO" and VF.Locales and VF.Locales[saved] then
        return saved
    end
    return "AUTO"
end

function VF:ApplyLocale()
    local saved = VF.db and VF.db.settings and VF.db.settings.language
    local code = (saved and saved ~= "" and saved ~= "AUTO") and saved or clientLocale
    code = LOCALE_FALLBACKS[code] or code
    activeLocale = (VF.Locales and VF.Locales[code]) or baseLocale
end

function VF:SetLocale(code)
    if not VF.db then return end
    VF.db.settings = VF.db.settings or {}
    if not code or code == "" or code == "AUTO" then
        VF.db.settings.language = "AUTO"
    elseif VF.Locales and VF.Locales[code] then
        VF.db.settings.language = code
    end
    self:ApplyLocale()
end

-- ============================================================================
-- Bundled Unicode Font (ő, ű, á, é, etc.) + Zero-Stutter Cold-Boot Pre-warming
-- Skips CJK locales (koKR, zhCN, zhTW) so they keep their native CJK font.
-- ============================================================================
VF.FONT_PATH = "Interface\\AddOns\\VoyagerForever\\Media\\Fonts\\VF_Font.ttf"
local CJK_LOCALES = { koKR = true, zhCN = true, zhTW = true }

function VF:ShouldUseCustomFont()
    local saved = VF.db and VF.db.settings and VF.db.settings.language
    local code = (saved and saved ~= "" and saved ~= "AUTO") and saved or clientLocale
    return not CJK_LOCALES[code]
end

local function PrewarmVoyagerFont()
    if not VF:ShouldUseCustomFont() then return end
    local parent = UIParent or WorldFrame
    if not parent then return end
    local dummy = VF._fontPrewarmDummy
    if not dummy then
        if parent.CreateFontString then
            dummy = parent:CreateFontString(nil, "BACKGROUND")
        else
            local f = CreateFrame("Frame", "VoyagerFontPrewarmFrame", UIParent)
            f:SetSize(1, 1)
            dummy = f:CreateFontString(nil, "BACKGROUND")
        end
        VF._fontPrewarmDummy = dummy
    end
    if dummy then
        dummy:SetSize(1, 1)
        dummy:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", -10, -10)
        dummy:SetAlpha(0)
        dummy:SetFont(VF.FONT_PATH, 11, "")
        dummy:SetText("AaÁáEeÉéIiÍíOoÓóÖöŐőUuÚúÜüŰű0123456789")
    end
end
pcall(PrewarmVoyagerFont)
local prewarmEv = CreateFrame("Frame")
prewarmEv:RegisterEvent("PLAYER_LOGIN")
prewarmEv:SetScript("OnEvent", function(self)
    pcall(PrewarmVoyagerFont)
    self:UnregisterAllEvents()
end)

function VF:ApplyFont(fs, sizeOverride, flagsOverride)
    if not fs or not fs.SetFont or not self:ShouldUseCustomFont() then return end
    local oldText = fs.GetText and fs:GetText()
    local curFont, s, f = fs:GetFont()
    local finalSize = (sizeOverride and sizeOverride > 0) and sizeOverride or ((type(s) == "number" and s >= 8) and s or 11)
    local finalFlags = flagsOverride or (type(f) == "string" and f) or ""
    if not curFont or string.lower(curFont) ~= string.lower(self.FONT_PATH) then
        local ok = fs:SetFont(self.FONT_PATH, finalSize, finalFlags)
        if not ok then
            fs:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", finalSize, finalFlags)
        end
        if oldText and oldText ~= "" and fs.SetText then
            fs:SetText("")
            fs:SetText(oldText)
        end
    end
end

function VF:ApplyFontToHierarchy(rootFrame)
    if not rootFrame or not self:ShouldUseCustomFont() then return end
    local function walk(f)
        if not f then return end
        if f.GetObjectType and f:GetObjectType() == "EditBox" and f.SetFont then
            self:ApplyFont(f)
        end
        if f.GetRegions then
            local regions = { f:GetRegions() }
            for i = 1, #regions do
                local r = regions[i]
                if r and r.GetObjectType and r:GetObjectType() == "FontString" then
                    self:ApplyFont(r)
                end
            end
        end
        if f.GetChildren then
            local children = { f:GetChildren() }
            for i = 1, #children do
                walk(children[i])
            end
        end
    end
    pcall(walk, rootFrame)
end

function VF:Print(msg)
    if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
        DEFAULT_CHAT_FRAME:AddMessage("|cffE5B842[Voyager]|r " .. tostring(msg))
    end
end

function VF:ShortName(fullName)
    if not fullName or fullName == "" then return "" end
    local dash = string.find(fullName, "-", 1, true)
    if dash then return string.sub(fullName, 1, dash - 1) end
    return fullName
end

function VF:GetPlayerFullName()
    local name, realm
    if UnitFullName then
        name, realm = UnitFullName("player")
    end
    name = name or (UnitName and UnitName("player")) or "Unknown"
    realm = (realm and realm ~= "" and realm) or (GetNormalizedRealmName and GetNormalizedRealmName()) or (GetRealmName and GetRealmName()) or "Realm"
    realm = string.gsub(realm, "%s+", "")
    return name .. "-" .. realm
end

-- Ruleset key for Account-wide Shared DB (boats/zeppelins share clock across layers on same ruleset)
function VF:GetRulesetKey()
    local realm = (GetRealmName and GetRealmName()) or "Forever"
    local lower = string.lower(realm)
    if string.find(lower, "pvp", 1, true) then
        return "PVP"
    elseif string.find(lower, "rp", 1, true) then
        return "RP"
    elseif string.find(lower, "hc", 1, true) or string.find(lower, "hardcore", 1, true) then
        return "HC"
    end
    return "NORMAL"
end

-- Deterministic FNV-1a 32-bit hash (pure Lua 5.1, no bitop dependency)
local function FNV1a32(str)
    str = tostring(str or "")
    local h = 2166136261
    for i = 1, #str do
        local b = string.byte(str, i)
        -- Pure Lua XOR for 8-bit byte with low 8 bits of h
        local lo = h % 256
        local hi = h - lo
        local x = 0
        local p = 1
        for _ = 1, 8 do
            local b1 = lo % 2
            local b2 = b % 2
            if b1 ~= b2 then x = x + p end
            lo = (lo - b1) / 2
            b = (b - b2) / 2
            p = p * 2
        end
        h = ((hi + x) * 16777619) % 4294967296
    end
    return h
end

function VF:Hash4(str)
    return string.format("%04x", FNV1a32(str) % 65536)
end

function VF:Hash6(str)
    return string.format("%06x", FNV1a32(str) % 16777216)
end

function VF:FormatTime(sec)
    sec = math.max(0, math.floor((tonumber(sec) or 0) + 0.5))
    local m = math.floor(sec / 60)
    local s = sec % 60
    if m > 0 then
        return string.format("%d:%02d", m, s)
    end
    return string.format("%ds", s)
end

-- Lightweight Game Event & Internal Event Bus
local eventFrame = CreateFrame("Frame")
local gameHandlers = {}
local busHandlers = {}

eventFrame:SetScript("OnEvent", function(_, event, ...)
    local list = gameHandlers[event]
    if not list then return end
    for i = 1, #list do
        local ok, err = pcall(list[i], ...)
        if not ok and VF.db and VF.db.settings and VF.db.settings.debug then
            VF:Print("|cffF56565Event error (" .. tostring(event) .. "):|r " .. tostring(err))
        end
    end
end)

function VF:RegisterGameEvent(event, fn)
    if not event or type(fn) ~= "function" then return end
    if not gameHandlers[event] then
        gameHandlers[event] = {}
        pcall(eventFrame.RegisterEvent, eventFrame, event)
    end
    gameHandlers[event][#gameHandlers[event] + 1] = fn
end

function VF:On(event, fn)
    if not event or type(fn) ~= "function" then return end
    busHandlers[event] = busHandlers[event] or {}
    busHandlers[event][#busHandlers[event] + 1] = fn
end

function VF:Emit(event, ...)
    local list = busHandlers[event]
    if not list then return end
    for i = 1, #list do
        pcall(list[i], ...)
    end
end

VF.ENABLE_POLY_DEV_TOOL = false -- Dev-only pier polygon recorder (/vf poly); keep false in release builds

-- Slash Commands (/vf and /voyager)
SLASH_VOYAGERFOREVER1 = "/vf"
SLASH_VOYAGERFOREVER2 = "/voyager"
SlashCmdList["VOYAGERFOREVER"] = function(msg)
    local cmd = string.lower(strtrim(msg or ""))
    if cmd == "" or cmd == "toggle" or cmd == "show" then
        if VF.TimetableCard and VF.TimetableCard.Toggle then
            VF.TimetableCard:Toggle("local")
        end
    elseif cmd == "all" or cmd == "world" then
        if VF.TimetableCard and VF.TimetableCard.ShowMode then
            VF.TimetableCard:ShowMode("all")
        end
    elseif cmd == "fav" or cmd == "favorites" or cmd == "favourites" then
        if VF.TimetableCard and VF.TimetableCard.ShowMode then
            VF.TimetableCard:ShowMode("fav")
        end
    elseif cmd == "settings" or cmd == "config" or cmd == "options" then
        if VF.Settings and VF.Settings.Toggle then
            VF.Settings:Toggle()
        end
    elseif cmd == "welcome" or cmd == "wizard" or cmd == "onboarding" then
        if VF.Onboarding and VF.Onboarding.Show then
            VF.Onboarding:Show()
        end
    elseif cmd == "status" then
        local count, fresh, stale, old = 0, 0, 0, 0
        local now = GetServerTime()
        local sightings = VF.Database and VF.Database:GetSightingsTable() or {}
        for _, s in pairs(sightings) do
            local age = now - (s.seenAt or 0)
            if age <= 21600 then
                count = count + 1
                if age <= 2700 then
                    fresh = fresh + 1
                elseif age <= 7200 then
                    stale = stale + 1
                else
                    old = old + 1
                end
            end
        end
        local stats = (VF.Gossip and VF.Gossip.GetStats and VF.Gossip:GetStats()) or {}
        VF:Print(string.format("v%s | Ruleset: %s | Routes: %d (%d fresh, %d stale, %d rough) | YELLs/1h: %d/%d | RX: %d | Peers: %d | Whispers: %d/%d",
            VF.version, VF:GetRulesetKey(), count, fresh, stale, old,
            stats.yellsLastHour or 0, stats.yellHourlyMax or 6, stats.rxCount or 0,
            stats.peerBookCount or 0, stats.whisperTx or 0, stats.whisperRx or 0))
    elseif cmd == "peers" then
        local info = (VF.Gossip and VF.Gossip.GetPeerDebugInfo and VF.Gossip:GetPeerDebugInfo()) or {}
        VF:Print(string.format("Peers: %d known | Candidates: %d queued | Probed today: %d | Fresh routes: %d | Whispers TX/RX: %d/%d",
            info.peerBookCount or 0, info.candidateCount or 0, info.probedToday or 0,
            info.freshRoutes or 0, info.whisperTx or 0, info.whisperRx or 0))
        if info.recentPeers and #info.recentPeers > 0 then
            local parts = {}
            for i = 1, math.min(10, #info.recentPeers) do
                local p = info.recentPeers[i]
                local mins = math.max(0, math.floor((GetServerTime() - (p.ts or 0)) / 60))
                parts[#parts + 1] = string.format("%s (%dm)", tostring(p.name), mins)
            end
            VF:Print("Recent peers: " .. table.concat(parts, ", "))
        end
    elseif cmd == "drift" then
        if VF.Transit and VF.Transit.PrintDriftReport then
            VF.Transit:PrintDriftReport()
        end
    elseif cmd == "reset" then
        if VF.db then
            VF.db.cardPos = nil
            VF.db.barPos = nil
        end
        if VF.TimetableCard and VF.TimetableCard.ResetPosition then VF.TimetableCard:ResetPosition() end
        if VF.TimerBar and VF.TimerBar.ResetPosition then VF.TimerBar:ResetPosition() end
        VF:Print(VF.L["CMD_RESET_DONE"])
    elseif cmd == "clear" then
        if VF.Database then
            local rs = VF:GetRulesetKey()
            if VF.db and VF.db.sightings then VF.db.sightings[rs] = {} end
            VF:Emit("TIMETABLE_UPDATED")
            VF:Print("Cleared local sightings for ruleset " .. rs .. ".")
        end
    elseif cmd == "debug" then
        if VF.db and VF.db.settings then
            VF.db.settings.debug = not VF.db.settings.debug
            VF:Print("Debug mode: " .. tostring(VF.db.settings.debug))
        end
    elseif string.sub(cmd, 1, 6) == "season" then
        local arg = string.lower(strtrim(string.sub(msg or "", 7)))
        local valid = { winter = true, newyear = true, spring = true, springday = true, springnight = true, summer = true, summerday = true, summernight = true, autumn = true, autumnday = true, autumnnight = true, halloween = true, off = true, auto = true }
        if arg == "" then
            -- Cycle through seasonal themes for quick visual preview
            local order = { "winter", "newyear", "springday", "springnight", "summerday", "summernight", "autumnday", "autumnnight", "halloween", "off" }
            local cur = VF._debugSeasonOverride or "auto"
            local nextIdx = 1
            for i, k in ipairs(order) do
                if k == cur then nextIdx = (i % #order) + 1; break end
            end
            arg = order[nextIdx]
        end
        if not valid[arg] then
            VF:Print("Usage: /vf season [winter|newyear|springday|springnight|summerday|summernight|autumnday|autumnnight|halloween|auto|off]")
            return
        end
        VF._debugSeasonOverride = arg
        if VF.TimetableCard then
            if VF.TimetableCard.Show then VF.TimetableCard:Show() end
            if VF.TimetableCard.ApplySeasonEffect then VF.TimetableCard:ApplySeasonEffect(arg) end
        end
        if _G.VoyagerForeverTimerBar and _G.VoyagerForeverTimerBar._refreshBarSnow and _G.VoyagerForeverTimerBar:IsShown() then
            _G.VoyagerForeverTimerBar._refreshBarSnow(true)
        end
        VF:Print("Seasonal effect preview: |cffE5B842" .. arg .. "|r")
    elseif cmd == "testbar" then
        if VF.TimerBar and VF.TimerBar.Update then
            VF._testBarUntil = GetTime() + 25
            VF.TimerBar:Update({
                kind = "boat",
                title = VF.L["KIND_BOAT"] .. " " .. VF.ARROW_ICON_GOLD .. " Auberdine",
                caption = string.format(VF.L["ARRIVES_IN_FMT"], "2:15"),
                remainingSec = 135,
                totalDuration = 180,
                progress = 0.25,
                isRiding = true,
                isBoarding = false,
            })
            if _G.VoyagerForeverTimerBar and _G.VoyagerForeverTimerBar._refreshBarSnow then
                _G.VoyagerForeverTimerBar._refreshBarSnow(true)
            end
            VF:Print("Showing preview Boat Timer Bar for 25s.")
            if C_Timer and C_Timer.After then
                C_Timer.After(25.2, function()
                    VF._testBarUntil = nil
                    if VF.Transit and not VF.Transit.activeRideServiceId and VF.TimerBar and VF.TimerBar.Hide then
                        VF.TimerBar:Hide(true)
                    end
                end)
            end
        end
    elseif VF.ENABLE_POLY_DEV_TOOL and string.sub(cmd, 1, 4) == "poly" then
        -- TEMPORARY DEV TOOL: 4-corner pier polygon recorder (remove once all piers are mapped)
        local arg = strtrim(string.sub(msg or "", 5))
        local lowArg = string.lower(arg)
        VF._polyBuf = VF._polyBuf or {}

        local function ShowPolyExportWindow()
            if not VF._polyWin then
                local f = CreateFrame("Frame", "VoyagerPolyExportFrame", UIParent, "BackdropTemplate")
                f:SetSize(560, 260)
                f:SetPoint("CENTER")
                f:SetFrameStrata("DIALOG")
                f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
                f:SetScript("OnDragStart", f.StartMoving); f:SetScript("OnDragStop", f.StopMovingOrSizing)
                f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
                f:SetBackdropColor(0.06, 0.08, 0.12, 0.96)
                f:SetBackdropBorderColor(0.85, 0.68, 0.25, 0.9)
                local t = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
                t:SetPoint("TOPLEFT", 10, -8); t:SetText("|cffE5B842Voyager /vf poly Export (Ctrl+A, Ctrl+C)|r")
                local xBtn = CreateFrame("Button", nil, f)
                xBtn:SetSize(22, 22); xBtn:SetPoint("TOPRIGHT", -6, -4)
                local xt = xBtn:CreateFontString(nil, "OVERLAY", "GameFontNormal"); xt:SetPoint("CENTER"); xt:SetText("|cffA0AEC0x|r")
                xBtn:SetScript("OnClick", function() f:Hide() end)
                local clrBtn = CreateFrame("Button", nil, f, "BackdropTemplate")
                clrBtn:SetSize(74, 18); clrBtn:SetPoint("RIGHT", xBtn, "LEFT", -6, 0)
                clrBtn:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
                clrBtn:SetBackdropColor(0.25, 0.10, 0.10, 0.9); clrBtn:SetBackdropBorderColor(0.85, 0.35, 0.35, 0.8)
                local ct = clrBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); ct:SetPoint("CENTER"); ct:SetText("Clear All")
                clrBtn:SetScript("OnClick", function()
                    VF._polyBuf = {}
                    if VF.db then VF.db.polyExport = {} end
                    f._lockedText = ""
                    f.eb:SetText("")
                    VF:Print("Poly export list cleared.")
                end)
                local sf = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
                sf:SetPoint("TOPLEFT", 10, -30); sf:SetPoint("BOTTOMRIGHT", -30, 10)
                local eb = CreateFrame("EditBox", nil, sf)
                eb:SetMultiLine(true); eb:SetAutoFocus(false); eb:SetFontObject(ChatFontNormal)
                eb:SetWidth(510); eb:SetScript("OnEscapePressed", function() eb:ClearFocus(); f:Hide() end)
                eb:SetScript("OnTextChanged", function(self, userInput)
                    if userInput and f._lockedText ~= nil then
                        self:SetText(f._lockedText)
                        self:HighlightText()
                    end
                end)
                sf:SetScrollChild(eb)
                f.eb = eb
                VF._polyWin = f
            end
            local list = (VF.db and VF.db.polyExport) or {}
            local txt = table.concat(list, "\n")
            VF._polyWin._lockedText = txt
            VF._polyWin.eb:SetText(txt)
            VF._polyWin:Show()
            VF._polyWin.eb:HighlightText()
        end

        if lowArg == "reset" then
            VF._polyBuf = {}
            VF._polyLabel = nil
            VF:Print("Poly buffer cleared (0 pts).")
        elseif lowArg == "undo" then
            if #VF._polyBuf > 0 then
                table.remove(VF._polyBuf)
                VF:Print(string.format("Removed last corner (%d pts left).", #VF._polyBuf))
            else
                VF:Print("Poly buffer is empty.")
            end
        elseif lowArg == "clearall" then
            VF._polyBuf = {}
            VF._polyLabel = nil
            if VF.db then VF.db.polyExport = {} end
            VF:Print("All saved poly exports cleared.")
        elseif lowArg == "show" then
            ShowPolyExportWindow()
        elseif lowArg == "close" or lowArg == "done" or lowArg == "end" then
            local p = VF._polyBuf
            if #p < 3 then
                VF:Print("|cffF56565Need at least 3 points to close a polygon!|r (currently " .. #p .. ")")
                return
            end
            local ptsStr = {}
            for i = 1, #p do
                ptsStr[#ptsStr + 1] = string.format("{%.1f, %.1f}", p[i][1], p[i][2])
            end
            local label = VF._polyLabel or ((GetSubZoneText and GetSubZoneText() ~= "" and GetSubZoneText()) or (GetRealZoneText and GetRealZoneText()) or "pier")
            local line = string.format('{ name = "%s", inst = %d, ordered = true, pts = { %s } },',
                label, p[1][3], table.concat(ptsStr, ", "))
            if VF.db then
                VF.db.polyExport = VF.db.polyExport or {}
                VF.db.polyExport[#VF.db.polyExport + 1] = line
            end
            VF._polyBuf = {}
            VF._polyLabel = nil
            VF:Print(string.format("|cff38D975Closed %d-point polygon!|r Use |cff66CCFF/vf poly show|r to copy.", #p))
            ShowPolyExportWindow()
        else
            if arg ~= "" then VF._polyLabel = arg end
            local ok, x, y, _, inst = pcall(UnitPosition, "player")
            if not ok or type(x) ~= "number" or type(y) ~= "number" then
                VF:Print("|cffF56565UnitPosition unavailable here.|r")
                return
            end
            local rx = math.floor(x * 10 + 0.5) / 10
            local ry = math.floor(y * 10 + 0.5) / 10
            VF._polyBuf[#VF._polyBuf + 1] = { rx, ry, inst or 0 }
            local n = #VF._polyBuf
            VF:Print(string.format("Poly corner #%d recorded: (%.1f, %.1f) [inst %d] — type |cff66CCFF/vf poly close|r when done.", n, rx, ry, inst or 0))
        end
    else
        VF:Print(VF.L["CMD_HELP"])
    end
end
