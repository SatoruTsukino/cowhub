-- Anomaly Cafe Autofarm
-- One scheduler, one GUI toggle per feature (all start OFF):
--   Story & Deliveries skip/advance dialogue, talk to Bonny (not her case files), sign deliveries and place boxes in the kitchen
--   Auto Start Shift   ring the bell ("Start Next Shift") once the shift is complete and plates/story are done
--   Card Draft         TEMPORARY (card event): vote the best card - a curse today's event quests need, else the
--                      easiest curse / most profitable holy/divine
--   Devour Anomalies   watcher Devour on IsAnomaly customers and kitchen anomaly models
--   Fix Kitchen        runs first: Flamme fires (devour, then extinguisher), CafeKitchenAnomalies (gas leak repair, power break stand/box, devour flies and other
--                      anomaly models), then trashes fly-infected or burnt/overcooked food held, in the backpack or on the counter
--   Serve Customers    comfort thunder-scared customers first, serve finished dishes, accept / seat / talk to non-anomaly customers; urgent orders first
--                      (customer abandons soonest: HasPatienceTimer / AbandonAt)
--   Auto Cook          follow the game's order guide (CafeOrderGuideResolver) by teleporting to each prompt, up to 3
--                      orders in flight; bins uncooked food and dishes nobody is waiting for
--   Clean Plates       take dirty plates, wash at the sink, clean messes, pick up litter and bin it; after serving, unless plates
--                      pile up (PLATE_LIMIT or too few free seats), then before serving
--   Auto Minigames     finish every cooking minigame with a perfect score (same logic as anomaly_tasks.lua)
--   Money Upgrades     buy the Nimble Hands perk from Bonny first (one bowl use then dumps all carried ingredients),
--                      then any Backpack she offers (+1 slot, up to 3), then Scrappy money upgrades + cooking speed + croissant ovens, then a Tip Jar, then Bells; uses
--                      any Tip Jar / Bells carried with leftover cash (BatterMoney / CoffeeMoney / MilkshakeMoney) when affordable
-- Anti-AFK is always on while loaded. Top of the panel: Instant Prompts (every ProximityPrompt hold -> 0) and Toggle All (all features on, or all off
-- when they already are). Every button flips its own feature. Re-run to restart.
-- Log: anomalycafe/logs/farm_<unix>.jsonl

if not game:IsLoaded() then game.Loaded:Wait() end

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local CollectionService = game:GetService("CollectionService")

local env = getgenv and getgenv() or _G
if env.AnomalyFarmCleanup then pcall(env.AnomalyFarmCleanup) end

local plr = Players.LocalPlayer
local Client = plr:WaitForChild("PlayerScripts"):WaitForChild("Client")
local Resolver = require(Client:WaitForChild("Modules"):WaitForChild("CafeOrderGuideResolver"))
local Upgrades = require(RS.Shared.Config.Upgrades)
local BridgeNet2 = require(RS.Packages.BridgeNet2)
-- referenced lazily like the game does: ReferenceBridge yields until the server defines it
local bridges = {}
local function fire(name, ...)
    if bridges[name] == nil then
        local ok, b = pcall(BridgeNet2.ReferenceBridge, name)
        bridges[name] = ok and b or false
    end
    if bridges[name] then bridges[name]:Fire(...) end
    return bridges[name] ~= false
end

local FEATURES = { "Story & Deliveries", "Auto Start Shift", "Card Draft", "Devour Anomalies", "Fix Kitchen", "Serve Customers", "Auto Cook", "Clean Plates", "Auto Minigames", "Money Upgrades" }
-- Scrappy upgrades bought in this order (first affordable wins): money, then cooking speed, then croissant ovens (max 4)
local MONEY_UPGRADES = { "BatterMoney", "CoffeeMoney", "MilkshakeMoney", "CookingSpeed", "CroissantOven" }
local INSTANT = "Instant Prompts"
local state = { [INSTANT] = false }
for _, f in ipairs(FEATURES) do state[f] = false end
env.AnomalyFarm = state
local alive = true

-- ---------- log ----------
local DIR = "anomalycafe/logs"
local LOG = DIR .. "/farm_" .. os.time() .. ".jsonl"
if makefolder then
    for _, d in ipairs({ "anomalycafe", DIR }) do
        if not (isfolder and isfolder(d)) then pcall(makefolder, d) end
    end
end
local function log(t)
    t.t = os.time()
    local line = HttpService:JSONEncode(t)
    print("[AnomalyFarm] " .. line)
    if appendfile then pcall(appendfile, LOG, line .. "\n") end
end

-- ---------- GUI ----------
local okHui, hui = pcall(function() return gethui and gethui() end)
local gui = Instance.new("ScreenGui")
gui.Name = "AnomalyFarm"
gui.ResetOnSpawn = false
local panel = Instance.new("Frame")
panel.Size = UDim2.fromOffset(200, 34 + (#FEATURES + 1) * 30)
panel.Position = UDim2.new(0, 12, 0.3, 0)
panel.BackgroundColor3 = Color3.fromRGB(28, 28, 34)
panel.Active = true
panel.Draggable = true
panel.Parent = gui
Instance.new("UICorner", panel).CornerRadius = UDim.new(0, 8)
local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, 0, 0, 28)
title.BackgroundTransparency = 1
title.Font = Enum.Font.GothamBold
title.TextSize = 14
title.TextColor3 = Color3.new(1, 1, 1)
title.Text = "Anomaly Farm"
title.Parent = panel
local paints = {}
local function addButton(i, text, onClick)
    local b = Instance.new("TextButton")
    b.Size = UDim2.new(1, -16, 0, 26)
    b.Position = UDim2.fromOffset(8, 30 + (i - 1) * 30)
    b.Font = Enum.Font.Gotham
    b.TextSize = 13
    b.TextColor3 = Color3.new(1, 1, 1)
    b.Text = text
    b.BackgroundColor3 = Color3.fromRGB(70, 90, 140)
    Instance.new("UICorner", b).CornerRadius = UDim.new(0, 6)
    b.MouseButton1Click:Connect(onClick)
    b.Parent = panel
    return b
end
local setInstant -- defined with the prompt helpers below
local function addToggle(i, key)
    local b
    local function paint()
        b.Text = key .. (state[key] and ": ON" or ": OFF")
        b.BackgroundColor3 = state[key] and Color3.fromRGB(60, 160, 90) or Color3.fromRGB(70, 70, 80)
    end
    b = addButton(i, key, function()
        state[key] = not state[key]
        paint()
        log({ ev = "toggle", key = key, on = state[key] })
        if key == INSTANT and setInstant then setInstant(state[key]) end
    end)
    paints[key] = paint
    paint()
end
panel.Size = UDim2.fromOffset(200, 34 + (#FEATURES + 2) * 30)
addToggle(1, INSTANT)
addButton(2, "Toggle All", function()
    local anyOff = false
    for _, f in ipairs(FEATURES) do
        if not state[f] then anyOff = true end
    end
    for _, f in ipairs(FEATURES) do
        state[f] = anyOff
        paints[f]()
    end
    log({ ev = "toggle", key = "All", on = anyOff })
end)
for i, f in ipairs(FEATURES) do addToggle(i + 2, f) end
gui.Parent = (okHui and hui) or game:GetService("CoreGui")

local function on(key) return alive and state[key] end

-- anti-AFK while the farm is loaded: Roblox fires Idled before the 20-minute kick
local VirtualUser = game:GetService("VirtualUser")
local idleConn = plr.Idled:Connect(function()
    VirtualUser:CaptureController()
    VirtualUser:ClickButton2(Vector2.zero)
end)

-- ---------- character / prompts ----------
local function hrp()
    local c = plr.Character
    return c and c:FindFirstChild("HumanoidRootPart"), c and c:FindFirstChildOfClass("Humanoid")
end

local function minigameOpen()
    local mg = plr.PlayerGui:FindFirstChild("CookingMinigame")
    return mg and typeof(mg:GetAttribute("ActiveCookingMinigame")) == "string"
end

local function blocked()
    return plr:GetAttribute("CafeIsDead") == true or plr:GetAttribute("CafeInAfterlife") == true
        or plr:GetAttribute("CafeIsSpectating") == true or RS:GetAttribute("IsLobby") == true
end

-- plates and upgrades still work after the shift ends (ShiftComplete); everything else needs an active shift
local function shiftActive() return RS:GetAttribute("CafeRunState") == "ShiftActive" end

local function posOf(inst)
    if inst:IsA("Attachment") then return inst.WorldPosition end
    if inst:IsA("BasePart") then return inst.Position end
    if inst:IsA("ProximityPrompt") then return posOf(inst.Parent) end
    local ok, piv = pcall(inst.GetPivot, inst)
    return ok and piv.Position or nil
end

local function teleportNear(pos, dist)
    local root = hrp()
    if not (root and pos) then return false end
    local flat = Vector3.new(root.Position.X - pos.X, 0, root.Position.Z - pos.Z)
    local dir = flat.Magnitude > 0.1 and flat.Unit or Vector3.new(0, 0, 1)
    local stand = Vector3.new(pos.X, pos.Y, pos.Z) + dir * (dist or 3)
    root.CFrame = CFrame.lookAt(stand + Vector3.new(0, 1.5, 0), Vector3.new(pos.X, stand.Y + 1.5, pos.Z))
    root.AssemblyLinearVelocity = Vector3.zero
    task.wait(0.15 + math.random() * 0.15)
    return true
end

local function firePrompt(p)
    if not (p and p.Parent) then return false end
    local root, pos = hrp(), posOf(p)
    if not (root and pos and (root.Position - pos).Magnitude <= p.MaxActivationDistance - 1.5) then -- only when out of range
        teleportNear(pos, math.min(3, p.MaxActivationDistance - 1))
    end
    if p.HoldDuration >= 2 then -- long holds (blackout "Remove" is 10s): really hold, staying in range the whole time
        p:InputHoldBegin()
        task.wait(p.HoldDuration + 0.3)
        p:InputHoldEnd()
        if p.Enabled and p.Parent and fireproximityprompt then fireproximityprompt(p, p.HoldDuration) end
    elseif fireproximityprompt then
        fireproximityprompt(p, math.max(p.HoldDuration, 0))
    else
        p:InputHoldBegin()
        task.wait(p.HoldDuration + 0.05)
        p:InputHoldEnd()
    end
    task.wait(math.max(p.HoldDuration, 0.15) + 0.35)
    return true
end

-- Instant Prompts: client-side HoldDuration -> 0 for every prompt (new ones too); originals restored when off
local origHold, instantConn = {}, nil
local function zeroHold(p)
    if p:IsA("ProximityPrompt") and p.HoldDuration > 0 then
        if origHold[p] == nil then origHold[p] = p.HoldDuration end
        p.HoldDuration = 0
    end
end
setInstant = function(enabled)
    if instantConn then instantConn:Disconnect() instantConn = nil end
    if enabled then
        for _, d in ipairs(workspace:GetDescendants()) do zeroHold(d) end
        instantConn = workspace.DescendantAdded:Connect(function(d) task.defer(zeroHold, d) end)
        task.spawn(function() -- game scripts re-set holds on some prompts: sweep again every 2s while on
            while alive and state[INSTANT] do
                task.wait(2)
                if state[INSTANT] then
                    for _, d in ipairs(workspace:GetDescendants()) do zeroHold(d) end
                end
            end
        end)
    else
        for p, hold in pairs(origHold) do
            if p.Parent then p.HoldDuration = hold end
        end
        table.clear(origHold)
    end
end

local function findPrompt(root, pred)
    if not root then return nil end
    for _, d in ipairs(root:GetDescendants()) do
        if d:IsA("ProximityPrompt") and d.Enabled and (not pred or pred(d)) then return d end
    end
    return nil
end

local function path(...)
    local cur = workspace
    for _, n in ipairs({ ... }) do
        cur = cur and cur:FindFirstChild(n)
    end
    return cur
end

-- ---------- infected food ----------
-- shortcut: the client code never names the fly-infection marker (the server sets it), so this matches any
-- attribute / name / child that looks like infection, and logs new food attributes seen while a fly is active
-- so the real marker shows up in the log; tighten INFECT_WORDS once it is known.
local INFECT_WORDS = { "infect", "spore", "contamin", "rotten", "gross", "germ" }
local function looksInfected(s)
    s = string.lower(tostring(s))
    for _, w in ipairs(INFECT_WORDS) do
        if string.find(s, w, 1, true) then return true end
    end
    return false
end

assert(looksInfected("FlyInfected") and looksInfected("Spored") and not looksInfected("Pancake Well done"), "looksInfected self-check")

local function isInfected(inst)
    if looksInfected(inst.Name) then return true end
    for k, v in pairs(inst:GetAttributes()) do
        if looksInfected(k) and v ~= false and v ~= 0 and v ~= "" then return true end
        if type(v) == "string" and looksInfected(v) then return true end
    end
    for _, d in ipairs(inst:GetDescendants()) do
        if looksInfected(d.Name) then return true end
    end
    return false
end

local seenFoodAttrs = {}
local function learnFoodAttrs(tool, flyActive)
    for k, v in pairs(tool:GetAttributes()) do
        if not seenFoodAttrs[k] then
            seenFoodAttrs[k] = true
            if flyActive then log({ ev = "food_attr", tool = tool.Name, key = k, value = tostring(v) }) end
        end
    end
end

local function foodTools()
    local list, char = {}, plr.Character
    for _, bag in ipairs({ char, plr.Backpack }) do
        for _, t in ipairs(bag and bag:GetChildren() or {}) do
            if t:IsA("Tool") then list[#list + 1] = t end
        end
    end
    return list
end

local function nearestTrash()
    local root, best, bestD = hrp(), nil, math.huge
    for _, d in ipairs(workspace:GetDescendants()) do
        if d:IsA("ProximityPrompt") and d.Name == "TrashPrompt" and d.Enabled then
            local pos = posOf(d)
            local dist = (root and pos) and (root.Position - pos).Magnitude or 0
            if dist < bestD then best, bestD = d, dist end
        end
    end
    return best
end

-- backpack capacity: the game's own check (max items incl. Bonny backpack bonus slots)
local BackpackUtil
pcall(function() BackpackUtil = require(RS.Shared.Modules.BackpackUtil) end)
local function canAdd()
    if not BackpackUtil then return true end
    local ok, res = pcall(BackpackUtil.CanAddTools, plr)
    return not ok or res ~= false
end
local makeRoom -- defined once open orders are known (below): bins the least useful item, true if a slot was freed

-- prompts that hand you a new item: blocked while the backpack is full
local function addsItem(p)
    local a = p.ActionText
    if p.Parent and p.Parent:GetAttribute("InteractionType") == "Pickup" then return true end
    return a == "Take" or a == "Take Plate" or a == "Sign Delivery" or string.sub(a, 1, 5) == "Take "
        or string.sub(a, 1, 7) == "Pick Up" or string.sub(a, 1, 5) == "Scoop" or a == "Take / Return"
end

local function binTool(t, info)
    local trash = nearestTrash()
    if not trash then return false end
    local _, hum = hrp()
    if hum and t.Parent ~= plr.Character then
        hum:EquipTool(t)
        task.wait(0.2)
    end
    info.ev, info.item = "trash", t.Name
    log(info)
    return firePrompt(trash)
end

local function trashStep()
    local flyActive = RS:GetAttribute("CafeKitchenAnomalies") and string.find(RS:GetAttribute("CafeKitchenAnomalies"), "Fly", 1, true) ~= nil
    for _, t in ipairs(foodTools()) do
        learnFoodAttrs(t, flyActive)
        local doneness = t:GetAttribute("Doneness")
        if isInfected(t) or doneness == "Burnt" or doneness == "Overcooked" then -- unservable: bin it
            return binTool(t, { doneness = doneness })
        end
    end
    -- infected food left on the counter: take it so the next pass trashes it
    local counter = path("Scriptables", "CounterFoodNode")
    for _, node in ipairs(counter and counter:GetChildren() or {}) do
        if node:GetAttribute("CounterFoodNodeOccupied") == true and isInfected(node) then
            local p = findPrompt(node, function(x) return x.ActionText == "Take" end)
            if p then
                log({ ev = "trash_take", node = node.Name })
                return firePrompt(p)
            end
        end
    end
    return false
end

-- ---------- devour ----------
local function devourTargets()
    local list = {}
    local folder = workspace:FindFirstChild("CafeCustomers")
    for _, m in ipairs(folder and folder:GetChildren() or {}) do
        if m:GetAttribute("IsAnomaly") == true then list[#list + 1] = m end
    end
    return list
end

local devourRetryAt = 0
local function devour(model)
    if os.clock() < devourRetryAt then return false end
    local part = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart")
        or model:FindFirstChildWhichIsA("BasePart", true)
    if not part then return false end
    if plr:GetAttribute("ClassDevourFormActive") ~= true then
        fire("RequestClassAbility")
        local t0 = os.clock()
        repeat task.wait(0.1) until plr:GetAttribute("ClassDevourFormActive") == true or os.clock() - t0 > 1.5
        if plr:GetAttribute("ClassDevourFormActive") ~= true then -- cooldown or not Watcher
            devourRetryAt = os.clock() + 5
            return false
        end
    end
    log({ ev = "devour", target = model:GetFullName() })
    local t0 = os.clock()
    while alive and model.Parent and plr:GetAttribute("ClassDevourFormActive") == true and os.clock() - t0 < 10 do
        teleportNear(part.Position, 4)
        fire("RequestClassAbilityTarget", { Target = part })
        task.wait(0.7)
    end
    return true
end

-- ---------- kitchen anomalies ----------
local function activeKitchenAnomalies()
    local ok, list = pcall(HttpService.JSONDecode, HttpService, RS:GetAttribute("CafeKitchenAnomalies") or "[]")
    local ids = {}
    if ok and type(list) == "table" then
        for k, v in pairs(list) do
            local id = type(v) == "string" and v or (type(v) == "table" and (v.AnomalyId or v.Id or v.Type)) or (type(k) == "string" and k)
            if id then ids[#ids + 1] = tostring(id) end
        end
    end
    return ids
end

-- live kitchen anomaly models sit in workspace under the id as prefix (Fly -> Workspace.FlyAnomalyServer)
local function findAnomalyModel(id)
    for _, c in ipairs(workspace:GetChildren()) do
        if c:IsA("Model") and string.sub(c.Name, 1, #id) == id then return c end
    end
    for _, d in ipairs(workspace:GetDescendants()) do
        if d:IsA("Model") and d.Name == id and not d:FindFirstAncestor("Assets") then return d end
    end
    return nil
end

local function fixFly() -- the pan's PanActivated bridge has no server handler, so devour is the only fix
    local fly = findAnomalyModel("Fly")
    return fly ~= nil and devour(fly)
end

-- live anomaly models use the display name ("Power Break Anomaly") or the id as a prefix ("FlyAnomalyServer")
local function anomalyModel(id)
    local want = string.lower(id)
    for _, root in ipairs({ workspace, path("Scriptables") }) do
        for _, c in ipairs(root and root:GetChildren() or {}) do
            local name = string.lower((c.Name:gsub("%s", "")))
            if c:IsA("Model") and string.sub(name, 1, #want) == want then return c end
        end
    end
    return findAnomalyModel(id)
end

-- kitchen anomaly prompts are found by name wherever the server puts them (e.g. Workspace["Power Break Anomaly"])
local function namedPrompt(name)
    for _, d in ipairs(workspace:GetDescendants()) do
        if d:IsA("ProximityPrompt") and d.Name == name and d.Enabled then return d end
    end
    return nil
end

local KITCHEN_FIX = {
    -- repair prompt opens the CryoRepair minigame (Auto Minigames finishes it)
    CryoRoomGasLeak = function()
        return firePrompt(namedPrompt("CryoRoomGasLeakRepairPrompt"))
    end,
    -- blackout: devour or remove (10s hold) the anomaly, then repair the power box -> PowerBreaker minigame
    PowerBreakAnomaly = function()
        local anomaly = anomalyModel("PowerBreakAnomaly")
        if anomaly and devour(anomaly) then return true end
        local remove = namedPrompt("PowerBreakAnomalyPrompt")
        if remove then return firePrompt(remove) end
        return firePrompt(namedPrompt("PowerBreakRepairPrompt"))
    end,
    Fly = fixFly,
}

-- Mishy sits at Scriptables.MishySpawns.<station>.MishyAnomaly; its MishyGivePrompt's ObjectText is the item it
-- wants (any ingredient, e.g. "Coffee Beans (Standard)"). Fetch that item from the pickup that gives it, then "Give".
KITCHEN_FIX.Mishy = function()
    local spawns = path("Scriptables", "MishySpawns")
    local give
    for _, d in ipairs(spawns and spawns:GetDescendants() or {}) do
        if d:IsA("ProximityPrompt") and d.Name == "MishyGivePrompt" then give = d break end
    end
    if not give then return false end
    local wanted = give.ObjectText
    local char = plr.Character
    local item = wanted ~= "" and ((char and char:FindFirstChild(wanted)) or plr.Backpack:FindFirstChild(wanted))
    if wanted ~= "" and not item then
        if not canAdd() and not (makeRoom and makeRoom()) then return false end
        local source
        for _, d in ipairs(path("Scriptables") and path("Scriptables"):GetDescendants() or {}) do
            if d:IsA("ProximityPrompt") and d.Parent and d.Parent:GetAttribute("ToolGiven") == wanted then source = d break end
        end
        log({ ev = "mishy", action = "fetch", item = wanted, found = source ~= nil })
        return source ~= nil and firePrompt(source)
    end
    local _, hum = hrp()
    if item and hum and item.Parent ~= char then
        hum:EquipTool(item)
        task.wait(0.2)
    end
    log({ ev = "mishy", action = "give", item = wanted })
    return firePrompt(give)
end

-- Flamme (fire from burnt food) lives in Workspace.RuntimeFlammeFires: the walking RuntimeFlamme plus FlammeFire_N
-- parts. It may not show in CafeKitchenAnomalies, so it is detected directly. Devour the walker when possible, then
-- foam every fire with the extinguisher (FireExtinguisherSpray, same payload the game's tool sends).
local function extinguisher()
    local char = plr.Character
    for _, bag in ipairs({ char, plr.Backpack }) do
        for _, t in ipairs(bag and bag:GetChildren() or {}) do
            if t:IsA("Tool") and string.find(string.lower(t.Name), "extinguisher", 1, true) then return t end
        end
    end
    return nil
end

local function fixFire()
    local fires = workspace:FindFirstChild("RuntimeFlammeFires")
    if not fires or #fires:GetChildren() == 0 then return false end
    local walker = fires:FindFirstChild("RuntimeFlamme")
    if walker then -- devouring the walker is the real fix; the extinguisher below is only the cooldown fallback
        log({ ev = "fire", action = "devour" })
        if devour(walker) then return true end
    end
    local target
    for _, c in ipairs(fires:GetChildren()) do
        if c:IsA("BasePart") and string.sub(c.Name, 1, 11) == "FlammeFire_" then target = c break end
    end
    local pos = target and target.Position or (walker and posOf(walker))
    if not pos then return false end
    local tool = extinguisher()
    if not tool then
        local pickup = findPrompt(path("Scriptables", "FireExtinguisherPickup"))
        log({ ev = "fire", action = "take_extinguisher", ok = pickup ~= nil })
        return pickup ~= nil and firePrompt(pickup)
    end
    local _, hum = hrp()
    if hum and tool.Parent ~= plr.Character then
        hum:EquipTool(tool)
        task.wait(0.2)
    end
    log({ ev = "fire", action = "spray", target = target and target.Name or "RuntimeFlamme" })
    local t0 = os.clock()
    while alive and os.clock() - t0 < 8 and (target and target.Parent or (not target and walker and walker.Parent)) do
        teleportNear(pos, 6)
        local root = hrp()
        if root then fire("FireExtinguisherSpray", { Active = true, Direction = (pos - root.Position).Unit }) end
        task.wait(0.1)
    end
    fire("FireExtinguisherSpray", { Active = false })
    return true
end

-- burnt food is what starts Flamme: take any cooked (or already burnt) food off a grill/oven right away and flip
-- pancakes; burnt food in hand is then binned by trashStep
-- the game's client only enables a grill's Flip/Take prompt after that prompt was shown to you up close, which a
-- teleporting bot may never trigger; the server accepts the trigger regardless, so enable it locally and use it
local function grillPrompt(grill, flip)
    for _, x in ipairs(grill:GetDescendants()) do
        if x:IsA("ProximityPrompt") and (x:GetAttribute("CookingGrillAction") == "Flip") == flip then
            if not x.Enabled then x.Enabled = true end
            return x
        end
    end
    return nil
end

local function rescueGrills()
    -- grills live under Scriptables, croissant ovens under Main.Prompts (oven_N)
    local stations = {}
    for _, root in ipairs({ path("Scriptables"), path("Main", "Prompts") }) do
        for _, d in ipairs(root and root:GetDescendants() or {}) do stations[#stations + 1] = d end
    end
    for _, d in ipairs(stations) do
        local stage = d:GetAttribute("CookingStage")
        if d:GetAttribute("Occupied") == true and (stage == "Cooked" or stage == "Burnt" or d:GetAttribute("PancakeNeedsFlip") == true) then
            local flip = d:GetAttribute("PancakeNeedsFlip") == true
            local p = grillPrompt(d, flip)
            if p and not flip and not canAdd() then -- taking it off needs a free slot
                if makeRoom and makeRoom() then return true end
                p = nil
            end
            if p then
                log({ ev = "rescue_grill", action = flip and "Flip" or p.ActionText, at = d.Name })
                return firePrompt(p)
            end
        end
    end
    return false
end

local function fixKitchen()
    if fixFire() then return true end
    for _, id in ipairs(activeKitchenAnomalies()) do
        local fix = KITCHEN_FIX[id]
        if fix then
            if fix() then
                log({ ev = "kitchen_fix", id = id })
                return true
            end
        else -- anything else (Glorp shoo, ...): the model's own prompt first, devour as fallback
            local m = anomalyModel(id)
            local p = m and findPrompt(m)
            if p then log({ ev = "kitchen_fix", id = id, model = m.Name, action = p.ActionText }) end
            if p and firePrompt(p) then return true end
            if m and devour(m) then return true end
        end
    end
    return false
end

-- ---------- cooking ----------
local function customerFor(order)
    local folder = workspace:FindFirstChild("CafeCustomers")
    for _, m in ipairs(folder and folder:GetChildren() or {}) do
        if m:GetAttribute("CafeCustomerId") == order.CustomerId or m:GetAttribute("CustomerId") == order.CustomerId then return m end
    end
    return nil
end

local function urgency(order)
    local c = customerFor(order)
    if c and c:GetAttribute("HasPatienceTimer") == true then return tonumber(c:GetAttribute("AbandonAt")) or math.huge end
    return math.huge
end

-- the game's IsOrderActive drops a customer once ServiceRating is set, but story customers with several items
-- get a rating after the first one while still waiting; open = customer waiting + this OrderId not yet served
local WAITING = { OrderConfirmed = true, WalkingToSeat = true, WaitingForSeat = true, WaitingForFood = true }
local function orderOpen(order)
    local c = customerFor(order)
    if not c then return false end
    if not WAITING[c:GetAttribute("CafeCustomerState") or c:GetAttribute("CustomerState") or ""] then return false end
    local ok, entries = pcall(HttpService.JSONDecode, HttpService, c:GetAttribute("OrderDisplayStates") or "")
    if not ok or type(entries) ~= "table" or #entries == 0 then
        local okA, active = pcall(Resolver.IsOrderActive, order, nil) -- no item list: trust the game
        return okA and active
    end
    for _, e in ipairs(entries) do
        if type(e) == "table" and e.OrderId == order.OrderId then return e.Served ~= true end
    end
    return false
end

local current
local function activeOrders() -- open, non-anomaly orders from the order board
    local list = {}
    for _, p in ipairs(CollectionService:GetTagged("CafeOrderGuidePrompt")) do
        local part = p.Parent
        if part and part:GetAttribute("OrderId") then
            local o = Resolver.GetOrderState(part)
            local c = customerFor(o)
            if orderOpen(o) and not (c and c:GetAttribute("IsAnomaly") == true) then list[#list + 1] = o end
        end
    end
    if on("Serve Customers") then -- urgent orders first
        table.sort(list, function(a, b) return urgency(a) < urgency(b) end)
    end
    return list
end

local function pickOrder() return activeOrders()[1] end

-- finished food/drinks nobody is waiting for (the customer left, a duplicate, an order already served) and
-- undercooked food only waste inventory slots: bin them once they have been unused for a few seconds
local unusedSince = {}
local function trashUnusedStep()
    local wanted = {}
    for _, o in ipairs(activeOrders()) do wanted[o.FoodType] = true end
    for _, t in ipairs(foodTools()) do
        local okS, st = pcall(Resolver.GetToolRecipeState, t)
        if okS and st and st.FoodType then -- a dish or drink, not a raw ingredient / batter / item
            -- an uncooked croissant is the normal rolled-dough step before the oven, not waste
            local raw = t:GetAttribute("Doneness") == "Uncooked" and st.FoodType ~= "Croissant"
            if raw or not wanted[st.FoodType] then
                unusedSince[t] = unusedSince[t] or os.clock()
                if raw or os.clock() - unusedSince[t] > 5 then
                    unusedSince[t] = nil
                    return binTool(t, { reason = raw and "uncooked" or "no_order", food = st.FoodType })
                end
            else
                unusedSince[t] = nil
            end
        end
    end
    return false
end


-- ---------- serving ----------
local SERVE_ACTIONS = { ["Accept Order"] = true, ["Give Table"] = true, ["Talk"] = true }

-- hand any finished food we carry (hand or backpack) to the customer whose order it matches
-- strict "is this dish done" check against the customer's own order (OrderDisplayStates), not the order board:
-- every field the customer asked for must already be on the tool, so a dish mid-topping is never served
local function toolMatchesCustomer(tool, c)
    local ok, entries = pcall(HttpService.JSONDecode, HttpService, c:GetAttribute("OrderDisplayStates") or "[]")
    if not ok or type(entries) ~= "table" then return false end
    for _, e in ipairs(entries) do
        local want = type(e) == "table" and e.Served ~= true and e.RecipeState
        if type(want) == "table" then
            local match = true
            if tool:GetAttribute("IsRecipeFood") ~= true then -- coffee, juice... carry no recipe attributes
                local okS, st = pcall(Resolver.GetToolRecipeState, tool)
                match = okS and st ~= nil and st.FoodType == want.FoodType
            else
                for k, v in pairs(want) do
                    if k == "Toppings" then
                        for name, on in pairs(v) do
                            if (tool:GetAttribute(name) == true) ~= (on == true) then match = false end
                        end
                    elseif k == "Doneness" then
                        if (tool:GetAttribute(k) or "WellDone") ~= v then match = false end
                    elseif tool:GetAttribute(k) ~= v then
                        match = false
                    end
                end
                for _, k in ipairs({ "WhippedCream", "Syrup", "Flavor" }) do -- extras the customer did not ask for
                    if want[k] == nil and tool:GetAttribute(k) ~= nil then match = false end
                end
            end
            if match then return true end
        end
    end
    return false
end
assert(type(toolMatchesCustomer) == "function")

local function deliverFood()
    local orders = activeOrders()
    if #orders == 0 then return false end
    local char = plr.Character
    for _, bag in ipairs({ char, plr.Backpack }) do
        for _, tool in ipairs(bag and bag:GetChildren() or {}) do
            if tool:IsA("Tool") and not isInfected(tool) then
                local okS, st = pcall(Resolver.GetToolRecipeState, tool)
                for _, o in ipairs(orders) do
                    local c = okS and st and st.FoodType == o.FoodType and customerFor(o)
                    if c and toolMatchesCustomer(tool, c) then
                        local p = findPrompt(c, function(x) return x.ActionText == "Serve" end)
                        if p then
                            local _, hum = hrp()
                            if hum and tool.Parent ~= char then
                                hum:EquipTool(tool)
                                task.wait(0.2)
                            end
                            log({ ev = "serve", action = "Serve", food = o.FoodType, who = c:GetAttribute("FullName") })
                            return firePrompt(p)
                        end
                    end
                end
            end
        end
    end
    return false
end

-- reuse a dish someone left on the counter (CounterFoodNode) instead of cooking a new one: take it when we are not
-- already carrying that food; deliverFood / the order guide then finish or serve it
local function takeFromCounter(order)
    if not canAdd() then return false end
    for _, t in ipairs(foodTools()) do
        local okS, st = pcall(Resolver.GetToolRecipeState, t)
        if okS and st and st.FoodType == order.FoodType then return false end
    end
    local counter = path("Scriptables", "CounterFoodNode")
    for _, node in ipairs(counter and counter:GetChildren() or {}) do
        local name = node:GetAttribute("CounterFoodNodeToolName")
        if node:GetAttribute("CounterFoodNodeOccupied") == true and node:GetAttribute("CounterFoodNodeLocked") ~= true
            and name == order.FoodType and not isInfected(node) then
            local p = findPrompt(node, function(x) return x.ActionText == "Take" end)
            if p then
                log({ ev = "counter_take", food = name, node = node.Name })
                return firePrompt(p)
            end
        end
    end
    return false
end

-- thunderstorm day event: struck customers get the ThunderScared tag + ThunderScaredUntil (server time) and must
-- be comforted ("Comfort" prompt) before it runs out; most urgent first
local function comfortStep()
    local now, best, bestLeft = workspace:GetServerTimeNow(), nil, math.huge
    for _, m in ipairs(CollectionService:GetTagged("ThunderScared")) do
        local left = (tonumber(m:GetAttribute("ThunderScaredUntil")) or now + 12) - now
        if m:IsDescendantOf(workspace) and left > 0 and left < bestLeft then best, bestLeft = m, left end
    end
    if not best then return false end
    local p = findPrompt(best, function(x) return x.ActionText == "Comfort" end)
    if not p then return false end
    log({ ev = "comfort", who = best:GetAttribute("FullName") or best.Name, left = math.floor(bestLeft) })
    return firePrompt(p)
end

local function serveStep()
    if deliverFood() then return true end
    for _, o in ipairs(activeOrders()) do
        if takeFromCounter(o) then return true end
    end
    local cashier = findPrompt(path("Scriptables", "CashierOrderSystem"), function(p) return p.ActionText == "Accept Order" end)
    local folder = workspace:FindFirstChild("CafeCustomers")
    for _, m in ipairs(folder and folder:GetChildren() or {}) do
        if m:GetAttribute("IsAnomaly") ~= true then
            local p = findPrompt(m, function(x) return SERVE_ACTIONS[x.ActionText] == true end)
            if p then
                log({ ev = "serve", action = p.ActionText, who = m:GetAttribute("FullName") })
                return firePrompt(p)
            end
        end
    end
    if cashier then
        log({ ev = "serve", action = "Accept Order" })
        return firePrompt(cashier)
    end
    return false
end

-- ---------- nimble hands (Bonny shop perk, always on once bought) ----------
-- the order guide already gathers every missing bowl ingredient (inventory permitting) before the bowl, and with
-- the perk one bowl interaction dumps them all, so cooking needs no change; this only tracks whether it is owned.
local NIMBLE = "Nimble Hands"
local function nimbleOwned()
    if env.AnomalyNimbleOwned then return true end
    for k, v in pairs(plr:GetAttributes()) do
        if string.find(string.lower(k), "nimble", 1, true) and v then return true end
    end
    return false
end

local function pickTargetPrompt(target)
    if target:GetAttribute("PancakeNeedsFlip") == true then
        return grillPrompt(target, true) or true
    end
    if target:GetAttribute("Occupied") == true then
        local stage, ready = target:GetAttribute("CookingStage"), target:GetAttribute("Ready")
        if stage == "Burnt" then return grillPrompt(target, false) end -- take it out (then binned) to free the station
        if (stage ~= nil and stage ~= "Cooked") or (ready ~= nil and ready ~= true) then return nil end -- still cooking
    end
    if target:IsA("ProximityPrompt") then return target end
    return findPrompt(target, function(d) return d:GetAttribute("CookingGrillAction") ~= "Flip" end)
end

-- full backpack: bin the least useful item. Order: dishes no open order wants, then raw ingredients no open order
-- can use. Never bins plates, litter, boxes, shop items or tools with their own handlers.
local KEEP = { ["Dirty Plate"] = true, Litter = true, ["Delivery Box"] = true, ["Tip Jar"] = true, Bells = true,
    ["Fire Extinguisher"] = true, Pan = true, ["Seasoned Pan"] = true, Medkit = true, Talisman = true }
local BATTER_FOODS = { Pancake = true, Waffle = true, Croissant = true }
makeRoom = function()
    local wanted, batter, drinks = {}, false, false
    for _, o in ipairs(activeOrders()) do
        wanted[o.FoodType] = true
        if BATTER_FOODS[o.FoodType] then batter = true else drinks = true end
    end
    local spare
    for _, t in ipairs(foodTools()) do
        if not KEEP[t.Name] then
            local okS, st = pcall(Resolver.GetToolRecipeState, t)
            local isDish = okS and st and st.FoodType and t:GetAttribute("IsRecipeFood") == true
            if isDish and not wanted[st.FoodType] then return binTool(t, { reason = "make_room", food = st.FoodType }) end
            if not isDish then -- ingredient / drink part: spare when no open order of that kind
                local forBatter = string.find(t.Name, "Egg") or string.find(t.Name, "Milk") or string.find(t.Name, "Flour")
                    or string.find(t.Name, "Sugar") or t.Name == "Batter"
                if (forBatter and not batter) or (not forBatter and not drinks and not (okS and st and wanted[st.FoodType])) then
                    spare = spare or t
                end
            end
        end
    end
    if spare then return binTool(spare, { reason = "make_room" }) end
    return false
end

-- pipelining: the focus order (most urgent) comes first, but whenever its next step is "wait" (dish cooking, machine
-- busy) the next open orders are advanced instead, up to MAX_PARALLEL orders in flight
local MAX_PARALLEL = 3
local lastTarget, sameCount = nil, 0
-- the game's guide checks "held food missing toppings" before "raw croissant -> oven", so it would top an uncooked
-- croissant; bake it first (a free CroissantOvenSubject station), toppings come after it is WellDone
local function bakeRawCroissant(order)
    if order.FoodType ~= "Croissant" then return nil end
    local held = plr.Character and plr.Character:FindFirstChildOfClass("Tool")
    if not (held and held:GetAttribute("FoodType") == "Croissant" and held:GetAttribute("Doneness") == "Uncooked") then
        return nil
    end
    for _, d in ipairs(workspace:GetDescendants()) do
        if d:GetAttribute("CroissantOvenSubject") == true and d:GetAttribute("Occupied") ~= true then
            for _, x in ipairs(d:GetDescendants()) do
                if x:IsA("ProximityPrompt") then
                    if not x.Enabled then x.Enabled = true end -- client only enables it once shown up close
                    log({ ev = "cook", food = "Croissant", action = "Bake", object = d.Name })
                    firePrompt(x)
                    return "acted"
                end
            end
        end
    end
    return "waiting" -- every oven busy
end

local function cookOrder(order, slot) -- "acted" | "waiting" | "stuck"
    local baked = bakeRawCroissant(order)
    if baked then return baked end
    if takeFromCounter(order) then return "acted" end
    local ok, target = pcall(Resolver.ResolveNextTarget, plr, order, nil)
    if not ok or not target then return "waiting" end
    if target:IsA("Tool") then
        local _, hum = hrp()
        if hum then hum:EquipTool(target) end
        return "acted"
    end
    local folder = workspace:FindFirstChild("CafeCustomers")
    if folder and target:IsDescendantOf(folder) then -- the guide says "serve": only if the held dish is really done
        local held = plr.Character and plr.Character:FindFirstChildOfClass("Tool")
        if not (held and toolMatchesCustomer(held, target)) then
            log({ ev = "serve_blocked", food = order.FoodType, held = held and held.Name })
            return "waiting" -- the server may still be applying the last ingredient; work another order meanwhile
        end
    end
    local p = pickTargetPrompt(target)
    if p == nil then return "waiting" end -- still cooking
    if p ~= true and addsItem(p) and not canAdd() then -- full: free a slot, else work on something else
        if makeRoom() then return "acted" end
        log({ ev = "inventory_full", food = order.FoodType, wanted = p.ActionText })
        return "waiting"
    end
    if p == true then -- flip prompt only shows nearby
        teleportNear(posOf(target), 4)
        return "acted"
    end
    if target == lastTarget then sameCount += 1 else lastTarget, sameCount = target, 0 end
    if sameCount >= 10 then
        log({ ev = "stuck", target = target:GetFullName(), action = p.ActionText })
        lastTarget, sameCount = nil, 0
        return "stuck"
    end
    log({ ev = "cook", food = order.FoodType, action = p.ActionText, object = p.ObjectText, slot = slot })
    firePrompt(p)
    return "acted"
end

local function cookStep() -- true = did something
    if current and not orderOpen(current) then
        log({ ev = "order_end", food = current.FoodType })
        current, lastTarget, sameCount = nil, nil, 0
    end
    if not current then -- the focus order stays until it ends; urgency only affects which one is picked
        current = pickOrder()
        if not current then return false end
        log({ ev = "order", food = current.FoodType, recipe = current.RecipeName, urgency = urgency(current) })
    end
    local queue = { current }
    for _, o in ipairs(activeOrders()) do
        if #queue >= MAX_PARALLEL then break end
        if o.OrderId ~= current.OrderId then queue[#queue + 1] = o end
    end
    for slot, o in ipairs(queue) do
        local r = cookOrder(o, slot)
        if r == "acted" then return true end
        if r == "stuck" and o == current then current = nil end
    end
    return false -- every order in flight is waiting: let plates/upgrades run meanwhile
end

-- ---------- cleaning ----------
local MESS_ACTIONS = { ["Clean"] = true, ["Pick Up"] = true }
local function heldDirtyPlate()
    local char = plr.Character
    for _, c in ipairs({ char, plr.Backpack }) do
        for _, t in ipairs(c and c:GetChildren() or {}) do
            if t:IsA("Tool") and string.find(string.lower(t.Name), "dirty", 1, true) then return t end -- "Dirty Plate", not a clean one
        end
    end
    return nil
end

-- one prompt per seat with a dirty plate, nearest first. From day 6 (sink washing) it is "Take Plate"; before that
-- the plate is cleaned where it sits ("Clean Plate", 3s hold) on the same DirtyPlateNode
local function platePrompts()
    local list, root = {}, hrp()
    local seats = path("Scriptables")
    for _, d in ipairs(seats and seats:GetDescendants() or {}) do
        if d:IsA("ProximityPrompt") and d.Enabled and (d.ActionText == "Take Plate"
            or (d.ActionText == "Clean Plate" and d.Parent and d.Parent.Name == "DirtyPlateNode")) then
            list[#list + 1] = d
        end
    end
    if root then
        table.sort(list, function(a, b)
            return (posOf(a) - root.Position).Magnitude < (posOf(b) - root.Position).Magnitude
        end)
    end
    return list
end

-- dirty plates block seats: past this many (or with almost no free seat) cleaning jumps ahead of serving
local PLATE_LIMIT, MIN_FREE_SEATS = 3, 2
local function platesOverflowing()
    local plates = #platePrompts()
    if plates == 0 then return false end
    if plates >= PLATE_LIMIT then return true end
    local seats, free = 0, 0
    local sc = path("Scriptables")
    for _, d in ipairs(sc and sc:GetDescendants() or {}) do
        if d:IsA("Seat") then
            seats += 1
            local spot = d.Parent
            if d.Occupant == nil and not (spot and spot:FindFirstChild("DirtyPlateNode", true)) then free += 1 end
        end
    end
    return seats > 0 and free < MIN_FREE_SEATS -- no Seat instances found: rely on PLATE_LIMIT only
end

-- collect every dirty plate we can carry, then wash; with one plate out that is "clean as they come"
local carryFull = false
local function cleanStep()
    -- picked-up litter goes straight in a trash bin (it pays LitterBinReward)
    local char = plr.Character
    local litter = (char and char:FindFirstChild("Litter")) or plr.Backpack:FindFirstChild("Litter")
    local bin = litter and nearestTrash()
    if bin then
        local _, hum = hrp()
        if hum and litter.Parent ~= char then
            hum:EquipTool(litter)
            task.wait(0.2)
        end
        log({ ev = "clean", action = "Trash Litter" })
        return firePrompt(bin)
    end
    local plates = platePrompts()
    if #plates > 0 and plates[1].ActionText == "Clean Plate" then -- early days: clean in place, nothing to carry
        log({ ev = "clean", action = "Clean Plate (seat)", left = #plates })
        return firePrompt(plates[1])
    end
    if #plates > 0 and not carryFull and not canAdd() then carryFull = true end -- hands full: wash what we carry
    if #plates > 0 and not carryFull then
        log({ ev = "clean", action = "Take Plate", left = #plates })
        firePrompt(plates[1])
        if #platePrompts() >= #plates then -- the plate stayed: hands are full, go wash
            carryFull = true
            log({ ev = "clean", action = "carry_full" })
        end
        return true
    end
    local plate = heldDirtyPlate()
    local sink = findPrompt(path("Scriptables", "CleanPlate"))
    if plate and sink then
        local _, hum = hrp()
        if hum and plate.Parent ~= plr.Character then hum:EquipTool(plate) end
        log({ ev = "clean", action = "Clean Plate" })
        firePrompt(sink)
        -- the wash minigame opens a moment later; wait for it (or the plate to go) so the sink is not fired again
        local t0 = os.clock()
        while os.clock() - t0 < 3 and not minigameOpen() and plate.Parent and heldDirtyPlate() do task.wait(0.1) end
        carryFull = false
        return true
    end
    carryFull = false
    local p = findPrompt(workspace:FindFirstChild("CafeMesses"), function(x) return MESS_ACTIONS[x.ActionText] == true end)
    if p then
        log({ ev = "clean", action = p.ActionText })
        return firePrompt(p)
    end
    return false
end

-- ---------- upgrades ----------
local lastUpgradeAt = 0
-- Bonny's shop: each drawer's billboard shows the item it sells; buying = firing that drawer's BonnyShopPrompt
local function buyFromBonny(item, cash)
    local drawers = path("Scriptables", "BonnyDrawer")
    for _, drawer in ipairs(drawers and drawers:GetChildren() or {}) do
        local board = drawer:FindFirstChild("BonnyShopBillboard", true)
        local p = board and board:FindFirstChild(item) and findPrompt(drawer, function(x) return x.Name == "BonnyShopPrompt" end)
        if p then
            log({ ev = "buy", item = item, cash = cash })
            firePrompt(p)
            task.wait(0.5)
            return true
        end
    end
    return false
end

local BELLS_PRICE, TIP_JAR_PRICE = 300, 180
-- bought items land in the backpack as tools; activating one is the same as clicking with it (the game's
-- ToolController sends the right request for each item)
local USE_ITEMS = { ["Tip Jar"] = true, ["Bells"] = true }
local function useItemsStep()
    local char = plr.Character
    for _, bag in ipairs({ char, plr.Backpack }) do
        for _, t in ipairs(bag and bag:GetChildren() or {}) do
            if t:IsA("Tool") and USE_ITEMS[t.Name] then
                local _, hum = hrp()
                if hum and t.Parent ~= char then
                    hum:EquipTool(t)
                    task.wait(0.3)
                end
                log({ ev = "use_item", item = t.Name })
                t:Activate()
                task.wait(0.5)
                return true
            end
        end
    end
    return false
end

local function carrying(name)
    local char = plr.Character
    return (char and char:FindFirstChild(name)) or plr.Backpack:FindFirstChild(name)
end

local function upgradeStep()
    if useItemsStep() then return true end
    if os.clock() - lastUpgradeAt < 5 then return false end
    lastUpgradeAt = os.clock()
    local ok, sess = pcall(HttpService.JSONDecode, HttpService, RS:GetAttribute("CafeUpgrades") or "{}")
    if not ok then return false end
    local cash = RS:GetAttribute("CafeCash") or 0
    if not nimbleOwned() and cash >= 400 and os.clock() > (env.AnomalyNimbleRetryAt or 0) and buyFromBonny(NIMBLE, cash) then
        task.wait(1)
        if (RS:GetAttribute("CafeCash") or 0) <= cash - 400 then -- the purchase went through: perk is now on
            env.AnomalyNimbleOwned = true
            log({ ev = "nimble_owned" })
        else -- not charged (already owned, or shop refused): stop retrying for a while so upgrades still get bought
            env.AnomalyNimbleRetryAt = os.clock() + 120
            log({ ev = "nimble_not_charged" })
        end
        return true
    end
    -- Backpack (+1 slot, max 3 for the cafe): buy the moment Bonny offers it and it is affordable
    local bonusSlots = RS:GetAttribute("BonnyBackpackBonusSlots") or 0
    if bonusSlots < 3 and cash >= 320 and os.clock() > (env.AnomalyBackpackRetryAt or 0) and buyFromBonny("Backpack", cash) then
        task.wait(1)
        if (RS:GetAttribute("CafeCash") or 0) > cash - 320 then -- not charged: back off so other buys still happen
            env.AnomalyBackpackRetryAt = os.clock() + 120
            log({ ev = "backpack_not_charged" })
        end
        return true
    end
    local nextPrice = 0 -- cheapest money upgrade still to buy: kept in reserve before spending on Bells
    for _, id in ipairs(MONEY_UPGRADES) do
        local level = Upgrades.GetLevel(sess, id)
        local price = Upgrades.GetPrice(id, level)
        if price and not Upgrades.GetMissingRequirement(sess, id) then
            if cash >= price then
                local tv = path("Scriptables", "ScrappyTheTV")
                if tv then teleportNear(posOf(tv), 5) end
                log({ ev = "upgrade", id = id, level = level, price = price, cash = cash })
                fire("RequestUpgradePurchase", id)
                task.wait(0.5)
                return true
            end
            if nextPrice == 0 or price < nextPrice then nextPrice = price end
        end
    end
    -- leftover money (keeping the next upgrade's price in reserve): Tip Jar first, then Bells
    if cash >= TIP_JAR_PRICE + nextPrice and not carrying("Tip Jar") and os.clock() > (env.AnomalyTipJarRetryAt or 0) then
        if buyFromBonny("Tip Jar", cash) then -- more tips for the team; used right after by useItemsStep
            env.AnomalyTipJarRetryAt = os.clock() + 60 -- one per minute at most if the shop keeps offering it
            return true
        end
    end
    -- then Bells (10 Bells per $300)
    if cash >= BELLS_PRICE + nextPrice and buyFromBonny("Bells", cash) then return true end
    return false
end

-- ---------- minigames (perfect finish, same as anomaly_tasks.lua) ----------
local function tapGame(m)
    m._currentTry = 3
    m._multiplier = 2.5
    m._badCount = 0
    m:_finish()
end
-- delay before finishing = roughly the fastest a skilled player completes each one perfectly (try animations and
-- the 1s gap between tries included), so the server never sees a finish faster than a real run
local GAMES = {
    Coffee = { 2.2, 2.8, tapGame },
    Knife = { 2.2, 2.8, tapGame },
    Milkshake = { 2.5, 3.1, tapGame },
    CryoRepair = { 1.4, 1.8, function(m) m._goodHits, m._currentTry = 2, 2; m:_finish(true) end },
    PowerBreaker = { 1.8, 2.4, function(m) m._matches = 4; m:_finish(true) end },
    Croissant = { 2.8, 3.4, function(m) m:_finish(true) end },
    Pie = { 2.8, 3.4, function(m) m:_finish(true) end },
    CleanPlates = { 1.5, 2.0, function(m) m._cleanedGunk = m._totalGunk; m:_finish(true) end },
}
local mods, pending = {}, {}
local mgFolder = Client:WaitForChild("Controllers"):WaitForChild("CookingMinigameController")
for name in pairs(GAMES) do
    local ok, m = pcall(require, mgFolder:WaitForChild(name, 10))
    if ok and type(m) == "table" and type(m.IsPlaying) == "function" then mods[name] = m end
end
local mgConn = RunService.Heartbeat:Connect(function()
    if not on("Auto Minigames") then return end
    for name, m in pairs(mods) do
        if not pending[m] and m:IsPlaying() then
            pending[m] = true
            local g = GAMES[name]
            local wait = math.random() * (g[2] - g[1]) + g[1]
            if name == "CleanPlates" then wait = math.max(wait, (tonumber(m._cleanSeconds) or 0) + 0.2) end -- server wipe time
            task.delay(wait, function()
                if m:IsPlaying() and on("Auto Minigames") then
                    local ok, err = pcall(g[3], m)
                    log({ ev = ok and "minigame" or "minigame_error", game = name, err = not ok and tostring(err) or nil })
                end
                pending[m] = nil
            end)
        end
    end
end)

-- ---------- story & deliveries ----------
local dialogue
pcall(function() dialogue = require(Client.Controllers.DialogueController) end)
-- the game's own skip: first call finishes the typing, the next one advances the line
local skipConn = RunService.Heartbeat:Connect(function()
    if not on("Story & Deliveries") or not dialogue or not dialogue._canSkipLine then return end
    if os.clock() - (dialogue._lastSkipAt or 0) > 0.7 then pcall(dialogue._requestSkip, dialogue) end
end)

local STORY_PROMPTS = { BonnyDialoguePrompt = true } -- not BonnyCaseFilesPrompt: that is the optional case-file side quest
local storyUsedAt = {} -- prompt -> clock, so a prompt that stays enabled is not spammed
local function storyStep()
    local char = plr.Character
    local box = (char and char:FindFirstChild("Delivery Box")) or plr.Backpack:FindFirstChild("Delivery Box")
    if box then
        local markers = path("Scriptables", "Markers")
        local want = {}
        for _, v in pairs(box:GetAttributes()) do want[tostring(v)] = true end
        local spot, any
        for _, d in ipairs(markers and markers:GetDescendants() or {}) do
            if d:IsA("ProximityPrompt") and d.Enabled and d.ActionText == "Place Box" then
                any = any or d
                if want[d.Parent.Name] or (d.Parent.Parent and want[d.Parent.Parent.Name]) then spot = d end
            end
        end
        spot = spot or any
        if spot then
            local _, hum = hrp()
            if hum and box.Parent ~= char then
                hum:EquipTool(box)
                task.wait(0.2)
            end
            log({ ev = "delivery", action = "Place Box", at = spot.Parent.Name })
            return firePrompt(spot)
        end
    end
    for _, d in ipairs(workspace:GetDescendants()) do
        if d:IsA("ProximityPrompt") and d.Enabled then
            local story = STORY_PROMPTS[d.Name] and os.clock() - (storyUsedAt[d] or 0) > 20
            if d.ActionText == "Sign Delivery" or story then
                storyUsedAt[d] = os.clock()
                log({ ev = story and "story" or "delivery", action = d.ActionText, at = d.Parent and d.Parent.Name })
                return firePrompt(d)
            end
        end
    end
    return false
end

-- ---------- card draft (temporary: card event) ----------
-- best first. Curses: least harm to an autofarm (it ignores audio/vision/cameras and spots anomalies by attribute);
-- worst are fake customers, item theft and Scrappy tricks. Holy/Divine: most money or persistent Bells first.
local CARD_RANK = {
    Curse = { "Lalala", "LimitedVision", "DefectiveCameras", "Chameleon", "YourGreedSickensMe", "SavorEachBite",
        "GlassCannon", "Overworked", "DefectiveEquipment", "RushHourForever", "FortuneFavorsTheBold", "TipsDownTheDrain",
        "TooMuchGasoline", "SporeSpiral", "DipteraDupe", "AggressiveAnomalies", "Agitation", "Diplopia",
        "SpitefulThievery", "ScrappysCurse" },
    Normal = { "Paycheck", "CrankUpTheHeat", "Generosity", "NewfoundFame", "DeepClean", "BreakTime", "Bonk" },
    Divine = { "BoxOBells", "FloppyDisc", "Freebie", "PestControl", "Purification", "Hope", "DivineIntervention",
        "Temperance", "CableManagement" },
}
assert(CARD_RANK.Curse[1] == "Lalala" and CARD_RANK.Divine[1] == "BoxOBells", "card rank self-check")

-- Cursed event daily quests ("Survive 6 days with <curse>"): today's quests come from the shared config, seeded by
-- the event day; a curse a quest asks for beats the ranking above, even when it hurts the farm
local function questCards()
    local want = {}
    pcall(function()
        local Q = require(RS.Shared.Config.RegretevatorQuestConfig)
        if not Q.IsActive() then return end
        for _, q in ipairs(Q.GetDailyQuests(Q.GetDay())) do
            local id = string.match(q.Trigger or "", "^SurviveWithCurse(.+)$")
            if id then want[id] = q.Id end
        end
    end)
    return want
end

local function bestCardIndex(categoryId, cards)
    local quest = questCards()
    for i, c in ipairs(cards) do
        if quest[c.Id] then
            log({ ev = "card_quest", card = c.Id, quest = quest[c.Id] })
            return i
        end
    end
    local rank = CARD_RANK[categoryId] or {}
    local best, bestScore = 1, math.huge
    for i, c in ipairs(cards) do
        local score = table.find(rank, c.Id) or (#rank + 1) -- unknown cards rank last
        if score < bestScore then best, bestScore = i, score end
    end
    return best
end

local draftController, orbController
pcall(function() draftController = require(Client.Controllers.CardDraftController) end)
pcall(function() orbController = require(Client.Controllers.CardOrbController) end)
-- poll the game's own controllers: claim the card orb when it is shown (same as pressing its key), then vote in
-- the draft window once its intro is done. Polling also catches a draft that opened before the toggle went on.
local votedWindow, lastDraftPoll = nil, 0
local draftConn = RunService.Heartbeat:Connect(function()
    if not on("Card Draft") or os.clock() - lastDraftPoll < 0.5 then return end
    lastDraftPoll = os.clock()
    local w = draftController and draftController._window
    if w then
        if w.Ready and not w.Ended and not w.Voted and draftController._choice == nil and votedWindow ~= w then
            votedWindow = w
            local cards = {}
            for k, c in ipairs(w.Cards or {}) do cards[k] = c.Data or {} end
            local category = type(w.Payload) == "table" and w.Payload.CategoryId
            local i = bestCardIndex(category, cards)
            log({ ev = "card_pick", category = category, card = cards[i] and cards[i].Id, offered = #cards })
            pcall(draftController._vote, draftController, i)
        end
        return
    end
    local view = orbController and orbController._view
    if view and view.Shown and not view.Intro and os.clock() - (orbController._lastClaim or 0) > 3 then
        log({ ev = "card_claim" })
        pcall(orbController._claim, orbController)
    end
end)

-- ---------- scheduler ----------
local function step()
    if blocked() or minigameOpen() then return 0.5 end
    if not shiftActive() then
        if on("Story & Deliveries") and storyStep() then return 0.2 end
        if on("Clean Plates") and cleanStep() then return 0.2 end
        if on("Money Upgrades") and upgradeStep() then return 0.2 end
        -- never ring the bell over dirty plates (the game will not start the shift, and seats stay blocked)
        if on("Auto Start Shift") and RS:GetAttribute("CafeRunState") == "ShiftComplete"
            and #platePrompts() == 0 and not heldDirtyPlate() then
            local bell = findPrompt(path("Scriptables", "Bell"), function(x) return x.ActionText == "Start Next Shift" end)
            if bell then
                log({ ev = "start_shift", day = RS:GetAttribute("CafeDay") })
                firePrompt(bell)
                return 2
            end
        end
        return 0.5
    end
    if on("Fix Kitchen") and fixKitchen() then return 0.2 end -- kitchen anomalies outrank everything
    if on("Fix Kitchen") and trashStep() then return 0.2 end -- never serve or cook with infected food
    if on("Serve Customers") and comfortStep() then return 0.2 end -- scared customers leave fast in thunderstorms
    if on("Story & Deliveries") and storyStep() then return 0.2 end -- boxes restock the kitchen
    if on("Devour Anomalies") then
        for _, m in ipairs(devourTargets()) do
            if devour(m) then return 0.2 end
        end
    end
    -- all anomaly work (kitchen, infected food, devour) is above this line; cooking starts here
    -- a finished dish goes out the moment it is done: frees the inventory slot for the other orders in flight
    if (on("Serve Customers") or on("Auto Cook")) and deliverFood() then return 0.2 end
    if on("Auto Cook") and rescueGrills() then return 0.2 end -- before it burns and spawns Flamme
    if on("Auto Cook") and trashUnusedStep() then return 0.2 end -- free inventory for the orders in flight
    if on("Clean Plates") and (platesOverflowing() or heldDirtyPlate()) and cleanStep() then return 0.2 end -- seats first
    if on("Serve Customers") and serveStep() then return 0.2 end
    if on("Auto Cook") and cookStep() then return 0.2 end
    if on("Clean Plates") and cleanStep() then return 0.2 end
    if on("Money Upgrades") and upgradeStep() then return 0.2 end
    return 0.5
end

task.spawn(function()
    while alive do
        local delay = 0.5
        local ok, res = pcall(step)
        if not ok then log({ ev = "error", err = tostring(res) }) end
        delay = ok and res or 2
        task.wait(delay)
    end
end)

env.AnomalyFarmCleanup = function()
    alive = false
    idleConn:Disconnect()
    setInstant(false)
    mgConn:Disconnect()
    skipConn:Disconnect()
    draftConn:Disconnect()
    gui:Destroy()
    env.AnomalyFarmCleanup = nil
end

local loaded = {}
for n in pairs(mods) do loaded[#loaded + 1] = n end
log({ ev = "ready", minigames = loaded })
