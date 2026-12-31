-- ==========================
-- DAILIES: queued daily gift, Large Cookie, Furniture Store gift chest, Fisherman / Sly Moon daily quests,
-- quest reward boxes. While the queue has work, other automation is paused and restored afterwards.
-- Wire shapes from decompiled client: UIController (CollectDailyReward), CraftingController
-- (EatLargeCookie / OpenFishermanBox / OpenSlyMoonBox), FishermanQuestController and
-- RaftingDialogueController (DailyStatus / DailyAccept / DailyClaim, Day as string).
-- Moo Bucks 15-min rewards are granted server-side; nothing to claim.
-- ==========================
local dailies = {
    enabled = false,
    gift = true,
    cookie = true,
    cookieMode = "Eat",          -- "Eat" | "Save"
    furniture = true,
    fisherman = true,
    slyMoon = true,
    fishOwned = false,           -- dailies switched auto-fish on
    raftOwned = false,           -- dailies started the current voyage
    raftTries = 0, raftRetryAt = 0, -- a voyage without a chest: again soon, every third time after an hour
    furnitureRetryAt = 0,
    -- The queue must never hold the farms for good: limits per activity, and one for "nothing happens"
    FISH_LIMIT = 900, FISH_REST = 1800, fishStartedAt = 0, fishRetryAt = 0,
    HOLD_LIMIT = 180, HOLD_REST = 900, holdSince = 0, restUntil = 0,
    FURNITURE_POS = Vector3.new(-1552.7, 700.9, 674.5), -- the gift chest only exists on the client near here
    TICK_LIMIT = 480,            -- one step of the queue never takes longer: the game left a call unanswered
    day = nil, newDay = false,   -- UTC day of the last step; a new one has started and its queue is not through yet
    paused = nil,                -- list of toggle flags dailies switched off
    interval = 60,
    status = "Idle",
    statusCard = nil,
    QUEST_REMOTES = { Fisherman = "FishermanQuestRequest", SlyMoon = "RaftingRequest" },
    TALK_RANGE = 8,
    PAUSE_FILE = "DailiesPaused.json",
    -- Sly Moon daily counts Lv2-4 chests (RaftingDailyRules MinLevel 2, MaxLevel 4). Levels are the server's
    -- (TeamChestSnapshot Level): zone 1 = Lv1, zone 2 = Lv2, zone 3 = Lv3, zone 4 = Lv4
    RAFT_SITES = {
        Clearing_03 = true, Cave_Cubby03 = true, Clearing_04 = true,
        Clearing_05 = true, Clearing_07 = true, Clearing_06 = true, Cave_Cubby04 = true, Clearing_08 = true,
        Clearing_09 = true, Cave_11 = true, Clearing_10 = true, Cave_12 = true, Cave_Cubby05 = true,
    },
}

-- Automation paused while the daily queue runs. Auto-dodge stays on: it is the safety net.
dailies.PAUSABLE = {
    { flag = "Toggle_SmithShift", on = function() return fieldraid.smith.enabled == true end },
    { flag = "Toggle_CaravanAutofarm", on = function() return caravan.enabled == true end },
    { flag = "Toggle_Rafting_AutoLoop", on = function() return rafting.autoLoop == true end },
    { flag = "Toggle_Rafting_Enabled", on = function() return rafting.enabled == true end },
    { flag = "Toggle_OreFarm", on = function() return (manatite and manatite.auto) == true or (mithril and mithril.auto) == true end },
    { flag = "Toggle_FieldRaidAuto", on = function() return fieldraid.auto == true end },
    { flag = "Toggle_MobAura", on = function() return farm.autoChompMobs == true end },
    { flag = "Toggle_Chomp", on = function() return farm.autoChomp == true end },
    { flag = "Toggle_Fish", on = function() return farm.autoFish == true end },
    { flag = "Toggle_Farm", on = function() return farm.on == true end },
}

function dailies.setStatus(text)
    dailies.status = text
    if dailies.statusCard then
        pcall(function()
            if dailies.statusCard.SetTitle then
                dailies.statusCard:Set(text)
            else
                dailies.statusCard:Set({ Title = "Dailies", Content = text })
            end
        end)
    end
end

function dailies.setFlag(flag, on)
    -- A paused list saved before the Ore Farm merge names the old per-ore toggles
    if on and (flag == "Toggle_ManatiteFarm" or flag == "Toggle_MithrilFarm") and _G.CowHubOre then
        pcall(_G.CowHubOre.enable, flag == "Toggle_MithrilFarm" and "Mithril" or "Manatite")
        return
    end
    pcall(function() Window:Set(flag, on) end)
end

function dailies.pausePath()
    return hub.accountPath(dailies.PAUSE_FILE)
end

function dailies.savePaused()
    if not writefile then return end
    pcall(writefile, dailies.pausePath(), HttpService:JSONEncode(dailies.paused or {}))
end

-- A rejoin mid-queue leaves the paused list on disk; pick it up so the farms still come back
function dailies.loadPaused()
    if dailies.paused or not (isfile and readfile) then return end
    local path = dailies.pausePath()
    local ok, data = pcall(function() return isfile(path) and HttpService:JSONDecode(readfile(path)) end)
    if ok and type(data) == "table" and #data > 0 then dailies.paused = data end
end

function dailies.pauseOthers()
    if dailies.paused then return end
    local paused = {}
    dailies.holdSince = os.clock()
    dailies.paused = paused -- set first: Autopilot must not switch the farms back on while this waits below
    -- A voyage the user started is brought home first: pulling the cow off a sailing raft has killed it before
    if not dailies.raftOwned and rafting.onTeam() then
        dailies.setStatus("Pausing: returning current voyage to dock")
        pcall(rafting.endVoyage)
    end
    for _, p in ipairs(dailies.PAUSABLE) do
        if p.on() and not (p.flag == "Toggle_Fish" and dailies.fishOwned) then
            table.insert(paused, p.flag)
            dailies.setFlag(p.flag, false)
        end
    end
    if caravan.active then
        dailies.setStatus("Pausing: waiting for caravan raid handback")
        local t0 = os.clock()
        while caravan.active and os.clock() - t0 < 90 do task.wait(1) end
    end
    dailies.homeCF = root and getRootCFrame(root) or nil
    dailies.savePaused()
end

-- The last cast has to land before anything else may move the cow
function dailies.stopFishing()
    if not dailies.fishOwned then return end
    dailies.setFlag("Toggle_Fish", false)
    local t0 = os.clock()
    while plr:GetAttribute("CowFishingActive") == true and os.clock() - t0 < 15 do task.wait(0.2) end
    dailies.fishOwned = false
end

function dailies.resumeOthers()
    dailies.stopFishing()
    if not dailies.paused then autopilot.release("dailies") return end
    local list = dailies.paused
    -- Back to where the cow was when the queue took over, so resumed farms pick up in place
    if dailies.homeCF then
        caravan.land(dailies.homeCF, 20)
        task.wait(0.3)
    end
    dailies.homeCF = nil
    dailies.paused = nil
    dailies.savePaused()
    -- Reverse order: farm before its sub-toggles, rafting enabled before auto-loop
    for i = #list, 1, -1 do dailies.setFlag(list[i], true) end
    autopilot.release("dailies")
    if #list > 0 then
        safeNotify({ Title = "Dailies", Content = "Daily queue done. Resumed: " .. table.concat(list, ", "), Duration = 5 })
    end
end

-- Daily state from the game's live client store (UIController.Store, shared with cosmetics). GetSnapshot is
-- only a fallback: the server can leave it unanswered, which hung the whole queue.
function dailies.snapshot()
    if cosmetics.getProfile() and cosmetics.profileStore then
        local ok, state = pcall(function() return cosmetics.profileStore:GetState() end)
        if ok and type(state) == "table" and type(state.Profile) == "table" then
            return { Profile = state.Profile, DailyRewardOffer = state.Runtime and state.Runtime.DailyRewardOffer }
        end
    end
    local fn = cowRemotes:FindFirstChild("GetSnapshot")
    if not fn then return nil end
    local result
    local thread = task.spawn(function()
        local ok, snap = pcall(fn.InvokeServer, fn)
        result = ok and type(snap) == "table" and snap or false
    end)
    local t0 = os.clock()
    while result == nil and os.clock() - t0 < 6 do task.wait(0.2) end
    if result == nil then pcall(task.cancel, thread) end
    return result or nil
end

function dailies.fire(remoteName, ...)
    local r = cowRemotes:FindFirstChild(remoteName)
    if not r then return false end
    return pcall(r.FireServer, r, ...)
end

function dailies.npcModel(questId)
    local world = workspace:FindFirstChild("CowWorld")
    if questId == "Fisherman" then
        local dyn = world and world:FindFirstChild("Dynamic")
        local npcs = dyn and dyn:FindFirstChild("AmbientNPCs")
        return npcs and npcs:FindFirstChild("Fisherman")
    end
    local ok, model = pcall(function()
        return require(ReplicatedStorage.CowGame.Shared.SlyMoonSite).Model()
    end)
    if ok and typeof(model) == "Instance" then return model end
    local deco = world and world:FindFirstChild("Decorations")
    local preview = deco and deco:FindFirstChild("RaftingPreview")
    return preview and preview:FindFirstChild("SlyMoon")
end

-- Run fn standing beside pos. resumeOthers brings the cow back at the end of the queue.
function dailies.atPos(pos, fn)
    local here = root and getRootPos(root)
    if not (pos and here) then return false end
    if (here - pos).Magnitude > dailies.TALK_RANGE then
        if not caravan.land(CFrame.new(pos + Vector3.new(4, 2, 0), pos + Vector3.new(0, 2, 0)), 20) then return false end
        task.wait(0.6)
    end
    fn()
    task.wait(1.2)
    return true
end

function dailies.atNpc(questId, fn)
    local model = dailies.npcModel(questId)
    return model and dailies.atPos(model:GetPivot().Position, fn) or false
end

function dailies.furnitureChest()
    local ok, base = pcall(function()
        return workspace.CowWorld.Geometry["Cow Town"].RoundaboutVillage.TheHayloft.PorchAndGarden.FurnitureStoreDailyGift.Base
    end)
    local prompt = ok and base and base:FindFirstChild("OpenChest")
    return ok and base or nil, prompt
end

-- Key presses don't reach the game while the Roblox window is unfocused
function dailies.windowActive()
    local fn = isrbxactive or iswindowactive
    if type(fn) ~= "function" then return true end
    local ok, active = pcall(fn)
    return not ok or active ~= false
end

-- The gift chest. The server answers with ClientEvent "FurnitureGiftOpened" {Ok, Day, Awards}, but ignores the
-- prompt until the cow has stood there for a few seconds.
function dailies.openFurnitureChest()
    dailies.furnitureRetryAt = os.clock() + 600 -- a failed try must not keep the farms paused
    dailies.setStatus("Opening Furniture Store daily chest")
    local reply
    local ev = cowRemotes:FindFirstChild("ClientEvent")
    local conn = ev and hub.track(ev.OnClientEvent:Connect(function(name, data)
        if name == "FurnitureGiftOpened" then reply = type(data) == "table" and data or {} end
    end))
    dailies.atPos(dailies.FURNITURE_POS, function()
        local t0, firedAt = os.clock(), 0
        while not reply and dailies.enabled and os.clock() - t0 < 25 do
            local _, prompt = dailies.furnitureChest() -- the game's own script enables it after it streams in
            if prompt and prompt.Enabled and fireproximityprompt and os.clock() - firedAt > 3 then
                firedAt = os.clock()
                pcall(fireproximityprompt, prompt)
            end
            task.wait(0.2)
        end
    end)
    if conn then hub.release(conn) end
    if reply and reply.Ok ~= false then
        safeNotify({ Title = "Dailies", Content = "Furniture Store daily gift opened.", Duration = 4 })
        return true
    end
    dailies.setStatus("Furniture chest: no server reply" .. (reply and (" (" .. tostring(reply.Message or reply.Code) .. ")") or ""))
    return false
end

function dailies.claimQuest(questId, quest)
    local remote = dailies.QUEST_REMOTES[questId]
    local day = tostring(quest.Day)
    if quest.State == "Available" then
        dailies.setStatus(questId .. " daily: accepting")
        dailies.atNpc(questId, function() dailies.fire(remote, "DailyAccept", day) end)
    elseif quest.State == "Ready" then
        dailies.setStatus(questId .. " daily: claiming")
        dailies.atNpc(questId, function() dailies.fire(remote, "DailyClaim", day) end)
        safeNotify({ Title = "Dailies", Content = questId .. " daily quest claimed.", Duration = 4 })
    end
end

-- DAILIES QUEST BEGIN (scripts/test_autopilot.py runs this block with stubs)
-- A quest the profile still has from an older day is over: the server gives out the new one when asked
function dailies.quest(q, today)
    if type(q) ~= "table" then return nil end
    if (tonumber(q.Day) or today) < today then return { Day = today, State = "Available" } end
    return q
end

function dailies.canRaft(profile, rq)
    local rafts = profile.Rafting
    return dailies.slyMoon and rq ~= nil and rq.State == "Active" and os.clock() >= dailies.raftRetryAt
        and type(rafts) == "table" and type(rafts.Raft) == "table" -- no boat: Autopilot builds one first
end

-- Anything for the queue to do right now?
function dailies.hasWork(snap, today)
    local p = snap.Profile or {}
    local dr = type(p.DailyRewards) == "table" and p.DailyRewards or {}
    local fq, rq = dailies.quest(p.FishermanDailyQuest, today), dailies.quest(p.RaftingDailyQuest, today)
    local function quick(q) return q ~= nil and (q.State == "Available" or q.State == "Ready") end
    if dailies.raftOwned or dailies.fishOwned then return true end
    if dailies.gift and type(snap.DailyRewardOffer) == "table" and not snap.DailyRewardOffer.Starter then return true end
    if dailies.cookie and dr.CookiePending then return true end
    if dailies.furniture and (tonumber(dr.LastFurnitureGiftDay) or today) < today
        and os.clock() >= dailies.furnitureRetryAt then return true end
    if dailies.fisherman and p.FishermanQuestStage == "Completed" then
        if quick(fq) then return true end
        if fq and fq.State == "Active" and os.clock() >= dailies.fishRetryAt then return true end
    end
    if dailies.slyMoon and quick(rq) then return true end
    return dailies.canRaft(p, rq)
end

function dailies.today()
    return math.floor(workspace:GetServerTimeNow() / 86400)
end

-- Midnight UTC: whatever was put off yesterday starts fresh, and the quest boards are asked for today's quests
function dailies.checkDay()
    local today = dailies.today()
    if dailies.day ~= nil and today > dailies.day then
        dailies.newDay = true
        dailies.restUntil, dailies.furnitureRetryAt, dailies.fishRetryAt = 0, 0, 0
        dailies.raftTries, dailies.raftRetryAt = 0, 0
        for _, remote in pairs(dailies.QUEST_REMOTES) do dailies.fire(remote, "DailyStatus") end
    end
    dailies.day = today
    return today
end

-- Autopilot: does the queue want the cow next?
function dailies.waiting()
    if not dailies.enabled or dailies.paused or os.clock() < dailies.restUntil then return false end
    local snap = cosmetics.getProfile() and dailies.snapshot()
    return snap ~= nil and snap ~= false and dailies.hasWork(snap, dailies.today())
end
-- DAILIES QUEST END

-- One Level 2-4 chest, then straight home
function dailies.startOwnedVoyage()
    dailies.raftOwned = true
    dailies.setStatus("Sly Moon voyage: starting")
    hub.spawn(function()
        local ok, sailed, why, chests = pcall(rafting.runVoyage, {
            sites = dailies.RAFT_SITES, oneChest = true,
            alive = function() return dailies.enabled and dailies.raftOwned end,
        })
        -- A chest completes the quest; if it is still active after this, try again
        dailies.raftTries += 1
        dailies.raftRetryAt = os.clock() + (dailies.raftTries % 3 == 0 and 3600 or (chests or 0) > 0 and 5 or 20)
        dailies.raftOwned = false
        dailies.setStatus("Sly Moon voyage: " .. tostring(ok and why or sailed))
    end)
end

-- Returns true while a long activity (owned voyage / fishing) still has to run.
-- One at a time: the voyage is short and bounded, so it goes first; fishing for the target size has no bound.
-- Quest to work first: the one already in progress (owned voyage / fishing, or State Active),
-- otherwise the one whose NPC is nearest the cow
function dailies.questOrder(fq, rq)
    local here = root and getRootPos(root)
    local function key(id, q)
        local owned = (id == "SlyMoon" and dailies.raftOwned) or (id == "Fisherman" and dailies.fishOwned)
        local active = type(q) == "table" and q.State == "Active"
        local dist = math.huge
        local model = here and dailies.npcModel(id)
        if model then
            local ok, pos = pcall(function() return model:GetPivot().Position end)
            if ok then dist = (here - pos).Magnitude end
        end
        return { id = id, owned = owned, active = active, dist = dist }
    end
    local list = { key("Fisherman", fq), key("SlyMoon", rq) }
    table.sort(list, function(a, b)
        if a.owned ~= b.owned then return a.owned end
        if a.active ~= b.active then return a.active end
        if a.dist ~= b.dist then return a.dist < b.dist end
        return a.id < b.id
    end)
    return { list[1].id, list[2].id }
end

function dailies.questActivity(profile, fq, rq)
    if dailies.raftOwned then return true end
    local canRaft = dailies.canRaft(profile, rq)
    if dailies.fishOwned and os.clock() - dailies.fishStartedAt > dailies.FISH_LIMIT then
        dailies.fishRetryAt = os.clock() + dailies.FISH_REST
    end
    local wantFish = dailies.fisherman and os.clock() >= dailies.fishRetryAt
        and type(fq) == "table" and fq.State == "Active"

    for _, id in ipairs(dailies.questOrder(fq, rq)) do
        if id == "SlyMoon" and canRaft then
            dailies.stopFishing()
            dailies.startOwnedVoyage()
            return true
        elseif id == "Fisherman" and wantFish then
            dailies.goFishingSpot()
            if not dailies.fishOwned then dailies.fishOwned, dailies.fishStartedAt = true, os.clock() end
            if not farm.autoFish then dailies.setFlag("Toggle_Fish", true) end
            dailies.setStatus(string.format("Fishing for daily: %s >= %.1f cm", tostring(fq.FishId), tonumber(fq.TargetSize) or 0))
            return true
        end
    end
    dailies.stopFishing()

    return false
end

-- Auto-fish only casts within 50 studs of a spot; stand beside the nearest one if none is in range
function dailies.goFishingSpot()
    local r = root
    local here = r and getRootPos(r)
    if not here then return end
    local best, bestD = nil, math.huge
    for _, spot in ipairs(cache.getFishingSpots()) do
        local pos = spot.Parent and cache.getSpotPosition(spot)
        if pos then
            local d = get2DDistanceSq(here, pos)
            if d < bestD then best, bestD = pos, d end
        end
    end
    if best and bestD > 40 * 40 then caravan.land(CFrame.new(best + Vector3.new(0, 4, 8), best), 20) end
end

function dailies.tick()
    if not dailies.enabled then return end
    local today = dailies.checkDay()
    if _G.CowHubBake and _G.CowHubBake.running then
        dailies.setStatus("Deferred: waiting for Auto Bakehouse to finish")
        return
    end
    -- Autopilot ends each raid by itself; pulling the cow out of one would lose the bag
    -- Caravan, rebirth and Blacksmith shift go first, unless the queue already has the cow
    local function mustWait()
        if not autopilot.enabled then return false end
        local holder, first = autopilot.holder(), autopilot.nextUp()
        return holder ~= "dailies" and (holder ~= nil or (first ~= nil and first ~= autopilot.DAILIES))
    end
    dailies.deferred = mustWait()
    if os.clock() < dailies.restUntil then return end
    if dailies.deferred then
        dailies.setStatus("Waiting: " .. tostring(autopilot.holder() or autopilot.nextUp()) .. " goes first")
        return
    end
    local snap = dailies.snapshot()
    if not dailies.enabled then return end
    if not snap then dailies.setStatus("Snapshot unavailable") return end

    if not dailies.hasWork(snap, today) then
        dailies.newDay = false
        dailies.resumeOthers()
        local p = snap.Profile or {}
        local fq, rq = dailies.quest(p.FishermanDailyQuest, today), dailies.quest(p.RaftingDailyQuest, today)
        dailies.setStatus(string.format("Queue idle | Fisherman %s | Sly Moon %s | %s",
            type(fq) == "table" and fq.State or "?", type(rq) == "table" and rq.State or "?", os.date("%H:%M:%S")))
        return
    end
    if dailies.raftOwned or dailies.fishOwned then
        dailies.holdSince = os.clock() -- these two have their own limits
    elseif dailies.paused and os.clock() - dailies.holdSince > dailies.HOLD_LIMIT then
        dailies.restUntil = os.clock() + dailies.HOLD_REST
        local at = dailies.status
        dailies.resumeOthers()
        dailies.setStatus("No progress for 3 min (" .. tostring(at) .. "); farms resumed, next try in 15 min")
        return
    end
    -- The snapshot above can yield: check again and claim in one step, then pause the rest
    if mustWait() or not autopilot.claim("dailies") then
        dailies.deferred = true
        return
    end
    dailies.pauseOthers()
    -- A voyage pause can take a moment; read fresh state before acting
    if not dailies.raftOwned then snap = dailies.snapshot() or snap end
    if not dailies.enabled then return end
    local profile = snap.Profile or {}
    local dr = type(profile.DailyRewards) == "table" and profile.DailyRewards or {}
    local fq, rq = dailies.quest(profile.FishermanDailyQuest, today), dailies.quest(profile.RaftingDailyQuest, today)
    local busyRaft = dailies.raftOwned

    -- Quick, stand-still steps (never while the owned raft is out)
    if not busyRaft then
        local offer = snap.DailyRewardOffer
        if dailies.enabled and dailies.gift and type(offer) == "table" and not offer.Starter then
            dailies.setStatus("Collecting daily gift")
            dailies.fire("CraftRequest", { Action = "CollectDailyReward", CalendarDay = offer.CalendarDay, Claimed = offer.Claimed })
            task.wait(1.5)
        end
        if dailies.enabled and dailies.cookie and dr.CookiePending then
            local save = dailies.cookieMode == "Save" and profile.HasVisitedCaverns == true
            dailies.fire("CraftRequest", { Action = save and "SaveLargeCookie" or "EatLargeCookie" })
            task.wait(1.5)
        end
        if dailies.enabled and dailies.furniture and (tonumber(dr.LastFurnitureGiftDay) or today) < today
            and os.clock() >= dailies.furnitureRetryAt then
            dailies.openFurnitureChest()
        end
        for _, id in ipairs(dailies.questOrder(fq, rq)) do
            if not dailies.enabled then break end
            if id == "Fisherman" and dailies.fisherman and profile.FishermanQuestStage == "Completed" and type(fq) == "table" then
                dailies.claimQuest("Fisherman", fq)
            elseif id == "SlyMoon" and dailies.slyMoon and type(rq) == "table" then
                dailies.claimQuest("SlyMoon", rq)
            end
        end
    end

    if not dailies.enabled then return end
    -- Long activities read fresh quest states (accepts above change them)
    local fresh = dailies.snapshot()
    if not dailies.enabled then return end
    local fp = fresh and fresh.Profile or profile
    local busy = dailies.questActivity(fp, dailies.quest(fp.FishermanDailyQuest, today), dailies.quest(fp.RaftingDailyQuest, today))
    if not busy and fresh and not dailies.hasWork(fresh, today) then
        dailies.newDay = false
        dailies.resumeOthers()
        dailies.setStatus("Daily queue done | " .. os.date("%H:%M:%S"))
    end
end

_G.CowHubDailies = dailies -- preview debug handle (executor-side tests)

-- Token, not _G.CowHubLoaded: a re-run sets CowHubLoaded again, so only the token stops the old loop
function dailies.alive(token)
    return dailies.enabled and _G.CowHubLoaded and _G.CowHubDailiesToken == token
end

function dailies.stop()
    dailies.enabled = false
    _G.CowHubDailiesToken = nil
    dailies.running = false
    dailies.raftOwned = false -- the voyage goes home by itself
    task.spawn(function()
        while rafting.voyage and not dailies.enabled do task.wait(0.5) end -- the farms come back once the cow is off the raft
        if not dailies.enabled and not (_G.CowHubBake and _G.CowHubBake.running) then pcall(dailies.resumeOthers) end
    end)
    dailies.setStatus("Idle")
end

function dailies.start()
    if dailies.running then return end
    dailies.running = true
    dailies.loadPaused()
    local token = {}
    _G.CowHubDailiesToken = token
    hub.spawn(function()
        while dailies.alive(token) do
            -- In its own thread: some game calls are never answered, and that must not hold the cow for good
            local ok, err
            local t0 = os.clock()
            local step = task.spawn(function() ok, err = pcall(dailies.tick) end)
            while ok == nil and dailies.alive(token) and os.clock() - t0 < dailies.TICK_LIMIT do task.wait(0.1) end
            if ok == nil then
                pcall(task.cancel, step)
                local at = dailies.status
                dailies.restUntil = os.clock() + dailies.HOLD_REST
                if dailies.alive(token) then pcall(dailies.resumeOthers) end
                dailies.setStatus("A step hung (" .. tostring(at) .. "); farms resumed, next try in 15 min")
            elseif not ok then
                dailies.restUntil = os.clock() + dailies.HOLD_REST -- Autopilot would wait for the queue otherwise
                pcall(dailies.resumeOthers)
                dailies.setStatus("Error: " .. tostring(err))
            end
            -- Poll faster while an activity runs so the voyage / fishing stop promptly
            -- and take the short gap between two raids
            local wait = dailies.deferred and 1 or (dailies.raftOwned or dailies.fishOwned) and 10
                or dailies.paused and 5 or dailies.interval
            local t = 0
            while t < wait and dailies.alive(token) and dailies.today() == (dailies.day or dailies.today()) do
                t += task.wait(1)
            end
        end
        if _G.CowHubDailiesToken == token then
            dailies.raftOwned = false
            if not (_G.CowHubBake and _G.CowHubBake.running) then
                pcall(dailies.resumeOthers)
            end
            dailies.running = false
        end
    end)
end

