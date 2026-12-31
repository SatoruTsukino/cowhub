-- ==========================
-- UI SETUP: Field Raid Tab
-- ==========================
do
    local RaidTab = tabs.Raids
    -- Horizontal row (Gen2 groups); falls back to the tab when groups are unavailable
    local function row()
        local ok, group = pcall(function() return RaidTab:CreateGroup({ direction = "row" }) end)
        fieldraid.uiRows = (fieldraid.uiRows or 0) + ((ok and group) and 1 or 0)
        return ok and group or RaidTab
    end

    RaidTab:CreateSection({ Name = "North River Field Raid" })
    if RaidTab.CreateParagraph then
        pcall(function() fieldraid.statusCard = RaidTab:CreateParagraph({ Title = "Field Raid", Content = fieldraid.status }) end)
    end

    RaidTab:CreateToggle({
        Name = "Auto Field Raid (forward only)",
        CurrentValue = false,
        Flag = "Toggle_FieldRaidAuto",
        Callback = function(Value)
            fieldraid.auto = Value
            if not Value then
                fieldraid.stopWalk()
                fieldraid.setStatus("Idle")
            end
            updateHeartbeatConnection()
        end,
    })

    RaidTab:CreateDropdown({
        Name = "Raid Focus",
        Options = { "Grazing", "Loot Runs", "XP Focus" },
        CurrentOption = { "Grazing" },
        MultipleOptions = false,
        Flag = "Dropdown_FieldRaidFocus",
        Callback = function(Options)
            local pick = (type(Options) == "table" and Options[1]) or Options
            fieldraid.focus = (pick == "Loot Runs" or pick == "XP Focus") and pick or "Grazing"
        end,
    })

    ui.optionDropdown(RaidTab, "Raid Options", "Dropdown_FieldRaidOptions", {
        { label = "Dodge Assist (manual play)", default = false, fn = function(Value) fieldraid.dodgeAssist = Value end },
        { label = "Kill Field Ogre", default = false, fn = function(Value) fieldraid.killOgre = Value end },
        { label = "Use Supplies (luck pot at Field 8)", default = false, fn = function(Value) fieldraid.suppliesOn = Value end },
    })

    RaidTab:CreateSlider({
        Name = "Max Field Level (deeper = richer wheat)",
        Range = {1, 10},
        Increment = 1,
        Suffix = "Field",
        CurrentValue = 10,
        Flag = "Slider_FieldRaidMaxLevel",
        Callback = function(Value) fieldraid.maxLevel = Value end,
    })

    RaidTab:CreateSlider({
        Name = "Max Run Time (0 = off)",
        Range = {0, 60},
        Increment = 1,
        Suffix = " min",
        CurrentValue = 0,
        Flag = "Slider_FieldRaidMaxMinutes",
        Callback = function(Value) fieldraid.maxMinutes = Value end,
    })

    local actions = row()
    actions:CreateButton({
        Name = "Teleport to Raid Camp",
        Callback = function()
            if not fieldraid.campTeleport() then
                safeNotify({ Title = "Field Raid", Content = "Not possible right now: in a raid or the harvest meadow, or the cow or the camp is still loading.", Duration = 4, Image = 4483362458 })
            end
        end,
    })
    actions:CreateButton({
        Name = "Bank & Leave",
        Callback = function()
            if fieldraid.inRaid() then
                fieldraid.leaving, fieldraid.exitVia = "manual", nil
                if not fieldraid.auto then
                    safeNotify({ Title = "Field Raid", Content = "Turn on Auto Field Raid to walk to the gate.", Duration = 5, Image = 4483362458 })
                end
            end
        end,
    })

    actions:CreateButton({
        Name = "Quick Leave",
        Callback = function() fieldraid.quickLeave() end,
    })

    -- Blacksmith shift lives on the Dailies tab
    local SmithTab = tabs.Dailies
    SmithTab:CreateSection({ Name = "Blacksmith Anvil Shift (Day)" })
    if SmithTab.CreateParagraph then
        pcall(function() fieldraid.smith.statusCard = SmithTab:CreateParagraph({ Title = "Blacksmith Shift", Content = fieldraid.smith.status }) end)
    end

    SmithTab:CreateToggle({
        Name = "Auto Blacksmith Shift",
        CurrentValue = false,
        Flag = "Toggle_SmithShift",
        Callback = function(Value)
            fieldraid.smith.enabled = Value
            if Value then fieldraid.smithStart() else fieldraid.smithStatus("Idle") end
        end,
    })
end

_G.CowHubFieldRaid = fieldraid -- debug handle (executor-side tests)

