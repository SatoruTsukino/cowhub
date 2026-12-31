-- AUTOPILOT GEAR BEGIN (scripts/test_autopilot.py runs this block with stubs)
-- The crafts that turn `mats` into one `id`, in order, bars and ingots included; or nil and what is missing
function autopilot.craftPlan(recipes, order, mats, id)
    local have, plan = table.clone(mats), {}
    local function make(rid)
        for item, n in pairs(recipes[rid].Ingredients) do
            while (have[item] or 0) < n do
                local made = false
                for _, sub in ipairs(order) do
                    if recipes[sub].Output == item then
                        local before, len = table.clone(have), #plan
                        if not make(sub) then made = true break end
                        have = before
                        for i = #plan, len + 1, -1 do plan[i] = nil end
                    end
                end
                if not made then return item end
            end
            have[item] -= n
        end
        table.insert(plan, rid)
        local out = recipes[rid].Output
        if out then have[out] = (have[out] or 0) + (recipes[rid].Amount or 1) end
        return nil
    end
    local missing = make(id)
    if missing then return nil, missing end
    return plan
end

-- What is missing for one `id`, down to what has to be found: { PigIron = 7, Chitin = 1 }
function autopilot.craftNeeds(recipes, order, mats, id, isOre)
    local have, need = table.clone(mats), {}
    -- The recipe for an item that starts from ores (gold bars also come from nuggets, which are fished)
    local function source(item)
        for _, sub in ipairs(order) do
            if recipes[sub].Output == item then
                local ores = true
                for i in pairs(recipes[sub].Ingredients) do ores = ores and (isOre(i) or source(i) ~= nil) end
                if ores then return recipes[sub] end
            end
        end
        return nil
    end
    local function take(item, n)
        local use = math.min(have[item] or 0, n)
        have[item] = (have[item] or 0) - use
        n -= use
        if n <= 0 then return end
        local recipe = source(item)
        if not recipe then
            need[item] = (need[item] or 0) + n
            return
        end
        for i, per in pairs(recipe.Ingredients) do take(i, per * math.ceil(n / (recipe.Amount or 1))) end
    end
    for item, n in pairs(recipes[id].Ingredients) do take(item, n) end
    return need
end

-- The strongest wood the raft yard takes at this rafting level (Bluwood from 15, plain rafts from the start), that
-- the cow has or can chop; between equals the one it has most of. nil = none
function autopilot.boatWood(build, combat, profile, hind)
    local rafting, mats = profile.Rafting, profile.Materials or {}
    if type(rafting) ~= "table" then return nil end
    local level = build.LevelFromXp(rafting.Xp)
    local best, bestHealth, bestOwned = nil, 0, -1
    for _, id in ipairs(build.WoodOrder) do
        local wood, owned, choppable = build.Woods[id], tonumber(mats[id]) or 0, false
        for species, gives in pairs(combat.WoodBySpecies) do
            if gives == id and hind >= combat.TreeRequiredLevel(species) then choppable = true end
        end
        if wood.MinLevel <= level and (owned >= build.WoodCost or choppable)
            and (wood.Health > bestHealth or wood.Health == bestHealth and owned > bestOwned) then
            best, bestHealth, bestOwned = id, wood.Health, owned
        end
    end
    return best
end

-- What has to be replaced now, if the materials are there
function autopilot.gearDue(profile, crafting)
    local g = autopilot.gear
    if g.running or os.clock() < g.retryAt then return nil end
    g.note = nil
    local mats, armor, rafting = profile.Materials or {}, profile.Armor, profile.Rafting
    if type(armor) == "table" and type(armor.Pieces) == "table" then
        local function works(id)
            local piece = armor.Pieces[id or ""]
            return piece ~= nil and (tonumber(piece.Durability) or 1) > 0
        end
        local bare, target = not works(armor.Equipped), nil
        g.hadMithril = g.hadMithril or works("MithrilCowArmor")
        g.urgent = bare or g.hadMithril -- broken armor ends the raid; a better one waits for its end
        for _, id in ipairs(g.LADDER) do
            local plan = works(id) and {} or autopilot.craftPlan(crafting.Recipes, crafting.RecipeOrder, mats, id)
            if works(id) and not bare then break end
            if plan then
                g.armorId, g.plan, g.need = id, plan, nil
                return g.ARMOR
            end
            target = id
        end
        g.need = target and autopilot.craftNeeds(crafting.Recipes, crafting.RecipeOrder, mats, target,
            function(id) return autopilot.mineKind(id) == "ore" end) or nil
        if target then
            local parts = {}
            for id, n in pairs(g.need) do
                table.insert(parts, n .. " " .. (crafting.Materials[id] and crafting.Materials[id].DisplayName or id))
            end
            table.sort(parts)
            g.note = "Next armor: " .. crafting.Armor[target].DisplayName .. ", still needs " .. table.concat(parts, ", ")
        end
        -- Coating: fitted when it is nearly worn off. Another bread the user picked stays until it is gone
        if not bare and os.clock() >= g.cladRetryAt then
            local piece = armor.Pieces[armor.Equipped]
            local coat, full = tonumber(piece.Cladding) or 0, crafting.Armor[armor.Equipped].MaxDurability / 2
            local loaves = (tonumber(mats.Pumpernickel) or 0) + (bake.affordable("Pumpernickel", mats) or 0)
            if coat < math.min(full, tonumber(piece.Durability) or full) * 0.25
                and (coat <= 0 or (piece.Bread or "Pumpernickel") == "Pumpernickel")
                and loaves >= (g.cladCost[armor.Equipped] or 1) then
                return g.CLAD
            end
        end
    end
    -- Only without a boat: building one replaces the boat you have.
    -- The game takes the boat out of the profile while it is on the water
    -- and it takes one only for the Sly Moon quest or voyages
    local sails = autopilot.filler == "River Rafting" or autopilot.dailies and dailies.slyMoon
    if sails and g.WOOD and type(rafting) == "table" and os.clock() >= g.boatRetryAt then
        local logs = tonumber(mats[g.WOOD]) or 0
        if logs < g.BOAT_LOGS then return g.LOGS end
        if type(rafting.Raft) ~= "table" and os.clock() - (g.boatOutAt or -math.huge) > 10 then return g.BOAT end
    end
    return nil
end
-- AUTOPILOT GEAR END

-- Nearest crafting station of a kind that the cow may use: public ones and the player's own
function autopilot.craftStation(kind)
    local at, best, bestD = getRootPos(root) or Vector3.zero, nil, math.huge
    for _, st in ipairs(game:GetService("CollectionService"):GetTagged("CowCraftingStation")) do
        local t = st:GetAttribute("CowCraftingStationType")
        if st:IsDescendantOf(workspace) and (t == kind or (kind == "FirePit" and t == "Forge"))
            and (st:GetAttribute("PublicCraftingStation") == true or st:GetAttribute("CreatorUserId") == plr.UserId
                or st:GetAttribute("CreatorUserId") == nil) then -- the cave's stations carry neither
            local pos = st:GetPivot().Position
            if (pos - at).Magnitude < bestD then best, bestD = st, (pos - at).Magnitude end
        end
    end
    return best
end

-- One craft, confirmed by the profile
function autopilot.craft(id)
    local recipe = require(cowGame.Shared.CraftingConfig).Recipes[id]
    local function made()
        local p = cosmetics.getProfile() or {}
        if recipe.ArmorId then return p.Armor and p.Armor.Pieces and p.Armor.Pieces[recipe.ArmorId] and 1 or 0 end
        return luckyCrates.count(p.Materials or {}, recipe.Output)
    end
    local station = autopilot.craftStation(recipe.StationType)
    if not station then -- not streamed in from here: the public ones stand together in the Cow Caverns
        local spot = autopilot.gear.STATIONS_POS
        pcall(function() plr:RequestStreamAroundAsync(spot, 5) end)
        if not caravan.blocked() then caravan.land(CFrame.new(spot + Vector3.new(0, 5, 0))) end
        autopilot.waitFor(10, function()
            station = autopilot.craftStation(recipe.StationType)
            return station ~= nil
        end)
    end
    if not station then
        autopilot.gear.note = "No " .. recipe.StationType .. " to craft at"
        return false
    end
    local pos, before = station:GetPivot().Position, made()
    for _ = 1, 3 do
        local r = caravan.root()
        if not r or (r.Position - pos).Magnitude > 10 then
            if not caravan.land(CFrame.new(pos + Vector3.new(0, 5, 0))) then return false end
            task.wait(0.5) -- the server has to see the cow there first
        end
        dailies.fire("CraftRequest", { Action = "Craft", RecipeId = id, Station = station })
        if autopilot.waitFor(4, function() return made() > before end) then
            task.wait(0.4) -- CraftingConfig.ActionCooldownSeconds 0.35
            return true
        end
        if caravan.blocked() then return false end
    end
    autopilot.gear.note = recipe.DisplayName .. ": the game didn't accept the craft"
    return false
end

function autopilot.craftArmor(token)
    local g = autopilot.gear
    for i, id in ipairs(g.plan) do
        if not autopilot.alive(token) then return false end
        g.status = string.format("crafting %s, step %d of %d", g.armorId, i, #g.plan)
        if not autopilot.craft(id) then return false end
    end
    local function worn() return ((cosmetics.getProfile() or {}).Armor or {}).Equipped == g.armorId end
    if not autopilot.waitFor(1.5, worn) then
        dailies.fire("CraftRequest", { Action = "Equip", ArmorId = g.armorId })
        autopilot.waitFor(4, worn)
    end
    return worn()
end

-- Bakes with the bakehouse farm, without changing what the user picked there
function autopilot.bakeLoaves(token, count)
    if bake.running or bake.enabled then return end
    local recipe, mode, amount, dropdown = bake.recipe, bake.mode, bake.customAmount, bake.recipeDropdown
    local own = {}
    _G.CowHubBakeToken = own
    bake.guard = function() return autopilot.alive(token) end
    bake.running, bake.enabled, bake.paused = true, true, {} -- nothing to pause: Autopilot already holds the cow
    bake.recipe, bake.mode, bake.customAmount, bake.recipeDropdown = "Pumpernickel", "Custom", count, nil
    local ok, err = pcall(bake.run, own)
    bake.recipe, bake.mode, bake.customAmount, bake.recipeDropdown = recipe, mode, amount, dropdown
    bake.running, bake.enabled, bake.paused, bake.guard = false, false, nil, nil
    if not ok then autopilot.gear.note = "Baking failed: " .. tostring(err) end
end

-- Pumpernickel coating at the raid camp's blacksmith (FieldRaidCampMenu): menu, quote, commit. Paid in bread only.
function autopilot.cladArmor(token)
    local g, seen = autopilot.gear, {}
    local function profile() return cosmetics.getProfile() or {} end
    local id = (profile().Armor or {}).Equipped
    local function coat() return tonumber(((profile().Armor or {}).Pieces or {})[id] and profile().Armor.Pieces[id].Cladding) or 0 end
    local function go() return autopilot.alive(token) and not caravan.blocked() end
    local function quote()
        g.status, seen = "asking the blacksmith for cladding", {}
        dailies.atPos(g.SMITH_POS, function()
            local ok, prompt = pcall(function()
                return workspace.CowWorld.Decorations.NorthRiverOutfitters.BlacksmithHouseAndPorch["Blacksmith Porch"].CounterCollider.FieldRaidSmith
            end)
            if not ok then return end
            for _ = 1, 3 do
                if not go() then return end
                fieldraid.firePrompt(prompt)
                if autopilot.waitFor(3, function() return seen.Smith ~= nil end) then break end
            end
            if not seen.Smith or not go() then return end
            fieldraid.fire("SmithQuote", { Action = "Clad", ArmorId = id, Bread = "Pumpernickel" })
            autopilot.waitFor(4, function() return seen.Quote ~= nil end)
        end)
        local q = seen.Quote and seen.Quote.Quote
        -- Only ever a Pumpernickel coating: the same counter also takes ingots and Moo Bucks
        if type(q) ~= "table" or q.Action ~= "Clad" or q.Material ~= "Pumpernickel" or q.ArmorId ~= id then return nil end
        g.cladCost[id] = tonumber(q.Cost) or 1
        return q
    end
    local conn = cowRemotes.ClientEvent.OnClientEvent:Connect(function(name, data)
        if name == "FieldRaid" and type(data) == "table" and data.Kind then seen[data.Kind] = data end
    end)
    local ok, done = pcall(function()
        local q = quote()
        if q and not q.CanAfford then
            local mats = profile().Materials or {}
            local short = g.cladCost[id] - luckyCrates.count(mats, "Pumpernickel")
            if (bake.affordable("Pumpernickel", mats) or 0) < short then
                g.note = "Cladding takes " .. g.cladCost[id] .. " Pumpernickel: not enough grain yet"
                return false
            end
            g.status = "baking " .. short .. " Pumpernickel"
            autopilot.bakeLoaves(token, short)
            q = go() and quote() or nil
        end
        if not q or not q.CanAfford or not go() then
            g.note = "Cladding: the blacksmith gave no quote"
            return false
        end
        local before = coat()
        fieldraid.fire("SmithCommit", q.Token)
        return autopilot.waitFor(5, function() return coat() > before end)
    end)
    conn:Disconnect()
    local menu = plr.PlayerGui:FindFirstChild("NorthRiverFieldRaids")
    if menu and hub.promptTitle(menu) == "Blacksmith" and not farm.botCheckActive then
        local close = menu:FindFirstChild("Close", true)
        if close then hub.pressButton(close) end
    end
    if not ok then error(done, 0) end
    return done
end

function autopilot.buildBoat()
    local g = autopilot.gear
    g.status = "building a boat from " .. g.WOOD
    local _, _, cf = rafting.getLaunchTarget()
    if not caravan.land(cf) then return false end
    task.wait(0.5)
    local function boat() return type(((cosmetics.getProfile() or {}).Rafting or {}).Raft) == "table" end
    if boat() then return true end
    dailies.fire("RaftingRequest", "YardBuild", g.WOOD)
    if autopilot.waitFor(6, boat) then return true end
    g.note = "The raft yard didn't build a boat from " .. g.WOOD
    return false
end

-- Wood for a boat. Bluwood only grows at Clearings 09 and 10, four trees that take a few minutes to grow back
function autopilot.chopLogs(token)
    local g = autopilot.gear
    local function have() return luckyCrates.count((cosmetics.getProfile() or {}).Materials or {}, g.WOOD) end
    local before = have()
    local function go() return autopilot.alive(token) and not caravan.blocked() end
    autopilot.chopTrees(go, function(id) return id == g.WOOD and have() < g.STOCK end,
        function(id) g.status = string.format("chopping %s for a boat · have %d of %d", g.WOOD, have(), g.STOCK) end)
    if have() >= g.BOAT_LOGS then return true end
    g.progress = have() > before
    g.note = g.progress and "Boat: " .. have() .. " " .. g.WOOD .. " so far, waiting for the trees to grow back"
        or "Boat: no tree standing that gives " .. g.WOOD
    return false
end

function autopilot.gearTrip(token, what)
    local g = autopilot.gear
    local savedCF, cow = getRootCFrame(root), resolveCharacter()
    g.home, g.progress = savedCF, false
    if chomp.mode == "Natural" then chomp.stopNatural() end
    fieldraid.stopWalk()
    local ok, done = pcall(what == g.ARMOR and autopilot.craftArmor or what == g.CLAD and autopilot.cladArmor
        or what == g.LOGS and autopilot.chopLogs or autopilot.buildBoat, token)
    if not ok then g.note = "Gear failed: " .. tostring(done) end
    -- Never move the cow out of a human check
    while farm.botCheckActive do task.wait(1) end
    pcall(function()
        if resolveCharacter() == cow then caravan.land(savedCF) end
        farm.lastStuckCheckPos, farm.lastStuckCheckTime, farm.currentTargetNode = nil, 0, nil
    end)
    if ok and done then
        safeNotify({ Title = "Autopilot", Content = "Done: " .. what .. ".", Duration = 6 })
        if what == g.CLAD then g.cladRetryAt = os.clock() + 30 end -- until the profile shows it
    elseif what == g.CLAD then
        g.cladRetryAt = os.clock() + 900
    else
        g.retryAt = os.clock() + 120
        if what ~= g.ARMOR and not g.progress then g.boatRetryAt = os.clock() + 1800 end
    end
    g.running, g.due = false, nil
    autopilot.release("gear")
end

