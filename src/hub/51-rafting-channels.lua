local getDownstreamChannelZ, zoneSites, siteZoneMap, siteCorridors
do
    local reachChannelZ = {
        [1] = { -37.81 },
        [2] = { -262.81, -37.81, 187.19 },
        [3] = { -487.81, -262.81, -37.81, 412.19 },
        [4] = { -712.81, -487.81, -37.81, 412.19, 637.19 },
        [5] = { -937.81, -487.81, -37.81, 187.19, 412.19, 862.19 },
        [6] = { -1162.81, -937.81, -487.81, -37.81, 412.19, 862.19, 1087.19 },
        [7] = { -1387.81, -937.81, -487.81, -37.81, 412.19, 862.19, 1312.19 },
    }

    function rafting.findChannel(reachIdx, nominalChZ)
        if not (FjordZones and FjordZones.Channels and nominalChZ) then return nil end
        local bestCh = nil
        local minDiff = 40
        for _, ch in ipairs(FjordZones.Channels) do
            if ch[7] == reachIdx then
                local diff = math.abs(ch[2] - nominalChZ)
                if diff < minDiff then
                    minDiff = diff
                    bestCh = ch
                end
            end
        end
        return bestCh
    end

    function rafting.getChannelCenterZ(reachIdx, nominalChZ, posX)
        if not nominalChZ then return -37.81 end
        local ch = rafting.findChannel(reachIdx, nominalChZ)
        if ch then
            local dirX = ch[3] or 1
            local dirZ = ch[4] or 0
            if math.abs(dirX) > 0.01 and math.abs(dirZ) > 0.001 and posX then
                return ch[2] + (dirZ / dirX) * (posX - ch[1])
            end
            return ch[2]
        end
        return nominalChZ
    end

    -- Centre line the raft should follow on a route. Differs from the geometric centre in two places:
    -- * Crossovers overlap the middle channel before they cross it, so hold the middle until the crossing.
    -- * Diagonals leave a fork from the same centre as the straight branch, so start on the branch's own
    --   side and ease back, putting the hull on the correct side of the divider before it begins.
    function rafting.getRouteCenterZ(reachIdx, nominalChZ, posX)
        local center = rafting.getChannelCenterZ(reachIdx, nominalChZ, posX)
        local ch = rafting.findChannel(reachIdx, nominalChZ)
        local dirZ = ch and ch[4] or 0
        if math.abs(dirZ) < 0.001 then return center end

        if type(ch[8]) == "string" then
            local middleZ = (FjordZones and FjordZones.CenterlineZ) or -37.81
            return if dirZ < 0 then math.min(center, middleZ) else math.max(center, middleZ)
        end

        local prevForkX = reachIdx > 1 and getReachData().forkX[reachIdx - 1]
        if prevForkX and posX then
            local past = posX - prevForkX
            if past >= -0.5 and past < 200 then
                local side = if dirZ < 0 then -25 else 25
                return center + side * (1 - math.max(past, 0) / 200)
            end
        end
        return center
    end

    -- Channel the raft is physically in. Uses the nearest route centre rather than FjordZones.ChannelAt,
    -- which returns the first overlapping rectangle and so picks the north branch at every fork.
    -- Returns axisX, axisZ, cross-channel offset, along-channel offset; a straight +X axis outside a channel.
    function rafting.channelFrame(posX, posZ)
        local chZ, reachIdx = rafting.getCurrentChannel(posX, posZ)
        local ch = rafting.findChannel(reachIdx, chZ)
        if ch then
            local dx = posX - ch[1]
            local dz = posZ - ch[2]
            local along = dx * ch[3] + dz * ch[4]
            local cross = -dx * ch[4] + dz * ch[3]
            if math.abs(along) <= ch[5] + 10 and math.abs(cross) <= ch[6] + 10 then
                return ch[3], ch[4], cross, along
            end
        end
        return 1, 0, nil, nil
    end

    function rafting.getCurrentChannel(posX, posZ)
        local reachIdx = getReachIndex(posX)
        local channels = reachChannelZ[reachIdx] or { -37.81 }
        local bestZ = channels[1]
        local minDiff = math.huge
        local z = posZ or -37.81
        local middleZ = (FjordZones and FjordZones.CenterlineZ) or -37.81
        for _, chZ in ipairs(channels) do
            -- A crossover overlaps the middle channel, so a raft inside the middle channel is in the middle channel
            local ch = rafting.findChannel(reachIdx, chZ)
            local isCrossover = ch and type(ch[8]) == "string"
            if not (isCrossover and math.abs(z - middleZ) <= 54.65) then
                local centerZ = rafting.getRouteCenterZ(reachIdx, chZ, posX)
                local diff = math.abs(centerZ - z)
                if diff < minDiff then
                    minDiff = diff
                    bestZ = chZ
                end
            end
        end
        return bestZ, reachIdx
    end

    local channelTransitions = {
        [1] = {
            [-37.81] = { -262.81, -37.81, 187.19 },
        },
        [2] = {
            [-262.81] = { -487.81 },
            [-37.81]  = { -262.81, -37.81 },
            [187.19]  = { 412.19 },
        },
        [3] = {
            [-487.81] = { -712.81, -487.81 },
            [-262.81] = { -712.81, -487.81 },
            [-37.81]  = { -37.81 },
            [412.19]  = { 412.19, 637.19 },
        },
        [4] = {
            [-712.81] = { -937.81 },
            [-487.81] = { -487.81 },
            [-37.81]  = { -37.81, 187.19 },
            [412.19]  = { 412.19 },
            [637.19]  = { 862.19 },
        },
        [5] = {
            [-937.81] = { -1162.81, -937.81 },
            [-487.81] = { -487.81 },
            [-37.81]  = { -37.81 },
            [187.19]  = { 412.19 },
            [412.19]  = { 412.19 },
            [862.19]  = { 862.19, 1087.19 },
        },
        [6] = {
            [-1162.81] = { -1387.81 },
            [-937.81]  = { -937.81 },
            [-487.81]  = { -487.81 },
            [-37.81]   = { -37.81 },
            [412.19]   = { 412.19 },
            [862.19]   = { 862.19 },
            [1087.19]  = { 1312.19 },
        },
    }

    local pipelineCorridors = {
        ["North"]    = { [1] = -37.81, [2] = -262.81, [3] = -487.81, [4] = -487.81, [5] = -487.81, [6] = -487.81, [7] = -487.81 },
        ["NorthFar"] = { [1] = -37.81, [2] = -262.81, [3] = -487.81, [4] = -712.81, [5] = -937.81, [6] = -937.81, [7] = -937.81 },
        ["South"]    = { [1] = -37.81, [2] = 187.19,  [3] = 412.19,  [4] = 412.19,  [5] = 412.19,  [6] = 412.19,  [7] = 412.19 },
        ["SouthFar"] = { [1] = -37.81, [2] = 187.19,  [3] = 412.19,  [4] = 637.19,  [5] = 862.19,  [6] = 1087.19,  [7] = 1312.19 },
        ["Center"]   = { [1] = -37.81, [2] = -37.81,  [3] = -37.81,  [4] = -37.81,  [5] = -37.81,  [6] = -37.81,   [7] = -37.81 },
    }

    function rafting.selectOptimalPipeline()
        local route = rafting.route or "Hybrid Dynamic Explorer"
        if route:find("Fast Sea") or route:find("Center") then
            return "Center"
        elseif route:find("Leftmost") then
            return "NorthFar"
        elseif route:find("North Channels") then
            return "North"
        elseif route:find("South Channels") then
            return "South"
        end

        local northCount = 0
        local southCount = 0
        local wantsFarNorth = false
        local wantsFarSouth = false

        local sitesToScan = rafting.allSites or clearingSites or {}
        for _, site in ipairs(sitesToScan) do
            if rafting.isSiteSelected(site) then
                local shoreZ = site.ShoreZ or (site.Mouth and site.Mouth.Z) or -37.81
                if shoreZ < -100 then
                    northCount = northCount + 1
                    if shoreZ < -700 then
                        wantsFarNorth = true
                    end
                elseif shoreZ > 50 then
                    southCount = southCount + 1
                    if shoreZ > 700 then
                        wantsFarSouth = true
                    end
                end
            end
        end

        if northCount >= southCount and northCount > 0 then
            return if wantsFarNorth then "NorthFar" else "North"
        elseif southCount > 0 then
            return if wantsFarSouth then "SouthFar" else "South"
        end

        return "North"
    end

    function getDownstreamChannelZ(reachIdx, curChZ, prefRoute)
        local rTrans = channelTransitions[reachIdx]
        if not rTrans then return curChZ end
        local validNext = nil
        local minDiff = 40
        for keyZ, list in pairs(rTrans) do
            local diff = math.abs(keyZ - curChZ)
            if diff < minDiff then
                minDiff = diff
                validNext = list
            end
        end
        if not validNext or #validNext == 0 then return curChZ end
        if #validNext == 1 then return validNext[1] end

        local pipeline = rafting.selectOptimalPipeline()
        local pCorr = pipelineCorridors[pipeline] or pipelineCorridors["North"]
        local nextReach = reachIdx + 1
        if pCorr and pCorr[nextReach] then
            local targetPZ = pCorr[nextReach]
            local bestPZ = validNext[1]
            local minPDiff = math.huge
            for _, z in ipairs(validNext) do
                local diff = math.abs(z - targetPZ)
                if diff < minPDiff then
                    minPDiff = diff
                    bestPZ = z
                end
            end
            return bestPZ
        end

        local r = prefRoute or rafting.route or ""
        if r:find("Leftmost") or r:find("North") or r:find("Left") then
            local minZ = math.huge
            for _, z in ipairs(validNext) do
                if z < minZ then minZ = z end
            end
            return minZ
        elseif r:find("South") or r:find("Right") then
            local maxZ = -math.huge
            for _, z in ipairs(validNext) do
                if z > maxZ then maxZ = z end
            end
            return maxZ
        else
            local bestNext = validNext[1]
            local closestDiff = math.huge
            for _, z in ipairs(validNext) do
                local diff = math.abs(z - curChZ)
                if diff < closestDiff then
                    closestDiff = diff
                    bestNext = z
                end
            end
            return bestNext
        end
    end

    local function getReachableChannelsInReach(curReach, curChZ, targetReach)
        local currentSet = { [curChZ] = true }
        if curReach >= targetReach then
            return currentSet
        end
        for r = curReach, targetReach - 1 do
            local nextSet = {}
            local rTransitions = channelTransitions[r]
            if rTransitions then
                for chZ in pairs(currentSet) do
                    local matchedTrans = nil
                    local minDiff = 40
                    for transKey, targets in pairs(rTransitions) do
                        local diff = math.abs(transKey - chZ)
                        if diff < minDiff then
                            minDiff = diff
                            matchedTrans = targets
                        end
                    end
                    if matchedTrans then
                        for _, nextZ in ipairs(matchedTrans) do
                            nextSet[nextZ] = true
                        end
                    end
                end
            end
            if not next(nextSet) then
                return currentSet
            end
            currentSet = nextSet
        end
        return currentSet
    end

    zoneSites = {
        [1] = { "Clearing_01", "Cave_Cubby02", "Cave_Cubby01", "Clearing_02" },
        [2] = { "Clearing_03", "Cave_Cubby03", "Clearing_04" },
        [3] = { "Clearing_05", "Clearing_07", "Clearing_06", "Cave_Cubby04", "Clearing_08" },
        [4] = { "Clearing_09", "Cave_11", "Clearing_10", "Cave_12", "Cave_Cubby05" },
    }

    siteZoneMap = {
        ["Clearing_01"] = 1, ["Cave_Cubby02"] = 1, ["Cave_Cubby01"] = 1, ["Clearing_02"] = 1,
        ["Clearing_03"] = 2, ["Cave_Cubby03"] = 2, ["Clearing_04"] = 2,
        ["Clearing_05"] = 3, ["Clearing_07"] = 3, ["Clearing_06"] = 3, ["Cave_Cubby04"] = 3, ["Clearing_08"] = 3,
        ["Clearing_09"] = 4, ["Cave_11"] = 4, ["Clearing_10"] = 4, ["Cave_12"] = 4, ["Cave_Cubby05"] = 4,
    }

    local siteReach = {
        ["Clearing_01"] = 1, ["Cave_Cubby02"] = 1, ["Clearing_02"] = 1, ["Cave_Cubby01"] = 1,
        ["Clearing_03"] = 3, ["Cave_Cubby03"] = 3, ["Clearing_04"] = 3,
        ["Clearing_05"] = 5, ["Clearing_06"] = 5, ["Cave_Cubby04"] = 5, ["Clearing_07"] = 5, ["Clearing_08"] = 5,
        ["Cave_11"] = 7, ["Clearing_09"] = 7, ["Clearing_10"] = 7, ["Cave_Cubby05"] = 7, ["Cave_12"] = 7,
    }

    siteCorridors = {
        -- Level 1 & 2 (Reach 1)
        ["Clearing_01"] = { [1] = -37.81 },
        ["Clearing_02"] = { [1] = -37.81 },
        ["Cave_Cubby01"] = { [1] = -37.81 },
        ["Cave_Cubby02"] = { [1] = -37.81 },

        -- Level 3 (Reach 3)
        ["Clearing_03"] = { [1] = -37.81, [2] = -262.81, [3] = -487.81 },
        ["Clearing_04"] = { [1] = -37.81, [2] = 187.19,  [3] = 412.19 },
        ["Cave_Cubby03"] = { [1] = -37.81, [2] = -37.81,  [3] = -37.81 },

        -- Level 4 Delta (Reach 5)
        ["Clearing_05"] = { [1] = -37.81, [2] = -262.81, [3] = -487.81, [4] = -712.81, [5] = -937.81 },
        ["Clearing_06"] = { [1] = -37.81, [2] = -262.81, [3] = -487.81, [4] = -487.81, [5] = -487.81 },
        ["Cave_Cubby04"] = { [1] = -37.81, [2] = -262.81, [3] = -487.81, [4] = -487.81, [5] = -487.81 },
        -- Clearing 07 opens onto the 862 channel (its MaxZ is that channel's north wall), not the 412 channel
        ["Clearing_07"] = { [1] = -37.81, [2] = 187.19,  [3] = 412.19,  [4] = 637.19,  [5] = 862.19 },
        ["Clearing_08"] = { [1] = -37.81, [2] = 187.19,  [3] = 412.19,  [4] = 637.19,  [5] = 862.19 },

        -- Level 4 Terminus (Reach 7)
        ["Cave_Cubby05"]      = { [1] = -37.81, [2] = -262.81, [3] = -487.81, [4] = -712.81, [5] = -937.81, [6] = -937.81,  [7] = -937.81 },
        ["Clearing_09"]       = { [1] = -37.81, [2] = -262.81, [3] = -487.81, [4] = -712.81, [5] = -937.81, [6] = -937.81,  [7] = -937.81 },
        -- Clearing 10 opens onto the centre channel (its MaxZ is that channel's north wall), not the -487 channel
        ["Clearing_10"]       = { [1] = -37.81, [2] = -37.81,  [3] = -37.81,  [4] = -37.81,  [5] = -37.81,  [6] = -37.81,   [7] = -37.81 },
        ["Cave_11"]           = { [1] = -37.81, [2] = 187.19,  [3] = 412.19,  [4] = 412.19,  [5] = 412.19,  [6] = 412.19,   [7] = 412.19 },
        ["Cave_12"]           = { [1] = -37.81, [2] = 187.19,  [3] = 412.19,  [4] = 637.19,  [5] = 862.19,  [6] = 1087.19,  [7] = 1312.19 },
    }
    rafting.siteCorridors = siteCorridors

    function rafting.isSiteReachable(site, posX, currentZ)
        if not site then return false end
        local maxX = site.MaxX or site.MinX
        if posX > (maxX + 25) then
            return false
        end
        if currentZ == nil then
            return true
        end

        local mouthX = site.Mouth and site.Mouth.X or ((site.MinX + site.MaxX) * 0.5)
        local shoreZ = site.ShoreZ or ((site.MinZ + site.MaxZ) * 0.5)

        -- If already inside cove or close proximity to mouth, reachable
        if posX >= (mouthX - 100) and posX <= (maxX + 25) then
            if math.abs(currentZ - shoreZ) <= 150 then
                return true
            end
        end

        -- Branches overlap for the first stretch past a fork, so the raft can be in several channels at once.
        -- The site is reachable if any of them leads to it.
        local curChZ, curReach = rafting.getCurrentChannel(posX, currentZ)
        if rafting.channelLeadsToSite(curChZ, curReach, site, mouthX) then
            return true
        end
        if FjordZones and FjordZones.Channels then
            for _, ch in ipairs(FjordZones.Channels) do
                if not ch[8] then
                    local dx, dz = posX - ch[1], currentZ - ch[2]
                    if math.abs(dx * ch[3] + dz * ch[4]) <= ch[5] and math.abs(-dx * ch[4] + dz * ch[3]) <= ch[6]
                        and rafting.channelLeadsToSite(ch[2], ch[7], site, mouthX) then
                        return true
                    end
                end
            end
        end
        return false
    end

    function rafting.channelLeadsToSite(curChZ, curReach, site, mouthX)
        local sReach = siteReach[site.Id] or getReachIndex(mouthX)

        if curReach > sReach then
            return false
        end

        local corridors = siteCorridors[site.Id]
        local siteTargetChZ = corridors and corridors[sReach]

        if curReach == sReach then
            if siteTargetChZ and math.abs(curChZ - siteTargetChZ) > 40 then
                if site.Id == "Cave_12" and (math.abs(curChZ - 862.19) <= 40 or math.abs(curChZ - 1312.19) <= 40) then
                    return true
                end
                return false
            end
            return true
        else
            local reachableSet = getReachableChannelsInReach(curReach, curChZ, sReach)
            if siteTargetChZ then
                if reachableSet[siteTargetChZ] then
                    return true
                end
                if site.Id == "Cave_12" and (reachableSet[862.19] or reachableSet[1312.19]) then
                    return true
                end
                return false
            end
            return true
        end
    end

    local function getEndCaveSite(currentZ)
        rafting.ensureDynamicSites()
        local z = currentZ or -37.81
        local bestCave = nil
        local minDiff = math.huge
        if rafting.allSites then
            for _, s in ipairs(rafting.allSites) do
                if s.Kind == "Cave" and (s.MaxX or s.MinX) >= 5800 then
                    local diff = math.abs((s.ShoreZ or -37.81) - z)
                    if diff < minDiff then
                        minDiff = diff
                        bestCave = s
                    end
                end
            end
        end
        return bestCave or rafting.sitesById["Cave_Cubby05"]
    end

    local leftmostSites = {
        ["Clearing_01"] = true,
        ["Cave_Cubby01"] = true,
        ["Clearing_03"] = true,
        ["Clearing_05"] = true,
        ["Cave_Cubby05"] = true,
    }

    local northPresetSites = {
        ["Clearing_01"] = true,
        ["Cave_Cubby01"] = true,
        ["Clearing_03"] = true,
        ["Cave_Cubby04"] = true,
        ["Clearing_05"] = true,
        ["Cave_Cubby05"] = true,
    }

    local southPresetSites = {
        ["Cave_Cubby02"] = true,
        ["Clearing_02"] = true,
        ["Cave_Cubby03"] = true,
        ["Clearing_04"] = true,
        ["Clearing_07"] = true,
        ["Clearing_08"] = true,
        ["Cave_11"] = true,
        ["Cave_12"] = true,
    }

    function rafting.isSiteSelected(site)
        if not site then return false end
        if rafting.goingHome then return true end -- any shore will do
        if rafting.voyage and rafting.voyage.sites then return rafting.voyage.sites[site.Id] == true end
        local route = rafting.route or "Hybrid Dynamic Explorer"
        if string.find(route, "Fast Sea Run", 1, true) then
            return false
        end
        if string.find(route, "Leftmost", 1, true) then
            return leftmostSites[site.Id] == true
        end
        if string.find(route, "North Channels", 1, true) then
            return northPresetSites[site.Id] == true
        end
        if string.find(route, "South Channels", 1, true) then
            return southPresetSites[site.Id] == true
        end
        if string.find(route, "Clearing & Chest Explorer", 1, true) or rafting.selectAllClearings then
            return site.Kind == "Clearing"
        end
        if rafting.selectAllSites then
            return true
        end
        if rafting.selectedClearings then
            return rafting.selectedClearings[site.Id] == true
        end
        return false
    end

    -- Logs each change of steering target, with the selected sites already marked visited, so a skipped dock
    -- shows whether it was never chosen, marked visited early, or dropped mid-approach.
    function rafting.logTargetChange(site, posX, posZ)
        local siteId = site and site.Id or "none"
        if siteId == rafting.lastTargetId then return end
        rafting.lastTargetId = siteId
        local visited = {}
        for id in pairs(rafting.visitedSites or {}) do
            local s = rafting.sitesById and rafting.sitesById[id]
            if s and rafting.isSiteSelected(s) then table.insert(visited, id) end
        end
        table.sort(visited)
        rafting.telemetryEvent("RaftTarget", {
            Site = siteId,
            X = math.floor(posX + 0.5),
            Z = math.floor(posZ + 0.5),
            Visited = table.concat(visited, " "),
            Abandoned = rafting.abandonedSiteId,
        })
    end

    function rafting.getNextTargetClearing(posX, currentZ)
        rafting.ensureDynamicSites()
        local route = rafting.route or "Hybrid Dynamic Explorer"
        if string.find(route, "Fast Sea Run", 1, true) then
            rafting.isSelfCorrecting = false
            return nil
        end

        local bestSite = nil
        local bestCost = math.huge

        local pipeline = rafting.selectOptimalPipeline()
        local pCorr = pipelineCorridors[pipeline] or pipelineCorridors["North"]

        local sitesToScan = rafting.allSites or clearingSites
        for _, site in ipairs(sitesToScan) do
            local isCandidate = rafting.isSiteSelected(site)

            if isCandidate and not rafting.visitedSites[site.Id] then
                if posX <= (site.MaxX or site.MinX) + 25 then
                    local sReach = siteReach[site.Id] or getReachIndex(site.MinX)
                    local expectedChZ = pCorr[sReach] or -37.81
                    local corridors = siteCorridors[site.Id]
                    local siteTargetChZ = (corridors and corridors[sReach]) or expectedChZ

                    -- Dynamic reachability: site must be physically accessible downstream from current position
                    if currentZ == nil or rafting.isSiteReachable(site, posX, currentZ) then
                        local mouthX = site.Mouth and site.Mouth.X or site.MinX
                        local dx = math.max(0, mouthX - posX)
                        local dz = math.abs((site.ShoreZ or -37.81) - (currentZ or -37.81))
                        -- Prefer sites aligned with active pipeline, but reachable sites are always valid (autocorrect for weather)
                        local pipelinePenalty = (math.abs(siteTargetChZ - expectedChZ) <= 50) and 0 or 250
                        local cost = dx + dz * 0.4 + pipelinePenalty
                        if cost < bestCost then
                            bestCost = cost
                            bestSite = site
                        end
                    end
                else
                    rafting.visitedSites[site.Id] = true
                end
            end
        end

        if bestSite then
            rafting.isSelfCorrecting = false
            return bestSite
        end

        -- End Cave fallback ONLY if route explicitly specifies caves OR site was selected by user
        local routeWantsCaves = string.find(route, "Leftmost", 1, true) or string.find(route, "North Channels", 1, true)
        local cubby05 = rafting.sitesById["Cave_Cubby05"]
        local userSelectedCubby05 = cubby05 and rafting.isSiteSelected(cubby05)
        if (routeWantsCaves or userSelectedCubby05) and cubby05 and not rafting.visitedSites[cubby05.Id] and posX <= (cubby05.MaxX or cubby05.MinX) + 25 and rafting.isSiteReachable(cubby05, posX, currentZ) then
            rafting.isSelfCorrecting = false
            return cubby05
        end

        local routeWantsSouthCaves = string.find(route, "South Channels", 1, true)
        local southCave = rafting.sitesById["Cave_12"] or rafting.sitesById["Cave_11"]
        local userSelectedSouthCave = southCave and rafting.isSiteSelected(southCave)
        if (routeWantsSouthCaves or userSelectedSouthCave) and southCave and not rafting.visitedSites[southCave.Id] and posX <= (southCave.MaxX or southCave.MinX) + 25 and rafting.isSiteReachable(southCave, posX, currentZ) then
            rafting.isSelfCorrecting = false
            return southCave
        end

        -- Opportunistic Self-Correction Fallback:
        -- Only run when no specific sites are selected (e.g. general exploration or selectAllSites/selectAllClearings)
        local hasSpecificSelections = rafting.selectedClearings and next(rafting.selectedClearings) ~= nil and not (rafting.selectAllSites or rafting.selectAllClearings)
        if not hasSpecificSelections and rafting.allSites then
            local bestFallback = nil
            local bestFallbackCost = math.huge
            for _, site in ipairs(rafting.allSites) do
                if not rafting.visitedSites[site.Id] and posX <= (site.MaxX or site.MinX) + 25 then
                    if rafting.isSiteReachable(site, posX, currentZ) then
                        local mouthX = site.Mouth and site.Mouth.X or site.MinX
                        local dx = math.max(0, mouthX - posX)
                        local dz = math.abs((site.ShoreZ or -37.81) - (currentZ or -37.81))
                        local cost = dz * 1.5 + dx
                        if cost < bestFallbackCost then
                            bestFallbackCost = cost
                            bestFallback = site
                        end
                    end
                end
            end
            if bestFallback then
                rafting.isSelfCorrecting = true
                return bestFallback
            end
        end

        rafting.isSelfCorrecting = false

        if rafting.selectAllSites then
            local ec = getEndCaveSite(currentZ)
            if ec and rafting.isSiteReachable(ec, posX, currentZ) then return ec end
        end
        if rafting.selectedClearings then
            for sId, active in pairs(rafting.selectedClearings) do
                if active and (string.sub(sId, 1, 4) == "Cave") then
                    local ec = getEndCaveSite(currentZ)
                    if ec and rafting.isSiteReachable(ec, posX, currentZ) then return ec end
                end
            end
        end

        -- When clearings only selected and all passed downriver, return nil (steer straight to sea)
        return nil
    end
end

do
    local function parseSiteId(opt)
        if not opt or type(opt) ~= "string" then return nil end
        local cubbyNum = string.match(opt, "Cubby%s*(%d+)")
        if cubbyNum then
            return string.format("Cave_Cubby%02d", tonumber(cubbyNum))
        end
        local clearingNum = string.match(opt, "Clearing%s*(%d+)")
        if clearingNum then
            return string.format("Clearing_%02d", tonumber(clearingNum))
        end
        local caveNum = string.match(opt, "Cave%s*(%d+)")
        if caveNum then
            return string.format("Cave_%s", caveNum)
        end
        return nil
    end

    local zone1Sites = { ["Clearing_01"] = true, ["Cave_Cubby01"] = true, ["Cave_Cubby02"] = true, ["Clearing_02"] = true }
    local zone2Sites = { ["Clearing_03"] = true, ["Cave_Cubby03"] = true, ["Clearing_04"] = true }
    local zone3Sites = { ["Clearing_05"] = true, ["Cave_Cubby04"] = true, ["Clearing_06"] = true, ["Clearing_07"] = true, ["Clearing_08"] = true }
    local zone4Sites = { ["Cave_Cubby05"] = true, ["Clearing_09"] = true, ["Clearing_10"] = true, ["Cave_11"] = true, ["Cave_12"] = true }

    function rafting.getSiteZone(siteOrId)
        local sid = type(siteOrId) == "table" and siteOrId.Id or siteOrId
        if not sid then return 1 end
        if zone1Sites[sid] then return 1 end
        if zone2Sites[sid] then return 2 end
        if zone3Sites[sid] then return 3 end
        if zone4Sites[sid] then return 4 end

        -- Fallback by X coordinate
        local x = type(siteOrId) == "table" and ((siteOrId.MinX + siteOrId.MaxX) * 0.5) or 0
        if x > 0 then
            if x < 2000 then return 1
            elseif x < 3600 then return 2
            elseif x < 5400 then return 3
            else return 4 end
        end
        return 1
    end

    function rafting.updateZoneSites(zoneIdx, options)
        rafting.ensureDynamicSites()
        if not rafting.selectedByZone then
            rafting.selectedByZone = { [1] = {}, [2] = {}, [3] = {}, [4] = {} }
        end
        local zoneSet = {}
        if type(options) == "table" then
            for k, v in pairs(options) do
                local optStr = type(k) == "number" and v or k
                local sid = parseSiteId(optStr)
                if sid then
                    zoneSet[sid] = true
                end
            end
        elseif type(options) == "string" then
            local sid = parseSiteId(options)
            if sid then
                zoneSet[sid] = true
            end
        end

        rafting.selectedByZone[zoneIdx] = zoneSet

        local combined = {}
        for z = 1, 4 do
            local zMap = rafting.selectedByZone[z]
            if zMap then
                for sid, active in pairs(zMap) do
                    if active then combined[sid] = true end
                end
            end
        end
        rafting.selectedClearings = combined
        rafting.selectAllSites = false
        rafting.selectAllClearings = false
        rafting.updateCards()
    end

    function rafting.updateTargetClearings(options)
        rafting.ensureDynamicSites()
        local selected = {}
        local selectAllSites = false
        local selectAllClearings = false
        local hasSpecific = false

        local function parseOption(opt)
            if not opt or type(opt) ~= "string" then return end
            if string.find(opt, "All Sites", 1, true) then
                selectAllSites = true
                return
            end
            if opt == "All Clearings" or string.find(opt, "All Clearings", 1, true) then
                selectAllClearings = true
                return
            end
            local sid = parseSiteId(opt)
            if sid then
                selected[sid] = true
                hasSpecific = true
            end
        end

        if type(options) == "table" then
            for k, v in pairs(options) do
                if type(k) == "number" and type(v) == "string" then
                    parseOption(v)
                elseif type(k) == "string" and v == true then
                    parseOption(k)
                end
            end
        elseif type(options) == "string" then
            parseOption(options)
        end

        if hasSpecific then
            selectAllSites = false
            selectAllClearings = false
        elseif selectAllSites and rafting.allSites then
            for _, s in ipairs(rafting.allSites) do
                selected[s.Id] = true
            end
        elseif selectAllClearings and rafting.allSites then
            for _, s in ipairs(rafting.allSites) do
                if s.Kind == "Clearing" then
                    selected[s.Id] = true
                end
            end
        end

        rafting.selectAllSites = selectAllSites
        rafting.selectAllClearings = selectAllClearings
        rafting.selectedClearings = selected
        rafting.updateCards()
    end
end

do
    local whiskerRayParams = RaycastParams.new()
    whiskerRayParams.FilterType = Enum.RaycastFilterType.Exclude
    whiskerRayParams.IgnoreWater = true

    function rafting.getWhiskerClearances(deck)
        local now = os.clock()
        if (now - (rafting.lastSensorAt or 0)) < 0.08 and rafting.whiskerClearances and next(rafting.whiskerClearances) then
            return rafting.whiskerClearances
        end
        rafting.lastSensorAt = now

        local filterList = {}
        if char then table.insert(filterList, char) end
        if rafting.raftModel then table.insert(filterList, rafting.raftModel) end
        if deck then table.insert(filterList, deck) end
        whiskerRayParams.FilterDescendantsInstances = filterList

        -- Origins placed on perimeter: bow center at Z = -14.0, bow shoulders at X = +/- 5.0, Z = -12.0
        local bowCenterOrigin  = deck.CFrame:PointToWorldSpace(Vector3.new(0, 2.5, -14.0))
        local bowLeftOrigin    = deck.CFrame:PointToWorldSpace(Vector3.new(-5.0, 2.5, -12.0))
        local bowRightOrigin   = deck.CFrame:PointToWorldSpace(Vector3.new(5.0, 2.5, -12.0))
        local midLeftOrigin    = deck.CFrame:PointToWorldSpace(Vector3.new(-6.0, 2.5, 0.0))
        local midRightOrigin   = deck.CFrame:PointToWorldSpace(Vector3.new(6.0, 2.5, 0.0))
        local sternLeftOrigin  = deck.CFrame:PointToWorldSpace(Vector3.new(-6.0, 2.5, 12.0))
        local sternRightOrigin = deck.CFrame:PointToWorldSpace(Vector3.new(6.0, 2.5, 12.0))

        -- Extended phased raycast shield to sense rock facades and divider islands far in advance
        local whiskers = {
            Forward        = { origin = bowCenterOrigin,  dir = Vector3.new(0, 0, -1), range = 110 },
            ForwardLeft    = { origin = bowLeftOrigin,    dir = Vector3.new(-0.2588, 0, -0.9659), range = 95 },
            ForwardRight   = { origin = bowRightOrigin,   dir = Vector3.new(0.2588, 0, -0.9659), range = 95 },
            LeftOblique    = { origin = bowLeftOrigin,    dir = Vector3.new(-0.5736, 0, -0.8192), range = 75 },
            RightOblique   = { origin = bowRightOrigin,   dir = Vector3.new(0.5736, 0, -0.8192), range = 75 },
            LeftLateral    = { origin = midLeftOrigin,    dir = Vector3.new(-1, 0, 0), range = 45 },
            RightLateral   = { origin = midRightOrigin,   dir = Vector3.new(1, 0, 0), range = 45 },
            LeftStern      = { origin = sternLeftOrigin,  dir = Vector3.new(-1, 0, 0), range = 40 },
            RightStern     = { origin = sternRightOrigin, dir = Vector3.new(1, 0, 0), range = 40 },
        }

        local distances = {}
        for name, w in pairs(whiskers) do
            local worldDir = deck.CFrame:VectorToWorldSpace(w.dir)
            local result = workspace:Raycast(w.origin, worldDir * w.range, whiskerRayParams)
            local isSolid = false
            if result and result.Instance then
                if result.Instance:IsA("Terrain") then
                    isSolid = (result.Material ~= Enum.Material.Water)
                elseif result.Instance.CanCollide then
                    isSolid = true
                end
            end
            if isSolid then
                distances[name] = (result.Position - w.origin).Magnitude
            else
                distances[name] = w.range
            end
        end

        -- Mathematical Canal Boundary Enclosure (Harbour: Dock to Delta Entrance)
        if deck and FjordZones and FjordZones.RibbonAt then
            local posX = deck.Position.X
            local posZ = deck.Position.Z
            if posX <= 1094.58 then
                local cz, hw = FjordZones.RibbonAt(posX)
                if cz and hw then
                    local distToNorthBank = math.max(0, posZ - (cz - hw))
                    local distToSouthBank = math.max(0, (cz + hw) - posZ)
                    distances.LeftLateral = math.min(distances.LeftLateral, distToNorthBank)
                    distances.LeftOblique = math.min(distances.LeftOblique, distToNorthBank * 1.25)
                    distances.LeftStern = math.min(distances.LeftStern, distToNorthBank)
                    distances.RightLateral = math.min(distances.RightLateral, distToSouthBank)
                    distances.RightOblique = math.min(distances.RightOblique, distToSouthBank * 1.25)
                    distances.RightStern = math.min(distances.RightStern, distToSouthBank)
                end
            end
        end

        rafting.whiskerClearances = distances
        return distances
    end
end

function rafting.getTargetZ(posX, currentZ, clearances)
    -- In Harbour canal (Dock at -241 to Reach 1 Canyon entrance at 200), follow official canal ribbon
    if posX <= 200 then
        return getHarbourZ(posX)
    end
    local riverZ = rafting.getRiverTargetZ(posX, currentZ, clearances)
    -- Ease from the ribbon onto the river route so the hand-over is not a step in the steering target
    if posX < 400 then
        local rawT = (posX - 200) / 200
        local t = (1 - math.cos(rawT * math.pi)) * 0.5
        local harbourZ = getHarbourZ(posX)
        return harbourZ + t * (riverZ - harbourZ)
    end
    return riverZ
end

function rafting.getRiverTargetZ(posX, currentZ, clearances)
    -- If currently inside or departing a visited clearing cove, steer back towards the reach channel
    local departSiteId = rafting.currentDockSite or rafting.lastDepartSite
    local departSite = departSiteId and (rafting.sitesById[departSiteId] or rafting.getClearingById(departSiteId))
    if departSite then
        local isDeparting = (os.clock() - (rafting.lastCastOffTime or 0)) < 6.0
        local insideCoveBounds = posX >= (departSite.MinX - 60) and posX <= (departSite.MaxX + 40)
        local rd = getReachData()
        local reachIdx = getReachIndex(posX)
        local forkX = rd and rd.forkX and rd.forkX[reachIdx]
        local nearUpcomingFork = forkX and (posX >= (forkX - 100))
        if (isDeparting or insideCoveBounds) and not nearUpcomingFork then
            return rafting.getSiteChannelZ(departSite)
        end
    end

    -- Find next upcoming selected, unvisited, and reachable clearing
    local targetSite = rafting.getNextTargetClearing(posX, currentZ)
    local rd = getReachData()
    local reachIdx = getReachIndex(posX)
    local r = rafting.route or "Hybrid Dynamic Explorer"

    if not targetSite then
        local curChZ, rIdx = rafting.getCurrentChannel(posX, currentZ)
        local curCenterZ = rafting.getRouteCenterZ(rIdx, curChZ, posX)
        local forkX = rd.forkX[rIdx]
        local forkLead = 320.0
        if forkX and posX >= (forkX - forkLead) and posX <= forkX then
            local nextReach = math.min(rIdx + 1, rd.maxReach)
            local nextChZ = getDownstreamChannelZ(rIdx, curChZ, r)
            local targetThroatZ = rafting.getRouteCenterZ(nextReach, nextChZ, forkX)
            local rawT = math.clamp((posX - (forkX - forkLead)) / forkLead, 0, 1)
            local t = (1 - math.cos(rawT * math.pi)) * 0.5
            return curCenterZ + t * (targetThroatZ - curCenterZ)
        end
        return curCenterZ
    end

    local minX = targetSite.MinX
    local maxX = targetSite.MaxX
    local mouthX = targetSite.Mouth and targetSite.Mouth.X or ((minX + maxX) * 0.5)
    local mouthZ = targetSite.Mouth and targetSite.Mouth.Z or (targetSite.ShoreZ or -37.81)
    local shoreZ = targetSite.ShoreZ or mouthZ

    local corridors = siteCorridors[targetSite.Id]
    local nominalChZ = (corridors and corridors[reachIdx]) or rafting.getSiteChannelZ(targetSite)
    local currentChZ = rafting.getRouteCenterZ(reachIdx, nominalChZ, posX)

    -- Physical channel clamp: prevent commanding cross-canyon Z if raft is in a different branch.
    -- Suppressed during fork transitions (320 studs before fork and 150 studs after fork).
    local physicalChZ = rafting.getCurrentChannel(posX, currentZ)
    local forkX = rd.forkX[reachIdx]
    local nearFork = (forkX and posX >= (forkX - 320)) or (reachIdx > 1 and posX <= ((rd.forkX[reachIdx - 1] or 0) + 150))
    if not nearFork and math.abs(physicalChZ - nominalChZ) > 40 then
        currentChZ = rafting.getRouteCenterZ(reachIdx, physicalChZ, posX)
        nominalChZ = physicalChZ
    end

    -- Bank-Side Channel Lane Biasing: Pre-align raft with target site's bank side (North/South lane)
    local bankLaneOffset = if targetSite.BankSide == "North" then -10.0 else 10.0
    -- Fade the lane in and out around forks so entering or leaving a fork zone is not a 10-stud step
    local laneWeight = 0
    if not nearFork and math.abs(physicalChZ - nominalChZ) <= 40 then
        laneWeight = 1
        if forkX then
            laneWeight = math.min(laneWeight, math.clamp((forkX - 320 - posX) / 100, 0, 1))
        end
        if reachIdx > 1 and rd.forkX[reachIdx - 1] then
            laneWeight = math.min(laneWeight, math.clamp((posX - (rd.forkX[reachIdx - 1] + 150)) / 100, 0, 1))
        end
    end
    local channelBaselineZ = currentChZ + bankLaneOffset * laneWeight

    -- Pre-Fork Spline Guidance: smooth continuous S-curve into the next reach channel (320 studs lead)
    local forkLead = 320.0
    if forkX and posX >= (forkX - forkLead) and posX <= forkX then
        local nextReach = math.min(reachIdx + 1, rd.maxReach)
        local nextNominalZ = (corridors and corridors[nextReach]) or getDownstreamChannelZ(reachIdx, nominalChZ, r)
        local targetThroatZ = rafting.getRouteCenterZ(nextReach, nextNominalZ, forkX)
        local rawT = math.clamp((posX - (forkX - forkLead)) / forkLead, 0, 1)
        local t = (1 - math.cos(rawT * math.pi)) * 0.5
        channelBaselineZ = currentChZ + t * (targetThroatZ - currentChZ)
    end

    -- Two-Stage Cove Approach:
    if targetSite.Id == "Clearing_09" then
        local fork6X = 5844.58
        -- Before Fork 6 in Reach 6: stay safely inside Channel 2, bias smoothly towards South lane (-925.0)
        if posX >= (fork6X - 250.0) and posX < fork6X then
            local rawT = math.clamp((posX - (fork6X - 250.0)) / 250.0, 0, 1)
            local t = (1 - math.cos(rawT * math.pi)) * 0.5
            return currentChZ + t * (-925.0 - currentChZ)
        end
        -- Past Fork 6 into Clearing 09: smoothly track through mouth opening directly to interior landing dock
        if posX >= fork6X and posX <= (maxX + 25) then
            local leadIn = math.max(1.0, (maxX + 25) - fork6X)
            local rawT = math.clamp((posX - fork6X) / leadIn, 0, 1)
            local t = (1 - math.cos(rawT * math.pi)) * 0.5
            return -925.0 + t * (shoreZ - (-925.0))
        end
    else
        local approachLead = 360.0
        local targetLeadZ = mouthZ
        if targetSite.Kind == "Cave" then
            -- Blend mouth with interior for cubbies so trajectory angles directly into throat
            targetLeadZ = mouthZ * 0.7 + shoreZ * 0.3
        end
        -- Stage 1 (Approaching mouth from river): align with mouth opening in river bank.
        -- A mouth just past a fork must wait for the fork, or the blend cuts the corner into the divider.
        local approachStartX = mouthX - approachLead
        local mouthReach = getReachIndex(mouthX)
        local mouthPrevForkX = mouthReach > 1 and rd.forkX[mouthReach - 1]
        if mouthPrevForkX and mouthPrevForkX > approachStartX and mouthPrevForkX < mouthX then
            approachStartX = mouthPrevForkX
        end
        if posX >= approachStartX and posX < mouthX then
            local rawT = math.clamp((posX - approachStartX) / (mouthX - approachStartX), 0, 1)
            local t = (1 - math.cos(rawT * math.pi)) * 0.5
            local approachZ = channelBaselineZ + t * (targetLeadZ - channelBaselineZ)
            -- Until the whole hull is past the start of the opening, keep it clear of the facade beside it:
            -- 6 studs of panel thickness + 7 of half-beam. The stern needs 16 more studs (half-length).
            local openingStartX = mouthX - (targetSite.MouthHalfWidth or 0) + 16
            local laneCh = rafting.findChannel(reachIdx, nominalChZ)
            if laneCh and posX < openingStartX then
                local clearHalfWidth = (laneCh[6] - 13) / math.max(laneCh[3], 0.1)
                approachZ = math.clamp(approachZ, currentChZ - clearHalfWidth, currentChZ + clearHalfWidth)
            end
            return approachZ
        end
        -- Stage 2 (Passing through mouth into interior): steer from mouth to landing dock
        if posX >= mouthX and posX <= (maxX + 25) then
            local leadIn = math.max(1.0, (maxX + 25) - mouthX)
            local rawT = math.clamp((posX - mouthX) / leadIn, 0, 1)
            local t = (1 - math.cos(rawT * math.pi)) * 0.5
            return targetLeadZ + t * (shoreZ - targetLeadZ)
        end
    end

    return channelBaselineZ
end

