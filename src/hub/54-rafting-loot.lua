function rafting.lootSingleSite(targetSite)
    if not root or not targetSite or rafting.cancelLooting or rafting.isEndingVoyage then return false end
    local landPos = targetSite.LandPos or Vector3.new((targetSite.MinX + targetSite.MaxX) * 0.5, targetSite.FloorY + 2.5, (targetSite.MinZ + targetSite.MaxZ) * 0.5)

    -- Request stream replication for distant / unrendered clearings. In its own thread: the call yields, and
    -- the snapshot poll below already waits for the site.
    rafting.lootStep = "Stream " .. targetSite.Id
    task.spawn(pcall, function()
        local lp = game:GetService("Players").LocalPlayer
        if lp and lp.RequestStreamAroundAsync then
            lp:RequestStreamAroundAsync(landPos, 5)
        end
    end)

    rafting.lootStep = "Land " .. targetSite.Id
    if rafting.naturalMode then
        -- Natural mode: debark and walk from raft deck onto shore landing
        naturalWalkTo(landPos, 8.0, 3.5)
    else
        -- Teleport onto landing ground: triggers client/server to spawn LocalTeamChest
        stopCharacterVelocity()
        root.CFrame = CFrame.new(landPos.X, landPos.Y + 1.5, landPos.Z)
        root.Anchored = true
        if humanoid then
            humanoid:Move(Vector3.zero, false)
            humanoid:MoveTo(root.Position)
        end
        task.wait(0.25)
        root.Anchored = false
    end
    -- Paced landing settle: allows server physics to register touchdown and stream TeamChestSnapshot
    task.wait(0.5)

    -- Only this site's own snapshot names its chest. The LocalTeamChest model and the latest snapshot can still
    -- belong to the previous site, which opened the wrong chest and marked this one as looted.
    local chest, wasOpened
    rafting.lootStep = "Snapshot " .. targetSite.Id
    local pollStart = os.clock()
    while (os.clock() - pollStart) < 4.0 do
        if rafting.cancelLooting or rafting.isEndingVoyage then return false end
        chest, wasOpened = rafting.findSiteChest(targetSite.Id)
        if chest or wasOpened then break end
        task.wait(0.1)
    end

    local result = if wasOpened then "AlreadyOpen" else "NoSnapshot"
    local attempts = 0
    while chest and attempts < 3 and not (rafting.cancelLooting or rafting.isEndingVoyage or rafting.abortSweep) do
        attempts = attempts + 1
        rafting.lootStep = "Open " .. targetSite.Id
        local opened, detail = rafting.openChest(chest)
        result = detail
        if not opened then
            -- A second chest at the site still gets its own try, but this one has used up its positions
            break
        end
        task.wait(0.2)
        chest, wasOpened = rafting.findSiteChest(targetSite.Id)
    end
    rafting.telemetryEvent("TeamChestResult", { Site = targetSite.Id, Result = result })

    local looted = (not chest) and (wasOpened or result == "Opened" or result == "AlreadyClaimed")
    if looted then
        rafting.lootedChestSites[targetSite.Id] = true
        rafting.visitedSites[targetSite.Id] = true
        -- Dailies single-chest voyage: lets the owner end the run after this chest
        if rafting.onChestLooted then pcall(rafting.onChestLooted, targetSite.Id) end
    end
    return looted
end

function rafting.findSiteChest(siteId)
    local chestSnap = rafting.chestSnapshots and rafting.chestSnapshots[siteId]
    if not chestSnap or not chestSnap.Chests then return nil, false end
    local anyOpened = false
    for _, chest in ipairs(chestSnap.Chests) do
        if not chest.Opened and not (rafting.chestRewards and rafting.chestRewards[chest.Id]) then
            return chest, false
        end
        anyOpened = true
    end
    return nil, anyOpened
end

-- Waits for the server's answer to a chest request. Returns "Opened", "AlreadyClaimed", "Retry", "Abort" or nil.
function rafting.awaitChestOutcome(chest, timeout)
    local start = os.clock()
    while (os.clock() - start) < timeout do
        if rafting.chestRewards[chest.Id] then return "Opened" end
        local chestSnap = rafting.chestSnapshots[rafting.siteIdOfChest(chest)]
        if chestSnap and chestSnap.Chests then
            for _, known in ipairs(chestSnap.Chests) do
                if known.Id == chest.Id and known.Opened then return "Opened" end
            end
        end
        local notice = rafting.lastChestNotice
        if notice then
            if rafting.CHEST_DONE_NOTICES[notice] then return "AlreadyClaimed" end
            if rafting.CHEST_RETRY_NOTICES[notice] then return "Retry" end
            if rafting.CHEST_ABORT_NOTICES[notice] then return "Abort" end
        end
        task.wait(0.08)
    end
    return nil
end

function rafting.siteIdOfChest(chest)
    return string.match(tostring(chest.Id), ":([^:]+):%d+$") or ""
end

-- Height of the root above the floor when the cow stands: ~4.8 on grass in the voyage logs
function rafting.cowStandHeight()
    local height = nil
    pcall(function()
        if humanoid and root and root:IsA("BasePart") and humanoid.HipHeight > 0 then
            height = humanoid.HipHeight + root.Size.Y * 0.5
        end
    end)
    if not height or height < 2.5 or height > 8 then height = 4.8 end
    return height
end

-- Places the cow standing on the chest's ground, facing it. The old spot was 1.5 above the chest pivot, which
-- is the ground itself, so the cow spawned ~3 studs into the floor and physics ejected it, often down under
-- the map: 98 of the logged ChestBlocked answers came with the cow FallingDown below ground.
function rafting.placeCowAtChest(chest, standPos)
    stopCharacterVelocity()
    local chestPos = chest.CFrame.Position
    root.CFrame = CFrame.lookAt(standPos, Vector3.new(chestPos.X, standPos.Y, chestPos.Z))
    if humanoid then
        pcall(function()
            local state = humanoid:GetState()
            if state == Enum.HumanoidStateType.FallingDown or state == Enum.HumanoidStateType.Ragdoll
                or state == Enum.HumanoidStateType.Freefall or state == Enum.HumanoidStateType.Physics then
                humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
            end
        end)
        humanoid:Move(Vector3.zero, false)
        humanoid:MoveTo(root.Position)
    end
end

-- Stands beside the chest and opens it, trying other sides if the server says the spot is blocked or too far.
-- Only a reward, an opened snapshot or a "claimed" notice counts as done.
function rafting.openChest(chest)
    local remotes = cowRemotes or (game:GetService("ReplicatedStorage"):FindFirstChild("CowGame") and game.ReplicatedStorage.CowGame:FindFirstChild("Remotes"))
    local teamChestReq = remotes and remotes:FindFirstChild("TeamChestRequest")
    local standOffsets = { CFrame.new(0, 0, 3.5), CFrame.new(3.5, 0, 0), CFrame.new(-3.5, 0, 0), CFrame.new(0, 0, -3.5) }
    local groundY = tonumber(chest.GroundY) or chest.CFrame.Position.Y

    for _, offset in ipairs(standOffsets) do
        if rafting.cancelLooting or rafting.isEndingVoyage or not root then return false, "Cancelled" end
        local standHeight = rafting.cowStandHeight()
        local flat = (chest.CFrame * offset).Position
        local standPos = Vector3.new(flat.X, groundY + standHeight + 0.3, flat.Z)
        if rafting.naturalMode then
            naturalWalkTo(standPos, 8.0, 3.0)
        else
            rafting.placeCowAtChest(chest, standPos)
        end
        -- Paced chest settle: the server must see the new position before the request arrives
        task.wait(0.7)
        -- Sank or knocked over anyway: put it back on its feet before asking
        if not rafting.naturalMode and root and root.Position.Y < groundY + standHeight - 1.5 then
            rafting.placeCowAtChest(chest, standPos)
            task.wait(0.5)
        end

        rafting.lastChestNotice = nil
        local outcome = nil
        local model = workspace:FindFirstChild("LocalTeamChest", true)
        if model and model:IsA("Model") and (model:GetPivot().Position - chest.CFrame.Position).Magnitude < 8
            and triggerChestNatively(model) then
            outcome = rafting.awaitChestOutcome(chest, 1.0)
        end
        if not outcome and teamChestReq then
            pcall(function() teamChestReq:FireServer(chest.Id) end)
            outcome = rafting.awaitChestOutcome(chest, 1.5)
        end

        if outcome == "Opened" then
            task.wait(0.8) -- Wait for chest celebration / hat animation
            rafting.pollRewardGuiUntilDismissed(8.0)
            task.wait(0.4)
            return true, "Opened"
        elseif outcome == "AlreadyClaimed" then
            rafting.chestRewards[chest.Id] = true
            return true, "AlreadyClaimed"
        elseif outcome == "Abort" then
            rafting.abortSweep = true
            return false, tostring(rafting.lastChestNotice)
        end
    end
    return false, "NoResponse"
end

-- An error inside a spawned loot thread is otherwise silent and leaves isLootingChest set for good, which
-- also stops the steering and the dock watchdog. Two voyages sat docked at their first clearing this way.
function rafting.lootSiteGuarded(targetSite)
    local ok, result = pcall(rafting.lootSingleSite, targetSite)
    if not ok then
        rafting.telemetryEvent("RaftLootError", { Site = targetSite.Id, Step = rafting.lootStep, Error = tostring(result) })
        return false
    end
    return result
end

-- Backstop for a loot run that stalls anyway: past the deadline the cow is put back aboard and the raft sails on.
-- A full zone sweep takes about 30 s and a natural-mode walk about 25 s.
rafting.LOOT_DEADLINE = 90

function rafting.armLootDeadline(siteId)
    local run = (rafting.lootRun or 0) + 1
    rafting.lootRun = run
    rafting.lootStep = "Start"
    rafting.telemetryEvent("RaftLootStart", { Site = siteId, Sweep = rafting.collectAllLootChests and not rafting.naturalMode })
    task.delay(rafting.LOOT_DEADLINE, function()
        if rafting.lootRun ~= run then return end
        rafting.lootRun = run + 1
        rafting.abortSweep = true
        rafting.isLootingChest = false
        rafting.telemetryEvent("RaftLootTimeout", { Site = siteId, Step = rafting.lootStep })
        if rafting.enabled and rafting.isDockedState and not rafting.isEndingVoyage then
            local deck = rafting.getRaftDeck()
            if deck and root then placeCowAboveDeck(deck) end
            local rem = rafting.getRemote()
            if rem then pcall(function() rem:FireServer("Boarded") end) end
            rafting.isDockedState = false
            rafting.castOff()
        end
    end)
    return run
end

function rafting.sweepZoneChests(zoneNum, deck)
    if rafting.isLootingChest or not root or not zoneNum or rafting.cancelLooting or rafting.isEndingVoyage then return false end
    local curDeck = deck or rafting.getRaftDeck()
    if not curDeck then return false end
    local zoneList = zoneSites[zoneNum]
    if not zoneList then return false end

    local hasUnlooted = false
    for _, siteId in ipairs(zoneList) do
        if not rafting.lootedChestSites[siteId] then
            hasUnlooted = true
            break
        end
    end
    if not hasUnlooted then return false end

    rafting.isLootingChest = true
    rafting.abortSweep = false
    task.spawn(function()
        for _, siteId in ipairs(zoneList) do
            if rafting.cancelLooting or rafting.isEndingVoyage or rafting.abortSweep then break end
            local targetSite = rafting.sitesById[siteId] or (rafting.getClearingById and rafting.getClearingById(siteId))
            if not targetSite and rafting.allSites then
                for _, s in ipairs(rafting.allSites) do
                    if s.Id == siteId then targetSite = s break end
                end
            end
            if targetSite and not rafting.lootedChestSites[siteId] then
                rafting.statusText = string.format("Zone %d Sweep: Looting %s...", zoneNum, targetSite.Name or siteId)
                rafting.updateCards()
                rafting.lootSiteGuarded(targetSite)
                task.wait(0.4)
            end
        end

        local deckRef = rafting.getRaftDeck() or curDeck
        if deckRef and root and not rafting.cancelLooting and not rafting.isEndingVoyage then
            if rafting.naturalMode then
                rafting.statusText = "Boarding raft..."
                rafting.updateCards()
                naturalWalkTo(deckRef.Position, 8.0, 3.5)
                local cowRel = deckRef.CFrame:PointToObjectSpace(root.Position)
                if math.abs(cowRel.X) > 5.5 or math.abs(cowRel.Z) > 13.0 or cowRel.Y < -0.5 then
                    humanoid.Jump = true
                    naturalWalkTo(deckRef.Position, 3.0, 2.5)
                end
                task.wait(0.4)
                rafting.dismissChestRewardGui()
            else
                placeCowAboveDeck(deckRef)
                task.wait(0.4)
                rafting.dismissChestRewardGui()
            end
            local rem = rafting.getRemote()
            if rem then pcall(function() rem:FireServer("Boarded") end) end
        end

        rafting.isLootingChest = false
    end)
    return true
end

function rafting.findStation(snap, stationId)
    for _, station in ipairs((snap and snap.RepairStations) or {}) do
        if station.Id == stationId then return station end
    end
    return nil
end

-- The damaged station closest to where the cow already is, so steering is disturbed least
function rafting.pickDamagedStation(snap, cowRel)
    local best, bestDist = nil, math.huge
    for _, station in ipairs((snap and snap.RepairStations) or {}) do
        if station.Damaged and station.Id and typeof(station.Offset) == "Vector3" then
            local dist = math.abs(station.Offset.X - cowRel.X) + math.abs(station.Offset.Z - cowRel.Z)
            if dist < bestDist then
                best, bestDist = station, dist
            end
        end
    end
    return best
end

-- Energy to reach the sea at the current speed, plus enough left to leave a dock
function rafting.energyReserve(posX, snap)
    local cfg = rafting.gameConfig()
    local speed = math.max((snap and snap.Speed) or 0, 10)
    return math.max(0, 6594.58 - posX) / speed * cfg.EnergyDrainPerSecond + cfg.MinContinueEnergy
end

function rafting.gameConfig()
    if rafting.configCache then return rafting.configCache end
    local cfg = { EnergyDrainPerSecond = 0.75, MinContinueEnergy = 15, RepairHeartbeatSeconds = 0.18, RepairRange = 6.5 }
    pcall(function()
        local live = require(game:GetService("ReplicatedStorage").CowGame.Shared.RaftingConfig)
        for key in pairs(cfg) do
            if type(live[key]) == "number" then cfg[key] = live[key] end
        end
    end)
    rafting.configCache = cfg
    return cfg
end

function rafting.isHealthLow(hp, maxHp)
    -- The slider is in raft health, which is too little on a raft with hundreds of it
    return hp > 0 and hp <= math.max(rafting.emergencyReturnHp or 25, (maxHp or 0) * 0.15)
end

-- Runs in the looting thread, with the cow back aboard and the raft stopped.
function rafting.repairAtDock()
    if not rafting.autoRepair or os.clock() < (rafting.repairBlockedUntil or 0) then return end
    local rem = rafting.getRemote()
    if not rem then return end
    local cfg = rafting.gameConfig()

    for _ = 1, 4 do
        local snap = rafting.currentSnapshot
        local deck = rafting.getRaftDeck()
        if not snap or snap.Status ~= "Docked" or not deck or not root then break end
        if (snap.Health or 0) >= (snap.MaxHealth or 1) * 0.9 then break end
        if (snap.Energy or 0) < cfg.MinContinueEnergy + (snap.RepairEnergyCost or 5) + 30 then break end
        local cowRel = deck.CFrame:PointToObjectSpace(root.Position)
        local station = rafting.pickDamagedStation(snap, cowRel)
        if not station then break end

        rafting.statusText = string.format("Patching split beam %s...", tostring(station.Id))
        rafting.updateCards()
        stopCharacterVelocity()
        root.CFrame = deck.CFrame * CFrame.new(station.Offset.X, 5.4, station.Offset.Z)
        if humanoid then
            humanoid:Move(Vector3.zero, false)
            humanoid:MoveTo(root.Position)
        end
        task.wait(0.3)

        local before = snap.Health
        local finished = false
        pcall(function() rem:FireServer("RepairBegin", station.Id) end)
        local start = os.clock()
        while (os.clock() - start) < 5.0 and rafting.enabled and not rafting.cancelLooting do
            task.wait(cfg.RepairHeartbeatSeconds)
            pcall(function() rem:FireServer("RepairHeld", station.Id) end)
            local current = rafting.findStation(rafting.currentSnapshot, station.Id)
            if not current or not current.Damaged then
                finished = true
                break
            end
        end
        pcall(function() rem:FireServer("RepairRelease", station.Id) end)
        task.wait(0.3)
        rafting.telemetryEvent("RaftRepair", { Station = station.Id, Docked = true, Finished = finished,
            Before = before, After = rafting.currentSnapshot and rafting.currentSnapshot.Health })
        if not finished then
            -- Most likely out of driftwood. Do not hold up the voyage retrying.
            rafting.repairBlockedUntil = os.clock() + 60
            break
        end
    end

    local deckRef = rafting.getRaftDeck()
    if deckRef and root and not rafting.naturalMode then placeCowAboveDeck(deckRef) end
end

-- Patches while sailing: the cow only moves along the deck to the station's row. X stays with steering,
-- and the station stays in range across the whole steering width.
function rafting.stepRepairUnderway(snap, deck, posX, allowed)
    local rem = rafting.getRemote()
    local held = rafting.heldRepair
    local now = os.clock()
    local cfg = rafting.gameConfig()
    if held then
        local station = rafting.findStation(snap, held.Id)
        local timedOut = (now - held.StartedAt) > 6
        if not allowed or timedOut or not station or not station.Damaged then
            if rem then pcall(function() rem:FireServer("RepairRelease", held.Id) end) end
            rafting.telemetryEvent("RaftRepair", { Station = held.Id, Docked = false, Finished = not (station and station.Damaged),
                Before = held.Before, After = snap.Health })
            if timedOut then rafting.repairBlockedUntil = now + 60 end
            rafting.heldRepair = nil
            rafting.targetDeckZ = 0
        elseif rem and (now - held.LastPulseAt) >= cfg.RepairHeartbeatSeconds then
            held.LastPulseAt = now
            pcall(function() rem:FireServer("RepairHeld", held.Id) end)
        end
        return
    end

    rafting.targetDeckZ = 0
    if not rafting.autoRepair or not allowed or not rem or not root or now < (rafting.repairBlockedUntil or 0) then return end
    if (snap.Health or 0) >= (snap.MaxHealth or 1) * 0.7 then return end
    if (snap.Energy or 0) < rafting.energyReserve(posX, snap) + (snap.RepairEnergyCost or 5) + 10 then return end

    local cowRel = deck.CFrame:PointToObjectSpace(root.Position)
    local station = rafting.pickDamagedStation(snap, cowRel)
    if not station then return end
    rafting.targetDeckZ = station.Offset.Z
    local offX, offZ = station.Offset.X - cowRel.X, station.Offset.Z - cowRel.Z
    if math.sqrt(offX * offX + offZ * offZ) <= cfg.RepairRange - 0.5 then
        pcall(function() rem:FireServer("RepairBegin", station.Id) end)
        rafting.heldRepair = { Id = station.Id, StartedAt = now, LastPulseAt = now, Before = snap.Health }
    end
end

function rafting.lootReachChests(dockSite, deck)
    if rafting.isLootingChest or not root or not dockSite then return end
    local curDeck = deck or rafting.getRaftDeck()
    if not curDeck then return end

    task.spawn(function()
        local run = rafting.armLootDeadline(dockSite.Id)
        local zoneNum = siteZoneMap[dockSite.Id] or (dockSite.FjordLevel and math.clamp(dockSite.FjordLevel, 1, 4)) or 1

        if rafting.collectAllLootChests and not rafting.naturalMode then
            rafting.sweepZoneChests(zoneNum, curDeck)
            while rafting.isLootingChest do task.wait(0.2) end
        else
            -- Loot ONLY the clearing where the raft is physically docked
            if not rafting.lootedChestSites[dockSite.Id] then
                rafting.isLootingChest = true
                rafting.statusText = string.format("Looting %s...", dockSite.Name or dockSite.Id)
                rafting.updateCards()
                rafting.lootSiteGuarded(dockSite)
                task.wait(0.5)

                local deckRef = rafting.getRaftDeck() or curDeck
                if deckRef and root and not rafting.cancelLooting and not rafting.isEndingVoyage then
                    if rafting.naturalMode then
                        rafting.statusText = "Boarding raft..."
                        rafting.updateCards()
                        naturalWalkTo(deckRef.Position, 8.0, 3.5)
                    else
                        placeCowAboveDeck(deckRef)
                    end
                    task.wait(0.4)
                    rafting.dismissChestRewardGui()
                    local rem = rafting.getRemote()
                    if rem then pcall(function() rem:FireServer("Boarded") end) end
                end
                rafting.isLootingChest = false
            end
        end

        -- Past the deadline the raft has already sailed on without this run
        if rafting.lootRun ~= run then return end
        rafting.lootRun = run + 1
        rafting.telemetryEvent("RaftLootDone", { Site = dockSite.Id, Step = rafting.lootStep })

        -- Still flagged as looting, so the dock watchdog cannot cast off mid-patch
        rafting.isLootingChest = true
        pcall(rafting.repairAtDock)
        rafting.isLootingChest = false

        -- Check emergency docked: if health low or adrift, return to shore now that chests are looted.
        -- Below the energy needed to leave, the server will not let the raft continue either.
        local snap = rafting.currentSnapshot
        local isEmergency = rafting.emergencyDocked
            or (snap and snap.Health and rafting.isHealthLow(snap.Health, snap.MaxHealth))
            or (snap and snap.Adrift == true)
            or (snap and snap.Energy and snap.Energy < rafting.gameConfig().MinContinueEnergy)

        if isEmergency then
            rafting.emergencyDocked = false
            rafting.statusText = string.format("Emergency docked at %s: chests looted! Returning to shore...", dockSite.Id or "Clearing")
            rafting.updateCards()
            Window:Notify({
                Title = "Rafting Emergency",
                Content = "Emergency docked: chests looted! Returning to shore...",
                Duration = 4
            })
            task.wait(0.6)
            rafting.endVoyage()
            return
        end

        -- Resume voyage
        if rafting.autoContinueFromDock or rafting.autoLoop or rafting.voyage then
            local waitSecs = rafting.dockMaxWaitSeconds or 4
            rafting.statusText = string.format("Docked at %s. Reach cleared! Resuming in %ds...", dockSite.Id, waitSecs)
            rafting.updateCards()
            task.delay(waitSecs, function()
                if rafting.enabled and (rafting.status == "Docked" or rafting.isDockedState) and not rafting.isLootingChest then
                    rafting.isDockedState = false
                    rafting.castOff()
                end
            end)
        else
            rafting.statusText = string.format("Docked at %s. All chests in reach looted! Click 'Sail Now' to resume.", dockSite.Id)
            rafting.updateCards()
        end
    end)
end

rafting.lootSiteChest = rafting.lootReachChests

