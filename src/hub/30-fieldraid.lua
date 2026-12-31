-- ==========================
-- FIELD RAID ENGINE (North River raid: wheat, raid mobs, chests, bank & restart)
-- ==========================
function fieldraid.runId()
    return plr:GetAttribute("CowFieldRaidId")
end

function fieldraid.inRaid()
    return fieldraid.runId() ~= nil
end

function fieldraid.fire(...)
    local remote = fieldraid.request
    if not remote or not remote.Parent then
        remote = cowRemotes:FindFirstChild("FieldRaidRequest")
        fieldraid.request = remote
    end
    if not remote then return false end
    return (pcall(remote.FireServer, remote, ...))
end

function fieldraid.setStatus(text)
    if fieldraid.status == text then return end
    fieldraid.status = text
    if fieldraid.statusCard then
        pcall(function()
            if fieldraid.statusCard.SetTitle then fieldraid.statusCard:Set(text) else fieldraid.statusCard:Set({ Title = "Field Raid", Content = text }) end
        end)
    end
end

function fieldraid.isRaidMob(part)
    return typeof(part) == "Instance" and part:IsA("BasePart") and part:GetAttribute("CowBiteTargetKind") == "RaidMob"
end

function fieldraid.mobAlive(part)
    return part.Parent ~= nil and (tonumber(part:GetAttribute("Health")) or 0) > 0
end

-- One pass over NorthRiverRaidView (hundreds of wheat cells): live mobs + available food, at most every 0.25 s
function fieldraid.scan(now, force)
    if not force and now - fieldraid.lastScan < 0.25 then return end
    fieldraid.lastScan = now
    local mobs, wheat = fieldraid.mobs, fieldraid.wheat
    table.clear(mobs)
    table.clear(wheat)
    local view = workspace:FindFirstChild("NorthRiverRaidView")
    if not view then return end
    for _, model in ipairs(view:GetChildren()) do
        local part = model:IsA("Model") and model.PrimaryPart
        if part then
            local kind = part:GetAttribute("CowBiteTargetKind")
            if kind == "RaidMob" then
                if fieldraid.mobAlive(part) then
                    mobs[#mobs + 1] = part
                elseif model.Name == "FieldOgre" then
                    fieldraid.boss.hp = 0 -- dead Ogre still in view
                end
            elseif kind == "RaidFood" and part:GetAttribute("Available") == true then
                wheat[#wheat + 1] = part
            end
        end
    end
end

-- Closest point of a wheat cell to pos (the game bites the nearest edge: FieldRaidLayout.MouthfulPoint)
function fieldraid.cellPoint(part, pos)
    local cf, half = part.CFrame, part.Size * 0.5
    local lp = cf:PointToObjectSpace(pos)
    return cf:PointToWorldSpace(Vector3.new(
        math.clamp(lp.X, -half.X, half.X), math.clamp(lp.Y, -half.Y, half.Y), math.clamp(lp.Z, -half.Z, half.Z)))
end

-- Best edible food: in reach, ripe first (like InputController), then richest (BaseCalories), then nearest;
-- otherwise the nearest. Skips cells we just bit.
function fieldraid.findWheat(rootPos, now)
    local best, bestDist, bestRipe, bestValue = nil, math.huge, false, 0
    local backLimit = fieldraid.backLimit(rootPos)
    for _, part in ipairs(fieldraid.wheat) do
        if part.Parent and part:GetAttribute("Available") == true then
            local id = part:GetAttribute("NodeId")
            local skipUntil = id and chomp.skip[id]
            local d = (id and not (skipUntil and now < skipUntil)) and (fieldraid.cellPoint(part, rootPos) - rootPos).Magnitude
            if d and (d <= chomp.REACH or part.Position.Z <= backLimit) then
                local inReach = d <= chomp.REACH
                local ripe = inReach and part:GetAttribute("RaidRipe") == true
                local value = inReach and (tonumber(part:GetAttribute("BaseCalories")) or 0) or 0
                local better
                if ripe ~= bestRipe then
                    better = ripe
                elseif value ~= bestValue then
                    better = value > bestValue
                else
                    better = d < bestDist
                end
                if better then
                    best, bestDist, bestRipe, bestValue = part, d, ripe, value
                end
            end
        end
    end
    return best, bestDist
end

function fieldraid.nearestMob(rootPos)
    local best, bestDist = nil, math.huge
    for _, part in ipairs(fieldraid.mobs) do
        if fieldraid.mobAlive(part) then
            local d = (part.Position - rootPos).Magnitude
            if d < bestDist then best, bestDist = part, d end
        end
    end
    return best, bestDist
end

-- ---------- Telegraph dodge: the game's own hit test (FieldRaidCombat.Contains) on server windups ----------
function fieldraid.combatMods()
    if fieldraid.combat and fieldraid.enemies then return fieldraid.combat, fieldraid.enemies end
    local shared = cowGame:FindFirstChild("Shared")
    local okC, combat = pcall(function() return require(shared.FieldRaidCombat) end)
    local okE, enemies = pcall(function() return require(shared.FieldRaidEnemies) end)
    if okC and okE then fieldraid.combat, fieldraid.enemies = combat, enemies end
    return fieldraid.combat, fieldraid.enemies
end

-- Windup / ProjectileAim / BarrageMark: Attack = { Move, Origin, Point, Forward, At, StrikeAt, EndsAt, WebStart, WebEnd, ... }
function fieldraid.addHazard(msg)
    local attack = msg.Attack
    if type(attack) ~= "table" or type(attack.StrikeAt) ~= "number" then return end
    local _, enemies = fieldraid.combatMods()
    if not enemies then return end
    local ok, def = pcall(enemies.Move, msg.Species, attack.Move)
    if not ok or type(def) ~= "table" or not def.Shape then return end
    -- Projectile windup (StrikeAt = release): sidestep just before the shot locks onto the cow
    if def.Projectile and msg.Kind == "Windup" and typeof(msg.Frame) == "CFrame" and root then
        local shooter = msg.Frame.Position
        if (root.Position - shooter).Magnitude <= (def.Range or 60) + 10 then
            local lead = attack.StrikeAt - workspace:GetServerTimeNow()
            task.delay(math.max(0, lead - 0.12), function() fieldraid.jink(shooter) end)
        end
    end
    local ends = tonumber(attack.EndsAt) or (attack.StrikeAt + 0.35)
    if def.Shape == "Tripline" then ends = math.max(ends, attack.StrikeAt + (def.ActiveSeconds or 1.6)) end
    local list = fieldraid.hazards
    -- Barrage marks add circles; other casts replace the actor's previous telegraph
    if msg.Kind ~= "BarrageMark" then
        for i = #list, 1, -1 do
            if list[i].id == msg.Id and not list[i].mark then table.remove(list, i) end
        end
    end
    if type(attack.Points) == "table" and not attack.Point then
        -- IceBarrage windup: one circle per pulse point
        local pulses = type(attack.PulseTimes) == "table" and attack.PulseTimes or {}
        for i, point in ipairs(attack.Points) do
            local strike = tonumber(pulses[i]) or attack.StrikeAt
            local one = table.clone(attack)
            one.Point, one.StrikeAt = point, strike
            list[#list + 1] = { id = msg.Id, def = def, attack = one, strike = strike, ends = strike + 0.35, mark = true }
        end
    else
        list[#list + 1] = { id = msg.Id, def = def, attack = attack, strike = attack.StrikeAt, ends = ends, mark = msg.Kind == "BarrageMark" }
    end
    -- React now (the warning arrives ~0.4 s before the hit) and once more just before it resolves
    task.defer(fieldraid.blinkDodge)
    local lead = attack.StrikeAt - workspace:GetServerTimeNow()
    if lead > 0.2 then task.delay(lead - 0.15, fieldraid.blinkDodge) end
end

-- Open, forward-only spot: ground under it and no wall/fence between the cow and it
function fieldraid.spotClear(from, spot)
    local up = Vector3.new(0, 2, 0)
    local dir = spot - from
    if workspace:Raycast(from + up, Vector3.new(dir.X, 0, dir.Z), raycastParams) then return false end
    local ground = workspace:Raycast(spot + Vector3.new(0, 6, 0), Vector3.new(0, -14, 0), raycastParams)
    return ground ~= nil and math.abs(ground.Position.Y - (from.Y - 3)) < 6
end

-- Arrows, stones and boulders aim at the cow's forecast when released and then fly too fast to react to:
-- blink 5-10 studs perpendicular to the shooter right before release, alternating sides
function fieldraid.jink(shooterPos)
    if not (fieldraid.auto or fieldraid.dodgeAssist) then return end
    if not root or not root.Parent or root.Anchored or not fieldraid.inRaid() then return end
    local pos = root.Position
    local toCow = Vector3.new(pos.X - shooterPos.X, 0, pos.Z - shooterPos.Z)
    if toCow.Magnitude < 0.5 then return end
    local side = Vector3.new(-toCow.Z, 0, toCow.X).Unit
    local serverNow = workspace:GetServerTimeNow()
    local first = fieldraid.jinkSide or 1
    for _, dist in ipairs({ 7, 10, 5 }) do
        for _, sgn in ipairs({ first, -first }) do
            local spot = pos + side * (dist * sgn)
            if spot.Z <= fieldraid.backLimit(pos) and not fieldraid.danger(spot, serverNow, 2.5) and fieldraid.spotClear(pos, spot) then
                fieldraid.jinkSide = -sgn
                fieldraid.lastBlink = os.clock()
                local look = root.CFrame.LookVector
                setRootCFrame(CFrame.lookAt(spot, spot + Vector3.new(look.X, 0, look.Z)))
                root.AssemblyLinearVelocity = Vector3.zero
                fieldraid.path, fieldraid.pathTarget = nil, nil
                fieldraid.jinks = (fieldraid.jinks or 0) + 1
                return true
            end
        end
    end
    return false
end

-- Instant step out of a telegraph that would land on the cow within ~1.2 s (walking is too slow)
function fieldraid.blinkDodge()
    if not (fieldraid.auto or fieldraid.dodgeAssist) then return end
    if not root or not root.Parent or root.Anchored or not fieldraid.inRaid() then return end
    local now = os.clock()
    if now - fieldraid.lastBlink < 0.18 then return end
    local serverNow = workspace:GetServerTimeNow()
    local pos = root.Position
    if not fieldraid.danger(pos, serverNow, 1.2) then return end
    local best, bestScore = nil, math.huge
    for _, r in ipairs({ 4, 7, 10, 14, 19, 25 }) do
        for k = 0, 15 do
            local a = k * math.pi / 8
            local spot = pos + Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
            if spot.Z <= fieldraid.backLimit(pos) and not fieldraid.danger(spot, serverNow, 2.5) then
                local score = r + (spot.Z - pos.Z) * 0.08
                if score < bestScore and fieldraid.spotClear(pos, spot) then best, bestScore = spot, score end
            end
        end
        if best then break end
    end
    if not best then return end
    fieldraid.lastBlink = now
    local look = root.CFrame.LookVector
    setRootCFrame(CFrame.lookAt(best, best + Vector3.new(look.X, 0, look.Z)))
    root.AssemblyLinearVelocity = Vector3.zero
    fieldraid.path, fieldraid.pathTarget = nil, nil
    fieldraid.blinks = (fieldraid.blinks or 0) + 1
end

function fieldraid.dropHazards(id)
    local list = fieldraid.hazards
    for i = #list, 1, -1 do
        if list[i].id == id then table.remove(list, i) end
    end
end

-- Would standing at pos be hit by a telegraph resolving within `horizon` s? (webs: while active)
-- Safety margin around the cow: latency and the game's forecast aim land hits 1-2 studs outside the
-- exact shape (hit log: GuardArrow hits at 2.6-2.8 studs from a 2.7-stud circle)
local DANGER_MARGIN = 1.6
local MARGIN_OFFSETS = {
    Vector3.zero, Vector3.new(DANGER_MARGIN, 0, 0), Vector3.new(-DANGER_MARGIN, 0, 0),
    Vector3.new(0, 0, DANGER_MARGIN), Vector3.new(0, 0, -DANGER_MARGIN),
}

-- Flat distance from p to segment a-b
local function segDist(p, a, b)
    local ab = Vector3.new(b.X - a.X, 0, b.Z - a.Z)
    local ap = Vector3.new(p.X - a.X, 0, p.Z - a.Z)
    local len2 = ab:Dot(ab)
    if len2 < 1e-4 then return ap.Magnitude end
    local s = math.clamp(ap:Dot(ab) / len2, 0, 1)
    return (ap - ab * s).Magnitude
end

function fieldraid.danger(pos, serverNow, horizon)
    local combat = fieldraid.combat
    if not combat then return false end
    for _, h in ipairs(fieldraid.hazards) do
        if serverNow <= h.ends and h.strike - serverNow <= horizon then
            local a = h.attack
            if typeof(a.Launch) == "Vector3" and typeof(a.FlightEnd) == "Vector3" then
                -- Aimed projectile: it hits anything along its flight (FieldRaidCombat.ArrowContact)
                if segDist(pos, a.Launch, a.FlightEnd) <= (h.def.Radius or 3) + DANGER_MARGIN then return true end
            elseif h.def.Shape == "Tripline" then
                local ok, hit = pcall(combat.Contains, h.def, a, pos, 4)
                if ok and hit then return true end
            else
                for _, off in ipairs(MARGIN_OFFSETS) do
                    local ok, hit = pcall(combat.Contains, h.def, a, pos + off, 5)
                    if ok and hit then return true end
                end
            end
        end
    end
    return false
end


-- Nearest safe spot on rings around the cow; prefers spots away from the casters. Returns nil if none needed.
function fieldraid.dodgeStep(now, rootPos)
    local list = fieldraid.hazards
    if #list == 0 then return false end
    fieldraid.blinkDodge()
    local serverNow = workspace:GetServerTimeNow()
    for i = #list, 1, -1 do
        if serverNow > list[i].ends then table.remove(list, i) end
    end
    local vel = root and root.AssemblyLinearVelocity or Vector3.zero
    -- Also look where the cow will be: barrage marks and webs are aimed ahead of a moving cow
    local flatVel = Vector3.new(vel.X, 0, vel.Z)
    local ahead = rootPos + flatVel * 0.35
    local farAhead = rootPos + flatVel * 0.8
    if not fieldraid.danger(rootPos, serverNow, 1.6) and not fieldraid.danger(ahead, serverNow, 1.6)
        and not fieldraid.danger(farAhead, serverNow, 1.6) then
        if fieldraid.dodgeTarget and now < fieldraid.dodgeUntil then
            humanoid:MoveTo(fieldraid.dodgeTarget)
            return true
        end
        fieldraid.dodgeTarget = nil
        return false
    end
    local best, bestScore = nil, math.huge
    for _, r in ipairs({ 6, 10, 15, 21 }) do
        for k = 0, 15 do
            local a = k * math.pi / 8
            local spot = rootPos + Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
            if spot.Z <= fieldraid.backLimit(rootPos) and not fieldraid.danger(spot, serverNow, 2.5) then
                -- prefer short moves that keep heading deeper (-Z)
                local score = r + (spot.Z - rootPos.Z) * 0.08
                if score < bestScore then best, bestScore = spot, score end
            end
        end
        if best then break end
    end
    if best then
        fieldraid.dodgeTarget, fieldraid.dodgeUntil = best, now + 0.6
        fieldraid.path, fieldraid.pathTarget = nil, nil
        humanoid:MoveTo(best)
        fieldraid.lastMove = now
        fieldraid.setStatus("Dodging telegraph")
    end
    return true
end

function fieldraid.face(pos)
    if not root then return end
    local rp = root.Position
    local dx, dz = pos.X - rp.X, pos.Z - rp.Z
    local len = math.sqrt(dx * dx + dz * dz)
    if len <= 0.1 then return end
    -- Already inside the bite cone (dot >= 0.9): don't snap the root, it stutters the walk
    local look = root.CFrame.LookVector
    if (look.X * dx + look.Z * dz) / len >= 0.95 then return end
    root.CFrame = CFrame.lookAt(rp, Vector3.new(pos.X, rp.Y, pos.Z))
end

-- The server pairs raid bites with an active raid graze (FieldRaidGraze.Hold sends GrazeStart once per run)
function fieldraid.ensureGraze()
    local run = fieldraid.runId()
    if run and fieldraid.grazeRun ~= run then
        fieldraid.grazeRun = run
        fieldraid.fire("GrazeStart", run)
    end
end

-- The one packed supply (FieldRaidLoadout.PackedSupplies holds one): id, unused?. nil until State.Loadout arrives.
function fieldraid.packedSupply()
    local charges = fieldraid.charges
    if type(charges) ~= "table" then return nil, nil end
    for _, id in ipairs(fieldraid.SUPPLY_ORDER) do
        if charges[id] ~= nil then return id, charges[id] == 1 end
    end
    return nil, nil
end

-- Fire the packed supply at its moment: luck pot on reaching LUCK_LEVEL, Wind Charge at once, heal/armor
-- supplies at <= 40% hearts. Resent every 3 s until State reports the charge spent (max 5 tries).
-- Without Loadout data both luck pots are tried once at LUCK_LEVEL (the server rejects the unpacked one).
function fieldraid.useSupplies(run, now)
    if not fieldraid.suppliesOn then return end
    if fieldraid.supplyRun ~= run then
        fieldraid.supplyRun, fieldraid.supplyTries, fieldraid.supplyAt, fieldraid.supplyDone = run, 0, 0, false
    end
    if fieldraid.supplyDone then return end
    local id, ready = fieldraid.packedSupply()
    if id and not ready then
        fieldraid.supplyDone = true
        return
    end
    if fieldraid.supplyTries >= 5 or now - fieldraid.supplyAt < 3 then return end
    local hearts = tonumber(plr:GetAttribute("Hearts")) or 0
    local maxHearts = tonumber(plr:GetAttribute("MaxHealth")) or 0
    local ids
    if not id then
        if fieldraid.level < fieldraid.LUCK_LEVEL then return end
        ids, fieldraid.supplyDone = { "PotOfGreed", "PotOfLuck" }, true
    elseif fieldraid.LUCK_SECONDS[id] then
        if fieldraid.level < fieldraid.LUCK_LEVEL then return end
        ids = { id }
    elseif id == "WindCharge" then
        ids = { id }
    else
        if maxHearts <= 0 or hearts / maxHearts > 0.4 then return end
        ids = { id }
    end
    fieldraid.supplyTries += 1
    fieldraid.supplyAt = now
    for _, sid in ipairs(ids) do
        fieldraid.fire("UseSupply", { Run = run, Id = sid })
        local secs = fieldraid.LUCK_SECONDS[sid]
        if secs and not fieldraid.luckUntil then fieldraid.luckUntil = now + secs end
    end
end

-- Leave from anywhere in the run (skips the ferry/gate exit bonuses)
function fieldraid.quickLeave()
    local run = fieldraid.runId()
    if run then fieldraid.fire("QuickLeave", run) end
end

function fieldraid.leaveNow()
    local now = os.clock()
    if now - (fieldraid.lastQuickLeave or 0) < 3 then return end
    fieldraid.lastQuickLeave = now
    fieldraid.quickLeave()
end

-- Opening a chest: bites (auto-chomp, mob aura, raid farm) would turn the cow off the prompt and keep it grazing
function fieldraid.chestNear(now)
    return now - (fieldraid.chestEngageAt or 0) < 0.5
end

function fieldraid.chompWheat(now, rootPos)
    if not fieldraid.inRaid() or fieldraid.chestBusy or fieldraid.chestNear(now) then return false end
    fieldraid.scan(now)
    local part, dist = fieldraid.findWheat(rootPos, now)
    if not part or dist > chomp.REACH then return false end
    fieldraid.ensureGraze()
    if now - chomp.lastFire < chomp.getInterval(part) then return true end
    fieldraid.face(part.Position)
    if chomp.send(part:GetAttribute("NodeId"), part, now) then fieldraid.xpSent(part) end
    return true
end

-- Mob bite: same wire; the client only targets a raid mob it faces (dot >= 0.9), so face it first
function fieldraid.biteMob(part, now)
    if fieldraid.chestBusy or fieldraid.chestNear(now) then return false end
    if farm.lastChompedMob == part and now - farm.mobChompCooldown <= farm.mobAuraDelay then return false end
    if not dodge.isUnderground and not dodge.isDodging then
        fieldraid.face(part.Position)
    end
    fieldraid.ensureGraze()
    if chomp.send(part:GetAttribute("NodeId"), part, now) then
        fieldraid.xpSent(part)
        farm.lastChompedMob = part
        farm.mobChompCooldown = now
        chomp.onMobAttack(now)
        return true
    end
    return false
end

-- Forward-only (fields deepen toward -Z): pull any goal behind the cow up to its own row.
-- Only a manual Bank & Leave may walk back.
function fieldraid.forward(target, rootPos)
    local limit = fieldraid.backLimit(rootPos)
    if target.Z <= limit then return target end
    return Vector3.new(target.X, target.Y, math.max(rootPos.Z, math.min(limit, target.Z)))
end

-- Deepest field to walk to: XP Focus always runs to field 10 (Ogre's Acre)
function fieldraid.maxField()
    return fieldraid.focus == "XP Focus" and 10 or fieldraid.maxLevel
end

-- Z span of a field level (FieldRaidLayout.Band): depth runs from the planting's +Z edge toward -Z.
-- Returns entryZ (near edge), farZ; nil until the run's Planting is known.
local FIELD_DEPTHS = { 0, 55, 115, 180, 250, 325, 405, 490, 585, 690, 810.42096 }
-- Private arena Planting seen on every run so far (Reset event); used until the live one arrives
local PLANTING_FALLBACK = { Frame = CFrame.new(54.6875, 701.7, 30476.408), Size = Vector3.new(1080.0925, 1, 4052.1047) }
function fieldraid.bandZ(level)
    local planting = fieldraid.planting or PLANTING_FALLBACK
    if type(planting) ~= "table" or typeof(planting.Frame) ~= "CFrame" or typeof(planting.Size) ~= "Vector3" then return nil end
    level = math.clamp(level, 1, 10)
    local k = planting.Size.Z / FIELD_DEPTHS[11]
    local front = planting.Frame.Position.Z + planting.Size.Z * 0.5
    return front - FIELD_DEPTHS[level] * k, front - FIELD_DEPTHS[level + 1] * k
end

-- Furthest +Z the cow may aim. In the max field it roams the whole field (back to its entry line),
-- elsewhere only a couple of studs behind itself: never back into an earlier field.
function fieldraid.backLimit(rootPos)
    if fieldraid.leaving and fieldraid.exitVia == "gate" then return math.huge end
    if fieldraid.leaving and fieldraid.exitVia == "ferry" then
        local _, fpos = fieldraid.exitSpot("ferry")
        return math.max(rootPos.Z + fieldraid.BACK_SLACK, fpos.Z + 12)
    end
    local entry = fieldraid.farmEntryZ
    if entry and fieldraid.level >= fieldraid.maxField() then
        return math.max(rootPos.Z + fieldraid.BACK_SLACK, entry - 8)
    end
    return rootPos.Z + fieldraid.BACK_SLACK
end

-- Open field: direct MoveTo (smooth). After a snag (fence, rail, cart) jump + sidestep, then follow a
-- PathfindingService path for PATH_SECONDS. `free` skips the forward-only clamp (chests, the Ogre).
local PATH_SECONDS = 6
function fieldraid.walkTo(target, now, free)
    if not humanoid or not root then return end
    local here = root.Position
    if not free then target = fieldraid.forward(target, here) end
    if not fieldraid.stuckPos or (here - fieldraid.stuckPos).Magnitude > 2 then
        fieldraid.stuckPos, fieldraid.stuckAt = here, now
    elseif now - fieldraid.stuckAt > 2.5 then
        fieldraid.stuckPos, fieldraid.stuckAt = here, now
        fieldraid.path, fieldraid.pathTarget, fieldraid.pathAt = nil, nil, 0
        fieldraid.pathUntil = now + 1.2 + PATH_SECONDS
        fieldraid.nudgeDir = -fieldraid.nudgeDir
        fieldraid.nudgeUntil = now + 1.2
        humanoid.Jump = true
    end
    if now < fieldraid.nudgeUntil then
        local dir = Vector3.new(target.X - here.X, 0, target.Z - here.Z)
        local side = dir.Magnitude > 0.1 and Vector3.new(-dir.Z, 0, dir.X).Unit or Vector3.new(1, 0, 0)
        fieldraid.moveGoal(here + side * (12 * fieldraid.nudgeDir), now)
        return
    end
    local usePath = now < (fieldraid.pathUntil or 0) or (fieldraid.leaving and fieldraid.exitVia == "gate")
    if not usePath or (target - here).Magnitude < 30 then
        fieldraid.path, fieldraid.pathTarget = nil, nil
        fieldraid.moveGoal(target, now)
        return
    end
    if fieldraid.pathTarget and ((fieldraid.pathTarget - target).Magnitude > 40 or now - fieldraid.pathAt > PATH_SECONDS) then
        fieldraid.path, fieldraid.pathTarget = nil, nil
    end
    if not fieldraid.path and not fieldraid.pathBusy and now - fieldraid.pathAt > 2 then
        fieldraid.pathBusy, fieldraid.pathAt = true, now
        local from = here
        task.spawn(function()
            local ok, waypoints = pcall(function()
                local path = PathfindingService:CreatePath({ AgentRadius = 2.5, AgentHeight = 5, AgentCanJump = true })
                path:ComputeAsync(from, target)
                if path.Status ~= Enum.PathStatus.Success then return nil end
                return path:GetWaypoints()
            end)
            fieldraid.pathBusy = false
            if ok and waypoints and #waypoints > 1 then
                fieldraid.path, fieldraid.pathTarget, fieldraid.pathIndex = waypoints, target, 2
            end
        end)
    end
    local goal = target
    local path = fieldraid.path
    if path then
        local wp = path[fieldraid.pathIndex]
        while wp and (Vector3.new(wp.Position.X, 0, wp.Position.Z) - Vector3.new(here.X, 0, here.Z)).Magnitude < 3 do
            fieldraid.pathIndex += 1
            wp = path[fieldraid.pathIndex]
        end
        if wp then
            goal = free and wp.Position or fieldraid.forward(wp.Position, here)
            if wp.Action == Enum.PathWaypointAction.Jump then humanoid.Jump = true end
        else
            fieldraid.path, fieldraid.pathTarget = nil, nil
        end
    end
    fieldraid.moveGoal(goal, now)
end

-- RAID WALK BEGIN (scripts/test_autopilot.py runs this block with stubs)
-- MoveTo only when the goal really moved (or every second, MoveTo times out at 8 s): steady heading.
-- A cow that stands (a dodge hop ends its walk) is sent on at once
function fieldraid.moveGoal(goal, now)
    local last, v = fieldraid.lastGoal, root.AssemblyLinearVelocity
    -- lastMove == goalAt: no other MoveTo (dodge, meadow, start) redirected the cow since
    if last and v.X * v.X + v.Z * v.Z > 4 and fieldraid.lastMove == fieldraid.goalAt and now - fieldraid.goalAt < 1 then
        local moved = (last - goal).Magnitude
        if moved < 1.5 or (now - fieldraid.goalAt < 0.15 and moved < 8) then return end
    end
    fieldraid.lastGoal, fieldraid.lastMove, fieldraid.goalAt = goal, now, now
    humanoid:MoveTo(goal)
end
-- RAID WALK END

function fieldraid.stopWalk()
    fieldraid.path, fieldraid.pathTarget, fieldraid.lastGoal = nil, nil, nil
    if humanoid and root and fieldraid.lastMove > 0 then
        fieldraid.lastMove = 0
        humanoid:MoveTo(root.Position)
    end
end

