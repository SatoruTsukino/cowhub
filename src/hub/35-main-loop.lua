-- ==========================
-- MAIN ENGINE HEARTBEAT LOOP (Concise Dispatcher)
-- ==========================
function updateHeartbeatConnection()
    if farm.on or farm.autoChomp or farm.autoFish or farm.autoChompMobs or dodge.auto or fieldraid.auto or (manatite and manatite.auto) or (mithril and mithril.auto) then
        if not HeartbeatConnection then
            HeartbeatConnection = hub.track(RunService.Heartbeat:Connect(function(dt)
            _G.CowHubHeartbeat = HeartbeatConnection
                if not root or not root.Parent or not root:IsA("BasePart") then
                    local currentCharacter = resolveCharacter()
                    if currentCharacter then
                        char = currentCharacter
                        root = resolveRoot(currentCharacter)
                    end
                end
                if not humanoid or not humanoid.Parent then
                    local currentCharacter = resolveCharacter()
                    if currentCharacter then
                        humanoid = resolveHumanoid(currentCharacter)
                    end
                end

                if not root or not humanoid or not root.Parent or not humanoid.Parent or humanoid.Health <= 0 then
                    if dodge.isUnderground then
                        dodge.isUnderground = false
                        pcall(function() if root and root:IsA("BasePart") then root.Anchored = false end end)
                    end
                    if dodge.isDodging then
                        dodge.isDodging = false
                        dodge.currentAttackingMob = nil
                    end
                    if manatite then
                        manatite.model = nil
                        manatite.target = nil
                        manatite.payload = nil
                    end
                    if mithril then
                        mithril.model = nil
                        mithril.orePart = nil
                        mithril.payload = nil
                    end
                    return
                end

                local now = os.clock()
                local rootPos = getRootPos(root)
                if not rootPos then return end
                if chomp.debug then chomp.flushLog(false) end
                if farm.botCheckActive then return end
                -- Caravan raid owns the character while it runs: every farm below pauses
                if caravan.active or autopilot.active or autopilot.mine.running or autopilot.gear.running or autopilot.owner == "smith" then return end

                -- Targeted background caches refresh (only when mobs need caching)
                if (farm.autoChompMobs or dodge.auto) and (now - cache.lastBackgroundTime > 1.5) then
                    cache.lastBackgroundTime = now
                    task.spawn(cache.cacheBackgroundElements)
                end

                -- Comprehensive memory sanitation
                cache.sanitizeMemory(now)

                -- 0. Priority Mob Attack Warning & Dodge Logic (Run Away & Surface Retreat)
                -- === AERIAL RETREAT: Low-Health Emergency Hover ===
                if aerial.active then
                    aerial.process(now, rootPos)
                    rootPos = getRootPos(root) or rootPos -- it may just have come down: no dodge from up there
                elseif dodge.auto and dodge.dodgeOnHeartsDecreased then
                    aerial.checkHealth(now, rootPos)
                end

                if dodge.auto and not aerial.active then
                    dodge.process(now, rootPos)
                elseif dodge.isDodging or dodge.isUnderground then
                    dodge.cleanup()
                end

                if chomp.debug then
                    if now - (chomp.lastFarmLog or 0) >= 5 then
                        chomp.lastFarmLog = now
                        local tgt = farm.currentTargetNode
                        chomp.log("farm", {
                            on = farm.on == true, pattern = farm.pattern, radius = farm.radius,
                            anchorDist = farm.anchorPos and math.sqrt(get2DDistanceSq(rootPos, farm.anchorPos)) or nil,
                            manatite = (manatite and manatite.auto) == true, mithril = (mithril and mithril.auto) == true,
                            dodging = dodge.isDodging == true, underground = dodge.isUnderground == true,
                            onlyMature = farm.onlyMatureGrass, stuck = farm.stuckCounter, unsticking = farm.isUnsticking == true,
                            target = tgt and tgt.Parent and cache.getNodeID(tgt) or nil,
                            nodes = #cache.grassNodes,
                        })
                    end
                end

                -- 1. Movement Logic
                -- Field raid autofarm owns movement while a run is live
                local raidOwnsMove = fieldraid.auto and fieldraid.inRaid()
                if fieldraid.auto then
                    fieldraid.tick(now, rootPos)
                end

                if farm.on and not (manatite and manatite.auto) and not (mithril and mithril.auto) and farm.anchorPos and not raidOwnsMove and not dodge.isDodging and not dodge.isUnderground then
                    farm.processMovement(dt, now, rootPos)
                end

                local prioritizedMobThisFrame = false

                -- 2. Priority Mob Aura Logic
                if farm.autoChompMobs then
                    prioritizedMobThisFrame = farm.processMobAura(now, rootPos)
                end

                -- 3. Raycast Grass Chomp Logic (Yields to Mobs & Dodging)
                if farm.autoChomp and chomp.mode == "Natural" and fieldraid.chestNear(now) then
                    chomp.release() -- let go of the graze key while a raid chest is being opened
                elseif farm.autoChomp and chomp.mode == "Natural" then
                    -- Natural: the game's InputController targets and paces; we keep E engaged
                    if not (manatite and manatite.auto) and not (mithril and mithril.auto) and not dodge.isUnderground then
                        chomp.tickNatural(now)
                    end
                elseif farm.autoChomp and not (manatite and manatite.auto) and not (mithril and mithril.auto) and not prioritizedMobThisFrame and not dodge.isUnderground and not dodge.isDodging then
                    farm.processGrassChomp(now, rootPos)
                end

                -- 4. Auto-Fishing Logic
                if farm.autoFish and not (manatite and manatite.auto) and not (mithril and mithril.auto) then
                    farm.processFishing(now, rootPos)
                end

                -- Threat clearing detection
                local hasNearbyThreat = dodge.checkNearbyThreat(now, rootPos, prioritizedMobThisFrame)

                -- 5. Manatite Farm Logic
                if manatite and manatite.auto and not dodge.isUnderground and not dodge.isDodging and not aerial.active and not (dodge.prioritizeMobsOverManatite and hasNearbyThreat) then
                    manatite.process(now, rootPos)
                end

                -- 6. Mithril Ore Farm Logic
                if mithril and mithril.auto and not dodge.isUnderground and not dodge.isDodging and not aerial.active and not (dodge.prioritizeMobsOverManatite and hasNearbyThreat) then
                    mithril.process(now, rootPos)
                end
            end))
        end
    else
        if HeartbeatConnection then
            HeartbeatConnection:Disconnect()
            HeartbeatConnection = nil
            _G.CowHubHeartbeat = nil
        end
        dodge.stop()
        if not farm.on and humanoid then humanoid:Move(Vector3.zero, false) end
    end
end

