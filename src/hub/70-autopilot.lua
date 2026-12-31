-- ==========================
-- AUTOPILOT (Plan 7.1): one loop that decides what the cow does next. Filler farm (field raid or grazing)
-- runs until a rebirth is ready; upgrades (maxed first), aura points and Spirit Lanterns are spent on the way.
-- Wire shapes from the decompiled client (UIController, CraftingController):
--   PurchaseUpgradeRequest(id) · AuraRequest("Allocate", id, branch at level 3) · RebirthRequest()
--   CraftRequest({ Action = "UseItem", ItemId = "SpiritLantern" })
-- Requirements and upgrade costs come from the game's own Config / UpgradeConfig, never copied here.
-- ==========================
-- AUTOPILOT MATH BEGIN (pure; scripts/test_autopilot.py runs this block)
-- The next upgrades to buy, cheapest first, until `held` Calories are spent, all are maxed or `limit` is reached
-- Nothing dearer than `maxCost`: at low rebirths the upgrades would eat the whole rebirth price
function autopilot.upgradePlan(upgradeConfig, levels, held, limit, maxCost)
    local next, plan = {}, {}
    for _, id in ipairs(upgradeConfig.Order) do next[id] = tonumber(levels[id]) or 0 end
    while #plan < limit do
        local best, bestCost
        for _, id in ipairs(upgradeConfig.Order) do
            local cost = upgradeConfig.GetCost(id, next[id])
            if cost and (not best or cost < bestCost) then best, bestCost = id, cost end
        end
        if not best or bestCost > held or maxCost and bestCost > maxCost then break end
        table.insert(plan, best)
        next[best] += 1
        held -= bestCost
    end
    return plan
end

-- Lanterns to light now. cost(k) = requirement with k more lit; budget = Calories earned in the target time.
-- The fewest that bring the rest of the cost within budget: none while the full price already is. When even all
-- the owned ones can't, all of them: every one is needed anyway, and lit lanterns stay lit until the rebirth.
function autopilot.lanternsNeeded(cost, held, budget, owned)
    for k = 0, owned do
        if cost(k) - held <= budget then return k end
    end
    return owned
end

-- Hours of farming until the rebirth is paid; nil = not known yet
function autopilot.rebirthHours(need, held, rate)
    if not need or not rate.perHour or rate.seconds < autopilot.WAIT_SAMPLE then return nil end
    if held >= need then return 0 end
    return rate.perHour > 0 and (need - held) / rate.perHour or math.huge
end

-- Too long even with every owned lantern lit: leave the rebirth until more of them turn up. Starts a bit above the
-- target and ends at it, so an hourly rate that wobbles doesn't switch farms back and forth.
function autopilot.tooLong(waiting, hours, target)
    return hours ~= nil and hours > target * (waiting and 1 or 1.25)
end

-- Raids only pay for rebirths and upgrades. They go on until every upgrade is bought, also while one is affordable:
-- upgrades are bought during the raid
function autopilot.raidsDone(need)
    return autopilot.filler == "Field Raid" and not autopilot.noRaids and not autopilot.upgradesLeft
        and (need == nil or autopilot.lanternWait)
end
-- AUTOPILOT MATH END

function autopilot.setStatus(text)
    if autopilot.status == text then return end
    autopilot.status = text
    if not autopilot.statusCard then return end
    pcall(function()
        if autopilot.statusCard.SetTitle then
            autopilot.statusCard:Set(text)
        else
            autopilot.statusCard:Set({ Title = "Autopilot", Content = text })
        end
    end)
end

function autopilot.modules()
    if not autopilot.config then
        local shared = cowGame:FindFirstChild("Shared")
        autopilot.config = require(shared.Config)
        autopilot.upgradeConfig = require(shared.UpgradeConfig)
        autopilot.auraConfig = require(shared.AuraConfig)
    end
    return autopilot.config, autopilot.upgradeConfig, autopilot.auraConfig
end

function autopilot.alive(token)
    return autopilot.enabled and _G.CowHubLoaded and _G.CowHubAutopilotToken == token
end

-- False on timeout, and as soon as a human check starts: nothing may be sent or moved during one
function autopilot.waitFor(seconds, cond)
    local t0 = os.clock()
    while os.clock() - t0 < seconds do
        if farm.botCheckActive then return false end
        if cond() then return true end
        task.wait(0.2)
    end
    return false
end

function autopilot.presentation()
    local store = cosmetics.profileStore
    local ok, state = pcall(function() return store:GetState() end)
    return ok and type(state) == "table" and state.Presentation or {}
end

-- Why the cow can't be taken over right now (nil = free)
function autopilot.busyReason()
    local blocked = caravan.blocked()
    if blocked then return blocked end
    if caravan.active then return "caravan raid" end
    if plr:GetAttribute("CowRebirthing") == true then return "rebirthing" end
    if plr:GetAttribute("CowFieldRaidRewardRoom") then return "harvest meadow" end
    -- rafting.enabled alone only arms the autopilot; the auto loop keeps the cow between voyages too
    if rafting.voyage or rafting.goingHome or rafting.isSailing or rafting.onTeam() or (rafting.enabled and rafting.autoLoop) then
        return "rafting: " .. tostring(rafting.statusText)
    end
    if dailies.paused then return "dailies: " .. tostring(dailies.status) end
    if bake.running then return "bakehouse" end
    if autopilot.owner == "smith" then return "blacksmith shift" end
    if autopilot.mine.running then return autopilot.mine.status end
    if autopilot.gear.running then return tostring(autopilot.gear.status) end
    if dodge.isDodging or dodge.isUnderground or aerial.active then return "dodging" end
    return nil
end

-- AUTOPILOT RATE BEGIN (scripts/test_autopilot.py runs this block with stubs)
-- Calories earned per hour over at least RATE_SAMPLE seconds (spending is ignored). With field raids only the raids
-- count, with the way back to camp and the bag it pays out: hours of fishing made every rebirth look too far off
function autopilot.trackRate(held)
    local r, now = autopilot.rate, os.clock()
    local counts = not autopilot.lanternWait
    if autopilot.filler == "Field Raid" and not autopilot.noRaids then
        if fieldraid.inRaid() or plr:GetAttribute("CowFieldRaidRewardRoom") ~= nil then r.raidAt = now end
        counts = r.raidAt ~= nil and now - r.raidAt < 15
    end
    if r.lastAt and counts then
        r.gained += math.max(held - r.lastHeld, 0)
        r.seconds += math.min(now - r.lastAt, 60)
    end
    r.lastHeld, r.lastAt = held, now
    if r.seconds >= autopilot.RATE_SAMPLE then r.perHour = r.gained / r.seconds * 3600 end
end

-- Starts over with every rebirth, also one done by hand, and with another farm. Kept on disk: after a reload Autopilot
-- would raid for half an hour just to find out again that the rebirth is too far off
function autopilot.keepRate(rebirths)
    local r, path = autopilot.rate, hub.accountPath(autopilot.RATE_FILE, true)
    local key = rebirths .. " " .. autopilot.filler
    if r.key ~= key then
        r.key, r.savedAt, r.gained, r.seconds = key, os.clock(), 0, 0
        local ok, data = pcall(function() return isfile(path) and HttpService:JSONDecode(readfile(path)) end)
        if ok and type(data) == "table" and data.key == key and tonumber(data.gained) and tonumber(data.seconds) then
            r.gained, r.seconds = tonumber(data.gained), tonumber(data.seconds)
        end
    elseif os.clock() - r.savedAt > 60 and writefile then
        r.savedAt = os.clock()
        pcall(writefile, path, HttpService:JSONEncode({ key = key, gained = r.gained, seconds = r.seconds }))
    end
end
-- AUTOPILOT RATE END

-- Maxes every upgrade as soon as there are Calories for it, in bursts, in raids too
function autopilot.buyUpgrades(alive, need)
    local _, upgradeConfig = autopilot.modules()
    if os.clock() < autopilot.upgradeRetryAt then return end
    local function total(levels)
        local n = 0
        for _, id in ipairs(upgradeConfig.Order) do n += tonumber(levels[id]) or 0 end
        return n
    end
    for _ = 1, 10 do
        if not alive() or farm.botCheckActive then return end
        local profile = cosmetics.getProfile()
        if not profile then return end
        local levels = type(profile.UpgradeLevels) == "table" and profile.UpgradeLevels or {}
        local plan = autopilot.upgradePlan(upgradeConfig, levels, chomp.getCalories() or tonumber(profile.Calories) or 0, autopilot.UPGRADE_BURST,
            need and need * autopilot.UPGRADE_SHARE)
        if #plan == 0 then return end
        local before = total(levels)
        if autopilot.running then autopilot.setStatus("Buying " .. #plan .. " upgrades") end
        for _, id in ipairs(plan) do dailies.fire("PurchaseUpgradeRequest", id) end
        local function gained()
            local p = cosmetics.getProfile()
            return (p and type(p.UpgradeLevels) == "table" and total(p.UpgradeLevels) or before) - before
        end
        autopilot.waitFor(3, function() return gained() >= #plan end)
        if gained() <= 0 then
            autopilot.upgradeRetryAt = os.clock() + 30
            -- Refused in a raid says nothing about the upgrades: bought after it, and it isn't left for that
            if not fieldraid.inRaid() then autopilot.upgradeFails += 1 end
            return
        end
        autopilot.upgradeFails = 0
    end
end

function autopilot.spendAura(alive)
    local _, _, auraConfig = autopilot.modules()
    if os.clock() < autopilot.auraRetryAt then return end
    while alive() and not farm.botCheckActive do
        local profile = cosmetics.getProfile()
        if not profile then return end
        local levels = type(profile.AuraLevels) == "table" and profile.AuraLevels or {}
        if auraConfig.GetBudget(profile) - auraConfig.GetSpent(levels) < 1 then return end
        local pick, level
        for _, a in ipairs(autopilot.AURAS) do
            local def = auraConfig.Get(a.id)
            level = tonumber(levels[a.id]) or 0
            if def and auraConfig.IsUnlocked(a.id, tonumber(profile.Rebirths) or 0) and level < def.MaxLevel then
                pick = a
                break
            end
        end
        if not pick then return end
        if autopilot.running then autopilot.setStatus(string.format("Aura point: %s %d", pick.id, level + 1)) end
        dailies.fire("AuraRequest", "Allocate", pick.id, level == 2 and pick.branch or nil)
        local done = autopilot.waitFor(5, function()
            local p = cosmetics.getProfile()
            return p and type(p.AuraLevels) == "table" and (tonumber(p.AuraLevels[pick.id]) or 0) > level
        end)
        if not done then
            autopilot.auraRetryAt = os.clock() + 60
            return
        end
        task.wait(1) -- AuraRequest refills 1/s
    end
end

-- Lights one lantern when that brings the next rebirth within the target time. True = lit one
function autopilot.lightLantern(profile, held)
    local perHour = autopilot.rate.perHour
    -- No income yet says nothing about the cost: a raid only pays out when it ends
    if autopilot.lanternsBroken or not perHour or perHour <= 0 or os.clock() < (autopilot.lanternRetryAt or 0) then return false end
    local config = autopilot.modules()
    local rebirths, lit = tonumber(profile.Rebirths) or 0, tonumber(profile.SpiritLanterns) or 0
    local owned = luckyCrates.count(profile.Materials or {}, "SpiritLantern")
    local n = autopilot.lanternsNeeded(function(k)
        return config.GetRebirthRequirement(rebirths, nil, lit + k)
    end, held, perHour * autopilot.targetHours, owned)
    if n < 1 then return false end
    autopilot.setStatus(string.format("Lighting a Spirit Lantern (%d to go)", n))
    dailies.fire("CraftRequest", { Action = "UseItem", ItemId = "SpiritLantern" })
    local ok = autopilot.waitFor(8, function()
        local p = cosmetics.getProfile()
        return p and (tonumber(p.SpiritLanterns) or 0) > lit
    end)
    if ok then
        autopilot.lanternFails = 0
    else
        -- Refused or late: wait a minute for the profile to settle, so a retry can't burn a second lantern
        autopilot.lanternRetryAt = os.clock() + 60
        autopilot.lanternFails = (autopilot.lanternFails or 0) + 1
        if autopilot.lanternFails >= 5 then
            autopilot.lanternsBroken = true
            safeNotify({ Title = "Autopilot", Content = "The game refused a Spirit Lantern 5 times. No more will be lit until Autopilot is restarted.", Duration = 8 })
        end
    end
    return ok
end

-- The game opens the Aura page a few seconds after the ceremony; close it so input isn't left suspended
function autopilot.closeAuraBook()
    autopilot.waitFor(8, function()
        local p = autopilot.presentation()
        return p.MenuOpen == true and p.SelectedTab == "Auras"
    end)
    local p, ui2 = autopilot.presentation(), cosmetics.controller
    if p.MenuOpen == true and p.SelectedTab == "Auras" and ui2 then
        pcall(function() ui2.Navigation:Close() end)
    end
end

-- Barn trip: rebirth, spend the aura points, return to where the cow was. True = the rebirth counted
function autopilot.rebirthTrip(token, before)
    local function rebirths()
        local p = cosmetics.getProfile()
        return p and tonumber(p.Rebirths) or before
    end
    autopilot.setStatus("Rebirth ready: going to the barn")
    if not caravan.teleportBarn() then return false end
    if not autopilot.waitFor(8, function() return plr:GetAttribute("CowInBarn") == true end) then return false end
    task.wait(0.5)
    if farm.botCheckActive or not autopilot.alive(token) then return false end
    dailies.fire("RebirthRequest")
    local started = autopilot.waitFor(8, function()
        return plr:GetAttribute("CowRebirthing") == true or rebirths() > before
    end)
    if not started then return false end
    autopilot.setStatus("Rebirthing...")
    -- The game's own client plays the ceremony and acknowledges it; wait until it hands the cow back
    autopilot.waitFor(90, function()
        local h = resolveHumanoid(resolveCharacter())
        return rebirths() > before and plr:GetAttribute("CowRebirthing") ~= true
            and plr:GetAttribute("CowClientReady") == true and plr:GetAttribute("CowClientWakeComplete") == true
            and h ~= nil and h.Health > 0 and autopilot.presentation().CutsceneActive ~= true
    end)
    if rebirths() <= before then return false end
    autopilot.closeAuraBook()
    if autopilot.aura then autopilot.spendAura(function() return autopilot.alive(token) end) end
    return true
end

function autopilot.doRebirth(token, profile)
    if not autopilot.claim("rebirth") then return end -- buying and aura points can yield after the busy check
    local before = tonumber(profile.Rebirths) or 0
    if chomp.mode == "Natural" then chomp.stopNatural() end
    fieldraid.stopWalk()
    autopilot.savedCF = getRootCFrame(root)
    autopilot.active = true
    local r, h = root, humanoid
    pcall(function() r.Anchored = false end)
    pcall(function() h:Move(Vector3.zero, false) end)
    local ok, done = pcall(autopilot.rebirthTrip, token, before)
    -- Never move the cow out of a human check
    while farm.botCheckActive do task.wait(1) end
    pcall(function()
        caravan.land(autopilot.savedCF)
        farm.lastStuckCheckPos, farm.lastStuckCheckTime, farm.currentTargetNode = nil, 0, nil
    end)
    autopilot.savedCF = nil
    autopilot.active = false
    autopilot.release("rebirth")
    if ok and done then
        autopilot.fails = 0
        autopilot.done += 1
        safeNotify({ Title = "Autopilot", Content = "Rebirth done. Back to farming.", Duration = 5 })
        return
    end
    autopilot.fails += 1
    autopilot.rebirthRetryAt = os.clock() + 30 * 2 ^ autopilot.fails
    if autopilot.fails >= autopilot.MAX_FAILS then
        safeNotify({ Title = "Autopilot", Content = "Rebirth failed " .. autopilot.fails .. " times. Farming on; restart Autopilot to try again."
            .. (ok and "" or (" Error: " .. tostring(done))), Duration = 10 })
    end
end

-- Ends a field raid that has done its job: enough banked + bagged for the rebirth, or it ran long enough
-- (a raid without a time limit never ends, so nothing else would get a turn)
function autopilot.watchRaid(held, need)
    local due, left = fieldraid.smithDue()
    if due and left < autopilot.SMITH_MARGIN then fieldraid.leaveNow() return end
    if fieldraid.leaving or not fieldraid.auto or fieldraid.run ~= fieldraid.runId() then return end
    local why
    if need and held < need and held + fieldraid.bagCalories >= need then
        why = "rebirth ready"
    elseif dailies.newDay and autopilot.dailiesDue then
        why = "new day, dailies first"
    elseif fieldraid.maxMinutes <= 0 and os.clock() - fieldraid.runStartedAt >= autopilot.RAID_MINUTES * 60 then
        why = "autopilot time limit"
    end
    if not why then return end
    fieldraid.leaving, fieldraid.exitVia = why, "ferry"
    fieldraid.path, fieldraid.pathTarget = nil, nil
end

-- What the cow does between tasks: raids once it may join them
function autopilot.fillerNow()
    if autopilot.filler == "Field Raid" and autopilot.noRaids then return autopilot.CLEARING end
    if autopilot.filler == "Field Raid" and autopilot.raidsOff then return autopilot.FARMS end
    return autopilot.filler
end

-- Autograze, Mob Aura and Auto-Dodge do the work; this only brings the cow to Clearing 10 and keeps its home there
function autopilot.grazeClearing()
    local spot = autopilot.CLEARING_POS
    local at = getRootPos(root)
    if at and (at - spot).Magnitude > farm.radius + 60 then
        autopilot.setStatus("Going to Clearing 10")
        if not caravan.land(CFrame.new(spot), 30) then return end
        farm.currentTargetNode, farm.nextRandomPos = nil, nil
    end
    farm.anchorPos = spot
end

