-- Voyager: Forever - Core/GossipEngine.lua
-- v1.6 P2P Epidemic Gossip Protocol (VYF1)
-- 100% invisible transports: GUILD, PARTY/RAID/INSTANCE_CHAT, YELL (~300 yd), WHISPER, BNSendGameData.
-- Implements: 3-Tier Trust + 45m Tier 1 Decay, 2/4-Peer Quorum, Silent Drift Zeroing,
-- Trickle k=2 (YELL) / k=1 (GUILD/PARTY), Pending-Set Delta Coalescing, Geographic Relay,
-- Echo-Confirmed Store-Carry-Forward, and 6 Hard Transport Circuit Breakers.

local _, VF = ...
VF.Gossip = {}
local Gossip = VF.Gossip

local PREFIX            = VF.PREFIX or "VYF1"
local MAX_FRAME_BYTES   = 230
local MAX_AGE_SEC       = 7200  -- 2h hard TTL for P2P relay & verified hashing
local LOCAL_MAX_AGE_SEC = 21600 -- 6h local rough-estimate retention (shown in red, never relayed)
local FRESH_AGE_SEC     = 2700  -- 45m FRESH / Tier 1 decay
local DRIFT_SNAP_AGE    = 1200  -- 20m silent drift-zeroing
local PHASE_TOLERANCE   = 5     -- ±5s phase match = ALREADY_KNOWN
local YELL_MIN_INTERVAL = 180   -- 1 normal/relay YELL / 3 min
local YELL_CARRY_MIN    = 15    -- 15s min gap for 1 Store-Carry-Forward retry
local YELL_HOURLY_MAX   = 6     -- Hard cap: 6 YELL / hour total
local YELL_SILENCE_WIN  = 60    -- 60s silence for unsolicited REQ/gossip

-- Runtime state (zero globals, zero frame taint)
local yellTimestamps     = {}
local lastCarryRetryAt   = 0
local lastOverheardYell  = 0
local lastSenderRxAt     = {}
local quorumVotes        = {} -- [routeId] = { bucket, senders = {}, origins = {}, updatedAt }
local pendingYell        = {} -- [routeId] = { ep, st, oHash4, ttl, kNeeded, isCarry, heardSenders = {} }
local pendingYellTimer   = nil
local pendingGuild       = {} -- [routeId] = { ep, st, oHash4 }
local pendingGuildTimer  = nil
local carryStates        = {} -- [routeId] = { ep, st, oHash4, dockX, dockY, dockInst, calAt, echoHeard, carryUsed }
local lastStaleReqAt     = 0
local lastYellReqAt      = 0
local sunsetPeers        = {}
local sunsetMuted        = false
local rxCount            = 0
local notifiedNewerVersion = false
local highestSeenVersion   = nil
local lastVersionPingAt    = 0
local lastHeardVersionAt   = 0

-- Compact routeId <-> numeric short code & deterministic bit index mapping
local routeToShort, shortToRoute, orderedRoutes, routeToBit = {}, {}, {}, {}
local function BuildRouteCodes()
    local ids = {}
    for rId, r in pairs((VF.Data and VF.Data.TransitRoutes) or {}) do
        if r.kind ~= "lift" then ids[#ids + 1] = rId end
    end
    table.sort(ids)
    orderedRoutes = ids
    for i, rId in ipairs(ids) do
        local num = string.match(rId, "(%d+)$") or tostring(i)
        if shortToRoute[num] then num = "r" .. tostring(i) end
        routeToShort[rId] = num
        shortToRoute[num] = rId
        routeToBit[rId] = i - 1 -- 0-based bit index for REQ missingBitmask
    end
end

-- Deterministic 6-char hex digest of all valid routes quantized to 10s buckets (0 bytes exchanged when identical!)
local function ComputeTableHash()
    local parts = {}
    local nowServer = GetServerTime()
    for _, rId in ipairs(orderedRoutes) do
        local s = VF.Database and VF.Database:GetSighting(rId)
        if s and s.verified and s.epochMs and s.seenAt and (nowServer - s.seenAt) <= MAX_AGE_SEC then
            local bucket = math.floor(math.floor(s.epochMs / 1000 + 0.5) / 10)
            parts[#parts + 1] = (routeToShort[rId] or rId) .. ":" .. tostring(bucket)
        end
    end
    if #parts == 0 then return "000000" end
    return VF:Hash6(table.concat(parts, ","))
end

-- Pure Lua bit helpers (Lua 5.1 safe up to 30 routes)
local function BuildMissingMask()
    local nowServer = GetServerTime()
    local mask = 0
    for i, rId in ipairs(orderedRoutes) do
        local s = VF.Database and VF.Database:GetSighting(rId)
        if not s or not s.verified or (nowServer - (s.seenAt or 0)) >= FRESH_AGE_SEC then
            mask = mask + (2 ^ (i - 1))
        end
    end
    return mask
end

local function IsBitSet(mask, bitIdx)
    if not mask or not bitIdx then return true end
    local pow = 2 ^ bitIdx
    return (math.floor(mask / pow) % 2) == 1
end

local function GetPeriodSec(routeId)
    local r = VF.Data and VF.Data.TransitRoutes and VF.Data.TransitRoutes[routeId]
    if not r or not r.period or r.period <= 0 then return nil end
    return math.floor(r.period / 1000 + 0.5)
end

local function CircularPhaseDiff(ep1, ep2, periodSec)
    local d = math.abs((ep1 % periodSec) - (ep2 % periodSec))
    return math.min(d, periodSec - d)
end

local function EffectiveTier(entry, nowServer)
    if not entry then return 99 end
    if entry.tier == 1 and (nowServer - (entry.seenAt or 0)) >= FRESH_AGE_SEC then
        return 2
    end
    return entry.tier or 3
end

local function QuantizedGossipKey(channel, routeId, epSec)
    local bucket = math.floor((epSec or 0) / 10)
    return channel .. ":" .. routeId .. ":" .. tostring(bucket)
end

-- ============================================================================
-- P2P New Version Detection (once per session, zero extra YELL traffic)
-- ============================================================================
local function ParseVersion(verStr)
    if type(verStr) ~= "string" then return nil end
    local majS, minS, patS = string.match(verStr, "^(%d+)%.(%d+)%.(%d+)$")
    if not majS then return nil end
    local maj, min, pat = tonumber(majS), tonumber(minS), tonumber(patS)
    if not maj or not min or not pat then return nil end
    if maj < 1 or maj > 9 or min < 0 or min > 99 or pat < 0 or pat > 999 then
        return nil
    end
    return maj, min, pat
end

local function IsNewerVersion(remoteVer, localVer)
    local rMaj, rMin, rPat = ParseVersion(remoteVer)
    local lMaj, lMin, lPat = ParseVersion(localVer)
    if not rMaj or not lMaj then return false end
    if rMaj ~= lMaj then return rMaj > lMaj end
    if rMin ~= lMin then return rMin > lMin end
    return rPat > lPat
end

local function CheckPeerVersion(plain, channel)
    local remoteVer = string.match(plain, "|v=(%d+%.%d+%.%d+)")
    if not remoteVer or not ParseVersion(remoteVer) then return nil end

    if channel == "GUILD" and (remoteVer == VF.version or IsNewerVersion(remoteVer, VF.version)) then
        lastHeardVersionAt = GetTime()
    end

    if (not highestSeenVersion) or IsNewerVersion(remoteVer, highestSeenVersion) then
        highestSeenVersion = remoteVer
    end

    if (not notifiedNewerVersion) and IsNewerVersion(remoteVer, VF.version) then
        notifiedNewerVersion = true
        local fmt = (VF.L and VF.L["NEW_VERSION_NOTIFY"]) or "Newer version available: |cff38D975v%s|r (you have v%s). Please update!"
        VF:Print(string.format(fmt, remoteVer, tostring(VF.version)))
    end
    return remoteVer
end

local function MaybeReplyVersionGuild(peerVer)
    if not (IsInGuild and IsInGuild()) then return end
    if not peerVer or not IsNewerVersion(VF.version, peerVer) then return end
    local now = GetTime()
    if (now - lastVersionPingAt) < 120 or (now - lastHeardVersionAt) < 30 then return end
    C_Timer.After(2.0 + math.random() * 4.0, function()
        local t = GetTime()
        if (t - lastHeardVersionAt) < 30 or (t - lastVersionPingAt) < 120 then return end
        if Gossip:SendChannelSafe("V|v=" .. tostring(VF.version), "GUILD") then
            lastVersionPingAt = t
        end
    end)
end

function Gossip:GetHighestSeenVersion()
    return highestSeenVersion
end

-- ============================================================================
-- Circuit Breakers (Section 5 & 9.2)
-- ============================================================================
local function CanSendYell(now, isActiveWave, isCarryRetry)
    if sunsetMuted then return false end
    if InCombatLockdown and InCombatLockdown() then return false end
    if not isActiveWave and not isCarryRetry and (now - lastOverheardYell) < YELL_SILENCE_WIN then
        return false
    end
    local recent = {}
    for _, ts in ipairs(yellTimestamps) do
        if (now - ts) < 3600 then recent[#recent + 1] = ts end
    end
    yellTimestamps = recent
    if #yellTimestamps >= YELL_HOURLY_MAX then return false end
    local last = yellTimestamps[#yellTimestamps]
    if isCarryRetry then
        if (now - lastCarryRetryAt) < YELL_MIN_INTERVAL then return false end
        if last and (now - last) < YELL_CARRY_MIN then return false end
    else
        if last and (now - last) < YELL_MIN_INTERVAL then return false end
    end
    return true
end

function Gossip:SendYellSafe(plainPayload, isActiveWave, isCarryRetry)
    if VF.db and VF.db.settings and (VF.db.settings.enableP2PSync == false or VF.db.settings.enablePublicYellSync == false) then return false end
    local now = GetTime()
    if not CanSendYell(now, isActiveWave, isCarryRetry) then return false end
    local wire = VF.Codec.CompressPayload(plainPayload)
    if #wire > MAX_FRAME_BYTES then return false end
    local ok = pcall(C_ChatInfo.SendAddonMessage, PREFIX, wire, "YELL")
    if ok then
        yellTimestamps[#yellTimestamps + 1] = now
        if isCarryRetry then lastCarryRetryAt = now end
    end
    return ok
end

function Gossip:SendChannelSafe(plainPayload, channel, target)
    if VF.db and VF.db.settings and VF.db.settings.enableP2PSync == false then return false end
    if not channel or not plainPayload then return false end
    if channel == "GUILD" and (not IsInGuild or not IsInGuild()) then return false end
    local wire = VF.Codec.CompressPayload(plainPayload)
    if #wire > MAX_FRAME_BYTES then return false end
    local ok = pcall(C_ChatInfo.SendAddonMessage, PREFIX, wire, channel, target)
    return ok
end

-- ============================================================================
-- Quorum Tracker & v1.6 Sighting Evaluator (Section 2 & 9.3)
-- ============================================================================
function Gossip:RecordQuorumVote(routeId, epSec, periodSec, sender, oHashStr)
    local now = GetServerTime()
    local q = quorumVotes[routeId]
    if not q or (now - q.updatedAt) > 600 or CircularPhaseDiff(epSec, q.epSec, periodSec) > PHASE_TOLERANCE then
        q = { epSec = epSec, senders = {}, origins = {}, updatedAt = now }
        quorumVotes[routeId] = q
    end
    q.updatedAt = now
    if sender and sender ~= "" then q.senders[sender] = true end
    for token in string.gmatch(tostring(oHashStr or ""), "([^%+]+)") do
        if #token >= 3 then q.origins[token] = true end
    end
    local sCount, oCount = 0, 0
    local oList = {}
    for _ in pairs(q.senders) do sCount = sCount + 1 end
    for k in pairs(q.origins) do oCount = oCount + 1; oList[#oList + 1] = k end
    table.sort(oList)
    local combined = (#oList >= 2) and (oList[1] .. "+" .. oList[2]) or (oList[1] or oHashStr or "")
    return math.min(sCount, oCount), combined
end

function Gossip:EvaluateSighting(routeId, epSec, ageSec, oHash4, sender, sourceTier)
    local nowServer = GetServerTime()
    if type(ageSec) ~= "number" or ageSec < 0 or ageSec > MAX_AGE_SEC then
        return "REJECTED"
    end
    local incomingSt = nowServer - ageSec
    if incomingSt > (nowServer + 120) then return "REJECTED" end

    local periodSec = GetPeriodSec(routeId)
    if not periodSec then return "REJECTED" end

    local localEntry = VF.Database and VF.Database:GetSighting(routeId)
    local localValid = localEntry and ((nowServer - localEntry.seenAt) <= MAX_AGE_SEC)
    local localEpSec = localEntry and math.floor((localEntry.epochMs or 0) / 1000 + 0.5) or 0

    -- 1. Phase equivalence: ONLY already-VERIFIED sightings short-circuit as ALREADY_KNOWN.
    --    Exception: a fresh local Tier 1 observation >= 20m newer than our old sighting falls through to Step 2
    --    so riders still refresh stale timers across the network (still bounded by 15m/30m gossipSeen + 180s YELL cap).
    --    Silent Drift Zeroing: >= 20m newer verified remote sighting refreshes local (ep, seenAt) with 0 relays,
    --    preserving higher effective trust tier (Tier 1/2 never downgraded to Tier 3).
    if localValid and localEntry.verified and CircularPhaseDiff(epSec, localEpSec, periodSec) <= PHASE_TOLERANCE then
        if sourceTier == 1 and incomingSt >= (localEntry.seenAt + DRIFT_SNAP_AGE) then
            -- Fall through to Step 2 so fresh local Tier 1 calibration propagates to stale peers
        else
            if incomingSt >= (localEntry.seenAt + DRIFT_SNAP_AGE) then
                local canSilentSnap, combinedHashes = (sourceTier <= 2), nil
                if not canSilentSnap and sourceTier == 3 then
                    local vc
                    vc, combinedHashes = self:RecordQuorumVote(routeId, epSec, periodSec, sender, oHash4)
                    canSilentSnap = (vc >= 2)
                end
                if canSilentSnap then
                    local preservedTier = math.min(EffectiveTier(localEntry, nowServer), sourceTier)
                    VF.Database:SaveSighting(routeId, epSec * 1000, incomingSt, preservedTier, true, combinedHashes or oHash4)
                    VF:Emit("TIMETABLE_UPDATED", routeId)
                end
            end
            return "ALREADY_KNOWN"
        end
    end

    -- 2. Tier 1 (Local direct observation) always wins
    if sourceTier == 1 then
        VF.Database:SaveSighting(routeId, epSec * 1000, incomingSt, 1, true, oHash4)
        VF:Emit("CALIBRATED", routeId)
        VF:Emit("TIMETABLE_UPDATED", routeId)
        return "ACCEPTED_VERIFIED"
    end

    local curTier = localValid and EffectiveTier(localEntry, nowServer) or 99

    -- 3. Tier 2 (Guild / Battle.net friend)
    if sourceTier == 2 then
        local canOverrideTier1 = (curTier == 1) and (incomingSt > localEntry.seenAt + 600)
        if (not localValid) or (not localEntry.verified) or (curTier >= 2 and incomingSt > localEntry.seenAt) or canOverrideTier1 then
            VF.Database:SaveSighting(routeId, epSec * 1000, incomingSt, 2, true, oHash4)
            VF:Emit("TIMETABLE_UPDATED", routeId)
            return "ACCEPTED_VERIFIED"
        end
        return "REJECTED"
    end

    -- 4. Tier 3 (Public YELL / Stranger PARTY)
    local voteCount, combinedHashes = self:RecordQuorumVote(routeId, epSec, periodSec, sender, oHash4)

    -- Empty OR still-TENTATIVE slot: promote immediately on 2+ quorum (no timestamp penalty)
    if (not localValid) or (not localEntry.verified) then
        if voteCount >= 2 then
            local bestSt = localValid and math.max(localEntry.seenAt, incomingSt) or incomingSt
            VF.Database:SaveSighting(routeId, epSec * 1000, bestSt, 3, true, combinedHashes or oHash4)
            VF:Emit("TIMETABLE_UPDATED", routeId)
            return "ACCEPTED_VERIFIED"
        end
        if not localValid then
            VF.Database:SaveSighting(routeId, epSec * 1000, incomingSt, 3, false, oHash4) -- TENTATIVE (never relayed!)
            VF:Emit("TIMETABLE_UPDATED", routeId)
        end
        return "ACCEPTED_TENTATIVE"
    end

    -- Existing valid VERIFIED entry: strict freshness + quorum (2+ for Tier 3, 4+ emergency for Tier 1/2)
    if incomingSt <= localEntry.seenAt then return "REJECTED" end
    if curTier == 3 and voteCount >= 2 then
        VF.Database:SaveSighting(routeId, epSec * 1000, incomingSt, 3, true, combinedHashes or oHash4)
        VF:Emit("TIMETABLE_UPDATED", routeId)
        return "ACCEPTED_VERIFIED"
    elseif curTier <= 2 and voteCount >= 4 and incomingSt > (localEntry.seenAt + 1800) then
        VF.Database:SaveSighting(routeId, epSec * 1000, incomingSt, 3, true, combinedHashes or oHash4)
        VF:Emit("TIMETABLE_UPDATED", routeId)
        return "ACCEPTED_VERIFIED"
    end
    return "REJECTED"
end

-- ============================================================================
-- Trickle k=2 (YELL) / k=1 (GUILD), Delta Coalescing & Geographic Relay (9.4)
-- ============================================================================
function Gossip:OnOverhearYellRoute(routeId, epSec, sender, pktTTL)
    lastOverheardYell = GetTime()
    local periodSec = GetPeriodSec(routeId)
    if not periodSec then return end

    -- Echo confirmation for Store-Carry-Forward: any relay (ttl < 3) confirms city mesh caught the wave!
    local carry = carryStates[routeId]
    if carry and pktTTL and pktTTL < 3 and CircularPhaseDiff(epSec, carry.ep, periodSec) <= PHASE_TOLERANCE then
        carry.echoHeard = true
    end

    local item = pendingYell[routeId]
    if not item then return end
    if CircularPhaseDiff(epSec, item.ep, periodSec) <= PHASE_TOLERANCE then
        item.heardSenders[sender] = true
        local cnt = 0
        for _ in pairs(item.heardSenders) do cnt = cnt + 1 end
        if cnt >= item.kNeeded then
            pendingYell[routeId] = nil -- Trickle suppression: drop ONLY this route from batch!
        end
    end
end

function Gossip:QueueYellDelta(routeId, epSec, seenAt, oHash4, nextTTL, senderGridX, senderGridY, isLocalTier1, isCarryRetry, bypassSeen)
    if nextTTL < 0 then return end
    if VF.db and VF.db.settings and (VF.db.settings.enableP2PSync == false or VF.db.settings.enablePublicYellSync == false) then return end
    local gKey = QuantizedGossipKey("Y", routeId, epSec)
    if not isCarryRetry and not bypassSeen and VF.Database and VF.Database:HasGossipSeen(gKey, 900) then return end

    local okPos, px, py = pcall(UnitPosition, "player")
    if not okPos or type(px) ~= "number" or type(py) ~= "number" then return end

    local delay
    if isLocalTier1 or isCarryRetry then
        delay = 3.0 + math.random() * 22.0
    elseif senderGridX and senderGridY then
        local dist = math.sqrt((px - senderGridX)^2 + (py - senderGridY)^2)
        if dist < 180 then return end
        delay = 2.0 + (1.0 - math.min(1.0, (dist - 180) / 120)) * 8.0 + math.random() * 2.0
    else
        delay = 5.0 + math.random() * 15.0
    end

    local existing = pendingYell[routeId]
    local periodSec = GetPeriodSec(routeId)
    if existing and periodSec and CircularPhaseDiff(epSec, existing.ep, periodSec) <= PHASE_TOLERANCE then
        existing.ttl = math.max(existing.ttl, math.min(3, nextTTL))
        if isCarryRetry then existing.isCarry = true end
    else
        pendingYell[routeId] = {
            ep = epSec, st = seenAt, oHash4 = oHash4,
            ttl = math.min(3, nextTTL), kNeeded = 2,
            isCarry = isCarryRetry and true or false,
            heardSenders = {},
        }
    end

    if not pendingYellTimer then
        pendingYellTimer = C_Timer.NewTimer(delay, function()
            pendingYellTimer = nil
            local nowServer = GetServerTime()
            local list = {}
            for rId, it in pairs(pendingYell) do
                local age = math.max(0, nowServer - it.st)
                if age <= MAX_AGE_SEC then
                    list[#list + 1] = { rId = rId, it = it, age = age }
                else
                    pendingYell[rId] = nil
                end
            end
            if #list == 0 then return end
            table.sort(list, function(a, b) return a.age < b.age end)

            local parts, sentIds, minTTL, hasCarry = {}, {}, 3, false
            for i = 1, math.min(6, #list) do
                local entry = list[i]
                local code = routeToShort[entry.rId] or entry.rId
                parts[#parts + 1] = string.format("%s:%d:%d:%s", code, entry.it.ep, entry.age, entry.it.oHash4)
                sentIds[#sentIds + 1] = entry.rId
                if entry.it.ttl < minTTL then minTTL = entry.it.ttl end
                if entry.it.isCarry then hasCarry = true end
            end

            local okP, cx, cy = pcall(UnitPosition, "player")
            if not okP or type(cx) ~= "number" or type(cy) ~= "number" then return end
            local gx = math.floor(cx / 50 + 0.5) * 50
            local gy = math.floor(cy / 50 + 0.5) * 50
            local payload = string.format("S|v=%s|ttl=%d|x=%d|y=%d|d=%s", VF.version, minTTL, gx, gy, table.concat(parts, ","))

            if Gossip:SendYellSafe(payload, true, hasCarry) then
                for _, rId in ipairs(sentIds) do
                    local it = pendingYell[rId]
                    if it and VF.Database then
                        VF.Database:MarkGossipSeen(QuantizedGossipKey("Y", rId, it.ep))
                    end
                    pendingYell[rId] = nil
                end
            end
        end)
    end
end

function Gossip:QueueGuildDelta(routeId, epSec, seenAt, oHash4, customDelay)
    if not IsInGuild or not IsInGuild() then return end
    local gKey = QuantizedGossipKey("G", routeId, epSec)
    if not customDelay and VF.Database and VF.Database:HasGossipSeen(gKey, 1800) then return end

    pendingGuild[routeId] = { ep = epSec, st = seenAt, oHash4 = oHash4 }
    if not pendingGuildTimer then
        local delay = customDelay or (1.5 + math.random() * 4.5)
        pendingGuildTimer = C_Timer.NewTimer(delay, function()
            pendingGuildTimer = nil
            local nowServer = GetServerTime()
            local list = {}
            for rId, it in pairs(pendingGuild) do
                local age = math.max(0, nowServer - it.st)
                if age <= MAX_AGE_SEC then
                    list[#list + 1] = { rId = rId, it = it, age = age }
                else
                    pendingGuild[rId] = nil
                end
            end
            if #list == 0 then return end
            table.sort(list, function(a, b) return a.age < b.age end)
            local parts, sentIds = {}, {}
            for i = 1, math.min(6, #list) do
                local entry = list[i]
                local code = routeToShort[entry.rId] or entry.rId
                parts[#parts + 1] = string.format("%s:%d:%d:%s", code, entry.it.ep, entry.age, entry.it.oHash4)
                sentIds[#sentIds + 1] = entry.rId
            end
            local payload = string.format("S|v=%s|ttl=0|d=%s", VF.version, table.concat(parts, ","))
            if Gossip:SendChannelSafe(payload, "GUILD") then
                for _, rId in ipairs(sentIds) do
                    local it = pendingGuild[rId]
                    if it and VF.Database then
                        VF.Database:MarkGossipSeen(QuantizedGossipKey("G", rId, it.ep))
                    end
                    pendingGuild[rId] = nil
                end
            end
        end)
    end
end

-- ============================================================================
-- Echo-Confirmed Store-Carry-Forward ("Mobile Data Mule", Section 4.4)
-- ============================================================================
function Gossip:OnLocalCalibration(routeId, epochMs, seenAt)
    local epSec = math.floor(epochMs / 1000 + 0.5)
    local myHash = VF:Hash4(VF:GetPlayerFullName())
    local res = self:EvaluateSighting(routeId, epSec, 0, myHash, VF:GetPlayerFullName(), 1)
    if res ~= "ACCEPTED_VERIFIED" then return end

    -- EVERY locally calibrated Tier 1 rider records carry state (even if dock YELL gets suppressed by k=2!)
    local okP, px, py, _, pInst = pcall(UnitPosition, "player")
    if okP and type(px) == "number" and type(py) == "number" then
        carryStates[routeId] = {
            ep = epSec, st = seenAt, oHash4 = myHash,
            dockX = px, dockY = py, dockInst = pInst,
            calAt = GetTime(), echoHeard = false, carryUsed = false,
        }
    end

    -- Propagate to GUILD (k=1), INSTANCE_CHAT/PARTY/RAID (if grouped), YELL (k=2, ttl=3), and Battle.net friends
    self:QueueGuildDelta(routeId, epSec, seenAt, myHash)
    self:QueueYellDelta(routeId, epSec, seenAt, myHash, 3, nil, nil, true, false)
    if IsInGroup and IsInGroup() then
        local ch
        local instCat = rawget(_G, "LE_PARTY_CATEGORY_INSTANCE")
        if instCat and IsInGroup(instCat) then
            ch = "INSTANCE_CHAT"
        elseif IsInRaid and IsInRaid() then
            ch = "RAID"
        else
            ch = "PARTY"
        end
        local code = routeToShort[routeId] or routeId
        self:SendChannelSafe(string.format("S|v=%s|ttl=0|d=%s:%d:0:%s", VF.version, code, epSec, myHash), ch)
    end
    self:BroadcastToBNetFriends(routeId, epSec, seenAt, myHash)
end

function Gossip:CheckCarryDisplacement(px, py, pInst)
    local now = GetTime()
    for rId, c in pairs(carryStates) do
        local elapsed = now - c.calAt
        if c.echoHeard or c.carryUsed or elapsed > 600 then
            carryStates[rId] = nil
        elseif elapsed >= 15 then
            local movedFar = (pInst ~= c.dockInst)
            if not movedFar then
                local dx, dy = px - c.dockX, py - c.dockY
                movedFar = ((dx * dx + dy * dy) >= (250 * 250))
            end
            if movedFar then
                c.carryUsed = true
                self:QueueYellDelta(rId, c.ep, c.st, c.oHash4, 3, nil, nil, false, true)
            end
        end
    end
end

-- ============================================================================
-- Battle.net Cross-Layer / Cross-Faction Bridge (BNSendGameData)
-- ============================================================================
function Gossip:BroadcastToBNetFriends(routeId, epSec, seenAt, oHash4)
    if VF.db and VF.db.settings and VF.db.settings.enableP2PSync == false then return end
    local bnSend = (C_BattleNet and C_BattleNet.SendGameData) or rawget(_G, "BNSendGameData")
    if not (bnSend and C_BattleNet and C_BattleNet.GetFriendAccountInfo and BNGetNumFriends) then return end
    local code = routeToShort[routeId] or routeId
    local rs = VF:GetRulesetKey()
    local wire = VF.Codec.CompressPayload(string.format("S|v=%s|ttl=0|rs=%s|d=%s:%d:%d:%s", VF.version, rs, code, epSec, math.max(0, GetServerTime() - seenAt), oHash4))
    if #wire > MAX_FRAME_BYTES then return end
    local n = BNGetNumFriends() or 0
    local sent = 0
    for i = 1, n do
        local acc = C_BattleNet.GetFriendAccountInfo(i)
        local game = acc and acc.gameAccountInfo
        if game and game.isOnline and game.gameAccountID and game.clientProgram == "WoW" then
            pcall(bnSend, game.gameAccountID, PREFIX, wire)
            sent = sent + 1
            if sent >= 8 then break end
        end
    end
end

-- ============================================================================
-- Pull-on-Need (REQ) & Storm-Free k=1 Guild Replies
-- ============================================================================
function Gossip:MaybeRequestStale()
    if VF.db and VF.db.settings and VF.db.settings.enableP2PSync == false then return end
    local now = GetTime()
    if (now - lastStaleReqAt) < 900 then return end -- 15 min global cooldown
    lastStaleReqAt = now

    local mask = BuildMissingMask()
    if mask == 0 then return end -- All routes are fresh (< 45m), 0 bytes needed!

    local reqPayload = string.format("R|v=%s|m=%x|h=%s", VF.version, mask, ComputeTableHash())
    if IsInGuild and IsInGuild() then
        self:SendChannelSafe(reqPayload, "GUILD")
    elseif (now - lastYellReqAt) >= 1800 then
        -- Unguilded player: at most 1 REQ on YELL per 30 min, strictly subject to 60s silence window
        if self:SendYellSafe(reqPayload, false, false) then
            lastYellReqAt = now
        end
    end
end

-- ============================================================================
-- Inbound Packet Dispatcher (Strict pcall validation + per-sender throttle)
-- ============================================================================
local function HandleInbound(wire, channel, sender)
    if VF.db and VF.db.settings and VF.db.settings.enableP2PSync == false then return end
    if channel == "YELL" and VF.db and VF.db.settings and VF.db.settings.enablePublicYellSync == false then return end
    if type(wire) ~= "string" or #wire == 0 or #wire > MAX_FRAME_BYTES then return end
    local myFull = VF:GetPlayerFullName()
    if sender and (sender == myFull or VF:ShortName(sender) == VF:ShortName(myFull)) then return end

    local now = GetTime()
    local sKey = sender or "anon"
    if lastSenderRxAt[sKey] and (now - lastSenderRxAt[sKey]) < 1.5 then return end
    lastSenderRxAt[sKey] = now

    local plain, ok = VF.Codec.DecompressPayload(wire)
    if not ok or not plain or plain == "" then return end
    rxCount = rxCount + 1
    if channel == "YELL" then
        lastOverheardYell = now -- Any valid YELL (REQ or SYNC) engages the 60s unsolicited silence window
    end

    local pType = string.sub(plain, 1, 1)
    local peerVer = CheckPeerVersion(plain, channel)
    if pType == "V" then return end
    if pType == "R" then
        -- Incoming REQ: check Major Version Sunset, then tHash (0 bytes if identical!), then missingBitmask
        local ver = string.match(plain, "v=(%d+)%.")
        if ver and tonumber(ver) >= 2 then
            sunsetPeers[sKey] = true
            local c = 0; for _ in pairs(sunsetPeers) do c = c + 1 end
            if c >= 3 then sunsetMuted = true end
        end
        if channel == "GUILD" and peerVer then
            MaybeReplyVersionGuild(peerVer)
        end
        local peerHash = string.match(plain, "h=([0-9a-fA-F]+)")
        if peerHash and peerHash ~= "000000" and peerHash == ComputeTableHash() then
            return -- Identical timetable digest -> 0 bytes exchanged!
        end
        local maskHex = string.match(plain, "m=([0-9a-fA-F]+)")
        local reqMask = maskHex and tonumber(maskHex, 16) or nil

        local nowServer = GetServerTime()
        local sightings = VF.Database and VF.Database:GetSightingsTable() or {}
        for rId, s in pairs(sightings) do
            local wanted = (not reqMask) or IsBitSet(reqMask, routeToBit[rId])
            if wanted and s.verified and s.seenAt and s.epochMs then
                local age = nowServer - s.seenAt
                if age >= 0 and age <= FRESH_AGE_SEC then
                    local epSec = math.floor(s.epochMs / 1000 + 0.5)
                    if channel == "GUILD" then
                        local jitter = 0.5 + (age / FRESH_AGE_SEC) * 2.5 + math.random() * 1.2
                        Gossip:QueueGuildDelta(rId, epSec, s.seenAt, s.oHash4 or "0000", jitter)
                    elseif channel == "YELL" then
                        Gossip:QueueYellDelta(rId, epSec, s.seenAt, s.oHash4 or "0000", 0, nil, nil, false, false, true)
                    end
                end
            end
        end
        return
    end

    if pType ~= "S" then return end

    -- Strict ruleset isolation on Battle.net cross-realm/cross-game messages
    if channel == "BNET" then
        local pktRs = string.match(plain, "rs=([^|]+)")
        if not pktRs or pktRs ~= VF:GetRulesetKey() then return end
    end

    local ttl = tonumber(string.match(plain, "ttl=(%d+)")) or 0
    ttl = math.max(0, math.min(3, ttl))
    local gx = tonumber(string.match(plain, "x=([%-%d]+)"))
    local gy = tonumber(string.match(plain, "y=([%-%d]+)"))
    local dataStr = string.match(plain, "d=([^|]+)")
    if not dataStr then return end

    local sourceTier = (channel == "GUILD" or channel == "BNET") and 2 or 3

    for entry in string.gmatch(dataStr, "([^,]+)") do
        local code, epStr, ageStr, oHash4 = string.match(entry, "^([^:]+):(%d+):(%d+):([^:]+)$")
        local rId = code and (shortToRoute[code] or (VF.Data.TransitRoutes and VF.Data.TransitRoutes[code] and code))
        local epSec = tonumber(epStr)
        local ageSec = tonumber(ageStr)
        if rId and epSec and ageSec and oHash4 then
            if channel == "YELL" then
                Gossip:OnOverhearYellRoute(rId, epSec, sKey, ttl)
            elseif channel == "GUILD" and pendingGuild[rId] then
                -- Trickle k=1 suppression on GUILD
                local pSec = GetPeriodSec(rId)
                if pSec and CircularPhaseDiff(epSec, pendingGuild[rId].ep, pSec) <= PHASE_TOLERANCE then
                    pendingGuild[rId] = nil
                end
            end

            local res = Gossip:EvaluateSighting(rId, epSec, ageSec, oHash4, sKey, sourceTier)
            if res == "ACCEPTED_VERIFIED" then
                local stored = VF.Database:GetSighting(rId)
                local st = (stored and stored.seenAt) or (GetServerTime() - ageSec)
                local hashes = (stored and stored.oHash4) or oHash4
                if channel == "YELL" and ttl > 0 then
                    Gossip:QueueYellDelta(rId, epSec, st, hashes, ttl - 1, gx, gy, false, false)
                    Gossip:QueueGuildDelta(rId, epSec, st, hashes)
                elseif channel == "GUILD" or channel == "BNET" or channel == "PARTY" or channel == "RAID" or channel == "INSTANCE_CHAT" then
                    Gossip:QueueYellDelta(rId, epSec, st, hashes, 2, nil, nil, false, false)
                end
            end
        end
    end
end

local POLESTAR_PREFIX  = "PolestarT1"
local GLF_PREFIX       = "GLF2"
local DOCKWATCH_PREFIX = "DockWatch2"

-- ============================================================================
-- Passive Read-Only Harvester for Polestar ("PolestarT1") Transit Broadcasts
-- Never sends any bytes on Polestar's prefix; silently converts same-realm
-- GUILD / PARTY / RAID Polestar sightings into Voyager's verified timetable
-- and relays them into Voyager's own VYF1 mesh.
-- ============================================================================
local function IsSameRealmSender(sender)
    if type(sender) ~= "string" or sender == "" then return false end
    local realm = string.match(sender, "%-(.+)$")
    if not realm then return true end
    local mine = GetNormalizedRealmName and GetNormalizedRealmName()
    return mine ~= nil and realm == mine
end

local function HandlePolestarInbound(message, channel, sender)
    if VF.db and VF.db.settings and VF.db.settings.enableExternalHarvest == false then return end
    if channel ~= "GUILD" and channel ~= "PARTY" and channel ~= "RAID" then return end
    if type(message) ~= "string" or #message < 5 or string.sub(message, 1, 1) ~= "S" then return end
    if IsInInstance then
        local inside, kind = IsInInstance()
        if inside and (kind == "pvp" or kind == "arena") then return end
    end
    local myFull = VF:GetPlayerFullName()
    if sender and (sender == myFull or VF:ShortName(sender) == VF:ShortName(myFull)) then return end
    if not IsSameRealmSender(sender) then return end

    local nowServer = GetServerTime()
    local sKey = "ps:" .. tostring(sender or "anon")
    local oHash4 = VF:Hash4(sKey)
    local anyAccepted = false

    for rId, seenStr, phaseStr in string.gmatch(string.sub(message, 2), "([%w%-]+):(%d+):(%d+)") do
        local route = VF.Data and VF.Data.TransitRoutes and VF.Data.TransitRoutes[rId]
        local seenSec = tonumber(seenStr)
        local phaseMs = tonumber(phaseStr)
        if route and route.period and route.period > 0 and seenSec and phaseMs then
            if phaseMs >= 0 and phaseMs < route.period and seenSec <= (nowServer + 10) then
                local ageSec = math.max(0, nowServer - seenSec)
                if ageSec <= MAX_AGE_SEC then
                    local epSec = math.floor(((seenSec * 1000) - phaseMs) / 1000 + 0.5)
                    local res = Gossip:EvaluateSighting(rId, epSec, ageSec, oHash4, sKey, 2)
                    if res == "ACCEPTED_VERIFIED" then
                        anyAccepted = true
                        local stored = VF.Database:GetSighting(rId)
                        local st = (stored and stored.seenAt) or seenSec
                        local hashes = (stored and stored.oHash4) or oHash4
                        Gossip:QueueYellDelta(rId, epSec, st, hashes, 2, nil, nil, false, false)
                        if channel ~= "GUILD" then
                            Gossip:QueueGuildDelta(rId, epSec, st, hashes)
                        end
                    end
                elseif ageSec <= LOCAL_MAX_AGE_SEC then
                    local existing = VF.Database and VF.Database:GetSighting(rId)
                    if (not existing) or (seenSec > (existing.seenAt or 0)) then
                        local epSec = math.floor(((seenSec * 1000) - phaseMs) / 1000 + 0.5)
                        VF.Database:SaveSighting(rId, epSec * 1000, seenSec, 2, true, oHash4)
                        VF:Emit("TIMETABLE_UPDATED", rId)
                        anyAccepted = true
                    end
                end
            end
        end
    end

    if anyAccepted then
        rxCount = rxCount + 1
    end
end

-- ============================================================================
-- Passive Read-Only Harvester for Guild Ledger: Forever ("GLF2") TRANSIT_SIGHT
-- Never sends any bytes on GLF2; silently parses single-chunk & BATCH-coalesced
-- TRANSIT_SIGHT packets on GUILD into Voyager's verified timetable and relays
-- them into Voyager's own VYF1 YELL mesh.
-- ============================================================================
local function HandleGuildLedgerInbound(text, channel, sender)
    if VF.db and VF.db.settings and VF.db.settings.enableExternalHarvest == false then return end
    if channel ~= "GUILD" then return end
    if type(text) ~= "string" or #text < 10 then return end
    local myFull = VF:GetPlayerFullName()
    if sender and (sender == myFull or VF:ShortName(sender) == VF:ShortName(myFull)) then return end
    if not IsSameRealmSender(sender) then return end

    local _, idxStr, totalStr, chunk = string.match(text, "^([^|]+)|(%d+)|(%d+)|(.*)$")
    if idxStr ~= "1" or totalStr ~= "1" or not chunk or chunk == "" then return end

    local nowServer = GetServerTime()
    local sKey = "glf:" .. tostring(sender or "anon")
    local oHash4 = VF:Hash4(sKey)
    local anyAccepted = false

    local function ProcessGLFSub(fullData)
        if type(fullData) ~= "string" or fullData == "" then return end
        local head4 = string.sub(fullData, 1, 4)
        if head4 == "P:2|" or head4 == "P:1|" then
            fullData = string.sub(fullData, 5)
        end
        local msgType, body = string.match(fullData, "^([^|]+)|(.*)$")
        if not msgType or not body then return end

        if msgType == "BATCH" then
            local pos = 1
            while pos <= #body do
                local sepStart, sepEnd = string.find(body, "##", pos, true)
                if sepStart then
                    ProcessGLFSub(string.sub(body, pos, sepStart - 1))
                    pos = sepEnd + 1
                else
                    ProcessGLFSub(string.sub(body, pos))
                    break
                end
            end
            return
        end

        if msgType ~= "TRANSIT_SIGHT" then return end

        local m2 = string.sub(body, 1, 2)
        if m2 == "~Z" or m2 == "~R" then
            local decoded, ok = VF.Codec.DecompressPayload(body)
            if not ok or not decoded then return end
            body = decoded
        end

        local rId, epMs, seenSec = nil, nil, nil
        for entry in string.gmatch(body, "([^;]+)") do
            local k, t, val = string.match(entry, "^(.-)=([nbs]):(.*)$")
            if k == "r" and t == "s" then
                rId = val
            elseif k == "ep" and t == "n" then
                epMs = tonumber(val)
            elseif k == "ts" and t == "n" then
                seenSec = tonumber(val)
            end
        end

        local route = rId and VF.Data and VF.Data.TransitRoutes and VF.Data.TransitRoutes[rId]
        if route and route.period and route.period > 0 and epMs and epMs > 0 then
            seenSec = seenSec or nowServer
            if seenSec <= (nowServer + 10) then
                local ageSec = math.max(0, nowServer - seenSec)
                if ageSec <= MAX_AGE_SEC then
                    local epSec = math.floor(epMs / 1000 + 0.5)
                    local res = Gossip:EvaluateSighting(rId, epSec, ageSec, oHash4, sKey, 2)
                    if res == "ACCEPTED_VERIFIED" then
                        anyAccepted = true
                        local stored = VF.Database:GetSighting(rId)
                        local st = (stored and stored.seenAt) or seenSec
                        local hashes = (stored and stored.oHash4) or oHash4
                        Gossip:QueueYellDelta(rId, epSec, st, hashes, 2, nil, nil, false, false)
                    end
                elseif ageSec <= LOCAL_MAX_AGE_SEC then
                    local existing = VF.Database and VF.Database:GetSighting(rId)
                    if (not existing) or (seenSec > (existing.seenAt or 0)) then
                        local epSec = math.floor(epMs / 1000 + 0.5)
                        VF.Database:SaveSighting(rId, epSec * 1000, seenSec, 2, true, oHash4)
                        VF:Emit("TIMETABLE_UPDATED", rId)
                        anyAccepted = true
                    end
                end
            end
        end
    end

    ProcessGLFSub(chunk)
    if anyAccepted then
        rxCount = rxCount + 1
    end
end

-- ============================================================================
-- Passive Read-Only Harvester for DockWatch ("DockWatch2") Departure Reports
-- Low trust (strictly Tier 3): never sends any bytes on DockWatch2 and NEVER
-- relays DockWatch reports into Voyager's own VYF1 YELL/GUILD mesh.
-- A single report can only populate an empty slot as TENTATIVE; 2+ witnesses
-- promote to Tier 3 verified; never overrides Tier 1/2 unless 4+ quorum & 30m+ newer.
-- ============================================================================
local function HandleDockWatchInbound(text, channel, sender)
    if VF.db and VF.db.settings and VF.db.settings.enableExternalHarvest == false then return end
    if channel ~= "GUILD" and channel ~= "PARTY" and channel ~= "RAID" and channel ~= "YELL" then return end
    if type(text) ~= "string" or #text < 12 then return end
    if IsInInstance then
        local inside, kind = IsInInstance()
        if inside and (kind == "pvp" or kind == "arena") then return end
    end
    local myFull = VF:GetPlayerFullName()
    if sender and (sender == myFull or VF:ShortName(sender) == VF:ShortName(myFull)) then return end
    if not IsSameRealmSender(sender) then return end

    local f = {}
    local idx = 1
    local pos = 1
    local len = #text
    while pos <= len + 1 do
        local sep = string.find(text, ";", pos, true)
        if sep then
            f[idx] = string.sub(text, pos, sep - 1)
            idx = idx + 1
            pos = sep + 1
        else
            f[idx] = string.sub(text, pos)
            break
        end
    end
    if f[1] ~= "D" then return end

    local fi, fx, fy = tonumber(f[2]), tonumber(f[3]), tonumber(f[4])
    local ti, tx, ty = tonumber(f[5]), tonumber(f[6]), tonumber(f[7])
    local depTime    = tonumber(f[8])
    local dur        = tonumber(f[9])
    if not (fi and fx and fy and ti and tx and ty and depTime and dur) then return end
    -- Guard against NaN / Inf values
    if fi ~= fi or fx ~= fx or fy ~= fy or ti ~= ti or tx ~= tx or ty ~= ty then return end
    if depTime ~= depTime or dur ~= dur or depTime == math.huge or depTime == -math.huge or dur == math.huge or dur == -math.huge then return end

    local nowServer = GetServerTime()
    if depTime > (nowServer + 30) or depTime < (nowServer - MAX_AGE_SEC) then return end
    if dur < 10 or dur > 1200 then return end

    local witness = (f[18] == "G1" and type(f[19]) == "string" and #f[19] > 0 and #f[19] <= 60) and f[19] or sender
    local sKey = "dw:" .. tostring(witness or "anon")
    local oHash4 = VF:Hash4(sKey)
    local ageSec = math.max(0, nowServer - depTime)
    local maxDistSq = 80 * 80

    local routes = VF.Data and VF.Data.TransitRoutes
    if type(routes) ~= "table" then return end

    for rId, route in pairs(routes) do
        if route and route.kind ~= "lift" and route.period and route.period > 0 and type(route.stops) == "table" then
            local matchedFrom = nil
            local matchedTo = nil
            for si, st in ipairs(route.stops) do
                if st and st[3] and st[4] and st[5] then
                    if not matchedFrom and st[3] == fi then
                        local dx, dy = st[4] - fx, st[5] - fy
                        if (dx * dx + dy * dy) <= maxDistSq then
                            matchedFrom = si
                        end
                    end
                    if not matchedTo and si ~= matchedFrom and st[3] == ti then
                        local dx, dy = st[4] - tx, st[5] - ty
                        if (dx * dx + dy * dy) <= maxDistSq then
                            matchedTo = si
                        end
                    end
                end
            end
            if matchedFrom and not matchedTo then
                for si, st in ipairs(route.stops) do
                    if si ~= matchedFrom and st and st[3] == ti and st[4] and st[5] then
                        local dx, dy = st[4] - tx, st[5] - ty
                        if (dx * dx + dy * dy) <= maxDistSq then
                            matchedTo = si
                            break
                        end
                    end
                end
            end
            if matchedFrom and matchedTo then
                local sFrom = route.stops[matchedFrom]
                local departPhaseMs = tonumber(sFrom[2])
                if departPhaseMs then
                    local epSec = math.floor(((depTime * 1000) - departPhaseMs) / 1000 + 0.5)
                    local res = Gossip:EvaluateSighting(rId, epSec, ageSec, oHash4, sKey, 3)
                    if res == "ACCEPTED_VERIFIED" or res == "ACCEPTED_TENTATIVE" then
                        rxCount = rxCount + 1
                    end
                end
                break
            end
        end
    end
end

function Gossip:GetStats()
    return {
        yellsLastHour = #yellTimestamps,
        yellHourlyMax = YELL_HOURLY_MAX,
        rxCount       = rxCount,
        sunsetMuted   = sunsetMuted,
    }
end

-- Read-only local import from PolestarDB.transit (never writes to Polestar, never relays into VYF1)
local function ImportLocalPolestarDB()
    if VF.db and VF.db.settings and VF.db.settings.enableExternalHarvest == false then return 0 end
    local pdb = _G.PolestarDB
    if type(pdb) ~= "table" or type(pdb.transit) ~= "table" then return 0 end

    local keys = {
        GetNormalizedRealmName and GetNormalizedRealmName() or nil,
        GetRealmName and GetRealmName() or nil,
        "?",
    }
    local realmTbl = nil
    for _, k in ipairs(keys) do
        if k and type(pdb.transit[k]) == "table" and next(pdb.transit[k]) ~= nil then
            realmTbl = pdb.transit[k]
            break
        end
    end
    if not realmTbl then return 0 end

    local routes = VF.Data and VF.Data.TransitRoutes
    if type(routes) ~= "table" or not VF.Database then return 0 end

    local nowServer = GetServerTime()
    local imported = 0
    for routeId, anchor in pairs(realmTbl) do
        local route = routes[routeId]
        if route and route.kind ~= "lift" and route.period and route.period > 0
            and type(anchor) == "table"
            and type(anchor.epoch) == "number"
            and type(anchor.seen) == "number"
        then
            local ageSec = nowServer - anchor.seen
            if ageSec >= -10 and ageSec <= LOCAL_MAX_AGE_SEC then
                local existing = VF.Database:GetSighting(routeId)
                if (not existing) or (anchor.seen > (existing.seenAt or 0)) then
                    local tier = (anchor.source == "you") and 1 or 2
                    local oHash4 = VF:Hash4("pslocal:" .. tostring(routeId))
                    VF.Database:SaveSighting(routeId, anchor.epoch, anchor.seen, tier, true, oHash4)
                    VF:Emit("TIMETABLE_UPDATED", routeId)
                    imported = imported + 1
                end
            end
        end
    end
    return imported
end

-- Read-only local import from GuildLedgerForeverDB.guilds[*].transit.sightings (current realm only, never relays)
local function ImportLocalGuildLedgerDB()
    if VF.db and VF.db.settings and VF.db.settings.enableExternalHarvest == false then return 0 end
    local glfDb = _G.GuildLedgerForeverDB
    if type(glfDb) ~= "table" or type(glfDb.guilds) ~= "table" then return 0 end

    local routes = VF.Data and VF.Data.TransitRoutes
    if type(routes) ~= "table" or not VF.Database then return 0 end

    local normRealm = GetNormalizedRealmName and GetNormalizedRealmName() or nil
    local rawRealm  = GetRealmName and GetRealmName() or nil
    local function MatchesCurrentRealm(gKey)
        if type(gKey) ~= "string" then return false end
        local lowKey = string.lower(gKey)
        local compactKey = string.gsub(lowKey, "%s+", "")
        if normRealm and normRealm ~= "" then
            local p = string.lower(normRealm) .. "-"
            if string.sub(lowKey, 1, #p) == p or string.sub(compactKey, 1, #p) == p then
                return true
            end
        end
        if rawRealm and rawRealm ~= "" then
            local pRaw = string.lower(rawRealm) .. "-"
            local pCompact = string.gsub(pRaw, "%s+", "")
            if string.sub(lowKey, 1, #pRaw) == pRaw or string.sub(compactKey, 1, #pCompact) == pCompact then
                return true
            end
        end
        return false
    end

    local nowServer = GetServerTime()
    local imported = 0
    for gKey, gTbl in pairs(glfDb.guilds) do
        if MatchesCurrentRealm(gKey) and type(gTbl) == "table" and type(gTbl.transit) == "table" and type(gTbl.transit.sightings) == "table" then
            for routeId, anchor in pairs(gTbl.transit.sightings) do
                local route = routes[routeId]
                if route and route.kind ~= "lift" and route.period and route.period > 0
                    and type(anchor) == "table"
                    and type(anchor.epoch) == "number"
                    and type(anchor.seen) == "number"
                then
                    local ageSec = nowServer - anchor.seen
                    if ageSec >= -10 and ageSec <= LOCAL_MAX_AGE_SEC then
                        local existing = VF.Database:GetSighting(routeId)
                        if (not existing) or (anchor.seen > (existing.seenAt or 0)) then
                            local tier = (anchor.source == "local" or anchor.source == "you") and 1 or 2
                            local oHash4 = VF:Hash4("glflocal:" .. tostring(routeId))
                            VF.Database:SaveSighting(routeId, anchor.epoch, anchor.seen, tier, true, oHash4)
                            VF:Emit("TIMETABLE_UPDATED", routeId)
                            imported = imported + 1
                        end
                    end
                end
            end
        end
    end
    return imported
end

VF:RegisterGameEvent("PLAYER_LOGIN", function()
    BuildRouteCodes()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
        C_ChatInfo.RegisterAddonMessagePrefix(POLESTAR_PREFIX)
        C_ChatInfo.RegisterAddonMessagePrefix(GLF_PREFIX)
        C_ChatInfo.RegisterAddonMessagePrefix(DOCKWATCH_PREFIX)
    end
    pcall(ImportLocalPolestarDB)
    pcall(ImportLocalGuildLedgerDB)
    C_Timer.After(3, function()
        pcall(ImportLocalPolestarDB)
        pcall(ImportLocalGuildLedgerDB)
    end)
    C_Timer.After(12, function()
        Gossip:MaybeRequestStale()
    end)
end)

VF:RegisterGameEvent("CHAT_MSG_ADDON", function(prefix, message, channel, sender)
    if prefix == PREFIX then
        pcall(HandleInbound, message, channel, sender)
    elseif prefix == POLESTAR_PREFIX then
        pcall(HandlePolestarInbound, message, channel, sender)
    elseif prefix == GLF_PREFIX then
        pcall(HandleGuildLedgerInbound, message, channel, sender)
    elseif prefix == DOCKWATCH_PREFIX then
        pcall(HandleDockWatchInbound, message, channel, sender)
    end
end)

VF:RegisterGameEvent("BN_CHAT_MSG_ADDON", function(prefix, message, _, senderId)
    if prefix ~= PREFIX then return end
    pcall(HandleInbound, message, "BNET", "bnet:" .. tostring(senderId or "0"))
end)
