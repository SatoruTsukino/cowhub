-- AUTOPILOT MINE BEGIN (scripts/test_autopilot.py runs this block with stubs)
-- In farming order: ores (rarest first), wood, fishing
autopilot.mine.RESOURCES = {
    { id = "MithrilOre", label = "Mithril Ore" },
    { id = "GoldOre", label = "Gold Ore" },
    { id = "ManatiteCrystal", label = "Manatite Crystals" },
    { id = "CrazyCoal", label = "Crazy Coal" },
    { id = "PigIron", label = "Pig Iron" },
    { id = "CowCopper", label = "Cow Copper" },
    { id = "FjordenBluwoodLogs", label = "Fjorden Bluwood Logs", kind = "wood" },
    { id = "MapleLogs", label = "Maple Logs", kind = "wood" },
    { id = "WeepingWillowLogs", label = "Weeping Willow Logs", kind = "wood" },
    { id = "DarkOakLogs", label = "Dark Oak Logs", kind = "wood" },
    { id = "OakWood", label = "Oak Wood", kind = "wood" },
    { id = "BirchWood", label = "Birch Wood", kind = "wood" },
    { id = "SpruceWood", label = "Spruce Wood", kind = "wood" },
    { id = "WillowWood", label = "Willow Wood", kind = "wood" },
    { id = "Applewood", label = "Applewood", kind = "wood" },
    { id = "Diamond", label = "Diamond", kind = "fish" },
    { id = "Sapphire", label = "Sapphire", kind = "fish" },
    { id = "Aquamarine", label = "Aquamarine", kind = "fish" },
    { id = "Obsidian", label = "Obsidian", kind = "fish" },
    { id = "Pearl", label = "Pearl", kind = "fish" },
    { id = "GoldNugget", label = "Gold Nugget", kind = "fish" },
    { id = "Chicken", label = "Chicken", kind = "fish" },
    { id = "Catfish", label = "Catfish", kind = "fish" },
    { id = "CopperIngot", label = "Copper Ingot", kind = "fish" },
    { id = "Rubber", label = "Rubber", kind = "fish" },
    { id = "Stone", label = "Stone", kind = "fish" },
    { id = "Glass", label = "Glass", kind = "fish" },
    { id = "Driftwood", label = "Driftwood", kind = "fish" },
}

-- Goal from the text field; nil = not a number
function autopilot.mineGoal(text)
    text = string.lower((string.gsub(tostring(text or ""), "[%s,]", "")))
    if text == "" then return 0 end
    local num, unit = string.match(text, "^(%d+%.?%d*)([km]?)$")
    if not num then return nil end
    return math.floor(tonumber(num) * (unit == "k" and 1e3 or unit == "m" and 1e6 or 1))
end

function autopilot.mineKind(id)
    for _, r in ipairs(autopilot.mine.RESOURCES) do
        if r.id == id then return r.kind or "ore" end
    end
end

function autopilot.mineNeeds(id, mats)
    if not autopilot.mine.on[autopilot.mineKind(id)] then return false end
    if autopilot.gear.need and (autopilot.gear.need[id] or 0) > 0 then return true end
    if not autopilot.mine.pick[id] then return false end
    local goal = autopilot.mine.goal[id] or 0
    return goal <= 0 or luckyCrates.count(mats, id) < goal
end

-- The next armor needs ores, and no Mithril: nothing to wait for
function autopilot.armorOres()
    local need, ores = autopilot.gear.need, false
    for id in pairs(need or {}) do ores = ores or autopilot.mineKind(id) == "ore" end
    return ores and not need.MithrilOre
end

-- Seconds between two cycles. None after a turn that only ran out of time (tally.more): there is more to get right away
function autopilot.mineRest(why, tally)
    return why == "cycle done" and tally.more and 0 or 30
end

function autopilot.mineDue(mats)
    local m, filler = autopilot.mine, autopilot.fillerNow()
    if m.running then return false end
    -- Between raids a cycle is only worth it with Mithril back; without raids one follows the other
    local gate = (autopilot.armorOres() or filler == autopilot.FARMS) and m.restAt or m.mithrilAt
    if not m.cut and os.clock() < gate then return false end
    -- One cycle per raid or voyage; while the rebirth waits for lanterns, as soon as Mithril is back
    if (filler == "Field Raid" or filler == "River Rafting") and not m.raided and not autopilot.lanternWait then return false end
    for _, r in ipairs(m.RESOURCES) do
        if autopilot.mineNeeds(r.id, mats) then return true end
    end
    return false
end

-- "Mithril Ore 68/100 · Cow Copper 2437 (no limit)"
function autopilot.mineSummary(mats)
    local parts = {}
    for _, r in ipairs(autopilot.mine.RESOURCES) do
        if autopilot.mine.pick[r.id] and autopilot.mine.on[r.kind or "ore"] then
            local have, goal = luckyCrates.count(mats, r.id), autopilot.mine.goal[r.id] or 0
            table.insert(parts, r.label .. " " .. have .. (goal > 0 and ("/" .. goal .. (have >= goal and " done" or "")) or " (no limit)"))
        end
    end
    return table.concat(parts, " · ")
end
-- AUTOPILOT MINE END

function autopilot.mineNodes(id)
    if id == "ManatiteCrystal" then return table.clone(manatite.getModels() or {}) end
    local list, resources = {}, getResourcesFolder()
    for _, m in ipairs(resources and resources:GetDescendants() or {}) do
        if m:IsA("Model") and string.match(m.Name, "^(%a+)_?%d+$") == id then table.insert(list, m) end
    end
    return list
end

-- One node: go there, let it stream in, bite until it is gone. Returns "mined", "empty" (not grown back),
-- "skip" (mob next to one that takes several bites), "weak" (Bite Strength too low), "failed" or "stop"
function autopilot.mineNode(id, model, go)
    local crystal = id == "ManatiteCrystal"
    local function target()
        if crystal then return manatite.getGrazeTarget(model) end
        local ore = model:FindFirstChild("Ore")
        return ore and ore:IsA("BasePart") and ore or nil
    end
    local home = model:GetPivot().Position
    task.spawn(function() pcall(function() plr:RequestStreamAroundAsync(home, 5) end) end)
    local t0, lastBite, bites = os.clock(), 0, 0
    local part = target()
    -- The first node of a far-off cave can take a while to stream in
    while os.clock() - t0 < ((not part or crystal and bites > 0) and 15 or 6) do
        if not go() then return "stop" end
        if not model.Parent then return "failed" end
        part = target()
        -- Held in place every step: there is no floor to stand on until the area has streamed in
        caravan.teleport(CFrame.new((part and part.Position or home) + Vector3.new(0, 2.5, 0)))
        if part then
            if bites == 0 and lastBite == 0 then t0, lastBite = os.clock(), 0.1 end -- arrived: the bite clock starts now
            local open
            if crystal then open = manatite.isAvailable(part, model) else open = part:GetAttribute("Available") ~= false end
            if not open then return bites > 0 and "mined" or "empty" end
            local spare = (tonumber(plr:GetAttribute("CowBiteStrength")) or math.huge) - (tonumber(part:GetAttribute("MinBiteStrength")) or 0)
            if spare < 0 then return "weak" end
            -- CavernConfig.GetMiningDamage; an ore that breaks in one bite is gone before a mob can hit
            local oneBite = not crystal and math.floor(spare / 2) + 1 >= (tonumber(part:GetAttribute("Health")) or math.huge)
            if not oneBite and mithril.isPositionNearMob(part.Position) then return "skip" end
            -- The first bite waits until the server has seen the cow arrive
            if os.clock() - math.max(lastBite, t0) >= 0.3 then
                lastBite = os.clock()
                bites += 1
                chompEvent:FireServer(part:GetAttribute("NodeId") or (crystal and manatite or mithril).getPayload(model.Name))
            end
        end
        task.wait(0.1)
    end
    return "failed"
end

-- Every node of one resource, nearest first. Returns false when the whole pass has to end.
function autopilot.mineResource(r, go)
    local m = autopilot.mine
    local nodes, mined, failed = autopilot.mineNodes(r.id), 0, 0
    local total = #nodes
    while #nodes > 0 do
        local mats = (cosmetics.getProfile() or {}).Materials or {}
        if not autopilot.mineNeeds(r.id, mats) then return true end
        if not go() then return false end
        local at, best, bestD = getRootPos(root) or Vector3.zero, nil, math.huge
        for i, model in ipairs(nodes) do
            local d = model.Parent and (model:GetPivot().Position - at).Magnitude or math.huge
            if d < bestD then best, bestD = i, d end
        end
        if not best then return true end
        local goal = m.goal[r.id] or 0
        m.status = string.format("mining %s, node %d of %d · have %d%s", r.label, total - #nodes + 1, total,
            luckyCrates.count(mats, r.id), goal > 0 and (" of " .. goal) or "")
        local got = autopilot.mineNode(r.id, table.remove(nodes, best), go)
        m.last = r.id .. " " .. got
        m.tally[got] = (m.tally[got] or 0) + 1
        if got == "stop" then return false end
        if got == "weak" then
            m.note = "Bite Strength is too low for " .. r.label
            return true
        end
        if got ~= "empty" then m.anyUp = true end
        if got == "mined" and r.id == "MithrilOre" then m.mithrilAt = os.clock() + m.RESPAWN end
        if got == "mined" then mined, failed = mined + 1, 0 elseif got == "failed" then failed += 1 end
        if failed >= 5 then
            m.note = r.label .. ": 5 nodes in a row gave nothing"
            return true
        end
    end
    return true
end

-- ---------- Wood: kick a tree down, eat its logs ----------
autopilot.wood = {
    STAND = 6,           -- studs from the middle of the trunk; a kick reaches about 9 from its bark
    CYCLE = 180,         -- one turn at the trees per resource cycle
    NEAR = 100,          -- the next tree is kicked down while the last one falls, if it is this close to it
    DROP = 2.7,          -- the logs are there 2.1 s after the tree starts to fall, all at once (KickCombat.FallSeconds)
    REACH = 7,           -- studs from the middle of the cow to a log; the game itself bites up to 9
    GIVE_UP = 4,         -- seconds at one log before the next one gets its turn
    kickId = 0, nextBite = 0, ateAt = 0,
}

-- WOOD BEGIN (scripts/test_autopilot.py runs this block with stubs)

-- Index of the tree that gives the most logs per second from `at`; with `near`, only trees that close.
-- damage = one kick, chew = seconds per log
function autopilot.bestTree(trees, at, near, damage, chew)
    local best, bestRate = nil, 0
    for i, t in ipairs(trees) do
        local d = (t.pos - at).Magnitude
        if not near or d <= near then
            -- 1.35 s per kick. A second per 100 studs: far-off places have to stream in
            local rate = t.logs / (math.ceil(t.hp / math.max(damage, 1)) * 1.35 + t.logs * chew + d / 100)
            if rate > bestRate then best, bestRate = i, rate end
        end
    end
    return best
end
-- WOOD END

-- Every standing tree that gives a wanted wood. Trees on players' plots and those that never fall are left alone.
function autopilot.woodTrees(wants)
    local combat = require(cowGame.Shared.KickCombat)
    local hind = tonumber(plr:GetAttribute("CowUpgrade_HindStrength")) or 0
    local world, list, weak = workspace:FindFirstChild("CowWorld"), {}, nil
    for _, folder in ipairs({ getResourcesFolder() or false, world and world:FindFirstChild("Geometry") or false }) do
        for _, m in ipairs(folder and folder:GetDescendants() or {}) do
            if m:IsA("Model") and m:GetAttribute("CowGeneratedTree") == true and m:GetAttribute("CowTreeFelled") ~= true
                and m:GetAttribute("CowTreeImmortal") ~= true and not m:GetAttribute("PlotOwnerUserId") and (tonumber(m:GetAttribute("GrowthProgress")) or 1) >= 1 then
                local species = m:GetAttribute("Species")
                local id = combat.WoodBySpecies[species]
                if id and wants(id) then
                    if hind >= combat.TreeRequiredLevel(species) then
                        -- Not the BasePosition attribute: 24 trees of the Fisherman's forest carry another tree's
                        table.insert(list, { model = m, id = id, pos = m:GetPivot().Position,
                            -- Unknown until the first kick on some trees
                            logs = tonumber(m:GetAttribute("CowTreeWoodPieces")) or 4, hp = tonumber(m:GetAttribute("CowTreeHealth")) or 300 })
                    else
                        weak = id
                    end
                end
            end
        end
    end
    return list, weak
end

-- The main loop, and Mob Aura with it, is paused while a resource farm has the cow: bite what attacks it from here.
-- True while there is something in reach.
function autopilot.fightOff()
    local at = farm.autoChompMobs and getRootPos(root)
    return at and farm.processMobAura(os.clock(), at) or false
end

-- Kicks one tree down. Returns "felled", "failed" or "stop"
function autopilot.fellTree(t, go)
    local w, tree = autopilot.wood, t.model
    local away = ((getRootPos(root) or t.pos) - t.pos) * Vector3.new(1, 0, 1)
    away = away.Magnitude > 1 and away.Unit or Vector3.xAxis
    local spot, stand
    local function land()
        spot = t.pos + away * w.STAND + Vector3.new(0, 3.5, 0)
        stand = CFrame.lookAt(spot, Vector3.new(t.pos.X, spot.Y, t.pos.Z))
        return caravan.land(stand, 15)
    end
    if not land() then return go() and "failed" or "stop" end
    local t0, fought = os.clock(), false
    local movedAt, health, misses = t0, tree:GetAttribute("CowTreeHealth"), 0
    while tree.Parent and tree:GetAttribute("CowTreeFelled") ~= true do
        if not go() then return "stop" end
        if os.clock() - t0 > 20 then return "failed" end
        if autopilot.fightOff() then
            fought = true
            task.wait(0.1)
            continue
        elseif fought then -- the fight turned the cow away from the tree
            fought = false
            caravan.teleport(stand)
            movedAt = os.clock()
        end
        local trunk, r, now = tree:FindFirstChild("Trunk"), caravan.root(), os.clock()
        if trunk and trunk:IsA("BasePart") and r then
            if caravan.flatDist(r.Position, spot) > 4 then
                caravan.teleport(stand)
                movedAt = now
            elseif now - movedAt >= 0.2 and caravan.grounded() and caravan.kickReady(now) then -- a kick sent on arrival misses
                local left = tree:GetAttribute("CowTreeHealth")
                misses, health = left == health and misses + 1 or 1, left
                if misses > 2 then -- two kicks without damage: something is in the way, try the next side
                    misses, away = 0, Vector3.new(-away.Z, 0, away.X)
                    if not land() then return go() and "failed" or "stop" end
                    movedAt = os.clock()
                    continue
                end
                caravan.lastKick = now
                w.kickId += 1
                caravan.fire("KickRequest", { Position = trunk:GetClosestPointOnSurface(r.Position), RequestId = w.kickId, Target = tree })
            end
        end
        task.wait(0.1)
    end
    t.fellAt = os.clock()
    return "felled"
end

-- WOOD LOGS BEGIN (scripts/test_autopilot.py runs this block with stubs)
-- Eats the logs around a felled tree until none is left. Returns "mined", "failed" or "stop"
function autopilot.eatLogs(t, go)
    local w, since, t0, last, movedAt = autopilot.wood, {}, os.clock(), 0, 0
    local chew = (tonumber(plr:GetAttribute("ChewCooldown")) or 0.7) + 0.02
    while os.clock() - t0 < 30 do
        if not go() then return "stop" end
        if autopilot.fightOff() then
            last = os.clock()
            table.clear(since) -- the fight is not the log's fault
            task.wait(0.1)
            continue
        end
        -- The nearest to the cow: the next tree's logs can lie among them
        local r, now, log, logD = caravan.root(), os.clock(), nil, math.huge
        for _, part in ipairs(game:GetService("CollectionService"):GetTagged("CowWoodTarget")) do
            if part:IsA("BasePart") and part:IsDescendantOf(workspace) and part:GetAttribute("Available") ~= false
                and r and now - (since[part] or now) < w.GIVE_UP and caravan.flatDist(part.Position, t.pos) < 45 then
                local d = caravan.flatDist(part.Position, r.Position)
                if d < logD then log, logD = part, d end
            end
        end
        if log then
            last = now
            since[log] = since[log] or now
            -- On a slope the ground pushes the cow up to 5.3 above a thin log
            if logD > 2 or (r.Position - log.Position).Magnitude > w.REACH then
                caravan.teleport(CFrame.new(log.Position + Vector3.new(0, 2.5, 0)))
                movedAt = now
            elseif now >= w.nextBite and now - movedAt >= 0.1 then -- the server has to see the cow at the log first
                w.nextBite = now + chew
                chompEvent:FireServer(log:GetAttribute("NodeId"))
                while log:IsDescendantOf(workspace) and os.clock() < w.nextBite do task.wait() end
                if not log:IsDescendantOf(workspace) then w.ateAt = os.clock() end
            end
        elseif now > t.fellAt + w.DROP and now - last > 0.3 then
            break
        end
        task.wait(0.05)
    end
    return w.ateAt > t.fellAt and "mined" or "failed"
end
-- WOOD LOGS END

-- WOOD TURN BEGIN (scripts/test_autopilot.py runs this block with stubs)
-- One turn at the trees. Returns false when the whole pass has to end.
function autopilot.woodSession(go)
    local m = autopilot.mine
    local function mats() return (cosmetics.getProfile() or {}).Materials or {} end
    local wanted = false
    for _, r in ipairs(m.RESOURCES) do
        if r.kind == "wood" and autopilot.mineNeeds(r.id, mats()) then wanted = true break end
    end
    if not wanted then return true end
    local last, note, tally = autopilot.chopTrees(go, function(id) return autopilot.mineNeeds(id, mats()) end, function(id)
        m.status = "chopping " .. id .. " · have " .. luckyCrates.count(mats(), id)
    end)
    m.last, m.note = last, note or m.note
    for got, n in pairs(tally) do m.tally[got] = (m.tally[got] or 0) + n end
    return not tally.stop
end

-- Chops the trees whose wood `wants`, most logs per second first. The next tree goes down while the last one falls.
-- Returns the last result, a note and the results counted.
function autopilot.chopTrees(go, wants, status)
    local w, combat = autopilot.wood, require(cowGame.Shared.KickCombat)
    local since, failed, last, tally = os.clock(), 0, nil, {}
    local trees, weak = autopilot.woodTrees(wants)
    if #trees == 0 and weak then return last, "Hind Strength is too low for the trees you picked", tally end
    local damage = combat.TreeDamage(combat.Power(tonumber(plr:GetAttribute("CowUpgrade_HindStrength")) or 0,
        tonumber(plr:GetAttribute("CowGrowthScale")) or 1))
    local chew = (tonumber(plr:GetAttribute("ChewCooldown")) or 0.7) + 0.1
    local function count(t, got)
        last = t.id .. " " .. got
        tally[got] = (tally[got] or 0) + 1
        failed = got == "failed" and failed + 1 or 0
    end
    local down -- felled, its logs not eaten yet
    while true do
        for i = #trees, 1, -1 do
            local t = trees[i]
            if not t.model.Parent or t.model:GetAttribute("CowTreeFelled") == true or not wants(t.id) then
                table.remove(trees, i)
            end
        end
        local best = os.clock() - since < w.CYCLE
            and autopilot.bestTree(trees, down and down.pos or getRootPos(root) or Vector3.zero, down and w.NEAR, damage, chew)
        if not best and not down then
            if #trees > 0 then tally.more = 1 end -- only the time ran out
            return last, nil, tally
        end
        local t, got, ate = best and table.remove(trees, best), nil, nil
        if t then
            status(t.id)
            got = autopilot.fellTree(t, go)
        end
        if down and got ~= "stop" then
            ate = autopilot.eatLogs(down, go)
            if ate ~= "stop" then count(down, ate) end
        end
        if got == "stop" or ate == "stop" then
            tally.stop = 1
            return last, nil, tally
        end
        if got == "failed" then count(t, got) end
        down = got == "felled" and t or nil
        if failed >= 4 and not down then return last, "Wood: 4 trees in a row gave nothing", tally end
    end
end

-- WOOD TURN END

-- ---------- Fishing: every fishing goal shares one session, as each cast can bring any of them ----------
-- FISHING BEGIN (scripts/test_autopilot.py runs this block with stubs)
autopilot.fish = {
    DOCK = Vector3.new(-673, 700.5, 50), -- Fisherman's dock: the spots only exist on the client around here
    RANGE = 16,          -- FishingConfig.SpotRange 18
    COOLDOWN = 8,        -- FishingConfig.CooldownSeconds, counted from the start of the cast
    MAX_REFUSED = 8,
    CYCLE = 135,         -- FishingConfig.SpotCycleSeconds: one turn at the water per resource cycle
    readyAt = 0, casts = 0,
}

function autopilot.onFishing(a)
    local f, now = autopilot.fish, workspace:GetServerTimeNow()
    f.phase, f.code = a.Phase, a.Code
    if a.Phase == "Casting" then
        f.readyAt = (tonumber(a.StartedAt) or now) + f.COOLDOWN
        f.casts += 1
    elseif a.Phase == "Result" then
        f.caught = type(a.Result) == "table" and (a.Result.Id or a.Result.Kind) or nil
    elseif a.Phase == "Denied" then
        -- A spot that just went quiet: on to the next one
        f.readyAt = tonumber(a.ReadyAt) and a.ReadyAt + 0.2 or now + (a.Code == "SpotInactive" and 0.2 or 1)
    end
end

-- The server ignores a cast without an answer until the catch has been shown, 8.9 s after the last one started
function autopilot.fishReady()
    return plr:GetAttribute("CowFishingActive") ~= true and workspace:GetServerTimeNow() >= autopilot.fish.readyAt
end
-- FISHING END

do
    local clientEvent = cowRemotes:FindFirstChild("ClientEvent")
    if clientEvent and clientEvent:IsA("RemoteEvent") then
        table.insert(scriptConnections, clientEvent.OnClientEvent:Connect(function(name, a)
            if name == "FishingEvent" and type(a) == "table" then autopilot.onFishing(a) end
        end))
    end
end

-- Nearest spot with fish in it, its position, its distance; and how many spots are loaded
function autopilot.fishingSpot()
    local at = getRootPos(root) or Vector3.zero
    local best, bestPos, bestD, loaded = nil, nil, math.huge, 0
    for _, spot in ipairs(game:GetService("CollectionService"):GetTagged("CowFishingSpot")) do
        if spot:IsDescendantOf(workspace) then
            loaded += 1
            local pos = spot:IsA("BasePart") and spot.Position or spot:GetPivot().Position
            local d = (pos - at).Magnitude
            if d < bestD and spot:GetAttribute("CowFishingSpotActive") == true then best, bestPos, bestD = spot, pos, d end
        end
    end
    return best, bestPos, bestD, loaded
end

-- FISHING TURN BEGIN (scripts/test_autopilot.py runs this block with stubs)
-- Fishes until no fishing goal is left. Returns false when the whole pass has to end.
function autopilot.fishSession(go)
    local m, f = autopilot.mine, autopilot.fish
    local function wanted()
        local mats, list = (cosmetics.getProfile() or {}).Materials or {}, {}
        for _, r in ipairs(m.RESOURCES) do
            if r.kind == "fish" and autopilot.mineNeeds(r.id, mats) then table.insert(list, r.label) end
        end
        return #list > 0 and table.concat(list, ", ") or nil
    end
    if not wanted() then return true end
    if (cosmetics.getProfile() or {}).FishermanQuestCompleted ~= true then
        m.note = "Fishing needs the Fisherman's Quest finished first"
        return true
    end
    m.status = "going fishing"
    if select(4, autopilot.fishingSpot()) == 0 then
        if not caravan.land(CFrame.new(f.DOCK + Vector3.new(0, 3.5, 0))) then
            m.note = "The dock didn't load"
            return not caravan.blocked()
        end
        local t0 = os.clock()
        while select(4, autopilot.fishingSpot()) == 0 do
            if not go() then return false end
            if os.clock() - t0 > 20 then
                m.note = "No fishing spots loaded at the dock"
                return true
            end
            task.wait(0.2)
        end
    end
    local refused, since = 0, os.clock()
    while true do
        local goals = wanted()
        if not goals then return true end
        if os.clock() - since > f.CYCLE then
            m.tally.more = 1
            return true
        end
        if not go() then return false end
        local spot, pos, d = autopilot.fishingSpot()
        m.status = (spot and "fishing for " or "waiting for fish: ") .. goals .. (f.caught and (" · last catch " .. f.caught) or "")
        if spot and d > f.RANGE then
            caravan.teleport(CFrame.lookAt(pos + Vector3.new(0, 4, 8), pos + Vector3.new(0, 4, 0)))
            task.wait(0.5) -- the server has to see the cow at the spot first
        elseif spot and autopilot.fishReady() then
            f.phase, f.code = nil, nil
            dailies.fire("FishingRequest", "Cast", spot)
            autopilot.waitFor(3, function() return f.phase ~= nil end)
            if f.phase == "Casting" then
                -- The cow stays until the catch is in, whatever else is waiting
                autopilot.waitFor(10, function() return f.phase ~= "Casting" end)
            end
            m.last = "cast " .. tostring(f.phase) .. " " .. tostring(f.phase == "Result" and f.caught or f.code)
            if f.code == "QuestLocked" or f.code == "InventoryFull" then
                m.note = f.code == "InventoryFull" and "Inventory is full: fishing stopped" or "Fishing needs the Fisherman's Quest finished first"
                return true
            end
            refused = f.phase == "Result" and 0 or refused + 1
            if refused >= f.MAX_REFUSED then
                m.note = "Fishing stopped: " .. refused .. " casts refused (" .. tostring(f.code or "no answer") .. ")"
                return true
            end
            if f.phase == nil then f.readyAt = workspace:GetServerTimeNow() + 2 end
        end
        task.wait(0.1)
    end
end

-- FISHING TURN END

-- One pass over every resource below its goal, then the cow goes back where it was
function autopilot.minePass(token)
    local m = autopilot.mine
    local started, interrupted = os.clock(), false
    local savedCF, cow = getRootCFrame(root), resolveCharacter()
    -- Loaded in the middle of a mining trip: the cave is no place to come back to
    if (savedCF.Position - fieldraid.CAMP_POS).Magnitude > 2500 then savedCF = CFrame.new(fieldraid.CAMP_POS + Vector3.new(0, 4, 0)) end
    m.home = savedCF
    if chomp.mode == "Natural" then chomp.stopNatural() end
    fieldraid.stopWalk()
    local function stop(why)
        m.why = why
        return false
    end
    local function go()
        if not autopilot.alive(token) then return stop("Autopilot off") end
        if m.spent + os.clock() - started > m.LIMIT then return stop("time limit") end
        local blocked = caravan.blocked()
        if blocked and blocked ~= "bot check" and blocked ~= "dead" then -- a stun passes
            autopilot.waitFor(10, function() return not caravan.blocked() end)
            blocked = caravan.blocked()
        end
        if blocked then return stop(blocked) end
        local hearts = dodge.getLocalPlayerHearts()
        if hearts and dodge.normalPlayerHearts > 0 and hearts <= dodge.normalPlayerHearts * 0.34 then return stop("low hearts") end
        local first = autopilot.nextUp()
        if first then interrupted = true return stop(first) end
        local now = os.clock()
        if now - cache.lastBackgroundTime > 1.5 then -- the main loop is paused: keep the mob list fresh
            cache.lastBackgroundTime = now
            task.spawn(cache.cacheBackgroundElements)
        end
        return true
    end
    m.note, m.why, m.tally = nil, "cycle done", {}
    if not m.cut then m.spent = 0 end
    local WOOD, FISH = #m.RESOURCES + 1, #m.RESOURCES + 2
    local stage = m.cut or 1
    local ok, err = pcall(function()
        for i, r in ipairs(m.RESOURCES) do
            if i < stage then continue end
            m.anyUp = false
            if not r.kind then
                stage = i
                if not autopilot.mineResource(r, go) then return end
            end
            -- Somebody else mined it: back to raiding, the rest waits for Mithril too
            if r.id == "MithrilOre" and autopilot.mineNeeds(r.id, (cosmetics.getProfile() or {}).Materials or {}) and not m.anyUp
                and not autopilot.armorOres() and autopilot.fillerNow() ~= autopilot.FARMS then
                m.mithrilAt = os.clock() + m.RECHECK -- not a trip to the cave after every raid
                stop("Mithril not back yet")
                return
            end
        end
        if stage <= WOOD then
            stage = WOOD
            if not autopilot.woodSession(go) then return end
        end
        stage = FISH
        autopilot.fishSession(go)
    end)
    if not ok then m.note = "Resource farming error: " .. tostring(err) end
    -- Never move the cow out of a human check
    while farm.botCheckActive do task.wait(1) end
    pcall(function()
        -- A cow that died on the way is already back in town
        if resolveCharacter() == cow then caravan.land(savedCF) end
        farm.lastStuckCheckPos, farm.lastStuckCheckTime, farm.currentTargetNode = nil, 0, nil
    end)
    -- Mithril wasn't part of it (goal reached or not picked): its respawn time still sets the pace
    if not interrupted and not autopilot.mineNeeds("MithrilOre", (cosmetics.getProfile() or {}).Materials or {}) then
        m.mithrilAt = math.max(m.mithrilAt, os.clock() + m.RESPAWN)
    end
    -- Cut short: the same cycle carries on afterwards from where it was, still within its time limit
    if interrupted then
        m.cut, m.spent = stage, m.spent + os.clock() - started
    else
        m.cut, m.raided, m.restAt = nil, false, os.clock() + autopilot.mineRest(m.why, m.tally)
    end
    fieldraid.returnedAt = os.clock() -- gives the daily queue its turn before the next raid
    m.running = false
    autopilot.release("resources")
end

