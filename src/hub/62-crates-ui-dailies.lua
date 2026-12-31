-- ==========================
-- LUCKY CRATE OPENER: opens the selected crates only while Lucky Skies AND Barnyard Bonus are both
-- active (crate rolls use luck). Own loop, not the daily queue: waiting for luck must never hold farms paused.
--   Lucky Skies:    LuckySkiesRules.IsActive(serverTime)
--   Barnyard Bonus: state.Runtime.CountyFair.BoostEndsAt > serverTime
--   Open:           CraftRequest:FireServer({ Action = <action> }) (CraftingController:_send)
-- ==========================
local luckyCrates = {
    enabled = false,
    running = false,
    selected = {},               -- crate label -> true
    opened = 0,
    status = "Idle",
    statusCard = nil,
    OPEN_DELAY = 1.5,            -- game: 0.5 s action cooldown, up to 3 s for the result
    CRATES = {
        { label = "Blacksmith Crate", id = "BlacksmithCrate", action = "OpenBlacksmithCrate" },
        { label = "Sly Moon Box", id = "SlyMoonRewardBox", action = "OpenSlyMoonBox" },
        { label = "Fisherman Box", id = "FishermanRewardBox", action = "OpenFishermanBox" },
    },
}

function luckyCrates.setStatus(text)
    if luckyCrates.status == text then return end
    luckyCrates.status = text
    if luckyCrates.statusCard then
        pcall(function()
            if luckyCrates.statusCard.SetTitle then
                luckyCrates.statusCard:Set(text)
            else
                luckyCrates.statusCard:Set({ Title = "Lucky Crates", Content = text })
            end
        end)
    end
end

function luckyCrates.count(mats, id)
    local c = mats[id]
    if type(c) == "table" then return tonumber(c.Quantity or c.Count) or 0 end
    return tonumber(c) or 0
end

-- true, nil when both boosts are on; else false plus a reason for the status line
function luckyCrates.fullLuck(state)
    local now = workspace:GetServerTimeNow()
    local fair = state.Runtime and state.Runtime.CountyFair
    local barnyard = type(fair) == "table" and (tonumber(fair.BoostEndsAt) or 0) > now
    if luckyCrates.luckyRules == nil then
        local ok, mod = pcall(function() return require(cowGame.Shared.LuckySkiesRules) end)
        luckyCrates.luckyRules = ok and type(mod) == "table" and mod or false
    end
    local rules = luckyCrates.luckyRules
    local okL, lucky = pcall(function() return rules and rules.IsActive(now) end)
    lucky = okL and lucky == true
    if lucky and barnyard then return true end
    return false, "Lucky Skies " .. (lucky and "on" or "off") .. ", Barnyard Bonus " .. (barnyard and "on" or "off")
end

function luckyCrates.tick()
    if not (cosmetics.getProfile() and cosmetics.profileStore) then
        luckyCrates.setStatus("Waiting: game store not found")
        return 5
    end
    local ok, state = pcall(function() return cosmetics.profileStore:GetState() end)
    if not (ok and type(state) == "table" and type(state.Profile) == "table") then return 5 end
    local mats = state.Profile.Materials or {}
    local pick, total = nil, 0
    for _, c in ipairs(luckyCrates.CRATES) do
        if luckyCrates.selected[c.label] then
            local n = luckyCrates.count(mats, c.id)
            total += n
            if n > 0 and not pick then pick = c end
        end
    end
    if not pick then
        luckyCrates.setStatus(string.format("No selected crates owned · opened %d", luckyCrates.opened))
        return 10
    end
    local full, why = luckyCrates.fullLuck(state)
    if not full then
        luckyCrates.setStatus(string.format("Waiting: %s · %d crate(s)", why, total))
        return 1
    end
    dailies.fire("CraftRequest", { Action = pick.action })
    luckyCrates.opened += 1
    luckyCrates.setStatus(string.format("Opened %s · %d this session · %d left", pick.label, luckyCrates.opened, total - 1))
    return luckyCrates.OPEN_DELAY
end

function luckyCrates.start()
    if luckyCrates.running then return end
    luckyCrates.running = true
    hub.spawn(function()
        while luckyCrates.enabled and _G.CowHubLoaded do
            local ok, wait = pcall(luckyCrates.tick)
            if not ok then luckyCrates.setStatus("Error: " .. tostring(wait)) wait = 5 end
            task.wait(wait)
        end
        luckyCrates.running = false
        luckyCrates.setStatus("Idle")
    end)
end

-- ==========================
-- UI SETUP: Dailies Tab
-- ==========================
do
    local DailiesTab = tabs.Dailies

    DailiesTab:CreateSection({ Name = "Daily Rewards & Quests" })

    if DailiesTab.CreateText then
        pcall(function() dailies.statusCard = DailiesTab:CreateText({ name = "Dailies", text = dailies.status }) end)
    end
    if not dailies.statusCard and DailiesTab.CreateParagraph then
        pcall(function() dailies.statusCard = DailiesTab:CreateParagraph({ Title = "Dailies", Content = dailies.status }) end)
    end

    DailiesTab:CreateToggle({
        Name = "Auto Dailies (pauses other farms until done)",
        CurrentValue = false,
        Flag = "Toggle_Dailies",
        Callback = function(Value)
            dailies.enabled = Value
            if Value then dailies.start() else dailies.stop() end
        end,
    })

    ui.optionDropdown(DailiesTab, "Daily Queue", "Dropdown_DailiesQueue", {
        { label = "Daily Gift", default = true, fn = function(Value) dailies.gift = Value end },
        { label = "Large Cookie", default = true, fn = function(Value) dailies.cookie = Value end },
        { label = "Furniture Store Chest", default = true, fn = function(Value) dailies.furniture = Value end },
        { label = "Fisherman Daily", default = true, fn = function(Value) dailies.fisherman = Value end },
        { label = "Sly Moon Daily", default = true, fn = function(Value) dailies.slyMoon = Value end },
    })

    DailiesTab:CreateDropdown({
        Name = "Large Cookie",
        Options = { "Eat", "Save" },
        CurrentOption = { "Eat" },
        MultipleOptions = false,
        Flag = "Dropdown_DailiesCookie",
        Callback = function(Options)
            dailies.cookieMode = (type(Options) == "table" and Options[1]) or Options or "Eat"
        end,
    })

    DailiesTab:CreateButton({
        Name = "Run Once Now",
        Callback = function()
            task.spawn(function()
                local was = dailies.enabled
                dailies.enabled = true
                dailies.restUntil, dailies.fishRetryAt, dailies.furnitureRetryAt = 0, 0, 0
                local ok, err = pcall(dailies.tick)
                dailies.enabled = was
                if not ok then dailies.setStatus("Error: " .. tostring(err)) end
            end)
        end,
    })

    DailiesTab:CreateSection({ Name = "Lucky Crate Opener" })

    if DailiesTab.CreateText then
        pcall(function() luckyCrates.statusCard = DailiesTab:CreateText({ name = "Lucky Crates", text = luckyCrates.status }) end)
    end
    if not luckyCrates.statusCard and DailiesTab.CreateParagraph then
        pcall(function() luckyCrates.statusCard = DailiesTab:CreateParagraph({ Title = "Lucky Crates", Content = luckyCrates.status }) end)
    end

    local crateOptions = {}
    for _, c in ipairs(luckyCrates.CRATES) do
        table.insert(crateOptions, { label = c.label, default = false, fn = function(Value) luckyCrates.selected[c.label] = Value or nil end })
    end
    ui.optionDropdown(DailiesTab, "Crates to Open", "Dropdown_LuckyCrates", crateOptions)

    DailiesTab:CreateToggle({
        Name = "Auto Open Crates (Lucky Skies + Barnyard Bonus only)",
        CurrentValue = false,
        Flag = "Toggle_LuckyCrates",
        Callback = function(Value)
            luckyCrates.enabled = Value
            if Value then luckyCrates.start() end
        end,
    })
end

