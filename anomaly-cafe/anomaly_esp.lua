-- Anomaly Cafe ESP
-- Customers with IsAnomaly=true: red highlight + label (bright pulse once revealed / attacking).
-- Special anomalies (names from SpecialAnomaliesConfig, e.g. Mishy, Glorp, EvilGlorp): purple highlight + label.
-- Re-run to rebuild; set getgenv().AnomalyESPStop = true to remove everything.

if not game:IsLoaded() then game.Loaded:Wait() end

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SHOW_NORMAL = false -- dim green outline on normal customers
local RED, HOT, PURPLE, GREEN = Color3.fromRGB(255, 70, 70), Color3.fromRGB(255, 0, 0), Color3.fromRGB(190, 90, 255), Color3.fromRGB(80, 200, 120)

local env = getgenv and getgenv() or _G
if env.AnomalyESPCleanup then pcall(env.AnomalyESPCleanup) end
env.AnomalyESPStop = false

local plr = Players.LocalPlayer
local okHui, hui = pcall(function() return gethui and gethui() end)
local root = Instance.new("Folder")
root.Name = "AnomalyESP"
root.Parent = (okHui and hui) or game:GetService("CoreGui")

local specialNames = {}
pcall(function()
    local cfg = require(ReplicatedStorage.Shared.Config.SpecialAnomaliesConfig)
    for key, v in pairs(cfg) do
        if type(v) == "table" and type(v.DisplayName) == "string" then specialNames[key] = v.DisplayName end
    end
end)

local tracked = {} -- model -> { hl, bb, text }
local function untrack(m)
    local t = tracked[m]
    if t then
        t.hl:Destroy()
        t.bb:Destroy()
        tracked[m] = nil
    end
end

local function track(m)
    if tracked[m] then return tracked[m] end
    local hl = Instance.new("Highlight")
    hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
    hl.FillTransparency = 0.6
    hl.Adornee = m
    hl.Parent = root
    local bb = Instance.new("BillboardGui")
    bb.AlwaysOnTop = true
    bb.Size = UDim2.fromOffset(200, 36)
    bb.StudsOffset = Vector3.new(0, 3.2, 0)
    bb.Adornee = m:FindFirstChild("Head") or m:FindFirstChild("HumanoidRootPart") or m.PrimaryPart or m:FindFirstChildWhichIsA("BasePart", true)
    bb.Parent = root
    local text = Instance.new("TextLabel")
    text.BackgroundTransparency = 1
    text.Size = UDim2.fromScale(1, 1)
    text.Font = Enum.Font.GothamBold
    text.TextSize = 13
    text.TextStrokeTransparency = 0.3
    text.TextColor3 = Color3.new(1, 1, 1)
    text.Parent = bb
    tracked[m] = { hl = hl, bb = bb, text = text }
    return tracked[m]
end

local function dist(m)
    local hrp = plr.Character and plr.Character:FindFirstChild("HumanoidRootPart")
    local ok, piv = pcall(m.GetPivot, m)
    return (hrp and ok) and (hrp.Position - piv.Position).Magnitude or 0
end

-- special anomaly clones can spawn anywhere in workspace
local specials = {}
local function considerSpecial(d)
    if d:IsA("Model") and specialNames[d.Name] and not d:FindFirstAncestor("Assets") then specials[d] = true end
end
for _, d in ipairs(workspace:GetDescendants()) do considerSpecial(d) end
local addConn = workspace.DescendantAdded:Connect(considerSpecial)

local acc = 0
local stepConn
stepConn = RunService.Heartbeat:Connect(function(dt)
    if env.AnomalyESPStop then return env.AnomalyESPCleanup() end
    acc += dt
    if acc < 0.2 then return end
    acc = 0
    local seen = {}
    local pulse = 0.35 + 0.3 * math.sin(os.clock() * 8)

    local folder = workspace:FindFirstChild("CafeCustomers")
    for _, m in ipairs(folder and folder:GetChildren() or {}) do
        if m:IsA("Model") then
            local anomaly = m:GetAttribute("IsAnomaly") == true
            if anomaly or SHOW_NORMAL then
                seen[m] = true
                local t = track(m)
                local revealed = m:GetAttribute("IsAnomalyRevealed") == true or (tonumber(m:GetAttribute("AnomalyAttackEndsAt")) or 0) > workspace:GetServerTimeNow()
                local c = not anomaly and GREEN or (revealed and HOT or RED)
                t.hl.FillColor, t.hl.OutlineColor = c, c
                t.hl.FillTransparency = revealed and pulse or (anomaly and 0.6 or 0.9)
                t.bb.Enabled = anomaly
                t.text.TextColor3 = c
                t.text.Text = string.format("%s%s\n%s  %dm", revealed and "!! " or "", tostring(m:GetAttribute("FullName") or m.Name),
                    tostring(m:GetAttribute("CafeCustomerState") or ""), dist(m))
            end
        end
    end

    for m in pairs(specials) do
        if m.Parent and m:IsDescendantOf(workspace) then
            seen[m] = true
            local t = track(m)
            t.hl.FillColor, t.hl.OutlineColor = PURPLE, PURPLE
            t.text.TextColor3 = PURPLE
            t.text.Text = string.format("%s\n%dm", specialNames[m.Name], dist(m))
        else
            specials[m] = nil
        end
    end

    for m in pairs(tracked) do
        if not seen[m] then untrack(m) end
    end
end)

env.AnomalyESPCleanup = function()
    stepConn:Disconnect()
    addConn:Disconnect()
    root:Destroy()
    table.clear(tracked)
    env.AnomalyESPCleanup = nil
end

print("[AnomalyESP] ready; specials:", table.concat((function()
    local n = {}
    for k in pairs(specialNames) do n[#n + 1] = k end
    return n
end)(), ", "))
