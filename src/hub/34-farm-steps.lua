function farm.processMobAura(now, rootPos)
    local auraOrigin = dodge.isUnderground and (dodge.lastSurfacePos or rootPos) or rootPos
    local closestMob = nil
    local closestDistSq = math.huge
    local closestMobPos = nil

    for _, mob in ipairs(cache.activeAuraMobs) do
        if mob.Parent then
            local mobPos = dodge.getMobAttackOrigin(mob) or (mob:IsA("Model") and mob:GetPivot().Position or mob.Position)
            if mobPos then
                local distSq = get3DDistanceSq(auraOrigin, mobPos)
                if distSq <= farm.mobAuraRadiusSq and distSq < closestDistSq then
                    if dodge.isMobAlive(mob) then
                        closestDistSq = distSq
                        closestMob = mob
                        closestMobPos = mobPos
                    end
                end
            end
        end
    end

    if closestMob then
        local mob = closestMob
        local mobPos = closestMobPos
        if fieldraid.isRaidMob(mob) then
            fieldraid.biteMob(mob, now)
            return true
        end
        local isCaveMob = dodge.isMithrilCaveMob(mob)

        if isCaveMob then
            if (now - farm.mobChompCooldown > farm.mobAuraDelay) or (farm.lastChompedMob ~= mob) then
                if not dodge.isUnderground and not dodge.isDodging then
                    local lookDx = mobPos.X - rootPos.X
                    local lookDz = mobPos.Z - rootPos.Z
                    if (lookDx * lookDx + lookDz * lookDz) > 0.01 then
                        root.CFrame = CFrame.lookAt(rootPos, Vector3.new(mobPos.X, rootPos.Y, mobPos.Z))
                    end
                end

                local spiderId = cache.findSpiderIdentifier(mob)
                if spiderId then
                    local payloadName = "Cavern_Mob_Spider_" .. tostring(spiderId)
                    if spiderLogger then spiderLogger.isInternalFire = true end
                    chompEvent:FireServer(payloadName)
                    if spiderLogger then spiderLogger.isInternalFire = false end
                else
                    if spiderLogger then
                        spiderLogger.currentUnknownMob = mob
                        spiderLogger.currentUnknownTime = now
                        spiderLogger.isInternalFire = true

                        -- 1. Reference all known identifiers logged from the server in SpiderIdentifiers.json
                        if spiderLogger.data and spiderLogger.data.identifiers then
                            for _, knownId in ipairs(spiderLogger.data.identifiers) do
                                chompEvent:FireServer("Cavern_Mob_Spider_" .. tostring(knownId))
                            end
                        end
                    end

                    -- 2. Fallbacks
                    local fallbackPayload = cache.getMobPayload(mob.Name)
                    if fallbackPayload then
                        chompEvent:FireServer(fallbackPayload)
                    end
                    chompEvent:FireServer("Cavern_Mob_Spider")
                    chompEvent:FireServer(mob.Name)

                    if spiderLogger then spiderLogger.isInternalFire = false end
                end

                if fireproximityprompt then
                    local prompt = mob:FindFirstChildWhichIsA("ProximityPrompt", true)
                    if prompt and prompt.Enabled then
                        pcall(function() fireproximityprompt(prompt) end)
                    end
                end

                pressE()

                farm.lastChompedMob = mob
                farm.mobChompCooldown = now
                chomp.onMobAttack(now)
                return true
            else
                return true
            end
        else
            local payloadName = cache.getMobPayload(mob.Name)

            if payloadName ~= farm.lastChompedMob or (now - farm.mobChompCooldown > farm.mobAuraDelay) then
                if not dodge.isUnderground and not dodge.isDodging then
                    local lookDx = mobPos.X - rootPos.X
                    local lookDz = mobPos.Z - rootPos.Z
                    if (lookDx * lookDx + lookDz * lookDz) > 0.01 then
                        root.CFrame = CFrame.lookAt(rootPos, Vector3.new(mobPos.X, rootPos.Y, mobPos.Z))
                    end
                end
                chompEvent:FireServer(payloadName)
                farm.lastChompedMob = payloadName
                farm.mobChompCooldown = now
                chomp.onMobAttack(now)
                return true
            else
                return true
            end
        end
    end
    return false
end

function farm.processGrassChomp(now, rootPos)
    if chomp.mode ~= "Remote" or farm.botCheckActive then return end
    -- In a field raid there is no pasture grass: bite raid wheat cells instead
    if fieldraid.inRaid() then
        fieldraid.chompWheat(now, rootPos)
        return
    end
    local chompDelay = chomp.getInterval()
    if (now - farm.lastRaycastChompTime >= chompDelay) then
        if farm.chompOnlyWhileMoving then
            local isMoving = (humanoid and humanoid.MoveDirection.Magnitude > 0.05)
                or (root and Vector3.new(root.AssemblyLinearVelocity.X, 0, root.AssemblyLinearVelocity.Z).Magnitude > 0.5)
            if not isMoving then
                return
            end
        end
        farm.lastRaycastChompTime = now

        local targetNodeId = nil
        local targetInstance = nil

        -- Accept a candidate only if the server would (see chomp.canTarget)
        local function tryCandidate(inst, id, src)
            if not id and inst then
                id = cache.getNodeID(inst) or cache.extractGrassNodeId(inst)
            end
            local ok, dist, dot = chomp.canTarget(inst, id, rootPos, now)
            if not ok then return false end
            targetNodeId = id
            targetInstance = inst
            local t = chomp.target
            t.src, t.dist, t.dot, t.value = src, dist, dot, nil
            return true
        end

        -- 0. Highest-value valid node in reach (Golden, fully grown); every bite costs the same chew time.
        -- Used only when it beats the game's own prediction (step 1): taking it on every tick cost ~10%
        -- throughput and doubled OutOfRange (chomp_1794121346), while 97% of nodes are value 1 anyway.
        local valueBest, valueBestId, valueBestValue = nil, nil, 0
        -- One spatial query per tick serves the value scan and the closest-node fallback (+4: sphere vs 2D reach)
        local nearby = cache.grassNear(rootPos, chomp.REACH + 4)
        do
            local reachSq = chomp.REACH * chomp.REACH
            -- Rank: higher value, then safe before risky (far + side-on), then closer (Plan 1.12)
            local best, bestId, bestValue, bestDistSq, bestRisky = nil, nil, 0, math.huge, true
            for _, node in ipairs(nearby) do
                if node.Parent then
                    local dSq = get2DDistanceSq(rootPos, cache.getNodePosition(node))
                    if dSq <= reachSq then
                        local value = farm.nodeValue(node)
                        if value > bestValue or (value == bestValue and (bestRisky or dSq < bestDistSq)) then
                            local id = cache.getNodeID(node)
                            local ok, dist, dot = chomp.canTarget(node, id, rootPos, now)
                            if ok then
                                local risky = dist >= chomp.RISK_DIST and dot < chomp.RISK_DOT
                                if value > bestValue or (bestRisky and not risky) or (risky == bestRisky and dSq < bestDistSq) then
                                    best, bestId, bestValue, bestDistSq, bestRisky = node, id, value, dSq, risky
                                end
                            end
                        end
                    end
                end
            end
            valueBest, valueBestId, valueBestValue = best, bestId, bestValue
        end

        -- 1. Primary: Game's native CowGrassPrediction SelectionBox in Camera (mouth/view target)
        local camera = workspace.CurrentCamera or workspace:FindFirstChildOfClass("Camera") or workspace:FindFirstChild("Camera")
        local predBox = camera and camera:FindFirstChild("CowGrassPrediction")
        if predBox then
            local adornee = nil
            local pcallOk, propVal = pcall(function() return predBox.Adornee end)
            if pcallOk and propVal then
                adornee = propVal
            else
                adornee = predBox:GetAttribute("Adornee") or predBox:GetAttribute("Target") or predBox:GetAttribute("Node")
            end

            if adornee then
                local resolved = (typeof(adornee) == "Instance" and cache.resolveGrassNode(adornee)) or adornee
                if typeof(resolved) == "Instance" then
                    local id = cache.extractGrassNodeId(resolved) or cache.getNodeID(resolved)
                    tryCandidate(resolved, id, "pred")
                end
            end
        end

        -- Prediction loses only to a strictly better node (Golden or riper)
        local predValue = targetNodeId and typeof(targetInstance) == "Instance" and farm.nodeValue(targetInstance) or nil
        if valueBest and (not predValue or predValue < valueBestValue) then
            targetNodeId = nil
            if tryCandidate(valueBest, valueBestId, "value") then
                chomp.target.value = valueBestValue
            end
        elseif predValue then
            chomp.target.value = predValue
        end

        -- 2. Physical Downward Raycast: Directly detect grass beneath character
        if not targetNodeId then
            local hit = workspace:Raycast(rootPos, RAYCAST_DOWN, raycastParams)
            if hit and hit.Instance then
                local rayNode = cache.resolveGrassNode(hit.Instance)
                if rayNode then
                    tryCandidate(rayNode, cache.getNodeID(rayNode), "ray")
                end
            end
        end

        -- 3. Current autofarm target node
        if not targetNodeId and farm.currentTargetNode and farm.currentTargetNode.Parent then
            tryCandidate(farm.currentTargetNode, cache.getNodeID(farm.currentTargetNode), "target")
        end

        -- 4. Closest valid grass node in CowVirtualGrass
        if not targetNodeId then
            local reachSq = chomp.REACH * chomp.REACH
            local best, bestDistSq, bestId = nil, math.huge, nil
            local why = chomp.idleWhy
            table.clear(why)
            for _, node in ipairs(nearby) do
                if node and node.Parent then
                    local nodePos = cache.getNodePosition(node)
                    if nodePos then
                        local dSq = get2DDistanceSq(rootPos, nodePos)
                        if dSq <= reachSq and dSq < bestDistSq then
                            local id = cache.getNodeID(node)
                            local ok, _, _, reason = chomp.canTarget(node, id, rootPos, now)
                            if ok then
                                best, bestDistSq, bestId = node, dSq, id
                            else
                                why[reason] = (why[reason] or 0) + 1
                            end
                        end
                    end
                end
            end
            if best then
                tryCandidate(best, bestId, "near")
            end
            if chomp.debug then
                if not best and now - chomp.lastIdleLog >= 1 then
                    chomp.lastIdleLog = now
                    chomp.log("idle", { why = why, speed = Vector3.new(root.AssemblyLinearVelocity.X, 0, root.AssemblyLinearVelocity.Z).Magnitude })
                end
            end
        end

        -- 5. Fire Chomp Request (pacing + wire shape owned by chomp.fire)
        if targetNodeId then
            local resolvedNode = typeof(targetInstance) == "Instance" and targetInstance or nil
            if chomp.fire(targetNodeId, resolvedNode, now) then
                if farm.currentTargetNode then
                    local currId = cache.getNodeID(farm.currentTargetNode)
                    if farm.currentTargetNode == targetInstance
                        or farm.currentTargetNode.Name == targetNodeId
                        or (targetInstance and typeof(targetInstance) == "Instance" and farm.currentTargetNode.Name == targetInstance.Name)
                        or (currId and currId == targetNodeId) then
                        farm.currentTargetNode = nil
                        farm.currentNodeStartTime = 0
                        farm.lastNodeSearchTime = 0
                    end
                end
            end
        end
    end
end

function farm.processFishing(now, rootPos)
    if not fishingEvent and cowRemotes then
        fishingEvent = cowRemotes:FindFirstChild("FishingRequest")
    end
    if fishingEvent and (now - farm.castCooldown > 3) and (now - farm.lastFishingSearchTime > 0.3) then
        farm.lastFishingSearchTime = now
        local nearestSpot = nil
        local shortestDistSq = 2500
        local fishingSpots = cache.getFishingSpots()

        for _, spot in ipairs(fishingSpots) do
            if spot.Parent then
                local spotPos = cache.getSpotPosition(spot)
                if spotPos then
                    local distSq = get2DDistanceSq(rootPos, spotPos)
                    if distSq < shortestDistSq and cache.isSpotAvailable(spot) then
                        shortestDistSq = distSq
                        nearestSpot = spot
                    end
                end
            end
        end

        if nearestSpot then
            fishingEvent:FireServer("Cast", nearestSpot)
            farm.castCooldown = now
        end
    end
end

do
    local function processOreFarm(oreState, isMithril, now, rootPos)
        oreState.cleanupBlacklist(now)

        local targetPart = isMithril and oreState.orePart or oreState.target
        local targetValid = oreState.model
            and targetPart
            and oreState.model.Parent
            and targetPart.Parent
            and oreState.isAvailable(targetPart, oreState.model)
            and (now - oreState.startTime <= 15)

        if not targetValid then
            if oreState.model and (now - oreState.startTime > 15) then
                oreState.blacklist[oreState.model] = now
            end

            oreState.model = nil
            if isMithril then
                oreState.orePart = nil
            else
                oreState.target = nil
            end
            oreState.payload = nil

            if (now - oreState.lastSearchTime > 0.1) then
                oreState.lastSearchTime = now
                local nextModel, nextPart = oreState.findNext(rootPos)
                if nextModel and nextPart then
                    oreState.model = nextModel
                    if isMithril then
                        oreState.orePart = nextPart
                    else
                        oreState.target = nextPart
                    end
                    oreState.payload = oreState.getPayload(nextModel.Name)
                    oreState.startTime = now
                    oreState.teleport(nextPart, nextModel)
                    oreState.lastTeleportTime = now
                    oreState.lastChompTime = 0
                end
            end
        else
            local targetPos = targetPart.Position + Vector3.new(0, oreState.heightOffset, 0)

            if dodge.retreatOnThreat and (now - oreState.lastSearchTime > 0.25) then
                local checkPos = targetPart.Position
                if isPositionNearThreatMob(checkPos, dodge.manatiteThreatRadiusSq) or isPositionNearThreatMob(rootPos, dodge.manatiteThreatRadiusSq) then
                    if isMithril then
                        oreState.retreatToSafeOre(now, rootPos)
                    else
                        oreState.retreatToSafeCrystal(now, rootPos)
                    end
                    return
                end
            end

            if get3DDistanceSq(rootPos, targetPos) > 36 then
                if (now - oreState.lastTeleportTime > 0.4) then
                    oreState.teleport(targetPart, oreState.model)
                    oreState.lastTeleportTime = now
                end
            end

            if (now - oreState.lastChompTime >= oreState.delay) then
                oreState.lastChompTime = now
                chompEvent:FireServer(oreState.payload)
            end
        end
    end

    function manatite.process(now, rootPos)
        processOreFarm(manatite, false, now, rootPos)
    end

    function mithril.process(now, rootPos)
        processOreFarm(mithril, true, now, rootPos)
    end
end

