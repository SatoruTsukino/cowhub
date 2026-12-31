-- ==========================
-- UI SETUP: Autopilot Tab
-- ==========================
do
    local AutoTab = tabs.Autopilot

    AutoTab:CreateSection({ Name = "Autopilot" })
    if AutoTab.CreateParagraph then
        pcall(function() autopilot.statusCard = AutoTab:CreateParagraph({ Title = "Autopilot", Content = autopilot.status }) end)
    end

    AutoTab:CreateToggle({
        Name = "Enable Autopilot",
        CurrentValue = false,
        Flag = "Toggle_Autopilot",
        Callback = function(Value)
            autopilot.enabled = Value
            if Value then autopilot.start() else autopilot.stop() end
        end,
    })

    ui.optionDropdown(AutoTab, "Autopilot Options", "Dropdown_AutopilotOptions", {
        { label = "Auto Upgrades", default = true, fn = function(Value) autopilot.upgrades = Value end },
        { label = "Auto Aura", default = true, fn = function(Value) autopilot.aura = Value end },
        { label = "Auto Dailies", default = true, fn = function(Value) autopilot.dailies = Value end },
        { label = "Spirit Lanterns", default = true, fn = function(Value) autopilot.lanterns = Value end },
        { label = "Caravans", default = true, fn = function(Value) autopilot.caravans = Value end },
        { label = "Blacksmith Crates", default = true, fn = function(Value) autopilot.smith = Value end },
    })

    AutoTab:CreateToggle({
        Name = "Open Crates (off = only collect them)",
        CurrentValue = true,
        Flag = "Toggle_AutopilotCrates",
        Callback = function(Value) autopilot.crates = Value end,
    })

    AutoTab:CreateToggle({
        Name = "Auto-Upgrade and Aura While Autopilot Is Off",
        CurrentValue = false,
        Flag = "Toggle_AutoUpgrade",
        Callback = autopilot.setAutoUpgrade,
    })

    AutoTab:CreateSection({ Name = "Farms, First One Goes First" })
    for _, f in ipairs({
        { "1. Rebirth", "Rebirth", function(Value) autopilot.rebirth = Value end },
        { "2. Mining", "Mining", function(Value) autopilot.mine.on.ore = Value end },
        { "3. Wood", "Wood", function(Value) autopilot.mine.on.wood = Value end },
        { "4. Fishing", "Fishing", function(Value) autopilot.mine.on.fish = Value end },
    }) do
        AutoTab:CreateToggle({ Name = f[1], CurrentValue = true, Flag = "Toggle_Autopilot" .. f[2], Callback = f[3] })
    end

    AutoTab:CreateDropdown({
        Name = "Farm Between Tasks",
        Options = { "Field Raid", "River Rafting", "Grazing", autopilot.CLEARING, "Keep Current" },
        CurrentOption = { "Field Raid" },
        MultipleOptions = false,
        Flag = "Dropdown_AutopilotFiller",
        Callback = function(Options)
            autopilot.filler = (type(Options) == "table" and Options[1]) or Options or "Field Raid"
        end,
    })

    for _, group in ipairs({
        { section = "Resource Farming", name = "Resources to Farm", flag = "Dropdown_AutopilotResources", kind = nil },
        { section = "Wood", name = "Wood to Farm", flag = "Dropdown_AutopilotWood", kind = "wood" },
        { section = "Fishing Materials", name = "Materials to Fish For", flag = "Dropdown_AutopilotFishing", kind = "fish" },
    }) do
        AutoTab:CreateSection({ Name = group.section })
        local options = {}
        for _, r in ipairs(autopilot.mine.RESOURCES) do
            if r.kind == group.kind then
                table.insert(options, { label = r.label, default = false, fn = function(Value)
                    autopilot.mine.pick[r.id] = Value
                    autopilot.mine.raided, autopilot.mine.mithrilAt, autopilot.mine.cut = true, -math.huge, nil -- a new pick starts with the next free moment
                end })
            end
        end
        ui.optionDropdown(AutoTab, group.name, group.flag, options)
        for _, r in ipairs(autopilot.mine.RESOURCES) do
            if r.kind == group.kind then
                AutoTab:CreateInput({
                    Name = r.label .. " Goal (0 = no limit)",
                    CurrentValue = "0",
                    PlaceholderText = "Stop at this many in your inventory",
                    RemoveTextAfterFocusLost = false,
                    Flag = "Input_AutopilotGoal_" .. r.id,
                    Callback = function(Text)
                        local goal = autopilot.mineGoal(Text)
                        if goal then
                            autopilot.mine.goal[r.id] = goal
                        else
                            safeNotify({ Title = "Autopilot", Content = r.label .. " goal must be a number, like 500 or 5k. Kept "
                                .. (autopilot.mine.goal[r.id] or 0) .. ".", Duration = 5 })
                        end
                    end,
                })
            end
        end
    end

    AutoTab:CreateSection({ Name = "Rebirth" })

    AutoTab:CreateSlider({
        Name = "Reasonable Rebirth Time (above it: lanterns, then other farms first)",
        Range = {0.5, 24},
        Increment = 0.5,
        Suffix = " h",
        CurrentValue = 3,
        Flag = "Slider_AutopilotTargetHours",
        Callback = function(Value) autopilot.targetHours = Value end,
    })

    AutoTab:CreateSlider({
        Name = "Stop At Rebirth (0 = never)",
        Range = {0, 100},
        Increment = 1,
        Suffix = "",
        CurrentValue = 0,
        Flag = "Slider_AutopilotStopAt",
        Callback = function(Value) autopilot.stopAt = Value end,
    })
end

