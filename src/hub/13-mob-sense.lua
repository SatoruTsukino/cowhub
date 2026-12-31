local isPositionNearThreatMob
do
    local function isOreAvailable(targetPart, model, checkYield)
        if not targetPart or not targetPart.Parent then return false end
        if model and not model.Parent then return false end

        local attr = targetPart:GetAttribute("Available")
        if attr == nil then
            attr = targetPart:GetAttribute("available")
        end
        if attr == nil and model then
            attr = model:GetAttribute("Available")
            if attr == nil then
                attr = model:GetAttribute("available")
            end
        end

        if attr ~= nil then
            if not (attr == true or attr == "true" or attr == 1) then
                return false
            end
        end

        if checkYield then
            local yieldVal, hasYield = manatite.getGrazeTargetYield(targetPart, model)
            if hasYield and yieldVal <= 0 then
                return false
            end
        end

        return true
    end

    function manatite.isAvailable(target, model)
        return isOreAvailable(target, model, true)
    end

    function manatite.getPayload(modelName)
        local cached = manatite.payloadCache[modelName]
        if cached then return cached end

        local payload
        if string.find(modelName, "^Manatite_SeaMaze_") then
            payload = modelName
        else
            local suffix = string.match(modelName, "^Manatite_(.+)$")
            if suffix then
                payload = "Manatite_SeaMaze_" .. suffix
            else
                local tag = string.match(modelName, "^Manatite[_-]?(.*)$")
                if tag and tag ~= "" then
                    payload = "Manatite_SeaMaze_" .. tag
                else
                    payload = "Manatite_SeaMaze_" .. modelName
                end
            end
        end

        manatite.payloadCache[modelName] = payload
        return payload
    end

    local function cleanupOreBlacklist(oreState, now)
        if now - oreState.lastBlacklistCleanup > 10 then
            oreState.lastBlacklistCleanup = now
            for model, timestamp in pairs(oreState.blacklist) do
                if not model or not model.Parent or (now - timestamp > 20) then
                    oreState.blacklist[model] = nil
                end
            end
        end
    end

    function manatite.cleanupBlacklist(now)
        cleanupOreBlacklist(manatite, now)
    end

    function isPositionNearThreatMob(pos, distSq)
        if not pos then return false end
        distSq = distSq or (dodge.manatiteThreatRadiusSq or 225)
        for _, mob in ipairs(cache.activeAuraMobs) do
            if mob.Parent and dodge.isMobAlive(mob) then
                local mobPos = dodge.getMobAttackOrigin(mob)
                if mobPos and get3DDistanceSq(pos, mobPos) <= distSq then
                    return true
                end
            end
        end
        return false
    end

    manatite.isPositionNearMob = isPositionNearThreatMob

    local function findNextOreCandidate(oreState, getTargetFn, checkYield, searchOrigin, avoidMobs)
        local models = oreState.getModels()
        if not models or #models == 0 then return nil, nil end

        local now = os.clock()
        local origin = searchOrigin or getRootPos(root) or Vector3.zero
        local requireSafe = (avoidMobs == true) or (avoidMobs == nil and dodge.retreatOnThreat)

        local safeCandidates = {}
        local allCandidates = {}

        for _, model in ipairs(models) do
            if model.Parent then
                local blacklistedAt = oreState.blacklist[model]
                if not blacklistedAt or (now - blacklistedAt > 20) then
                    local target = getTargetFn(model)
                    if target and oreState.isAvailable(target, model) then
                        local isNear = isPositionNearThreatMob(target.Position, dodge.manatiteThreatRadiusSq or 225)
                        local item = {
                            model = model,
                            target = target,
                            isNearMob = isNear,
                            distSq = get3DDistanceSq(origin, target.Position),
                            yield = (checkYield and oreState.order == "Largest Crystal Yield") and oreState.getGrazeTargetYield(target, model) or 0
                        }
                        table.insert(allCandidates, item)
                        if not isNear then
                            table.insert(safeCandidates, item)
                        end
                    end
                end
            end
        end

        local pool = (requireSafe and #safeCandidates > 0) and safeCandidates or allCandidates
        if #pool == 0 then return nil, nil end

        if oreState.order == "Alphabetical (A-Z)" then
            table.sort(pool, function(a, b) return a.model.Name < b.model.Name end)
            return pool[1].model, pool[1].target
        elseif checkYield and oreState.order == "Largest Crystal Yield" then
            table.sort(pool, function(a, b)
                if a.yield ~= b.yield then return a.yield > b.yield end
                if a.distSq ~= b.distSq then return a.distSq < b.distSq end
                return a.model.Name < b.model.Name
            end)
            return pool[1].model, pool[1].target
        else
            table.sort(pool, function(a, b)
                return a.distSq < b.distSq
            end)
            return pool[1].model, pool[1].target
        end
    end

    function manatite.findNext(searchOrigin, avoidMobs)
        return findNextOreCandidate(manatite, manatite.getGrazeTarget, true, searchOrigin, avoidMobs)
    end

    local function teleportToOreNode(oreState, targetPart, model)
        if not root or not char or not targetPart or not targetPart.Parent then return end

        local targetPos = targetPart.Position + Vector3.new(0, oreState.heightOffset, 0)
        local modelPos = model and model:GetPivot().Position or targetPart.Position
        local lookDir = Vector3.new(modelPos.X - targetPos.X, 0, modelPos.Z - targetPos.Z)
        local targetCFrame = (lookDir.Magnitude > 0.5) and CFrame.lookAt(targetPos, targetPos + lookDir.Unit) or CFrame.new(targetPos)

        char:PivotTo(targetCFrame)
        root.CFrame = targetCFrame
        hub.ground.heldAt = os.clock()
        stopCharacterVelocity()

        for _, part in ipairs(charBaseParts) do
            part.AssemblyLinearVelocity = Vector3.zero
            part.AssemblyAngularVelocity = Vector3.zero
        end

        if humanoid then
            humanoid:Move(Vector3.zero, false)
        end
    end

    function manatite.teleport(grazeTarget, model)
        teleportToOreNode(manatite, grazeTarget, model)
    end

    local function retreatOreNode(oreState, isMithril, title, content, now, rootPos)
        local currentModel = oreState.model
        if currentModel then
            oreState.blacklist[currentModel] = now
        end

        oreState.model = nil
        if isMithril then
            oreState.orePart = nil
        else
            oreState.target = nil
        end
        oreState.payload = nil

        if root then
            pcall(function() root.Anchored = false end)
        end

        local nextModel, nextPart = oreState.findNext(rootPos or getRootPos(root), true)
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
            oreState.lastSearchTime = now

            if dodge.notifyOnDodge and Window and Window.Notify then
                Window:Notify({
                    Title = title,
                    Content = content,
                    Duration = 2,
                })
            end
            return true
        end
        return false
    end

    function manatite.retreatToSafeCrystal(now, rootPos)
        return retreatOreNode(manatite, false, "Manatite Retreat", "Spiders nearby! Relocated to a safe crystal.", now, rootPos)
    end

    -- Mithril Ore Farm Helpers (Crystal Geode Ores)
    function mithril.getFolder()
        if mithril.cachedFolder and mithril.cachedFolder.Parent then
            return mithril.cachedFolder
        end

        -- 1. Direct path: resources.CrystalGeodeOres (O(1))
        local res = getResourcesFolder()
        if res then
            local geode = res:FindFirstChild("CrystalGeodeOres")
            if geode then
                mithril.cachedFolder = geode
                return geode
            end
        end

        -- 2. Direct path via CowWorld (O(1))
        local cowWorld = cache.cowWorldRef
        if not cowWorld or not cowWorld.Parent then
            cowWorld = workspace:FindFirstChild("CowWorld")
            cache.cowWorldRef = cowWorld
        end
        if cowWorld then
            local rafting = cowWorld:FindFirstChild("FjordRafting")
            if rafting then
                local geode = rafting:FindFirstChild("CrystalGeodeOres")
                if geode then
                    mithril.cachedFolder = geode
                    return geode
                end
            end
            local directGeode = cowWorld:FindFirstChild("CrystalGeodeOres")
            if directGeode then
                mithril.cachedFolder = directGeode
                return directGeode
            end
        end

        local topGeode = workspace:FindFirstChild("CrystalGeodeOres")
        if topGeode then
            mithril.cachedFolder = topGeode
            return topGeode
        end

        -- 3. Throttled deep search (at most once every 2.0s to avoid frame freezing)
        local now = os.clock()
        if not mithril.lastFolderSearch or (now - mithril.lastFolderSearch >= 2.0) then
            mithril.lastFolderSearch = now
            if res then
                local geode = res:FindFirstChild("CrystalGeodeOres", true)
                if geode then
                    mithril.cachedFolder = geode
                    return geode
                end
            end
            if cowWorld then
                local rafting = cowWorld:FindFirstChild("FjordRafting", true)
                if rafting then
                    local geode = rafting:FindFirstChild("CrystalGeodeOres", true)
                    if geode then
                        mithril.cachedFolder = geode
                        return geode
                    end
                end
                local directGeode = cowWorld:FindFirstChild("CrystalGeodeOres", true)
                if directGeode then
                    mithril.cachedFolder = directGeode
                    return directGeode
                end
            end
            local geode = workspace:FindFirstChild("CrystalGeodeOres", true)
            if geode then
                mithril.cachedFolder = geode
                return geode
            end
        end

        return nil
    end

    function mithril.getModels()
        local now = os.clock()
        local folder = mithril.getFolder()
        if folder and (now - mithril.lastCacheTime > 2 or #mithril.cachedModels == 0) then
            mithril.lastCacheTime = now
            local rawChildren = folder:GetChildren()
            local list = {}
            for _, child in ipairs(rawChildren) do
                if string.find(string.lower(child.Name), "mithril") then
                    table.insert(list, child)
                end
            end
            if #list == 0 and #rawChildren > 0 then
                mithril.cachedModels = rawChildren
            else
                mithril.cachedModels = list
            end
        end
        return mithril.cachedModels
    end

    function mithril.getOrePart(model)
        if not model or not model.Parent then return nil end
        local ore = model:FindFirstChild("Ore")
        if ore and ore:IsA("BasePart") then
            return ore
        end
        local recursiveOre = model:FindFirstChild("Ore", true)
        if recursiveOre and recursiveOre:IsA("BasePart") then
            return recursiveOre
        end
        if model:IsA("BasePart") then
            return model
        end
        return model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart")
    end

    function mithril.isAvailable(orePart, model)
        return isOreAvailable(orePart, model, false)
    end

    function mithril.getPayload(modelName)
        local cached = mithril.payloadCache[modelName]
        if cached then return cached end

        local payload
        if string.find(modelName, "^Cavern_Ore_") then
            payload = modelName
        else
            local oreType, id = string.match(modelName, "^(MithrilOre)_?(%d+)$")
            if oreType and id then
                payload = "Cavern_Ore_" .. oreType .. "_" .. id
            else
                local prefix, numId = string.match(modelName, "^(.-)(%d+)$")
                if prefix and numId and prefix ~= "" then
                    prefix = string.gsub(prefix, "_$", "")
                    payload = "Cavern_Ore_" .. prefix .. "_" .. numId
                else
                    payload = "Cavern_Ore_" .. modelName
                end
            end
        end

        mithril.payloadCache[modelName] = payload
        return payload
    end

    function mithril.cleanupBlacklist(now)
        cleanupOreBlacklist(mithril, now)
    end

    mithril.isPositionNearMob = isPositionNearThreatMob

    function mithril.findNext(searchOrigin, avoidMobs)
        return findNextOreCandidate(mithril, mithril.getOrePart, false, searchOrigin, avoidMobs)
    end

    function mithril.retreatToSafeOre(now, rootPos)
        return retreatOreNode(mithril, true, "Mithril Retreat", "Spiders nearby! Relocated to safe ore.", now, rootPos)
    end

    function mithril.teleport(orePart, model)
        teleportToOreNode(mithril, orePart, model)
    end
end

-- Gets the cached attacking part (Head for snakes, CavernBodyVisual for spiders)
function dodge.getMobAttackOriginPart(mob)
    if not mob or not mob.Parent then
        cache.mobAttackOriginPart[mob] = nil
        return nil
    end
    local cached = cache.mobAttackOriginPart[mob]
    if cached and cached.Parent and cached:IsDescendantOf(mob) then
        return cached
    end

    local head = mob:FindFirstChild("Head")
    if head and head:IsA("BasePart") then
        cache.mobAttackOriginPart[mob] = head
        return head
    end

    local visual = mob:FindFirstChild("CavernBodyVisual")
    if visual then
        if visual:IsA("BasePart") then
            cache.mobAttackOriginPart[mob] = visual
            return visual
        elseif visual:IsA("Model") then
            local primary = visual.PrimaryPart or visual:FindFirstChildWhichIsA("BasePart")
            if primary then
                cache.mobAttackOriginPart[mob] = primary
                return primary
            end
        end
    end

    if mob:IsA("BasePart") then
        cache.mobAttackOriginPart[mob] = mob
        return mob
    elseif mob:IsA("Model") then
        local primary = mob.PrimaryPart or mob:FindFirstChildWhichIsA("BasePart")
        if primary then
            cache.mobAttackOriginPart[mob] = primary
            return primary
        end
    end

    return nil
end

function dodge.getMobAttackOrigin(mob)
    local part = dodge.getMobAttackOriginPart(mob)
    if part then
        return part.Position
    end
    if mob:IsA("Model") then
        return mob:GetPivot().Position
    end
    return mob.Position
end

-- Checks if there is an unobstructed line of sight (no walls, terrain, or solid geometry) between origin and mob
function dodge.hasLineOfSight(origin, mobPos, mob)
    if not origin or not mobPos or not mob then return false end

    local dir = mobPos - origin
    local dist = dir.Magnitude
    if dist < 0.5 then return true end

    local hit = workspace:Raycast(origin, dir, raycastParams)
    if not hit then
        return true
    end

    if hit.Instance and hit.Instance:IsDescendantOf(mob) then
        return true
    end

    -- If the hit part is non-collidable and translucent/transparent (e.g. grass, aura effects, zone triggers)
    -- cast a second ray from beyond the hit part
    if hit.Instance and not hit.Instance.CanCollide and (hit.Instance.Transparency > 0.4 or not hit.Instance.CastShadow) then
        local hitPos = hit.Position + (dir.Unit * 0.1)
        local remainingDir = mobPos - hitPos
        if remainingDir.Magnitude > 0.2 then
            local nextHit = workspace:Raycast(hitPos, remainingDir, raycastParams)
            if not nextHit or (nextHit.Instance and nextHit.Instance:IsDescendantOf(mob)) then
                return true
            end
        end
    end

    return false
end

-- Validates whether a mob is physically alive (O(1) checks, zero GetDescendants)
function dodge.isMobAlive(mob)
    if not mob or not mob.Parent then
        cache.mobHumanoid[mob] = nil
        return false
    end
    -- Raid mob = the actor's invisible PrimaryPart; life is its Health attribute
    if fieldraid.isRaidMob(mob) then
        return fieldraid.mobAlive(mob)
    end

    -- Check Humanoid health if mob is rigged with a humanoid
    local hum = cache.mobHumanoid[mob]
    if hum == nil then
        hum = mob:FindFirstChildWhichIsA("Humanoid") or false
        cache.mobHumanoid[mob] = hum
    end
    if hum and hum.Parent and hum.Health <= 0 then
        return false
    end

    -- Check death attributes
    if mob:GetAttribute("Dead") == true or mob:GetAttribute("Alive") == false then
        return false
    end
    if mob:FindFirstChild("Dead") then
        return false
    end

    -- Check transparency: check attack part or primary part (eliminates GetDescendants)
    local checkPart = dodge.getMobAttackOriginPart(mob)
    if checkPart and checkPart.Parent and checkPart.Transparency < 0.9 then
        return true
    end

    local visual = mob:FindFirstChild("CavernBodyVisual")
    if visual then
        if visual:IsA("BasePart") and visual.Transparency < 0.9 then
            return true
        elseif visual:IsA("Model") then
            for _, p in ipairs(visual:GetChildren()) do
                if p:IsA("BasePart") and p.Transparency < 0.9 then
                    return true
                end
            end
        end
    end

    if mob:IsA("BasePart") then
        return mob.Transparency < 0.9
    elseif mob:IsA("Model") then
        local primary = mob.PrimaryPart
        if primary and primary.Transparency < 0.9 then
            return true
        end
        for _, part in ipairs(mob:GetChildren()) do
            if part:IsA("BasePart") and part.Transparency < 0.9 then
                return true
            end
        end
    end

    return false
end

-- Finds CavernAttackWarning with weak caching and 0.5s throttled retries
function dodge.findAttackWarning(mob)
    if not mob or not mob.Parent then
        cache.mobWarning[mob] = nil
        cache.mobWarningCheckTime[mob] = nil
        return nil
    end

    local cached = cache.mobWarning[mob]
    if cached then
        if cached.Parent and cached:IsDescendantOf(mob) then
            return cached
        else
            cache.mobWarning[mob] = nil
        end
    end

    local now = os.clock()
    local lastCheck = cache.mobWarningCheckTime[mob]
    if lastCheck and (now - lastCheck < 0.5) then
        return nil
    end
    cache.mobWarningCheckTime[mob] = now

    -- Fast path for snakes: Head.CavernAttackWarning
    local head = mob:FindFirstChild("Head")
    if head then
        local w = head:FindFirstChild("CavernAttackWarning")
        if w then
            cache.mobWarning[mob] = w
            return w
        end
    end

    -- Fast path for spiders: CavernBodyVisual.CavernAttackWarning
    local visual = mob:FindFirstChild("CavernBodyVisual")
    if visual then
        local w = visual:FindFirstChild("CavernAttackWarning")
        if w then
            cache.mobWarning[mob] = w
            return w
        end
    end

    -- Direct child check strictly for CavernAttackWarning
    local direct = mob:FindFirstChild("CavernAttackWarning")
    if direct then
        cache.mobWarning[mob] = direct
        return direct
    end

    -- Recursive search strictly for CavernAttackWarning
    local recursive = mob:FindFirstChild("CavernAttackWarning", true)
    if recursive then
        cache.mobWarning[mob] = recursive
        return recursive
    end

    return nil
end

-- Checks if CavernAttackWarning (BillboardGui) is actively enabled via its "Enabled" attribute
function dodge.isWarningActive(warning, mob)
    if not warning or not warning.Parent then return false end

    -- Must be strictly named CavernAttackWarning (prevents any false positives)
    if warning.Name ~= "CavernAttackWarning" and not string.find(warning.Name, "AttackWarning", 1, true) then
        return false
    end

    -- 1. Check the "Enabled" attribute directly on CavernAttackWarning (Primary)
    local attr = warning:GetAttribute("Enabled")
    if attr == nil then
        attr = warning:GetAttribute("enabled")
    end
    if attr ~= nil then
        return attr == true
    end

    -- 2. Check the "Enabled" attribute on the mob or parent part
    if mob then
        local mobAttr = mob:GetAttribute("Enabled") or mob:GetAttribute("enabled")
        if mobAttr ~= nil then
            return mobAttr == true
        end
    end

    if warning.Parent then
        local parentAttr = warning.Parent:GetAttribute("Enabled") or warning.Parent:GetAttribute("enabled")
        if parentAttr ~= nil then
            return parentAttr == true
        end
    end

    -- 3. Fallback: Check BillboardGui.Enabled property
    if warning:IsA("BillboardGui") then
        return warning.Enabled == true
    end

    return false
end

-- Reads current hearts/health attribute from LocalPlayer, Character, or Humanoid
function dodge.getLocalPlayerHearts()
    if plr then
        for _, attr in ipairs({"Hearts", "hearts", "Heart", "heart", "Health", "health"}) do
            local val = plr:GetAttribute(attr)
            if typeof(val) == "number" then return val, attr end
        end
    end
    if char then
        for _, attr in ipairs({"Hearts", "hearts", "Heart", "heart", "Health", "health"}) do
            local val = char:GetAttribute(attr)
            if typeof(val) == "number" then return val, attr end
        end
    end
    if humanoid and typeof(humanoid.Health) == "number" then
        return humanoid.Health, "HumanoidHealth"
    end
    return nil, nil
end

-- Reads max/normal hearts attribute from LocalPlayer, Character, or Humanoid
function dodge.getLocalPlayerMaxHearts()
    if plr then
        for _, attr in ipairs({"MaxHearts", "maxHearts", "NormalHearts", "normalHearts", "MaxHealth", "maxHealth"}) do
            local val = plr:GetAttribute(attr)
            if typeof(val) == "number" then return val end
        end
    end
    if char then
        for _, attr in ipairs({"MaxHearts", "maxHearts", "NormalHearts", "normalHearts", "MaxHealth", "maxHealth"}) do
            local val = char:GetAttribute(attr)
            if typeof(val) == "number" then return val end
        end
    end
    if humanoid and typeof(humanoid.MaxHealth) == "number" and humanoid.MaxHealth > 0 then
        return humanoid.MaxHealth
    end
    return nil
end

-- Reads current armor attribute or value from LocalPlayer or Character
function dodge.getLocalPlayerArmor()
    if plr then
        for _, attr in ipairs({"Armor", "armor", "Shield", "shield", "ArmorHealth", "armorHealth", "CurrentArmor", "currentArmor"}) do
            local val = plr:GetAttribute(attr)
            if typeof(val) == "number" then return val, attr end
        end
        for _, name in ipairs({"Armor", "armor", "Shield", "shield"}) do
            local obj = plr:FindFirstChild(name)
            if obj and obj:IsA("ValueBase") and typeof(obj.Value) == "number" then
                return obj.Value, name
            end
        end
    end
    if char then
        for _, attr in ipairs({"Armor", "armor", "Shield", "shield", "ArmorHealth", "armorHealth", "CurrentArmor", "currentArmor"}) do
            local val = char:GetAttribute(attr)
            if typeof(val) == "number" then return val, attr end
        end
        for _, name in ipairs({"Armor", "armor", "Shield", "shield"}) do
            local obj = char:FindFirstChild(name)
            if obj and obj:IsA("ValueBase") and typeof(obj.Value) == "number" then
                return obj.Value, name
            end
        end
    end
    return nil, nil
end

-- Reads max/normal armor attribute from LocalPlayer or Character
function dodge.getLocalPlayerMaxArmor()
    if plr then
        for _, attr in ipairs({"MaxArmor", "maxArmor", "NormalArmor", "normalArmor", "MaxShield", "maxShield"}) do
            local val = plr:GetAttribute(attr)
            if typeof(val) == "number" then return val end
        end
        for _, name in ipairs({"MaxArmor", "maxArmor", "NormalArmor", "normalArmor", "MaxShield", "maxShield"}) do
            local obj = plr:FindFirstChild(name)
            if obj and obj:IsA("ValueBase") and typeof(obj.Value) == "number" then
                return obj.Value
            end
        end
    end
    if char then
        for _, attr in ipairs({"MaxArmor", "maxArmor", "NormalArmor", "normalArmor", "MaxShield", "maxShield"}) do
            local val = char:GetAttribute(attr)
            if typeof(val) == "number" then return val end
        end
        for _, name in ipairs({"MaxArmor", "maxArmor", "NormalArmor", "normalArmor", "MaxShield", "maxShield"}) do
            local obj = char:FindFirstChild(name)
            if obj and obj:IsA("ValueBase") and typeof(obj.Value) == "number" then
                return obj.Value
            end
        end
    end
    return nil
end

-- Calculates an unobstructed, safe surface retreat position avoiding walls, rocks, and cave ceilings
function dodge.findSafeDodgePosition(originPos, preCFrame, away2D, maxDist, preferredAngle, attackingMob)
    if not originPos or not preCFrame or not away2D then return nil, 0, nil end

    local filterList = {char}
    if attackingMob and attackingMob.Parent then
        table.insert(filterList, attackingMob)
    end

    local dodgeRayParams = RaycastParams.new()
    dodgeRayParams.FilterType = Enum.RaycastFilterType.Exclude
    dodgeRayParams.FilterDescendantsInstances = filterList

    -- Sample current floor height to preserve relative humanoid root elevation
    local groundSample = workspace:Raycast(originPos + Vector3.new(0, 1, 0), Vector3.new(0, -6, 0), dodgeRayParams)
    local rootHeightOffset = groundSample and (originPos.Y - groundSample.Position.Y) or 2.8
    if rootHeightOffset < 1.0 or rootHeightOffset > 5.0 then
        rootHeightOffset = 2.8
    end

    local rayOrigin = originPos + Vector3.new(0, 0.5, 0)

    -- Build candidate escape angles (preferred angle first, then radial spread up to 135 deg)
    local candidateAngles = {}
    if preferredAngle and preferredAngle > 0 then
        table.insert(candidateAngles, preferredAngle)
        table.insert(candidateAngles, -preferredAngle)
    end

    for _, ang in ipairs({0, 30, -30, 45, -45, 60, -60, 75, -75, 90, -90, 115, -115, 135, -135}) do
        if not preferredAngle or preferredAngle <= 0 or (math.abs(ang - preferredAngle) > 0.01 and math.abs(ang + preferredAngle) > 0.01) then
            table.insert(candidateAngles, ang)
        end
    end

    local bestCandidate = nil
    local bestScore = -math.huge

    for _, angle in ipairs(candidateAngles) do
        local rad = math.rad(angle)
        local cosA = math.cos(rad)
        local sinA = math.sin(rad)
        local candDir = Vector3.new(away2D.X * cosA - away2D.Z * sinA, 0, away2D.X * sinA + away2D.Z * cosA)

        if candDir.Magnitude > 0.01 then
            candDir = candDir.Unit

            -- 1. Horizontal obstacle & wall clearance check (with stepped distances for narrow caves)
            local wallHit = workspace:Raycast(rayOrigin, candDir * maxDist, dodgeRayParams)
            local clearDist
            if wallHit then
                clearDist = wallHit.Distance - 1.5
            else
                clearDist = maxDist
            end

            -- Require at least 2.0 studs of clear travel to permit cave nooks and corridors
            if clearDist >= 2.0 then
                local testDest = originPos + (candDir * clearDist)

                -- 2. Destination floor check (cast down from +2 studs to prevent clipping cave ceilings)
                local floorHit = workspace:Raycast(testDest + Vector3.new(0, 2.0, 0), Vector3.new(0, -10, 0), dodgeRayParams)
                if floorHit and floorHit.Material ~= Enum.Material.Water then -- the river carries the cow off and kills it
                    local destRootY = floorHit.Position.Y + rootHeightOffset

                    -- Discard extreme vertical drops or mountain climbs (> 8 studs)
                    if math.abs(destRootY - originPos.Y) <= 8.0 then
                        local finalRootPos = Vector3.new(testDest.X, destRootY, testDest.Z)

                        -- 3. Ceiling headroom verification (require 2.5 studs clearance for low cave ceilings)
                        local ceilHit = workspace:Raycast(finalRootPos, Vector3.new(0, 2.5, 0), dodgeRayParams)
                        if not ceilHit then
                            -- 4. Line of sight check from current position to destination
                            local pathVec = (finalRootPos + Vector3.new(0, 0.5, 0)) - rayOrigin
                            local pathHit = workspace:Raycast(rayOrigin, pathVec, dodgeRayParams)
                            if not pathHit or pathHit.Distance >= (pathVec.Magnitude - 1.5) then
                                -- 5. Score candidate: prioritize travel distance and alignment away from threat
                                local dot = candDir:Dot(away2D)
                                local score = clearDist * (1.0 + math.max(0, dot))
                                if preferredAngle and preferredAngle > 0 and (math.abs(angle - preferredAngle) < 0.01 or math.abs(angle + preferredAngle) < 0.01) then
                                    score = score * 1.15
                                end

                                if score > bestScore then
                                    bestScore = score
                                    bestCandidate = {
                                        cframe = CFrame.new(finalRootPos) * preCFrame.Rotation,
                                        distance = clearDist,
                                        direction = candDir,
                                    }
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    if bestCandidate then
        return bestCandidate.cframe, bestCandidate.distance, bestCandidate.direction
    end

    return nil, 0, nil
end

