-- ==========================
-- SERVICES & FAST LOCAL APIS
-- ==========================
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local TeleportService = game:GetService("TeleportService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local VirtualUser = game:GetService("VirtualUser")
local Lighting = game:GetService("Lighting")
local PathfindingService = game:GetService("PathfindingService")

local successVIM, VirtualInput = pcall(function()
    return game:GetService("VirtualInputManager")
end)
if not successVIM or not VirtualInput then
    VirtualInput = VirtualUser
end

local RAYCAST_DOWN = Vector3.new(0, -15, 0)

-- ==========================
-- PLAYER & CHARACTER STATE
-- ==========================
local plr = Players.LocalPlayer
while not plr do
    task.wait(0.1)
    plr = Players.LocalPlayer
end

local char
local root
local humanoid

local function resolveCharacter()
    if plr.Character and plr.Character.Parent then
        return plr.Character
    end
    local cowWorld = workspace:FindFirstChild("CowWorld")
    local dynamic = cowWorld and cowWorld:FindFirstChild("Dynamic")
    local playerCows = dynamic and dynamic:FindFirstChild("PlayerCows")
    local myCow = playerCows and playerCows:FindFirstChild(plr.Name)
    if myCow and myCow.Parent then
        return myCow
    end
    return plr.Character
end

local function resolveRoot(character)
    if not character then return nil end
    if character:IsA("BasePart") then return character end
    local hrp = character:FindFirstChild("HumanoidRootPart")
    if hrp and hrp:IsA("BasePart") then return hrp end
    if character.PrimaryPart and character.PrimaryPart:IsA("BasePart") then
        return character.PrimaryPart
    end
    for _, name in ipairs({"HumanoidRootPart", "RootPart", "Torso", "UpperTorso", "CowRoot", "Body", "Head"}) do
        local part = character:FindFirstChild(name)
        if part and part:IsA("BasePart") then return part end
    end
    local anyBasePart = character:FindFirstChildWhichIsA("BasePart")
    if anyBasePart then return anyBasePart end
    for _, desc in ipairs(character:GetDescendants()) do
        if desc:IsA("BasePart") then return desc end
    end
    return nil
end

local function resolveHumanoid(character)
    if not character then return nil end
    local hum = character:FindFirstChildOfClass("Humanoid") or character:FindFirstChild("Humanoid")
    if hum and hum:IsA("Humanoid") then return hum end
    return character:FindFirstChildWhichIsA("Humanoid")
end

local function getRootPos(targetRoot)
    local r = targetRoot or root
    if not r then
        local c = resolveCharacter()
        r = resolveRoot(c)
        if r then root = r end
    end
    if not r then return nil end
    if r:IsA("BasePart") then
        return r.Position
    elseif r:IsA("Model") then
        local prim = r.PrimaryPart
        if prim and prim:IsA("BasePart") then return prim.Position end
        local pivot = r:GetPivot()
        return pivot.Position
    end
    return nil
end

local function getRootCFrame(targetRoot)
    local r = targetRoot or root
    if not r then
        local c = resolveCharacter()
        r = resolveRoot(c)
        if r then root = r end
    end
    if not r then return nil end
    if r:IsA("BasePart") then
        return r.CFrame
    elseif r:IsA("Model") then
        local prim = r.PrimaryPart
        if prim and prim:IsA("BasePart") then return prim.CFrame end
        return r:GetPivot()
    end
    return nil
end

local function setRootCFrame(cf, targetRoot)
    local r = targetRoot or root
    if not r or not cf then return end
    if r:IsA("BasePart") then
        r.CFrame = cf
    elseif r:IsA("Model") then
        r:PivotTo(cf)
    end
end

char = resolveCharacter()
if not char or not char.Parent then
    char = plr.CharacterAdded:Wait()
end

root = resolveRoot(char)
if not root then
    local waited = char:WaitForChild("HumanoidRootPart", 2)
    if waited and waited:IsA("BasePart") then
        root = waited
    else
        root = resolveRoot(char)
    end
end

humanoid = resolveHumanoid(char)
if not humanoid then
    local waited = char:WaitForChild("Humanoid", 2)
    if waited and waited:IsA("Humanoid") then
        humanoid = waited
    end
end

local scriptConnections = {}
_G.CowHubConnections = scriptConnections

-- Hub-wide registry: every signal connection and background loop is tracked here so
-- one call (re-run teardown, Close button, Dailies stop) kills them all.
local hub = { conns = {}, threads = {} }
_G.CowHubKillAll = function() hub.killAll() end

function hub.track(conn)
    if conn then hub.conns[conn] = true end
    return conn
end

function hub.release(conn)
    if not conn then return end
    hub.conns[conn] = nil
    pcall(function() conn:Disconnect() end)
end

function hub.spawn(fn, ...)
    return task.spawn(function(...)
        local me = coroutine.running()
        hub.threads[me] = true
        fn(...)
        hub.threads[me] = nil
    end, ...)
end

function hub.killAll()
    for conn in pairs(hub.conns) do pcall(function() conn:Disconnect() end) end
    table.clear(hub.conns)
    local self = coroutine.running()
    for th in pairs(hub.threads) do
        if th ~= self then pcall(task.cancel, th) end
    end
    table.clear(hub.threads)
end

-- Pre-cached character baseparts for zero-allocation collision toggling
local charBaseParts = {}
local function updateCharBaseParts(character)
    table.clear(charBaseParts)
    if character then
        for _, part in ipairs(character:GetDescendants()) do
            if part:IsA("BasePart") then
                table.insert(charBaseParts, part)
            end
        end
    end
end
updateCharBaseParts(char)

-- Anti-AFK (Runs on Load)
do
    local idleConn = plr.Idled:Connect(function()
        VirtualUser:CaptureController()
        VirtualUser:ClickButton2(Vector2.zero)
    end)
    table.insert(scriptConnections, idleConn)
end

-- ==========================
-- REMOTES & GAME FOLDERS
-- ==========================
local cowGame = ReplicatedStorage:WaitForChild("CowGame")
local cowRemotes = cowGame:WaitForChild("Remotes")
local chompEvent = cowRemotes:WaitForChild("ChompRequest")
local fishingEvent = cowRemotes:FindFirstChild("FishingRequest") or cowRemotes:WaitForChild("FishingRequest", 5)
local skinAuction = cowGame:WaitForChild("SkinAuction")
local fishingSpotsFolder = workspace:FindFirstChild("Fishing Spots") or workspace:WaitForChild("Fishing Spots", 5)

-- Drain unhandled spam remotes to prevent 1024 engine queue exhaustion
task.spawn(function()
    local marketEv = cowRemotes:WaitForChild("PublicMarketChanged", 5)
    if marketEv and marketEv:IsA("RemoteEvent") then
        marketEv.OnClientEvent:Connect(function() end)
    end
end)

-- Pre-configured Raycast Parameters (Zero allocation per frame)
local raycastParams = RaycastParams.new()
raycastParams.FilterType = Enum.RaycastFilterType.Exclude
raycastParams.FilterDescendantsInstances = {char}

local wallRaycastParams = RaycastParams.new()
wallRaycastParams.FilterType = Enum.RaycastFilterType.Exclude

local ELEVATED_OFFSET = Vector3.new(0, 1.2, 0)
local LOW_OFFSET = Vector3.new(0, 0.6, 0)
local HIGH_OFFSET = Vector3.new(0, 2.0, 0)
local JUMP_OFFSET = Vector3.new(0, 3.8, 0)

-- The game targets grass in the CowVirtualGrass folder flagged CowClientGrassRenderer
-- (InputController:_findTarget); other folders with that name are not grazeable.
local function findGrassFolder()
    local first = nil
    for _, child in ipairs(workspace:GetChildren()) do
        if child.Name == "CowVirtualGrass" then
            if child:GetAttribute("CowClientGrassRenderer") == true then return child end
            first = first or child
        end
    end
    return first
end

-- Forward-declared: updateWallRaycastFilter and the CharacterAdded handler below use these before
-- their tables are built. Without this, Luau resolves them as (nil) globals.
local cache, dodge, aerial, rafting

local function updateWallRaycastFilter()
    local filter = {}
    if char then
        table.insert(filter, char)
    end
    local gFolder = (cache and cache.grassFolder) or findGrassFolder()
    if gFolder and gFolder.Parent then
        table.insert(filter, gFolder)
    end
    wallRaycastParams.FilterDescendantsInstances = filter
end
updateWallRaycastFilter()

local manatite
local mithril
local updateHeartbeatConnection

do
    local charConn = plr.CharacterAdded:Connect(function(newChar)
        char = newChar
        root = resolveRoot(newChar)
        if not root then
            task.spawn(function()
                local waited = newChar:WaitForChild("HumanoidRootPart", 2)
                if waited and waited:IsA("BasePart") then
                    root = waited
                else
                    root = resolveRoot(newChar)
                end
            end)
        end
        local function setupHumanoid(h)
            if not h then return end
            h.Died:Connect(function()
                if rafting and rafting.onSessionEnded and (rafting.isSailing or (rafting.status and rafting.status ~= "Idle")) then
                    rafting.onSessionEnded("Player died. Automated rafting stopped.")
                end
            end)
        end
        humanoid = resolveHumanoid(newChar)
        if humanoid then
            setupHumanoid(humanoid)
        else
            task.spawn(function()
                local waited = newChar:WaitForChild("Humanoid", 2)
                if waited and waited:IsA("Humanoid") then
                    humanoid = waited
                    setupHumanoid(humanoid)
                end
            end)
        end
        if rafting and rafting.onSessionEnded and (rafting.isSailing or (rafting.status and rafting.status ~= "Idle")) then
            rafting.onSessionEnded("Character respawned. Automated rafting stopped.")
        end
        raycastParams.FilterDescendantsInstances = {char}
        updateWallRaycastFilter()
        updateCharBaseParts(newChar)
        if dodge then
            dodge.isDodging = false
            dodge.isUnderground = false
            dodge.lastRecordedHearts = nil
            dodge.currentAttackingMob = nil
            dodge.preDodgePos = nil
            dodge.preDodgeCFrame = nil
            dodge.lastSurfaceCFrame = nil
            dodge.lastSurfacePos = nil
            dodge.undergroundCFrame = nil
            dodge.currentUndergroundRetreatOffset = nil
        end
        if aerial then
            aerial.active = false
            aerial.cframe = nil
            aerial.preCFrame = nil
            aerial.startTime = 0
        end
        if manatite then
            manatite.model = nil
            manatite.target = nil
            manatite.payload = nil
        end
        if mithril then
            mithril.model = nil
            mithril.orePart = nil
            mithril.payload = nil
        end
    end)
    table.insert(scriptConnections, charConn)
end

