-- ==========================
-- XP FOCUS (port of field_raid_xp.lua Rush & Reset: blitz to F10, best XP/s target, marginal exit)
-- ==========================
fieldraid.xp = {
    est = 0, clock = 0, lastTick = 0, log = {}, hits = {}, sent = {}, runStartAt = nil, visitedMid = false, sweepDir = 1,
    -- FieldRaidPowerups kill XP; F10 food: wheat 1+3L, secondary 20+10L (GoldenApple 120)
    KILL_XP = { Spider = 20, Farmer = 40, VillageGuard = 70, VillageArcher = 75, CityGuard = 100, Warlock = 150, FieldOgre = 500 },
    SECONDARY = { GoldenApple = true, GoldMushroom = true, Mushroom = true, Clover = true, WildBarley = true },
    HIGH_PACK = { FieldOgre = true, Warlock = true, VillageArcher = true },
    EXIT_BONUS = 1500, EXIT_OVERHEAD = 8, RATE_WINDOW = 10, RUN_SPEED = 32,
}

function fieldraid.xpReset(now)
    local x = fieldraid.xp
    x.est, x.clock, x.lastTick, x.runStartAt, x.visitedMid = 0, 0, 0, now, false
    table.clear(x.log)
    table.clear(x.hits)
    table.clear(x.sent)
end

function fieldraid.xpSent(part)
    if fieldraid.focus ~= "XP Focus" then return end
    local id = part:GetAttribute("NodeId")
    if id then fieldraid.xp.sent[id] = part end
end

function fieldraid.xpSpecies(part)
    local model = part and part.Parent
    return model and model.Name or ""
end

function fieldraid.xpSecondary(part)
    local x = fieldraid.xp
    if x.SECONDARY[fieldraid.xpSpecies(part)] then return true end
    local fk = part:GetAttribute("FoodKind")
    return fk ~= nil and fk ~= "Wheat" and x.SECONDARY[tostring(fk)] == true
end

function fieldraid.xpGain(amt)
    local x = fieldraid.xp
    x.est += amt
    x.log[#x.log + 1] = { c = x.clock, amt = amt }
end

-- GrazeResult for one of our raid bites: food XP lands now, mob XP on EnemyDefeated
function fieldraid.xpResult(nodeId, accepted)
    local x = fieldraid.xp
    local part = x.sent[nodeId]
    if not part then return end
    x.sent[nodeId] = nil
    if not accepted then return end
    if part:GetAttribute("CowBiteTargetKind") == "RaidMob" then
        x.hits[nodeId] = fieldraid.xpSpecies(part)
    else
        local lv = math.clamp(tonumber(string.match(tostring(nodeId), "_F(%d+)_")) or fieldraid.level, 1, 10)
        fieldraid.xpGain(fieldraid.xpSecondary(part) and (20 + 10 * lv) or (1 + 3 * lv))
    end
end

-- XP/s over the last RATE_WINDOW seconds of F10 farming (drops older log entries)
function fieldraid.xpRate()
    local x = fieldraid.xp
    local log, cutoff, sum, keep = x.log, x.clock - x.RATE_WINDOW, 0, 0
    for i = 1, #log do
        local e = log[i]
        if e.c >= cutoff then
            keep += 1
            log[keep] = e
            sum += e.amt
        end
    end
    for i = #log, keep + 1, -1 do log[i] = nil end
    return sum / x.RATE_WINDOW
end

-- Leave when recent F10 XP/s drops below the whole run's XP/s (incl. exit bonus + time to the ferry)
function fieldraid.xpMarginalExit(now, rootPos)
    local x = fieldraid.xp
    if not x.runStartAt or x.clock < x.RATE_WINDOW or x.est < 300 then return false end
    local _, ferry = fieldraid.exitSpot("ferry")
    local exitSecs = (ferry - rootPos).Magnitude / x.RUN_SPEED + x.EXIT_OVERHEAD
    return fieldraid.xpRate() < (x.est + x.EXIT_BONUS) / math.max(1, now - x.runStartAt + exitSecs)
end

-- Best XP/s target inside field 10: part, pos, kind ("Secondary"|"Wheat"|"Mob"|"OgreFar"), label, high pack seen
function fieldraid.xpPick(rootPos, now, nearZ, farZ, allowFarmers)
    local x = fieldraid.xp
    local bestPart, bestPos, bestKind, bestLabel, bestScore = nil, nil, nil, nil, -1
    local highPack, ogreSeen = false, false
    for _, part in ipairs(fieldraid.wheat) do
        local pz = part.Position.Z
        local id = part:GetAttribute("NodeId")
        local skipUntil = id and chomp.skip[id]
        if part.Parent and id and pz <= nearZ + 12 and pz >= farZ - 12 and not (skipUntil and now < skipUntil) then
            local pt = fieldraid.cellPoint(part, rootPos)
            local d = (pt - rootPos).Magnitude
            local score, kind, label
            if fieldraid.xpSecondary(part) then
                score, kind, label = 120 / (0.6 + d / 32), "Secondary", fieldraid.xpSpecies(part)
            elseif d <= 45 then
                score, kind, label = 31 / (0.5 + d / 32), "Wheat", "F10 Wheat"
            end
            if score and score > bestScore then
                bestPart, bestPos, bestKind, bestLabel, bestScore = part, pt, kind, label, score
            end
        end
    end
    for _, part in ipairs(fieldraid.mobs) do
        local pz = part.Position.Z
        if fieldraid.mobAlive(part) and pz <= nearZ + 15 and pz >= farZ - 15 then
            local sp = fieldraid.xpSpecies(part)
            if x.HIGH_PACK[sp] then highPack = true end
            if sp == "FieldOgre" then ogreSeen = true end
            local d = (part.Position - rootPos).Magnitude
            if sp ~= "Farmer" or allowFarmers or d <= 28 then
                local hp = math.max(1, tonumber(part:GetAttribute("Health")) or 20)
                local score = ((x.KILL_XP[sp] or 40) * (x.HIGH_PACK[sp] and 1.35 or 1)) / math.max(0.5, hp / 22 + d / 32)
                if score > bestScore then
                    bestPart, bestPos, bestKind, bestLabel, bestScore = part, part.Position, "Mob", sp, score
                end
            end
        end
    end
    -- Ogre not streamed into NorthRiverRaidView yet: head for the server-reported boss position
    local b = fieldraid.boss
    if not ogreSeen and b.hp > 0 and typeof(b.pos) == "Vector3" and b.pos.Z <= nearZ + 15 and b.pos.Z >= farZ - 15 then
        local score = x.KILL_XP.FieldOgre / math.max(0.5, b.hp / 22 + (b.pos - rootPos).Magnitude / 32)
        if score > bestScore then
            bestPart, bestPos, bestKind, bestLabel = nil, b.pos, "OgreFar", "FieldOgre (far)"
        end
    end
    return bestPart, bestPos, bestKind, bestLabel, highPack
end

function fieldraid.biteFood(part, now)
    if fieldraid.chestBusy or fieldraid.chestNear(now) or now - chomp.lastFire < chomp.getInterval(part) then return end
    fieldraid.ensureGraze()
    fieldraid.face(part.Position)
    if chomp.send(part:GetAttribute("NodeId"), part, now) then fieldraid.xpSent(part) end
end

-- Autopilot raids for Calories: field 10 pays far more of them than the way down, so no exit for XP or for a luckier chest
function fieldraid.forCalories()
    return autopilot.running and autopilot.filler == "Field Raid"
end

function fieldraid.xpTick(now, rootPos)
    local x = fieldraid.xp
    if fieldraid.level < 10 then
        -- Blitz: snatch golden foods within 35 studs ahead in F8/F9, else run on (along the chest lane)
        if fieldraid.level >= 8 then
            for _, part in ipairs(fieldraid.wheat) do
                if part.Parent and fieldraid.xpSecondary(part) then
                    local pt = fieldraid.cellPoint(part, rootPos)
                    local d = (pt - rootPos).Magnitude
                    if d <= 35 and pt.Z <= rootPos.Z + 8 then
                        if d <= chomp.REACH then fieldraid.biteFood(part, now) else fieldraid.travel(pt, now, true) end
                        fieldraid.setStatus(string.format("XP: F%d detour %s", fieldraid.level, fieldraid.xpSpecies(part)))
                        return
                    end
                end
            end
        end
        fieldraid.travel(Vector3.new(fieldraid.chestLaneX() or rootPos.X, rootPos.Y, rootPos.Z - 40), now)
        fieldraid.setStatus(string.format("XP: blitzing field %d -> 10 | ~%d XP", fieldraid.level, math.floor(x.est)))
        return
    end
    local nearZ, farZ = fieldraid.bandZ(10)
    if not nearZ then
        fieldraid.travel(rootPos + Vector3.new(0, 0, -40), now)
        return
    end
    local minX, maxX = fieldraid.sweepBounds()
    minX, maxX = minX or (rootPos.X - 180), maxX or (rootPos.X + 180)
    x.clock += x.lastTick > 0 and math.min(1, now - x.lastTick) or 0.1
    x.lastTick = now
    local midZ = (nearZ + farZ) * 0.5
    if rootPos.Z <= midZ + 15 then x.visitedMid = true end
    local part, pos, kind, label, highPack = fieldraid.xpPick(rootPos, now, nearZ, farZ, x.est < 550)
    local _, _, ogreAlive = fieldraid.ogreState(now)
    local ogreDead = fieldraid.boss.max > 0 and fieldraid.boss.hp <= 0
    local cleared = (x.visitedMid or ogreDead) and not highPack and not ogreAlive and kind ~= "Secondary"
    if cleared and not fieldraid.forCalories() and fieldraid.xpMarginalExit(now, rootPos) then
        fieldraid.leaving, fieldraid.exitVia = "xp rate dropped", "ferry"
        fieldraid.path, fieldraid.pathTarget = nil, nil
        return
    end
    local tag = string.format(" (~%d XP)", math.floor(x.est))
    if pos then
        local d = (pos - rootPos).Magnitude
        if kind == "OgreFar" and now - (fieldraid.lastStream or 0) > 5 then
            fieldraid.lastStream = now
            task.spawn(function() pcall(function() plr:RequestStreamAroundAsync(pos, 5) end) end)
        end
        if part and kind == "Mob" then
            -- Big mobs (Ogre Scale 2.2): measure to the hitbox surface, keep closing in while chewing
            if (fieldraid.cellPoint(part, rootPos) - rootPos).Magnitude <= fieldraid.MOB_RANGE then
                fieldraid.biteMob(part, now)
                if d > 4 then fieldraid.travel(pos, now, true) end
                fieldraid.setStatus("XP F10: " .. label .. tag)
                return
            end
        elseif part and d <= chomp.REACH then
            fieldraid.biteFood(part, now)
            fieldraid.setStatus("XP F10: " .. label .. tag)
            return
        end
        fieldraid.travel(Vector3.new(math.clamp(pos.X, minX, maxX), rootPos.Y, math.clamp(pos.Z, farZ + 6, nearZ - 6)), now, true)
        fieldraid.setStatus(string.format("XP F10: %s (%d studs)%s", label, math.floor(d), tag))
        return
    end
    if not x.visitedMid then
        fieldraid.travel(Vector3.new(math.clamp(rootPos.X, minX, maxX), rootPos.Y, midZ), now, true)
        fieldraid.setStatus("XP F10: advancing to Ogre / Warlocks" .. tag)
        return
    end
    if (x.sweepDir > 0 and rootPos.X >= maxX - 20) or (x.sweepDir < 0 and rootPos.X <= minX + 20) then
        x.sweepDir = -x.sweepDir
    end
    fieldraid.travel(Vector3.new(x.sweepDir > 0 and maxX or minX, rootPos.Y, midZ), now, true)
    fieldraid.setStatus("XP F10: patrolling" .. tag)
end

-- RAID CHEST BEGIN (scripts/test_autopilot.py runs this block with stubs)
-- The server holds the cow until CloseChest is sent. Only the open chest's own end or timeout may clear it:
-- the last chest's timer did, the new one was never closed and the cow stood there for 44 s
function fieldraid.chestEvent(msg)
    local token = msg.Token
    if msg.Kind == "ChestOpeningEnded" then
        if token == nil or token == fieldraid.chestToken then fieldraid.chestBusy = false end
        return
    end
    fieldraid.chestBusy = true
    fieldraid.chestToken, fieldraid.chestOpenedAt, fieldraid.chestClosed = token, os.clock(), false
    fieldraid.chestLevels[fieldraid.level] = true
    local untilT = tonumber(msg.Until)
    local secs = untilT and math.clamp(untilT - workspace:GetServerTimeNow(), 1, 90) or 8
    fieldraid.chestUntil = os.clock() + secs
    task.delay(secs, function()
        if fieldraid.chestToken == token then fieldraid.chestBusy = false end
    end)
end
-- RAID CHEST END

function fieldraid.tick(now, rootPos)
    if now - fieldraid.lastTick < 0.1 then return end
    fieldraid.lastTick = now
    local run = fieldraid.runId()
    if not run then
        if fieldraid.run then
            fieldraid.run, fieldraid.leaving, fieldraid.grazeRun, fieldraid.exitVia, fieldraid.chestBusy = nil, false, nil, nil, false
            fieldraid.returnedAt = now
            fieldraid.stopWalk()
            fieldraid.setSprint(false, now)
        end
        if plr:GetAttribute("CowFieldRaidRewardRoom") then
            fieldraid.returnedAt = now
            fieldraid.meadow(now, rootPos)
            return
        end
        local blocked = caravan.blocked()
        if blocked then
            fieldraid.stopWalk()
            fieldraid.setStatus("Waiting: " .. blocked)
            return
        end
        fieldraid.startRun(now, rootPos)
        return
    end
    if fieldraid.run ~= run then
        fieldraid.run, fieldraid.runStartedAt, fieldraid.leaving, fieldraid.startTries, fieldraid.exitVia = run, now, false, 0, nil
        fieldraid.lastWheatSeen, fieldraid.farmEntryZ, fieldraid.sweepZ = now, nil, nil
        fieldraid.charges, fieldraid.luckUntil = nil, nil
        local b = fieldraid.boss
        b.hp, b.max, b.pos, b.seenHp, b.seenAt = 0, 0, nil, nil, 0
        table.clear(fieldraid.chestLevels)
        fieldraid.xpReset(now)
    end
    autopilot.claim("raid") -- also after a reload mid-raid
    fieldraid.useSupplies(run, now)
    if not fieldraid.planting and now - (fieldraid.lastSnapshotAsk or 0) > 10 then
        -- Reloaded mid-run: ask for the run snapshot (the game does this on join) to learn the Planting
        fieldraid.lastSnapshotAsk = now
        fieldraid.fire("Snapshot")
    end
    local maxField = fieldraid.maxField()
    if fieldraid.level >= maxField and not fieldraid.farmEntryZ then
        local entryZ = fieldraid.bandZ(maxField)
        fieldraid.farmEntryZ = entryZ or rootPos.Z
    end
    fieldraid.scan(now)
    fieldraid.prompts(now)
    local deeper = fieldraid.level < maxField
    -- Chest reveal: the server anchors the cow but it takes no damage (Hurt "chest_opening") and hearts
    -- refill. Stay in it until hearts are full, then close it and press on.
    if fieldraid.chestBusy then
        local hearts = tonumber(plr:GetAttribute("Hearts")) or 0
        local maxHearts = tonumber(plr:GetAttribute("MaxHealth")) or 0
        local left = math.max(0, math.floor(fieldraid.chestUntil - now))
        if fieldraid.chestToken and not fieldraid.chestClosed
            and now - fieldraid.chestOpenedAt > 0.6 and hearts >= maxHearts then
            fieldraid.chestClosed = true
            fieldraid.fire("CloseChest", fieldraid.chestToken)
        end
        fieldraid.setStatus(string.format("Chest reveal: healing %s/%s (%ds)", tostring(hearts), tostring(maxHearts), left))
        return
    end
    -- Max Run Time: once elapsed >= maxMinutes, head forward to the River ferry to finish and collect the meadow chest
    if fieldraid.maxMinutes > 0 and not fieldraid.leaving
        and now - fieldraid.runStartedAt >= fieldraid.maxMinutes * 60 then
        fieldraid.leaving, fieldraid.exitVia = "time limit", "ferry"
        fieldraid.path, fieldraid.pathTarget = nil, nil
        safeNotify({ Title = "Field Raid", Content = string.format("Max run time (%d min) reached: heading to the River ferry.", fieldraid.maxMinutes), Duration = 5, Image = 4483362458 })
    end
    -- Loot Runs: once the last chest plot within Max Field is opened (or passed), bank and start over
    if fieldraid.focus == "Loot Runs" and not fieldraid.leaving then
        local last = math.min(maxField, fieldraid.LAST_CHEST_LEVEL)
        if last % 2 == 0 then last -= 1 end
        if fieldraid.chestLevels[last] or fieldraid.level > last or fieldraid.level >= maxField then
            fieldraid.leaving, fieldraid.exitVia = "loot run complete", "ferry"
            fieldraid.path, fieldraid.pathTarget = nil, nil
            safeNotify({ Title = "Field Raid", Content = "Loot run complete: heading to the River ferry.", Duration = 5, Image = 4483362458 })
        end
    end
    -- Luck pot running out: head for the ferry so the meadow gold chest (tier 3) still rolls with it
    if fieldraid.luckUntil and fieldraid.focus ~= "Grazing" and fieldraid.level >= 9 and not fieldraid.leaving
        and not fieldraid.forCalories() and now >= fieldraid.luckUntil - 15 then
        fieldraid.leaving, fieldraid.exitVia = "luck pot ending", "ferry"
        fieldraid.path, fieldraid.pathTarget = nil, nil
    end
    -- An open-able chest heals and shields: take it before anything else (also when hurt or leaving)
    if fieldraid.tryChest(now, rootPos) then
        fieldraid.setSprint(true, now)
        return
    end
    -- Telegraphs: movement belongs to the dodge; bites in reach still fire
    if humanoid and fieldraid.dodgeStep(now, rootPos) then
        local mob, md = fieldraid.nearestMob(rootPos)
        if mob and md <= fieldraid.MOB_RANGE then
            fieldraid.biteMob(mob, now)
        else
            fieldraid.chompWheat(now, rootPos)
        end
        return
    end
    if (not fieldraid.leaving or fieldraid.leaving == "loot run complete") and fieldraid.huntOgre(now, rootPos) then
        return
    end
    if fieldraid.leaving then
        local mob, md = fieldraid.nearestMob(rootPos)
        if mob and md <= fieldraid.MOB_RANGE then fieldraid.biteMob(mob, now) end
        fieldraid.setSprint(true, now)
        fieldraid.bank(now, rootPos)
        return
    end
    -- Never stop: a cow that keeps sprinting outruns the telegraphs (aimed at where it was). Bites only
    -- happen on the move (mob first, else best wheat in reach).
    local mob, md = fieldraid.nearestMob(rootPos)
    if mob and md <= fieldraid.MOB_RANGE then
        fieldraid.biteMob(mob, now)
    else
        local wheat, wd = fieldraid.findWheat(rootPos, now)
        if wheat and wd <= chomp.REACH then
            fieldraid.lastWheatSeen = now
            fieldraid.chompWheat(now, rootPos)
        end
    end
    local timerTag = ""
    if fieldraid.maxMinutes > 0 then
        local rem = math.max(0, math.ceil(fieldraid.maxMinutes * 60 - (now - fieldraid.runStartedAt)))
        timerTag = string.format(" | %d:%02d left", math.floor(rem / 60), rem % 60)
    end
    if fieldraid.focus == "XP Focus" then
        fieldraid.xpTick(now, rootPos)
        return
    end
    if deeper then
        fieldraid.travel(Vector3.new(fieldraid.chestLaneX() or rootPos.X, rootPos.Y, rootPos.Z - 40), now)
        fieldraid.setStatus(string.format("L%d pushing deeper | bag %s cal | %d mobs%s", fieldraid.level, fieldraid.fmtCal(fieldraid.bagCalories), #fieldraid.mobs, timerTag))
        return
    end
    fieldraid.sweep(now, rootPos)
    fieldraid.setStatus(string.format("L%d sweeping | bag %s cal | %d wheat, %d mobs%s", fieldraid.level, fieldraid.fmtCal(fieldraid.bagCalories), #fieldraid.wheat, #fieldraid.mobs, timerTag))
end

-- Farming the deepest field: sweep across it (lateral passes, inching forward), biting on the move.
-- Lateral bounds come from the run's Planting (Reset event); fallback = FieldSoil width.
function fieldraid.sweepBounds()
    local planting = fieldraid.planting or PLANTING_FALLBACK
    if type(planting) == "table" and typeof(planting.Frame) == "CFrame" and typeof(planting.Size) == "Vector3" then
        local cx, half = planting.Frame.Position.X, planting.Size.X * 0.5 - 25
        return cx - half, cx + half
    end
    local arena = fieldraid.arena()
    local soil = arena and arena:FindFirstChild("FieldSoil")
    if soil then
        local half = soil.Size.X * 0.5 - 25
        return soil.Position.X - half, soil.Position.X + half
    end
    return nil
end

function fieldraid.sweep(now, rootPos)
    local minX, maxX = fieldraid.sweepBounds()
    if not minX then
        fieldraid.travel(rootPos + Vector3.new(0, 0, -20), now)
        return
    end
    -- Head for the richest wheat cluster ahead if one is visible, else run the lateral pass
    local wheat, wd = fieldraid.findWheat(rootPos, now)
    if wheat and wd > chomp.REACH and wd < 60 then
        local through = wheat.Position + (wheat.Position - rootPos).Unit * 6
        fieldraid.travel(through, now)
        return
    end
    -- Rows run between the field's entry line and its far edge, bouncing back and forth
    local _, bandFar = fieldraid.bandZ(fieldraid.level)
    local farZ = bandFar and (bandFar + 12) or (rootPos.Z - 200)
    local nearZ = math.max(farZ, (fieldraid.farmEntryZ or rootPos.Z) - 12)
    local dir = fieldraid.sweepDir or 1
    local z = fieldraid.sweepZ or rootPos.Z
    if (dir > 0 and rootPos.X >= maxX) or (dir < 0 and rootPos.X <= minX) then
        dir = -dir
        local zDir = fieldraid.sweepZDir or -1
        z += zDir * 12
        if z <= farZ or z >= nearZ then
            fieldraid.sweepZDir = -zDir
            z = math.clamp(z, farZ, nearZ)
        end
    end
    fieldraid.sweepDir, fieldraid.sweepZ = dir, z
    fieldraid.travel(Vector3.new(dir > 0 and maxX or minX, rootPos.Y, z), now)
end

-- Server raid events: level, bag, chest reveal, run end; blacksmith shift replies
do
    local clientEvent = cowRemotes:FindFirstChild("ClientEvent")
    if clientEvent and clientEvent:IsA("RemoteEvent") then
        table.insert(scriptConnections, clientEvent.OnClientEvent:Connect(function(name, msg)
            if name ~= "FieldRaid" or type(msg) ~= "table" then return end
            local kind = msg.Kind
            if kind == "SmithJob" then
                fieldraid.smithEvent(msg)
            elseif kind == "Reset" or kind == "FieldChanged" or kind == "State" then
                if tonumber(msg.Level) then fieldraid.level = tonumber(msg.Level) end
                local loadout = msg.Loadout
                if type(loadout) == "table" and type(loadout.Charges) == "table" then fieldraid.charges = loadout.Charges end
                local b = fieldraid.boss
                if typeof(msg.BossPosition) == "Vector3" then b.pos = msg.BossPosition end
                if tonumber(msg.BossHealth) then b.hp = tonumber(msg.BossHealth) end
                if tonumber(msg.BossMax) then b.max = tonumber(msg.BossMax) end
                if kind == "Reset" then
                    fieldraid.bagCalories = 0
                    if fieldraid.run ~= msg.Run or not fieldraid.planting then fieldraid.farmEntryZ = nil end
                    fieldraid.planting = msg.Planting
                    fieldraid.sweepZ = nil
                end
            elseif kind == "Windup" or kind == "ProjectileAim" or kind == "BarrageMark" then
                fieldraid.addHazard(msg)
            elseif kind == "CancelWarning" or kind == "EnemyDefeated" then
                fieldraid.dropHazards(msg.Id)
                if kind == "EnemyDefeated" then
                    local x = fieldraid.xp
                    local sp = x.hits[msg.Id]
                    if sp then
                        x.hits[msg.Id] = nil
                        fieldraid.xpGain(x.KILL_XP[sp] or 40)
                    end
                    if msg.Species == "FieldOgre" or sp == "FieldOgre" then fieldraid.boss.hp = 0 end
                end
            elseif kind == "Bag" then
                fieldraid.bagCalories = tonumber(msg.Calories) or fieldraid.bagCalories
            elseif kind == "ChestOpening" or kind == "ChestOpeningEnded" then
                fieldraid.chestEvent(msg)
            elseif kind == "Ended" or kind == "Leaving" then
                fieldraid.leaving, fieldraid.grazeRun, fieldraid.chestBusy = false, nil, false
                table.clear(fieldraid.hazards)
            end
        end))
    end
end

