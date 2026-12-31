-- Checks if a part represents a solid physical barrier (wall, building, fence, rock)
function farm.isSolidObstacle(instance)
    if not instance or not instance:IsA("BasePart") then return false end
    local cached = cache.solidObstacle[instance]
    if cached ~= nil then return cached end

    if not instance.CanCollide then
        cache.solidObstacle[instance] = false
        return false
    end
    if char and instance:IsDescendantOf(char) then
        cache.solidObstacle[instance] = false
        return false
    end
    if cache.grassFolder and instance:IsDescendantOf(cache.grassFolder) then
        cache.solidObstacle[instance] = false
        return false
    end
    local name = instance.Name
    if name == "VirtualGrass" or name == "Grass" or string.find(name, "Grass", 1, true) then
        cache.solidObstacle[instance] = false
        return false
    end
    local model = instance:FindFirstAncestorOfClass("Model")
    if model and model ~= workspace and (model:FindFirstChildOfClass("Humanoid") or model:FindFirstChild("Mob") or model:FindFirstChild("Monster")) then
        cache.solidObstacle[instance] = false
        return false
    end
    cache.solidObstacle[instance] = true
    return true
end

-- Raycasts between startPos and endPos to determine if a solid wall or obstacle obstructs the path
function farm.hasWallBetween(startPos, endPos)
    if not startPos or not endPos then return false end
    local startElevated = startPos + ELEVATED_OFFSET
    local endElevated = endPos + ELEVATED_OFFSET
    local fullDir = endElevated - startElevated
    local totalDist = fullDir.Magnitude
    if totalDist < 1.0 then return false end

    local dirUnit = fullDir.Unit
    local curOrigin = startElevated
    local remainingDist = totalDist
    local maxIterations = 3

    while remainingDist > 0.5 and maxIterations > 0 do
        maxIterations = maxIterations - 1
        local rayDir = dirUnit * remainingDist
        local hit = workspace:Raycast(curOrigin, rayDir, wallRaycastParams)
        if not hit then
            return false
        end

        if farm.isSolidObstacle(hit.Instance) then
            if hit.Normal.Y <= 0.65 then
                return true
            end
        end

        local stepDist = (hit.Position - curOrigin).Magnitude + 0.15
        if stepDist >= remainingDist then
            break
        end
        remainingDist = remainingDist - stepDist
        curOrigin = hit.Position + (dirUnit * 0.15)
    end

    return false
end

-- Checks for forward obstacles: jumps over low obstacles or calculates deflection along wall tangents
function farm.checkForwardWall(rootPos, moveDir, checkDist)
    local dist = checkDist or 4.5
    local dir = moveDir * dist
    local originLow = rootPos + LOW_OFFSET
    local originHigh = rootPos + HIGH_OFFSET
    local originJump = rootPos + JUMP_OFFSET

    local hitLow = workspace:Raycast(originLow, dir, wallRaycastParams)
    local hitHigh = workspace:Raycast(originHigh, dir, wallRaycastParams)

    local lowSolid = hitLow and farm.isSolidObstacle(hitLow.Instance) and (hitLow.Normal.Y <= 0.65)
    local highSolid = hitHigh and farm.isSolidObstacle(hitHigh.Instance) and (hitHigh.Normal.Y <= 0.65)

    if not lowSolid and not highSolid then
        return nil, false
    end

    -- Case 1: Low obstacle (small fence, curb, rock), but high clearance is completely open
    if lowSolid and not highSolid then
        local hitJump = workspace:Raycast(originJump, dir, wallRaycastParams)
        local jumpBlocked = hitJump and farm.isSolidObstacle(hitJump.Instance) and (hitJump.Normal.Y <= 0.65)
        if not jumpBlocked then
            return nil, true
        end
    end

    -- Case 2: Solid wall or obstacle blocking forward motion -> calculate deflection along wall normal
    local hitToUse = highSolid and hitHigh or hitLow
    local hitNormal = hitToUse and hitToUse.Normal
    if hitNormal then
        local norm2D = Vector3.new(hitNormal.X, 0, hitNormal.Z)
        if norm2D.Magnitude > 0.05 then
            norm2D = norm2D.Unit
            local tan1 = Vector3.new(-norm2D.Z, 0, norm2D.X)
            local tan2 = Vector3.new(norm2D.Z, 0, -norm2D.X)

            local chosenTan = (moveDir:Dot(tan1) >= moveDir:Dot(tan2)) and tan1 or tan2
            local steerDir = (chosenTan * 0.85 + norm2D * 0.45).Unit

            -- Check if primary tangent is blocked by an adjacent corner
            local cornerCheck = workspace:Raycast(originHigh, steerDir * 3.0, wallRaycastParams)
            if cornerCheck and farm.isSolidObstacle(cornerCheck.Instance) and (cornerCheck.Normal.Y <= 0.65) then
                local altTan = (chosenTan == tan1) and tan2 or tan1
                steerDir = (altTan * 0.85 + norm2D * 0.45).Unit
            end

            local adjustedPos = rootPos + (steerDir * math.max(4.0, dist))
            return adjustedPos, false
        end
    end

    return nil, false
end

do
    local ESCAPE_ANGLES = {
        0,
        math.pi * 0.25,
        math.pi * 0.5,
        math.pi * 0.75,
        math.pi,
        -math.pi * 0.75,
        -math.pi * 0.5,
        -math.pi * 0.25
    }

    -- Scans 8 radial directions around the player to locate the clearest escape route
    function farm.findClearEscapeDirection(rootPos)
        local bestDir = nil
        local bestScore = -math.huge
        local rayOrigin = rootPos + ELEVATED_OFFSET
        local scanDist = 16.0

        for _, angle in ipairs(ESCAPE_ANGLES) do
            local dir = Vector3.new(math.cos(angle), 0, math.sin(angle))
            local hit = workspace:Raycast(rayOrigin, dir * scanDist, wallRaycastParams)
            local clearDist = scanDist
            if hit and farm.isSolidObstacle(hit.Instance) and (hit.Normal.Y <= 0.65) then
                clearDist = (hit.Position - rayOrigin).Magnitude
            end

            local score = clearDist
            if farm.isWaterAt(rootPos + dir * 8.0) then
                score = score - 20.0
            end
            if farm.anchorPos then
                local testPos = rootPos + (dir * 8.0)
                local distFromAnchorSq = get2DDistanceSq(farm.anchorPos, testPos)
                if distFromAnchorSq > farm.radiusSq then
                    score = score - 8.0
                else
                    score = score + 4.0
                end
            end

            if score > bestScore then
                bestScore = score
                bestDir = dir
            end
        end

        if not bestDir then
            local rootCF = getRootCFrame(root)
            local look = rootCF and rootCF.LookVector or Vector3.new(0, 0, -1)
            bestDir = -Vector3.new(look.X, 0, look.Z).Unit
        end

        return bestDir
    end
end

-- Edible by the server's rule: Available == true (grass is edible again while still Growing).
-- Falls back to GrowthState == "Mature" for nodes without the attribute.
function farm.isEdible(node)
    local avail = node:GetAttribute("Available")
    if avail == nil and node:IsA("Model") and node.PrimaryPart then avail = node.PrimaryPart:GetAttribute("Available") end
    if avail ~= nil then return avail == true end
    local growth = node:GetAttribute("GrowthState") or node:GetAttribute("growthState") or node:GetAttribute("growth_state")
    return growth ~= nil and string.lower(tostring(growth)) == "mature"
end

-- True when the ground under pos is terrain water (the Fjord river)
function farm.isWaterAt(pos)
    local hit = workspace:Raycast(pos + Vector3.new(0, 25, 0), Vector3.new(0, -60, 0), wallRaycastParams)
    return hit ~= nil and hit.Material == Enum.Material.Water
end

-- Random wander point inside the radius: not over water, not behind a wall. Falls back to the anchor.
function farm.pickWanderPos(rootPos)
    local maxDist = math.max(5, math.floor(farm.radius))
    local minDist = math.min(5, maxDist)
    for _ = 1, 8 do
        local angle = math.random() * (math.pi * 2)
        local dist = math.random(minDist, maxDist)
        local pos = farm.anchorPos + Vector3.new(math.cos(angle) * dist, 0, math.sin(angle) * dist)
        if not farm.isWaterAt(pos) and not (farm.collisionDetection and farm.hasWallBetween(rootPos, pos)) then
            return pos
        end
    end
    return farm.anchorPos
end

-- Grazing bait drops live in Workspace.GrazingBaitFind: a Folder of drops, or the drop itself.
-- Position as in bait_drop_esp.lua: PrimaryPart, else the first BasePart.
do
    local function baitPosition(inst)
        if inst:IsA("BasePart") then return inst.Position end
        if inst:IsA("Model") then
            local part = inst.PrimaryPart or inst:FindFirstChildWhichIsA("BasePart", true)
            return part and part.Position or nil
        end
        return nil
    end

    -- Closest bait drop inside the farm radius, not over water and not skipped
    function farm.findBait(rootPos, now)
        if now - farm.lastBaitScan >= 0.5 then
            farm.lastBaitScan = now
            table.clear(farm.baits)
            for _, child in ipairs(workspace:GetChildren()) do
                if child.Name == "GrazingBaitFind" then
                    if child:IsA("Folder") then
                        for _, drop in ipairs(child:GetChildren()) do
                            if drop.Name ~= "AnimalTamingMeal" then table.insert(farm.baits, drop) end
                        end
                    else
                        table.insert(farm.baits, child)
                    end
                end
            end
        end
        local best, bestPos, bestSq = nil, nil, math.huge
        for _, drop in ipairs(farm.baits) do
            local skipUntil = farm.baitSkip[drop]
            if drop.Parent and not (skipUntil and now < skipUntil) then
                local pos = baitPosition(drop)
                if pos and get2DDistanceSq(farm.anchorPos, pos) <= farm.radiusSq and not farm.isWaterAt(pos) then
                    local dSq = get2DDistanceSq(rootPos, pos)
                    if dSq < bestSq then
                        best, bestPos, bestSq = drop, pos, dSq
                    end
                end
            end
        end
        return best, bestPos
    end
end

-- Teleport the character; re-home the autofarm so it doesn't walk back to the old anchor
function farm.teleportTo(target)
    if not root or not char then return end
    char:PivotTo(target)
    root.CFrame = target
    stopCharacterVelocity()
    for _, part in ipairs(charBaseParts) do
        part.AssemblyLinearVelocity = Vector3.zero
        part.AssemblyAngularVelocity = Vector3.zero
    end
    if farm.on then
        farm.anchorPos = target.Position
        farm.currentTargetNode = nil
        farm.currentNodeStartTime = 0
        farm.nextRandomPos = nil
    end
end

-- Calories a bite on this node earns relative to a full-grown plain node:
-- maturity (GrowthProgress 0-1) x 2 when Golden (FoodConfig.Modifiers.Golden.Multiplier)
function farm.nodeValue(node)
    local progress = tonumber(node:GetAttribute("GrowthProgress") or node:GetAttribute("GrowProgress")) or 1
    progress = math.clamp(progress, 0, 1)
    return progress * (node:GetAttribute("Golden") == true and 2 or 1)
end

function farm.processMovement(dt, now, rootPos)
    farm.patternTimer = farm.patternTimer + (dt * farm.patternSpeed)

    -- Anti-Stuck & Real-Time Progress Monitor
    if farm.collisionDetection then
        if now - farm.lastStuckCheckTime >= 0.4 then
            if farm.lastStuckCheckPos then
                local distMovedSq = get2DDistanceSq(rootPos, farm.lastStuckCheckPos)
                if distMovedSq < 1.0 then
                    farm.stuckCounter = farm.stuckCounter + 1
                else
                    farm.stuckCounter = math.max(0, farm.stuckCounter - 1)
                end
            end
            farm.lastStuckCheckPos = rootPos
            farm.lastStuckCheckTime = now

            -- Step 1: Minor stuck (0.8s stationary) -> jump and drop blocked node
            if farm.stuckCounter >= 2 then
                if humanoid then humanoid.Jump = true end
                if farm.currentTargetNode then
                    cache.nodeBlacklist[farm.currentTargetNode] = now + 15
                    farm.currentTargetNode = nil
                    farm.currentNodeStartTime = 0
                end
                farm.nextRandomPos = nil
            end

            -- Step 2: Major stuck (1.2s stationary) -> active unstick escape maneuver
            if farm.stuckCounter >= 3 then
                farm.isUnsticking = true
                farm.unstickEndTime = now + 1.2
                local escapeDir = farm.findClearEscapeDirection(rootPos)
                farm.unstickTargetPos = rootPos + (escapeDir * 12.0)
                farm.stuckCounter = 0
            end
        end

        -- Check if active unsticking period has concluded
        if farm.isUnsticking and now >= farm.unstickEndTime then
            farm.isUnsticking = false
            farm.unstickTargetPos = nil
            farm.stuckCounter = 0
            farm.lastStuckCheckPos = rootPos
        end
    end

    local targetPos

    -- Bait drop to collect (walked over), checked after unsticking and before the pattern
    local bait, baitPos
    if farm.collectBait then
        bait, baitPos = farm.findBait(rootPos, now)
        if bait ~= farm.baitTarget then
            if chomp.debug then chomp.log("bait", { act = bait and "target" or "gone", name = bait and bait.Name or nil, class = bait and bait.ClassName or nil, dist = baitPos and math.sqrt(get2DDistanceSq(rootPos, baitPos)) or nil, held = farm.baitTarget and (now - farm.baitStart) or nil }) end
            farm.baitTarget = bait
            farm.baitStart = now
        elseif bait and now - farm.baitStart > 8 then
            if chomp.debug then chomp.log("bait", { act = "timeout", name = bait.Name }) end
            farm.baitSkip[bait] = now + 30 -- not picked up in time; leave it for a while
            bait, baitPos = nil, nil
            farm.baitTarget = nil
        end
    end

    -- If actively escaping/unsticking, prioritize escape target
    if farm.collisionDetection and farm.isUnsticking and farm.unstickTargetPos then
        targetPos = farm.unstickTargetPos
        if humanoid then humanoid.Jump = true end
    elseif baitPos then
        targetPos = baitPos
        farm.currentTargetNode = nil
        farm.currentNodeStartTime = 0
    elseif farm.pattern == "Guided Zigzag (Nodes)" then
        local ghostX = math.sin(farm.patternTimer * 1.3) * farm.radius
        local ghostZ = math.cos(farm.patternTimer * 1.9) * farm.radius
        local ghostPos = farm.anchorPos + Vector3.new(ghostX, 0, ghostZ)

        local needNewNode = false
        if not farm.currentTargetNode or not farm.currentTargetNode.Parent then
            if now - farm.lastNodeSearchTime >= 0.25 then
                needNewNode = true
            end
        else
            local tPos = cache.getNodePosition(farm.currentTargetNode)
            local distSq = get2DDistanceSq(rootPos, tPos)
            if distSq < 16 then
                if farm.autoChomp and (now - farm.lastRaycastChompTime >= chomp.getInterval()) then
                    farm.processGrassChomp(now, rootPos)
                end
                if not farm.currentTargetNode or (farm.currentNodeStartTime > 0 and (now - farm.currentNodeStartTime > 2.0)) then
                    needNewNode = true
                end
            elseif farm.onlyMatureGrass then
                if not farm.isEdible(farm.currentTargetNode) then
                    cache.nodeBlacklist[farm.currentTargetNode] = now + 5
                    farm.currentTargetNode = nil
                    farm.currentNodeStartTime = 0
                    needNewNode = true
                end
            elseif farm.currentNodeStartTime > 0 and (now - farm.currentNodeStartTime > 4.5) then
                -- Timeout: couldn't reach node within 4.5 seconds
                cache.nodeBlacklist[farm.currentTargetNode] = now + 15
                farm.currentTargetNode = nil
                farm.currentNodeStartTime = 0
                needNewNode = true
            elseif farm.collisionDetection and farm.stuckCounter >= 1 and farm.hasWallBetween(rootPos, tPos) then
                -- Impassable wall blocking the target node while stalled
                cache.nodeBlacklist[farm.currentTargetNode] = now + 15
                farm.currentTargetNode = nil
                farm.currentNodeStartTime = 0
                needNewNode = true
            end
        end

        if needNewNode then
            farm.lastNodeSearchTime = now
            local nearestDistSq = math.huge
            local nearestNode = nil
            local fallbackNode = nil
            local fallbackDistSq = math.huge
            -- Vertical slack: the farm radius is 2D, the spatial query is a sphere
            local grassNodes = cache.grassNear(farm.anchorPos, farm.radius + 30)
            local inRadius, edible, cooled, walled = 0, 0, 0, 0

            for _, node in ipairs(grassNodes) do
                if node.Parent then
                    local nodePos = cache.getNodePosition(node)
                    if get2DDistanceSq(farm.anchorPos, nodePos) <= farm.radiusSq then
                        inRadius += 1
                        if not farm.onlyMatureGrass or farm.isEdible(node) then
                            edible += 1
                            local nodeId = cache.getNodeID(node)
                            if nodeId then
                                -- Prefer Golden / fully grown grass: value 2 counts as half the distance
                                local value = math.max(farm.nodeValue(node), 0.05)
                                local distFromGhostSq = get2DDistanceSq(ghostPos, nodePos) / (value * value)
                                local blacklistedAt = cache.nodeBlacklist[node]
                                if blacklistedAt and now - blacklistedAt <= 10 then
                                    cooled += 1
                                else
                                    if distFromGhostSq < fallbackDistSq then
                                        fallbackDistSq = distFromGhostSq
                                        fallbackNode = node
                                    end

                                    if distFromGhostSq < nearestDistSq then
                                        local isBlocked = false
                                        if farm.collisionDetection then
                                            isBlocked = farm.hasWallBetween(rootPos, nodePos)
                                        end

                                        if isBlocked then
                                            walled += 1
                                        else
                                            nearestDistSq = distFromGhostSq
                                            nearestNode = node
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end

            local chosenNode = nearestNode or (not farm.collisionDetection and fallbackNode)
            if chomp.debug then
                if now - (chomp.lastPickLog or 0) >= 1 then
                    chomp.lastPickLog = now
                    chomp.log("pick", { inRadius = inRadius, edible = edible, cooled = cooled, walled = walled, chosen = chosenNode and cache.getNodeID(chosenNode) or nil, dist = chosenNode and math.sqrt(get2DDistanceSq(rootPos, cache.getNodePosition(chosenNode))) or nil, x = rootPos.X, z = rootPos.Z })
                end
            end
            if chosenNode then
                farm.currentTargetNode = chosenNode
                farm.currentNodeStartTime = now
                cache.nodeBlacklist[chosenNode] = now
                farm.lastNodeSearchTime = 0
            else
                farm.currentTargetNode = nil
                farm.currentNodeStartTime = 0
                if not farm.nextRandomPos or get2DDistanceSq(rootPos, farm.nextRandomPos) < 25 then
                    farm.nextRandomPos = farm.pickWanderPos(rootPos)
                end
            end
        end

        if farm.currentTargetNode and farm.currentTargetNode.Parent then
            targetPos = cache.getNodePosition(farm.currentTargetNode)
        else
            targetPos = farm.nextRandomPos
        end

    elseif farm.pattern == "Circle" then
        local currentRadius = farm.radius * math.abs(math.sin(farm.patternTimer * 0.2))
        local angle = farm.patternTimer * 1.5
        targetPos = farm.anchorPos + Vector3.new(math.cos(angle) * currentRadius, 0, math.sin(angle) * currentRadius)

    elseif farm.pattern == "Square" then
        targetPos = farm.anchorPos + Vector3.new(math.sin(farm.patternTimer * 1.8) * farm.radius, 0, math.cos(farm.patternTimer * 0.2) * farm.radius)

    elseif farm.pattern == "Zigzag" then
        targetPos = farm.anchorPos + Vector3.new(math.sin(farm.patternTimer * 1.3) * farm.radius, 0, math.cos(farm.patternTimer * 1.9) * farm.radius)

    elseif farm.pattern == "Random" then
        if not farm.nextRandomPos or get2DDistanceSq(rootPos, farm.nextRandomPos) < 25 then
            farm.nextRandomPos = farm.pickWanderPos(rootPos)
        end
        targetPos = farm.nextRandomPos
    end

    if targetPos and (now - farm.lastMoveTime > 0.05) then
        -- Forward obstacle check & dynamic wall deflection
        if farm.collisionDetection and not farm.isUnsticking then
            local moveVec = targetPos - rootPos
            local moveDist = Vector3.new(moveVec.X, 0, moveVec.Z).Magnitude
            if moveDist > 1.5 then
                local moveDir = Vector3.new(moveVec.X, 0, moveVec.Z).Unit
                local adjustedPos, shouldJump = farm.checkForwardWall(rootPos, moveDir, math.min(moveDist, 5.0))
                if shouldJump and humanoid then
                    humanoid.Jump = true
                end
                if adjustedPos then
                    targetPos = adjustedPos
                end
            end
        end

        local offX = targetPos.X - farm.anchorPos.X
        local offZ = targetPos.Z - farm.anchorPos.Z
        local distSq = offX * offX + offZ * offZ
        if distSq > farm.radiusSq then
            local scale = farm.radius / math.sqrt(distSq)
            targetPos = Vector3.new(farm.anchorPos.X + offX * scale, targetPos.Y, farm.anchorPos.Z + offZ * scale)
        end

        humanoid:MoveTo(targetPos)
        farm.lastMoveTime = now
    end
end

