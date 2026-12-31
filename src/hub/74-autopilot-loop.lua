-- Is the rebirth too far off? Looked at again every second, so a new lantern counts as soon as it is there.
-- Returns the line for the status card. Without lanterns, or with the quest boxes that hold them never done or opened, there is nothing to wait for.
function autopilot.checkLanternWait(profile, held, need)
    local was, config = autopilot.lanternWait, autopilot.modules()
    local rebirths = tonumber(profile.Rebirths) or 0
    local mine = (tonumber(profile.SpiritLanterns) or 0) + luckyCrates.count(profile.Materials or {}, "SpiritLantern")
    local function cost(k) return config.GetRebirthRequirement(rebirths, nil, mine + k) end
    local hours
    if need and autopilot.lanterns and autopilot.dailies and not autopilot.lanternsBroken and not autopilot.rush then
        hours = autopilot.rebirthHours(cost(0), held, autopilot.rate)
    end
    autopilot.lanternWait = autopilot.tooLong(was, hours, autopilot.targetHours)
    if was and not autopilot.lanternWait then
        safeNotify({ Title = "Autopilot", Content = "The next rebirth is within reach again. Back to farming for it.", Duration = 6 })
    end
    if not autopilot.lanternWait then return nil end
    local left = 86400 - workspace:GetServerTimeNow() % 86400
    return string.format("Rebirth is %s h away: other farms first until %d more Spirit Lanterns · next daily quests in %d h %02d min%s",
        hours < 1e4 and string.format("%.0f", hours) or "over 10000",
        autopilot.lanternsNeeded(cost, held, (autopilot.rate.perHour or 0) * autopilot.targetHours, 60),
        math.floor(left / 3600), math.floor(left % 3600 / 60),
        autopilot.crates and "" or " · Open Crates is off, so the lanterns stay in the quest boxes")
end

function autopilot.tick(token)
    autopilot.checkOwner()
    if farm.botCheckActive then autopilot.setStatus("Paused: human check, please answer it") return end
    local profile = cosmetics.getProfile()
    if not profile then autopilot.setStatus("Waiting for the game profile") return end
    local config, upgradeConfig = autopilot.modules()
    local held = chomp.getCalories() or tonumber(profile.Calories) or 0
    local rebirths = tonumber(profile.Rebirths) or 0
    autopilot.keepRate(rebirths)
    autopilot.trackRate(held)

    local wantRebirth = autopilot.rebirth and (autopilot.stopAt <= 0 or rebirths < autopilot.stopAt)
    local need = wantRebirth and config.GetRebirthRequirement(rebirths, nil, profile.SpiritLanterns) or nil
    autopilot.noRaids = rebirths < autopilot.RAID_REBIRTHS
    autopilot.rush = autopilot.noRaids and need ~= nil and autopilot.filler == "Field Raid"

    -- With raids open every upgrade comes first: stronger raids pay for the next rebirth
    autopilot.upgradesLeft = autopilot.upgrades and not autopilot.noRaids and autopilot.upgradeFails < 5
        and #autopilot.upgradePlan(upgradeConfig, type(profile.UpgradeLevels) == "table" and profile.UpgradeLevels or {}, math.huge, 1) > 0
    autopilot.rebirthReady = need ~= nil and held >= need and not autopilot.upgradesLeft and autopilot.fails < autopilot.MAX_FAILS
        and os.clock() >= autopilot.rebirthRetryAt and (tonumber(plr:GetAttribute("CowAuctionHeld")) or 0) <= 0
    if rafting.voyage or rafting.onTeam() then autopilot.gear.boatOutAt = os.clock() end
    if not autopilot.gear.running then
        autopilot.gear.WOOD = autopilot.boatWood(require(cowGame.Shared.RaftBuild), require(cowGame.Shared.KickCombat), profile,
            tonumber(plr:GetAttribute("CowUpgrade_HindStrength")) or 0)
    end
    autopilot.gear.due = not autopilot.rush and autopilot.gearDue(profile, require(cowGame.Shared.CraftingConfig)) or nil
    if fieldraid.inRaid() then autopilot.mine.raided = true end
    autopilot.dailiesDue = dailies.waiting()
    autopilot.mine.due = not autopilot.rush and autopilot.mineDue(profile.Materials or {})
    local waitNote = autopilot.checkLanternWait(profile, held, need)
    if os.clock() - autopilot.startedAt < 5 then autopilot.setStatus("Starting") return end -- saved settings still loading
    -- A voyage nobody steers (the hub was reloaded mid-river) would keep the cow on the raft team for good
    if rafting.onTeam() and not rafting.enabled and not rafting.voyage and autopilot.filler ~= "Keep Current"
        and os.clock() >= (autopilot.orphanRaftAt or 0) then
        autopilot.orphanRaftAt = os.clock() + 60
        task.spawn(rafting.endVoyage)
    end
    -- Raids only pay for rebirths and upgrades. Nothing to pay for: leave this one, then farm resources
    local short = autopilot.upgradesLeft
        and #autopilot.upgradePlan(upgradeConfig, type(profile.UpgradeLevels) == "table" and profile.UpgradeLevels or {}, held, 1) == 0
    local off = autopilot.filler == "Field Raid" and not autopilot.noRaids and not short and (need == nil or autopilot.lanternWait)
    if not fieldraid.inRaid() and plr:GetAttribute("CowFieldRaidRewardRoom") == nil then
        autopilot.raidsOff = off
    elseif off and fieldraid.inRaid() then
        fieldraid.leaveNow()
    end
    autopilot.applySettings()

    local perHour = autopilot.rate.perHour
    local summary = string.format("Rebirth %d%s · %s/hr · %d Spirit Lanterns, %d lit · %d rebirths this session", rebirths,
        need and string.format(" · %s / %s", formatCompact(held), formatCompact(need)) or "",
        perHour and formatCompact(perHour) or "measuring", luckyCrates.count(profile.Materials or {}, "SpiritLantern"),
        tonumber(profile.SpiritLanterns) or 0, autopilot.done)
    if waitNote then summary = waitNote .. "\n" .. summary end
    local goals = autopilot.mineSummary(profile.Materials or {})
    if goals ~= "" then summary ..= "\n" .. goals end
    if autopilot.mine.note then summary ..= "\n" .. autopilot.mine.note end
    if autopilot.gear.note then summary ..= "\n" .. autopilot.gear.note end

    -- Whatever the cow is doing; not once the rebirth is affordable, as that spends and resets everything
    if autopilot.upgrades and not autopilot.rebirthReady and not autopilot.active then
        autopilot.buyUpgrades(function() return autopilot.alive(token) end, autopilot.noRaids and need or nil)
    end

    if fieldraid.inRaid() then
        if autopilot.gear.due == autopilot.gear.ARMOR and autopilot.gear.urgent then fieldraid.leaveNow() else autopilot.watchRaid(held, need) end
        autopilot.setStatus("Field raid (" .. tostring(fieldraid.status) .. ")\n" .. summary)
        return
    end
    local busy = autopilot.busyReason()
    if busy then autopilot.setStatus("Waiting: " .. busy .. "\n" .. summary) return end

    if autopilot.gear.due and autopilot.claim("gear") then
        local what = autopilot.gear.due
        autopilot.gear.running, autopilot.gear.status = true, what
        hub.spawn(function() autopilot.gearTrip(token, what) end)
        return
    end
    if autopilot.aura then autopilot.spendAura(function() return autopilot.alive(token) end) end
    -- Only while the cow is free: the game refuses a lantern in the middle of mining or a caravan
    while need and autopilot.lanterns and not autopilot.upgradesLeft and not autopilot.rebirthReady and autopilot.alive(token) and not autopilot.busyReason()
        and autopilot.lightLantern(cosmetics.getProfile() or profile, held) do task.wait(0.5) end
    if autopilot.rebirthReady then autopilot.doRebirth(token, profile) return end
    if need and autopilot.upgradesLeft then
        summary = "All upgrades first, then the rebirth\n" .. summary
    elseif need and held >= need then
        -- Can't rebirth right now: say why and farm on
        if (tonumber(plr:GetAttribute("CowAuctionHeld")) or 0) > 0 then
            -- Rebirthing spends everything held, so let the auction settle first
            summary = "Rebirth ready, waiting: Calories held in an auction bid\n" .. summary
        elseif autopilot.fails >= autopilot.MAX_FAILS then
            summary = "Rebirth keeps failing; restart Autopilot to retry\n" .. summary
        else
            summary = "Rebirth failed, retrying soon\n" .. summary
        end
    end
    if autopilot.mine.due and autopilot.nextUp() == "resource farming" and autopilot.claim("resources") then
        autopilot.mine.running, autopilot.mine.due = true, false
        autopilot.mine.status = "mining"
        hub.spawn(function() autopilot.minePass(token) end)
        return
    end
    local first = autopilot.nextUp()
    if autopilot.filler == "River Rafting" and not first and autopilot.raftDue(profile) and autopilot.claim("rafting") then
        hub.spawn(function() autopilot.raftTrip(token) end)
        return
    end
    if autopilot.fillerNow() == autopilot.CLEARING and not first then autopilot.grazeClearing() end
    if autopilot.rush then summary = "Field raids open at rebirth " .. autopilot.RAID_REBIRTHS .. ": only rebirths until then\n" .. summary end
    if autopilot.fillerNow() == autopilot.FARMS then
        summary = (need and "No raids while the rebirth waits" or "No raids: Rebirth is off or done, and the upgrades are paid for")
            .. ". Next: ores, trees, fishing and quests as they come up\n" .. summary
    end
    autopilot.setStatus("Farming (" .. autopilot.fillerNow() .. ")\n" .. (autopilot.raft.last and autopilot.raft.last .. "\n" or "") .. summary)
end

function autopilot.raftDue(profile)
    local rafts = profile.Rafting
    return not rafting.voyage and os.clock() >= autopilot.raft.retryAt
        and type(rafts) == "table" and type(rafts.Raft) == "table"
end

-- River Rafting filler: one voyage at a time, so everything that goes first gets its turn in between
function autopilot.raftTrip(token)
    local r = autopilot.raft
    local ok, sailed, why, chests = pcall(rafting.runVoyage, {
        fallback = dailies.RAFT_SITES, -- no site picked in the Rafting tab
        alive = function() return autopilot.alive(token) end,
    })
    if ok and sailed then
        r.fails, r.done = 0, r.done + 1
        r.last = string.format("Voyage %d: %d chests, %s", r.done, chests or 0, tostring(why))
    else
        r.fails += 1
        r.retryAt = os.clock() + (r.fails % 3 == 0 and 600 or 20)
        r.last = "Voyage failed: " .. tostring(ok and why or sailed)
    end
    autopilot.mine.raided = true
    fieldraid.returnedAt = os.clock()
    autopilot.release("rafting")
end

function autopilot.start()
    if autopilot.running then return end
    autopilot.running = true
    autopilot.fails, autopilot.rebirthRetryAt, autopilot.lanternsBroken, autopilot.upgradeFails = 0, 0, false, 0
    autopilot.startedAt, autopilot.owner = os.clock(), nil
    local token = {}
    _G.CowHubAutopilotToken = token
    hub.spawn(function()
        while autopilot.alive(token) do
            local ok, err = pcall(autopilot.tick, token)
            if not ok then autopilot.setStatus("Error: " .. tostring(err)) end
            task.wait(1)
        end
    end)
end

-- Upgrades and aura points for a user who plays by hand. While Autopilot is on, its own option decides
function autopilot.setAutoUpgrade(on)
    local token = on and {} or nil
    autopilot.upgradeToken = token
    if not on then return end
    local function alive()
        return autopilot.upgradeToken == token and _G.CowHubLoaded and not autopilot.enabled
            and plr:GetAttribute("CowRebirthing") ~= true
    end
    hub.spawn(function()
        while autopilot.upgradeToken == token do
            if alive() then
                pcall(autopilot.spendAura, alive)
                pcall(autopilot.buyUpgrades, alive)
            end
            task.wait(2)
        end
    end)
end

-- Off hands every setting back the way the user had it
function autopilot.stop()
    if not autopilot.running then return end
    autopilot.running, autopilot.rebirthReady, autopilot.owner = false, false, nil
    autopilot.lanternWait, autopilot.raidsOff = false, false
    _G.CowHubAutopilotToken = nil
    autopilot.restoreSettings()
    autopilot.setStatus("Idle")
end

_G.CowHubAutopilot = autopilot -- debug handle (executor-side tests)
autopilot.ground = hub.ground
_G.CowHubCaravan = caravan

