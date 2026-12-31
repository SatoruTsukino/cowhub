-- ==========================
-- FISHING RIPPLE TRACKING (Zero Allocation & Leak-Free)
-- ==========================
function cache.registerRipple(ripple)
    if not ripple or not ripple.Parent then return end
    if not string.find(ripple.Name, "FishingWaterRipples", 1, true) then return end
    cache.activeRipples[ripple] = true
end

function cache.unregisterRipple(ripple)
    if ripple then
        cache.activeRipples[ripple] = nil
        cache.ripplePos[ripple] = nil
    end
end

function cache.cleanupRippleTracking()
    for _, conn in ipairs(cache.rippleConnections) do
        pcall(function() conn:Disconnect() end)
    end
    table.clear(cache.rippleConnections)
    table.clear(cache.activeRipples)
    table.clear(cache.ripplePos)
end

function cache.initRippleTracking()
    cache.cleanupRippleTracking()

    -- 1. Scan direct children / descendants of fishingSpotsFolder (tiny scope: ~50 instances)
    local fFolder = cache.getFishingSpotsFolder()
    if fFolder then
        for _, desc in ipairs(fFolder:GetDescendants()) do
            cache.registerRipple(desc)
        end
        local conn = hub.track(fFolder.DescendantAdded:Connect(cache.registerRipple))
        table.insert(cache.rippleConnections, conn)
        local remConn = hub.track(fFolder.DescendantRemoving:Connect(cache.unregisterRipple))
        table.insert(cache.rippleConnections, remConn)
    end

    -- 2. Scan direct workspace children only (not descendants! ~30 instances)
    for _, child in ipairs(workspace:GetChildren()) do
        cache.registerRipple(child)
    end
    local wsConn = hub.track(workspace.ChildAdded:Connect(cache.registerRipple))
    table.insert(cache.rippleConnections, wsConn)
    local wsRemConn = hub.track(workspace.ChildRemoved:Connect(cache.unregisterRipple))
    table.insert(cache.rippleConnections, wsRemConn)

    -- 3. Scan direct CowWorld children if present (~20 instances)
    local cWorld = cache.cowWorldRef and cache.cowWorldRef.Parent and cache.cowWorldRef or workspace:FindFirstChild("CowWorld")
    if cWorld then
        for _, child in ipairs(cWorld:GetChildren()) do
            cache.registerRipple(child)
        end
        local cwConn = hub.track(cWorld.ChildAdded:Connect(cache.registerRipple))
        table.insert(cache.rippleConnections, cwConn)
        local cwRemConn = hub.track(cWorld.ChildRemoved:Connect(cache.unregisterRipple))
        table.insert(cache.rippleConnections, cwRemConn)
    end
end

-- Lightweight background caching for Aura Mobs (Snakes & Spiders) strictly under their clearings
function cache.cacheBackgroundElements()
    if cache.isCachingBackground then return end
    cache.isCachingBackground = true

    if farm.autoChompMobs or dodge.auto then
        table.clear(cache.activeAuraMobs)
        table.clear(cache.mithrilCaveMobSet)
        local resources = getResourcesFolder()

        if resources then
            for _, clearing in ipairs(resources:GetChildren()) do
                if clearing.Name == "MithrilCaveSpiders" or string.find(clearing.Name, "Spider", 1, true) or string.find(clearing.Name, "Cave", 1, true) then
                    for _, chamber in ipairs(clearing:GetChildren()) do
                        dodge.collectSpidersFromChamber(chamber)
                    end
                else
                    for _, v in ipairs(clearing:GetChildren()) do
                        local name = v.Name
                        local isMob = (string.find(name, "Snake", 1, true) or string.find(name, "Spider", 1, true))
                        if isMob and (v:IsA("Model") or v:IsA("BasePart")) then
                            if dodge.isMobAlive(v) then
                                table.insert(cache.activeAuraMobs, v)
                            end
                        end
                    end
                    local name = clearing.Name
                    local isMob = (string.find(name, "Snake", 1, true) or string.find(name, "Spider", 1, true))
                    if isMob and (clearing:IsA("Model") or clearing:IsA("BasePart")) then
                        if dodge.isMobAlive(clearing) and not table.find(cache.activeAuraMobs, clearing) then
                            table.insert(cache.activeAuraMobs, clearing)
                        end
                    end
                end
            end
        end

        local mithrilFolder = cache.getMithrilCaveSpidersFolder()
        if mithrilFolder and (not resources or not resources:FindFirstChild("MithrilCaveSpiders")) then
            for _, chamber in ipairs(mithrilFolder:GetChildren()) do
                dodge.collectSpidersFromChamber(chamber)
            end
        end

        -- Field raid enemies (NorthRiverRaidView actors with CowBiteTargetKind "RaidMob")
        if fieldraid.inRaid() then
            fieldraid.scan(os.clock(), true)
            for _, part in ipairs(fieldraid.mobs) do
                table.insert(cache.activeAuraMobs, part)
            end
        end
    else
        if #cache.activeAuraMobs > 0 then
            table.clear(cache.activeAuraMobs)
        end
        table.clear(cache.mithrilCaveMobSet)
    end

    cache.isCachingBackground = false
end


function cache.getRipplePosition(ripple)
    if not ripple or not ripple.Parent then
        cache.ripplePos[ripple] = nil
        return nil
    end
    local pos = cache.ripplePos[ripple]
    if pos then return pos end
    pos = ripple:IsA("Model") and ripple:GetPivot().Position or (ripple:IsA("BasePart") and ripple.Position)
    if pos then
        cache.ripplePos[ripple] = pos
    end
    return pos
end

function cache.isSpotAvailable(spot)
    if not spot or not spot.Parent then return false end
    local spotPos = cache.getSpotPosition(spot)
    if not spotPos then return false end

    -- 1. Check direct surface on spot first (fastest non-allocating check)
    local directSurface = spot:FindFirstChild("FishingWaterSurface")
    if directSurface and directSurface.Enabled then
        return true
    end

    -- 2. Check direct ripple child on spot
    local directRipple = spot:FindFirstChild("CowFishingWaterRipples") or spot:FindFirstChild("FishingWaterRipples")
    if directRipple and directRipple.Parent then
        local surfaceGui = directRipple:FindFirstChild("FishingWaterSurface")
        if (surfaceGui and surfaceGui.Enabled) or not surfaceGui then
            return true
        end
    end

    -- 3. Check tracked active ripples (within 7 studs squared = 49 or descendant)
    for ripple, _ in pairs(cache.activeRipples) do
        if ripple and ripple.Parent then
            local ripplePos = cache.getRipplePosition(ripple)
            if ripplePos and (get3DDistanceSq(spotPos, ripplePos) <= 49 or ripple:IsDescendantOf(spot)) then
                local surfaceGui = ripple:FindFirstChild("FishingWaterSurface")
                if (surfaceGui and surfaceGui.Enabled) or not surfaceGui then
                    return true
                end
            end
        else
            cache.activeRipples[ripple] = nil
            cache.ripplePos[ripple] = nil
        end
    end

    return false
end

function penESP.update()
    if penESP.show and farm.on and farm.anchorPos then
        if not penESP.visualizer then
            penESP.visualizer = Instance.new("Part")
            penESP.visualizer.Name = "CowPenESP"
            penESP.visualizer.Anchored = true
            penESP.visualizer.CanCollide = false
            penESP.visualizer.Shape = Enum.PartType.Cylinder
            penESP.visualizer.Material = Enum.Material.Neon
            penESP.visualizer.Color = Color3.fromRGB(255, 105, 180)
            penESP.visualizer.Transparency = 0.85
            penESP.visualizer.CastShadow = false
            penESP.visualizer.Parent = workspace
        end
        penESP.visualizer.Size = Vector3.new(0.5, farm.radius * 2, farm.radius * 2)
        penESP.visualizer.CFrame = CFrame.new(farm.anchorPos) * CFrame.Angles(0, 0, math.rad(90))
    else
        if penESP.visualizer then
            pcall(function() penESP.visualizer:Destroy() end)
            penESP.visualizer = nil
        end
    end
end

-- Helper to identify team chest models
do
    local function isTeamChest(inst)
        if not inst then return false end
        -- DescendantAdded fires thousands of times a second (grass): reject on name before IsA / string.lower
        if not string.find(inst.Name, "[Cc][Hh][Ee][Ss][Tt]") then return false end
        if not (inst:IsA("Model") or inst:IsA("BasePart")) then return false end
        local parent = inst.Parent
        if parent and parent:IsA("Model") then
            local pLower = string.lower(parent.Name)
            if string.find(pLower, "teamchest", 1, true) or string.find(pLower, "team_chest", 1, true) then
                return false
            end
        end
        local lowerName = string.lower(inst.Name)
        return string.find(lowerName, "teamchest", 1, true) ~= nil or string.find(lowerName, "team_chest", 1, true) ~= nil
    end

    -- Remove a specific chest ESP visual
    function chestESP.removeVisual(model)
        local visual = chestESP.visuals[model]
        if not visual then return end
        if visual.ancestryConn then
            pcall(function() visual.ancestryConn:Disconnect() end)
        end
        if visual.highlight then
            pcall(function() visual.highlight:Destroy() end)
        end
        if visual.billboard then
            pcall(function() visual.billboard:Destroy() end)
        end
        chestESP.visuals[model] = nil
    end

    -- Cleanup all chest ESP instances
    function chestESP.cleanup()
        if chestESP.espConn then
            pcall(function() chestESP.espConn:Disconnect() end)
            chestESP.espConn = nil
        end
        for model in pairs(chestESP.visuals) do
            chestESP.removeVisual(model)
        end
        table.clear(chestESP.visuals)
        table.clear(chestESP.pending)
    end

    -- Attach ESP to a loaded chest model/part
    function chestESP.attach(trackedChest)
        if not chestESP.show or not trackedChest or not trackedChest.Parent then return end
        if chestESP.visuals[trackedChest] then return end

        local chestPart = trackedChest:IsA("Model") and (trackedChest.PrimaryPart or trackedChest:FindFirstChildWhichIsA("BasePart")) or (trackedChest:IsA("BasePart") and trackedChest)
        if not chestPart then
            chestPart = trackedChest:FindFirstChildWhichIsA("BasePart", true)
        end
        if not chestPart then
            chestESP.pending[trackedChest] = true
            return
        end
        chestESP.pending[trackedChest] = nil

        local highlight = Instance.new("Highlight")
        highlight.Name = "ChestHighlight"
        highlight.Adornee = trackedChest
        highlight.FillColor = Color3.fromRGB(255, 215, 0)
        highlight.FillTransparency = 0.5
        highlight.OutlineColor = Color3.fromRGB(255, 255, 255)
        highlight.OutlineTransparency = 0
        highlight.Parent = trackedChest

        local billboard = Instance.new("BillboardGui")
        billboard.Name = "ChestESPText"
        billboard.Adornee = chestPart
        billboard.Size = UDim2.new(0, 150, 0, 50)
        billboard.StudsOffset = Vector3.new(0, 3, 0)
        billboard.AlwaysOnTop = true

        local textLabel = Instance.new("TextLabel")
        textLabel.Name = "Label"
        textLabel.Size = UDim2.new(1, 0, 1, 0)
        textLabel.BackgroundTransparency = 1
        textLabel.TextColor3 = Color3.fromRGB(255, 215, 0)
        textLabel.TextStrokeTransparency = 0
        textLabel.TextSize = 14
        textLabel.Font = Enum.Font.GothamBold
        local displayName = (trackedChest.Name == "LocalTeamChest" or trackedChest.Name == "TeamChest") and "Team Chest" or trackedChest.Name
        textLabel.Text = "📦 " .. displayName
        textLabel.Parent = billboard

        billboard.Parent = trackedChest

        local visual = {
            highlight = highlight,
            billboard = billboard,
            label = textLabel,
            chestPart = chestPart,
            displayName = displayName,
            lastDist = -1,
            ancestryConn = nil,
        }

        visual.ancestryConn = trackedChest.AncestryChanged:Connect(function(_, parent)
            if not parent then
                chestESP.removeVisual(trackedChest)
            end
        end)

        chestESP.visuals[trackedChest] = visual
    end

    -- Dynamic load/unload watcher for TeamChest models
    function chestESP.update()
        if chestESP.show then
            for _, desc in ipairs(workspace:GetDescendants()) do
                if isTeamChest(desc) then
                    chestESP.attach(desc)
                end
            end

            if not chestESP.descendantAddedConn then
                chestESP.descendantAddedConn = hub.track(workspace.DescendantAdded:Connect(function(desc)
                    if chestESP.show and isTeamChest(desc) then
                        task.wait(0.1)
                        chestESP.attach(desc)
                    end
                end))
            end

            if not chestESP.descendantRemovingConn then
                chestESP.descendantRemovingConn = hub.track(workspace.DescendantRemoving:Connect(function(desc)
                    if chestESP.visuals[desc] then
                        chestESP.removeVisual(desc)
                    end
                end))
            end

            if not chestESP.espConn then
                local lastChestUpdate = 0
                local lastScan = 0
                chestESP.espConn = hub.track(RunService.Heartbeat:Connect(function()
                    if not chestESP.show then
                        chestESP.cleanup()
                        return
                    end
                    local now = os.clock()
                    if now - lastScan > 2.0 then
                        lastScan = now
                        for _, child in ipairs(workspace:GetChildren()) do
                            if isTeamChest(child) and not chestESP.visuals[child] then
                                chestESP.attach(child)
                            end
                        end
                        for pendingChest in pairs(chestESP.pending) do
                            if pendingChest.Parent and not chestESP.visuals[pendingChest] then
                                chestESP.attach(pendingChest)
                            else
                                chestESP.pending[pendingChest] = nil
                            end
                        end
                    end

                    if now - lastChestUpdate > 0.1 then
                        lastChestUpdate = now
                        local rPos = getRootPos(root)
                        if rPos then
                            for trackedChest, visual in pairs(chestESP.visuals) do
                                if not trackedChest or not trackedChest.Parent or not visual.chestPart or not visual.chestPart.Parent then
                                    chestESP.removeVisual(trackedChest)
                                else
                                    local dist = math.floor(get2DDistance(rPos, visual.chestPart.Position))
                                    if dist ~= visual.lastDist then
                                        visual.lastDist = dist
                                        visual.label.Text = "📦 " .. visual.displayName .. "\n[" .. dist .. " studs]"
                                    end
                                end
                            end
                        end
                    end
                end))
            end
        else
            if chestESP.descendantAddedConn then
                pcall(function() chestESP.descendantAddedConn:Disconnect() end)
                chestESP.descendantAddedConn = nil
            end
            if chestESP.descendantRemovingConn then
                pcall(function() chestESP.descendantRemovingConn:Disconnect() end)
                chestESP.descendantRemovingConn = nil
            end
            if chestESP.childAddedConn then
                pcall(function() chestESP.childAddedConn:Disconnect() end)
                chestESP.childAddedConn = nil
            end
            if chestESP.childRemovedConn then
                pcall(function() chestESP.childRemovedConn:Disconnect() end)
                chestESP.childRemovedConn = nil
            end
            chestESP.cleanup()
        end
    end
end

