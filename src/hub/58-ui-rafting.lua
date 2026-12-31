-- ==========================
-- UI SETUP: Fjord Rafting Tab
-- ==========================
do
    local RaftingTab = tabs.Rafting

    RaftingTab:CreateSection({ Name = "Live Voyage Telemetry" })

    local initialRaftStatusTitle = "Fjord Rafting: Idle at Raft Yard"
    local initialRaftStatusBody = "Rafting inactive. Click 'Start Rafting Voyage' to begin."
    if RaftingTab.CreateText then
        pcall(function()
            rafting.statusCard = RaftingTab:CreateText({
                name = initialRaftStatusTitle,
                text = initialRaftStatusBody
            })
        end)
    end
    if not rafting.statusCard and RaftingTab.CreateParagraph then
        pcall(function()
            rafting.statusCard = RaftingTab:CreateParagraph({
                Title = initialRaftStatusTitle,
                Content = initialRaftStatusBody
            })
        end)
    end

    local initialTelemTitle = "Raft Telemetry | HP: --/-- | Energy: --/--"
    local initialTelemBody = "Speed: 0.0 kts | Steering: 0.00 | Pos: N/A\nReach: Harbour | Boosting: false | Adrift: false"
    if RaftingTab.CreateText then
        pcall(function()
            rafting.telemetryCard = RaftingTab:CreateText({
                name = initialTelemTitle,
                text = initialTelemBody
            })
        end)
    end
    if not rafting.telemetryCard and RaftingTab.CreateParagraph then
        pcall(function()
            rafting.telemetryCard = RaftingTab:CreateParagraph({
                Title = initialTelemTitle,
                Content = initialTelemBody
            })
        end)
    end

    RaftingTab:CreateSection({ Name = "Session Controls" })

    RaftingTab:CreateToggle({
        Name = "Enable Automated Rafting",
        CurrentValue = false,
        Flag = "Toggle_Rafting_Enabled",
        Callback = function(Value)
            rafting.enabled = Value
            rafting.telemetryEvent("RaftAutoPilot", { Enabled = Value, Status = rafting.status })
            if Value then
                rafting.cancelLooting = false
                rafting.isEndingVoyage = false
                rafting.lastStepOkAt = nil
                rafting.initClientListener()
                rafting.startSteeringLoop()
                Window:Notify({ Title = "Rafting Auto-Pilot", Content = "Auto-Pilot enabled. Raft will steer along the selected route.", Duration = 3 })
            else
                rafting.stopSteeringLoop()
            end
            rafting.updateCards()
        end,
    })

    RaftingTab:CreateToggle({
        Name = "Auto-Loop Voyages (Repeat Runs)",
        CurrentValue = false,
        Flag = "Toggle_Rafting_AutoLoop",
        Callback = function(Value)
            rafting.autoLoop = Value
        end,
    })

    do
        local row = RaftingTab:CreateGroup()
        row:CreateButton({
            Name = "Start Rafting Voyage",
            Callback = function()
                task.spawn(rafting.startVoyage)
            end,
        })

        row:CreateButton({
            Name = "Sail Now / Cast Off",
            Callback = function()
                rafting.castOff()
                Window:Notify({ Title = "Sailing", Content = "Cast off signal sent!", Duration = 3 })
            end,
        })

        row:CreateButton({
            Name = "Return to Shore / Dock",
            Callback = function()
                rafting.endVoyage()
            end,
        })
    end

    RaftingTab:CreateSection({ Name = "Route Navigation Settings" })

    RaftingTab:CreateDropdown({
        Name = "Rafting Route Profile",
        Options = {
            "Leftmost Clearings & Caves (Far-North / Left-Left-Forward)",
            "Hybrid Dynamic Explorer (Custom Selection)",
            "Clearing & Chest Explorer (All Clearings)",
            "North Channels (Caves & Drops)",
            "South Channels (Scenic & Clearings)",
            "Fast Sea Run (Center/Direct)"
        },
        CurrentOption = {"Hybrid Dynamic Explorer (Custom Selection)"},
        Flag = "Dropdown_Rafting_Route",
        Callback = function(Option)
            local chosen = type(Option) == "table" and Option[1] or Option
            rafting.route = chosen or "Hybrid Dynamic Explorer (Custom Selection)"
            rafting.updateCards()
        end,
    })

    RaftingTab:CreateSection({ Name = "Target Sites Selection by Level & River Bank" })

    RaftingTab:CreateDropdown({
        Name = "Zone 1: Level 1 Sites (Upper Fjord - Reach 1)",
        Options = {
            "[Left] Clearing 01 (Level 1, North Bank)",
            "[Left] Cubby 01 Cave (Level 1, North Bank)",
            "[Right] Cubby 02 Cave (Level 1, South Bank)",
            "[Right] Clearing 02 (Level 1, South Bank)"
        },
        CurrentOption = {
            "[Right] Clearing 02 (Level 1, South Bank)"
        },
        MultipleOptions = true,
        Flag = "Dropdown_Rafting_Zone1",
        Callback = function(Options)
            rafting.updateZoneSites(1, Options)
        end,
    })

    RaftingTab:CreateDropdown({
        Name = "Zone 2: Level 2 Sites (Mid-Fjord Canyon - Reach 3)",
        Options = {
            "[Left] Clearing 03 (Level 2, North Bank)",
            "[Center] Cubby 03 Cave (Level 2, Center/South Bank)",
            "[Right] Clearing 04 (Level 2, South Bank)"
        },
        CurrentOption = {
            "[Left] Clearing 03 (Level 2, North Bank)",
            "[Right] Clearing 04 (Level 2, South Bank)"
        },
        MultipleOptions = true,
        Flag = "Dropdown_Rafting_Zone2",
        Callback = function(Options)
            rafting.updateZoneSites(2, Options)
        end,
    })

    RaftingTab:CreateDropdown({
        Name = "Zone 3: Level 3 Delta Sites (Lower Fjord - Reach 5)",
        Options = {
            "[Far-Left] Clearing 05 (Level 3, North 1 Channel)",
            "[Left] Cubby 04 Cave (Level 3, North 2 Channel)",
            "[Mid-Left] Clearing 06 (Level 3, North-Center Channel)",
            "[Mid-Right] Clearing 07 (Level 3, South-Center Channel)",
            "[Far-Right] Clearing 08 (Level 3, South 1 Channel)"
        },
        CurrentOption = {
            "[Far-Left] Clearing 05 (Level 3, North 1 Channel)",
            "[Mid-Left] Clearing 06 (Level 3, North-Center Channel)",
            "[Mid-Right] Clearing 07 (Level 3, South-Center Channel)",
            "[Far-Right] Clearing 08 (Level 3, South 1 Channel)"
        },
        MultipleOptions = true,
        Flag = "Dropdown_Rafting_Zone3",
        Callback = function(Options)
            rafting.updateZoneSites(3, Options)
        end,
    })

    RaftingTab:CreateDropdown({
        Name = "Zone 4: Level 4 Terminus Sites (Delta Terminus - Reach 7 & Caves)",
        Options = {
            "[Left] Cubby 05 Cave (Level 4, North 1 Channel)",
            "[Mid-Left] Clearing 09 (Level 4, North 2 Channel)",
            "[Mid-Left] Clearing 10 (Level 4, North 2 Channel)",
            "[Mid-Right] Cave 11 (Level 4, South 2 Channel)",
            "[Far-Right] Cave 12 (Level 4, South Terminus)"
        },
        CurrentOption = {
            "[Mid-Left] Clearing 09 (Level 4, North 2 Channel)",
            "[Mid-Left] Clearing 10 (Level 4, North 2 Channel)"
        },
        MultipleOptions = true,
        Flag = "Dropdown_Rafting_Zone4",
        Callback = function(Options)
            rafting.updateZoneSites(4, Options)
        end,
    })

    do
        local row = RaftingTab:CreateGroup()
        row:CreateButton({
            Name = "Select All Sites (All 4 Zones)",
            Callback = function()
                rafting.selectAllSites = true
                rafting.selectAllClearings = false
                if rafting.allSites then
                    local combined = {}
                    for _, s in ipairs(rafting.allSites) do
                        combined[s.Id] = true
                    end
                    rafting.selectedClearings = combined
                end
                rafting.updateCards()
            end,
        })

        row:CreateButton({
            Name = "Clear All Sites (All 4 Zones)",
            Callback = function()
                rafting.selectAllSites = false
                rafting.selectAllClearings = false
                rafting.selectedClearings = {}
                rafting.selectedByZone = { [1] = {}, [2] = {}, [3] = {}, [4] = {} }
                rafting.updateCards()
            end,
        })
    end

    ui.optionDropdown(RaftingTab, "Voyage Options", "Dropdown_RaftVoyageOptions", {
        { label = "Auto-Continue", default = true, fn = function(Value)
            rafting.autoContinueFromDock = Value
        end },
        { label = "Collect All Chests", default = true, fn = function(Value)
            rafting.collectAllLootChests = Value
            rafting.updateCards()
        end },
    })

    RaftingTab:CreateSection({ Name = "Automation & Safety" })

    ui.optionDropdown(RaftingTab, "Safety Options", "Dropdown_RaftSafety", {
        { label = "Natural Mode (no teleports)", default = false, fn = function(Value)
            rafting.naturalMode = Value
            rafting.updateCards()
        end },
        { label = "Auto-Recover", default = true, fn = function(Value)
            rafting.autoRecoverOverboard = Value
        end },
        { label = "Auto-Boost", default = true, fn = function(Value)
            rafting.autoBoost = Value
        end },
        { label = "Auto-Evade", default = true, fn = function(Value)
            rafting.autoEvadeHobgoblins = Value
        end },
        { label = "Auto-Repair Beams", default = true, fn = function(Value)
            rafting.autoRepair = Value
        end },
    })

    -- STAGING ONLY BEGIN
    RaftingTab:CreateSlider({
        Name = "Min Stamina to Boost (%)",
        Range = {10, 90},
        Increment = 5,
        Suffix = "%",
        CurrentValue = rafting.minBoostStamina,
        Flag = "Slider_Rafting_MinBoostStamina",
        Callback = function(Value)
            rafting.minBoostStamina = Value
        end,
    })

    RaftingTab:CreateSlider({
        Name = "Emergency Return Health",
        Range = {10, 80},
        Increment = 5,
        Suffix = " HP",
        CurrentValue = rafting.emergencyReturnHp,
        Flag = "Slider_Rafting_EmergencyReturnHp",
        Callback = function(Value)
            rafting.emergencyReturnHp = Value
        end,
    })

    RaftingTab:CreateSlider({
        Name = "Dock Stop Delay (Seconds)",
        Range = {2, 30},
        Increment = 1,
        Suffix = "s",
        CurrentValue = rafting.dockMaxWaitSeconds,
        Flag = "Slider_Rafting_DockWait",
        Callback = function(Value)
            rafting.dockMaxWaitSeconds = Value
        end,
    })
    -- STAGING ONLY END
end

