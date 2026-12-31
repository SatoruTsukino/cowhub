local naturalWalkTo
do
    local function walkToPosition(targetPos, timeout, stopDistance)
        if not humanoid or not root then return false end
        timeout = timeout or 3.5
        stopDistance = stopDistance or 3.5
        humanoid.WalkSpeed = 24
        humanoid.AutoRotate = true
        if root then pcall(function() root.Anchored = false end) end
        humanoid:MoveTo(targetPos)

        local start = os.clock()
        local lastPos = root.Position
        local lastMoveTime = os.clock()

        while (os.clock() - start) < timeout do
            if not root or not humanoid then return false end
            local d = (Vector3.new(root.Position.X, 0, root.Position.Z) - Vector3.new(targetPos.X, 0, targetPos.Z)).Magnitude
            if d <= stopDistance then
                humanoid:Move(Vector3.zero, false)
                return true
            end
            if (root.Position - lastPos).Magnitude > 0.5 then
                lastPos = root.Position
                lastMoveTime = os.clock()
            elseif (os.clock() - lastMoveTime) > 1.2 then
                break
            end
            task.wait(0.1)
        end
        return false
    end

    function naturalWalkTo(targetWorldPos, timeout, stopDistance)
        if not humanoid or not root then return false end
        timeout = timeout or 8.0
        stopDistance = stopDistance or 3.5

        -- ComputeAsync has no timeout of its own and the caller holds the loot lock, so wait for it 2.5 s at most
        -- and walk straight there otherwise
        local path = nil
        if PathfindingService then
            local candidate, computed = nil, false
            local fromPos = root.Position
            task.spawn(function()
                pcall(function()
                    candidate = PathfindingService:CreatePath({
                        AgentRadius = 3.0,
                        AgentHeight = 5.0,
                        AgentCanJump = true,
                        WaypointSpacing = 4.0,
                        Costs = { Water = math.huge }
                    })
                    candidate:ComputeAsync(fromPos, targetWorldPos)
                end)
                computed = true
            end)
            local computeStart = os.clock()
            while not computed and (os.clock() - computeStart) < 2.5 do task.wait(0.05) end
            if computed then path = candidate end
        end

        if path and path.Status == Enum.PathStatus.Success then
            local waypoints = path:GetWaypoints()
            -- Each waypoint may take 2 s, so bound the whole walk as well
            local walkDeadline = os.clock() + timeout + (root.Position - targetWorldPos).Magnitude / 12
            for _, wp in ipairs(waypoints) do
                if not root or not humanoid then return false end
                if os.clock() > walkDeadline then break end
                if wp.Action == Enum.PathWaypointAction.Jump then
                    humanoid.Jump = true
                end
                humanoid.WalkSpeed = 24
                humanoid.AutoRotate = true
                if root then pcall(function() root.Anchored = false end) end
                humanoid:MoveTo(wp.Position)

                local wpStart = os.clock()
                local lastP = root.Position
                local lastMoveT = os.clock()
                while os.clock() - wpStart < 2.0 do
                    if not root or not humanoid then return false end
                    local d = (Vector3.new(root.Position.X, 0, root.Position.Z) - Vector3.new(wp.Position.X, 0, wp.Position.Z)).Magnitude
                    if d <= stopDistance then break end
                    if (root.Position - lastP).Magnitude > 0.4 then
                        lastP = root.Position
                        lastMoveT = os.clock()
                    elseif (os.clock() - lastMoveT) > 0.8 then
                        humanoid.Jump = true
                        break
                    end
                    task.wait(0.08)
                end
            end
            local finalDist = (Vector3.new(root.Position.X, 0, root.Position.Z) - Vector3.new(targetWorldPos.X, 0, targetWorldPos.Z)).Magnitude
            if finalDist <= stopDistance then
                humanoid:Move(Vector3.zero, false)
                return true
            end
        end

        return walkToPosition(targetWorldPos, timeout, stopDistance)
    end
end
rafting.naturalWalkTo = naturalWalkTo

local function ensureCowOnDeck(deck, timeoutSecs)
    if not deck or not root then return false end
    timeoutSecs = timeoutSecs or 5.0
    local startT = os.clock()
    while (os.clock() - startT) < timeoutSecs and rafting.enabled do
        if isCowOnDeck(deck) then
            return true
        end
        local elapsed = os.clock() - startT
        if naturalWalkTo and elapsed <= 3.0 then
            local deckTarget = deck.CFrame:PointToWorldSpace(Vector3.new(0, 3.45, 0))
            naturalWalkTo(deckTarget, 2.5, 2.5)
            local rel = deck.CFrame:PointToObjectSpace(root.Position)
            if math.abs(rel.X) > 5.8 or math.abs(rel.Z) > 14.0 or rel.Y < -0.5 then
                if humanoid then humanoid.Jump = true end
            end
        else
            placeCowAboveDeck(deck)
        end
        task.wait(0.2)
    end
    return isCowOnDeck(deck)
end
rafting.ensureCowOnDeck = ensureCowOnDeck

local function triggerChestNatively(chestModel)
    local prompt = chestModel and chestModel:FindFirstChildWhichIsA("ProximityPrompt", true)
    if prompt and prompt.Enabled then
        if fireproximityprompt then
            pcall(fireproximityprompt, prompt)
            return true
        end
        if getconnections then
            local conns = getconnections(prompt.Triggered)
            if conns and #conns > 0 then
                for _, conn in ipairs(conns) do
                    if conn.Function then
                        pcall(conn.Function)
                        return true
                    end
                end
            end
        end
    end
    return false
end

local function sendRaftKey(keyCode, holdSec)
    if VirtualInput and VirtualInput.SendKeyEvent then
        pcall(function()
            VirtualInput:SendKeyEvent(true, keyCode, false, game)
            task.wait(holdSec or 0.25)
            VirtualInput:SendKeyEvent(false, keyCode, false, game)
        end)
    end
end

local isContinueButtonActive, isBoardingAnimationActive, triggerRaftingCommand
do
    local localPlayer = plr or Players.LocalPlayer

    local function getContinueButton()
        local playerGui = (localPlayer or plr or Players.LocalPlayer) and (localPlayer or plr or Players.LocalPlayer):FindFirstChildWhichIsA("PlayerGui")
        if not playerGui then return nil end
        local hud = playerGui:FindFirstChild("FjordRaftingHUD")
        if hud then
            local btn = hud:FindFirstChild("Continue", true)
            if btn and btn:IsA("GuiButton") then return btn end
        end
        for _, gui in ipairs(playerGui:GetChildren()) do
            if string.find(gui.Name, "Raft", 1, true) then
                local btn = gui:FindFirstChild("Continue", true)
                if btn and btn:IsA("GuiButton") then return btn end
            end
        end
        return nil
    end
    rafting.getContinueButton = getContinueButton

    function isContinueButtonActive()
        local btn = getContinueButton()
        return btn and btn.Visible and btn.Active or false
    end
    rafting.isContinueButtonActive = isContinueButtonActive

    function isBoardingAnimationActive()
        if isContinueButtonActive() then
            return false
        end
        local char = character or (localPlayer and localPlayer.Character)
        if char then
            local cowDeck = char:FindFirstChild("CowRaftingDeck")
            if cowDeck and cowDeck:GetAttribute("RaftBoarding") == true then
                return true
            end
            if char:GetAttribute("CowMoofCutscene") == true then
                return true
            end
        end
        if localPlayer and localPlayer:GetAttribute("CowMoofCutscene") == true then
            return true
        end
        local hum = humanoid or (char and char:FindFirstChildOfClass("Humanoid"))
        if hum then
            local ok, tracks = pcall(function() return hum:GetPlayingAnimationTracks() end)
            if ok and tracks then
                for _, t in ipairs(tracks) do
                    if t.IsPlaying then
                        local anim = t.Animation
                        local aName = anim and anim.Name and anim.Name:lower() or ""
                        local tName = t.Name and t.Name:lower() or ""
                        if aName:find("board") or tName:find("board") or aName:find("cutscene") or tName:find("cutscene") then
                            return true
                        end
                    end
                end
            end
        end
        local snap = rafting.currentSnapshot
        if snap and snap.AllAboard == false and snap.Status ~= "Travelling" then
            return true
        end
        return false
    end
    rafting.isBoardingAnimationActive = isBoardingAnimationActive

    function triggerRaftingCommand(cmd)
        if cmd == "Sail" or cmd == "Continue" or cmd == "Start" or cmd == "Vote" then
            sendRaftKey(Enum.KeyCode.N, 0.25)
        end
        -- No key for "Return": H is the pet "Spend time" / "Meet rabbit" prompt key and opened the pet menu.
        -- Return goes through the raft button below and the RaftingRequest remote.

        local candidateNames = { cmd, cmd .. "Button" }
        if cmd == "Sail" or cmd == "Start" or cmd == "Vote" then
            table.insert(candidateNames, "Continue")
            table.insert(candidateNames, "ContinueButton")
        end

        local playerGui = localPlayer and localPlayer:FindFirstChildWhichIsA("PlayerGui")
        if playerGui then
            for _, gui in ipairs(playerGui:GetChildren()) do
                if string.find(gui.Name, "Raft", 1, true) then
                    for _, name in ipairs(candidateNames) do
                        local btn = gui:FindFirstChild(name, true)
                        if btn and btn:IsA("GuiButton") and btn.Visible and btn.Active then
                            if firesignal then
                                pcall(function() firesignal(btn.Activated) end)
                            end
                            if getconnections then
                                local conns = getconnections(btn.Activated)
                                if conns and #conns > 0 then
                                    for _, c in ipairs(conns) do
                                        if c.Function then pcall(c.Function); return true end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        return false
    end

    function rafting.castOff()
        local rem = rafting.getRemote()
        if not rem or rafting.goingHome then return end
        if rafting.isCastingOff then return end
        rafting.isCastingOff = true
        rafting.lastCastOffTime = os.clock()
        rafting.lastProgressPos = nil
        rafting.lastProgressX = nil
        rafting.lastProgressTime = 0
        rafting.stuckDuration = 0
        rafting.isUnsticking = false
        rafting.unstickDirection = 0
        rafting.unstickStartTime = 0
        rafting.dockedStartTime = nil
        rafting.statusText = "Boarding raft..."
        rafting.updateCards()

        task.spawn(function()
            local t0, status = os.clock(), rafting.serverStatus()
            while rafting.enabled and not rafting.goingHome and rafting.onTeam() and (status == "Docked" or status == "Ready")
                and os.clock() - t0 < 15 do
                if ensureCowOnDeck(rafting.getRaftDeck(), 6.0) then
                    task.wait(0.3) -- the server has to see the cow aboard
                    -- A dock only answers Continue; Sail is for the harbour
                    rafting.fireRemoteSafely(if status == "Docked" then "Continue" else "Sail", nil, 1.5)
                    if os.clock() - t0 > 6 then triggerRaftingCommand("Continue") end
                end
                task.wait(0.4)
                status = rafting.serverStatus()
            end
            rafting.isCastingOff = false
            if status == "Docked" or status == "Ready" or rafting.goingHome then return end

            -- Resume sailing state
            rafting.status = "Travelling"
            rafting.isDockedState = false
            rafting.currentDockSite = nil
            rafting.isSailing = true
            rafting.statusText = "Resuming voyage..."
            rafting.isCastingOff = false
            rafting.updateCards()
        end)
    end

    function rafting.updateCards()
        local snap = rafting.currentSnapshot
        local statusTitle = "Fjord Rafting: " .. tostring(rafting.statusText)
        local nextSite = snap and snap.Frame and typeof(snap.Frame) == "CFrame" and rafting.getNextTargetClearing(snap.Frame.Position.X, snap.Frame.Position.Z)
        local nextSiteStr = nextSite and nextSite.Id or "Sea (Finish)"
        if nextSite and rafting.isSelfCorrecting then
            nextSiteStr = nextSiteStr .. " (Self-Corrected)"
        end
        local pipeline = rafting.selectOptimalPipeline and rafting.selectOptimalPipeline() or "North"
        local statusContent = string.format("Session: %s | Auto-Pilot: %s | Target: %s\nRoute: %s (%s Pipeline) | Natural: %s | Auto-Loop: %s",
            tostring(rafting.status),
            rafting.enabled and "Active" or "Disabled",
            nextSiteStr,
            tostring(rafting.route),
            tostring(pipeline),
            rafting.naturalMode and "ON" or "OFF",
            rafting.autoLoop and "ON" or "OFF"
        )

        if rafting.statusCard then
            pcall(function()
                if rafting.statusCard.SetTitle then
                    rafting.statusCard:SetTitle(statusTitle)
                    rafting.statusCard:Set(statusContent)
                elseif rafting.statusCard.Set then
                    rafting.statusCard:Set({ Title = statusTitle, Content = statusContent })
                end
            end)
        end

        if rafting.telemetryCard then
            local hp = snap and snap.Health or 0
            local maxHp = snap and snap.MaxHealth or 120
            local nrg = snap and snap.Energy or 0
            local maxNrg = snap and snap.MaxEnergy or 326
            local spd = snap and snap.Speed or 0
            local steer = snap and snap.Steering or 0
            local posStr = "N/A"
            if snap and snap.Frame and typeof(snap.Frame) == "CFrame" then
                posStr = string.format("X: %d | Z: %d", math.floor(snap.Frame.Position.X), math.floor(snap.Frame.Position.Z))
            end

            local w = rafting.whiskerClearances or {}
            local whiskerStr = string.format("Whiskers: L:%.0f | F:%.0f | R:%.0f", w.LeftLateral or 25, w.Forward or 50, w.RightLateral or 25)

            local telemTitle = string.format("Raft Telemetry | HP: %d/%d | Energy: %d/%d", hp, maxHp, nrg, maxNrg)
            local telemBody = string.format("Speed: %.1f kts | Steering: %+.2f | Pos: %s\nReach: %s | Boosting: %s | %s",
                spd,
                steer,
                posStr,
                tostring(snap and snap.Reach or "Harbour"),
                tostring(snap and snap.Boosting == true),
                whiskerStr
            )
            pcall(function()
                if rafting.telemetryCard.SetTitle then
                    rafting.telemetryCard:SetTitle(telemTitle)
                    rafting.telemetryCard:Set(telemBody)
                elseif rafting.telemetryCard.Set then
                    rafting.telemetryCard:Set({ Title = telemTitle, Content = telemBody })
                end
            end)
        end
    end

    function rafting.handleHobgoblinRock(rock)
        if not rock or typeof(rock) ~= "table" or not rock.Id or not rock.Landing then return end
        if rock.RaftId and rafting.sessionId and tostring(rock.RaftId) ~= tostring(rafting.sessionId) then
            return
        end

        rock.ReceivedAt = os.clock()
        rafting.incomingRocks[rock.Id] = rock
    end

    function rafting.handleHobgoblinLanded(landed)
        if not landed or typeof(landed) ~= "table" or not landed.Id then return end
        rafting.incomingRocks[landed.Id] = nil
        if landed.Hit then
            rafting.lastRockHitTime = os.clock()
        end
    end

    -- Hull size as rocks see it, measured from 56 logged rocks: every hit landed within 30 studs along the hull
    -- and 9 across it, though the deck itself is only 32 x 14. Across includes margin for prediction error.
    local ROCK_HALF_LENGTH = 31
    local ROCK_HALF_BEAM = 11.5
    local STEER_SPEED = 10
    local STEER_LAG = 0.3 -- seconds for the cow to reach a new deck position
    local DECK_STEER_RANGE = 5.8

    function rafting.getRockThreats(deck)
        local threats = {}
        local rocks = rafting.incomingRocks
        if not rocks or not rafting.autoEvadeHobgoblins then return threats end

        local snap = rafting.currentSnapshot
        local speed = (snap and snap.Speed) or 0
        local serverNow = workspace:GetServerTimeNow()
        local clockNow = os.clock()
        for rockId, rock in pairs(rocks) do
            local flight = rock.Flight or 1.9
            local timeLeft = if rock.ReleaseAt then rock.ReleaseAt + flight - serverNow else flight - (clockNow - (rock.ReceivedAt or clockNow))
            if timeLeft < -0.5 or timeLeft > 6 then
                rocks[rockId] = nil
            elseif timeLeft > 0.05 and typeof(rock.Landing) == "Vector3" then
                local rel = deck.CFrame:PointToObjectSpace(rock.Landing)
                if math.abs(-rel.Z - speed * timeLeft) <= ROCK_HALF_LENGTH then
                    table.insert(threats, { across = rel.X, timeLeft = timeLeft })
                end
            end
        end
        return threats
    end

    -- Leaves the wanted deck position alone unless it ends in a rock hit, and then moves it as little as clears
    -- every rock in flight. Checking the wanted course is what stops a dodge or a lane return steering into a
    -- second rock, which is how most logged hits happened.
    -- Route error (studs) beyond which a dodge may ease the correction but not reverse it
    rafting.ROCK_COMMIT_ERROR = 25

    function rafting.avoidRocks(deck, wantedDeckX, leftClear, rightClear, isCommitted)
        local threats = rafting.getRockThreats(deck)
        if #threats == 0 then
            rafting.isEvadingRock = false
            return wantedDeckX, false
        end

        local snap = rafting.currentSnapshot
        local steerNow = (snap and snap.Steering) or 0
        local function penalty(steer)
            local cost, wallMove = 0, 0
            for _, threat in ipairs(threats) do
                local lag = math.min(STEER_LAG, threat.timeLeft)
                local moved = STEER_SPEED * (steerNow * lag + steer * (threat.timeLeft - lag))
                if math.abs(threat.across - moved) <= ROCK_HALF_BEAM then
                    cost = cost + 1
                end
                if math.abs(moved) > math.abs(wallMove) then wallMove = moved end
            end
            -- A crash costs about what a rock does, and also stops the raft
            local room = if wallMove < 0 then leftClear else rightClear
            if room - 7 - math.abs(wallMove) < 2 then
                cost = cost + 1
            end
            return cost
        end

        local wantedSteer = math.clamp(wantedDeckX / DECK_STEER_RANGE, -1, 1)
        local bestSteer, bestCost = wantedSteer, penalty(wantedSteer)
        if bestCost == 0 then
            rafting.isEvadingRock = false
            return wantedDeckX, false
        end
        for _, steer in ipairs({ 0, 0.35, -0.35, 0.7, -0.7, 1, -1 }) do
            local allowed = not isCommitted or wantedSteer == 0 or (steer * wantedSteer > 0 and math.abs(steer) >= 0.7)
            local cost = if allowed then penalty(steer) else math.huge
            if cost < bestCost or (cost == bestCost and math.abs(steer - wantedSteer) < math.abs(bestSteer - wantedSteer)) then
                bestSteer, bestCost = steer, cost
            end
        end
        rafting.isEvadingRock = bestSteer ~= wantedSteer
        return bestSteer * DECK_STEER_RANGE, rafting.isEvadingRock
    end

    rafting.CHEST_RETRY_NOTICES = { ChestBlocked = true, ApproachChest = true }
    rafting.CHEST_DONE_NOTICES = { ChestAlreadyClaimed = true, ChestUnavailable = true }
    rafting.CHEST_ABORT_NOTICES = { NotAtRaftingStop = true, InventoryFull = true }

    function rafting.dismissChestRewardGui(force)
        if not force and rafting.autoDismissRewardGui == false and rafting.autoAcceptRewards == false then return false end
        local p = plr or Players.LocalPlayer or localPlayer
        local pg = nil
        pcall(function() pg = p and p:FindFirstChildWhichIsA("PlayerGui") end)
        if not pg then return false end
        local dismissed = false
        local vi = VirtualInput

        -- 1. Targeted dismissal for known reward / reveal modal ScreenGuis (RewardBoxReveal from TeamChestController, etc.)
        local targetGuiNames = { "RewardBoxReveal", "CaravanCrateReveal", "CowFavoriteReward", "FavoriteRewardPrompt", "QuestModal" }
        -- Field raid chest heal keeps its reveal open until hearts are full (fieldraid closes it)
        local raidHealing = not force and fieldraid.auto and fieldraid.chestBusy and fieldraid.inRaid()
        for _, tName in ipairs(targetGuiNames) do
            if raidHealing and tName == "RewardBoxReveal" then continue end
            local rGui = nil
            pcall(function() rGui = pg:FindFirstChild(tName) end)
            local isTargetActive = false
            pcall(function()
                if rGui and rGui:IsA("ScreenGui") and rGui.Enabled then
                    if tName == "RewardBoxReveal" then
                        local panel = rGui:FindFirstChild("Backdrop") and rGui.Backdrop:FindFirstChild("Panel")
                        if rGui:GetAttribute("RewardBox") ~= nil or (panel and panel:IsA("CanvasGroup") and panel.GroupTransparency < 0.9) then
                            isTargetActive = true
                        end
                    else
                        isTargetActive = true
                    end
                end
            end)
            if isTargetActive then
                local descs = nil
                pcall(function() descs = rGui:GetDescendants() end)
                if descs then
                    for _, desc in ipairs(descs) do
                        if isRewardDismissButton(desc) then
                            if activateGuiButton(desc, vi) then
                                dismissed = true
                            end
                        end
                    end
                end
                if dismissed or (rGui:GetAttribute("RewardBox") ~= nil) then
                    if vi and vi.SendKeyEvent and not game:GetService("GuiService").MenuIsOpen then
                        pcall(function()
                            vi:SendKeyEvent(true, Enum.KeyCode.Escape, false, game)
                            task.wait(0.04)
                            vi:SendKeyEvent(false, Enum.KeyCode.Escape, false, game)
                        end)
                    end
                    pcall(function() rGui.Enabled = false end)
                    dismissed = true
                end
            end
        end

        -- 2. General search across reward ScreenGuis and BillboardGuis
        local children = nil
        pcall(function() children = pg:GetChildren() end)
        if children then
            local ignoredGuiNames = {
                rayfield = true, cowhub = true, fjordraftinghud = true, trickortreatsign = true,
                fieldhud = true, barnbook = true, quickmenus = true, adminpanel = true,
                herdmenu = true, updatesmenu = true, cosmeticdetail = true, playermailbox = true,
                npcshoppanel = true, plotpanel = true, constructionpanel = true, atlaspage = true,
                gardenpanel = true, robloxgui = true, chat = true
            }
            for _, gui in ipairs(children) do
                local canCheck = false
                local gName = ""
                pcall(function()
                    if (gui:IsA("ScreenGui") or gui:IsA("BillboardGui")) and gui.Enabled then
                        gName = gui.Name:lower()
                        if not ignoredGuiNames[gName] and not gName:find("rayfield") and not gName:find("cowhub") and not gName:find("hud") then
                            if gui:GetAttribute("RewardBox") ~= nil
                                or gName:find("reward") or gName:find("reveal") or gName:find("chest")
                                or gName:find("crate") or gName:find("prize") or gName:find("loot") then
                                canCheck = true
                            end
                        end
                    end
                end)
                if canCheck then
                    local descs = nil
                    pcall(function() descs = gui:GetDescendants() end)
                    if descs then
                        for _, desc in ipairs(descs) do
                            if isRewardDismissButton(desc) then
                                if activateGuiButton(desc, vi) then
                                    dismissed = true
                                end
                            end
                        end
                    end
                end
            end
        end

        -- Escape toggles the Roblox menu when no reveal sinks it: never send it while the menu is up
        if dismissed and vi and vi.SendKeyEvent and not game:GetService("GuiService").MenuIsOpen then
            pcall(function()
                vi:SendKeyEvent(true, Enum.KeyCode.Escape, false, game)
                task.wait(0.04)
                vi:SendKeyEvent(false, Enum.KeyCode.Escape, false, game)
            end)
        end

        return dismissed
    end
end

function rafting.pollRewardGuiUntilDismissed(timeoutSecs, force)
    if not force and rafting.autoDismissRewardGui == false and rafting.autoAcceptRewards == false then return end
    timeoutSecs = timeoutSecs or 8.0
    task.spawn(function()
        local startTime = os.clock()
        while (os.clock() - startTime) < timeoutSecs do
            if not force and rafting.autoDismissRewardGui == false and rafting.autoAcceptRewards == false then break end
            local dismissed = rafting.dismissChestRewardGui(force)
            if dismissed then
                task.wait(0.3)
                if not rafting.dismissChestRewardGui(force) then
                    break
                end
            end
            task.wait(0.15)
        end
    end)
end

