-- ==========================
-- CARAVAN RAID (Plan 1.3; proven in luascripts/caravan_autofarm.lua, UAT runs 1-5)
-- Scare the guide with moos until it stops, hold-kick every crate, graze one barrel at a time,
-- close the crate reveal, then hand the character back. While caravan.active is set the
-- heartbeat farms, grass chomp and the store teleport all stand down.
-- ==========================
do
    local CollectionService = game:GetService("CollectionService")
    local caravanShared = cowGame:FindFirstChild("Shared")
    local function sharedModule(name)
        local m = caravanShared and caravanShared:FindFirstChild(name)
        if not m then return nil end
        local ok, res = pcall(require, m)
        return ok and res or nil
    end

    caravan.CONFIG = {
        LOOP_DT = 0.1,
        MOO_INTERVAL = 1.6,      -- client cooldown 1.5 s; server bucket 2 cap / 0.667 per s
        KICK_INTERVAL = 0.4,     -- server bucket 4 cap / 3 per s
        KICK_KEEP = 0.4,         -- InputController:_updateKickHold sends "Keep" every 0.4 s
        KICK_HOLD_CONFIRM = 1,   -- hold dropped if CowKickHolding isn't set after 1 s
        KICK_HOLD_MAX = 8,
        KICK_RETRY = 1.5,
        GUIDE_LEAD = 3,          -- walk this far ahead of the guide; CloseRadius 4 gives +2 per moo
        TARGET_SCAN = 0.25,
        REVEAL_RETRY = 1,
        SCARE_RADIUS = 14,       -- Intimidation.Radius 15
        ACT_REACH = 5,
        SCARE_SECONDS = 60,      -- 600 fear at 19 per 1.6 s
        LOOT_MIN = 20,           -- a stopped caravan is worth walking to with this many seconds of loot left
        HOME_SECONDS = 120,      -- longest walk back to the interrupted farm
        BARN_POS = Vector3.new(-528, 705, 610), -- inside CowWorld.SafetyVolumes.Barn (z 579-674), which sets CowInBarn
        GRUMPY_MISSES = 3,
        GRUMPY_UNANSWERED = 5,   -- in-range Grumpy sends with no Fear rise -> plain Moo
        FEAR_LOG_INTERVAL = 5,
        LOG_FOLDER = "cowhub/caravanlogs",
    }
    local CFG = caravan.CONFIG
    caravan.NUM_ATTRS = { "EventId", "StartAt", "EndsAt", "Speed", "StopDistance", "StoppedAt", "LootEndsAt", "GoneAt", "LeftAt", "Fear", "FearAt" }
    caravan.KINDS = {
        Started = true, FrightSoon = true, Stopped = true, Escaped = true, PackedUp = true,
        Fright = true, FrightMissed = true, Loot = true, CrateOpened = true, Crate = true,
    }
    caravan.Config = sharedModule("CaravanConfig")
    caravan.Rules = sharedModule("CaravanRules")
    caravan.Route = sharedModule("CaravanRoute")

    caravan.debug = false
    caravan.grumpyState = "unknown" -- unknown / ok / rejected
    caravan.grumpyMisses = 0
    caravan.grumpyUnanswered = 0
    caravan.grumpyFear0 = 0
    caravan.lastMooStyle = nil
    caravan.hold = nil              -- { part, since, lastKeep } during a held kick
    caravan.kickBackoff = 0
    caravan.kickId = 100000         -- above the game's own RequestId counter
    caravan.savedCF = nil
    caravan.reface = false
    caravan.barrelLock = nil
    caravan.crates, caravan.barrels = {}, {}
    caravan.routes = {}
    caravan.folder = nil
    caravan.lastPhase, caravan.lastEventId = nil, nil
    caravan.lastMoo, caravan.lastKick, caravan.lastScan, caravan.lastReveal, caravan.lastFearLog = 0, 0, 0, 0, 0
    caravan.status = "Idle"
    caravan.stats = { caravans = 0, stopped = 0, moos = 0, frights = 0, missed = 0, kicks = 0, kickOk = 0, kickBad = 0, opened = 0, skins = 0, bites = 0, grazeOk = 0, grazeBad = 0, loot = 0 }
    caravan.logFile, caravan.logBuf, caravan.lastFlush = nil, {}, 0

    function caravan.serverNow()
        return workspace:GetServerTimeNow()
    end

    function caravan.root()
        local r = resolveRoot(resolveCharacter())
        return (r and r:IsA("BasePart")) and r or nil
    end

    function caravan.humanoid()
        return resolveHumanoid(resolveCharacter())
    end

    function caravan.flatDist(a, b)
        local dx, dz = a.X - b.X, a.Z - b.Z
        return math.sqrt(dx * dx + dz * dz)
    end

    -- For the other farms (barn trip, mining). The caravan farm itself only walks.
    function caravan.teleport(cf)
        local r = caravan.root()
        if not r then return end
        setRootCFrame(cf, r)
        hub.ground.heldAt = os.clock()
        pcall(function()
            r.AssemblyLinearVelocity = Vector3.zero
            r.AssemblyAngularVelocity = Vector3.zero
        end)
    end

    -- CARAVAN LAND BEGIN (scripts/test_autopilot.py runs this block with stubs)
    -- Teleport and hold the cow there until the ground under it has loaded. Waits for the cow itself to load
    -- first. False = the cow died, was stopped or the ground never came; it is not moved any further then.
    function caravan.land(cf, timeout)
        local t0 = os.clock()
        while caravan.loading() and os.clock() - t0 < 60 do task.wait(0.2) end
        t0 = os.clock()
        while os.clock() - t0 < (timeout or 60) do
            if caravan.blocked() then return false end
            caravan.teleport(cf)
            if caravan.groundAt(cf.Position) then return true end
            task.wait()
        end
        return false
    end
    -- CARAVAN LAND END

    function caravan.teleportBarn()
        return caravan.land(CFrame.new(CFG.BARN_POS))
    end

    function caravan.blocked()
        if farm.botCheckActive then return "bot check" end
        local c = resolveCharacter()
        for _, a in ipairs(chomp.BLOCK_ATTRS) do
            if plr:GetAttribute(a) == true or (c and c:GetAttribute(a) == true) then return a end
        end
        local h = caravan.humanoid()
        if not h or h.Health <= 0 then return "dead" end
        if caravan.loading() then return "cow is still loading" end
        return nil
    end

    function caravan.fire(name, ...)
        local rem = cowRemotes:FindFirstChild(name)
        if not rem then return false end
        local args = table.pack(...)
        return (pcall(function() rem:FireServer(table.unpack(args, 1, args.n)) end))
    end

    -- ---------- Debug log (JSONL in cowhub/caravanlogs) ----------
    -- Own sanitizer: the chomp debug helpers are staging-only (removed on promote)
    function caravan.sanitize(v, depth)
        local t = typeof(v)
        if t == "nil" or t == "boolean" or t == "string" then return v end
        if t == "number" then return (v ~= v or v == math.huge or v == -math.huge) and tostring(v) or v end
        if t == "Instance" then
            local ok, n = pcall(v.GetFullName, v)
            return ok and n or tostring(v)
        end
        if t == "table" then
            if depth >= 4 then return "<table>" end
            local out = {}
            for k, x in pairs(v) do out[tostring(k)] = caravan.sanitize(x, depth + 1) end
            return out
        end
        return tostring(v)
    end

    function caravan.log(kind, data)
        if not caravan.debug or not writefile then return end
        if not caravan.logFile then
            pcall(function()
                if makefolder then
                    if not (isfolder and isfolder("cowhub")) then pcall(makefolder, "cowhub") end
                    if not (isfolder and isfolder(CFG.LOG_FOLDER)) then pcall(makefolder, CFG.LOG_FOLDER) end
                end
                local name = CFG.LOG_FOLDER .. "/caravan_" .. os.date("%Y%m%d_%H%M%S") .. ".jsonl"
                writefile(name, "")
                caravan.logFile = name
            end)
            if not caravan.logFile then return end
        end
        local ok, line = pcall(HttpService.JSONEncode, HttpService, {
            t = math.floor(caravan.serverNow() * 1000) / 1000, k = kind, d = caravan.sanitize(data, 0),
        })
        if ok then table.insert(caravan.logBuf, line) end
    end

    function caravan.flushLog(force)
        if not caravan.logFile or #caravan.logBuf == 0 then return end
        local now = os.clock()
        if not force and now - caravan.lastFlush < 1 then return end
        caravan.lastFlush = now
        local chunk = table.concat(caravan.logBuf, "\n") .. "\n"
        table.clear(caravan.logBuf)
        pcall(function()
            if appendfile then
                appendfile(caravan.logFile, chunk)
            else
                writefile(caravan.logFile, (readfile and readfile(caravan.logFile) or "") .. chunk)
            end
        end)
    end

    -- ---------- Caravan state (CowGame.CaravanState attributes) ----------
    local function decode(v)
        if type(v) ~= "string" or v == "" then return nil end
        local ok, res = pcall(HttpService.JSONDecode, HttpService, v)
        return ok and res or nil
    end

    function caravan.readState()
        local f = caravan.folder
        if not f or not f.Parent then
            f = cowGame:FindFirstChild("CaravanState") -- the folder can be recreated
            caravan.folder = (f and f:IsA("Folder")) and f or nil
            f = caravan.folder
            if not f then return nil end
        end
        local st = {
            Phase = f:GetAttribute("Phase"),
            Kind = f:GetAttribute("Kind") or "Supply",
            Route = f:GetAttribute("Route"),
        }
        for _, k in ipairs(caravan.NUM_ATTRS) do
            local v = f:GetAttribute(k)
            st[k] = type(v) == "number" and v or nil
        end
        local kind = caravan.Config and caravan.Config.Kind and caravan.Config.Kind(st.Kind)
        st.Goal = (kind and kind.GuideGoal) or 1000
        st.Active = (st.Phase == "OnRoad" or st.Phase == "Stopped") and st.EventId ~= nil
        return st
    end

    -- The road of this caravan: { Points, Lengths, Length }, a point every 2 studs
    function caravan.getRoute(st)
        local Rules, Route = caravan.Rules, caravan.Route
        if not (Rules and Route and type(st.Route) == "string") then return nil end
        local route = caravan.routes[st.Route]
        if not route then
            local ok, built = pcall(Route.Build, st.Route)
            if not ok then return nil end
            route = built
            caravan.routes[st.Route] = route
        end
        return route
    end

    -- Same math the client uses to place the convoy (CaravanController:_distance / _pose)
    function caravan.routePose(st, lead)
        local route = caravan.getRoute(st)
        if not route then return nil end
        local ok, cf = pcall(caravan.Rules.Pose, route, caravan.guideDist(route, st, caravan.serverNow()) + (lead or 0))
        return ok and cf or nil
    end

    -- CARAVAN ROAD BEGIN (scripts/test_autopilot.py runs this block with stubs)
    -- Studs along the road where the guide is at server time `at`
    function caravan.guideDist(route, st, at)
        if st.Phase == "OnRoad" and st.StartAt and st.Speed then
            return caravan.Rules.Travelled(route, st.StartAt, st.Speed, at)
        end
        return st.StopDistance or 0
    end

    -- Where a cow at `pos` should join the road to get `goal` studs along it: point index and studs to walk.
    -- Off-road studs count double, so it takes the road unless that is a real detour
    function caravan.joinRoad(route, pos, goal)
        local best, bestCost = 1, math.huge
        for i, p in ipairs(route.Points) do
            local cost = 2 * caravan.flatDist(pos, p) + math.abs(route.Lengths[i] - goal)
            if cost < bestCost then best, bestCost = i, cost end
        end
        return best, bestCost
    end

    -- Can the cow walk there in time to scare the guide (or, once stopped, to loot)?
    function caravan.canReach(st, from, speed)
        local route = caravan.getRoute(st)
        if not route then return false end
        local onRoad, now = st.Phase == "OnRoad", caravan.serverNow()
        local left = (onRoad and st.EndsAt or st.LootEndsAt or now) - now - (onRoad and CFG.SCARE_SECONDS or CFG.LOOT_MIN)
        for t = 5, left, 5 do
            local _, studs = caravan.joinRoad(route, from, caravan.guideDist(route, st, now + t))
            if studs <= speed * t then return true end
        end
        return false
    end
    -- CARAVAN ROAD END

    -- Where the walk would start: a raid, the mine and the smithy put the cow back first
    function caravan.startPos()
        if fieldraid.inRaid() or plr:GetAttribute("CowFieldRaidRewardRoom") then return fieldraid.CAMP_POS end
        if autopilot.mine.running and autopilot.mine.home then return autopilot.mine.home.Position end
        if autopilot.gear.running and autopilot.gear.home then return autopilot.gear.home.Position end
        if fieldraid.smith.returnCF then return fieldraid.smith.returnCF.Position end
        local r = caravan.root()
        return r and r.Position
    end

    -- One step along the road toward `goal` studs, sprinting
    function caravan.walkRoad(route, goal, now)
        local r = caravan.root()
        if not r then return end
        local i = caravan.joinRoad(route, r.Position, goal)
        local target = route.Points[i]
        if caravan.flatDist(r.Position, target) <= 8 then
            local at = route.Lengths[i]
            target = caravan.Rules.Sample(route, at + math.clamp(goal - at, -12, 12))
        end
        fieldraid.travel(target, now, true)
    end

    function caravan.halt(now)
        fieldraid.stopWalk()
        fieldraid.setSprint(false, now)
        fieldraid.stuckPos = nil -- standing still on purpose is not being stuck
    end

    -- Back to the farm the caravan interrupted, on foot. The raid farm finds its own way to camp. True while walking
    function caravan.walkHome(now)
        local r, home = caravan.root(), caravan.savedCF and caravan.savedCF.Position
        if not r or not home or fieldraid.auto then return false end
        caravan.homeSince = caravan.homeSince or now
        local d = caravan.flatDist(r.Position, home)
        if d < 6 or now - caravan.homeSince > CFG.HOME_SECONDS then return false end
        local route = caravan.lastRoute
        if route and d > 60 then
            local exit, exitD = 1, math.huge -- road point nearest to home
            for i, p in ipairs(route.Points) do
                local off = caravan.flatDist(home, p)
                if off < exitD then exit, exitD = i, off end
            end
            if caravan.flatDist(r.Position, route.Points[exit]) > 12 and exitD < d then
                caravan.walkRoad(route, route.Lengths[exit], now)
                return true
            end
        end
        fieldraid.travel(home, now, true)
        return true
    end

    function caravan.guidePos(st)
        local convoy = workspace:FindFirstChild("CaravanConvoy")
        local guide = convoy and convoy:FindFirstChild("CaravanGuide", true)
        local hrp = guide and guide:FindFirstChild("HumanoidRootPart")
        if hrp and hrp:IsA("BasePart") then return hrp.Position, "model" end
        local cf = caravan.routePose(st)
        if cf then return cf.Position, "route" end
        return nil, "none"
    end

    -- Wool, Dye, Crazy Coal and event items; Wheat, Apples and Pumpkins (FoodKind) are left alone
    function caravan.isMaterial(barrel)
        local goods = caravan.Config and caravan.Config.Goods
        local good = goods and goods[barrel:GetAttribute("Goods")]
        return not (good and good.FoodKind)
    end

    -- CARAVAN COAL BEGIN (scripts/test_autopilot.py runs this block with stubs)
    -- Crazy Coal only once every other barrel is empty
    function caravan.coalLast(barrels)
        local rest = {}
        for _, p in ipairs(barrels) do
            if p:GetAttribute("Goods") ~= "CrazyCoal" then table.insert(rest, p) end
        end
        return #rest > 0 and rest or barrels
    end
    -- CARAVAN COAL END

    -- Open targets exactly as CaravanController shows them to the local player
    function caravan.scanTargets()
        local barrels, crates = {}, {}
        for _, p in ipairs(CollectionService:GetTagged("CowBiteTarget")) do
            if p:IsA("BasePart") and p:GetAttribute("CowBiteTargetKind") == "CaravanBarrel"
                and p:GetAttribute("Available") == true
                and (tonumber(p:GetAttribute("PortionsRemaining")) or 0) > 0 and caravan.isMaterial(p) then
                table.insert(barrels, p)
            end
        end
        local convoy = workspace:FindFirstChild("CaravanConvoy")
        if convoy then
            for _, d in ipairs(convoy:GetDescendants()) do
                if d:IsA("BillboardGui") and d.Name == "CrateKickPrompt" and d.Enabled
                    and d.Adornee and d.Adornee:IsA("BasePart") then
                    table.insert(crates, d.Adornee)
                end
            end
        end
        caravan.barrels, caravan.crates = caravan.coalLast(barrels), crates
    end

    -- ---------- Server replies: ClientEvent("Caravan" | "KickEmote" | "GrazeResult", payload) ----------
    function caravan.onClientEvent(name, a)
        if type(a) ~= "table" then return end
        if name == "KickEmote" then
            if type(a.RequestId) == "number" and a.RequestId >= 100000 then
                local s = caravan.stats
                if a.Ok == true then s.kickOk += 1 else s.kickBad += 1 end
                caravan.log("kick_result", a)
            end
            return
        end
        if name == "GrazeResult" then
            if type(a.NodeId) == "string" and string.match(a.NodeId, "^Caravan%d+_B%d+$") then
                if a.Accepted == true then
                    caravan.stats.grazeOk += 1
                else
                    caravan.stats.grazeBad += 1
                    if a.Reason == "OutsideCone" then caravan.reface = true end
                    caravan.log("graze_rejected", { node = a.NodeId, reason = a.Reason })
                end
            end
            return
        end
        if name ~= "Caravan" or not caravan.KINDS[a.Kind] then return end
        local s = caravan.stats
        local mine = tostring(a.ActorId) == tostring(plr.UserId)
        if a.Kind == "Fright" and mine then
            s.frights += 1
            caravan.grumpyUnanswered = 0
            if a.Action == "GrumpyMoo" then
                caravan.grumpyState, caravan.grumpyMisses = "ok", 0
            elseif a.Action == "Moo" and caravan.lastMooStyle == "GrumpyMoo" and caravan.grumpyState == "unknown" then
                caravan.grumpyMisses += 1
                if caravan.grumpyMisses >= CFG.GRUMPY_MISSES then
                    caravan.grumpyState = "rejected"
                    caravan.log("grumpy_rejected", { why = "credited_as_moo" })
                end
            end
        elseif a.Kind == "FrightMissed" then
            s.missed += 1
        elseif a.Kind == "CrateOpened" and mine then
            s.opened += 1
        elseif a.Kind == "Loot" then
            s.loot += 1
        elseif a.Kind == "Crate" then
            s.skins += 1
        end
        if not (a.Kind == "Fright" and not mine) then caravan.log("in", { mine = mine, payload = a }) end
    end

    -- ---------- Moo (Grumpy, falling back to plain Moo if the server doesn't credit it) ----------
    function caravan.tryMoo(now, st)
        if now - caravan.lastMoo < CFG.MOO_INTERVAL then return end
        caravan.lastMoo = now
        local grumpy = caravan.grumpyState ~= "rejected"
        local ok
        if grumpy then
            ok = caravan.fire("MooRequest", "Grumpy")
            if caravan.grumpyState == "unknown" and st then
                local fear = st.Fear or 0
                if caravan.grumpyUnanswered == 0 then caravan.grumpyFear0 = fear end
                caravan.grumpyUnanswered += 1
                if caravan.grumpyUnanswered > CFG.GRUMPY_UNANSWERED then
                    if fear <= caravan.grumpyFear0 then
                        caravan.grumpyState = "rejected"
                        caravan.log("grumpy_rejected", { why = "no_fear_rise", fear = fear })
                    end
                    caravan.grumpyUnanswered = 0
                end
            end
        else
            ok = caravan.fire("MooRequest")
        end
        caravan.lastMooStyle = grumpy and "GrumpyMoo" or "Moo"
        if ok then caravan.stats.moos += 1 end
    end

    -- Walk up to a part of the stopped caravan. True once within reach, facing it
    function caravan.approach(part, st, now)
        local r = caravan.root()
        if not r then return false end
        local d = caravan.flatDist(r.Position, part.Position)
        if d > CFG.ACT_REACH then
            local route = d > 40 and caravan.getRoute(st)
            if route then
                caravan.walkRoad(route, st.StopDistance or 0, now)
            else
                fieldraid.travel(part.Position, now, true)
            end
            caravan.reface = true
            return false
        end
        caravan.halt(now)
        if caravan.reface then
            fieldraid.face(part.Position)
            caravan.reface = false
        end
        return true
    end

    -- ---------- Held kick: "Hold" once (Target = crate model), "Keep" every 0.4 s, "Release" ----------
    function caravan.kickReady(now)
        if (tonumber(plr:GetAttribute("CowUpgrade_HindStrength")) or 0) < 1 then return false, "no_hind_strength" end
        if now - caravan.lastKick < CFG.KICK_INTERVAL then return false, "spacing" end
        local gate = math.max(tonumber(plr:GetAttribute("CowNextKickAt")) or 0, tonumber(plr:GetAttribute("CowKickPendingUntil")) or 0)
        if caravan.serverNow() < gate then return false, "server_cooldown" end
        return true
    end

    function caravan.kickAim(part, withTarget)
        caravan.kickId = caravan.kickId % 2147483647 + 1
        local aim = { Position = part.Position, RequestId = caravan.kickId }
        if withTarget then
            local model = part.Parent
            aim.Target = (model and model:IsA("Model")) and model or part
        end
        return aim
    end

    function caravan.releaseKick(why)
        if not caravan.hold then return end
        caravan.fire("KickRequest", nil, "Release")
        caravan.log("kick_release", { why = why, held = os.clock() - caravan.hold.since })
        caravan.hold = nil
    end

    function caravan.grounded()
        local h = caravan.humanoid()
        return h ~= nil and h.FloorMaterial ~= Enum.Material.Air and not h.Sit
    end

    function caravan.holdKick(part, now)
        local hold = caravan.hold
        if hold and hold.part ~= part then
            caravan.releaseKick("target_changed")
            hold = nil
        end
        if not hold then
            if now < caravan.kickBackoff then return "backoff" end
            if not caravan.grounded() then return "airborne" end
            local ok, why = caravan.kickReady(now)
            if not ok then return why end
            caravan.lastKick = now
            if caravan.fire("KickRequest", caravan.kickAim(part, true), "Hold") then caravan.stats.kicks += 1 end
            caravan.hold = { part = part, since = now, lastKeep = now }
            caravan.log("kick_hold", { part = part, id = caravan.kickId })
            return "hold"
        end
        if now - hold.since > CFG.KICK_HOLD_MAX then
            caravan.releaseKick("timeout")
            caravan.kickBackoff = now + CFG.KICK_RETRY
            return "timeout"
        end
        if now - hold.lastKeep < CFG.KICK_KEEP then return "holding" end
        local c = resolveCharacter()
        if now - hold.since > CFG.KICK_HOLD_CONFIRM and not (c and c:GetAttribute("CowKickHolding") == true) then
            caravan.releaseKick("not_holding")
            caravan.kickBackoff = now + CFG.KICK_RETRY
            return "dropped"
        end
        if not caravan.grounded() then
            caravan.releaseKick("airborne")
            return "airborne"
        end
        hold.lastKeep = now
        caravan.fire("KickRequest", caravan.kickAim(part), "Keep")
        return "holding"
    end

    -- ---------- Crate reveal: the hub's safe dismiss matcher (never wear / equip) ----------
    function caravan.closeReveal(now)
        if plr:GetAttribute("CowCrateRevealOpen") ~= true then return end
        if now - caravan.lastReveal < CFG.REVEAL_RETRY then return end
        caravan.lastReveal = now
        local pg = plr:FindFirstChildOfClass("PlayerGui")
        local gui = pg and pg:FindFirstChild("CaravanCrateReveal")
        if not gui then return end
        for _, d in ipairs(gui:GetDescendants()) do
            if isRewardDismissButton(d) and activateGuiButton(d, VirtualInput) then
                caravan.log("reveal_close", { button = d.Name })
                return
            end
        end
        caravan.log("reveal_stuck", {})
    end

    -- ---------- Takeover / handback ----------
    -- Stops what the heartbeat farms were doing so nothing fights the caravan for the character
    function caravan.takeover()
        caravan.active = true
        chomp.release()
        if dodge.isDodging or dodge.isUnderground then pcall(dodge.cleanup) end
        aerial.active = false
        local r, h = caravan.root(), caravan.humanoid()
        if r then pcall(function() r.Anchored = false end) end -- an interrupted farm may have left it anchored
        if h then pcall(function() h:Move(Vector3.zero, false) end) end
        caravan.savedCF = r and r.CFrame
        caravan.log("takeover")
    end

    function caravan.handback(why)
        caravan.releaseKick("handback")
        caravan.halt(os.clock())
        caravan.savedCF, caravan.barrelLock, caravan.homeSince = nil, nil, nil
        farm.lastStuckCheckPos, farm.lastStuckCheckTime, farm.currentTargetNode = nil, 0, nil
        caravan.active = false
        autopilot.release("caravan")
        caravan.log("handback", { why = why })
    end

    -- A raft voyage keeps running: teleporting off a moving raft would lose it
    function caravan.raftBusy()
        return rafting.enabled == true and rafting.isSailing == true
    end

    -- ---------- Phases ----------
    function caravan.scareStep(st, now)
        local pos, src = caravan.guidePos(st)
        if not pos then
            caravan.status = "OnRoad: guide not found"
            return
        end
        local r = caravan.root()
        if not r then return end
        local d, route = caravan.flatDist(r.Position, pos), caravan.getRoute(st)
        if d > 12 and route then
            caravan.walkRoad(route, caravan.guideDist(route, st, caravan.serverNow()), now)
        else
            -- Beside him: walk with the caravan, a little ahead of the guide
            local cf = caravan.routePose(st)
            fieldraid.setSprint(false, now)
            fieldraid.stuckPos = nil
            fieldraid.moveGoal(pos + (cf and cf.LookVector * CFG.GUIDE_LEAD or Vector3.zero), now)
        end
        if d <= CFG.SCARE_RADIUS then caravan.tryMoo(now, st) end
        caravan.status = string.format("%s (%s) · fear %d/%d · %.0f studs",
            d <= CFG.SCARE_RADIUS and "Scaring" or "Walking to the caravan", src, math.floor(st.Fear or 0), st.Goal, d)
        if now - caravan.lastFearLog >= CFG.FEAR_LOG_INTERVAL then
            caravan.lastFearLog = now
            caravan.log("fear", { fear = st.Fear, goal = st.Goal, src = src, dist = d, at = r.Position })
        end
    end

    -- The target already being worked on while it is still open, else the closest one
    function caravan.nearest(list, current)
        if current and current.Parent and table.find(list, current) then return current end
        local r, best, bestD = caravan.root(), nil, math.huge
        for _, part in ipairs(list) do
            local d = r and part.Parent and caravan.flatDist(r.Position, part.Position) or math.huge
            if d < bestD then best, bestD = part, d end
        end
        return best
    end

    function caravan.lootStep(st, now)
        -- A farmer is hitting the cow: moos scare farmers off (CaravanConfig.Intimidation.FarmerGoal)
        if now - (caravan.stunnedAt or -math.huge) < 8 then caravan.tryMoo(now) end
        if now - caravan.lastScan >= CFG.TARGET_SCAN then
            caravan.lastScan = now
            caravan.scanTargets()
        end
        -- Can't kick without HindStrength: graze instead
        local crate = (tonumber(plr:GetAttribute("CowUpgrade_HindStrength")) or 0) >= 1
            and caravan.nearest(caravan.crates, caravan.hold and caravan.hold.part)
        if crate then
            local why = caravan.approach(crate, st, now) and caravan.holdKick(crate, now) or "walking"
            caravan.status = string.format("Kicking crates · %d left · %s", #caravan.crates, why)
            return
        end
        caravan.releaseKick("no_crate")
        -- One barrel at a time until it empties (rotating between barrels just hits ChewCooldown)
        local lock = caravan.nearest(caravan.barrels, caravan.barrelLock)
        caravan.barrelLock = lock
        if not lock then
            caravan.halt(now)
            caravan.status = "Looted"
            -- Only food left: done with this caravan. The cargo can take a moment to show up after the stop
            if caravan.serverNow() - (st.StoppedAt or 0) > 5 and plr:GetAttribute("CowCrateRevealOpen") ~= true then
                caravan.doneEvent = st.EventId
            end
            return
        end
        local nodeId = lock:GetAttribute("CowBiteTargetId") or lock:GetAttribute("NodeId")
        if caravan.approach(lock, st, now) and type(nodeId) == "string" and chomp.fireBarrel(nodeId, lock, now) then
            caravan.stats.bites += 1
        end
        caravan.status = string.format("Collecting %s · %d barrels left · %ds", tostring(lock:GetAttribute("DisplayName")), #caravan.barrels,
            math.max(0, math.floor((st.LootEndsAt or 0) - caravan.serverNow())))
    end

    function caravan.onPhase(st, prev)
        caravan.log("phase", { from = prev, to = st and st.Phase, event = st and st.EventId, fear = st and st.Fear })
        if st and st.Phase == "OnRoad" and prev ~= "OnRoad" then
            caravan.stats.caravans += 1
            caravan.barrelLock = nil
        elseif st and st.Phase == "Stopped" then
            caravan.stats.stopped += 1
        end
    end

    function caravan.step(now)
        local st = caravan.readState()
        local phase, eventId = st and st.Phase, st and st.EventId
        if phase ~= caravan.lastPhase or eventId ~= caravan.lastEventId then
            local prev = caravan.lastPhase
            caravan.lastPhase, caravan.lastEventId = phase, eventId
            caravan.onPhase(st, prev)
        end
        if not caravan.enabled then
            if caravan.active then caravan.handback("toggle_off") end
            caravan.status = "Off"
            return
        end
        if autopilot.enabled and autopilot.gear.due == autopilot.gear.ARMOR then
            if caravan.active then caravan.handback("armor") end
            caravan.status = "Waiting: " .. autopilot.gear.ARMOR .. " goes first"
            return
        end
        if caravan.active then caravan.closeReveal(now) end
        local live = st and st.Active and st.EventId ~= caravan.doneEvent
        if live and now - (caravan.lastReach or 0) > 2 then
            caravan.lastReach = now
            local from = caravan.startPos()
            caravan.reachable = from ~= nil and caravan.canReach(st, from, tonumber(plr:GetAttribute("WalkSpeed")) or 16)
        end
        caravan.live = live == true and (caravan.active or caravan.reachable == true)
        if not live then
            if not caravan.active then
                caravan.status = st and st.Active and "Caravan looted" or "Waiting for caravan"
                return
            end
            local why = caravan.blocked()
            if why then caravan.status = "Paused: " .. why return end
            if caravan.walkHome(now) then caravan.status = "Walking back" return end
            caravan.handback(st and st.Active and "looted" or "caravan_left")
            caravan.status = "Waiting for caravan"
            return
        end
        if not caravan.active then
            if not caravan.live then
                caravan.status = "Caravan " .. tostring(phase) .. " · too far to walk there in time"
                return
            end
            if autopilot.active then
                caravan.status = "Waiting for the rebirth"
                return
            end
            if caravan.raftBusy() then
                caravan.status = "Caravan " .. tostring(phase) .. " · waiting for the raft voyage"
                return
            end
            if fieldraid.inRaid() then
                fieldraid.leaveNow()
                caravan.status = "Leaving the field raid for the caravan"
                return
            end
            if plr:GetAttribute("CowFieldRaidRewardRoom") then
                caravan.status = "Caravan " .. tostring(phase) .. " · waiting for the harvest meadow"
                return
            end
            if not autopilot.claim("caravan") then
                caravan.status = "Caravan " .. tostring(phase) .. " · waiting for " .. tostring(autopilot.holder()) .. " to finish"
                return
            end
            caravan.takeover()
        end
        local why = caravan.blocked()
        if why then
            caravan.releaseKick("blocked")
            if why ~= "bot check" then caravan.halt(now) end
            if why == "CowStunned" then caravan.stunnedAt = now end
            caravan.status = "Paused: " .. why
            return
        end
        caravan.lastRoute = caravan.getRoute(st)
        if phase == "OnRoad" then
            caravan.scareStep(st, now)
        elseif phase == "Stopped" then
            caravan.lootStep(st, now)
        end
    end

    local clientEvent = cowRemotes:FindFirstChild("ClientEvent")
    if clientEvent and clientEvent:IsA("RemoteEvent") then
        table.insert(scriptConnections, clientEvent.OnClientEvent:Connect(function(name, payload)
            if caravan.enabled then caravan.onClientEvent(name, payload) end
        end))
    end

    -- Own loop: runs whether or not any heartbeat farm is on; ends with this hub instance
    hub.spawn(function()
        while _G.CowHubConnections == scriptConnections do
            local ok, err = pcall(caravan.step, os.clock())
            if not ok then
                caravan.status = "Error: " .. tostring(err)
                caravan.log("step_error", { err = tostring(err) })
            end
            if caravan.debug then caravan.flushLog(false) end
            task.wait(CFG.LOOP_DT)
        end
        if caravan.active then pcall(caravan.handback, "unload") end
        caravan.enabled = false
        caravan.flushLog(true)
    end)
end

-- ==========================
-- UI SETUP: Caravan Raid Tab
-- ==========================
do
    local CaravanTab = tabs.Raids

    CaravanTab:CreateSection({ Name = "Caravan Raid" })

    CaravanTab:CreateToggle({
        Name = "Caravan Autofarm (overrides other farms)",
        CurrentValue = false,
        Flag = "Toggle_CaravanAutofarm",
        Callback = function(Value)
            caravan.enabled = Value == true
            if caravan.enabled then
                caravan.grumpyState, caravan.grumpyMisses, caravan.grumpyUnanswered = "unknown", 0, 0
            end
        end,
    })

    -- Debug Logs dropdown (Settings) calls this
    function caravan.setDebug(Value)
        caravan.debug = Value == true
        if not caravan.debug then caravan.flushLog(true) end
    end

    do
        local card
        local title, body = "Caravan: --", "Waiting for caravan"
        if CaravanTab.CreateText then
            pcall(function() card = CaravanTab:CreateText({ name = title, text = body }) end)
        end
        if not card and CaravanTab.CreateParagraph then
            pcall(function() card = CaravanTab:CreateParagraph({ Title = title, Content = body }) end)
        end
        hub.spawn(function()
            while card and _G.CowHubConnections == scriptConnections do
                task.wait(1)
                local s, st = caravan.stats, caravan.readState()
                local t = string.format("Caravan: %s", caravan.status)
                local b = string.format(
                    "Grumpy: %s · Override: %s\nPhase: %s · Kind: %s\nCaravans %d · Stopped %d\nMoos %d · Frights %d · Missed %d\nKicks %d (ok %d / rejected %d) · Crates opened %d · Skins %d\nBites %d (ok %d / rejected %d) · Loot drops %d%s",
                    caravan.grumpyState,
                    caravan.active and "ACTIVE" or "idle",
                    tostring(st and st.Phase or "none"), tostring(st and st.Kind or "-"),
                    s.caravans, s.stopped, s.moos, s.frights, s.missed, s.kicks, s.kickOk, s.kickBad, s.opened, s.skins,
                    s.bites, s.grazeOk, s.grazeBad, s.loot,
                    caravan.debug and caravan.logFile and ("\nLog: " .. caravan.logFile) or "")
                pcall(function()
                    if card.SetTitle then
                        card:SetTitle(t)
                        card:Set(b)
                    elseif card.Set then
                        card:Set({ Title = t, Content = b })
                    end
                end)
            end
        end)
    end
end

