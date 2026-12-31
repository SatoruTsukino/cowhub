-- ==========================
-- MAIN ENGINE HEARTBEAT LOOP
-- ==========================
-- ==========================
-- HEARTBEAT SUB-SYSTEM HANDLERS (Modularized for Luau frame register limits < 200)
-- ==========================
function aerial.process(now, rootPos)
    local elapsed = now - aerial.startTime
    if elapsed < aerial.duration then
        if aerial.cframe and root and root.Parent then
            char:PivotTo(aerial.cframe)
            root.CFrame = aerial.cframe
            root.AssemblyLinearVelocity = Vector3.zero
            root.AssemblyAngularVelocity = Vector3.zero
        end
    else
        aerial.active = false
        if root and root.Parent then
            root.Anchored = false
            if aerial.preCFrame then
                char:PivotTo(aerial.preCFrame)
                root.CFrame = aerial.preCFrame
                for _, part in ipairs(charBaseParts) do
                    part.AssemblyLinearVelocity = Vector3.zero
                    part.AssemblyAngularVelocity = Vector3.zero
                end
            end
        end
        aerial.cframe = nil
        aerial.preCFrame = nil
        if dodge.notifyOnDodge then
            Window:Notify({
                Title = "Aerial Retreat: Complete",
                Content = "Returned to mining position. Resuming autofarm.",
                Duration = 2,
            })
        end
    end
end

function aerial.checkHealth(now, rootPos)
    local currentHearts = dodge.getLocalPlayerHearts()
    -- Emergency only (hearts at or below 34% of normal); smaller hits go to dodge.process (Run / Teleport Away)
    local low = currentHearts and dodge.normalPlayerHearts > 0 and currentHearts <= dodge.normalPlayerHearts * 0.34
    if low and dodge.lastRecordedHearts ~= nil and currentHearts < dodge.lastRecordedHearts then
        if dodge.retreatOnThreat then
            if manatite and manatite.auto then
                local retreated = manatite.retreatToSafeCrystal(now, rootPos)
                if retreated then
                    dodge.lastRecordedHearts = currentHearts
                    return
                end
            elseif mithril and mithril.auto then
                local retreated = mithril.retreatToSafeOre(now, rootPos)
                if retreated then
                    dodge.lastRecordedHearts = currentHearts
                    return
                end
            end
        end

        if (now - aerial.lastTime) >= aerial.cooldown and not aerial.active then
            aerial.active = true
            aerial.startTime = now
            aerial.lastTime = now
            if dodge.isDodging or dodge.isUnderground then
                dodge.goBack()
                rootPos = getRootPos(root) or rootPos
            end
            aerial.preCFrame = dodge.home(root.CFrame)
            dodge.lastRecordedHearts = currentHearts
            local hoverPos = rootPos + Vector3.new(0, aerial.height, 0)
            aerial.cframe = CFrame.new(hoverPos) * root.CFrame.Rotation
            char:PivotTo(aerial.cframe)
            root.CFrame = aerial.cframe
            -- Not anchored: an anchored root doesn't replicate, so the server would keep the cow on the ground.
            -- aerial.process re-pins the CFrame and zeroes velocity every frame instead.
            for _, part in ipairs(charBaseParts) do
                part.AssemblyLinearVelocity = Vector3.zero
                part.AssemblyAngularVelocity = Vector3.zero
            end
            if manatite and manatite.auto and manatite.model then
                manatite.blacklist[manatite.model] = now
                manatite.model = nil
                manatite.target = nil
                manatite.payload = nil
            end
            if mithril and mithril.auto and mithril.model then
                mithril.blacklist[mithril.model] = now
                mithril.model = nil
                mithril.orePart = nil
                mithril.payload = nil
            end
            if dodge.notifyOnDodge then
                Window:Notify({
                    Title = "Aerial Retreat: Low Health!",
                    Content = string.format("Retreating %d studs up for %ds. Mining paused.", aerial.height, aerial.duration),
                    Duration = 3,
                })
            end
        end
    end
    -- dodge.process runs next and has to see the loss too, so it records the hearts
end

-- Nearest alive mob within maxDistSq (2D) of pos, for retreats with no telegraphed attacker
function dodge.nearestMob(pos, maxDistSq)
    local best, bestSq = nil, maxDistSq
    for _, mob in ipairs(cache.activeAuraMobs) do
        if mob.Parent then
            local mobPos = dodge.getMobAttackOrigin(mob)
            if mobPos then
                local dSq = get2DDistanceSq(pos, mobPos)
                if dSq <= bestSq and dodge.isMobAlive(mob) then
                    best, bestSq = mob, dSq
                end
            end
        end
    end
    return best
end

-- DODGE BACK BEGIN (scripts/test_autopilot.py runs this block with stubs)
-- Where a dodge ends: where it started, or the last dry spot if that was in the river
function dodge.home(cf)
    if not farm.isWaterAt(cf.Position) then return cf end
    local dry = dodge.dryCFrame
    return dry and (dry.Position - cf.Position).Magnitude < dodge.BACK_LIMIT and dry or cf
end

function dodge.place(cf)
    char:PivotTo(cf)
    root.CFrame = cf
    for _, part in ipairs(charBaseParts) do
        part.AssemblyLinearVelocity = Vector3.zero
        part.AssemblyAngularVelocity = Vector3.zero
    end
end

-- Ends a dodge: puts the cow back, whichever way it got away. Hiding underground is also what "Teleport Away" does
-- when no spot around is free.
function dodge.goBack()
    local at = getRootPos(root)
    if dodge.isUnderground then
        root.Anchored = false
        if dodge.lastSurfaceCFrame then dodge.place(dodge.home(dodge.lastSurfaceCFrame) + Vector3.new(0, 0.5, 0)) end
        for _, part in ipairs(charBaseParts) do
            if part.Name == "HumanoidRootPart" or part.Name == "UpperTorso" or part.Name == "Torso" then part.CanCollide = true end
        end
        dodge.isUnderground = false
        dodge.lastSurfaceCFrame, dodge.lastSurfacePos, dodge.undergroundCFrame = nil, nil, nil
    elseif dodge.preDodgeCFrame and at and (dodge.method == "Teleport Away (Surface)" or farm.isWaterAt(at)) then
        -- Not when something else has taken the cow away meanwhile (a raid, a trip)
        if (at - dodge.preDodgeCFrame.Position).Magnitude < dodge.BACK_LIMIT then dodge.place(dodge.home(dodge.preDodgeCFrame)) end
    end
    if humanoid then
        -- Read at another time it can be 0 (the cow still loading), which would leave the cow standing
        if dodge.originalWalkSpeed then humanoid.WalkSpeed = dodge.originalWalkSpeed end
        if not farm.on then humanoid:Move(Vector3.zero, false) end
    end
    dodge.originalWalkSpeed = nil
    dodge.isDodging = false
    dodge.currentAttackingMob, dodge.preDodgePos, dodge.preDodgeCFrame = nil, nil, nil
end

-- Ends the low-health hover and any dodge. Left as it was, a hover carried on whenever the farms were next switched on
function dodge.stop()
    if aerial.active then
        local at, back = root and getRootPos(root), aerial.preCFrame
        aerial.active, aerial.cframe, aerial.preCFrame = false, nil, nil
        if at and back and (at - back.Position).Magnitude < aerial.height + dodge.BACK_LIMIT then dodge.place(back) end
    end
    if root and (dodge.isDodging or dodge.isUnderground) then dodge.goBack() end
end

-- Remembers dry ground, and takes a cow that is farming out of the river
function dodge.keepDry(now, rootPos)
    if dodge.isDodging or dodge.isUnderground or now < (dodge.dryAt or 0) or plr:GetAttribute("CowRaftingTeam") then return end
    dodge.dryAt = now + 0.25
    if farm.isWaterAt(rootPos) then
        local cf = root.CFrame
        local home = dodge.home(cf)
        if farm.on and home ~= cf then dodge.place(home) end
    elseif humanoid and humanoid.FloorMaterial ~= Enum.Material.Air then
        dodge.dryCFrame = root.CFrame
    end
end
-- DODGE BACK END

function dodge.process(now, rootPos)
    local currentHearts = dodge.getLocalPlayerHearts()
    local heartsDecreased = false

    if currentHearts then
        if dodge.normalPlayerHearts == 0 or currentHearts > dodge.normalPlayerHearts then
            dodge.normalPlayerHearts = currentHearts
        end
        local maxAttr = dodge.getLocalPlayerMaxHearts()
        if maxAttr and maxAttr > dodge.normalPlayerHearts then
            dodge.normalPlayerHearts = maxAttr
        end

        if dodge.lastRecordedHearts ~= nil and currentHearts < dodge.lastRecordedHearts then
            heartsDecreased = true
        end
        dodge.lastRecordedHearts = currentHearts
    end

    local currentArmor = dodge.getLocalPlayerArmor()
    local armorDecreased = false
    local armorAtZero = false

    if currentArmor ~= nil then
        if dodge.normalPlayerArmor == 0 or currentArmor > dodge.normalPlayerArmor then
            dodge.normalPlayerArmor = currentArmor
        end
        local maxArmorAttr = dodge.getLocalPlayerMaxArmor()
        if maxArmorAttr and maxArmorAttr > dodge.normalPlayerArmor then
            dodge.normalPlayerArmor = maxArmorAttr
        end

        if dodge.lastRecordedArmor ~= nil and currentArmor < dodge.lastRecordedArmor then
            armorDecreased = true
        end
        if currentArmor <= 0.05 then
            armorAtZero = true
        end
        dodge.lastRecordedArmor = currentArmor
    else
        armorAtZero = true
    end

    local attackingMobFound = false
    local attackingMobInstance = nil

    dodge.keepDry(now, rootPos)
    local checkOrigin = (dodge.isUnderground and dodge.lastSurfacePos) or rootPos
    local losOrigin = checkOrigin + Vector3.new(0, 0.5, 0)
    -- After a hop: is the place to go back to under attack?
    local hopped = dodge.isDodging and not dodge.isUnderground and dodge.method == "Teleport Away (Surface)" and dodge.preDodgePos or nil
    local homeAttacked = false
    if hopped then
        for _, mob in ipairs(cache.activeAuraMobs) do
            local mobPos = mob.Parent and dodge.getMobAttackOrigin(mob)
            if mobPos and get2DDistanceSq(hopped, mobPos) <= dodge.detectionRadiusSq and dodge.isMobAlive(mob)
                and dodge.isWarningActive(dodge.findAttackWarning(mob), mob) then
                homeAttacked = true
                break
            end
        end
    end
    for _, mob in ipairs(cache.activeAuraMobs) do
        if mob.Parent then
            local mobPos = dodge.getMobAttackOrigin(mob)
            if mobPos and get2DDistanceSq(checkOrigin, mobPos) <= dodge.detectionRadiusSq then
                if dodge.isMobAlive(mob) then
                    local warning = dodge.findAttackWarning(mob)
                    if dodge.isWarningActive(warning, mob) then
                        if dodge.hasLineOfSight(losOrigin, mobPos, mob) then
                            attackingMobFound = true
                            attackingMobInstance = mob
                            dodge.currentAttackingMob = mob
                            break
                        end
                    end
                end
            end
        end
    end

    local damageRetreatTriggered = false
    if dodge.dodgeOnHeartsDecreased then
        if armorDecreased and armorAtZero then
            damageRetreatTriggered = true
            dodge.lastDamageRetreatTime = now
        elseif armorAtZero and heartsDecreased and not dodge.isDodging and (now - dodge.lastDamageRetreatTime > 2.0) then
            damageRetreatTriggered = true
            dodge.lastDamageRetreatTime = now
        end
    end

    if damageRetreatTriggered then
        -- No telegraphed attacker: run from the nearest mob, and keep running long enough to get clear
        if not attackingMobInstance then
            attackingMobInstance = dodge.nearestMob(checkOrigin, dodge.detectionRadiusSq * 4)
            dodge.currentAttackingMob = attackingMobInstance or dodge.currentAttackingMob
        end
    end

    local shouldRetreat = (attackingMobFound and attackingMobInstance) or damageRetreatTriggered
    if hopped then
        if attackingMobFound and not homeAttacked and now - dodge.startTime > 0.3 then
            dodge.goBack() -- it came after the cow: the first spot is the safe one now
            return
        elseif homeAttacked then
            dodge.lastWarningSeenTime = math.max(now, dodge.lastWarningSeenTime)
        end
    end

    if shouldRetreat then
        -- A damage-only retreat holds at least 2.5 s (0.6 s linger after now + 1.9)
        dodge.lastWarningSeenTime = damageRetreatTriggered and not attackingMobFound and (now + 1.9) or math.max(now, dodge.lastWarningSeenTime)

        if dodge.retreatOnThreat then
            if manatite and manatite.auto then
                local retreated = manatite.retreatToSafeCrystal(now, rootPos)
                if retreated then return end
            elseif mithril and mithril.auto then
                local retreated = mithril.retreatToSafeOre(now, rootPos)
                if retreated then return end
            end
        end

        if not dodge.isDodging then
            dodge.isDodging = true
            dodge.startTime = now
            dodge.preDodgePos = rootPos
            dodge.preDodgeCFrame = root.CFrame

            if farm.on then
                farm.currentTargetNode = nil
            end

            if dodge.notifyOnDodge then
                Window:Notify({
                    Title = "Mob Attack Incoming!",
                    Content = string.format("Evading attack (%s).", dodge.method),
                    Duration = 2,
                })
            end

            if dodge.method == "Underground" then
                dodge.lastSurfaceCFrame = root.CFrame
                dodge.lastSurfacePos = rootPos

                local attackOrigin = (attackingMobInstance and dodge.getMobAttackOrigin(attackingMobInstance)) or rootPos
                local awayDir = rootPos - attackOrigin
                local away2D = Vector3.new(awayDir.X, 0, awayDir.Z)
                away2D = (away2D.Magnitude > 0.1) and away2D.Unit or Vector3.new(0, 0, 1)

                local horizontalOffset = away2D * 15
                dodge.currentUndergroundRetreatOffset = horizontalOffset
                dodge.undergroundCFrame = CFrame.new(rootPos + horizontalOffset - Vector3.new(0, dodge.undergroundDepth, 0)) * root.CFrame.Rotation

                char:PivotTo(dodge.undergroundCFrame)
                root.CFrame = dodge.undergroundCFrame
                root.Anchored = true
                dodge.isUnderground = true

                for _, part in ipairs(charBaseParts) do
                    part.AssemblyLinearVelocity = Vector3.zero
                    part.AssemblyAngularVelocity = Vector3.zero
                    if part.Name == "HumanoidRootPart" or part.Name == "UpperTorso" or part.Name == "Torso" then
                        part.CanCollide = false
                    end
                end
            elseif dodge.method == "Run Away (Surface)" then
                if humanoid then
                    dodge.originalWalkSpeed = humanoid.WalkSpeed
                    humanoid.WalkSpeed = dodge.walkSpeed

                    local attackOrigin = (attackingMobInstance and dodge.getMobAttackOrigin(attackingMobInstance)) or rootPos
                    local awayDir = rootPos - attackOrigin
                    local away2D = Vector3.new(awayDir.X, 0, awayDir.Z)
                    away2D = (away2D.Magnitude > 0.1) and away2D.Unit or Vector3.new(0, 0, 1)

                    local rotatedAway = CFrame.Angles(0, math.rad(dodge.retreatAngle), 0):VectorToWorldSpace(away2D)
                    humanoid:MoveTo(rootPos + rotatedAway * dodge.retreatDistance) -- MoveTo: the ControlModule overwrites Move() every frame
                end
            elseif dodge.method == "Teleport Away (Surface)" then
                local attackOrigin = (attackingMobInstance and dodge.getMobAttackOrigin(attackingMobInstance)) or rootPos
                local awayDir = rootPos - attackOrigin
                local away2D = Vector3.new(awayDir.X, 0, awayDir.Z)
                away2D = (away2D.Magnitude > 0.1) and away2D.Unit or Vector3.new(0, 0, 1)

                local safeDodgeCFrame, safeDodgeDist = dodge.findSafeDodgePosition(rootPos, root.CFrame, away2D, 25, attackingMobInstance)

                if safeDodgeCFrame then
                    char:PivotTo(safeDodgeCFrame)
                    root.CFrame = safeDodgeCFrame
                    dodge.lastTeleportDodgeDist = safeDodgeDist

                    for _, part in ipairs(charBaseParts) do
                        part.AssemblyLinearVelocity = Vector3.zero
                        part.AssemblyAngularVelocity = Vector3.zero
                    end
                    if humanoid then
                        humanoid:Move(Vector3.zero, false)
                    end
                else
                    dodge.lastSurfaceCFrame = root.CFrame
                    dodge.lastSurfacePos = rootPos
                    dodge.undergroundCFrame = CFrame.new(rootPos - Vector3.new(0, dodge.undergroundDepth, 0)) * root.CFrame.Rotation
                    char:PivotTo(dodge.undergroundCFrame)
                    root.CFrame = dodge.undergroundCFrame
                    root.Anchored = true
                    dodge.isUnderground = true
                    for _, part in ipairs(charBaseParts) do
                        part.AssemblyLinearVelocity = Vector3.zero
                        part.AssemblyAngularVelocity = Vector3.zero
                        if part.Name == "HumanoidRootPart" or part.Name == "UpperTorso" or part.Name == "Torso" then
                            part.CanCollide = false
                        end
                    end
                end
            end
        else
            if dodge.isUnderground and dodge.undergroundCFrame then
                char:PivotTo(dodge.undergroundCFrame)
                root.CFrame = dodge.undergroundCFrame
                root.AssemblyLinearVelocity = Vector3.zero
                root.AssemblyAngularVelocity = Vector3.zero
            elseif dodge.method == "Run Away (Surface)" then
                if humanoid then
                    if humanoid.WalkSpeed ~= dodge.walkSpeed then
                        humanoid.WalkSpeed = dodge.walkSpeed
                    end
                    local fleeFrom = attackingMobInstance or (dodge.currentAttackingMob and dodge.currentAttackingMob.Parent and dodge.currentAttackingMob)
                    local attackOrigin = (fleeFrom and dodge.getMobAttackOrigin(fleeFrom)) or (dodge.preDodgePos or rootPos)
                    local currentDist = get2DDistance(rootPos, attackOrigin)
                    if currentDist < dodge.retreatDistance then
                        local awayDir = rootPos - attackOrigin
                        local away2D = Vector3.new(awayDir.X, 0, awayDir.Z)
                        away2D = (away2D.Magnitude > 0.1) and away2D.Unit or Vector3.new(0, 0, 1)
                        local rotatedAway = CFrame.Angles(0, math.rad(dodge.retreatAngle), 0):VectorToWorldSpace(away2D)
                        humanoid:MoveTo(rootPos + rotatedAway * dodge.retreatDistance) -- MoveTo: the ControlModule overwrites Move() every frame
                    else
                        humanoid:MoveTo(rootPos) -- far enough: stop here
                    end
                end
            end
        end
    else
        if dodge.isDodging then
            if (now - dodge.lastWarningSeenTime >= dodge.lingerDelay) then
                dodge.goBack()

                if farm.on then
                    farm.currentTargetNode = nil
                end

                if dodge.notifyOnDodge then
                    Window:Notify({
                        Title = "Attack Cleared",
                        Content = "Safe from attack. Resumed normal activity.",
                        Duration = 1.2,
                    })
                end
            else
                if dodge.method == "Run Away (Surface)" then
                    if humanoid then
                        if humanoid.WalkSpeed ~= dodge.walkSpeed then
                            humanoid.WalkSpeed = dodge.walkSpeed
                        end
                        local attackOrigin = (dodge.currentAttackingMob and dodge.getMobAttackOrigin(dodge.currentAttackingMob)) or (dodge.preDodgePos or rootPos)
                        local currentDist = get2DDistance(rootPos, attackOrigin)
                        if currentDist < dodge.retreatDistance then
                            local awayDir = rootPos - attackOrigin
                            local away2D = Vector3.new(awayDir.X, 0, awayDir.Z)
                            away2D = (away2D.Magnitude > 0.1) and away2D.Unit or Vector3.new(0, 0, 1)
                            humanoid:Move(away2D, false)
                        else
                            humanoid:Move(Vector3.zero, false)
                        end
                    end
                elseif dodge.isUnderground and dodge.undergroundCFrame then
                    char:PivotTo(dodge.undergroundCFrame)
                    root.CFrame = dodge.undergroundCFrame
                    root.AssemblyLinearVelocity = Vector3.zero
                    root.AssemblyAngularVelocity = Vector3.zero
                end
            end
        end
    end
end

function dodge.cleanup()
    dodge.goBack()
end

function dodge.checkNearbyThreat(now, rootPos, prioritizedMobThisFrame)
    local hasNearbyThreat = false
    if (manatite and manatite.auto) or (mithril and mithril.auto) or (farm.autoChompMobs and farm.on) then
        local threatOrigin = dodge.isUnderground and (dodge.lastSurfacePos or rootPos) or rootPos
        local losOrigin = threatOrigin + Vector3.new(0, 0.5, 0)
        for _, mob in ipairs(cache.activeAuraMobs) do
            if mob.Parent and dodge.isMobAlive(mob) then
                local mobPos = dodge.getMobAttackOrigin(mob)
                if mobPos and get3DDistanceSq(threatOrigin, mobPos) <= dodge.manatiteThreatRadiusSq then
                    if dodge.hasLineOfSight(losOrigin, mobPos, mob) then
                        hasNearbyThreat = true
                        break
                    end
                end
            end
        end
    end

    if hasNearbyThreat then
        if dodge.retreatOnThreat then
            local retreated = false
            if manatite and manatite.auto then
                retreated = manatite.retreatToSafeCrystal(now, rootPos)
            elseif mithril and mithril.auto then
                retreated = mithril.retreatToSafeOre(now, rootPos)
            end
            if retreated then
                dodge.threatStartTime = 0
                return false
            end
        end

        if not prioritizedMobThisFrame then
            hasNearbyThreat = false
        end

        if hasNearbyThreat then
            if dodge.threatStartTime == 0 then
                dodge.threatStartTime = now
            elseif (now - dodge.threatStartTime > 1.5) then
                if manatite and manatite.auto and manatite.model then
                    manatite.blacklist[manatite.model] = now
                    manatite.model = nil
                    manatite.target = nil
                    manatite.payload = nil
                end
                if mithril and mithril.auto and mithril.model then
                    mithril.blacklist[mithril.model] = now
                    mithril.model = nil
                    mithril.orePart = nil
                    mithril.payload = nil
                end
                if root then
                    pcall(function() root.Anchored = false end)
                end
                dodge.threatStartTime = 0
                hasNearbyThreat = false
            end
        else
            dodge.threatStartTime = 0
        end
    else
        dodge.threatStartTime = 0
    end

    if hasNearbyThreat and dodge.prioritizeMobsOverManatite and root.Anchored and not dodge.isUnderground then
        pcall(function() root.Anchored = false end)
    end

    return hasNearbyThreat
end

