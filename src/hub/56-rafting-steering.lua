function rafting.handleSnapshot(payload)
    if not payload or type(payload) ~= "table" then return end
    -- The server has closed this session; its late snapshots would restart steering on a finished voyage
    if payload.Id and payload.Id == rafting.endedSessionId then return end
    rafting.lastSnapshotTime = os.clock()
    if payload.Id and payload.Id ~= rafting.sessionId then
        rafting.sessionSeenAt = os.clock()
    end
    if payload.Id then
        rafting.lastSessionSnapAt = os.clock()
    end

    -- Auto-rearm steering loop whenever enabled
    if rafting.enabled then
        if not rafting.heartbeatConn or not rafting.renderSteppedConn then
            rafting.startSteeringLoop()
        end
    end

    -- Detect new session
    if payload.Id and payload.Id ~= rafting.sessionId then
        rafting.sessionId = payload.Id
        rafting.visitedSites = {}
        rafting.lootedChestSites = {}
        rafting.isLootingChest = false
        rafting.cancelLooting = false
        rafting.isEndingVoyage = false
        rafting.dockedStartTime = nil
        rafting.incomingRocks = {}
        rafting.isDockedState = false
        rafting.currentDockSite = nil
        rafting.lastLootedSite = nil
        -- Left over, this sends the raft to the previous voyage's channel for the whole early river
        rafting.lastDepartSite = nil
        rafting.chestSnapshots = {}
        rafting.chestRewards = {}
        rafting.lastChestNotice = nil
        rafting.abortSweep = false
        rafting.heldRepair = nil
        rafting.targetDeckZ = 0
        rafting.repairBlockedUntil = 0
        rafting.lastStepOkAt = nil
        rafting.lastProgressPos = nil
        rafting.lastProgressX = nil
        rafting.lastProgressTime = 0
        rafting.stuckDuration = 0
        rafting.isUnsticking = false
        rafting.unstickDirection = 0
        if rafting.enabled then
            rafting.isSailing = true
            rafting.startSteeringLoop()
        end
    end

    rafting.currentSnapshot = payload
    rafting.telemetryObserve(payload)

    -- Auto-castoff when Ready
    if payload.Status == "Ready" and rafting.enabled and not rafting.isSailing then
        rafting.cancelLooting = false
        rafting.isEndingVoyage = false
        rafting.dockedStartTime = nil
        rafting.status = "Ready"
        rafting.isSailing = true
        rafting.statusText = "Raft Ready! Casting off..."
        task.delay(0.6, function()
            if rafting.enabled and rafting.currentSnapshot and rafting.currentSnapshot.Status == "Ready" then
                rafting.castOff()
            end
        end)
    elseif payload.Status == "Departing" then
        rafting.cancelLooting = false
        rafting.isEndingVoyage = false
        rafting.dockedStartTime = nil
        rafting.status = "Departing"
        rafting.isSailing = true
        if rafting.enabled and (not rafting.heartbeatConn or not rafting.renderSteppedConn) then
            rafting.startSteeringLoop()
        end
        rafting.statusText = "Departing dock..."
    elseif payload.Status == "Travelling" then
        rafting.cancelLooting = false
        rafting.isEndingVoyage = false
        rafting.dockedStartTime = nil
        if not rafting.isDockedState and not rafting.isLootingChest then
            rafting.status = "Travelling"
            rafting.isSailing = true
            if rafting.enabled and (not rafting.heartbeatConn or not rafting.renderSteppedConn) then
                rafting.startSteeringLoop()
            end
            if not rafting.isEvadingRock then
                rafting.statusText = "Travelling down river..."
            end
        elseif rafting.isDockedState and not rafting.isLootingChest and not rafting.isCastingOff
            and (os.clock() - (rafting.dockedAt or 0)) > 2.0 then
            -- The server is sailing but we still think we are docked: nothing would steer the raft
            rafting.telemetryEvent("RaftStaleDockCleared", { Site = rafting.currentDockSite })
            rafting.isDockedState = false
            rafting.currentDockSite = nil
            rafting.status = "Travelling"
            rafting.isSailing = true
        end

        -- Log what is blocking steering if it goes quiet. The cause of a stall is otherwise invisible.
        -- Steering idles on purpose while docked or looting; restart the quiet timer so undocking
        -- isn't logged as a 10-30 s stall
        if rafting.isLootingChest or rafting.isDockedState or rafting.status == "Docked" then
            rafting.lastStepOkAt = os.clock()
        end
        if rafting.enabled and not rafting.isLootingChest and not rafting.isCastingOff then
            local quiet = os.clock() - (rafting.lastStepOkAt or os.clock())
            if quiet > 1.5 and not rafting.stallLogged then
                rafting.stallLogged = true
                rafting.telemetryEvent("RaftSteeringStalled", {
                    Quiet = quiet, Sailing = rafting.isSailing, Status = rafting.status, Docked = rafting.isDockedState,
                    Ending = rafting.isEndingVoyage, HasDeck = rafting.getRaftDeck() ~= nil, LastError = rafting.lastStepError,
                })
            end
        end
    end

    -- Check for Clearing Arrival / Docking when on "Clearing & Chest Explorer" or server docked
    if rafting.enabled and payload.Frame and typeof(payload.Frame) == "CFrame" then
        local posX = payload.Frame.Position.X
        local posZ = payload.Frame.Position.Z
        local speed = payload.Speed or 0

        -- Auto-mark clearing as visited once past its downriver exit
        local sitesToScan = rafting.allSites or clearingSites
        for _, site in ipairs(sitesToScan) do
            if not rafting.visitedSites[site.Id] and rafting.status ~= "Docked" then
                local inCove = (site.BankSide == "North" and posZ <= (site.MaxZ + 10)) or (site.BankSide == "South" and posZ >= (site.MinZ - 10))
                if posX > (site.MaxX + 25) and not inCove then
                    rafting.visitedSites[site.Id] = true
                end
            end
        end

        -- Check if landing at an unvisited clearing or server reported Docked
        local isServerDocked = (payload.Status == "Docked")
        if isServerDocked and rafting.lastCastOffTime and (os.clock() - rafting.lastCastOffTime < 6.0) then
            isServerDocked = false
        end
        if isServerDocked then
            rafting.stuckDuration = 0
            rafting.isUnsticking = false
            rafting.unstickDirection = 0
            rafting.lastProgressPos = nil
            rafting.lastProgressX = nil
        end

        if rafting.status ~= "Docked" then
            local nextSite = rafting.getNextTargetClearing(posX, posZ)
            local site = (payload.SiteId and (rafting.sitesById[payload.SiteId] or rafting.getClearingById(payload.SiteId))) or rafting.getNearbyClearing(posX, posZ) or nextSite
            local isSelectedSite = (site and rafting.isSiteSelected(site)) or isServerDocked
            if (site or isServerDocked) and isSelectedSite and ((site and not rafting.visitedSites[site.Id]) or isServerDocked) then
                -- Only the server docks a raft: it does so when the hull touches the shore of a site. All five logged
                -- docks came this way, so stopping the steering any earlier only risks leaving the raft unsteered.
                local reachedShore = isServerDocked

                if reachedShore then
                    local siteId = (site and site.Id) or payload.SiteId or "Clearing_Dock"
                    rafting.visitedSites[siteId] = true
                    rafting.status = "Docked"
                    rafting.isDockedState = true
                    rafting.currentDockSite = siteId
                    rafting.lastDepartSite = siteId
                    rafting.isSailing = false
                    rafting.dockedStartTime = os.clock()
                    rafting.dockedAt = os.clock()

                    local hp = payload.Health or 100
                    if rafting.isHealthLow(hp, payload.MaxHealth) or payload.Adrift then
                        rafting.emergencyDocked = true
                    end

                    -- Stop any active boost immediately
                    if rafting.isBoosting then
                        rafting.isBoosting = false
                        rafting.nextBoostAt = 0
                        local rem = rafting.getRemote()
                        if rem then pcall(function() rem:FireServer("BoostRelease") end) end
                    end

                    -- Stop any active steering & release all keys once
                    if VirtualInput and VirtualInput.SendKeyEvent then
                        pcall(function()
                            VirtualInput:SendKeyEvent(false, Enum.KeyCode.A, false, game)
                            VirtualInput:SendKeyEvent(false, Enum.KeyCode.D, false, game)
                        end)
                        rafting.lastSteerKey = nil
                    end
                    if humanoid then
                        pcall(function()
                            humanoid:Move(Vector3.zero, false)
                            if root then humanoid:MoveTo(root.Position) end
                            humanoid.AutoRotate = true
                        end)
                    end
                    if root then
                        pcall(function() root.Anchored = false end)
                    end
                    stopCharacterVelocity()

                    local curDeck = rafting.getRaftDeck()
                    if site and curDeck then
                        -- Paced arrival settle: pause 0.5s for boat physics to settle against shore before looting
                        task.delay(0.5, function()
                            if rafting.isDockedState and not rafting.isEndingVoyage and not rafting.goingHome then
                                rafting.lootReachChests(site, curDeck)
                            else
                                task.delay(3.0, function()
                                    if rafting.isDockedState and not rafting.isLootingChest then
                                        rafting.castOff()
                                    end
                                end)
                            end
                        end)
                    elseif curDeck then
                        placeCowAboveDeck(curDeck)
                        if rafting.emergencyDocked then
                            rafting.emergencyDocked = false
                            safeNotify({ Title = "Rafting Emergency", Content = "Emergency dock: returning to shore...", Duration = 4 })
                            task.wait(0.6)
                            rafting.endVoyage()
                        else
                            task.delay(3.0, function()
                                if rafting.isDockedState and not rafting.isLootingChest then
                                    rafting.castOff()
                                end
                            end)
                        end
                    end
                end
            end
        end

        -- Dock watchdog: if docked for >= 8.0s and not actively looting, force cast off
        if (rafting.status == "Docked" or payload.Status == "Docked") and not rafting.isLootingChest and not rafting.isEndingVoyage then
            if not rafting.dockedStartTime then
                rafting.dockedStartTime = os.clock()
            elseif (os.clock() - rafting.dockedStartTime) >= ((rafting.dockMaxWaitSeconds or 4) + 4.0) then
                rafting.dockedStartTime = os.clock()
                if rafting.enabled and not rafting.isCastingOff then
                    rafting.isDockedState = false
                    rafting.castOff()
                end
            end
        else
            if payload.Status ~= "Docked" and rafting.status ~= "Docked" then
                rafting.dockedStartTime = nil
            end
        end

        -- Water recovery check: If character touches water or is away from deck, instantly return to deck (+5.5 studs hoof clearance)
        -- Suppressed during active looting so player is not yanked off land shore
        if rafting.status == "Docked" and root and not rafting.isLootingChest then
            local deck = rafting.getRaftDeck()
            if deck then
                local distFromDeck = (root.Position - deck.Position).Magnitude
                local inWater = (root.Position.Y < 700.5 and distFromDeck > 6.0) or (root.Position.Y < 698.0) or (humanoid and humanoid.FloorMaterial == Enum.Material.Water)
                if inWater then
                    placeCowAboveDeck(deck)
                end
            else
                rafting.teleportToRaftYard()
                rafting.onSessionEnded("Raft missing while docked. Returned to launch pad.")
            end
        end
    end

    rafting.updateCards()
end

function rafting.handleBoarding(payload)
    rafting.cancelLooting = false
    rafting.isEndingVoyage = false
    rafting.dockedStartTime = nil
    rafting.status = "Boarding"
    rafting.statusText = "Boarding raft (walking aboard)..."
    rafting.zone4Swept = false
    rafting.updateCards()
end

function rafting.stepSteering(dt)
    if not rafting.enabled or not rafting.isSailing then return end

    -- Immediate death check: stop automated rafting when dead
    if not humanoid or humanoid.Health <= 0 then
        rafting.onSessionEnded("Player died. Automated rafting stopped.")
        return
    end

    -- The server only sends changes, so a docked raft is quiet: it is gone only once we are off its team
    if rafting.lastSnapshotTime and (os.clock() - rafting.lastSnapshotTime > 4.0) and not rafting.onTeam() then
        rafting.onSessionEnded("Raft session ended (snapshots timed out).")
        return
    end

    local snap = rafting.currentSnapshot
    if not snap or (snap.Status ~= "Travelling" and snap.Status ~= "Departing") then return end
    if rafting.status == "Docked" or rafting.isDockedState or rafting.isLootingChest or snap.Status == "Docked" then
        if humanoid then
            pcall(function()
                humanoid:Move(Vector3.zero, false)
                if root then humanoid:MoveTo(root.Position) end
            end)
        end
        return
    end

    local frame = snap.Frame
    if not frame or typeof(frame) ~= "CFrame" then return end

    local deck = rafting.getRaftDeck()
    if not deck then return end

    local posX = frame.Position.X
    local posZ = frame.Position.Z

    -- Reached the Sea? (SeaStartX = 6594.58). Once per session: late snapshots used to re-enter and stack restarts.
    if posX >= 6590 and not rafting.isEndingVoyage and rafting.seaEndedSessionId ~= rafting.sessionId then
        rafting.seaEndedSessionId = rafting.sessionId
        rafting.isEndingVoyage = true
        rafting.isSailing = false
        rafting.status = "Idle"
        rafting.statusText = "Reached The Sea! Ending voyage..."
        rafting.updateCards()
        safeNotify({ Title = "Voyage Finished", Content = "Reached The Sea! Returning to shore.", Duration = 4 })
        task.spawn(rafting.endVoyage)
        return
    end

    -- Adaptive lookahead: use 50 studs in channels, but short 15 studs when approaching or inside cove
    -- so lookAheadX does not overshoot the cove into the downriver channel
    local lookAhead = 50
    local nextSite = rafting.getNextTargetClearing(posX, posZ)
    if nextSite and posX >= (nextSite.MinX - 100) and posX <= (nextSite.MaxX + 25) then
        lookAhead = 15
    end
    rafting.logTargetChange(nextSite, posX, posZ)
    local lookAheadX = posX + lookAhead

    -- 1. Compute Whisker Clearances via Raycasts
    local clearances = rafting.getWhiskerClearances(deck)

    -- 2. Hybrid Target Z
    local targetZ = rafting.getTargetZ(lookAheadX, posZ, clearances)
    -- The raft's heading follows its channel, so steering only has to correct movement across the channel.
    -- Remove the channel's own slope over the lookahead (otherwise a diagonal reads as a constant error)
    -- and measure what is left across the channel axis.
    -- The axis is the raft's own heading: the server sets it to the channel it is steering along (logged -24.2°
    -- on the 0.45 diagonals, 0° on straights). Guessing the channel from position picked an overlapping -52°
    -- connector at the Reach 3 fork, read a 31-stud phantom error and steered into the wrong branch.
    local look = frame.LookVector
    local lookLen = math.sqrt(look.X * look.X + look.Z * look.Z)
    local axisX, axisZ
    if lookLen > 0.1 and look.X / lookLen > 0.3 then
        axisX, axisZ = look.X / lookLen, look.Z / lookLen
    else
        axisX, axisZ = rafting.channelFrame(posX, posZ)
    end
    local errorZ = (targetZ - (axisZ / axisX) * lookAhead - posZ) * axisX
    rafting.errorZ = errorZ

    -- 3. Flow Guidance Bias (-5.8 to +5.8 with smooth proportional ramp & deadband)
    local absErr = math.abs(errorZ)
    local flowBias = 0
    if absErr <= 1.8 then
        -- Stable deadband on straightaways: boat glides straight down channel centerline
        flowBias = 0
    elseif absErr <= 6.0 then
        local t = (absErr - 1.8) / 4.2
        local mag = 0.6 + t * 2.2
        flowBias = if errorZ > 0 then mag else -mag
    elseif absErr <= 14.0 then
        local t = (absErr - 6.0) / 8.0
        local mag = 2.8 + t * 2.4
        flowBias = if errorZ > 0 then mag else -mag
    else
        flowBias = if errorZ > 0 then 5.8 else -5.8
    end

    -- 4. Dynamic Whisker Wall Repulsion
    local whiskerRepulsion = 0
    local leftLateralDist = math.min(clearances.LeftLateral or 45, clearances.LeftStern or 40)
    local rightLateralDist = math.min(clearances.RightLateral or 45, clearances.RightStern or 40)
    local leftObliqueDist = math.min(clearances.ForwardLeft or 95, clearances.LeftOblique or 75)
    local rightObliqueDist = math.min(clearances.ForwardRight or 95, clearances.RightOblique or 75)
    local leftMinDist = math.min(leftLateralDist, leftObliqueDist)
    local rightMinDist = math.min(rightLateralDist, rightObliqueDist)
    local forwardDist = math.min(clearances.Forward or 110, clearances.ForwardLeft or 95, clearances.ForwardRight or 95)

    local minX = nextSite and nextSite.MinX or 0
    local maxX = nextSite and nextSite.MaxX or minX
    local mouthX = nextSite and nextSite.Mouth and nextSite.Mouth.X or ((minX + maxX) * 0.5)
    local mouthZ = nextSite and nextSite.Mouth and nextSite.Mouth.Z or (nextSite and nextSite.ShoreZ or -37.81)
    local shoreZ = nextSite and nextSite.ShoreZ or -37.81
    local isDeparting = (os.clock() - (rafting.lastCastOffTime or 0)) < 6.0

    -- True cove interior check (past the river bank line):
    local isInsideCoveInterior = false
    if nextSite and posX >= (minX - 10) and posX <= (maxX + 25) then
        if nextSite.BankSide == "North" and posZ <= (mouthZ - 15) then
            isInsideCoveInterior = true
        elseif nextSite.BankSide == "South" and posZ >= (mouthZ + 15) then
            isInsideCoveInterior = true
        end
    end

    local coveLeadIn = 360
    local isHeadingToNorthCove = (not isDeparting) and nextSite and nextSite.BankSide == "North" and posX >= (mouthX - coveLeadIn) and posX <= (maxX + 25)
    local isHeadingToSouthCove = (not isDeparting) and nextSite and nextSite.BankSide == "South" and posX >= (mouthX - coveLeadIn) and posX <= (maxX + 25)

    -- Stand-Off Buffer: deck half-width is 7.0 studs.
    -- Begin repelling when wall is closer than 32 studs from center (25 studs from railing).
    -- Full lock repel when closer than 18 studs from center (11 studs from railing).
    if leftMinDist < 32.0 then
        local push = math.clamp((32.0 - leftMinDist) / 14.0, 0, 1)
        if not isHeadingToNorthCove or leftMinDist < 6.0 then
            local rep = if leftMinDist < 8.0 then 4.0 else push * 5.8
            whiskerRepulsion = whiskerRepulsion + (if isHeadingToNorthCove then math.min(rep, 2.5) else rep)
        end
    end
    if rightMinDist < 32.0 then
        local push = math.clamp((32.0 - rightMinDist) / 14.0, 0, 1)
        if not isHeadingToSouthCove or rightMinDist < 6.0 then
            local rep = if rightMinDist < 8.0 then 4.0 else push * 5.8
            whiskerRepulsion = whiskerRepulsion - (if isHeadingToSouthCove then math.min(rep, 2.5) else rep)
        end
    end

    -- Forward Facade & Divider Headwall Deflection (suppressed when actively tracking into a clearing cove)
    local isHeadingToCove = isHeadingToNorthCove or isHeadingToSouthCove
    if not isHeadingToCove then
        if forwardDist < 60.0 then
            local steerAway = 5.8
            if leftMinDist > rightMinDist + 2.0 then
                steerAway = -5.8
            elseif rightMinDist > leftMinDist + 2.0 then
                steerAway = 5.8
            else
                steerAway = if (errorZ < 0) then -5.8 else 5.8
            end
            whiskerRepulsion = steerAway
            rafting.statusText = "FACADE CRITICAL! Hard lock deflection..."
        elseif forwardDist < 85.0 then
            local pushT = (85.0 - forwardDist) / 25.0
            local steerSign = 1
            if leftMinDist > rightMinDist + 1.5 then
                steerSign = -1
            elseif rightMinDist > leftMinDist + 1.5 then
                steerSign = 1
            else
                steerSign = if (errorZ < 0) then -1 else 1
            end
            local forwardDeflection = steerSign * (2.5 + pushT * 3.3)
            if math.abs(forwardDeflection) > math.abs(whiskerRepulsion) then
                whiskerRepulsion = forwardDeflection
            end
            rafting.statusText = "FACADE AHEAD! Raycast whiskers early deflection..."
        elseif math.abs(whiskerRepulsion) > 1.0 then
            rafting.statusText = "WALL PROXIMITY! Raycast whiskers maintaining clearance..."
        end
    elseif math.abs(whiskerRepulsion) > 1.0 then
        rafting.statusText = "COVE APPROACH! Guiding into cove landing..."
    end

    -- Directional flow suppression: never allow flow bias to steer towards a detected wall
    if whiskerRepulsion > 0.5 and flowBias < 0 and not isHeadingToCove then
        flowBias = 0
    elseif whiskerRepulsion < -0.5 and flowBias > 0 and not isHeadingToCove then
        flowBias = 0
    end

    -- 5. Blend Flow Bias with Whisker Repulsion
    local targetDeckX = 0
    if isHeadingToNorthCove then
        -- Cut boost early so raft arrives at controlled approach speed
        if rafting.isBoosting then
            rafting.isBoosting = false
            local rem = rafting.getRemote()
            if rem then pcall(function() rem:FireServer("BoostRelease") end) end
        end
        -- Priority 1: Steer into North clearing cove along smooth curve without bouncing off entrance bank
        if leftMinDist < 6.0 then
            targetDeckX = math.clamp(whiskerRepulsion, -2.5, 2.5)
            rafting.statusText = "CORNER PROXIMITY! Cushioning cove entry..."
        else
            local steerMag = if absErr > 1.8 then math.clamp(3.8 + (absErr / 12.0) * 2.0, 3.8, 5.8) else math.abs(flowBias)
            targetDeckX = if errorZ > 0 then steerMag else -steerMag
            rafting.statusText = string.format("Approaching %s! Tracking cove entry curve...", nextSite.Id)
        end
    elseif isHeadingToSouthCove then
        -- Cut boost early so raft arrives at controlled approach speed
        if rafting.isBoosting then
            rafting.isBoosting = false
            local rem = rafting.getRemote()
            if rem then pcall(function() rem:FireServer("BoostRelease") end) end
        end
        -- Priority 1: Steer into South clearing cove along smooth curve without bouncing off entrance bank
        if rightMinDist < 6.0 then
            targetDeckX = math.clamp(whiskerRepulsion, -2.5, 2.5)
            rafting.statusText = "CORNER PROXIMITY! Cushioning cove entry..."
        else
            local steerMag = if absErr > 1.8 then math.clamp(3.8 + (absErr / 12.0) * 2.0, 3.8, 5.8) else math.abs(flowBias)
            targetDeckX = if errorZ > 0 then steerMag else -steerMag
            rafting.statusText = string.format("Approaching %s! Tracking cove entry curve...", nextSite.Id)
        end
    elseif forwardDist < 60.0 or leftMinDist < 20.0 or rightMinDist < 20.0 or math.abs(whiskerRepulsion) > 1.2 then
        -- Complete obstacle avoidance dominance: no dilution by flow bias
        targetDeckX = whiskerRepulsion
    else
        targetDeckX = flowBias
    end

    -- 5b. Wall Scraping / Contact Watchdog & Active Dislodge Maneuver
    local now = os.clock()
    local isScrapingLeft = (leftMinDist < 16.0)
    local isScrapingRight = (rightMinDist < 16.0)
    local isScrapingWall = isScrapingLeft or isScrapingRight

    if not rafting.lastProgressX then
        rafting.lastProgressX = posX
        rafting.lastProgressTime = now
        rafting.stuckDuration = 0
        rafting.isUnsticking = false
    else
        local timeSinceCheck = now - (rafting.lastProgressTime or now)
        -- A network stall freezes the snapshot (logged: 1.3 s at full speed) and reads as no progress,
        -- so give no verdict until fresh data arrives. Snapshots are normally under 0.25 s old.
        local isSnapshotStale = rafting.lastSnapshotTime and (now - rafting.lastSnapshotTime) > 0.35
        if isSnapshotStale then
            rafting.lastProgressTime = now
            rafting.lastProgressX = posX
        elseif timeSinceCheck >= 0.4 then
            local dxMoved = posX - (rafting.lastProgressX or posX)
            -- River flows down +X. If dx < 1.2 studs over 0.4s while travelling, boat is not making progress
            local isMakingProgress = dxMoved >= 1.2
            if not isMakingProgress and (snap.Status == "Travelling" or snap.Status == "Departing") then
                rafting.stuckDuration = (rafting.stuckDuration or 0) + timeSinceCheck
            else
                rafting.stuckDuration = math.max(0, (rafting.stuckDuration or 0) - timeSinceCheck * 1.5)
                if rafting.isUnsticking and dxMoved >= 3.0 and (not rafting.coveDislodgeUntil or now >= rafting.coveDislodgeUntil) then
                    rafting.isUnsticking = false
                    rafting.unstickDirection = 0
                end
            end
            rafting.lastProgressX = posX
            rafting.lastProgressTime = now
        end
    end

    -- Cove corner trap watchdog: if blocked attempting to enter an unselected cove or truly wedged for extended duration, abandon site
    local isApproachingCoveMouth = nextSite and posX >= (minX - 80) and posX <= (maxX + 25) and not isInsideCoveInterior
    local isUserSelected = nextSite and rafting.isSiteSelected(nextSite)
    local maxCoveWait = if isUserSelected then 6.0 else 1.8
    local isCoveBlocked = isApproachingCoveMouth and (rafting.stuckDuration or 0) >= maxCoveWait

    if isCoveBlocked then
        local blockedSiteId = nextSite.Id
        -- Only permanently mark visited if boat is already past the mouth entrance or not a selected target
        if not isUserSelected or posX >= (mouthX + 40) then
            rafting.visitedSites[blockedSiteId] = true
        end
        rafting.abandonedSiteId = blockedSiteId
        rafting.coveDislodgeUntil = now + 2.5
        rafting.coveDislodgeDir = if nextSite.BankSide == "North" then 5.8 else -5.8
        rafting.stuckDuration = 0
        rafting.isUnsticking = true
        rafting.unstickStartTime = now
        print(string.format("[Rafting] Cove corner blocked for >= %.1fs! Dislodging downstream...", maxCoveWait))
    end

    local isWallStuck = (rafting.stuckDuration or 0) >= 0.6
    local isActivelyDislodging = (rafting.coveDislodgeUntil and now < rafting.coveDislodgeUntil) or isWallStuck

    if rafting.coveDislodgeUntil and now < rafting.coveDislodgeUntil then
        targetDeckX = rafting.coveDislodgeDir or 5.8
        rafting.statusText = "DISLODGING FROM COVE CORNER! Pushing off bank..."
    elseif isWallStuck then
        if not rafting.isUnsticking then
            rafting.isUnsticking = true
            rafting.unstickStartTime = now
            -- Hard counter-steer away from contact side:
            if isScrapingLeft then
                rafting.unstickDirection = 5.8
            elseif isScrapingRight then
                rafting.unstickDirection = -5.8
            else
                local prevSteer = rafting.targetDeckX or 0
                rafting.unstickDirection = if (prevSteer <= 0) then 5.8 else -5.8
            end
        else
            -- Alternate counter-steer (wiggle) every 1.2s if still wedged
            local elapsed = now - (rafting.unstickStartTime or now)
            local cycle = math.floor(elapsed / 1.2) % 2
            if cycle == 1 then
                rafting.unstickDirection = if (rafting.unstickDirection > 0) then -5.8 else 5.8
            end
        end

        targetDeckX = rafting.unstickDirection
        rafting.statusText = string.format("WALL SCRAPING! Dislodging: hard counter-steer (%+.1f)...", targetDeckX)

    end

    -- 6. Hobgoblin rocks: keep the course unless it ends in a hit. Applies to forks and cove approaches too,
    -- because the smallest correction that clears a rock rarely costs the turn.
    if not isActivelyDislodging then
        -- Far off the route with a site still ahead, a dodge that reverses the correction can cost the branch
        -- (aimed rocks lead the raft, so they land on the side it is steering to). A hit costs ~12 HP.
        local hp, maxHp = (snap and snap.Health) or 0, (snap and snap.MaxHealth) or 0
        local isCommitted = nextSite ~= nil and math.abs(errorZ) >= rafting.ROCK_COMMIT_ERROR
            and maxHp > 0 and hp >= maxHp * 0.5
        local clearDeckX, isDodging = rafting.avoidRocks(deck, targetDeckX, leftLateralDist, rightLateralDist, isCommitted)
        if isDodging then
            targetDeckX = clearDeckX
            rafting.statusText = "DODGING HOBGOBLIN ROCK! Steering clear of impact..."
        end
    end

    rafting.targetDeckX = math.clamp(targetDeckX, -5.8, 5.8)
    rafting.telemetrySample(snap, deck, targetZ, errorZ, clearances)

    -- Active Steering via Humanoid:MoveTo & Overboard Safety Check
    if root and char and humanoid and humanoid.Health > 0 then
        local cowPos = root.Position
        local cowRel = deck.CFrame:PointToObjectSpace(cowPos)
        local distFromDeck = (cowPos - deck.Position).Magnitude

        -- If character is separated from the raft (jumped off, thrown, or fell in water)
        if distFromDeck > 30.0 and not rafting.isDockedState and not rafting.isLootingChest then
            if rafting.autoRecoverOverboard and deck and deck.Parent then
                placeCowAboveDeck(deck)
                local rem = rafting.getRemote()
                if rem then pcall(function() rem:FireServer("Boarded") end) end
                return
            else
                rafting.teleportToRaftYard()
                rafting.onSessionEnded("Character separated from raft. Returned to dock.")
                return
            end
        end

        -- Oriented Bounding Box Deck Check: Longboat is 14 wide (X: -7 to +7), 32 long (Z: -16 to +16).
        -- Deck top is at Y = 0.6; character root is at Y in [1.5, 5.0].
        local isOnDeck = math.abs(cowRel.X) <= 6.8 and math.abs(cowRel.Z) <= 16.2 and cowRel.Y >= -1.0

        if not isOnDeck and cowRel.Y < -2.0 and distFromDeck <= 25.0 then
            -- Character genuinely slipped off into water adjacent to boat: require sustained duration before recovery
            if not rafting.overboardStartTime then
                rafting.overboardStartTime = os.clock()
            elseif os.clock() - rafting.overboardStartTime > 0.35 then
                placeCowAboveDeck(deck)
                rafting.overboardStartTime = nil
                local rem = rafting.getRemote()
                if rem then pcall(function() rem:FireServer("Boarded") end) end
            end
        else
            rafting.overboardStartTime = nil

            -- Deck Railing Clamp: Never allow character center beyond +/- 6.2 on the deck (deck boundary is +/- 7.0)
            if math.abs(cowRel.X) > 6.2 then
                local clampedX = math.clamp(cowRel.X, -5.8, 5.8)
                root.CFrame = deck.CFrame * CFrame.new(clampedX, math.max(cowRel.Y, 3.45), cowRel.Z)
                stopCharacterVelocity()
            end

            humanoid.WalkSpeed = 24
            humanoid.AutoRotate = true
            local targetZOffset = rafting.targetDeckZ or 0.0
            if isActivelyDislodging then targetZOffset = 7.0 end
            local targetWorldPos = deck.CFrame:PointToWorldSpace(Vector3.new(rafting.targetDeckX, 3.45, targetZOffset))
            humanoid:MoveTo(targetWorldPos)
        end
    end

    rafting.lastStepOkAt = os.clock()
    rafting.stallLogged = false

    -- Auto-Boost on straightaways: strictly conserve stamina & suppress in cove or near facades
    local rem = rafting.getRemote()
    local rd = getReachData()
    local reachIdx = getReachIndex(posX)
    local forkX = rd and rd.forkX and rd.forkX[reachIdx]
    local approachingFork = forkX and (posX >= forkX - 160) and (posX <= forkX)
    local coveLead = 320
    local approachingCove = nextSite and posX >= (mouthX - coveLead) and posX <= (nextSite.MaxX + 25)
    local nearFacade = (forwardDist < 75.0) or (leftMinDist < 22.0) or (rightMinDist < 22.0)
    local suppressBoost = isInsideCoveInterior or approachingCove or approachingFork or nearFacade or isWallStuck or rafting.isUnsticking or isActivelyDislodging

    if rafting.autoBoost and not suppressBoost then
        local energy = snap.Energy or 0
        local maxEnergy = snap.MaxEnergy or 100
        local energyPct = (energy / math.max(maxEnergy, 1)) * 100
        local isStraight = (math.abs(errorZ) <= 8 and not snap.LowEnergy and (snap.Speed or 0) > 5)
        local minEnergyThreshold = math.max(rafting.minBoostStamina, 40)
        -- At zero energy the raft cannot be steered, so never spend what is needed to reach the sea
        local hasSpare = energy > rafting.energyReserve(posX, snap) * 1.15 + 15
        local shouldBoost = (energyPct >= minEnergyThreshold) and not snap.LowEnergy and isStraight and hasSpare

        if shouldBoost then
            if not rafting.isBoosting or os.clock() >= (rafting.nextBoostAt or 0) then
                rafting.isBoosting = true
                rafting.nextBoostAt = os.clock() + 0.25
                rafting.fireRemoteSafely("BoostHeld", nil, 0.2)
            end
        else
            if rafting.isBoosting then
                rafting.isBoosting = false
                rafting.nextBoostAt = 0
                rafting.fireRemoteSafely("BoostRelease", nil, 0.2)
            end
        end
    else
        if rafting.isBoosting then
            rafting.isBoosting = false
            rafting.nextBoostAt = 0
            rafting.fireRemoteSafely("BoostRelease", nil, 0.2)
        end
    end

    -- Auto-Repair split beams on open water, never where steering has work to do
    local repairAllowed = not (approachingCove or approachingFork or nearFacade or isWallStuck or isActivelyDislodging
        or rafting.isEvadingRock or isInsideCoveInterior)
    rafting.stepRepairUnderway(snap, deck, posX, repairAllowed)

    -- Emergency Health Return (Debounced & Single-Trigger)
    local hp = snap.Health or 100
    if (rafting.isHealthLow(hp, snap.MaxHealth) or snap.Adrift) and not rafting.isEndingVoyage and not rafting.goingHome then
        if rafting.status == "Docked" or rafting.isDockedState or rafting.isLootingChest then
            if not rafting.emergencyDocked then
                rafting.emergencyDocked = true
                rafting.statusText = "Emergency: low health / adrift while docked! Looting chests first..."
                rafting.updateCards()
            end
            return
        end

        rafting.isEndingVoyage = true
        rafting.isSailing = false
        rafting.status = "Idle"
        rafting.statusText = "Emergency return to shore (low health / adrift)..."
        rafting.updateCards()
        Window:Notify({ Title = "Rafting Emergency", Content = "Low health or adrift! Returning to shore...", Duration = 4 })
        task.spawn(rafting.endVoyage)
        return
    end
end

function rafting.stepSteeringAnimation(dt)
    if not rafting.enabled or not rafting.isSailing then return end
    if not humanoid or humanoid.Health <= 0 then return end
    local snap = rafting.currentSnapshot
    if not snap or (snap.Status ~= "Travelling" and snap.Status ~= "Departing") then return end
    if rafting.status == "Docked" or snap.Status == "Docked" then return end

    local deck = rafting.getRaftDeck()
    if not deck then return end

    local targetDeckX = math.clamp(rafting.targetDeckX or 0, -5.8, 5.8)

    -- 1. Humanoid Walk Direction: focus purely on lateral displacement (X on deck) to railing
    if root and char and humanoid and humanoid.Health > 0 then
        local distFromDeck = (root.Position - deck.Position).Magnitude
        if distFromDeck <= 16 then
            local cowRel = deck.CFrame:PointToObjectSpace(root.Position)
            local deltaX = targetDeckX - cowRel.X
            local deltaZ = (rafting.targetDeckZ or 0) - cowRel.Z
            if math.abs(deltaZ) <= 1.5 then deltaZ = 0 end
            if math.abs(deltaX) > 0.35 or deltaZ ~= 0 then
                if humanoid.WalkSpeed < 24 then
                    humanoid.WalkSpeed = 24
                end
                local localMove = Vector3.new(deltaX, 0, deltaZ)
                local worldMove = deck.CFrame:VectorToWorldSpace(localMove)
                humanoid:Move(Vector3.new(worldMove.X, 0, worldMove.Z).Unit, false)
            else
                humanoid:Move(Vector3.zero, false)
            end
        end
    end

    -- 2. VirtualInput Key Safety: Ensure steering keys never remain stuck down
    if VirtualInput and VirtualInput.SendKeyEvent and rafting.lastSteerKey then
        pcall(function()
            VirtualInput:SendKeyEvent(false, Enum.KeyCode.A, false, game)
            VirtualInput:SendKeyEvent(false, Enum.KeyCode.D, false, game)
        end)
        rafting.lastSteerKey = nil
    end
end

