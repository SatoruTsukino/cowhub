function rafting.getLaunchTarget()
    local fjord = workspace:FindFirstChild("FjordRafting") or (workspace:FindFirstChild("CowWorld") and workspace.CowWorld:FindFirstChild("FjordRafting"))
    if fjord then
        local construct = fjord:FindFirstChild("ConstructionLaunch")
        if construct and construct:IsA("BasePart") then
            local prompt = construct:FindFirstChildWhichIsA("ProximityPrompt")
            return construct, prompt, construct.CFrame * CFrame.new(0, 3.5, 0)
        end
        local launch = fjord:FindFirstChild("Launch")
        if launch and launch:IsA("BasePart") then
            local prompt = launch:FindFirstChildWhichIsA("ProximityPrompt")
            return launch, prompt, launch.CFrame * CFrame.new(0, 3.5, 0)
        end
    end
    return nil, nil, CFrame.new(-240.12, 705.5, 12.35)
end

-- Server status of the voyage the cow is on: Boarding, Ready, Departing, Travelling, Docked or nil
function rafting.serverStatus()
    return Players.LocalPlayer:GetAttribute("CowRaftingStatus")
end

-- Starts a voyage and stays with it until the raft is under way. Returns false and the reason if it isn't.
-- "Start" only needs the cow at the launch: no prompt, no key, no focused window.
rafting.START_TRIES = 3
rafting.BOARD_LIMIT = 60 -- seconds; the game's own walk aboard takes about 5
function rafting.startVoyage()
    if not rafting.getRemote() then
        Window:Notify({ Title = "Error", Content = "RaftingRequest remote not found.", Duration = 4 })
        return false, "RaftingRequest remote not found"
    end
    rafting.enabled = true
    rafting.cancelLooting = false
    rafting.isLootingChest = false
    rafting.sessionId = nil
    rafting.deckPart = nil
    rafting.raftModel = nil
    rafting.isCastingOff = false
    rafting.lastCastOffTime = nil
    rafting.visitedSites = {}
    rafting.isDockedState = false
    rafting.currentDockSite = nil
    rafting.incomingRocks = {}
    rafting.isEvadingRock = false
    rafting.lastLootedSite = nil
    rafting.currentSnapshot = nil
    rafting.targetDeckX = 0
    rafting.lastProgressPos = nil
    rafting.lastProgressX = nil
    rafting.lastProgressTime = 0
    rafting.stuckDuration = 0
    rafting.isUnsticking = false
    rafting.unstickDirection = 0
    rafting.unstickStartTime = 0
    rafting.isSelfCorrecting = false
    rafting.abandonedSiteId = nil
    rafting.coveDislodgeUntil = nil
    rafting.isEndingVoyage = false
    rafting.emergencyDocked = false
    rafting.isSailing = false
    rafting.initClientListener()

    local function fail(reason)
        rafting.telemetryEvent("RaftBoardingFailed", { Reason = reason, Deck = rafting.getRaftDeck() ~= nil })
        rafting.releaseMuster()
        rafting.onSessionEnded(reason)
        return false, reason
    end

    for try = 1, rafting.START_TRIES do
        if rafting.onTeam() or not rafting.enabled then break end
        rafting.statusText = "Going to the Harbour launch..."
        rafting.updateCards()
        local part, _, launchCF = rafting.getLaunchTarget()
        local at = part and part.Position or launchCF.Position
        if not root or (root.Position - at).Magnitude > 12 or try > 1 then
            if not caravan.land(launchCF, 30) then return fail("Couldn't reach the Harbour launch") end
        end
        task.wait(1) -- the server has to see the cow there first
        rafting.statusText = "Launching the raft..."
        rafting.updateCards()
        rafting.fireRemoteSafely("Start", nil, 1.0)
        local t0 = os.clock()
        while not rafting.onTeam() and os.clock() - t0 < 10 do task.wait(0.2) end
    end
    if not rafting.onTeam() then return fail("The raft yard didn't launch a raft") end

    rafting.startSteeringLoop()
    rafting.statusText = "Boarding the raft..."
    rafting.updateCards()
    local t0 = os.clock()
    while rafting.enabled and rafting.onTeam() and os.clock() - t0 < rafting.BOARD_LIMIT do
        local status, waited = rafting.serverStatus(), os.clock() - t0
        if status == "Travelling" or status == "Departing" or status == "Docked" then
            rafting.isSailing = true
            rafting.status = "Travelling"
            rafting.statusText = "Voyage underway! Steering engaged..."
            rafting.updateCards()
            return true
        elseif status == "Ready" then
            rafting.fireRemoteSafely("Sail", nil, 2.0)
            if waited > 30 then triggerRaftingCommand("Continue") end
        elseif waited > 14 then
            -- The game's walk aboard got stuck: skip it, then put the cow on the deck ourselves
            rafting.fireRemoteSafely("BoardSkip", nil, 5.0)
            if waited > 22 then ensureCowOnDeck(rafting.getRaftDeck(), 2.0) end
        end
        task.wait(0.3)
    end
    return fail(rafting.enabled and "Boarding failed: never got aboard" or "Voyage start cancelled")
end

-- Leave a session that is still mustering (not under way): only Cancel releases the raft team
function rafting.releaseMuster()
    local lp = Players.LocalPlayer
    local status = rafting.serverStatus()
    if lp and lp:GetAttribute("CowRaftingTeam") ~= nil and (status == nil or status == "Boarding" or status == "Ready") then
        rafting.fireRemoteSafely("Cancel", nil, 1.0)
        local t0 = os.clock()
        while lp:GetAttribute("CowRaftingTeam") ~= nil and os.clock() - t0 < 5 do task.wait(0.25) end
        return lp:GetAttribute("CowRaftingTeam") == nil
    end
    return true
end

function rafting.rescue(oldDeck)
    if root then
        local rPos = root.Position
        local inRiver = (rPos.X > 50) or (rPos.Y < 703.0) or (humanoid and humanoid.FloorMaterial == Enum.Material.Water)
        if inRiver then
            local deck = (not rafting.isEndingVoyage) and (rafting.getRaftDeck() or oldDeck)
            if deck and deck.Parent and (root.Position - deck.Position).Magnitude <= 35.0 then
                placeCowAboveDeck(deck)
                safeNotify({ Title = "Rafting Recovered", Content = "Returned safely to boat deck.", Duration = 3 })
            else
                rafting.teleportToRaftYard()
                safeNotify({ Title = "River Failsafe", Content = "Rescued from river! Returned to dock.", Duration = 3 })
            end
        end
    end
end

function rafting.onSessionEnded(reason)
    rafting.telemetryEvent("SessionEnded", reason)
    rafting.telemetryFlush(true)
    rafting.isSailing = false
    rafting.isEndingVoyage = false
    rafting.cancelLooting = true
    rafting.isLootingChest = false
    rafting.isDockedState = false
    rafting.emergencyDocked = false
    rafting.currentSnapshot = nil
    rafting.status = "Idle"
    rafting.visitedSites = {}
    rafting.currentDockSite = nil
    rafting.lastDepartSite = nil
    rafting.heldRepair = nil
    rafting.targetDeckZ = 0
    rafting.incomingRocks = {}
    rafting.isEvadingRock = false
    rafting.targetDeckX = 0
    rafting.lastSnapshotTime = nil
    rafting.lastProgressPos = nil
    rafting.lastProgressX = nil
    rafting.lastProgressTime = 0
    rafting.stuckDuration = 0
    rafting.isUnsticking = false
    rafting.unstickDirection = 0
    rafting.unstickStartTime = 0
    rafting.isSelfCorrecting = false
    rafting.abandonedSiteId = nil
    rafting.coveDislodgeUntil = nil
    local oldDeck = rafting.deckPart
    rafting.deckPart = nil
    rafting.raftModel = nil
    if not (rafting.autoLoop and rafting.enabled) then
        rafting.stopSteeringLoop()
    end

    -- River rescue failsafe: ensure player is never abandoned in river water
    rafting.rescuing = true -- a voyage isn't over before this is
    task.spawn(function()
        task.wait(0.5)
        rafting.rescue(oldDeck)
        rafting.rescuing = false
    end)

    if reason then
        rafting.statusText = reason
        local now = os.clock()
        if (now - (rafting.lastSessionEndNotify or 0)) > 3.0 then
            rafting.lastSessionEndNotify = now
            safeNotify({ Title = "Rafting Stopped", Content = reason, Duration = 4 })
        end
    else
        rafting.statusText = "Rafting session ended."
    end
    rafting.updateCards()
    rafting.scheduleLoopRestart()
end

-- The one place the auto loop starts the next voyage. Every ending (sea, Return, sinking, death, river rescue)
-- lands here, and a newer call replaces an older one, so an ending reported several times starts one voyage.
-- A start that does not produce a session (logged: the cow died and respawned elsewhere mid-start) is retried.
rafting.LOOP_RETRY_SECONDS = 30
function rafting.scheduleLoopRestart()
    if not (rafting.autoLoop and rafting.enabled) then return end
    local gen = (rafting.loopGen or 0) + 1
    rafting.loopGen = gen
    task.spawn(function()
        local function isCurrent()
            return rafting.loopGen == gen and rafting.autoLoop and rafting.enabled
        end
        task.wait(3)
        -- Until the server closes the session, the cow belongs on the raft: a Return can be refused mid-river,
        -- and the voyage then carries on with steering.
        while isCurrent() do
            local sessionLive = rafting.lastSessionSnapAt and (os.clock() - rafting.lastSessionSnapAt) < 4
            if not sessionLive or rafting.endedSessionId == rafting.sessionId then break end
            task.wait(0.5)
        end
        -- After a death, wait for the respawned character
        while isCurrent() and not (root and root.Parent and humanoid and humanoid.Health > 0) do
            task.wait(0.5)
        end
        if not isCurrent() then return end
        rafting.telemetryEvent("RaftLoopRestart", { Gen = gen })
        local attemptAt = os.clock()
        rafting.startVoyage()
        task.wait(rafting.LOOP_RETRY_SECONDS)
        if isCurrent() and (rafting.sessionSeenAt or 0) < attemptAt then
            rafting.telemetryEvent("RaftLoopRetry", { Gen = gen })
            rafting.scheduleLoopRestart()
        end
    end)
end

function rafting.endVoyage()
    if rafting.goingHome then -- already on the way: callers expect the raft to be home when this returns
        while rafting.goingHome do task.wait(0.2) end
        return
    end
    -- A muster (crew still on shore) needs Cancel, a voyage needs Return
    local team, status = Players.LocalPlayer:GetAttribute("CowRaftingTeam"), rafting.serverStatus()
    local session = rafting.sessionId
    rafting.cancelLooting = true
    if team ~= nil and (status == "Boarding" or status == "Ready") then
        rafting.releaseMuster()
    elseif team ~= nil then
        rafting.goingHome = true
        local ok, err = pcall(rafting.returnToLaunch, team)
        rafting.goingHome = false
        if not ok then rafting.telemetryEvent("RaftReturnError", tostring(err)) end
    end
    -- The server's RaftingEnded event may have closed it already
    if session == nil or rafting.endedSessionId ~= session then rafting.onSessionEnded("Voyage ended. Returned to shore.") end
end

-- RAFT HOME BEGIN (scripts/test_autopilot.py runs this block with stubs)
-- The server only takes the raft back at a shore ("Wait for a shoreline stop.") with the crew on deck. Mid-river the
-- raft steers on to the nearest shore first. Leaving it instead would sink it: the boat would be gone.
rafting.RETURN_LIMIT = 360
function rafting.returnToLaunch(team)
    local lp = Players.LocalPlayer
    local t0, tries = os.clock(), 0
    local wasEnabled = rafting.enabled
    rafting.enabled = true -- keeps the steering going
    rafting.initClientListener()
    while lp:GetAttribute("CowRaftingTeam") == team and os.clock() - t0 < rafting.RETURN_LIMIT do
        local snap = rafting.currentSnapshot
        local x = snap and snap.Frame and snap.Frame.Position.X or 0
        if farm.botCheckActive then
            task.wait(1)
        elseif rafting.serverStatus() == "Docked" or x >= 6590 then
            rafting.cancelLooting = true
            local deck = rafting.getRaftDeck()
            if deck and not rafting.isCowOnDeck(deck) then
                rafting.reboard()
                task.wait(1.5) -- the server has to see the cow aboard
            end
            tries += 1
            rafting.statusText = "Returning to the launch..."
            rafting.telemetryEvent("RaftReturn", { Try = tries, OnDeck = deck ~= nil and rafting.isCowOnDeck(deck) })
            rafting.fireRemoteSafely("Return", nil, 1.0)
            local sent = os.clock()
            while lp:GetAttribute("CowRaftingTeam") == team and os.clock() - sent < 5 do task.wait(0.2) end
        else
            -- Under way: the dock and snapshot handlers may have left the steering off
            rafting.isEndingVoyage, rafting.isDockedState, rafting.isLootingChest = false, false, false
            rafting.status, rafting.isSailing = "Travelling", true
            rafting.statusText = "Heading for the nearest shore to return..."
            rafting.startSteeringLoop()
            rafting.keepAboard()
            task.wait(0.5)
        end
    end
    rafting.enabled = wasEnabled
    if lp:GetAttribute("CowRaftingTeam") ~= team then return true end
    -- Give up on this raft: nothing may wait for it any longer
    rafting.strandedTeam = team
    rafting.telemetryEvent("RaftReturnFailed", { Team = tostring(team) })
    return false
end
-- RAFT HOME END

-- Puts the cow on the raft, wherever it is by now, and holds it there until the deck has loaded
function rafting.reboard()
    local t0 = os.clock()
    while os.clock() - t0 < 15 and rafting.onTeam() and not caravan.blocked() do
        local deck, snap = rafting.getRaftDeck(), rafting.currentSnapshot
        local frame = deck and deck.CFrame or snap and snap.Frame
        if not frame or not root then return false end
        if deck and isCowOnDeck(deck) and caravan.groundAt(root.Position) then return true end
        stopCharacterVelocity()
        root.CFrame = frame * CFrame.new(0, 6, 0)
        caravan.groundAt(frame.Position) -- asks for the area
        task.wait()
    end
    return false
end

-- A cow that died, fell in or was carried off belongs back on a raft that is under way
function rafting.keepAboard()
    local status = rafting.serverStatus()
    if (status ~= "Travelling" and status ~= "Departing") or rafting.isLootingChest or caravan.blocked() or not root then return end
    local deck, snap = rafting.getRaftDeck(), rafting.currentSnapshot
    local frame = deck and deck.CFrame or snap and snap.Frame
    local off = frame and (root.Position - frame.Position).Magnitude or 0
    if off <= 25 then rafting.offDeckAt = nil return end
    rafting.offDeckAt = rafting.offDeckAt or os.clock()
    if os.clock() - rafting.offDeckAt < 3 then return end -- the game lifts a swimming cow back by itself
    rafting.offDeckAt = nil
    rafting.telemetryEvent("RaftReboard", { Off = math.floor(off) })
    rafting.reboard()
end

-- RAFT DOCK BEGIN (scripts/test_autopilot.py runs this block with stubs)
-- Nothing arrives from the server while the raft lies at a shore, so this has its own clock: cast off again when
-- nobody is looting, and go home when the raft doesn't get away
rafting.DOCK_IDLE, rafting.DOCK_TRIES = 12, 4
function rafting.watchDock(run)
    if rafting.serverStatus() ~= "Docked" or rafting.isLootingChest or rafting.isCastingOff then
        if rafting.serverStatus() ~= "Docked" then run.dockTries = 0 end
        run.dockIdleAt = os.clock()
        return
    end
    if os.clock() - (run.dockIdleAt or os.clock()) < rafting.DOCK_IDLE then return end
    run.dockIdleAt = os.clock()
    run.dockTries = (run.dockTries or 0) + 1
    rafting.telemetryEvent("RaftDockIdle", { Try = run.dockTries })
    if run.dockTries > rafting.DOCK_TRIES then
        run.home = "couldn't leave the shore"
    else
        rafting.castOff()
    end
end
-- RAFT DOCK END

-- One whole voyage; returns when the raft is home (or lost) and the cow is free.
--   sites: set of site ids to stop at (nil = the Rafting tab's choice) · oneChest: go home after the first one
--   alive: false = bring the raft home now
-- Returns whether the raft got under way, how it ended, and the number of chests.
rafting.VOYAGE_LIMIT = 1200
function rafting.runVoyage(o)
    local run = { sites = o.sites, chests = 0 }
    rafting.voyage = run
    rafting.autoLoop = false
    local ok, sailed, why = pcall(function()
        if not run.sites then
            rafting.ensureDynamicSites()
            local any = false
            for _, site in ipairs(rafting.allSites or {}) do any = any or rafting.isSiteSelected(site) end
            if not any then run.sites = o.fallback end
        end
        rafting.onChestLooted = function(siteId)
            run.chests += 1
            if o.oneChest and (not run.sites or run.sites[siteId]) then run.home = "chest opened" end
        end
        if rafting.onTeam() then rafting.endVoyage() end -- a raft left over from before
        local started, reason = rafting.startVoyage()
        if not started then return false, reason end
        local t0 = os.clock()
        while rafting.onTeam() do
            if not o.alive() then
                run.home = "stopped"
            elseif not run.home and os.clock() - t0 > rafting.VOYAGE_LIMIT then
                run.home = "time limit"
            end
            if run.home then
                rafting.endVoyage()
                break
            end
            rafting.keepAboard()
            rafting.watchDock(run)
            task.wait(0.5)
        end
        return true, run.home or rafting.statusText
    end)
    local t0 = os.clock()
    while rafting.rescuing and os.clock() - t0 < 40 do task.wait(0.2) end
    rafting.onChestLooted = nil
    rafting.voyage = nil
    rafting.enabled = false
    pcall(rafting.stopSteeringLoop)
    if not ok then return false, "error: " .. tostring(sailed), run.chests end
    return sailed, why, run.chests
end

-- On a raft team the server still holds us to (a raft that would not return doesn't count)
function rafting.onTeam()
    local team = Players.LocalPlayer:GetAttribute("CowRaftingTeam")
    return team ~= nil and team ~= rafting.strandedTeam
end

function rafting.teleportToRaftYard()
    if root and char then
        stopCharacterVelocity()
        local _, _, targetCF = rafting.getLaunchTarget()
        if not caravan.land(targetCF, 30) then return end
        safeNotify({ Title = "Teleported", Content = "Teleported to Fjord Raft Launch Pad.", Duration = 3 })
    end
end

function rafting.teleportToDeck()
    local deck = rafting.getRaftDeck()
    if root and deck then
        placeCowAboveDeck(deck)
        safeNotify({ Title = "Teleported", Content = "Placed safely ~3 studs above raft deck.", Duration = 3 })
    else
        safeNotify({ Title = "Teleport Failed", Content = "Raft deck not found.", Duration = 3 })
    end
end

function rafting.initClientListener()
    if rafting.clientEventConn then return end
    local clientEvent = cowRemotes and cowRemotes:FindFirstChild("ClientEvent")
    if not clientEvent then
        pcall(function()
            local cg = game:GetService("ReplicatedStorage"):WaitForChild("CowGame", 2)
            local rem = cg and cg:WaitForChild("Remotes", 2)
            clientEvent = rem and rem:FindFirstChild("ClientEvent")
        end)
    end
    if clientEvent then
        rafting.clientEventConn = clientEvent.OnClientEvent:Connect(function(eventName, payload)
            rafting.telemetryEvent(eventName, payload)
            if eventName == "RaftingSnapshot" then
                rafting.handleSnapshot(payload)
            elseif eventName == "RaftingPatch" then
                -- Server streams deltas after one full RaftingSnapshot; merge onto a copy, then reuse the snapshot path
                if type(payload) == "table" then
                    local base = rafting.currentSnapshot
                    local merged = {}
                    if base and base.Id == payload.Id then
                        for k, v in pairs(base) do merged[k] = v end
                    end
                    for k, v in pairs(payload) do
                        if k ~= "Removed" then merged[k] = v end
                    end
                    -- Hub reloaded mid-river: the full snapshot was missed, the player attribute still has the status
                    if merged.Status == nil then merged.Status = Players.LocalPlayer:GetAttribute("CowRaftingStatus") end
                    if type(payload.Removed) == "table" then
                        for _, k in ipairs(payload.Removed) do merged[k] = nil end
                    end
                    rafting.handleSnapshot(merged)
                end
            elseif eventName == "RaftingBoard" then
                rafting.handleBoarding(payload)
            elseif eventName == "RaftingEnded" then
                rafting.endedSessionId = rafting.sessionId
                rafting.onSessionEnded("Rafting session ended on server.")
            elseif eventName == "RaftingSinking" then
                rafting.endedSessionId = rafting.sessionId
                rafting.onSessionEnded("Raft sank! Session ended.")
            elseif eventName == "HobgoblinRock" then
                rafting.handleHobgoblinRock(payload)
            elseif eventName == "HobgoblinLanded" then
                rafting.handleHobgoblinLanded(payload)
            elseif eventName == "TeamChestSnapshot" then
                if payload and payload.Chests then
                    rafting.teamChests = payload.Chests
                    rafting.teamChestSite = payload.SiteId
                    if payload.SiteId then
                        rafting.chestSnapshots = rafting.chestSnapshots or {}
                        rafting.chestSnapshots[payload.SiteId] = payload
                    end
                end
            elseif eventName == "TeamChestReward" then
                if payload and payload.Id then
                    rafting.chestRewards = rafting.chestRewards or {}
                    rafting.chestRewards[payload.Id] = true
                end
            elseif eventName == "TeamChestClear" then
                rafting.teamChests = nil
                rafting.teamChestSite = nil
            elseif eventName == "RaftingNotice" or eventName == "WeatherEvent" or eventName == "RiverHazard" or eventName == "HazardWarning" then
                if payload and typeof(payload.Text) == "string" then
                    if rafting.CHEST_RETRY_NOTICES[payload.Text] or rafting.CHEST_DONE_NOTICES[payload.Text] or rafting.CHEST_ABORT_NOTICES[payload.Text] then
                        rafting.lastChestNotice = payload.Text
                    elseif string.find(payload.Text, "Hobgoblin") then
                        rafting.statusText = "Hobgoblins spotted on cliffs! Evasion armed."
                    else
                        rafting.statusText = "Weather / river threat detected! Evasion armed."
                    end
                    rafting.updateCards()
                end
            end
        end)
        table.insert(rafting.connections, rafting.clientEventConn)
    end
end

function rafting.startSteeringLoop()
    if rafting.heartbeatConn or rafting.renderSteppedConn then return end
    rafting.lastStepTime = os.clock()

    if humanoid then
        if rafting.diedConn then pcall(function() rafting.diedConn:Disconnect() end) end
        rafting.diedConn = humanoid.Died:Connect(function()
            rafting.onSessionEnded("Player died. Automated rafting stopped.")
        end)
        table.insert(rafting.connections, rafting.diedConn)
    end

    rafting.heartbeatConn = RunService.Heartbeat:Connect(function(dt)
        if rafting.enabled then
            local ok, err = pcall(rafting.stepSteering, dt)
            -- An error here silently stops the steering, so record each distinct one
            if not ok and tostring(err) ~= rafting.lastStepError then
                rafting.lastStepError = tostring(err)
                rafting.telemetryEvent("RaftStepError", rafting.lastStepError)
            end
        end
    end)
    table.insert(rafting.connections, rafting.heartbeatConn)

    rafting.renderSteppedConn = RunService.RenderStepped:Connect(function(dt)
        if rafting.enabled then
            pcall(rafting.stepSteeringAnimation, dt)
        end
    end)
    table.insert(rafting.connections, rafting.renderSteppedConn)
end

function rafting.stopSteeringLoop()
    if rafting.diedConn then
        pcall(function() rafting.diedConn:Disconnect() end)
        rafting.diedConn = nil
    end
    if rafting.isBoosting then
        rafting.isBoosting = false
        rafting.nextBoostAt = 0
        local rem = rafting.getRemote()
        if rem then pcall(function() rem:FireServer("BoostRelease") end) end
    end
    if VirtualInput and VirtualInput.SendKeyEvent then
        pcall(function()
            VirtualInput:SendKeyEvent(false, Enum.KeyCode.A, false, game)
            VirtualInput:SendKeyEvent(false, Enum.KeyCode.D, false, game)
        end)
        rafting.lastSteerKey = nil
    end
    if rafting.heartbeatConn then
        pcall(function() rafting.heartbeatConn:Disconnect() end)
        rafting.heartbeatConn = nil
    end
    if rafting.renderSteppedConn then
        pcall(function() rafting.renderSteppedConn:Disconnect() end)
        rafting.renderSteppedConn = nil
    end
    if root then pcall(function() root.Anchored = false end) end
    if humanoid then
        pcall(function()
            humanoid:Move(Vector3.zero, false)
            humanoid.AutoRotate = true
        end)
    end
end

function rafting.cleanup()
    rafting.enabled = false
    rafting.autoLoop = false
    rafting.visitedSites = {}
    rafting.isDockedState = false
    rafting.currentDockSite = nil
    rafting.teamChests = nil
    rafting.teamChestSite = nil
    rafting.lastLootedChestId = nil
    rafting.isCastingOff = false
    rafting.incomingRocks = {}
    rafting.isEvadingRock = false
    rafting.stopSteeringLoop()
    if root then pcall(function() root.Anchored = false end) end
    if humanoid then
        pcall(function()
            humanoid:Move(Vector3.zero, false)
            humanoid.AutoRotate = true
        end)
    end
    for _, conn in ipairs(rafting.connections) do
        if conn and conn.Disconnect then
            pcall(function() conn:Disconnect() end)
        end
    end
    table.clear(rafting.connections)
    rafting.clientEventConn = nil
    rafting.heartbeatConn = nil
    rafting.renderSteppedConn = nil
    rafting.currentSnapshot = nil
    rafting.deckPart = nil
    rafting.raftModel = nil
end
_G.CowHubRaftingCleanup = rafting.cleanup

