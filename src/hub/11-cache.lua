-- ==========================
-- BOT CHECK PAUSE (game human-check active -> halt all farm actions)
-- ==========================
do
    local function refreshBotCheck()
        local active = plr:GetAttribute("CowBotCheckActive") == true or plr:GetAttribute("CowBotQuarantined") == true
        if active == farm.botCheckActive then return end
        farm.botCheckActive = active
        if active then chomp.release() end
        chomp.log("botcheck", { active = active })
        safeNotify({
            Title = active and "Bot Check Active" or "Bot Check Cleared",
            Content = active and "Autofarm paused until the human check is completed." or "Autofarm resumed.",
            Duration = active and 10 or 4,
        })
    end
    table.insert(scriptConnections, plr:GetAttributeChangedSignal("CowBotCheckActive"):Connect(refreshBotCheck))
    table.insert(scriptConnections, plr:GetAttributeChangedSignal("CowBotQuarantined"):Connect(refreshBotCheck))
    refreshBotCheck()
end

-- ==========================
-- HIGH-PERFORMANCE MATH HELPERS
-- ==========================
-- 2D Euclidean Distance (Zero Vector3 heap allocation)
local function get2DDistance(p1, p2)
    local dx = p1.X - p2.X
    local dz = p1.Z - p2.Z
    return math.sqrt(dx * dx + dz * dz)
end

-- Squared 2D Distance (Zero allocations, avoids math.sqrt)
local function get2DDistanceSq(p1, p2)
    local dx = p1.X - p2.X
    local dz = p1.Z - p2.Z
    return dx * dx + dz * dz
end

-- Squared 3D Distance (Zero allocations, avoids math.sqrt)
local function get3DDistanceSq(p1, p2)
    local dx = p1.X - p2.X
    local dy = p1.Y - p2.Y
    local dz = p1.Z - p2.Z
    return dx * dx + dy * dy + dz * dz
end

-- ==========================
-- CACHE & STRING MEMOIZATIONS
-- ==========================



local function getResourcesFolder()
    if not cache.cowWorldRef or not cache.cowWorldRef.Parent then
        cache.cowWorldRef = workspace:FindFirstChild("CowWorld")
    end
    local rafting = cache.cowWorldRef and cache.cowWorldRef:FindFirstChild("FjordRafting")
    return rafting and rafting:FindFirstChild("Resources")
end

-- Read live: the grass renderer pools visuals and moves them to other nodes, so a cached position goes stale.
-- RestCFrame is where the node sits (the game's targeting uses it); the part itself animates.
function cache.getNodePosition(node)
    local rest = node:GetAttribute("RestCFrame")
    if typeof(rest) == "CFrame" then return rest.Position end
    return node:IsA("Model") and node:GetPivot().Position or node.Position
end

-- Grass visuals within radius of pos (direct children of the grass folder), from the engine's
-- spatial index, as InputController:_findTarget does. Scanning the whole folder (up to 6000 visuals,
-- each with live attribute reads) every tick caused frame hitches.
local grassOverlap = OverlapParams.new()
grassOverlap.FilterType = Enum.RaycastFilterType.Include
local grassOverlapFolder = nil
function cache.grassNear(pos, radius)
    cache.getGrassNodes() -- keeps cache.grassFolder resolved
    local folder = cache.grassFolder
    if not folder then return {} end
    if grassOverlapFolder ~= folder then
        grassOverlapFolder = folder
        grassOverlap.FilterDescendantsInstances = { folder }
    end
    local out = {}
    for _, part in ipairs(workspace:GetPartBoundsInRadius(pos, radius, grassOverlap)) do
        if part.Parent == folder then table.insert(out, part) end
    end
    return out
end

function cache.getGrassNodes()
    local now = os.clock()
    if not cache.grassFolder or not cache.grassFolder.Parent then
        cache.grassFolder = findGrassFolder()
        updateWallRaycastFilter()
    end
    if cache.grassFolder and (now - cache.lastGrassTime > 4 or #cache.grassNodes == 0) then
        cache.lastGrassTime = now
        if cache.grassFolder:GetAttribute("CowClientGrassRenderer") ~= true then
            local folder = findGrassFolder()
            if folder ~= cache.grassFolder then
                cache.grassFolder = folder
                table.clear(cache.nodeIDs)
                updateWallRaycastFilter()
            end
        end
        -- Only node visuals: the folder also holds non-node children (e.g. the CroppedGrass folder)
        local nodes = {}
        for _, child in ipairs(cache.grassFolder:GetChildren()) do
            if child:IsA("BasePart") or child:IsA("Model") then table.insert(nodes, child) end
        end
        cache.grassNodes = nodes
    end
    return cache.grassNodes
end

function cache.getFishingSpotsFolder()
    if fishingSpotsFolder and fishingSpotsFolder.Parent then return fishingSpotsFolder end
    fishingSpotsFolder = workspace:FindFirstChild("Fishing Spots") or workspace:FindFirstChild("FishingSpots")
    if not fishingSpotsFolder and cache.cowWorldRef and cache.cowWorldRef.Parent then
        fishingSpotsFolder = cache.cowWorldRef:FindFirstChild("Fishing Spots", true) or cache.cowWorldRef:FindFirstChild("FishingSpots", true)
    end
    return fishingSpotsFolder
end

function cache.getFishingSpots()
    local now = os.clock()
    if now - cache.lastFishingSpotsTime > 5 or #cache.fishingSpots == 0 then
        cache.lastFishingSpotsTime = now
        local folder = cache.getFishingSpotsFolder()
        if folder then
            table.clear(cache.fishingSpots)
            for _, spot in ipairs(folder:GetChildren()) do
                if (spot:IsA("BasePart") or spot:IsA("Model")) and spot.Parent then
                    table.insert(cache.fishingSpots, spot)
                end
            end
        end
    end
    return cache.fishingSpots
end

function cache.getSpotPosition(spot)
    if not spot or not spot.Parent then
        cache.fishingSpotPos[spot] = nil
        return nil
    end
    local pos = cache.fishingSpotPos[spot]
    if pos then return pos end
    pos = spot:IsA("Model") and spot:GetPivot().Position or (spot:IsA("BasePart") and spot.Position)
    if pos then
        cache.fishingSpotPos[spot] = pos
    end
    return pos
end

do
    local function isValidGrassNodeID(id)
        if type(id) ~= "string" or id == "" then return false end
        if string.find(id, "Floor", 1, true) then return false end
        return string.match(id, ".*Grass.*_[np%-]?%d+$") ~= nil
    end
    cache.isValidNodeID = isValidGrassNodeID

    function cache.resolveGrassNode(inst)
        if not inst then return nil end
        local folder = cache.grassFolder or findGrassFolder()
        if not folder or inst == folder then return nil end

        -- Must strictly be within the CowVirtualGrass folder
        if not inst:IsDescendantOf(folder) then
            return nil
        end

        local curr = inst
        while curr and curr.Parent and curr.Parent ~= folder do
            curr = curr.Parent
        end
        if not curr or curr.Parent ~= folder then
            return nil
        end

        local nodeId = cache.getNodeID(curr)
        if nodeId and isValidGrassNodeID(nodeId) then
            return curr
        end

        return nil
    end

    function cache.getNodeID(node)
        if not node or not node.Parent then return nil end
        -- Pooled visuals are renamed GrassVisual_<id> on reuse, so a cached ID is valid only while the name matches
        local name = node.Name
        local cached = cache.nodeIDs[node]
        if cached ~= nil and cached.name == name then return cached.id or nil end

        -- Must be strictly in CowVirtualGrass
        local folder = cache.grassFolder or findGrassFolder()
        if folder and not node:IsDescendantOf(folder) then
            cache.nodeIDs[node] = { name = name, id = false }
            return nil
        end

        local attrId = node:GetAttribute("nodeID")
        if attrId == nil then attrId = node:GetAttribute("NodeID") end
        if attrId == nil then attrId = node:GetAttribute("nodeId") end
        if attrId == nil then attrId = node:GetAttribute("NodeId") end

        if attrId == nil and node.Parent and node.Parent ~= folder and node.Parent ~= workspace then
            attrId = node.Parent:GetAttribute("nodeID")
            if attrId == nil then attrId = node.Parent:GetAttribute("NodeID") end
            if attrId == nil then attrId = node.Parent:GetAttribute("nodeId") end
            if attrId == nil then attrId = node.Parent:GetAttribute("NodeId") end
        end

        if attrId and attrId ~= "" then
            local cleanId = tostring(attrId)
            if string.find(cleanId, "GrassVisual", 1, true) then
                cleanId = string.gsub(cleanId, "GrassVisual", "")
                cleanId = string.gsub(cleanId, "^_+", "")
                cleanId = string.gsub(cleanId, "_+$", "")
            end
            if isValidGrassNodeID(cleanId) then
                cache.nodeIDs[node] = { name = name, id = cleanId }
                return cleanId
            end
        end

        -- Fallback: legacy name cleaning if attribute is absent
        local fallback = cache.getCleanGrassName(node.Name)
        if fallback and isValidGrassNodeID(fallback) then
            cache.nodeIDs[node] = { name = name, id = fallback }
            return fallback
        end

        cache.nodeIDs[node] = { name = name, id = false }
        return nil
    end

    function cache.getCleanGrassName(nodeName)
        local cached = cache.nodeCleanNames[nodeName]
        if cached ~= nil then return cached or nil end

        if string.find(nodeName, "Floor", 1, true) then
            cache.nodeCleanNames[nodeName] = false
            return nil
        end

        local cleanName = string.gsub(nodeName, "GrassVisual", "")
        cleanName = string.gsub(cleanName, "^_+", "")
        cleanName = string.gsub(cleanName, "_+$", "")

        if isValidGrassNodeID(cleanName) then
            cache.nodeCleanNames[nodeName] = cleanName
            return cleanName
        else
            cache.nodeCleanNames[nodeName] = false
            return nil
        end
    end
end

function cache.extractGrassNodeId(target)
    if not target then return nil end
    local rawName = nil
    if typeof(target) == "Instance" then
        local attrId = target:GetAttribute("nodeID")
        if attrId == nil then attrId = target:GetAttribute("NodeID") end
        if attrId == nil then attrId = target:GetAttribute("nodeId") end
        if attrId == nil then attrId = target:GetAttribute("NodeId") end
        if attrId and type(attrId) == "string" and attrId ~= "" then
            rawName = attrId
        else
            rawName = target.Name
        end
    elseif type(target) == "string" and target ~= "" then
        rawName = target
    end

    if not rawName or rawName == "" then return nil end
    local clean = cache.getCleanGrassName(rawName)
    if not clean and typeof(target) == "Instance" and target.Parent and target.Parent ~= workspace then
        clean = cache.extractGrassNodeId(target.Parent)
    end
    return clean
end

function cache.getMobPayload(mobName)
    local cached = cache.mobPayloads[mobName]
    if cached then return cached end

    local formattedMobName = string.gsub(mobName, "(%a+)(%d+)", "%1_%2")
    if string.find(mobName, "Spider", 1, true) then
        cached = "Cavern_Mob_" .. formattedMobName
    else
        cached = "Fjord_Mob_" .. formattedMobName
    end
    cache.mobPayloads[mobName] = cached
    return cached
end

function cache.cleanupNodeBlacklist(now)
    if now - cache.lastBlacklistCleanup > 10 then
        cache.lastBlacklistCleanup = now
        for node, timestamp in pairs(cache.nodeBlacklist) do
            if not node or not node.Parent or (now >= timestamp) then
                cache.nodeBlacklist[node] = nil
            end
        end
    end
end

