-- Anomaly Cafe Infection Probe
-- Waits for a Fly kitchen anomaly, then for 90s snapshots every food item (tools held by any player,
-- counter food nodes, grills, machines, loose tools in workspace) every 2s and records attribute, name,
-- child and appearance changes. Goal: find how the server marks fly-infected food.
-- Output: anomalycafe/probes/infect_<unix>.txt (written when the fly appears and on every change after).

if not game:IsLoaded() then game.Loaded:Wait() end

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")

local env = getgenv and getgenv() or _G
env.AnomalyInfectProbeRun = (env.AnomalyInfectProbeRun or 0) + 1
local run = env.AnomalyInfectProbeRun

local DIR = "anomalycafe/probes"
if makefolder then
    for _, d in ipairs({ "anomalycafe", DIR }) do
        if not (isfolder and isfolder(d)) then pcall(makefolder, d) end
    end
end

local function flyActive()
    return string.find(tostring(RS:GetAttribute("CafeKitchenAnomalies") or ""), "Fly", 1, true) ~= nil
end

local function describe(inst)
    local parts = {}
    for k, v in pairs(inst:GetAttributes()) do parts[#parts + 1] = k .. "=" .. tostring(v) end
    table.sort(parts)
    local kids = {}
    for _, c in ipairs(inst:GetChildren()) do kids[#kids + 1] = c.Name .. ":" .. c.ClassName end
    table.sort(kids)
    local look = ""
    local part = inst:IsA("BasePart") and inst or inst:FindFirstChildWhichIsA("BasePart", true)
    if part then look = string.format(" color=%s mat=%s", tostring(part.Color), part.Material.Name) end
    return "{" .. table.concat(parts, ", ") .. "} kids[" .. table.concat(kids, ",") .. "]" .. look
end

local function foodItems()
    local items = {}
    for _, p in ipairs(Players:GetPlayers()) do
        for _, bag in ipairs({ p.Character, p:FindFirstChild("Backpack") }) do
            for _, t in ipairs(bag and bag:GetChildren() or {}) do
                if t:IsA("Tool") then items[p.Name .. "/" .. t.Name .. "#" .. tostring(t):sub(-6)] = t end
            end
        end
    end
    local sc = workspace:FindFirstChild("Scriptables")
    for _, name in ipairs({ "CounterFoodNode", "Grills", "Coffee_Maker", "MilkshakeMixer", "Blender", "Tea_Maker_Sanity" }) do
        local root = sc and sc:FindFirstChild(name)
        for _, d in ipairs(root and root:GetDescendants() or {}) do
            if d:IsA("Tool") or d:IsA("Model") or (d:IsA("BasePart") and next(d:GetAttributes())) then items[d:GetFullName()] = d end
        end
        if root then items[root:GetFullName()] = root end
    end
    for _, d in ipairs(workspace:GetChildren()) do
        if d:IsA("Tool") then items["ws/" .. d.Name] = d end
    end
    return items
end

local lines, path = {}, nil
local function flush()
    if path and writefile then pcall(writefile, path, table.concat(lines, "\n") .. "\n") end
end
local function add(s)
    lines[#lines + 1] = string.format("[%s] %s", os.date("%H:%M:%S"), s)
end

print("[InfectProbe] waiting for a Fly anomaly")
while env.AnomalyInfectProbeRun == run and not flyActive() do task.wait(1) end
if env.AnomalyInfectProbeRun ~= run then return end

path = DIR .. "/infect_" .. os.time() .. ".txt"
add("Fly active: " .. tostring(RS:GetAttribute("CafeKitchenAnomalies")))
local fly = workspace:FindFirstChild("FlyAnomalyServer")
if fly then add("FlyAnomalyServer " .. describe(fly)) end

local last = {}
for key, inst in pairs(foodItems()) do
    last[key] = describe(inst)
    add("BASE " .. key .. " " .. last[key])
end
flush()

local t0 = os.clock()
while env.AnomalyInfectProbeRun == run and os.clock() - t0 < 90 do
    task.wait(2)
    local changed = false
    local now = foodItems()
    for key, inst in pairs(now) do
        local d = describe(inst)
        if last[key] == nil then
            add("NEW  " .. key .. " " .. d)
            changed = true
        elseif last[key] ~= d then
            add("DIFF " .. key .. "\n      was " .. last[key] .. "\n      now " .. d)
            changed = true
        end
        last[key] = d
    end
    for key in pairs(last) do
        if not now[key] then
            add("GONE " .. key)
            last[key] = nil
            changed = true
        end
    end
    if fly and fly.Parent then
        local fd = "fly " .. describe(fly)
        if fd ~= last.__fly then add(fd); last.__fly = fd; changed = true end
    end
    if changed then flush() end
end
add("done; fly still active=" .. tostring(flyActive()))
flush()
print("[InfectProbe] done: " .. path)
