-- ==========================
-- UI SETUP: Farm -> Ore Farm (Manatite or Mithril; they never run together)
-- ==========================
do
    local MiningTab = tabs.Farm
    local ORE_MANATITE, ORE_MITHRIL = "Manatite (Sea Maze)", "Mithril (Crystal Geode)"
    local ore = { kind = ORE_MANATITE, on = false }

    local function setManatite(Value)
        manatite.auto = Value
        if Value then
            manatite.model = nil
            manatite.target = nil
            manatite.payload = nil
            manatite.lastSearchTime = 0

            Window:Notify({
                Title = "Manatite Farm Enabled",
                Content = "Teleporting to Sea Maze Manatite clusters & chomping...",
                Duration = 3,
                Image = 4483362458,
            })
        else
            manatite.model = nil
            manatite.target = nil
            manatite.payload = nil
        end
        updateHeartbeatConnection()
    end

    local function setMithril(Value)
        mithril.auto = Value
        if Value then
            mithril.model = nil
            mithril.orePart = nil
            mithril.payload = nil
            mithril.lastSearchTime = 0

            Window:Notify({
                Title = "Mithril Farm Enabled",
                Content = "Teleporting to Crystal Geode Mithril ores & chomping...",
                Duration = 3,
                Image = 4483362458,
            })
        else
            mithril.model = nil
            mithril.orePart = nil
            mithril.payload = nil
        end
        updateHeartbeatConnection()
    end

    -- Turn the selected ore on/off; the other one is always off
    function ore.apply()
        local wantMan = ore.on and ore.kind == ORE_MANATITE
        local wantMit = ore.on and ore.kind == ORE_MITHRIL
        if manatite.auto ~= wantMan then setManatite(wantMan) end
        if mithril.auto ~= wantMit then setMithril(wantMit) end
    end

    -- AFK resume / dailies restore still name the old per-ore flags
    function ore.enable(kind)
        -- on first: the dropdown callback below must not switch the resumed ore off
        ore.kind, ore.on = kind == "Mithril" and ORE_MITHRIL or ORE_MANATITE, true
        pcall(function() Window:Set("Dropdown_OreType", { ore.kind }) end)
        pcall(function() Window:Set("Toggle_OreFarm", true) end)
        ore.apply()
    end
    _G.CowHubOre = ore

    MiningTab:CreateSection({ Name = "Ore Farm" })

    MiningTab:CreateDropdown({
        Name = "Ore",
        Options = { ORE_MANATITE, ORE_MITHRIL },
        CurrentOption = { ORE_MANATITE },
        MultipleOptions = false,
        Flag = "Dropdown_OreType",
        Callback = function(Option)
            local pick = type(Option) == "table" and Option[1] or Option
            ore.kind = pick == ORE_MITHRIL and ORE_MITHRIL or ORE_MANATITE
            ore.apply()
        end,
    })

    MiningTab:CreateToggle({
        Name = "Enable Ore Farm",
        CurrentValue = false,
        Flag = "Toggle_OreFarm",
        Callback = function(Value)
            ore.on = Value == true
            ore.apply()
        end,
    })

    ui.optionDropdown(MiningTab, "Ore Options", "Dropdown_OreOptions", {
        { label = "ESP", default = false, fn = function(Value)
            manatite.showESP = Value
            mithril.showESP = Value
            manatite.updateESP()
            mithril.updateESP()
        end },
        { label = "Safe Crystal Retreat", default = true, fn = function(Value)
            dodge.retreatOnThreat = Value
            dodge.prioritizeMobsOverManatite = not Value
        end },
    })

    MiningTab:CreateDropdown({
        Name = "Selection Order (Yield: Manatite only)",
        Options = {"Nearest Available", "Alphabetical (A-Z)", "Largest Crystal Yield"},
        CurrentOption = {"Largest Crystal Yield"},
        MultipleOptions = false,
        Flag = "Dropdown_OreOrder",
        Callback = function(Option)
            local selection = tostring(type(Option) == "table" and Option[1] or Option)
            if selection == "Alphabetical (A-Z)" then
                manatite.order, mithril.order = selection, selection
            elseif string.find(string.lower(selection), "yield", 1, true) then
                manatite.order, mithril.order = "Largest Crystal Yield", "Nearest Available"
            else
                manatite.order, mithril.order = "Nearest Available", "Nearest Available"
            end
        end,
    })

    -- STAGING ONLY BEGIN
    MiningTab:CreateSlider({
        Name = "Ore Chomp Delay",
        Range = {0.05, 0.5},
        Increment = 0.01,
        Suffix = "s",
        CurrentValue = 0.1,
        Flag = "Slider_OreDelay",
        Callback = function(Value)
            manatite.delay, mithril.delay = Value, Value
        end,
    })

    MiningTab:CreateSlider({
        Name = "Ore Teleport Height Offset",
        Range = {0, 8},
        Increment = 0.5,
        Suffix = "Studs",
        CurrentValue = 2.5,
        Flag = "Slider_OreHeight",
        Callback = function(Value)
            manatite.heightOffset, mithril.heightOffset = Value, Value
        end,
    })
    -- STAGING ONLY END
end

