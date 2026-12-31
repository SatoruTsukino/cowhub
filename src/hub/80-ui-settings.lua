-- ==========================
-- UI SETUP: Settings Tab
-- ==========================
do
    local SettingsTab = tabs.Settings

    SettingsTab:CreateSection({ Name = "Performance & Anti-Lag" })

    ui.optionDropdown(SettingsTab, "Performance", "Dropdown_Performance", {
        { label = "Map Optimizer", default = false, fn = function(Value)
            mapOptimizer.enabled = Value
            if Value then
                mapOptimizer.applyToWorld()
                mapOptimizer.startStreamHook()
                if Window and Window.Notify then
                    Window:Notify({
                        Title = "Anti-Lag Optimizer Enabled",
                        Content = "Simplified map materials, disabled heavy shadows/particles, and hooked chunk streaming.",
                        Duration = 3.5,
                    })
                end
            else
                mapOptimizer.stopStreamHook()
            end
        end },
        { label = "Auto-Clean Chunks", default = true, fn = function(Value)
            mapOptimizer.autoCleanStreamed = Value
        end },
        { label = "Disable 3D Render", default = false, fn = function(Value)
            pcall(function()
                RunService:Set3dRenderingEnabled(not Value)
            end)
        end },
    })

    SettingsTab:CreateSlider({
        Name = "FPS Cap (0 = off)",
        Range = {0, 60},
        Increment = 1,
        Suffix = "FPS",
        CurrentValue = 0,
        Flag = "Slider_FPSCapOrOff",
        Callback = function(Value)
            fps.capEnabled = Value > 0
            if fps.capEnabled then fps.currentCap = math.max(15, Value) end
            if setfpscap then pcall(function() setfpscap(fps.capEnabled and fps.currentCap or 60) end) end
        end,
    })

    SettingsTab:CreateSection({ Name = "Visuals / ESP" })

    ui.optionDropdown(SettingsTab, "ESP", "Dropdown_ESP", {
        { label = "Pen Boundary", default = false, fn = function(Value)
            penESP.show = Value
            penESP.update()
        end },
        { label = "Team Chest", default = false, fn = function(Value)
            chestESP.show = Value
            chestESP.update()
        end },
    })

    SettingsTab:CreateSection({ Name = "Teleports" })
    do
        local TELEPORTS = {
            { "Farming Area", function() farm.teleportTo(CFrame.new(6269, 706, -185)) end },
            { "Barn", function() task.spawn(caravan.teleportBarn) end },
            { "Town Auction", function() townAuction.teleportToStore() end },
            { "Fisherman Dock", function()
                -- Dock end of the Fisherman's walking route; fixed fallback if the house hasn't streamed in
                local ok, spot = pcall(function()
                    return workspace.CowWorld.Geometry.FarmerHouses.FishermansForest_FishermansHouse.FishingRoute["07_FishingSpot"]
                end)
                local pos = ok and spot and spot.Position or Vector3.new(-673, 700.5, 50)
                farm.teleportTo(CFrame.new(pos + Vector3.new(0, 3.5, 0), pos + Vector3.new(10, 3.5, 0)))
            end },
            { "Raft Yard Dock", function() rafting.teleportToRaftYard() end },
            { "Above Raft Deck", function() rafting.teleportToDeck() end },
        }
        local names, pick = {}, TELEPORTS[1][1]
        for _, t in ipairs(TELEPORTS) do table.insert(names, t[1]) end
        -- Picking only selects; the button teleports, so a saved pick never teleports on load
        SettingsTab:CreateDropdown({
            Name = "Teleport Location",
            Options = names,
            CurrentOption = { pick },
            MultipleOptions = false,
            Flag = "Dropdown_TeleportTarget",
            Callback = function(Option) pick = type(Option) == "table" and Option[1] or Option end,
        })
        SettingsTab:CreateButton({
            Name = "Teleport",
            Callback = function()
                for _, t in ipairs(TELEPORTS) do
                    if t[1] == pick then t[2]() return end
                end
            end,
        })
    end

    SettingsTab:CreateSection({ Name = "AFK Auto-Rejoin" })

    SettingsTab:CreateSlider({
        Name = "Auto-Rejoin & Resume Every (0 = off)",
        Range = {0, 12.0},
        Increment = 0.5,
        Suffix = " Hours",
        CurrentValue = 6.0,
        Flag = "Slider_AFKRejoin",
        Callback = function(Value)
            afkRelog.enabled = Value > 0
            if Value > 0 then
                afkRelog.interval = Value * 3600
                afkRelog.targetRejoinTime = os.time() + afkRelog.interval
            end
            afkRelog.updateUI()
        end,
    })

    pcall(function()
        afkRelog.statusCard = SettingsTab:CreateParagraph({
            Title = "AFK Rejoin Timer: Initializing...",
            Content = "State persistence: Ready"
        })
    end)

    SettingsTab:CreateSection({ Name = "Debug Logs & Script Controls" })

    ui.optionDropdown(SettingsTab, "Debug Logs (cowhub/chomplogs, caravan)", "Dropdown_DebugLogs", {
        { label = "Chomp Log", default = false, fn = function(Value) chomp.setDebug(Value) end },
        { label = "Caravan Log", default = false, fn = function(Value) caravan.setDebug(Value) end },
    })

    SettingsTab:CreateButton({
        Name = "Close Script & Destroy UI",
        Callback = function()
            pcall(function()
                if auction.scannerRunning and httpRequest and WEBHOOK_URL ~= "" then
                    task.spawn(function()
                        pcall(function()
                            httpRequest({
                                Url = WEBHOOK_URL,
                                Method = "POST",
                                Headers = {["Content-Type"] = "application/json"},
                                Body = HttpService:JSONEncode({["embeds"] = {{
                                    ["title"] = "🛑 Scanner Offline",
                                    ["description"] = "The script has been closed and the auction scanner is no longer active.",
                                    ["color"] = 0xFF0000,
                                    ["footer"] = {["text"] = "Auction Scanner • " .. os.date("%X")}
                                }}})
                            })
                        end)
                    end)
                end

                farm.on = false
                farm.autoChomp = false
                pcall(_G.CowHubChompCleanup)
                farm.autoChompMobs = false
                farm.autoFish = false
                autopilot.enabled = false
                autopilot.upgradeToken = nil
                _G.CowHubAutopilotToken = nil
                fieldraid.auto = false
                fieldraid.smith.enabled = false
                dailies.enabled = false
                bake.enabled = false
                _G.CowHubDailiesToken = nil
                _G.CowHubBakeToken = nil
                _G.CowHubSmithToken = nil
                cache.cleanupRippleTracking()
                dodge.auto = false

                if manatite then
                    pcall(function()
                        manatite.auto = false
                        manatite.showESP = false
                        manatite.cleanupVisuals()
                        manatite.model = nil
                        manatite.target = nil
                        manatite.payload = nil
                    end)
                end

                if mithril then
                    pcall(function()
                        mithril.auto = false
                        mithril.showESP = false
                        mithril.cleanupVisuals()
                        mithril.model = nil
                        mithril.orePart = nil
                        mithril.payload = nil
                    end)
                end

                if dodge then pcall(dodge.stop) end

                if afkRelog then
                    pcall(function()
                        afkRelog.enabled = false
                        afkRelog.isRejoining = false
                    end)
                end

                auction.scannerRunning = false
                pcall(function()
                    penESP.show = false
                    penESP.update()
                end)
                pcall(function()
                    chestESP.show = false
                    chestESP.update()
                end)

                pcall(function() table.clear(cache.activeAuraMobs) end)
                pcall(function() table.clear(cache.mithrilCaveMobSet) end)

                pcall(function()
                    if successVIM and VirtualInput then
                        VirtualInput:SendKeyEvent(false, Enum.KeyCode.E, false, game)
                    elseif keyrelease then
                        keyrelease(0x45)
                    elseif VirtualUser then
                        VirtualUser:SetKeyUp("0x65")
                    end
                end)

                for _, conn in ipairs(auction.connections) do
                    if conn and conn.Disconnect then
                        pcall(function() conn:Disconnect() end)
                    end
                end
                table.clear(auction.connections)

                auction.autoBidLoopRunning = false
                for _, conn in ipairs(auction.autoBidConnections) do
                    if conn and conn.Disconnect then
                        pcall(function() conn:Disconnect() end)
                    end
                end
                table.clear(auction.autoBidConnections)
                table.clear(auction.cards)
                table.clear(auction.customBidAmounts)

                if townAuction and townAuction.cleanup then
                    pcall(function() townAuction.cleanup() end)
                end

                if rafting and rafting.cleanup then
                    pcall(function() rafting.cleanup() end)
                end

                for _, conn in ipairs(scriptConnections) do
                    if conn and conn.Disconnect then
                        pcall(function() conn:Disconnect() end)
                    end
                end
                pcall(dailies.stop)
                hub.killAll()
                chomp.watchStats(false)
                if mapOptimizer and mapOptimizer.stopStreamHook then
                    pcall(function() mapOptimizer.stopStreamHook() end)
                end
                table.clear(scriptConnections)

                pcall(function() RunService:Set3dRenderingEnabled(true) end)
                if setfpscap then pcall(function() setfpscap(60) end) end

                if HeartbeatConnection then
                    pcall(function() HeartbeatConnection:Disconnect() end)
                    HeartbeatConnection = nil
                end
                pcall(function() if humanoid then humanoid:Move(Vector3.zero, false) end end)

                _G.CowHubLoaded = nil
                _G.CowHubRayfield = nil
                _G.CowHubWindow = nil
                _G.CowHubConnections = nil
                _G.CowHubHeartbeat = nil
            end)

            task.delay(0.05, function()
                pcall(function()
                    if Rayfield and Rayfield.Destroy then
                        Rayfield:Destroy()
                    elseif Window and Window.Unload then
                        Window:Unload()
                    end
                end)
            end)
        end,
    })

    -- Gen2 buttons have no text-alignment option, so centre this label on the built GUI.
    task.spawn(function()
        local text = "Close Script & Destroy UI"
        for _ = 1, 10 do
            task.wait(0.5)
            local roots = {}
            if gethui then pcall(function() table.insert(roots, gethui()) end) end
            pcall(function() table.insert(roots, game:GetService("CoreGui")) end)
            for _, guiRoot in ipairs(roots) do
                local ok, descendants = pcall(guiRoot.GetDescendants, guiRoot)
                if ok then
                    for _, label in ipairs(descendants) do
                        if (label:IsA("TextLabel") or label:IsA("TextButton")) and label.Text == text then
                            pcall(function()
                                label.TextXAlignment = Enum.TextXAlignment.Center
                                label.AutomaticSize = Enum.AutomaticSize.None
                                label.AnchorPoint = Vector2.new(0, label.AnchorPoint.Y)
                                label.Position = UDim2.new(0, 0, label.Position.Y.Scale, label.Position.Y.Offset)
                                label.Size = UDim2.new(1, 0, label.Size.Y.Scale, label.Size.Y.Offset)
                            end)
                            return
                        end
                    end
                end
            end
        end
    end)
end

-- ==========================
-- BOOT: Initialize 6-Hour AFK Timer & State Resume
-- (no asset preload: PreloadAsync on CowGame pulled every texture/mesh/sound into memory)
-- ==========================
afkRelog.startTimer()
afkRelog.checkAndResumeState()
