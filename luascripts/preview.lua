-- @file 00-boot.lua
-- Cow Hub [095727b] | Rayfield Gen2 Autofarm, Manatite Farm, Raycast Grass Chomper, Auto-Fishing & Alive-Only Priority Mob Aura, Field Raid Autofarm & Anvil Shift
-- Optimized for high framerates, zero-allocation math, memory safety, and executor stability.

if not game:IsLoaded() then
    game.Loaded:Wait()
end

-- 0. Prevent Hub Duplication on Rejoin
if _G.CowHubLoaded then
    -- The rafting autopilot keeps its own connections. Without this, the old copy keeps steering after a re-run,
    -- with no UI left to switch it off.
    if _G.CowHubRaftingCleanup then
        pcall(_G.CowHubRaftingCleanup)
        _G.CowHubRaftingCleanup = nil
    end
    -- Old copy may be holding the graze key (Natural mode) and buffering debug log lines
    if _G.CowHubChompCleanup then
        pcall(_G.CowHubChompCleanup)
        _G.CowHubChompCleanup = nil
    end
    pcall(function()
        -- gen2 library has no Destroy; the old window tears itself down via Unload
        if _G.CowHubWindow and _G.CowHubWindow.Unload then
            _G.CowHubWindow:Unload()
        elseif _G.CowHubRayfield and _G.CowHubRayfield.Destroy then
            _G.CowHubRayfield:Destroy()
        end
    end)
    if _G.CowHubConnections then
        for _, conn in ipairs(_G.CowHubConnections) do
            pcall(function() conn:Disconnect() end)
        end
    end
    -- Old Dailies hands its farms/voyage back before every tracked loop and connection dies
    if _G.CowHubDailies and _G.CowHubDailies.stop then pcall(_G.CowHubDailies.stop) end
    if _G.CowHubKillAll then
        pcall(_G.CowHubKillAll)
        _G.CowHubKillAll = nil
    end
    if _G.CowHubHeartbeat then
        pcall(function() _G.CowHubHeartbeat:Disconnect() end)
        _G.CowHubHeartbeat = nil
    end
    _G.CowHubDailiesToken = nil
    _G.CowHubBakeToken = nil
    _G.CowHubSmithToken = nil
    if _G.CowHubDailies then _G.CowHubDailies.enabled = false end
    if _G.CowHubBake then _G.CowHubBake.enabled = false end
    if _G.CowHubFieldRaid and _G.CowHubFieldRaid.smith then _G.CowHubFieldRaid.smith.enabled = false end
    _G.CowHubConnections = nil
    _G.CowHubRayfield = nil
    _G.CowHubWindow = nil
    task.wait(0.3)
end
_G.CowHubLoaded = true

-- 1. The Server-Hop Queue Hook
do
    local queueOnTeleport = queue_on_teleport or (syn and syn.queue_on_teleport) or (fluxus and fluxus.queue_on_teleport)
    if queueOnTeleport then
        pcall(function()
            queueOnTeleport([[
                task.wait(3)
                loadstring(game:HttpGet('https://raw.githubusercontent.com/SatoruTsukino/cowhub/refs/heads/main/luascripts/preview.lua'))()
            ]])
        end)
    end
end

-- 2. Build the Hub
local Rayfield = loadstring(game:HttpGet('https://sirius.menu/gen2'))()
_G.CowHubRayfield = Rayfield

-- Settings are kept per account: two accounts on one computer share the executor's folder. An account's first start
-- copies the old shared file, which stays as it is (cowhub.lua still uses it).
local accountConfig = "CowHubConfig_" .. game:GetService("Players").LocalPlayer.UserId
pcall(function()
    local folder = "Rayfield/Configurations/CowHub/"
    if not isfile(folder .. accountConfig .. ".rfld") and isfile(folder .. "CowHubConfig.rfld") then
        writefile(folder .. accountConfig .. ".rfld", readfile(folder .. "CowHubConfig.rfld"))
    end
end)

-- Seed merged controls' new flags from the old ones before Rayfield loads the config: only adds missing keys
do
    local path = "Rayfield/Configurations/CowHub/" .. accountConfig .. ".rfld"
    pcall(function()
        if not (isfile and readfile and writefile and isfile(path)) then return end
        local http = game:GetService("HttpService")
        local cfg = http:JSONDecode(readfile(path))
        if type(cfg) ~= "table" then return end
        local changed = false
        local function seed(flag, value)
            if cfg[flag] == nil and value ~= nil then cfg[flag], changed = value, true end
        end
        local function list(v) return type(v) == "table" and v or nil end
        -- Ore farm: Manatite and Mithril never run together
        local mith = cfg.Toggle_MithrilFarm == true and cfg.Toggle_ManatiteFarm ~= true
        local pre = mith and "Mithril" or "Manatite"
        if cfg.Toggle_ManatiteFarm ~= nil or cfg.Toggle_MithrilFarm ~= nil then
            seed("Toggle_OreFarm", cfg.Toggle_ManatiteFarm == true or cfg.Toggle_MithrilFarm == true)
            seed("Dropdown_OreType", { mith and "Mithril (Crystal Geode)" or "Manatite (Sea Maze)" })
        end
        local a, b = list(cfg.Dropdown_ManatiteOptions), list(cfg.Dropdown_MithrilOptions)
        if a or b then
            local union, seen = {}, {}
            for _, l in ipairs(a or {}) do if not seen[l] then seen[l] = true; table.insert(union, l) end end
            for _, l in ipairs(b or {}) do if not seen[l] then seen[l] = true; table.insert(union, l) end end
            if not a then table.insert(union, "Safe Crystal Retreat") end -- its default was on
            seed("Dropdown_OreOptions", union)
        end
        seed("Dropdown_OreOrder", list(cfg["Dropdown_" .. pre .. "Order"]))
        seed("Slider_OreDelay", cfg["Slider_" .. pre .. "Delay"])
        seed("Slider_OreHeight", cfg["Slider_" .. pre .. "Height"])
        -- Rafting: Natural Mode joined the safety options
        local safety = list(cfg.Dropdown_RaftSafetyOptions)
        if safety or cfg.Toggle_Rafting_NaturalMode ~= nil then
            local v = table.clone(safety or { "Auto-Recover", "Auto-Boost", "Auto-Evade", "Auto-Repair Beams" })
            if cfg.Toggle_Rafting_NaturalMode == true then table.insert(v, "Natural Mode (no teleports)") end
            seed("Dropdown_RaftSafety", v)
        end
        -- Debug logs
        if cfg.Toggle_ChompDebugLog ~= nil or cfg.Toggle_CaravanDebugLog ~= nil then
            local v = {}
            if cfg.Toggle_ChompDebugLog == true then table.insert(v, "Chomp Log") end
            if cfg.Toggle_CaravanDebugLog == true then table.insert(v, "Caravan Log") end
            seed("Dropdown_DebugLogs", v)
        end
        -- Toggle + slider pairs became one slider (0 = off)
        if cfg.Toggle_FPSCap ~= nil then
            seed("Slider_FPSCapOrOff", cfg.Toggle_FPSCap == true and (tonumber(cfg.Slider_FPSCap) or 60) or 0)
        end
        if cfg.Toggle_AFK_Rejoin ~= nil or cfg.Slider_AFK_Interval ~= nil then
            seed("Slider_AFKRejoin", cfg.Toggle_AFK_Rejoin == false and 0 or (tonumber(cfg.Slider_AFK_Interval) or 6))
        end
        -- Newer than the saved file: on until the user switches it off (came up off on an account that had never set it)
        seed("Toggle_AutopilotCrates", true)
        if changed then writefile(path, http:JSONEncode(cfg)) end
    end)
end

local Window = Rayfield:CreateWindow({
    Name = "Cow Hub [095727b]",
    Subtitle = "by Gemini & I",
    showIconOnly = true,
    theme = "frost",
    configuration = {
        autoSave = true,
        autoLoad = true,
        fileName = accountConfig,
        customFolder = "CowHub",
    },
    KeySystem = false
})
_G.CowHubWindow = Window

-- Tab bar order is creation order: make them all up front; each UI block below fills its own
local tabs = {}
for _, name in ipairs({ "Autopilot", "Farm", "Auction", "Rafting", "Raids", "Dailies", "Settings" }) do
    tabs[name] = Window:CreateTab({ Name = name, Icon = 4483362458 })
end

-- @file 01-ui-helpers.lua
-- ==========================
-- OPTION DROPDOWNS (one multi-select dropdown in place of a cluster of on/off toggles)
-- ==========================
-- Each option is { label, default, fn }: fn is the old toggle's callback. The dropdown remembers
-- which options are on, and on every change calls fn(true|false) only for options whose state
-- flipped, so each behaves exactly like the toggle it replaced. Defaults apply without calling fn,
-- as a toggle's CurrentValue did.
local ui = { optionDropdowns = {} }

function ui.optionDropdown(tab, name, flag, options)
    local state, labels, initial = {}, {}, {}
    for _, opt in ipairs(options) do
        state[opt.label] = opt.default == true
        table.insert(labels, opt.label)
        if opt.default == true then table.insert(initial, opt.label) end
    end
    local entry = { options = options, state = state }
    entry.handle = tab:CreateDropdown({
        Name = name,
        Options = labels,
        CurrentOption = initial,
        MultipleOptions = true,
        Flag = flag,
        Callback = function(selected)
            if type(selected) ~= "table" then selected = { selected } end
            local on = {}
            for _, label in ipairs(selected) do on[label] = true end
            for _, opt in ipairs(options) do
                local want = on[opt.label] == true
                if state[opt.label] ~= want then
                    state[opt.label] = want
                    opt.fn(want)
                end
            end
        end,
    })
    ui.optionDropdowns[flag] = entry
    return entry.handle
end

-- Turn one option of an option dropdown on or off, firing its callback (used by AFK resume).
function ui.setOption(flag, label, value)
    local entry = ui.optionDropdowns[flag]
    if not entry then return end
    local selected = {}
    for _, opt in ipairs(entry.options) do
        local on = entry.state[opt.label]
        if opt.label == label then on = value == true end
        if on then table.insert(selected, opt.label) end
    end
    pcall(function() entry.handle:Set(selected) end)
    -- Set normally fires the callback above; if it did not, apply the change here.
    value = value == true
    if entry.state[label] ~= nil and entry.state[label] ~= value then
        entry.state[label] = value
        for _, opt in ipairs(entry.options) do
            if opt.label == label then opt.fn(value) end
        end
    end
end

local function safeNotify(opts)
    if not Window or not opts then return end
    pcall(function()
        if Window.Notify then
            Window:Notify(opts)
        end
    end)
end

-- @file 02-core.lua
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

-- @file 03-state.lua
-- ==========================
-- ==========================
-- STATE TABLES (Grouped for Luau register optimization < 200 limit)
-- ==========================
local farm = {
    on = false,
    autoChomp = false,
    autoChompMobs = false,
    autoFish = false,
    anchorPos = nil,
    pattern = "Guided Zigzag (Nodes)",
    patternSpeed = 1.0,
    patternTimer = 0,
    nextRandomPos = nil,
    radius = 75,
    radiusSq = 75 * 75,
    mobAuraRadiusSq = 100, -- Hardcoded 10 studs squared (10 * 10) - server-enforced attack reach
    mobAuraDelay = 0.1,
    lastMoveTime = 0,
    currentTargetNode = nil,
    lastRaycastChompTime = 0, -- grass pacing lives in the chomp module (chomp.getInterval)
    chompOnlyWhileMoving = true,
    lastChompedMob = "",
    mobChompCooldown = 0,
    botCheckActive = false, -- Mirrors CowBotCheckActive / CowBotQuarantined; heartbeat halts while true
    castCooldown = 0,
    lastFishingSearchTime = 0,
    collisionDetection = true,
    lastStuckCheckPos = nil,
    lastStuckCheckTime = 0,
    stuckCounter = 0,
    isUnsticking = false,
    unstickTargetPos = nil,
    unstickEndTime = 0,
    currentNodeStartTime = 0,
    lastNodeSearchTime = 0,
    onlyMatureGrass = true,
    collectBait = false, -- walk over GrazingBaitFind drops while autofarming (Plan 1.8)
    baits = {},
    lastBaitScan = 0,
    baitTarget = nil,
    baitStart = 0,
    baitSkip = setmetatable({}, { __mode = "k" }),
}

-- Grass chomp module state (functions defined after spiderLogger / remotes; see CHOMP MODULE)
local chomp = {
    BASE = 0.7, MIN = 0.4, MAX_COOLDOWN = 3, MAX_MULT = 1.236,
    BLOCK_ATTRS = { "CowMoofCutscene", "CowCaptured", "CowStunned", "CatapultActive", "CowBotCheckActive", "CowBotQuarantined" },
    mode = "Remote",   -- "Remote" (script fires ChompRequest) | "Natural" (drives the game's own E graze)
    autoMax = true,
    manualDelay = 0.4,
    margin = 0.03,     -- adaptive safety margin over the server limit, tuned by GrazeResult
    serial = 0,
    pending = {},
    lastFire = 0,
    REACH = 8,         -- studs; game client targets <= Config.Grass.TargetDistance (9)
    CLOSE = 3,         -- studs; inside this the facing cone is ignored (game: 3.5)
    CONE_MARGIN = 10,  -- degrees trimmed off GrazeConeDegrees
    -- Value-scan tie-break: far side-on nodes (dist >= 5.75, dot < 0.5) rejected 20.5% vs ~4% elsewhere (Plan 1.12)
    RISK_DIST = 5.75,
    RISK_DOT = 0.5,
    -- InvalidActorState breaker: this many in a row pauses sends for IAS_PAUSE s (215-reject streak, chomp_1794256657)
    IAS_STREAK = 3,
    IAS_PAUSE = 2,
    iasStreak = 0,
    blockUntil = 0,
    skip = {},       -- nodeId -> os.clock() until which the node is not targeted
    rtt = 0.25,        -- EMA of GrazeResult round trip (s)
    target = { src = nil, dist = 0, dot = 1 },
    idleWhy = {},      -- per-tick tally of why nearby nodes failed chomp.canTarget
    debug = false,
    logBuf = {},
    logPath = nil,
    lastFlush = 0,
    lastIdleLog = 0,
    stats = { sent = 0, accepted = 0, rejected = 0, cooldownRejects = 0, reasons = {} },
    calories = { sessionGained = 0, startTime = 0, activeDuration = 0, lastTimestamp = 0, lastCalories = nil, ratePerHour = 0 },
    statConns = {},    -- golden probe: player attribute / leaderstats watchers (debug log only)
    natural = { held = false, lastTap = 0, lastEngage = 0, notGrazingSince = nil, rearmAt = 0, lastGrazing = nil, lastGameResult = 0, input = nil, engaged = false },
}

-- Caravan raid (Plan 1.3). Declared early: the heartbeat, chomp.fire and the store teleport
-- read caravan.active, the one gate that hands the character to the caravan farm
local caravan = {
    enabled = false,
    active = false,
    blocked = function() return "hub is still loading" end, -- the real check replaces this further down
}

-- After joining, dying or rebirthing the game needs a moment to set the cow up. Nothing may move it before that.
function caravan.loading()
    return plr:GetAttribute("CowClientReady") ~= true or plr:GetAttribute("CowClientWakeComplete") ~= true
end

-- Is there ground under pos on this client? Far-off places have none until they stream in, and a cow put
-- there falls out of the world. Asks the server for the area when there is none.
function caravan.groundAt(pos)
    local params = RaycastParams.new()
    params.FilterDescendantsInstances = { resolveCharacter() }
    params.RespectCanCollide = true
    params.IgnoreWater = true
    if workspace:Raycast(pos + Vector3.new(0, 1, 0), Vector3.new(0, -30, 0), params) then return true end
    if os.clock() - (caravan.streamAt or 0) > 2 then
        caravan.streamAt = os.clock()
        task.spawn(function() pcall(function() plr:RequestStreamAroundAsync(pos, 5) end) end)
    end
    return false
end

-- Autopilot (Plan 7.1). Declared early: while autopilot.active is set the barn trip owns the character
-- and the heartbeat farms, caravan, smith and dailies stand down
local autopilot = {
    enabled = false, running = false, active = false,
    savedCF = nil,           -- where the cow returns after the barn trip
    rebirth = true, upgrades = true, aura = true, dailies = true, lanterns = true, caravans = true, smith = true,
    crates = true,           -- open the crates and boxes it farms; off = collect them only
    filler = "Field Raid",   -- "Field Raid" | "River Rafting" | "Grazing" | "Keep Current"
    -- Below RAID_REBIRTHS there are no field raids: the cow grazes in Clearing 10 instead, and while it is
    -- rebirthing its way up (rush) nothing else gets a turn
    RAID_REBIRTHS = 10, noRaids = false, rush = false,
    CLEARING = "Clearing 10 Grazing", CLEARING_POS = Vector3.new(6321, 706, -175),
    UPGRADE_SHARE = 0.05,    -- the dearest upgrade worth buying, as a part of the rebirth cost (they reset with it)
    DAILIES = "daily queue", dailiesDue = false,
    raft = { retryAt = 0, fails = 0, done = 0, last = nil }, -- the River Rafting filler
    SETTINGS_FILE = "AutopilotSettings.json",
    saved = nil,             -- key -> { flag, label, value }: the user's settings, put back when Autopilot stops
    applied = {}, startedAt = 0,
    rebirthReady = false,
    owner = nil,             -- which farm has the cow, see autopilot.claim
    -- Resource goals: pick[id] = farm it, goal[id] = stop at this many in the inventory (0 = no limit)
    -- One cycle (every node once) between two raids, and only when Mithril has respawned
    mine = { running = false, due = false, pick = {}, goal = {}, status = "",
        on = { ore = true, wood = true, fish = true }, -- the Mining / Wood / Fishing toggles
        raided = true,       -- a raid was run since the last cycle
        mithrilAt = -math.huge, -- when Mithril is back
        restAt = -math.huge, -- the next cycle without raids in between
        RESPAWN = 425,       -- CavernConfig MithrilOre.RespawnSeconds 420
        RECHECK = 150,       -- nothing there: look again after this long
        LIMIT = 900,         -- one cycle never takes longer than this
        cut = nil, spent = 0 }, -- a cycle cut short by a caravan or a shift: the stage it was in, seconds used so far
    -- Replaces broken Mithril armor (before anything else) and a lost boat
    gear = { running = false, due = nil, retryAt = 0, note = nil, home = nil,
        ARMOR = "armor", CLAD = "pumpernickel cladding", BOAT = "new boat", LOGS = "wood for a boat",
        LADDER = { "MithrilCowArmor", "SteelCowArmor" }, -- strongest first; Steel until there is Mithril for the other
        armorId = nil, plan = nil,   -- what to make and wear next, and the crafts for it
        need = nil,                  -- ores still missing for the next armor: mined without being picked
        cladCost = {}, cladRetryAt = 0, -- loaves one coating takes, per armor, as the blacksmith quoted it
        WOOD = nil,                  -- what the next boat is built from: autopilot.boatWood
        boatRetryAt = 0,             -- a boat this account can't build yet mustn't cut the other farms short every two minutes
        SMITH_POS = Vector3.new(-344.8, 703.1, -252.2), -- counter of the raid camp's blacksmith
        STATIONS_POS = Vector3.new(-37, 2, -88), -- fire pit, forge and crafting trough of the Cow Caverns
        BOAT_LOGS = 10, STOCK = 30 }, -- fewer than a boat needs: chop up to this many
    -- Farm loops start while the script is still loading; the real lock functions replace these near the end
    holder = function() return nil end, nextUp = function() return nil end,
    claim = function() return true end, release = function() end,
    stopAt = 0,
    targetHours = 3,         -- a rebirth that takes longer than this is worth Spirit Lanterns
    status = "Idle", statusCard = nil,
    done = 0, fails = 0, MAX_FAILS = 3,
    rebirthRetryAt = 0, upgradeRetryAt = 0, auraRetryAt = 0,
    upgradesLeft = false, upgradeFails = 0, -- the rebirth waits for the upgrades, unless the game keeps refusing them
    lanternsBroken = false,
    RAID_MINUTES = 10,       -- raid length when the raid tab sets no limit
    SMITH_MARGIN = 90,       -- leave a raid this long before the Blacksmith stops taking the shift
    WAIT_SAMPLE = 1800,      -- seconds of income before a rebirth may be called too far off (several raids and what comes between)
    raidsOff = false,        -- no rebirth or upgrade to earn Calories for: resources instead of raids
    FARMS = "Resource Farming",
    RATE_FILE = "CowHub_AutopilotRate.json",
    lanternWait = false,     -- it is: the other farms go before the raids until more Spirit Lanterns turn up
    RATE_SAMPLE = 300,       -- seconds of income before the hourly rate is trusted (about four raids)
    rate = { gained = 0, seconds = 0, perHour = nil, lastHeld = nil, lastAt = nil },
    UPGRADE_BURST = 25,      -- purchases sent at once; the server takes 30 per second
    -- Spending order: grazing income first. All five maxed doubles the rebirth Calorie bonus
    -- Each one is maxed before the next gets a point; one that is still locked is passed over until it opens
    AURAS = {
        { id = "LuckyClover", branch = "Jackpot" },            -- golden grass: always maxed first
        { id = "Springhoof", branch = "SpringRich" },         -- grass grows back faster, richer patches
        { id = "Trailblazer", branch = "Adventurous" },       -- up to +100% Calories, from rebirth 10
        { id = "Scarecrow", branch = "EscapeArtist" },        -- more from hay, fewer hits taken
        { id = "BrilliantLeadership", branch = "TrailGuide" }, -- only helps a herd
    },
}

-- North River Field Raid + blacksmith anvil shift. Declared early: mob aura, isMobAlive, the background
-- mob cache and the grass chomp read it. Raid targets live in workspace.NorthRiverRaidView (client-built);
-- every raid bite uses the grass wire ChompRequest(NodeId, nil, serial). Remote: FieldRaidRequest.
local fieldraid = {
    auto = false,           -- Auto Field Raid (farm the run, bank, restart)
    suppliesOn = false,     -- use the one packed supply per run (FieldRaidRequest "UseSupply")
    -- FieldRaidLoadout.SupplyOrder; luck pots map to their duration (Greed 2x 180 s, Luck 1.5x 300 s)
    SUPPLY_ORDER = { "PotOfGreed", "PotOfLuck", "WindCharge", "HeartCanister", "ThermiteCharge", "SpareCladding" },
    LUCK_SECONDS = { PotOfGreed = 180, PotOfLuck = 300 },
    LUCK_LEVEL = 8,         -- fire a luck pot on reaching this field: covers the F9 tier-3 chest and the meadow gold chest
    charges = nil,          -- State.Loadout.Charges (1 = unused); only the packed supply is listed
    supplyRun = nil, supplyTries = 0, supplyAt = 0, luckUntil = nil,
    CHEST_LANE_X = -451.95, -- plot chests sit at this X relative to the Planting center (arena dump 2026-11-18: F1/F3/F5)
    killOgre = false,       -- hunt the Field Ogre in field 10
    OGRE_GIVEUP = 45,       -- seconds without an Ogre HP change before giving up the chase
    boss = { hp = 0, max = 0, pos = nil, seenHp = nil, seenAt = 0 },
    CAMP_POS = Vector3.new(-409, 706, -242), -- Field Raid sign-up counter (probes/menu.txt); gathering zone streams in later
    lastCampTp = 0,
    maxLevel = 10,          -- don't walk deeper than this field
    maxMinutes = 0,         -- max run time in minutes before heading to the River ferry (0 = off)
    START_WAIT = 8,         -- seconds a sent raid start may take to put the cow in the raid
    focus = "Grazing",      -- "Grazing": farm the max field forever | "Loot Runs": every chest to the last plot, bank, restart
                            -- | "XP Focus": field_raid_xp.lua Rush & Reset (blitz to F10, best XP/s targets, marginal exit)
    chestLevels = {},       -- field levels whose chest this run opened
    LAST_CHEST_LEVEL = 9,   -- Planting.ChestPlots are on fields 1,3,5,7,9
    -- Exit prompts relative to the run's Planting center: arenas are placed at different X per run
    GATE_REL = Vector3.new(-471.95, 5.25, 2056.05),   -- GateExit (Mill gate)
    FERRY_REL = Vector3.new(-462.95, 5.3, -2022.05),  -- RiverExit "Visit harvest meadow" (River ferry, field 10 far edge)
    exitVia = nil,          -- "ferry" (forward, end of field 10) | "gate" (Mill gate, back at the start)
    status = "Idle",
    statusCard = nil,
    run = nil, runStartedAt = 0, level = 0, bagCalories = 0,
    grazeRun = nil, leaving = false, chestBusy = false,
    lastTick = 0, lastScan = 0, lastWheatSeen = 0, lastStartTry = 0, startTries = 0, returnedAt = 0,
    mobs = {}, wheat = {}, chestPrompts = {}, chestTried = setmetatable({}, { __mode = "k" }), chestFires = setmetatable({}, { __mode = "k" }), lastPromptScan = 0,
    path = nil, pathTarget = nil, pathIndex = 0, pathAt = 0, pathBusy = false, lastMove = 0,
    -- GateExit ("Bank and leave") relative to the arena's FieldSoil (geometry dump FR987d2b...)
    MOB_RANGE = 9,          -- bite reach toward raid mobs (client TargetDistance 9)
    chestUntil = 0, sprinting = nil, sprintAt = 0,
    BACK_SLACK = 2,         -- forward-only: never aim more than this many studs back (+Z) of the cow
    chestToken = nil, chestOpenedAt = 0, chestClosed = false,
    dodgeAssist = false,    -- blink-dodge also while playing by hand (Auto Field Raid off)
    lastBlink = 0,
    hazards = {}, dodgeUntil = 0, stuckPos = nil, stuckAt = 0, nudgeUntil = 0, nudgeDir = 1,
    smith = {
        enabled = false, status = "Idle", statusCard = nil,
        state = nil, cycle = nil, score = nil, statusAt = 0, lastAsk = 0, lastStart = 0, lastClaim = 0,
        jobId = nil, returnCF = nil, token = nil, running = false,
        ANVIL_POS = Vector3.new(-315.82, 703.5, -227.96), -- AnvilCollider (BlacksmithSite.Anvil), streams out when far
    },
}

dodge = {
    auto = false,
    method = "Teleport Away (Surface)", -- "Underground", "Run Away (Surface)", "Teleport Away (Surface)"
    isDodging = false,
    isUnderground = false,
    currentAttackingMob = nil,
    preDodgePos = nil,
    preDodgeCFrame = nil,
    lastSurfaceCFrame = nil,
    lastSurfacePos = nil,
    undergroundCFrame = nil,
    undergroundDepth = 20,
    currentUndergroundRetreatOffset = nil,
    retreatDistance = 25,
    retreatAngle = 45,
    walkSpeed = 26,
    originalWalkSpeed = nil, -- only while "Run Away" has changed it
    detectionRadiusSq = 15 * 15,
    lingerDelay = 0.6,
    prioritizeMobsOverManatite = false,
    retreatOnThreat = true,
    manatiteThreatRadiusSq = 225, -- 15 studs squared (15 * 15) to detect spiders before they reach 10-stud attack reach
    lastWarningSeenTime = 0,
    lastTeleportDodgeDist = 0,
    notifyOnDodge = false,
    dodgeOnHeartsDecreased = true,
    lastRecordedHearts = nil,
    normalPlayerHearts = 0,
    lastRecordedArmor = nil,
    normalPlayerArmor = 0,
    lastDamageRetreatTime = 0,
    threatStartTime = 0,
    startTime = 0,
    BACK_LIMIT = 150,        -- studs; further away than this the cow isn't put back
    dryCFrame = nil,         -- where it last stood on dry ground
}

aerial = {
    active = false,
    startTime = 0,
    duration = 60,   -- seconds to hover before returning
    height = 200,    -- studs above current position
    cframe = nil,    -- position locked while hovering
    preCFrame = nil, -- original position to return to
    cooldown = 10,   -- minimum seconds between aerial retreats
    lastTime = 0,
}

cache = {
    nodeBlacklist = setmetatable({}, { __mode = "k" }),
    lastBlacklistCleanup = 0,
    nodeCleanNames = {},
    nodeIDs = setmetatable({}, { __mode = "k" }),
    mobPayloads = {},
    mobAttackOriginPart = setmetatable({}, { __mode = "kv" }),
    mobHumanoid = setmetatable({}, { __mode = "kv" }),
    mobWarning = setmetatable({}, { __mode = "kv" }),
    mobWarningCheckTime = setmetatable({}, { __mode = "kv" }),
    fishingSpotPos = setmetatable({}, { __mode = "k" }),
    grassFolder = findGrassFolder(),
    grassNodes = {},
    lastGrassTime = 0,
    fishingSpots = {},
    lastFishingSpotsTime = 0,
    cowWorldRef = workspace:FindFirstChild("CowWorld"),
    activeRipples = setmetatable({}, { __mode = "k" }),
    rippleConnections = {},
    ripplePos = setmetatable({}, { __mode = "kv" }),
    activeAuraMobs = {},
    mithrilCaveMobSet = setmetatable({}, { __mode = "k" }),
    spiderIdentifier = setmetatable({}, { __mode = "k" }),
    cachedMithrilCaveFolder = nil,
    solidObstacle = setmetatable({}, { __mode = "k" }),
    isEPressed = false,
    lastBackgroundTime = 0,
    isCachingBackground = false,
    lastSanitationTime = 0,
}
updateWallRaycastFilter()

-- Bounded GC search for a private game table. filtergc (key-filtered, no full heap copy) when the
-- executor has it, else one getgc(true) pass. Misses back off 5 s -> 120 s; a hit resets the backoff.
-- state: any table (keeps gcNextAt / gcDelay); keys: keys the target must have; check(t) -> truthy on match
local function gcFindTable(state, keys, check)
    local now = os.clock()
    if now < (state.gcNextAt or 0) then return nil end
    local found, searched = nil, false
    if type(filtergc) == "function" then
        local ok, list = pcall(filtergc, "table", { Keys = keys }, false)
        if ok and type(list) == "table" then
            searched = true
            for _, t in ipairs(list) do
                if type(t) == "table" and check(t) then found = t break end
            end
        end
    end
    if not searched and type(getgc) == "function" then
        local ok, objs = pcall(getgc, true)
        if ok and type(objs) == "table" then
            for _, t in ipairs(objs) do
                if type(t) == "table" and check(t) then found = t break end
            end
        end
        objs = nil
    end
    if found then
        state.gcDelay, state.gcNextAt = nil, 0
    else
        state.gcDelay = math.min((state.gcDelay or 2.5) * 2, 120)
        state.gcNextAt = now + state.gcDelay
    end
    return found
end

-- Cosmetic ownership shared by the Town Auction and Skin Auction: the game's live profile
-- (UIController.Store) + CosmeticConfig.IsOwned / GetOwnedCount, as the Closet uses
local cosmetics = {
    profileStore = nil,
    config = nil,
}

local function storeProfile(s)
    local ok, state = pcall(function() return s:GetState() end)
    if ok and type(state) == "table" and type(state.Profile) == "table" then return state.Profile end
    return nil
end

function cosmetics.getProfile()
    local store = cosmetics.profileStore
    if store then
        local ok, state = pcall(function() return store:GetState() end)
        if ok and type(state) == "table" and type(state.Profile) == "table" then return state.Profile end
        cosmetics.profileStore = nil
    end
    local owner = gcFindTable(cosmetics, { "Remotes", "Store" }, function(t)
        local s = rawget(t, "Store")
        return rawget(t, "Remotes") ~= nil and type(s) == "table" and storeProfile(s) ~= nil
    end)
    if not owner then return nil end
    cosmetics.controller = owner -- UIController
    cosmetics.profileStore = rawget(owner, "Store")
    return storeProfile(cosmetics.profileStore)
end

function cosmetics.getConfig()
    if cosmetics.config == nil then
        local ok, mod = pcall(function()
            return require(game:GetService("ReplicatedStorage").CowGame.Shared.CosmeticConfig)
        end)
        cosmetics.config = (ok and type(mod) == "table") and mod or false
    end
    return cosmetics.config or nil
end

-- true / false, or nil when unknown (no profile/config, not a cosmetic, or the lookup errored)
function cosmetics.isOwned(id)
    if type(id) ~= "string" or id == "" then return nil end
    local config = cosmetics.getConfig()
    if not config then return nil end
    local okDef, def = pcall(config.Get, id)
    if not okDef or not def then return nil end
    local profile = cosmetics.getProfile()
    if not profile then return nil end
    local ok, owned = pcall(config.IsOwned, id, profile)
    if not ok then return nil end
    return owned == true
end

local auction = {
    lotNames = {"Lot1", "Lot2", "Lot3", "Lot4"},
    previousSignatures = {},
    scannerRunning = false,
    connections = {},
    isChecking = false,
    cards = {},
    customBidAmounts = {},
    remote = nil,
    autoBidAll = false,
    autoBidActive = {
        Lot1 = false,
        Lot2 = false,
        Lot3 = false,
        Lot4 = false
    },
    maxAutoBidLimit = 0,
    autoBidUnowned = false,
    autoBidConnections = {},
    autoBidLoopRunning = true,
    lastAutoBidTime = {},
    isAutoBiddingLot = {},
}

local townAuction = {
    remote = nil,
    fitoutModel = nil,
    slots = {
        "Global1",
        "Global2",
        "Server2",
        "Server3",
        "BuyNow",
        "BuyNow2",
        "Player1",
        "Player2"
    },
    slotCategories = {
        Global1 = "Global Auction",
        Global2 = "Global Auction",
        Server2 = "Server Auction",
        Server3 = "Server Auction",
        BuyNow = "Buy Now Store",
        BuyNow2 = "Buy Now Store",
        Player1 = "Player Consignment",
        Player2 = "Player Consignment"
    },
    snapshot = nil,
    lastSnapshotTime = 0,
    snapshotTimestamp = 0,
    serverNow = 0,
    balance = 0,
    currency = "MooBucks",
    taxBasisPoints = 1000,
    deliveryHeld = 0,
    held = 0,
    lotsBySlot = {},
    ownedCopies = {},
    ownershipRedrawQueued = false,
    autoBidUnowned = false,
    cards = {},
    customBidAmounts = {},
    infoCard = nil,
    isFetching = false,
    autoRefresh = false,
    autoRefreshInterval = 5,
    connections = {},
    autoBidConnections = {},
    autoBidAll = false,
    autoBidActive = {
        Global1 = false,
        Global2 = false,
        Server2 = false,
        Server3 = false,
        BuyNow = false,
        BuyNow2 = false,
        Player1 = false,
        Player2 = false,
    },
    maxAutoBidLimit = 0,
    isAutoBiddingSlot = {},
    lastAutoBidTime = {},
    autoBidLoopRunning = true,
}

local fps = {
    capEnabled = false,
    currentCap = 60,
    rarityColors = {
        ["Common"] = 0xB0BEC5,
        ["Uncommon"] = 0x66BB6A,
        ["Rare"] = 0x42A5F5,
        ["Super Rare"] = 0xAB47BC,
        ["Mythic"] = 0xFF5252,
        ["Unique"] = 0xFFD700,
        ["Unrated"] = 0xFFFFFF,
        ["Default"] = 0x5865F2
    }
}
local HeartbeatConnection = nil

-- @file 04-map-optimizer.lua
-- ==========================
-- MAP & ASSET OPTIMIZER (Anti-Lag, Potato Mode & Streaming Watcher)
-- ==========================
local mapOptimizer = {
    enabled = false,
    autoCleanStreamed = true,
    removeTextures = true,
    disableShadows = true,
    disableParticles = true,
    optimizeTerrain = true,
    descendantConnection = nil,
}

-- Runs on every streamed instance (DescendantAdded): pcall a named function so no closure is allocated per call
local function optimizeOne(inst)
        if inst:IsA("BasePart") then
            if mapOptimizer.disableShadows then
                inst.CastShadow = false
            end
            if mapOptimizer.removeTextures then
                inst.Material = Enum.Material.SmoothPlastic
                inst.Reflectance = 0
            end
        elseif inst:IsA("Decal") or inst:IsA("Texture") then
            if mapOptimizer.removeTextures then
                inst.Transparency = 1
            end
        elseif inst:IsA("ParticleEmitter") or inst:IsA("Trail") or inst:IsA("Smoke") or inst:IsA("Fire") or inst:IsA("Sparkles") or inst:IsA("Beam") then
            if mapOptimizer.disableParticles then
                inst.Enabled = false
            end
        elseif inst:IsA("PointLight") or inst:IsA("SpotLight") or inst:IsA("SurfaceLight") then
            if mapOptimizer.disableShadows then
                inst.Shadows = false
            end
        elseif inst:IsA("PostEffect") then
            if mapOptimizer.disableParticles then
                inst.Enabled = false
            end
        elseif inst:IsA("Highlight") then
            if inst.Name ~= "ManatiteHighlight" and inst.Name ~= "MithrilHighlight" then
                inst.Enabled = false
            end
        end
end

function mapOptimizer.optimizeInstance(inst)
    if inst then pcall(optimizeOne, inst) end
end

function mapOptimizer.applyLighting()
    pcall(function()
        Lighting.GlobalShadows = false
        Lighting.FogEnd = 9e9
        for _, child in ipairs(Lighting:GetChildren()) do
            if child:IsA("PostEffect") then
                child.Enabled = false
            end
        end
    end)
    pcall(function()
        if settings and settings().Rendering then
            settings().Rendering.QualityLevel = 1
        end
    end)
end

function mapOptimizer.applyTerrain()
    pcall(function()
        local terrain = workspace:FindFirstChildOfClass("Terrain") or workspace.Terrain
        if terrain then
            terrain.WaterWaveSize = 0
            terrain.WaterWaveSpeed = 0
            terrain.WaterReflectance = 0
            if sethiddenproperty then
                pcall(function() sethiddenproperty(terrain, "Decoration", false) end)
            end
        end
    end)
end

function mapOptimizer.applyToWorld()
    mapOptimizer.applyLighting()
    mapOptimizer.applyTerrain()

    task.spawn(function()
        local descendants = workspace:GetDescendants()
        local batch = 350
        for i, inst in ipairs(descendants) do
            if not mapOptimizer.enabled then break end
            mapOptimizer.optimizeInstance(inst)
            if i % batch == 0 then
                task.wait()
            end
        end
    end)
end

function mapOptimizer.startStreamHook()
    if not mapOptimizer.descendantConnection then
        mapOptimizer.descendantConnection = workspace.DescendantAdded:Connect(function(inst)
            if mapOptimizer.enabled and mapOptimizer.autoCleanStreamed then
                mapOptimizer.optimizeInstance(inst)
            end
        end)
        table.insert(scriptConnections, mapOptimizer.descendantConnection)
    end
end

function mapOptimizer.stopStreamHook()
    if mapOptimizer.descendantConnection then
        pcall(function() mapOptimizer.descendantConnection:Disconnect() end)
        mapOptimizer.descendantConnection = nil
    end
end

manatite = {
    auto = false,
    delay = 0.1,
    heightOffset = 2.5,
    order = "Nearest Available", -- "Nearest Available", "Alphabetical (A-Z)", "Largest Crystal Yield"
    model = nil,
    target = nil,
    payload = nil,
    lastChompTime = 0,
    lastTeleportTime = 0,
    lastSearchTime = 0,
    lastFolderSearch = 0,
    startTime = 0,
    blacklist = setmetatable({}, { __mode = "k" }),
    lastBlacklistCleanup = 0,
    payloadCache = {},
    showESP = false,
    visuals = {},
    espConn = nil,
    cachedFolder = nil,
    cachedModels = {},
    lastCacheTime = 0,
    yieldAttributes = {
        "CrystalYield",
        "crystalYield",
        "Crystal_Yield",
        "crystal_yield",
        "Crystal Yield",
        "Yield",
        "yield",
        "Crystals",
        "crystals",
        "CrystalAmount",
        "crystalAmount",
        "CrystalCount",
        "crystalCount",
        "RemainingYield",
        "remainingYield",
        "YieldRemaining",
        "yieldRemaining",
    },
}

-- Mithril Farm & ESP State Table
mithril = {
    auto = false,
    delay = 0.1,
    heightOffset = 2.5,
    order = "Nearest Available", -- "Nearest Available", "Alphabetical (A-Z)"
    model = nil,
    orePart = nil,
    payload = nil,
    lastChompTime = 0,
    lastTeleportTime = 0,
    lastSearchTime = 0,
    lastFolderSearch = 0,
    startTime = 0,
    blacklist = setmetatable({}, { __mode = "k" }),
    lastBlacklistCleanup = 0,
    payloadCache = {},
    showESP = false,
    visuals = {},
    espConn = nil,
    cachedFolder = nil,
    cachedModels = {},
    lastCacheTime = 0,
}

local function stopCharacterVelocity()
    pcall(function()
        if root and root:IsA("BasePart") then
            root.AssemblyLinearVelocity = Vector3.zero
            root.AssemblyAngularVelocity = Vector3.zero
        end
    end)
    for _, part in ipairs(charBaseParts) do
        if part and part.Parent and part:IsA("BasePart") then
            pcall(function()
                part.AssemblyLinearVelocity = Vector3.zero
                part.AssemblyAngularVelocity = Vector3.zero
            end)
        end
    end
end

local isRewardDismissButton
do
    local function isGuiObjectTrulyVisible(obj)
        if not obj or not obj:IsA("GuiObject") then return false end
        if not obj.Visible then return false end

        local absSize = nil
        local absPos = nil
        pcall(function()
            absSize = obj.AbsoluteSize
            absPos = obj.AbsolutePosition
        end)
        if not absSize or not absPos then return false end
        if absSize.X < 4 or absSize.Y < 4 then return false end

        local cam = workspace.CurrentCamera
        local vp = cam and cam.ViewportSize
        if vp then
            if (absPos.X + absSize.X) <= 0 or absPos.X >= vp.X
                or (absPos.Y + absSize.Y) <= 0 or absPos.Y >= vp.Y then
                return false
            end
        end

        local cur = obj.Parent
        while cur and cur:IsA("GuiObject") do
            if not cur.Visible then return false end
            if cur:IsA("CanvasGroup") and cur.GroupTransparency >= 0.95 then
                return false
            end
            cur = cur.Parent
        end

        if cur and (cur:IsA("ScreenGui") or cur:IsA("BillboardGui") or cur:IsA("SurfaceGui")) then
            if not cur.Enabled then return false end
        end

        return true
    end

    hub.guiVisible = isGuiObjectTrulyVisible

    function isRewardDismissButton(desc)
        if not desc or not desc:IsA("GuiButton") then return false end
        if not isGuiObjectTrulyVisible(desc) then return false end

        local name = desc.Name:lower()
        local text = (desc:IsA("TextButton") and desc.Text:lower()) or ""
        local attrLabel = desc:GetAttribute("AccessibilityLabel")
        local label = (typeof(attrLabel) == "string" and attrLabel:lower()) or ""

        -- Explicit Reject: Never click buttons that equip / wear items
        if name:find("wear") or name:find("equip")
            or text:find("wear") or text:find("equip") or text:find("try on") or text:find("put on")
            or label:find("wear") or label:find("equip") then
            return false
        end

        -- Match safe dismiss / close / accept buttons
        local isDismiss = false
        if name == "secondary" or name == "keepraiding" or name == "notnow"
            or name:find("close") or name:find("done") or name:find("claim") or name:find("accept")
            or name:find("okay") or name == "ok" or name:find("dismiss") or name:find("cancel") then
            isDismiss = true
        elseif name == "primary" then
            -- Primary button is ONLY safe if it does not wear items (e.g. "Done", "Open another", "Claim", "Accept", "OK", "Continue")
            if text == "done" or text:find("done") or text:find("claim") or text:find("accept") or text:find("okay") or text == "ok" or text:find("open another") or text:find("continue") then
                isDismiss = true
            elseif text == "" and (label:find("done") or label:find("claim") or label:find("close") or label:find("accept")) then
                isDismiss = true
            end
        elseif text == "done" or text:find("done") or text:find("close") or text:find("claim") or text:find("accept") or text:find("okay") or text == "ok" or text:find("not now") or text:find("keep raiding") or text:find("keep knocking") or text:find("thank you") or text:find("sweet") or text:find("treat") or text:find("great") then
            isDismiss = true
        elseif label:find("done") or label:find("close") or label:find("claim") or label:find("accept") or label:find("okay") or label:find("not now") or label:find("keep raiding") then
            isDismiss = true
        end

        return isDismiss
    end
end

local function activateGuiButton(desc, vi)
    if not desc then return false end
    local activated = false
    pcall(function()
        if firesignal then
            pcall(function() firesignal(desc.Activated) end)
            pcall(function() firesignal(desc.MouseButton1Click) end)
            activated = true
        end
        if getconnections then
            pcall(function()
                for _, c in ipairs(getconnections(desc.Activated)) do
                    if c.Function then pcall(c.Function); activated = true end
                end
                for _, c in ipairs(getconnections(desc.MouseButton1Click)) do
                    if c.Function then pcall(c.Function); activated = true end
                end
            end)
        end
        if vi and vi.SendMouseButtonEvent then
            pcall(function()
                local abs = desc.AbsolutePosition + (desc.AbsoluteSize * 0.5)
                vi:SendMouseButtonEvent(abs.X, abs.Y, 0, true, game, 1)
                task.wait(0.04)
                vi:SendMouseButtonEvent(abs.X, abs.Y, 0, false, game, 1)
                activated = true
            end)
        end
    end)
    return activated
end

-- Visual ESP State Tables
local penESP = {
    show = false,
    visualizer = nil,
}

local chestESP = {
    show = false,
    visuals = {},
    pending = {}, -- chests seen before their parts streamed in; retried on the 2s scan
    highlight = nil,
    billboard = nil,
    espConn = nil,
    childAddedConn = nil,
    childRemovedConn = nil,
    descendantAddedConn = nil,
    descendantRemovingConn = nil,
}

-- Node Pathfinding & Memoization

-- Chomp & Aura Cooldowns

-- Background Caching & Auto-Fishing Variables

-- Mob Attack Dodge Variables (Run Away & Surface Retreat)

-- Aerial Retreat Variables (Low-Health Emergency Retreat)

-- Scanner & File System Variables
local httpRequest = (request or http_request or (http and http.request) or (syn and syn.request))

-- FPS Variables


-- @file 05-files-settings.lua
-- ==========================
-- FILE SAVING SYSTEM
-- ==========================
local COWHUB_DIR = "cowhub"
local resolveCowHubPath
do
    local resolvedPaths = {}

    function resolveCowHubPath(fileName, subFolder)
        local cacheKey = (subFolder and (subFolder .. "/") or "") .. fileName
        if resolvedPaths[cacheKey] then
            return resolvedPaths[cacheKey]
        end

        local targetDir = COWHUB_DIR
        if makefolder then
            if isfolder then
                if not isfolder(COWHUB_DIR) then
                    pcall(makefolder, COWHUB_DIR)
                end
            else
                pcall(makefolder, COWHUB_DIR)
            end
        end

        if subFolder then
            targetDir = COWHUB_DIR .. "/" .. subFolder
            if makefolder then
                if isfolder then
                    if not isfolder(targetDir) then
                        pcall(makefolder, targetDir)
                    end
                else
                    pcall(makefolder, targetDir)
                end
            end
        end

        local hasFolder = false
        if isfolder then
            hasFolder = isfolder(targetDir)
        elseif makefolder then
            hasFolder = true
        end

        if not hasFolder then
            resolvedPaths[cacheKey] = fileName
            return fileName
        end

        local folderPath = targetDir .. "/" .. fileName

        -- Migrate legacy files into new directory if present
        local legacyPaths = { fileName }
        if subFolder then
            table.insert(legacyPaths, COWHUB_DIR .. "/" .. fileName)
        end

        for _, oldPath in ipairs(legacyPaths) do
            if isfile and isfile(oldPath) and (not isfile(folderPath)) then
                if readfile and writefile then
                    local ok, content = pcall(readfile, oldPath)
                    if ok and content then
                        pcall(writefile, folderPath, content)
                        local deleteFn = delfile or deletefile
                        if deleteFn then pcall(deleteFn, oldPath) end
                    end
                end
            end
        end

        resolvedPaths[cacheKey] = folderPath
        return folderPath
    end
end

-- A state file of this account only. `fresh`: don't start from the shared one of earlier versions
function hub.accountPath(fileName, fresh)
    local own = resolveCowHubPath((string.gsub(fileName, "%.json$", "_" .. game:GetService("Players").LocalPlayer.UserId .. ".json")))
    if not fresh then
        pcall(function()
            local shared = resolveCowHubPath(fileName)
            if not isfile(own) and isfile(shared) then writefile(own, readfile(shared)) end
        end)
    end
    return own
end

local saveWebhook, WEBHOOK_URL
do
    local configFileName = resolveCowHubPath("CowScannerWebhook.txt")

    local function loadWebhook()
        if isfile and readfile and isfile(configFileName) then
            local success, result = pcall(function() return readfile(configFileName) end)
            if success and result then return result end
        end
        return ""
    end

    function saveWebhook(url)
        if writefile then
            pcall(function() writefile(configFileName, url) end)
        end
    end

    WEBHOOK_URL = loadWebhook()
end

-- ==========================
-- PERSISTENT SETTINGS (CowHub_Settings.json)
-- ==========================
local speedToOption = {
    [0.4] = "Very Slow (0.4x)",
    [0.6] = "Slow (0.6x)",
    [1.0] = "Normal (1.0x)",
    [1.6] = "Fast (1.6x)",
}

local optionToSpeed = {
    ["Very Slow (0.4x)"] = 0.4,
    ["Slow (0.6x)"] = 0.6,
    ["Normal (1.0x)"] = 1.0,
    ["Fast (1.6x)"] = 1.6,
}

local settings = {
    fileName = hub.accountPath("CowHub_Settings.json"),
    data = {},
}

function settings.load()
    if not (isfile and readfile and isfile(settings.fileName)) then
        return
    end
    local success, content = pcall(function()
        return readfile(settings.fileName)
    end)
    if not success or not content or content == "" then
        return
    end
    local decodeSuccess, decoded = pcall(function()
        return HttpService:JSONDecode(content)
    end)
    if decodeSuccess and type(decoded) == "table" then
        settings.data = decoded

        if decoded.WalkingSpeed then
            local spd = tonumber(decoded.WalkingSpeed)
            if spd and speedToOption[spd] then
                farm.patternSpeed = spd
            end
        elseif decoded.WalkingSpeedOption then
            local spd = optionToSpeed[decoded.WalkingSpeedOption]
            if spd then
                farm.patternSpeed = spd
            end
        end

        if decoded.RetreatWalkSpeed then
            local rSpd = tonumber(decoded.RetreatWalkSpeed)
            if rSpd and rSpd >= 16 and rSpd <= 50 then
                dodge.walkSpeed = rSpd
            end
        end
    end
end

function settings.save()
    if not writefile then return end
    settings.data.WalkingSpeed = farm.patternSpeed
    settings.data.WalkingSpeedOption = speedToOption[farm.patternSpeed] or "Normal (1.0x)"
    settings.data.RetreatWalkSpeed = dodge.walkSpeed
    pcall(function()
        local encoded = HttpService:JSONEncode(settings.data)
        writefile(settings.fileName, encoded)
    end)
end

settings.load()

-- @file 06-relog.lua
-- ==========================
-- 6-HOUR AFK AUTO-REJOIN & STATE PERSISTENCE SYSTEM
-- ==========================
local afkRelog = {
    enabled = true,
    interval = 6 * 3600, -- 6 hours = 21,600 seconds
    sessionStartTime = os.time(),
    targetRejoinTime = os.time() + (6 * 3600),
    isRejoining = false,
    fileName = hub.accountPath("CowHub_SessionPersistence.json", true),
    timerThread = nil,
    statusCard = nil,
    lastLoggedPos = nil,
    resumedSession = false,
}

function afkRelog.saveState()
    -- Flush Rayfield Gen2 window configuration to disk
    if Window and Window.Save then
        pcall(function() Window:Save() end)
    end

    if not root or not char then return false end
    -- Mid caravan raid: save where the raid started, not the convoy
    -- Mid barn trip: the farm spot. In a field raid: the camp, as the arena doesn't exist after a rejoin
    local inRaid = plr:GetAttribute("CowFieldRaidId") or plr:GetAttribute("CowFieldRaidRewardRoom")
    local raidCF = (caravan.active and caravan.savedCF) or (autopilot.active and autopilot.savedCF)
        or (inRaid and CFrame.new(fieldraid.CAMP_POS + Vector3.new(0, 4, 0))) or nil
    local pos = raidCF and raidCF.Position or getRootPos(root)
    if not pos then return false end
    local rootCF = raidCF or getRootCFrame(root)
    local cfComponents = rootCF and { rootCF:GetComponents() } or { pos.X, pos.Y, pos.Z, 1, 0, 0, 0, 1, 0, 0, 0, 1 }
    afkRelog.lastLoggedPos = pos

    local stateData = {
        Timestamp = os.time(),
        PlaceId = game.PlaceId,
        JobId = game.JobId,
        Position = { X = pos.X, Y = pos.Y, Z = pos.Z },
        CFrameComponents = cfComponents,
        Farm = {
            On = farm.on == true,
            AutoChomp = farm.autoChomp == true,
            AutoChompMobs = farm.autoChompMobs == true,
            AutoFish = farm.autoFish == true,
            AnchorPos = farm.anchorPos and { X = farm.anchorPos.X, Y = farm.anchorPos.Y, Z = farm.anchorPos.Z } or nil,
            Radius = farm.radius or 75,
            Pattern = farm.pattern or "Guided Zigzag (Nodes)",
            PatternSpeed = farm.patternSpeed or 1.0,
            ChompMode = chomp.mode,
            ChompAutoMax = chomp.autoMax,
            ChompManualDelay = chomp.manualDelay,
            OnlyMatureGrass = farm.onlyMatureGrass ~= false,
            ChompOnlyWhileMoving = farm.chompOnlyWhileMoving ~= false,
        },
        Dodge = {
            Auto = dodge.auto == true,
            Method = dodge.method or "Teleport Away (Surface)",
            WalkSpeed = dodge.walkSpeed or 26,
        },
        Manatite = {
            Auto = (manatite and manatite.auto) == true,
        },
        Mithril = {
            Auto = (mithril and mithril.auto) == true,
        },
        TownAuction = {
            AutoBidAll = townAuction and townAuction.autoBidAll == true,
            AutoBidUnowned = townAuction and townAuction.autoBidUnowned == true,
            AutoBidActive = townAuction and townAuction.autoBidActive or {},
            MaxAutoBidLimit = townAuction and townAuction.maxAutoBidLimit or 0,
        },
        Auction = {
            AutoBidUnowned = auction and auction.autoBidUnowned == true,
        },
    }

    if writefile then
        local success, encoded = pcall(function()
            return HttpService:JSONEncode(stateData)
        end)
        if success and encoded then
            local writeSuccess = pcall(function()
                writefile(afkRelog.fileName, encoded)
            end)
            return writeSuccess
        end
    end
    return false
end

function afkRelog.triggerRejoin()
    if afkRelog.isRejoining then return end
    afkRelog.isRejoining = true

    -- 1. Log coordinates & save full persistence state
    local saved = afkRelog.saveState()

    -- 2. Notify player
    safeNotify({
        Title = "6-Hour Auto-Rejoin",
        Content = "AFK timer elapsed! Coordinates logged. Rejoining now...",
        Duration = 6,
        Image = 4483362458,
    })

    -- 3. Hook queue_on_teleport so cowhub auto-executes on reconnect
    local qot = queue_on_teleport or (syn and syn.queue_on_teleport) or (fluxus and fluxus.queue_on_teleport)
    if qot then
        pcall(function()
            qot([[
                task.wait(3)
                loadstring(game:HttpGet('https://raw.githubusercontent.com/SatoruTsukino/cowhub/refs/heads/main/luascripts/preview.lua'))()
            ]])
        end)
    end

    task.wait(1.5)

    -- 4. Execute Teleport to rejoin
    pcall(function()
        if #Players:GetPlayers() <= 1 or not game.JobId or game.JobId == "" then
            TeleportService:Teleport(game.PlaceId, plr)
        else
            -- Try rejoining same server instance first
            local success = pcall(function()
                TeleportService:TeleportToPlaceInstance(game.PlaceId, game.JobId, plr)
            end)
            if not success then
                TeleportService:Teleport(game.PlaceId, plr)
            end
        end
    end)

    -- Fallback repeat if first teleport attempt stalled
    task.delay(10, function()
        pcall(function()
            TeleportService:Teleport(game.PlaceId, plr)
        end)
    end)
end

function afkRelog.checkAndResumeState()
    if not (isfile and readfile and isfile(afkRelog.fileName)) then
        return
    end

    local success, content = pcall(function()
        return readfile(afkRelog.fileName)
    end)
    if not success or not content or content == "" then
        return
    end

    local decodeSuccess, data = pcall(function()
        return HttpService:JSONDecode(content)
    end)
    if not decodeSuccess or type(data) ~= "table" then
        return
    end

    -- Check if state file was written recently (within 30 minutes)
    local age = os.time() - (data.Timestamp or 0)
    if age > 1800 or age < 0 then
        local deleteFn = delfile or deletefile
        if deleteFn then pcall(function() deleteFn(afkRelog.fileName) end) end
        return
    end

    -- Clean up persistence file so it only triggers once
    local deleteFn = delfile or deletefile
    if deleteFn then
        pcall(function() deleteFn(afkRelog.fileName) end)
    end

    afkRelog.resumedSession = true

    -- Asynchronously wait for game & player to be fully ready before restoring
    task.spawn(function()
        local readyStart = os.clock()
        while (not root or not char or not humanoid or humanoid.Health <= 0) and (os.clock() - readyStart < 20) do
            task.wait(0.5)
        end

        task.wait(2.5) -- Allow geometry / map streaming to stabilize

        -- 1. Restore position & CFrame
        if data.CFrameComponents and #data.CFrameComponents == 12 then
            pcall(function()
                local restoredCF = CFrame.new(table.unpack(data.CFrameComponents))
                char:PivotTo(restoredCF)
                root.CFrame = restoredCF
                if stopCharacterVelocity then stopCharacterVelocity() end
            end)
        elseif data.Position then
            pcall(function()
                local restoredPos = Vector3.new(data.Position.X, data.Position.Y, data.Position.Z)
                char:PivotTo(CFrame.new(restoredPos))
                root.CFrame = CFrame.new(restoredPos)
                if stopCharacterVelocity then stopCharacterVelocity() end
            end)
        end

        task.wait(1.0)

        -- 2. Restore Farming & Feature States and Sync Rayfield Gen2 UI Elements
        local f = data.Farm or {}
        if f.AnchorPos then
            farm.anchorPos = Vector3.new(f.AnchorPos.X, f.AnchorPos.Y, f.AnchorPos.Z)
        elseif root then
            farm.anchorPos = getRootPos(root)
        end

        if f.Radius then
            farm.radius = f.Radius
            farm.radiusSq = f.Radius * f.Radius
            pcall(function() Window:Set("Slider_Radius", f.Radius) end)
        end
        if f.Pattern then
            farm.pattern = f.Pattern
            pcall(function() Window:Set("Dropdown_Pattern", f.Pattern) end)
        end
        if f.PatternSpeed then
            farm.patternSpeed = f.PatternSpeed
            local opt = speedToOption[f.PatternSpeed]
            if opt then
                pcall(function() Window:Set("Dropdown_Speed", { opt }) end)
            end
            settings.save()
        end
        -- Chomp module (legacy GrassChompDelay maps to manual delay, floored at the server minimum)
        chomp.mode = (f.ChompMode == "Natural") and "Natural" or "Remote"
        pcall(function() Window:Set("Dropdown_ChompMode", { chomp.mode == "Natural" and "Natural (E Key)" or "Remote (Auto Max)" }) end)
        if f.ChompAutoMax ~= nil then
            chomp.autoMax = f.ChompAutoMax == true
            ui.setOption("Dropdown_ChompOptions", "Auto Max Speed", chomp.autoMax)
        end
        local manual = tonumber(f.ChompManualDelay) or tonumber(f.GrassChompDelay)
        if manual then
            chomp.manualDelay = math.max(chomp.MIN, manual)
        end
        if f.OnlyMatureGrass ~= nil then
            farm.onlyMatureGrass = f.OnlyMatureGrass
            ui.setOption("Dropdown_ChompOptions", "Mature Grass Only", f.OnlyMatureGrass)
        end
        if f.ChompOnlyWhileMoving ~= nil then
            farm.chompOnlyWhileMoving = f.ChompOnlyWhileMoving
            ui.setOption("Dropdown_ChompOptions", "Only While Moving", f.ChompOnlyWhileMoving)
        end

        if f.AutoChomp then
            farm.autoChomp = true
            pcall(function() Window:Set("Toggle_Chomp", true) end)
        end
        if f.AutoChompMobs then
            farm.autoChompMobs = true
            pcall(function() Window:Set("Toggle_MobAura", true) end)
        end
        if f.AutoFish then
            farm.autoFish = true
            cache.initRippleTracking()
            pcall(function() Window:Set("Toggle_Fish", true) end)
        end

        if data.Dodge then
            if data.Dodge.Auto then
                dodge.auto = true
                pcall(function() Window:Set("Toggle_AutoDodge", true) end)
            end
            if data.Dodge.Method then
                dodge.method = data.Dodge.Method
                pcall(function() Window:Set("Dropdown_DodgeMethod", data.Dodge.Method) end)
            end
            if data.Dodge.WalkSpeed then
                dodge.walkSpeed = data.Dodge.WalkSpeed
                pcall(function() Window:Set("Slider_DodgeSpeed", data.Dodge.WalkSpeed) end)
                settings.save()
            end
        end
        if data.Manatite and data.Manatite.Auto and manatite then
            manatite.auto = true
            pcall(function() _G.CowHubOre.enable("Manatite") end)
        end
        if data.Mithril and data.Mithril.Auto and mithril then
            mithril.auto = true
            pcall(function() _G.CowHubOre.enable("Mithril") end)
        end
        if data.TownAuction then
            local ta = data.TownAuction
            if ta.AutoBidAll then
                townAuction.autoBidAll = true
                ui.setOption(townAuction.AUTO_BID_FLAG, townAuction.AUTO_BID_ALL, true)
            end
            if ta.AutoBidUnowned then
                townAuction.autoBidUnowned = true
                ui.setOption(townAuction.AUTO_BID_FLAG, townAuction.AUTO_BID_UNOWNED, true)
            end
            if type(ta.AutoBidActive) == "table" then
                for slot, active in pairs(ta.AutoBidActive) do
                    if active then
                        townAuction.autoBidActive[slot] = true
                        ui.setOption(townAuction.AUTO_BID_FLAG, townAuction.autoBidLabel(slot), true)
                    end
                end
            end
            if ta.MaxAutoBidLimit and ta.MaxAutoBidLimit > 0 then
                townAuction.maxAutoBidLimit = ta.MaxAutoBidLimit
            end
        end
        if data.Auction and data.Auction.AutoBidUnowned then
            auction.autoBidUnowned = true
            ui.setOption("Dropdown_AuctionAutoBid", "Unowned Skins", true)
        end

        if f.On then
            pcall(function() Window:Set("Toggle_Farm", true) end)
            farm.on = true
            farm.collisionDetection = true
            if f.AnchorPos then
                farm.anchorPos = Vector3.new(f.AnchorPos.X, f.AnchorPos.Y, f.AnchorPos.Z)
            end
        end

        if updateHeartbeatConnection then
            updateHeartbeatConnection()
        end

        -- 3. Notify user that state has been fully restored
        local posX = data.Position and math.floor(data.Position.X) or 0
        local posY = data.Position and math.floor(data.Position.Y) or 0
        local posZ = data.Position and math.floor(data.Position.Z) or 0
        Window:Notify({
            Title = "Session Resumed Successfully",
            Content = string.format("Restored coordinates (%d, %d, %d) and resumed previous farming tasks!", posX, posY, posZ),
            Duration = 5,
            Image = 4483362458,
        })
    end)
end

function afkRelog.startTimer()
    if afkRelog.timerThread then return end
    afkRelog.sessionStartTime = os.time()
    afkRelog.targetRejoinTime = os.time() + afkRelog.interval

    afkRelog.timerThread = hub.spawn(function()
        while true do
            task.wait(1)
            if afkRelog.enabled and not afkRelog.isRejoining then
                local now = os.time()
                local remaining = afkRelog.targetRejoinTime - now
                -- Autopilot: rejoin between two farms, not in the middle of one (but at most 30 min late)
                local busy = autopilot.enabled and remaining > -1800 and autopilot.holder() ~= nil
                if remaining <= 0 and not busy then
                    afkRelog.triggerRejoin()
                    break
                end
            end
            if afkRelog.updateUI then
                afkRelog.updateUI()
            end
        end
    end)
end

function afkRelog.updateUI()
    if not afkRelog.statusCard then return end
    local now = os.time()
    local remaining = math.max(0, afkRelog.targetRejoinTime - now)
    local h = math.floor(remaining / 3600)
    local m = math.floor((remaining % 3600) / 60)
    local s = math.floor(remaining % 60)

    local title = "AFK Rejoin Timer: " .. (afkRelog.enabled and string.format("%02dh %02dm %02ds", h, m, s) or "Disabled")
    local rPos = getRootPos(root)
    local posStr = rPos and string.format("(%d, %d, %d)", math.floor(rPos.X), math.floor(rPos.Y), math.floor(rPos.Z)) or "N/A"
    local body = string.format("Interval: %g hours (%ds)\nCurrent Coords: %s\nState Persistence: Ready",
        afkRelog.interval / 3600,
        afkRelog.interval,
        posStr
    )

    pcall(function()
        if afkRelog.statusCard.SetTitle then
            afkRelog.statusCard:SetTitle(title)
            afkRelog.statusCard:Set(body)
        elseif afkRelog.statusCard.Set then
            afkRelog.statusCard:Set({ Title = title, Content = body })
        end
    end)
end

-- @file 07-spider-log.lua
-- ==========================
-- SPIDER IDENTIFIER LOGGER & CACHE (JSON Persistence in Workspace)
-- ==========================
local spiderLogger = {
    fileName = resolveCowHubPath("SpiderIdentifiers.json"),
    data = {
        identifiers = {},   -- Array of unique string IDs e.g. ["200809"]
        byPosition = {},    -- "X_Y_Z" -> identifier
        byPath = {},        -- Mob full path or name -> identifier
        history = {},       -- Array of recent discovery events
    },
    idSet = {},             -- Fast O(1) membership set
    currentUnknownMob = nil,-- The unknown mob instance currently being attacked
    currentUnknownTime = 0, -- Time when attack on unknown mob began
    isInternalFire = false, -- Flag to distinguish script's own chomp calls from other scripts
}

do
    local function getSpiderPosKey(pos)
        if not pos then return nil end
        local rx = math.floor(pos.X / 5 + 0.5) * 5
        local ry = math.floor(pos.Y / 5 + 0.5) * 5
        local rz = math.floor(pos.Z / 5 + 0.5) * 5
        return string.format("%d_%d_%d", rx, ry, rz)
    end

    function spiderLogger.load()
        if isfile and readfile and isfile(spiderLogger.fileName) then
            local success, raw = pcall(function() return readfile(spiderLogger.fileName) end)
            if success and raw and raw ~= "" then
                local parseSuccess, decoded = pcall(function() return HttpService:JSONDecode(raw) end)
                if parseSuccess and type(decoded) == "table" then
                    spiderLogger.data.identifiers = decoded.identifiers or {}
                    spiderLogger.data.byPosition = decoded.byPosition or {}
                    spiderLogger.data.byPath = decoded.byPath or {}
                    spiderLogger.data.history = decoded.history or {}

                    spiderLogger.idSet = {}
                    for _, id in ipairs(spiderLogger.data.identifiers) do
                        spiderLogger.idSet[tostring(id)] = true
                    end
                    for _, id in pairs(spiderLogger.data.byPosition) do
                        spiderLogger.idSet[tostring(id)] = true
                    end
                    for _, id in pairs(spiderLogger.data.byPath) do
                        spiderLogger.idSet[tostring(id)] = true
                    end
                end
            end
        end
    end

    function spiderLogger.save()
        if not writefile then return end
        local success, encoded = pcall(function()
            return HttpService:JSONEncode(spiderLogger.data)
        end)
        if success and encoded then
            pcall(function()
                writefile(spiderLogger.fileName, encoded)
            end)
        end
    end

    function spiderLogger.extractIdentifier(val, depth)
        depth = depth or 0
        if depth > 3 or val == nil then return nil end

        local valType = typeof(val)
        if valType == "string" then
            if string.find(val, "Grass", 1, true)
                or string.find(val, "VirtualGrass", 1, true)
                or string.find(val, "Manatite", 1, true)
                or string.find(val, "Mithril", 1, true)
                or string.find(val, "Ore", 1, true)
                or string.find(val, "Fish", 1, true) then
                return nil
            end

            local num = string.match(val, "Cavern_Mob_Spider_(%d+)")
                or string.match(val, "Spider_(%d+)")
                or string.match(val, "Mob_Spider_(%d+)")
            if num then return tostring(num) end

            local digits = string.match(val, "^(%d%d%d%d+)$")
            if digits then return digits end

            local anyNum = string.match(val, "(%d%d%d%d+)")
            if anyNum and #anyNum >= 4 then return anyNum end
        elseif valType == "number" then
            if val >= 1000 then
                return tostring(math.floor(val))
            end
        elseif valType == "table" then
            for _, k in ipairs({"Identifier", "identifier", "Id", "id", "ID", "SpiderId", "spiderId", "MobId", "mobId", "Payload", "payload", "TargetId", "Target", "target"}) do
                if val[k] ~= nil then
                    local found = spiderLogger.extractIdentifier(val[k], depth + 1)
                    if found then return found end
                end
            end
            for _, subVal in pairs(val) do
                local found = spiderLogger.extractIdentifier(subVal, depth + 1)
                if found then return found end
            end
        elseif valType == "Instance" then
            if val:IsA("Model") or val:IsA("BasePart") then
                local numMatch = string.match(val.Name, "(%d%d%d%d+)")
                if numMatch then return numMatch end
            end
        end
        return nil
    end

    function spiderLogger.getMobPosition(mob)
        if not mob then return nil end
        if dodge and dodge.getMobAttackOrigin then
            local pos = dodge.getMobAttackOrigin(mob)
            if pos then return pos end
        end
        if mob.PrimaryPart then return mob.PrimaryPart.Position end
        local hrp = mob:FindFirstChild("HumanoidRootPart") or mob:FindFirstChild("Head") or mob:FindFirstChild("CavernBodyVisual")
        if hrp and hrp:IsA("BasePart") then return hrp.Position end
        if mob:IsA("BasePart") then return mob.Position end
        local ok, pivot = pcall(function() return mob:GetPivot().Position end)
        if ok and pivot then return pivot end
        return nil
    end

    function spiderLogger.recordIdentifier(idStr, source, mobInstance, extraRaw)
        if not idStr or idStr == "" then return end
        idStr = tostring(idStr)

        local targetMob = mobInstance or spiderLogger.currentUnknownMob
        local changed = false

        if not spiderLogger.idSet[idStr] then
            spiderLogger.idSet[idStr] = true
            table.insert(spiderLogger.data.identifiers, idStr)
            if #spiderLogger.data.identifiers > 200 then
                local oldId = table.remove(spiderLogger.data.identifiers, 1)
                if oldId then spiderLogger.idSet[oldId] = nil end
            end
            changed = true
        end

        local mobPos = nil
        if targetMob and targetMob.Parent then
            cache.spiderIdentifier[targetMob] = idStr

            local path = targetMob:GetFullName()
            if not spiderLogger.data.byPath[path] then
                spiderLogger.data.byPath[path] = idStr
                changed = true
            end
            if not spiderLogger.data.byPath[targetMob.Name] then
                spiderLogger.data.byPath[targetMob.Name] = idStr
                changed = true
            end

            mobPos = spiderLogger.getMobPosition(targetMob)
            if mobPos then
                local posKey = getSpiderPosKey(mobPos)
                if posKey and not spiderLogger.data.byPosition[posKey] then
                    spiderLogger.data.byPosition[posKey] = idStr
                    changed = true
                end
            end
        end

        table.insert(spiderLogger.data.history, 1, {
            timestamp = os.date("!%Y-%m-%d %H:%M:%SZ"),
            identifier = idStr,
            source = source or "ChompRequest",
            mobName = targetMob and targetMob.Name or "Unknown",
            position = mobPos and string.format("%.1f, %.1f, %.1f", mobPos.X, mobPos.Y, mobPos.Z) or nil,
            raw = extraRaw and tostring(extraRaw) or nil
        })
        if #spiderLogger.data.history > 50 then
            table.remove(spiderLogger.data.history)
        end

        spiderLogger.save()

        if targetMob == spiderLogger.currentUnknownMob then
            spiderLogger.currentUnknownMob = nil
            spiderLogger.currentUnknownTime = 0
        end
    end

    function spiderLogger.resolveSpiderIdentifier(mob)
        if not mob or not mob.Parent then return nil end

        -- 1. Check direct path / name lookup
        local path = mob:GetFullName()
        if spiderLogger.data.byPath[path] then
            return spiderLogger.data.byPath[path]
        end
        if spiderLogger.data.byPath[mob.Name] then
            return spiderLogger.data.byPath[mob.Name]
        end

        -- 2. Check position proximity (within 10 studs / 100 studs squared)
        local mobPos = spiderLogger.getMobPosition(mob)
        if mobPos then
            local posKey = getSpiderPosKey(mobPos)
            if posKey and spiderLogger.data.byPosition[posKey] then
                return spiderLogger.data.byPosition[posKey]
            end

            for savedPosKey, id in pairs(spiderLogger.data.byPosition) do
                local sx, sy, sz = string.match(savedPosKey, "^(%-?%d+)_(%-?%d+)_(%-?%d+)$")
                if sx and sy and sz then
                    local spos = Vector3.new(tonumber(sx), tonumber(sy), tonumber(sz))
                    local distSq = (mobPos.X - spos.X)^2 + (mobPos.Y - spos.Y)^2 + (mobPos.Z - spos.Z)^2
                    if distSq <= 100 then
                        return id
                    end
                end
            end
        end

        return nil
    end
end

spiderLogger.load()

-- Hook ChompRequest for server-fired responses & client-fired bite events
do
    local function onChompRemoteReceived(source, ...)
        local firstArg = ...
        if firstArg then
            local firstStr = tostring(firstArg)
            if string.find(firstStr, "Grass", 1, true)
                or string.find(firstStr, "VirtualGrass", 1, true)
                or string.find(firstStr, "Manatite", 1, true)
                or string.find(firstStr, "Mithril", 1, true) then
                return
            end
        end
        local args = {...}
        task.spawn(function()
            local id = nil
            for _, arg in ipairs(args) do
                id = spiderLogger.extractIdentifier(arg)
                if id then break end
            end
            if id then
                spiderLogger.recordIdentifier(id, source, spiderLogger.currentUnknownMob, args[1])
            end
        end)
    end

    -- 1. Hook incoming server events via OnClientEvent
    if chompEvent and chompEvent:IsA("RemoteEvent") then
        local serverConn = chompEvent.OnClientEvent:Connect(function(...)
            onChompRemoteReceived("OnClientEvent", ...)
        end)
        table.insert(scriptConnections, serverConn)
    elseif chompEvent and chompEvent:IsA("RemoteFunction") then
        local origCallback = chompEvent.OnClientInvoke
        chompEvent.OnClientInvoke = function(...)
            onChompRemoteReceived("OnClientInvoke", ...)
            if origCallback then
                return origCallback(...)
            end
        end
    end
end

-- 2. Metamethod hook for client-fired bites (from proximity prompts, tools, or other local scripts)
pcall(function()
    if hookmetamethod and getnamecallmethod then
        local oldNamecall
        oldNamecall = hookmetamethod(game, "__namecall", function(self, ...)
            local method = getnamecallmethod()
            if self == chompEvent and (method == "FireServer" or method == "fireServer") then
                local isOurs = (checkcaller and checkcaller()) or spiderLogger.isInternalFire
                if not isOurs then
                    local args = {...}
                    local firstArg = args[1]
                    local firstStr = firstArg and tostring(firstArg) or ""
                    if not (string.find(firstStr, "Grass", 1, true) or string.find(firstStr, "VirtualGrass", 1, true)) then
                        task.spawn(function()
                            local id = nil
                            for _, arg in ipairs(args) do
                                id = spiderLogger.extractIdentifier(arg)
                                if id then break end
                            end
                            if id then
                                spiderLogger.recordIdentifier(id, "GameInputController", spiderLogger.currentUnknownMob, args[1])
                            end
                        end)
                    end
                end
            end

            if (self == townAuction.remote or (typeof(self) == "Instance" and self.Name == "CowTownAuctionRequest"))
                and (method == "InvokeServer" or method == "invokeServer") then
                local result = oldNamecall(self, ...)
                if type(result) == "table" and result.Ok and result.Lots then
                    task.spawn(function()
                        if townAuction.handleSnapshotResult then
                            townAuction.handleSnapshotResult(result)
                        end
                    end)
                end
                return result
            end

            return oldNamecall(self, ...)
        end)
    end
end)

-- @file 10-chomp.lua
-- ==========================
-- CHOMP MODULE (grass bite pacing: Remote auto-max / Natural E-key graze)
-- Interval mirrors InputController:_chewCooldown:
--   clamp(ChewCooldown, 0.4, 3) [x0.5 Wheat] / clamp(CowGrazingSpeedMultiplier, 1, 1.2 * 1.03)
-- ==========================
-- chomp state table is declared next to `farm` (used by relog save/restore above)

function chomp.log(event, data)
    if not chomp.debug then return end
    data = data or {}
    data.ev = event
    data.t = math.floor(os.clock() * 1000) / 1000
    local ok, line = pcall(HttpService.JSONEncode, HttpService, data)
    if ok then table.insert(chomp.logBuf, line) end
end

function chomp.flushLog(force)
    if #chomp.logBuf == 0 then return end
    local now = os.clock()
    if not force and now - chomp.lastFlush < 2 then return end
    chomp.lastFlush = now
    if not writefile then table.clear(chomp.logBuf) return end
    if not chomp.logPath then
        chomp.logPath = resolveCowHubPath(string.format("chomp_%d.jsonl", os.time()), "chomplogs")
    end
    local chunk = table.concat(chomp.logBuf, "\n") .. "\n"
    table.clear(chomp.logBuf)
    pcall(function()
        local exists = isfile and isfile(chomp.logPath)
        if exists and appendfile then
            appendfile(chomp.logPath, chunk)
        else
            local prev = (exists and readfile) and readfile(chomp.logPath) or ""
            writefile(chomp.logPath, prev .. chunk)
        end
    end)
end

-- Golden probe: JSON-safe copy of a remote payload (Instances, Vector3, etc. -> tostring)
function chomp.sanitize(v, depth)
    local t = type(v)
    if t == "nil" or t == "boolean" or t == "number" or t == "string" then return v end
    if t == "table" and (depth or 0) < 3 then
        local out = {}
        for k, item in pairs(v) do out[tostring(k)] = chomp.sanitize(item, (depth or 0) + 1) end
        return out
    end
    return typeof(v) .. ":" .. tostring(v)
end

-- Golden probe: node's Golden attribute as set by GrassRenderController from server modifiers
function chomp.goldenState(node)
    if not node or typeof(node) ~= "Instance" then return nil end
    local golden = node:GetAttribute("Golden")
    if golden == nil then golden = node:GetAttribute("golden") end
    return golden
end

function chomp.findNodeById(nodeId)
    local want = tostring(nodeId)
    for _, node in ipairs(cache.getGrassNodes()) do
        if tostring(cache.getNodeID(node)) == want then return node end
    end
    return nil
end

-- Golden probe: log every numeric player attribute / leaderstats change, so per-bite rewards
-- can be read off the timeline (GrazeResult itself carries no reward fields)
function chomp.watchStats(on)
    for _, c in ipairs(chomp.statConns) do pcall(function() c:Disconnect() end) end
    table.clear(chomp.statConns)
    if not on then return end
    local last = {}
    local function track(key, value)
        local prev = last[key]
        last[key] = value
        if type(value) == "number" and type(prev) == "number" and value ~= prev then
            chomp.log("stat", { key = key, delta = value - prev, value = value })
        end
    end
    for name, value in pairs(plr:GetAttributes()) do last["attr." .. name] = value end
    table.insert(chomp.statConns, plr.AttributeChanged:Connect(function(name)
        track("attr." .. name, plr:GetAttribute(name))
    end))
    local ls = plr:FindFirstChild("leaderstats")
    if ls then
        for _, v in ipairs(ls:GetDescendants()) do
            if v:IsA("ValueBase") then
                local key = "ls." .. v.Name
                last[key] = v.Value
                table.insert(chomp.statConns, v.Changed:Connect(function(value) track(key, value) end))
            end
        end
    end
end

-- Fastest interval the server accepts right now (buffs read live from player attributes)
function chomp.serverInterval(node)
    local base = math.clamp(tonumber(plr:GetAttribute("ChewCooldown")) or chomp.BASE, chomp.MIN, chomp.MAX_COOLDOWN)
    local mult = math.clamp(tonumber(plr:GetAttribute("CowGrazingSpeedMultiplier")) or 1, 1, chomp.MAX_MULT)
    if node and typeof(node) == "Instance" then
        local biteCooldown = node:GetAttribute("CowBiteCooldown")
        if type(biteCooldown) == "number" then
            return math.max(biteCooldown, base) / mult
        end
        if node:GetAttribute("FoodKind") == "Wheat" then
            base = base * 0.5
        end
    end
    return base / mult
end

function chomp.getInterval(node)
    local interval = chomp.serverInterval(node) + chomp.margin
    if not chomp.autoMax then
        interval = math.max(interval, chomp.manualDelay)
    end
    return interval
end

-- Mirrors InputController:_findTarget (Available, TargetDistance, forward cone). Range and cone are
-- judged from where the server sees the cow: the root position minus horizontal velocity x lag.
do
    local function inReach(origin, pos, look, cosCone)
        local d = pos - origin
        if d.Magnitude > chomp.REACH then return false, d.Magnitude, 1 end
        local flat = Vector3.new(d.X, 0, d.Z)
        local fm = flat.Magnitude
        local dot = fm > 0.001 and look:Dot(flat / fm) or 1
        return fm <= chomp.CLOSE or dot >= cosCone, d.Magnitude, dot
    end

    -- Returns ok, dist, dot (client-origin geometry, for logging), why (rejection cause)
    function chomp.canTarget(node, id, rootPos, now)
        if not id or not node or typeof(node) ~= "Instance" or not node.Parent then return false, 0, 1, "invalid" end
        local until_ = chomp.skip[id]
        if until_ then
            if now < until_ then return false, 0, 1, "skip" end
            chomp.skip[id] = nil
        end
        local avail = node:GetAttribute("Available")
        if avail == nil and node:IsA("Model") and node.PrimaryPart then avail = node.PrimaryPart:GetAttribute("Available") end
        if avail ~= nil and avail ~= true then return false, 0, 1, "avail" end
        -- Same exclusions as the game's target scan
        if node:GetAttribute("CowBiteTargetId") ~= nil or node:GetAttribute("CowPrivatePenHaySharedHidden") == true then return false, 0, 1, "excluded" end
        local owner = node:GetAttribute("CowMountainsideOwner")
        if owner ~= nil and owner ~= plr.UserId then return false, 0, 1, "excluded" end
        if not root then return false, 0, 1, "noroot" end
        local lv = root.CFrame.LookVector
        local look = Vector3.new(lv.X, 0, lv.Z)
        if look.Magnitude < 0.001 then return false, 0, 1, "noroot" end
        look = look.Unit
        local rest = node:GetAttribute("RestCFrame")
        local pos = typeof(rest) == "CFrame" and rest.Position or cache.getNodePosition(node)
        if not pos then return false, 0, 1, "invalid" end
        local cone = (tonumber(plr:GetAttribute("GrazeConeDegrees")) or 100) - chomp.CONE_MARGIN
        local cosCone = math.cos(math.rad(cone * 0.5))
        local _, dist, dot = inReach(rootPos, pos, look, cosCone)
        local v = root.AssemblyLinearVelocity
        local lag = math.clamp(chomp.rtt * 0.5, 0.05, 0.3)
        local ok, sDist = inReach(rootPos - Vector3.new(v.X, 0, v.Z) * lag, pos, look, cosCone)
        if not ok then return false, dist, dot, sDist > chomp.REACH and "range" or "cone" end
        return true, dist, dot
    end
end

-- Single grass ChompRequest call site; wire shape matches InputController (nodeId, nil, serial)
function chomp.fire(nodeId, node, now)
    if farm.botCheckActive or chomp.mode ~= "Remote" or caravan.active then return false end
    return chomp.send(nodeId, node, now)
end

-- Caravan barrel bite: the grass wire, serial, pending table and GrazeResult margin, outside the
-- grass-only gates (Remote mode, caravan takeover). Interval comes from the barrel's CowBiteCooldown.
function chomp.fireBarrel(nodeId, part, now)
    if farm.botCheckActive then return false end
    return chomp.send(nodeId, part, now)
end

function chomp.send(nodeId, node, now)
    if now < chomp.blockUntil then return false end
    local interval = chomp.getInterval(node)
    if now - chomp.lastFire < interval then return false end
    chomp.serial += 1
    local serial = chomp.serial
    chomp.lastFire = now
    local golden = chomp.goldenState(node)
    chomp.pending[serial] = { NodeId = nodeId, SentAt = now, Golden = golden }
    -- Reserve until the server answers (the result handler sets the real skip), like the game's _grassReservations
    chomp.skip[nodeId] = now + 1.5
    if serial % 32 == 0 then
        for k, p in pairs(chomp.pending) do
            if now - p.SentAt > 15 then chomp.pending[k] = nil end
        end
        for k, t in pairs(chomp.skip) do
            if now >= t then chomp.skip[k] = nil end
        end
    end
    chomp.stats.sent += 1
    spiderLogger.isInternalFire = true
    pcall(function() chompEvent:FireServer(nodeId, nil, serial) end)
    spiderLogger.isInternalFire = false
    if chomp.debug then
        chomp.log("send", {
            id = serial, node = tostring(nodeId), interval = interval, margin = chomp.margin,
            golden = golden, src = chomp.target.src, dist = chomp.target.dist, dot = chomp.target.dot, value = chomp.target.value,
            speed = root and Vector3.new(root.AssemblyLinearVelocity.X, 0, root.AssemblyLinearVelocity.Z).Magnitude or 0,
            lag = math.clamp(chomp.rtt * 0.5, 0.05, 0.3), rtt = chomp.rtt,
            avail = node and typeof(node) == "Instance" and node:GetAttribute("Available") or nil,
            chewCooldown = plr:GetAttribute("ChewCooldown"), mult = plr:GetAttribute("CowGrazingSpeedMultiplier"),
        })
    end
    return true
end

-- GrazeResult feedback: tighten margin on accept, back off on ChewCooldown rejects
do
    local clientEvent = cowRemotes:FindFirstChild("ClientEvent")
    if clientEvent and clientEvent:IsA("RemoteEvent") then
        table.insert(scriptConnections, clientEvent.OnClientEvent:Connect(function(name, res)
            if name ~= "GrazeResult" or type(res) ~= "table" then return end
            local p = chomp.pending[res.RequestId]
            if not p then
                -- Not ours: the game's own graze loop is biting (natural-mode evidence)
                chomp.natural.lastGameResult = os.clock()
                if chomp.debug then
                    chomp.log("result_game", { golden = chomp.goldenState(chomp.findNodeById(res.NodeId)), res = chomp.sanitize(res) })
                end
                return
            end
            if p.NodeId ~= res.NodeId then return end
            chomp.pending[res.RequestId] = nil
            fieldraid.xpResult(p.NodeId, res.Accepted == true)
            local now = os.clock()
            chomp.rtt = chomp.rtt * 0.8 + math.clamp(now - p.SentAt, 0, 2) * 0.2
            local reason = res.Reason
            if reason == "InvalidActorState" then
                chomp.iasStreak += 1
                if chomp.iasStreak >= chomp.IAS_STREAK then
                    chomp.iasStreak = 0
                    chomp.blockUntil = now + chomp.IAS_PAUSE
                    if chomp.debug then chomp.log("ias_pause", { pause = chomp.IAS_PAUSE }) end
                end
            else
                chomp.iasStreak = 0
            end
            if res.Accepted == true or reason == "Consumed" or reason == "Unavailable" then
                -- One bite consumes a node; regrow takes >= 15 s, so don't come back soon
                chomp.skip[p.NodeId] = now + 10
            elseif reason == "OutOfRange" or reason == "BehindCow" or reason == "OutsideCone" or reason == "Obstructed" then
                chomp.skip[p.NodeId] = now + 1
            end
            if res.Accepted ~= true then
                local r = tostring(reason)
                chomp.stats.reasons[r] = (chomp.stats.reasons[r] or 0) + 1
            end
            if res.Accepted == true then
                chomp.stats.accepted += 1
                chomp.margin = math.max(0.01, chomp.margin - 0.002)
            else
                chomp.stats.rejected += 1
                if res.Reason == "ChewCooldown" then
                    chomp.stats.cooldownRejects += 1
                    chomp.margin = math.min(0.15, chomp.margin + 0.02)
                    chomp.lastFire = now
                end
            end
            if chomp.debug then
                chomp.log("result", {
                    id = res.RequestId, ok = res.Accepted == true, reason = res.Reason,
                    rttMs = math.floor((now - p.SentAt) * 1000), margin = chomp.margin,
                    golden = p.Golden, res = chomp.sanitize(res),
                })
            end
        end))
    end
end

-- ---------- Natural mode: drive the game's CowGraze action (E) ----------
-- The game keeps graze state privately on its InputController instance (_grazing)
function chomp.findInput(now)
    local n = chomp.natural
    local ctrl = n.input
    if ctrl and rawget(ctrl, "_grazeSources") ~= nil then return ctrl end
    n.input = nil
    local t = gcFindTable(n, { "_grazeSources", "_grazePressed" }, function(c)
        return rawget(c, "_grazeSources") ~= nil and rawget(c, "_grazePressed") ~= nil
    end)
    if t then
        n.input = t
        chomp.log("natural", { act = "input_found" })
    end
    return t
end

-- Returns grazing, source ("ctrl" | "attr" | "result" | "none")
function chomp.isGrazing()
    local now = os.clock()
    local ctrl = chomp.findInput(now)
    if ctrl then return rawget(ctrl, "_grazing") == true, "ctrl" end
    local c = plr.Character
    if c and c:GetAttribute("CowAction") == "Graze" then return true, "attr" end
    if now - chomp.natural.lastGameResult < 2.5 then return true, "result" end
    return false, "none"
end

function chomp.canEngage()
    if farm.botCheckActive or plr:GetAttribute("CowClientReady") ~= true then return false end
    for _, attr in ipairs(chomp.BLOCK_ATTRS) do
        if plr:GetAttribute(attr) == true then return false end
    end
    local ok, box = pcall(function() return game:GetService("UserInputService"):GetFocusedTextBox() end)
    return not (ok and box)
end

function chomp.sendKey(down)
    pcall(function()
        if successVIM and VirtualInput then
            VirtualInput:SendKeyEvent(down, Enum.KeyCode.E, false, game)
        elseif down and keypress then
            keypress(0x45)
        elseif not down and keyrelease then
            keyrelease(0x45)
        end
    end)
end

function chomp.engage(now)
    local n = chomp.natural
    if not chomp.canEngage() then return end
    if plr:GetAttribute("CowGrazeToggle") == true then
        -- Toggle setting: a press flips grazing, so tap sparingly
        if now - n.lastTap < (n.input and 3 or 6) then return end
        n.lastTap = now
        n.engaged = true
        chomp.sendKey(true)
        task.delay(0.05, function() chomp.sendKey(false) end)
        chomp.log("natural", { act = "tap", toggleSetting = true })
    else
        -- Hold setting: game latches _grazePressed, so release before re-press
        if n.held then
            chomp.sendKey(false)
            task.delay(0.05, function()
                if n.held then chomp.sendKey(true) end
            end)
        else
            chomp.sendKey(true)
        end
        n.held = true
        chomp.log("natural", { act = "hold", toggleSetting = false })
    end
end

function chomp.release()
    local n = chomp.natural
    if n.held then
        n.held = false
        chomp.sendKey(false)
        chomp.log("natural", { act = "release" })
    end
    n.notGrazingSince = nil
end

-- Full stop (mode switch / toggle off): also untoggle grazing under the Toggle Graze setting
function chomp.stopNatural()
    chomp.release()
    local engaged = chomp.natural.engaged
    chomp.natural.engaged = false
    -- Only undo a graze the hub turned on; never untoggle the player's own grazing
    if engaged and plr:GetAttribute("CowGrazeToggle") == true and chomp.isGrazing() then
        chomp.sendKey(true)
        task.delay(0.05, function() chomp.sendKey(false) end)
        chomp.log("natural", { act = "untoggle" })
    end
end

function chomp.tickNatural(now)
    local n = chomp.natural
    if farm.botCheckActive then
        chomp.release()
        return
    end
    local grazing, src = chomp.isGrazing()
    if grazing ~= n.lastGrazing then
        n.lastGrazing = grazing
        chomp.log("graze", { on = grazing, src = src })
    end
    if grazing then
        n.notGrazingSince = nil
        return
    end
    n.notGrazingSince = n.notGrazingSince or now
    local toggleSetting = plr:GetAttribute("CowGrazeToggle") == true
    local idleNeeded = toggleSetting and 1.5 or 0.4
    local retry = (n.held and not toggleSetting) and 3 or 0.75
    local rearmDue = n.rearmAt > 0 and now >= n.rearmAt
    if (rearmDue or now - n.notGrazingSince >= idleNeeded) and now - n.lastEngage >= retry then
        n.rearmAt = 0
        n.lastEngage = now
        chomp.engage(now)
    end
end

-- Mob aura bites interrupt grazing and share the server chew cooldown
function chomp.onMobAttack(now)
    chomp.lastFire = now
    local n = chomp.natural
    n.rearmAt = now + 0.25
    n.lastEngage = 0
    n.lastTap = 0
    n.notGrazingSince = nil
    -- pressE() (cave mobs) sends an E release, so a held graze key is no longer held
    n.held = false
    chomp.log("mob", {})
end

-- Calorie tracking for Auto-Chomp stats
function chomp.getCalories()
    local val = tonumber(plr:GetAttribute("Calories"))
    if val then return val end
    local ls = plr:FindFirstChild("leaderstats")
    if ls then
        local c = ls:FindFirstChild("Calories")
        if c and c:IsA("ValueBase") then
            return tonumber(c.Value)
        end
    end
    return nil
end

function chomp.resetCalories()
    local now = os.clock()
    local current = chomp.getCalories()
    local cal = chomp.calories
    cal.sessionGained = 0
    cal.startTime = now
    cal.activeDuration = 0
    cal.lastTimestamp = now
    cal.lastCalories = current
    cal.ratePerHour = 0
end

function chomp.updateCalories()
    local current = chomp.getCalories()
    if not current then return end
    local cal = chomp.calories
    if not cal.lastCalories then
        cal.lastCalories = current
        return
    end
    local delta = current - cal.lastCalories
    cal.lastCalories = current
    if delta > 0 and farm.autoChomp then
        cal.sessionGained = cal.sessionGained + delta
    end
end

do
    table.insert(scriptConnections, plr:GetAttributeChangedSignal("Calories"):Connect(function()
        chomp.updateCalories()
    end))
    local function watchLeaderstats(parent)
        local c = parent:FindFirstChild("Calories")
        if c and c:IsA("ValueBase") then
            table.insert(scriptConnections, c.Changed:Connect(function()
                chomp.updateCalories()
            end))
        end
    end
    local ls = plr:FindFirstChild("leaderstats")
    if ls then watchLeaderstats(ls) end
    table.insert(scriptConnections, plr.ChildAdded:Connect(function(child)
        if child.Name == "leaderstats" then
            watchLeaderstats(child)
        end
    end))
end

_G.CowHubChompCleanup = function()
    chomp.stopNatural()
    chomp.flushLog(true)
end

-- @file 11-cache.lua
-- ==========================
-- BOT CHECK PAUSE (game human-check active -> halt all farm actions)
-- ==========================
do
    local function refreshBotCheck()
        local active = plr:GetAttribute("CowBotCheckActive") == true or plr:GetAttribute("CowBotQuarantined") == true
        if active == farm.botCheckActive then return end
        farm.botCheckActive = active
        if active then chomp.release() end
        chomp.log("botcheck", { active = active })
        safeNotify({
            Title = active and "Bot Check Active" or "Bot Check Cleared",
            Content = active and "Autofarm paused until the human check is completed." or "Autofarm resumed.",
            Duration = active and 10 or 4,
        })
    end
    table.insert(scriptConnections, plr:GetAttributeChangedSignal("CowBotCheckActive"):Connect(refreshBotCheck))
    table.insert(scriptConnections, plr:GetAttributeChangedSignal("CowBotQuarantined"):Connect(refreshBotCheck))
    refreshBotCheck()
end

-- ==========================
-- HIGH-PERFORMANCE MATH HELPERS
-- ==========================
-- 2D Euclidean Distance (Zero Vector3 heap allocation)
local function get2DDistance(p1, p2)
    local dx = p1.X - p2.X
    local dz = p1.Z - p2.Z
    return math.sqrt(dx * dx + dz * dz)
end

-- Squared 2D Distance (Zero allocations, avoids math.sqrt)
local function get2DDistanceSq(p1, p2)
    local dx = p1.X - p2.X
    local dz = p1.Z - p2.Z
    return dx * dx + dz * dz
end

-- Squared 3D Distance (Zero allocations, avoids math.sqrt)
local function get3DDistanceSq(p1, p2)
    local dx = p1.X - p2.X
    local dy = p1.Y - p2.Y
    local dz = p1.Z - p2.Z
    return dx * dx + dy * dy + dz * dz
end

-- ==========================
-- CACHE & STRING MEMOIZATIONS
-- ==========================



local function getResourcesFolder()
    if not cache.cowWorldRef or not cache.cowWorldRef.Parent then
        cache.cowWorldRef = workspace:FindFirstChild("CowWorld")
    end
    local rafting = cache.cowWorldRef and cache.cowWorldRef:FindFirstChild("FjordRafting")
    return rafting and rafting:FindFirstChild("Resources")
end

-- Read live: the grass renderer pools visuals and moves them to other nodes, so a cached position goes stale.
-- RestCFrame is where the node sits (the game's targeting uses it); the part itself animates.
function cache.getNodePosition(node)
    local rest = node:GetAttribute("RestCFrame")
    if typeof(rest) == "CFrame" then return rest.Position end
    return node:IsA("Model") and node:GetPivot().Position or node.Position
end

-- Grass visuals within radius of pos (direct children of the grass folder), from the engine's
-- spatial index, as InputController:_findTarget does. Scanning the whole folder (up to 6000 visuals,
-- each with live attribute reads) every tick caused frame hitches.
local grassOverlap = OverlapParams.new()
grassOverlap.FilterType = Enum.RaycastFilterType.Include
local grassOverlapFolder = nil
function cache.grassNear(pos, radius)
    cache.getGrassNodes() -- keeps cache.grassFolder resolved
    local folder = cache.grassFolder
    if not folder then return {} end
    if grassOverlapFolder ~= folder then
        grassOverlapFolder = folder
        grassOverlap.FilterDescendantsInstances = { folder }
    end
    local out = {}
    for _, part in ipairs(workspace:GetPartBoundsInRadius(pos, radius, grassOverlap)) do
        if part.Parent == folder then table.insert(out, part) end
    end
    return out
end

function cache.getGrassNodes()
    local now = os.clock()
    if not cache.grassFolder or not cache.grassFolder.Parent then
        cache.grassFolder = findGrassFolder()
        updateWallRaycastFilter()
    end
    if cache.grassFolder and (now - cache.lastGrassTime > 4 or #cache.grassNodes == 0) then
        cache.lastGrassTime = now
        if cache.grassFolder:GetAttribute("CowClientGrassRenderer") ~= true then
            local folder = findGrassFolder()
            if folder ~= cache.grassFolder then
                cache.grassFolder = folder
                table.clear(cache.nodeIDs)
                updateWallRaycastFilter()
            end
        end
        -- Only node visuals: the folder also holds non-node children (e.g. the CroppedGrass folder)
        local nodes = {}
        for _, child in ipairs(cache.grassFolder:GetChildren()) do
            if child:IsA("BasePart") or child:IsA("Model") then table.insert(nodes, child) end
        end
        cache.grassNodes = nodes
    end
    return cache.grassNodes
end

function cache.getFishingSpotsFolder()
    if fishingSpotsFolder and fishingSpotsFolder.Parent then return fishingSpotsFolder end
    fishingSpotsFolder = workspace:FindFirstChild("Fishing Spots") or workspace:FindFirstChild("FishingSpots")
    if not fishingSpotsFolder and cache.cowWorldRef and cache.cowWorldRef.Parent then
        fishingSpotsFolder = cache.cowWorldRef:FindFirstChild("Fishing Spots", true) or cache.cowWorldRef:FindFirstChild("FishingSpots", true)
    end
    return fishingSpotsFolder
end

function cache.getFishingSpots()
    local now = os.clock()
    if now - cache.lastFishingSpotsTime > 5 or #cache.fishingSpots == 0 then
        cache.lastFishingSpotsTime = now
        local folder = cache.getFishingSpotsFolder()
        if folder then
            table.clear(cache.fishingSpots)
            for _, spot in ipairs(folder:GetChildren()) do
                if (spot:IsA("BasePart") or spot:IsA("Model")) and spot.Parent then
                    table.insert(cache.fishingSpots, spot)
                end
            end
        end
    end
    return cache.fishingSpots
end

function cache.getSpotPosition(spot)
    if not spot or not spot.Parent then
        cache.fishingSpotPos[spot] = nil
        return nil
    end
    local pos = cache.fishingSpotPos[spot]
    if pos then return pos end
    pos = spot:IsA("Model") and spot:GetPivot().Position or (spot:IsA("BasePart") and spot.Position)
    if pos then
        cache.fishingSpotPos[spot] = pos
    end
    return pos
end

do
    local function isValidGrassNodeID(id)
        if type(id) ~= "string" or id == "" then return false end
        if string.find(id, "Floor", 1, true) then return false end
        return string.match(id, ".*Grass.*_[np%-]?%d+$") ~= nil
    end
    cache.isValidNodeID = isValidGrassNodeID

    function cache.resolveGrassNode(inst)
        if not inst then return nil end
        local folder = cache.grassFolder or findGrassFolder()
        if not folder or inst == folder then return nil end

        -- Must strictly be within the CowVirtualGrass folder
        if not inst:IsDescendantOf(folder) then
            return nil
        end

        local curr = inst
        while curr and curr.Parent and curr.Parent ~= folder do
            curr = curr.Parent
        end
        if not curr or curr.Parent ~= folder then
            return nil
        end

        local nodeId = cache.getNodeID(curr)
        if nodeId and isValidGrassNodeID(nodeId) then
            return curr
        end

        return nil
    end

    function cache.getNodeID(node)
        if not node or not node.Parent then return nil end
        -- Pooled visuals are renamed GrassVisual_<id> on reuse, so a cached ID is valid only while the name matches
        local name = node.Name
        local cached = cache.nodeIDs[node]
        if cached ~= nil and cached.name == name then return cached.id or nil end

        -- Must be strictly in CowVirtualGrass
        local folder = cache.grassFolder or findGrassFolder()
        if folder and not node:IsDescendantOf(folder) then
            cache.nodeIDs[node] = { name = name, id = false }
            return nil
        end

        local attrId = node:GetAttribute("nodeID")
        if attrId == nil then attrId = node:GetAttribute("NodeID") end
        if attrId == nil then attrId = node:GetAttribute("nodeId") end
        if attrId == nil then attrId = node:GetAttribute("NodeId") end

        if attrId == nil and node.Parent and node.Parent ~= folder and node.Parent ~= workspace then
            attrId = node.Parent:GetAttribute("nodeID")
            if attrId == nil then attrId = node.Parent:GetAttribute("NodeID") end
            if attrId == nil then attrId = node.Parent:GetAttribute("nodeId") end
            if attrId == nil then attrId = node.Parent:GetAttribute("NodeId") end
        end

        if attrId and attrId ~= "" then
            local cleanId = tostring(attrId)
            if string.find(cleanId, "GrassVisual", 1, true) then
                cleanId = string.gsub(cleanId, "GrassVisual", "")
                cleanId = string.gsub(cleanId, "^_+", "")
                cleanId = string.gsub(cleanId, "_+$", "")
            end
            if isValidGrassNodeID(cleanId) then
                cache.nodeIDs[node] = { name = name, id = cleanId }
                return cleanId
            end
        end

        -- Fallback: legacy name cleaning if attribute is absent
        local fallback = cache.getCleanGrassName(node.Name)
        if fallback and isValidGrassNodeID(fallback) then
            cache.nodeIDs[node] = { name = name, id = fallback }
            return fallback
        end

        cache.nodeIDs[node] = { name = name, id = false }
        return nil
    end

    function cache.getCleanGrassName(nodeName)
        local cached = cache.nodeCleanNames[nodeName]
        if cached ~= nil then return cached or nil end

        if string.find(nodeName, "Floor", 1, true) then
            cache.nodeCleanNames[nodeName] = false
            return nil
        end

        local cleanName = string.gsub(nodeName, "GrassVisual", "")
        cleanName = string.gsub(cleanName, "^_+", "")
        cleanName = string.gsub(cleanName, "_+$", "")

        if isValidGrassNodeID(cleanName) then
            cache.nodeCleanNames[nodeName] = cleanName
            return cleanName
        else
            cache.nodeCleanNames[nodeName] = false
            return nil
        end
    end
end

function cache.extractGrassNodeId(target)
    if not target then return nil end
    local rawName = nil
    if typeof(target) == "Instance" then
        local attrId = target:GetAttribute("nodeID")
        if attrId == nil then attrId = target:GetAttribute("NodeID") end
        if attrId == nil then attrId = target:GetAttribute("nodeId") end
        if attrId == nil then attrId = target:GetAttribute("NodeId") end
        if attrId and type(attrId) == "string" and attrId ~= "" then
            rawName = attrId
        else
            rawName = target.Name
        end
    elseif type(target) == "string" and target ~= "" then
        rawName = target
    end

    if not rawName or rawName == "" then return nil end
    local clean = cache.getCleanGrassName(rawName)
    if not clean and typeof(target) == "Instance" and target.Parent and target.Parent ~= workspace then
        clean = cache.extractGrassNodeId(target.Parent)
    end
    return clean
end

function cache.getMobPayload(mobName)
    local cached = cache.mobPayloads[mobName]
    if cached then return cached end

    local formattedMobName = string.gsub(mobName, "(%a+)(%d+)", "%1_%2")
    if string.find(mobName, "Spider", 1, true) then
        cached = "Cavern_Mob_" .. formattedMobName
    else
        cached = "Fjord_Mob_" .. formattedMobName
    end
    cache.mobPayloads[mobName] = cached
    return cached
end

function cache.cleanupNodeBlacklist(now)
    if now - cache.lastBlacklistCleanup > 10 then
        cache.lastBlacklistCleanup = now
        for node, timestamp in pairs(cache.nodeBlacklist) do
            if not node or not node.Parent or (now >= timestamp) then
                cache.nodeBlacklist[node] = nil
            end
        end
    end
end

-- @file 12-manatite.lua
-- ==========================
-- MANATITE CLUSTERS & SEA MAZE HELPERS
-- ==========================
function manatite.getFolder()
    if manatite.cachedFolder and manatite.cachedFolder.Parent then
        return manatite.cachedFolder
    end

    -- 1. Direct path: workspace.FjordDelta.ManatiteFjordCave.ManatiteMaze.ManatiteClusters (O(1))
    local fjord = workspace:FindFirstChild("FjordDelta")
    if not fjord and cache.cowWorldRef and cache.cowWorldRef.Parent then
        fjord = cache.cowWorldRef:FindFirstChild("FjordDelta")
    end

    if fjord then
        local cave = fjord:FindFirstChild("ManatiteFjordCave")
        if cave then
            local maze = cave:FindFirstChild("ManatiteMaze")
            if maze then
                local clusters = maze:FindFirstChild("ManatiteClusters")
                if clusters then
                    manatite.cachedFolder = clusters
                    return clusters
                end
            end
        end
    end

    local directClusters = workspace:FindFirstChild("ManatiteClusters")
    if directClusters then
        manatite.cachedFolder = directClusters
        return directClusters
    end

    -- 2. Throttled deep search (at most once every 2.0s to avoid frame freezing)
    local now = os.clock()
    if not manatite.lastFolderSearch or (now - manatite.lastFolderSearch >= 2.0) then
        manatite.lastFolderSearch = now
        if not fjord then
            fjord = workspace:FindFirstChild("FjordDelta", true)
        end
        if fjord then
            local cave = fjord:FindFirstChild("ManatiteFjordCave") or fjord:FindFirstChild("ManatiteFjordCave", true)
            if cave then
                local maze = cave:FindFirstChild("ManatiteMaze") or cave:FindFirstChild("ManatiteMaze", true)
                if maze then
                    local clusters = maze:FindFirstChild("ManatiteClusters") or maze:FindFirstChild("ManatiteClusters", true)
                    if clusters then
                        manatite.cachedFolder = clusters
                        return clusters
                    end
                end
            end
        end
        local clusters = workspace:FindFirstChild("ManatiteClusters", true)
        if clusters then
            manatite.cachedFolder = clusters
            return clusters
        end
    end

    return nil
end

function manatite.getModels()
    local now = os.clock()
    local folder = manatite.getFolder()
    if folder and (now - manatite.lastCacheTime > 2 or #manatite.cachedModels == 0) then
        manatite.lastCacheTime = now
        manatite.cachedModels = folder:GetChildren()
    end
    return manatite.cachedModels
end

function manatite.getGrazeTarget(model)
    if not model or not model.Parent then return nil end
    local target = model:FindFirstChild("GrazeTarget")
    if target and target:IsA("BasePart") then
        return target
    end
    local recursiveTarget = model:FindFirstChild("GrazeTarget", true)
    if recursiveTarget and recursiveTarget:IsA("BasePart") then
        return recursiveTarget
    end
    return nil
end

function manatite.getGrazeTargetYield(target, model)
    if not target then return 0, false end

    -- 1. Direct attribute check on GrazeTarget part
    for _, name in ipairs(manatite.yieldAttributes) do
        local val = target:GetAttribute(name)
        if val ~= nil then
            local num = tonumber(val)
            if num and num == num and num ~= math.huge and num ~= -math.huge then
                return num, true
            end
        end
    end

    -- 2. Dynamic attribute scan on GrazeTarget part
    local ok, attrs = pcall(function() return target:GetAttributes() end)
    if ok and type(attrs) == "table" then
        -- Priority 1: contains both "crystal" and "yield" (ignoring max/total/capacity limits)
        for name, val in pairs(attrs) do
            local lower = string.lower(name)
            if not (string.find(lower, "max") or string.find(lower, "total") or string.find(lower, "cap")) then
                if string.find(lower, "crystal") and string.find(lower, "yield") then
                    local num = tonumber(val)
                    if num and num == num and num ~= math.huge and num ~= -math.huge then
                        return num, true
                    end
                end
            end
        end

        -- Priority 2: contains "yield"
        for name, val in pairs(attrs) do
            local lower = string.lower(name)
            if not (string.find(lower, "max") or string.find(lower, "total") or string.find(lower, "cap")) then
                if string.find(lower, "yield") then
                    local num = tonumber(val)
                    if num and num == num and num ~= math.huge and num ~= -math.huge then
                        return num, true
                    end
                end
            end
        end

        -- Priority 3: contains "crystal"
        for name, val in pairs(attrs) do
            local lower = string.lower(name)
            if not (string.find(lower, "max") or string.find(lower, "total") or string.find(lower, "cap")) then
                if string.find(lower, "crystal") then
                    local num = tonumber(val)
                    if num and num == num and num ~= math.huge and num ~= -math.huge then
                        return num, true
                    end
                end
            end
        end

        -- Fallback: check max/total yield attributes if present
        for name, val in pairs(attrs) do
            local lower = string.lower(name)
            if string.find(lower, "crystal") or string.find(lower, "yield") then
                local num = tonumber(val)
                if num and num == num and num ~= math.huge and num ~= -math.huge then
                    return num, true
                end
            end
        end
    end

    -- 3. ValueBase child fallback on GrazeTarget
    for _, name in ipairs(manatite.yieldAttributes) do
        local child = target:FindFirstChild(name)
        if child and (child:IsA("NumberValue") or child:IsA("IntValue")) then
            return child.Value, true
        end
    end

    -- 4. Fallback checks on model
    if model then
        for _, name in ipairs(manatite.yieldAttributes) do
            local val = model:GetAttribute(name)
            if val ~= nil then
                local num = tonumber(val)
                if num and num == num and num ~= math.huge and num ~= -math.huge then
                    return num, true
                end
            end
        end

        local mOk, mAttrs = pcall(function() return model:GetAttributes() end)
        if mOk and type(mAttrs) == "table" then
            for name, val in pairs(mAttrs) do
                local lower = string.lower(name)
                if not (string.find(lower, "max") or string.find(lower, "total") or string.find(lower, "cap")) then
                    if string.find(lower, "crystal") and string.find(lower, "yield") then
                        local num = tonumber(val)
                        if num and num == num and num ~= math.huge and num ~= -math.huge then
                            return num, true
                        end
                    end
                end
            end
            for name, val in pairs(mAttrs) do
                local lower = string.lower(name)
                if not (string.find(lower, "max") or string.find(lower, "total") or string.find(lower, "cap")) then
                    if string.find(lower, "yield") then
                        local num = tonumber(val)
                        if num and num == num and num ~= math.huge and num ~= -math.huge then
                            return num, true
                        end
                    end
                end
            end
            for name, val in pairs(mAttrs) do
                local lower = string.lower(name)
                if not (string.find(lower, "max") or string.find(lower, "total") or string.find(lower, "cap")) then
                    if string.find(lower, "crystal") then
                        local num = tonumber(val)
                        if num and num == num and num ~= math.huge and num ~= -math.huge then
                            return num, true
                        end
                    end
                end
            end
        end
    end

    return 0, false
end

-- @file 13-mob-sense.lua
local isPositionNearThreatMob
do
    local function isOreAvailable(targetPart, model, checkYield)
        if not targetPart or not targetPart.Parent then return false end
        if model and not model.Parent then return false end

        local attr = targetPart:GetAttribute("Available")
        if attr == nil then
            attr = targetPart:GetAttribute("available")
        end
        if attr == nil and model then
            attr = model:GetAttribute("Available")
            if attr == nil then
                attr = model:GetAttribute("available")
            end
        end

        if attr ~= nil then
            if not (attr == true or attr == "true" or attr == 1) then
                return false
            end
        end

        if checkYield then
            local yieldVal, hasYield = manatite.getGrazeTargetYield(targetPart, model)
            if hasYield and yieldVal <= 0 then
                return false
            end
        end

        return true
    end

    function manatite.isAvailable(target, model)
        return isOreAvailable(target, model, true)
    end

    function manatite.getPayload(modelName)
        local cached = manatite.payloadCache[modelName]
        if cached then return cached end

        local payload
        if string.find(modelName, "^Manatite_SeaMaze_") then
            payload = modelName
        else
            local suffix = string.match(modelName, "^Manatite_(.+)$")
            if suffix then
                payload = "Manatite_SeaMaze_" .. suffix
            else
                local tag = string.match(modelName, "^Manatite[_-]?(.*)$")
                if tag and tag ~= "" then
                    payload = "Manatite_SeaMaze_" .. tag
                else
                    payload = "Manatite_SeaMaze_" .. modelName
                end
            end
        end

        manatite.payloadCache[modelName] = payload
        return payload
    end

    local function cleanupOreBlacklist(oreState, now)
        if now - oreState.lastBlacklistCleanup > 10 then
            oreState.lastBlacklistCleanup = now
            for model, timestamp in pairs(oreState.blacklist) do
                if not model or not model.Parent or (now - timestamp > 20) then
                    oreState.blacklist[model] = nil
                end
            end
        end
    end

    function manatite.cleanupBlacklist(now)
        cleanupOreBlacklist(manatite, now)
    end

    function isPositionNearThreatMob(pos, distSq)
        if not pos then return false end
        distSq = distSq or (dodge.manatiteThreatRadiusSq or 225)
        for _, mob in ipairs(cache.activeAuraMobs) do
            if mob.Parent and dodge.isMobAlive(mob) then
                local mobPos = dodge.getMobAttackOrigin(mob)
                if mobPos and get3DDistanceSq(pos, mobPos) <= distSq then
                    return true
                end
            end
        end
        return false
    end

    manatite.isPositionNearMob = isPositionNearThreatMob

    local function findNextOreCandidate(oreState, getTargetFn, checkYield, searchOrigin, avoidMobs)
        local models = oreState.getModels()
        if not models or #models == 0 then return nil, nil end

        local now = os.clock()
        local origin = searchOrigin or getRootPos(root) or Vector3.zero
        local requireSafe = (avoidMobs == true) or (avoidMobs == nil and dodge.retreatOnThreat)

        local safeCandidates = {}
        local allCandidates = {}

        for _, model in ipairs(models) do
            if model.Parent then
                local blacklistedAt = oreState.blacklist[model]
                if not blacklistedAt or (now - blacklistedAt > 20) then
                    local target = getTargetFn(model)
                    if target and oreState.isAvailable(target, model) then
                        local isNear = isPositionNearThreatMob(target.Position, dodge.manatiteThreatRadiusSq or 225)
                        local item = {
                            model = model,
                            target = target,
                            isNearMob = isNear,
                            distSq = get3DDistanceSq(origin, target.Position),
                            yield = (checkYield and oreState.order == "Largest Crystal Yield") and oreState.getGrazeTargetYield(target, model) or 0
                        }
                        table.insert(allCandidates, item)
                        if not isNear then
                            table.insert(safeCandidates, item)
                        end
                    end
                end
            end
        end

        local pool = (requireSafe and #safeCandidates > 0) and safeCandidates or allCandidates
        if #pool == 0 then return nil, nil end

        if oreState.order == "Alphabetical (A-Z)" then
            table.sort(pool, function(a, b) return a.model.Name < b.model.Name end)
            return pool[1].model, pool[1].target
        elseif checkYield and oreState.order == "Largest Crystal Yield" then
            table.sort(pool, function(a, b)
                if a.yield ~= b.yield then return a.yield > b.yield end
                if a.distSq ~= b.distSq then return a.distSq < b.distSq end
                return a.model.Name < b.model.Name
            end)
            return pool[1].model, pool[1].target
        else
            table.sort(pool, function(a, b)
                return a.distSq < b.distSq
            end)
            return pool[1].model, pool[1].target
        end
    end

    function manatite.findNext(searchOrigin, avoidMobs)
        return findNextOreCandidate(manatite, manatite.getGrazeTarget, true, searchOrigin, avoidMobs)
    end

    local function teleportToOreNode(oreState, targetPart, model)
        if not root or not char or not targetPart or not targetPart.Parent then return end

        local targetPos = targetPart.Position + Vector3.new(0, oreState.heightOffset, 0)
        local modelPos = model and model:GetPivot().Position or targetPart.Position
        local lookDir = Vector3.new(modelPos.X - targetPos.X, 0, modelPos.Z - targetPos.Z)
        local targetCFrame = (lookDir.Magnitude > 0.5) and CFrame.lookAt(targetPos, targetPos + lookDir.Unit) or CFrame.new(targetPos)

        char:PivotTo(targetCFrame)
        root.CFrame = targetCFrame
        hub.ground.heldAt = os.clock()
        stopCharacterVelocity()

        for _, part in ipairs(charBaseParts) do
            part.AssemblyLinearVelocity = Vector3.zero
            part.AssemblyAngularVelocity = Vector3.zero
        end

        if humanoid then
            humanoid:Move(Vector3.zero, false)
        end
    end

    function manatite.teleport(grazeTarget, model)
        teleportToOreNode(manatite, grazeTarget, model)
    end

    local function retreatOreNode(oreState, isMithril, title, content, now, rootPos)
        local currentModel = oreState.model
        if currentModel then
            oreState.blacklist[currentModel] = now
        end

        oreState.model = nil
        if isMithril then
            oreState.orePart = nil
        else
            oreState.target = nil
        end
        oreState.payload = nil

        if root then
            pcall(function() root.Anchored = false end)
        end

        local nextModel, nextPart = oreState.findNext(rootPos or getRootPos(root), true)
        if nextModel and nextPart then
            oreState.model = nextModel
            if isMithril then
                oreState.orePart = nextPart
            else
                oreState.target = nextPart
            end
            oreState.payload = oreState.getPayload(nextModel.Name)
            oreState.startTime = now
            oreState.teleport(nextPart, nextModel)
            oreState.lastTeleportTime = now
            oreState.lastChompTime = 0
            oreState.lastSearchTime = now

            if dodge.notifyOnDodge and Window and Window.Notify then
                Window:Notify({
                    Title = title,
                    Content = content,
                    Duration = 2,
                })
            end
            return true
        end
        return false
    end

    function manatite.retreatToSafeCrystal(now, rootPos)
        return retreatOreNode(manatite, false, "Manatite Retreat", "Spiders nearby! Relocated to a safe crystal.", now, rootPos)
    end

    -- Mithril Ore Farm Helpers (Crystal Geode Ores)
    function mithril.getFolder()
        if mithril.cachedFolder and mithril.cachedFolder.Parent then
            return mithril.cachedFolder
        end

        -- 1. Direct path: resources.CrystalGeodeOres (O(1))
        local res = getResourcesFolder()
        if res then
            local geode = res:FindFirstChild("CrystalGeodeOres")
            if geode then
                mithril.cachedFolder = geode
                return geode
            end
        end

        -- 2. Direct path via CowWorld (O(1))
        local cowWorld = cache.cowWorldRef
        if not cowWorld or not cowWorld.Parent then
            cowWorld = workspace:FindFirstChild("CowWorld")
            cache.cowWorldRef = cowWorld
        end
        if cowWorld then
            local rafting = cowWorld:FindFirstChild("FjordRafting")
            if rafting then
                local geode = rafting:FindFirstChild("CrystalGeodeOres")
                if geode then
                    mithril.cachedFolder = geode
                    return geode
                end
            end
            local directGeode = cowWorld:FindFirstChild("CrystalGeodeOres")
            if directGeode then
                mithril.cachedFolder = directGeode
                return directGeode
            end
        end

        local topGeode = workspace:FindFirstChild("CrystalGeodeOres")
        if topGeode then
            mithril.cachedFolder = topGeode
            return topGeode
        end

        -- 3. Throttled deep search (at most once every 2.0s to avoid frame freezing)
        local now = os.clock()
        if not mithril.lastFolderSearch or (now - mithril.lastFolderSearch >= 2.0) then
            mithril.lastFolderSearch = now
            if res then
                local geode = res:FindFirstChild("CrystalGeodeOres", true)
                if geode then
                    mithril.cachedFolder = geode
                    return geode
                end
            end
            if cowWorld then
                local rafting = cowWorld:FindFirstChild("FjordRafting", true)
                if rafting then
                    local geode = rafting:FindFirstChild("CrystalGeodeOres", true)
                    if geode then
                        mithril.cachedFolder = geode
                        return geode
                    end
                end
                local directGeode = cowWorld:FindFirstChild("CrystalGeodeOres", true)
                if directGeode then
                    mithril.cachedFolder = directGeode
                    return directGeode
                end
            end
            local geode = workspace:FindFirstChild("CrystalGeodeOres", true)
            if geode then
                mithril.cachedFolder = geode
                return geode
            end
        end

        return nil
    end

    function mithril.getModels()
        local now = os.clock()
        local folder = mithril.getFolder()
        if folder and (now - mithril.lastCacheTime > 2 or #mithril.cachedModels == 0) then
            mithril.lastCacheTime = now
            local rawChildren = folder:GetChildren()
            local list = {}
            for _, child in ipairs(rawChildren) do
                if string.find(string.lower(child.Name), "mithril") then
                    table.insert(list, child)
                end
            end
            if #list == 0 and #rawChildren > 0 then
                mithril.cachedModels = rawChildren
            else
                mithril.cachedModels = list
            end
        end
        return mithril.cachedModels
    end

    function mithril.getOrePart(model)
        if not model or not model.Parent then return nil end
        local ore = model:FindFirstChild("Ore")
        if ore and ore:IsA("BasePart") then
            return ore
        end
        local recursiveOre = model:FindFirstChild("Ore", true)
        if recursiveOre and recursiveOre:IsA("BasePart") then
            return recursiveOre
        end
        if model:IsA("BasePart") then
            return model
        end
        return model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart")
    end

    function mithril.isAvailable(orePart, model)
        return isOreAvailable(orePart, model, false)
    end

    function mithril.getPayload(modelName)
        local cached = mithril.payloadCache[modelName]
        if cached then return cached end

        local payload
        if string.find(modelName, "^Cavern_Ore_") then
            payload = modelName
        else
            local oreType, id = string.match(modelName, "^(MithrilOre)_?(%d+)$")
            if oreType and id then
                payload = "Cavern_Ore_" .. oreType .. "_" .. id
            else
                local prefix, numId = string.match(modelName, "^(.-)(%d+)$")
                if prefix and numId and prefix ~= "" then
                    prefix = string.gsub(prefix, "_$", "")
                    payload = "Cavern_Ore_" .. prefix .. "_" .. numId
                else
                    payload = "Cavern_Ore_" .. modelName
                end
            end
        end

        mithril.payloadCache[modelName] = payload
        return payload
    end

    function mithril.cleanupBlacklist(now)
        cleanupOreBlacklist(mithril, now)
    end

    mithril.isPositionNearMob = isPositionNearThreatMob

    function mithril.findNext(searchOrigin, avoidMobs)
        return findNextOreCandidate(mithril, mithril.getOrePart, false, searchOrigin, avoidMobs)
    end

    function mithril.retreatToSafeOre(now, rootPos)
        return retreatOreNode(mithril, true, "Mithril Retreat", "Spiders nearby! Relocated to safe ore.", now, rootPos)
    end

    function mithril.teleport(orePart, model)
        teleportToOreNode(mithril, orePart, model)
    end
end

-- Gets the cached attacking part (Head for snakes, CavernBodyVisual for spiders)
function dodge.getMobAttackOriginPart(mob)
    if not mob or not mob.Parent then
        cache.mobAttackOriginPart[mob] = nil
        return nil
    end
    local cached = cache.mobAttackOriginPart[mob]
    if cached and cached.Parent and cached:IsDescendantOf(mob) then
        return cached
    end

    local head = mob:FindFirstChild("Head")
    if head and head:IsA("BasePart") then
        cache.mobAttackOriginPart[mob] = head
        return head
    end

    local visual = mob:FindFirstChild("CavernBodyVisual")
    if visual then
        if visual:IsA("BasePart") then
            cache.mobAttackOriginPart[mob] = visual
            return visual
        elseif visual:IsA("Model") then
            local primary = visual.PrimaryPart or visual:FindFirstChildWhichIsA("BasePart")
            if primary then
                cache.mobAttackOriginPart[mob] = primary
                return primary
            end
        end
    end

    if mob:IsA("BasePart") then
        cache.mobAttackOriginPart[mob] = mob
        return mob
    elseif mob:IsA("Model") then
        local primary = mob.PrimaryPart or mob:FindFirstChildWhichIsA("BasePart")
        if primary then
            cache.mobAttackOriginPart[mob] = primary
            return primary
        end
    end

    return nil
end

function dodge.getMobAttackOrigin(mob)
    local part = dodge.getMobAttackOriginPart(mob)
    if part then
        return part.Position
    end
    if mob:IsA("Model") then
        return mob:GetPivot().Position
    end
    return mob.Position
end

-- Checks if there is an unobstructed line of sight (no walls, terrain, or solid geometry) between origin and mob
function dodge.hasLineOfSight(origin, mobPos, mob)
    if not origin or not mobPos or not mob then return false end

    local dir = mobPos - origin
    local dist = dir.Magnitude
    if dist < 0.5 then return true end

    local hit = workspace:Raycast(origin, dir, raycastParams)
    if not hit then
        return true
    end

    if hit.Instance and hit.Instance:IsDescendantOf(mob) then
        return true
    end

    -- If the hit part is non-collidable and translucent/transparent (e.g. grass, aura effects, zone triggers)
    -- cast a second ray from beyond the hit part
    if hit.Instance and not hit.Instance.CanCollide and (hit.Instance.Transparency > 0.4 or not hit.Instance.CastShadow) then
        local hitPos = hit.Position + (dir.Unit * 0.1)
        local remainingDir = mobPos - hitPos
        if remainingDir.Magnitude > 0.2 then
            local nextHit = workspace:Raycast(hitPos, remainingDir, raycastParams)
            if not nextHit or (nextHit.Instance and nextHit.Instance:IsDescendantOf(mob)) then
                return true
            end
        end
    end

    return false
end

-- Validates whether a mob is physically alive (O(1) checks, zero GetDescendants)
function dodge.isMobAlive(mob)
    if not mob or not mob.Parent then
        cache.mobHumanoid[mob] = nil
        return false
    end
    -- Raid mob = the actor's invisible PrimaryPart; life is its Health attribute
    if fieldraid.isRaidMob(mob) then
        return fieldraid.mobAlive(mob)
    end

    -- Check Humanoid health if mob is rigged with a humanoid
    local hum = cache.mobHumanoid[mob]
    if hum == nil then
        hum = mob:FindFirstChildWhichIsA("Humanoid") or false
        cache.mobHumanoid[mob] = hum
    end
    if hum and hum.Parent and hum.Health <= 0 then
        return false
    end

    -- Check death attributes
    if mob:GetAttribute("Dead") == true or mob:GetAttribute("Alive") == false then
        return false
    end
    if mob:FindFirstChild("Dead") then
        return false
    end

    -- Check transparency: check attack part or primary part (eliminates GetDescendants)
    local checkPart = dodge.getMobAttackOriginPart(mob)
    if checkPart and checkPart.Parent and checkPart.Transparency < 0.9 then
        return true
    end

    local visual = mob:FindFirstChild("CavernBodyVisual")
    if visual then
        if visual:IsA("BasePart") and visual.Transparency < 0.9 then
            return true
        elseif visual:IsA("Model") then
            for _, p in ipairs(visual:GetChildren()) do
                if p:IsA("BasePart") and p.Transparency < 0.9 then
                    return true
                end
            end
        end
    end

    if mob:IsA("BasePart") then
        return mob.Transparency < 0.9
    elseif mob:IsA("Model") then
        local primary = mob.PrimaryPart
        if primary and primary.Transparency < 0.9 then
            return true
        end
        for _, part in ipairs(mob:GetChildren()) do
            if part:IsA("BasePart") and part.Transparency < 0.9 then
                return true
            end
        end
    end

    return false
end

-- Finds CavernAttackWarning with weak caching and 0.5s throttled retries
function dodge.findAttackWarning(mob)
    if not mob or not mob.Parent then
        cache.mobWarning[mob] = nil
        cache.mobWarningCheckTime[mob] = nil
        return nil
    end

    local cached = cache.mobWarning[mob]
    if cached then
        if cached.Parent and cached:IsDescendantOf(mob) then
            return cached
        else
            cache.mobWarning[mob] = nil
        end
    end

    local now = os.clock()
    local lastCheck = cache.mobWarningCheckTime[mob]
    if lastCheck and (now - lastCheck < 0.5) then
        return nil
    end
    cache.mobWarningCheckTime[mob] = now

    -- Fast path for snakes: Head.CavernAttackWarning
    local head = mob:FindFirstChild("Head")
    if head then
        local w = head:FindFirstChild("CavernAttackWarning")
        if w then
            cache.mobWarning[mob] = w
            return w
        end
    end

    -- Fast path for spiders: CavernBodyVisual.CavernAttackWarning
    local visual = mob:FindFirstChild("CavernBodyVisual")
    if visual then
        local w = visual:FindFirstChild("CavernAttackWarning")
        if w then
            cache.mobWarning[mob] = w
            return w
        end
    end

    -- Direct child check strictly for CavernAttackWarning
    local direct = mob:FindFirstChild("CavernAttackWarning")
    if direct then
        cache.mobWarning[mob] = direct
        return direct
    end

    -- Recursive search strictly for CavernAttackWarning
    local recursive = mob:FindFirstChild("CavernAttackWarning", true)
    if recursive then
        cache.mobWarning[mob] = recursive
        return recursive
    end

    return nil
end

-- Checks if CavernAttackWarning (BillboardGui) is actively enabled via its "Enabled" attribute
function dodge.isWarningActive(warning, mob)
    if not warning or not warning.Parent then return false end

    -- Must be strictly named CavernAttackWarning (prevents any false positives)
    if warning.Name ~= "CavernAttackWarning" and not string.find(warning.Name, "AttackWarning", 1, true) then
        return false
    end

    -- 1. Check the "Enabled" attribute directly on CavernAttackWarning (Primary)
    local attr = warning:GetAttribute("Enabled")
    if attr == nil then
        attr = warning:GetAttribute("enabled")
    end
    if attr ~= nil then
        return attr == true
    end

    -- 2. Check the "Enabled" attribute on the mob or parent part
    if mob then
        local mobAttr = mob:GetAttribute("Enabled") or mob:GetAttribute("enabled")
        if mobAttr ~= nil then
            return mobAttr == true
        end
    end

    if warning.Parent then
        local parentAttr = warning.Parent:GetAttribute("Enabled") or warning.Parent:GetAttribute("enabled")
        if parentAttr ~= nil then
            return parentAttr == true
        end
    end

    -- 3. Fallback: Check BillboardGui.Enabled property
    if warning:IsA("BillboardGui") then
        return warning.Enabled == true
    end

    return false
end

-- Reads current hearts/health attribute from LocalPlayer, Character, or Humanoid
function dodge.getLocalPlayerHearts()
    if plr then
        for _, attr in ipairs({"Hearts", "hearts", "Heart", "heart", "Health", "health"}) do
            local val = plr:GetAttribute(attr)
            if typeof(val) == "number" then return val, attr end
        end
    end
    if char then
        for _, attr in ipairs({"Hearts", "hearts", "Heart", "heart", "Health", "health"}) do
            local val = char:GetAttribute(attr)
            if typeof(val) == "number" then return val, attr end
        end
    end
    if humanoid and typeof(humanoid.Health) == "number" then
        return humanoid.Health, "HumanoidHealth"
    end
    return nil, nil
end

-- Reads max/normal hearts attribute from LocalPlayer, Character, or Humanoid
function dodge.getLocalPlayerMaxHearts()
    if plr then
        for _, attr in ipairs({"MaxHearts", "maxHearts", "NormalHearts", "normalHearts", "MaxHealth", "maxHealth"}) do
            local val = plr:GetAttribute(attr)
            if typeof(val) == "number" then return val end
        end
    end
    if char then
        for _, attr in ipairs({"MaxHearts", "maxHearts", "NormalHearts", "normalHearts", "MaxHealth", "maxHealth"}) do
            local val = char:GetAttribute(attr)
            if typeof(val) == "number" then return val end
        end
    end
    if humanoid and typeof(humanoid.MaxHealth) == "number" and humanoid.MaxHealth > 0 then
        return humanoid.MaxHealth
    end
    return nil
end

-- Reads current armor attribute or value from LocalPlayer or Character
function dodge.getLocalPlayerArmor()
    if plr then
        for _, attr in ipairs({"Armor", "armor", "Shield", "shield", "ArmorHealth", "armorHealth", "CurrentArmor", "currentArmor"}) do
            local val = plr:GetAttribute(attr)
            if typeof(val) == "number" then return val, attr end
        end
        for _, name in ipairs({"Armor", "armor", "Shield", "shield"}) do
            local obj = plr:FindFirstChild(name)
            if obj and obj:IsA("ValueBase") and typeof(obj.Value) == "number" then
                return obj.Value, name
            end
        end
    end
    if char then
        for _, attr in ipairs({"Armor", "armor", "Shield", "shield", "ArmorHealth", "armorHealth", "CurrentArmor", "currentArmor"}) do
            local val = char:GetAttribute(attr)
            if typeof(val) == "number" then return val, attr end
        end
        for _, name in ipairs({"Armor", "armor", "Shield", "shield"}) do
            local obj = char:FindFirstChild(name)
            if obj and obj:IsA("ValueBase") and typeof(obj.Value) == "number" then
                return obj.Value, name
            end
        end
    end
    return nil, nil
end

-- Reads max/normal armor attribute from LocalPlayer or Character
function dodge.getLocalPlayerMaxArmor()
    if plr then
        for _, attr in ipairs({"MaxArmor", "maxArmor", "NormalArmor", "normalArmor", "MaxShield", "maxShield"}) do
            local val = plr:GetAttribute(attr)
            if typeof(val) == "number" then return val end
        end
        for _, name in ipairs({"MaxArmor", "maxArmor", "NormalArmor", "normalArmor", "MaxShield", "maxShield"}) do
            local obj = plr:FindFirstChild(name)
            if obj and obj:IsA("ValueBase") and typeof(obj.Value) == "number" then
                return obj.Value
            end
        end
    end
    if char then
        for _, attr in ipairs({"MaxArmor", "maxArmor", "NormalArmor", "normalArmor", "MaxShield", "maxShield"}) do
            local val = char:GetAttribute(attr)
            if typeof(val) == "number" then return val end
        end
        for _, name in ipairs({"MaxArmor", "maxArmor", "NormalArmor", "normalArmor", "MaxShield", "maxShield"}) do
            local obj = char:FindFirstChild(name)
            if obj and obj:IsA("ValueBase") and typeof(obj.Value) == "number" then
                return obj.Value
            end
        end
    end
    return nil
end

-- Calculates an unobstructed, safe surface retreat position avoiding walls, rocks, and cave ceilings
function dodge.findSafeDodgePosition(originPos, preCFrame, away2D, maxDist, preferredAngle, attackingMob)
    if not originPos or not preCFrame or not away2D then return nil, 0, nil end

    local filterList = {char}
    if attackingMob and attackingMob.Parent then
        table.insert(filterList, attackingMob)
    end

    local dodgeRayParams = RaycastParams.new()
    dodgeRayParams.FilterType = Enum.RaycastFilterType.Exclude
    dodgeRayParams.FilterDescendantsInstances = filterList

    -- Sample current floor height to preserve relative humanoid root elevation
    local groundSample = workspace:Raycast(originPos + Vector3.new(0, 1, 0), Vector3.new(0, -6, 0), dodgeRayParams)
    local rootHeightOffset = groundSample and (originPos.Y - groundSample.Position.Y) or 2.8
    if rootHeightOffset < 1.0 or rootHeightOffset > 5.0 then
        rootHeightOffset = 2.8
    end

    local rayOrigin = originPos + Vector3.new(0, 0.5, 0)

    -- Build candidate escape angles (preferred angle first, then radial spread up to 135 deg)
    local candidateAngles = {}
    if preferredAngle and preferredAngle > 0 then
        table.insert(candidateAngles, preferredAngle)
        table.insert(candidateAngles, -preferredAngle)
    end

    for _, ang in ipairs({0, 30, -30, 45, -45, 60, -60, 75, -75, 90, -90, 115, -115, 135, -135}) do
        if not preferredAngle or preferredAngle <= 0 or (math.abs(ang - preferredAngle) > 0.01 and math.abs(ang + preferredAngle) > 0.01) then
            table.insert(candidateAngles, ang)
        end
    end

    local bestCandidate = nil
    local bestScore = -math.huge

    for _, angle in ipairs(candidateAngles) do
        local rad = math.rad(angle)
        local cosA = math.cos(rad)
        local sinA = math.sin(rad)
        local candDir = Vector3.new(away2D.X * cosA - away2D.Z * sinA, 0, away2D.X * sinA + away2D.Z * cosA)

        if candDir.Magnitude > 0.01 then
            candDir = candDir.Unit

            -- 1. Horizontal obstacle & wall clearance check (with stepped distances for narrow caves)
            local wallHit = workspace:Raycast(rayOrigin, candDir * maxDist, dodgeRayParams)
            local clearDist
            if wallHit then
                clearDist = wallHit.Distance - 1.5
            else
                clearDist = maxDist
            end

            -- Require at least 2.0 studs of clear travel to permit cave nooks and corridors
            if clearDist >= 2.0 then
                local testDest = originPos + (candDir * clearDist)

                -- 2. Destination floor check (cast down from +2 studs to prevent clipping cave ceilings)
                local floorHit = workspace:Raycast(testDest + Vector3.new(0, 2.0, 0), Vector3.new(0, -10, 0), dodgeRayParams)
                if floorHit and floorHit.Material ~= Enum.Material.Water then -- the river carries the cow off and kills it
                    local destRootY = floorHit.Position.Y + rootHeightOffset

                    -- Discard extreme vertical drops or mountain climbs (> 8 studs)
                    if math.abs(destRootY - originPos.Y) <= 8.0 then
                        local finalRootPos = Vector3.new(testDest.X, destRootY, testDest.Z)

                        -- 3. Ceiling headroom verification (require 2.5 studs clearance for low cave ceilings)
                        local ceilHit = workspace:Raycast(finalRootPos, Vector3.new(0, 2.5, 0), dodgeRayParams)
                        if not ceilHit then
                            -- 4. Line of sight check from current position to destination
                            local pathVec = (finalRootPos + Vector3.new(0, 0.5, 0)) - rayOrigin
                            local pathHit = workspace:Raycast(rayOrigin, pathVec, dodgeRayParams)
                            if not pathHit or pathHit.Distance >= (pathVec.Magnitude - 1.5) then
                                -- 5. Score candidate: prioritize travel distance and alignment away from threat
                                local dot = candDir:Dot(away2D)
                                local score = clearDist * (1.0 + math.max(0, dot))
                                if preferredAngle and preferredAngle > 0 and (math.abs(angle - preferredAngle) < 0.01 or math.abs(angle + preferredAngle) < 0.01) then
                                    score = score * 1.15
                                end

                                if score > bestScore then
                                    bestScore = score
                                    bestCandidate = {
                                        cframe = CFrame.new(finalRootPos) * preCFrame.Rotation,
                                        distance = clearDist,
                                        direction = candDir,
                                    }
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    if bestCandidate then
        return bestCandidate.cframe, bestCandidate.distance, bestCandidate.direction
    end

    return nil, 0, nil
end

-- @file 14-spiders.lua
-- Simulates an interaction keypress ('E') without blocking the render/heartbeat loop
local function pressE()
    if cache.isEPressed then return end
    cache.isEPressed = true
    pcall(function()
        if successVIM and VirtualInput then
            VirtualInput:SendKeyEvent(true, Enum.KeyCode.E, false, game)
        elseif keypress then
            keypress(0x45)
        elseif VirtualUser then
            VirtualUser:CaptureController()
            VirtualUser:SetKeyDown("0x65")
        end
    end)
    task.spawn(function()
        task.wait(0.04)
        pcall(function()
            if successVIM and VirtualInput then
                VirtualInput:SendKeyEvent(false, Enum.KeyCode.E, false, game)
            elseif keyrelease then
                keyrelease(0x45)
            elseif VirtualUser then
                VirtualUser:SetKeyUp("0x65")
            end
        end)
        cache.isEPressed = false
    end)
end

-- Checks for an identifier number on Mithril cave spiders if present (e.g. 200809)
function cache.findSpiderIdentifier(mob)
    if not mob then return nil end
    local cached = cache.spiderIdentifier[mob]
    if cached ~= nil and cached ~= false then return cached end

    -- Check persistent JSON data loaded from workspace (Path, Position proximity, Name)
    if spiderLogger and spiderLogger.resolveSpiderIdentifier then
        local fromJson = spiderLogger.resolveSpiderIdentifier(mob)
        if fromJson then
            cache.spiderIdentifier[mob] = fromJson
            return fromJson
        end
    end

    for _, attr in ipairs({"Id", "ID", "Identifier", "MobId", "SpiderId", "Index", "Number", "SpawnId", "NetworkId", "ServerId", "TargetId", "UID", "UUID", "EntityId"}) do
        local val = mob:GetAttribute(attr)
        if val ~= nil and tostring(val) ~= "" then
            local str = tostring(val)
            cache.spiderIdentifier[mob] = str
            if spiderLogger and spiderLogger.recordIdentifier then
                spiderLogger.recordIdentifier(str, "Attribute", mob)
            end
            return str
        end
    end

    for attrName, attrVal in pairs(mob:GetAttributes()) do
        if typeof(attrVal) == "number" or (typeof(attrVal) == "string" and string.match(attrVal, "^%d%d%d+$")) then
            local str = tostring(attrVal)
            cache.spiderIdentifier[mob] = str
            if spiderLogger and spiderLogger.recordIdentifier then
                spiderLogger.recordIdentifier(str, "AttributeValue", mob)
            end
            return str
        end
    end

    for _, child in ipairs(mob:GetChildren()) do
        if child:IsA("ValueBase") then
            local val = child.Value
            if val and tostring(val) ~= "" then
                local str = tostring(val)
                cache.spiderIdentifier[mob] = str
                if spiderLogger and spiderLogger.recordIdentifier then
                    spiderLogger.recordIdentifier(str, "ChildValue", mob)
                end
                return str
            end
        end
    end

    local visual = mob:FindFirstChild("CavernBodyVisual") or mob:FindFirstChild("Head") or mob.PrimaryPart
    if visual then
        for _, attr in ipairs({"Id", "ID", "Identifier", "MobId", "SpiderId", "Index", "Number", "SpawnId", "NetworkId"}) do
            local val = visual:GetAttribute(attr)
            if val ~= nil and tostring(val) ~= "" then
                local str = tostring(val)
                cache.spiderIdentifier[mob] = str
                if spiderLogger and spiderLogger.recordIdentifier then
                    spiderLogger.recordIdentifier(str, "VisualAttribute", mob)
                end
                return str
            end
        end
        for attrName, attrVal in pairs(visual:GetAttributes()) do
            if typeof(attrVal) == "number" or (typeof(attrVal) == "string" and string.match(attrVal, "^%d%d%d+$")) then
                local str = tostring(attrVal)
                cache.spiderIdentifier[mob] = str
                if spiderLogger and spiderLogger.recordIdentifier then
                    spiderLogger.recordIdentifier(str, "VisualAttributeValue", mob)
                end
                return str
            end
        end
    end

    pcall(function()
        local CollectionService = game:GetService("CollectionService")
        for _, tag in ipairs(CollectionService:GetTags(mob)) do
            local num = string.match(tag, "(%d%d%d+)")
            if num then
                cache.spiderIdentifier[mob] = num
                if spiderLogger and spiderLogger.recordIdentifier then
                    spiderLogger.recordIdentifier(num, "Tag", mob)
                end
                return num
            end
        end
    end)

    local numMatch = string.match(mob.Name, "(%d%d%d+)")
    if numMatch and #numMatch >= 4 then
        cache.spiderIdentifier[mob] = numMatch
        if spiderLogger and spiderLogger.recordIdentifier then
            spiderLogger.recordIdentifier(numMatch, "NameDigits", mob)
        end
        return numMatch
    end

    cache.spiderIdentifier[mob] = false
    return nil
end

function cache.getMithrilCaveSpidersFolder()
    if cache.cachedMithrilCaveFolder and cache.cachedMithrilCaveFolder.Parent then
        return cache.cachedMithrilCaveFolder
    end
    local resources = getResourcesFolder()
    if resources then
        local folder = resources:FindFirstChild("MithrilCaveSpiders")
        if folder then
            cache.cachedMithrilCaveFolder = folder
            return folder
        end
    end
    local cowWorld = cache.cowWorldRef and cache.cowWorldRef.Parent and cache.cowWorldRef or workspace:FindFirstChild("CowWorld")
    if cowWorld then
        local folder = cowWorld:FindFirstChild("MithrilCaveSpiders")
        if folder then
            cache.cachedMithrilCaveFolder = folder
            return folder
        end
    end
    local topFolder = workspace:FindFirstChild("MithrilCaveSpiders")
    if topFolder then
        cache.cachedMithrilCaveFolder = topFolder
        return topFolder
    end

    local now = os.clock()
    if not cache.lastSpiderFolderSearch or (now - cache.lastSpiderFolderSearch >= 3.0) then
        cache.lastSpiderFolderSearch = now
        if cowWorld then
            local folder = cowWorld:FindFirstChild("MithrilCaveSpiders", true)
            if folder then
                cache.cachedMithrilCaveFolder = folder
                return folder
            end
        end
        local folder = workspace:FindFirstChild("MithrilCaveSpiders", true)
        if folder then
            cache.cachedMithrilCaveFolder = folder
            return folder
        end
    end
    return nil
end

function dodge.isSpiderMobInstance(instance)
    if not (instance:IsA("Model") or instance:IsA("BasePart")) then return false end
    local name = instance.Name
    if name == "Mama Spider" or string.find(name, "FjordSpider", 1, true) then
        return true
    end
    if string.find(name, "Spider", 1, true) and not string.find(name, "Chamber", 1, true) then
        return true
    end
    return false
end

function dodge.isMithrilCaveMob(mob)
    if not mob then return false end
    if cache.mithrilCaveMobSet[mob] then return true end
    local mFolder = cache.getMithrilCaveSpidersFolder()
    if mFolder and mob:IsDescendantOf(mFolder) then
        cache.mithrilCaveMobSet[mob] = true
        return true
    end
    local name = mob.Name
    if string.find(name, "FjordSpider", 1, true) or name == "Mama Spider" or string.find(name, "Mama", 1, true) then
        return true
    end
    return false
end

-- Recursively collects living spiders from Mithril Cave chambers and rooms
function dodge.collectSpidersFromChamber(chamber)
    if not chamber then return end
    if dodge.isSpiderMobInstance(chamber) then
        if dodge.isMobAlive(chamber) and not cache.mithrilCaveMobSet[chamber] then
            table.insert(cache.activeAuraMobs, chamber)
            cache.mithrilCaveMobSet[chamber] = true
        end
        return
    end

    for _, child in ipairs(chamber:GetChildren()) do
        if dodge.isSpiderMobInstance(child) then
            if dodge.isMobAlive(child) and not cache.mithrilCaveMobSet[child] then
                table.insert(cache.activeAuraMobs, child)
                cache.mithrilCaveMobSet[child] = true
            end
        elseif child:IsA("Folder") or child:IsA("Configuration") or child:IsA("Model") then
            dodge.collectSpidersFromChamber(child)
        end
    end
end

-- @file 15-fishing.lua
-- ==========================
-- FISHING RIPPLE TRACKING (Zero Allocation & Leak-Free)
-- ==========================
function cache.registerRipple(ripple)
    if not ripple or not ripple.Parent then return end
    if not string.find(ripple.Name, "FishingWaterRipples", 1, true) then return end
    cache.activeRipples[ripple] = true
end

function cache.unregisterRipple(ripple)
    if ripple then
        cache.activeRipples[ripple] = nil
        cache.ripplePos[ripple] = nil
    end
end

function cache.cleanupRippleTracking()
    for _, conn in ipairs(cache.rippleConnections) do
        pcall(function() conn:Disconnect() end)
    end
    table.clear(cache.rippleConnections)
    table.clear(cache.activeRipples)
    table.clear(cache.ripplePos)
end

function cache.initRippleTracking()
    cache.cleanupRippleTracking()

    -- 1. Scan direct children / descendants of fishingSpotsFolder (tiny scope: ~50 instances)
    local fFolder = cache.getFishingSpotsFolder()
    if fFolder then
        for _, desc in ipairs(fFolder:GetDescendants()) do
            cache.registerRipple(desc)
        end
        local conn = hub.track(fFolder.DescendantAdded:Connect(cache.registerRipple))
        table.insert(cache.rippleConnections, conn)
        local remConn = hub.track(fFolder.DescendantRemoving:Connect(cache.unregisterRipple))
        table.insert(cache.rippleConnections, remConn)
    end

    -- 2. Scan direct workspace children only (not descendants! ~30 instances)
    for _, child in ipairs(workspace:GetChildren()) do
        cache.registerRipple(child)
    end
    local wsConn = hub.track(workspace.ChildAdded:Connect(cache.registerRipple))
    table.insert(cache.rippleConnections, wsConn)
    local wsRemConn = hub.track(workspace.ChildRemoved:Connect(cache.unregisterRipple))
    table.insert(cache.rippleConnections, wsRemConn)

    -- 3. Scan direct CowWorld children if present (~20 instances)
    local cWorld = cache.cowWorldRef and cache.cowWorldRef.Parent and cache.cowWorldRef or workspace:FindFirstChild("CowWorld")
    if cWorld then
        for _, child in ipairs(cWorld:GetChildren()) do
            cache.registerRipple(child)
        end
        local cwConn = hub.track(cWorld.ChildAdded:Connect(cache.registerRipple))
        table.insert(cache.rippleConnections, cwConn)
        local cwRemConn = hub.track(cWorld.ChildRemoved:Connect(cache.unregisterRipple))
        table.insert(cache.rippleConnections, cwRemConn)
    end
end

-- Lightweight background caching for Aura Mobs (Snakes & Spiders) strictly under their clearings
function cache.cacheBackgroundElements()
    if cache.isCachingBackground then return end
    cache.isCachingBackground = true

    if farm.autoChompMobs or dodge.auto then
        table.clear(cache.activeAuraMobs)
        table.clear(cache.mithrilCaveMobSet)
        local resources = getResourcesFolder()

        if resources then
            for _, clearing in ipairs(resources:GetChildren()) do
                if clearing.Name == "MithrilCaveSpiders" or string.find(clearing.Name, "Spider", 1, true) or string.find(clearing.Name, "Cave", 1, true) then
                    for _, chamber in ipairs(clearing:GetChildren()) do
                        dodge.collectSpidersFromChamber(chamber)
                    end
                else
                    for _, v in ipairs(clearing:GetChildren()) do
                        local name = v.Name
                        local isMob = (string.find(name, "Snake", 1, true) or string.find(name, "Spider", 1, true))
                        if isMob and (v:IsA("Model") or v:IsA("BasePart")) then
                            if dodge.isMobAlive(v) then
                                table.insert(cache.activeAuraMobs, v)
                            end
                        end
                    end
                    local name = clearing.Name
                    local isMob = (string.find(name, "Snake", 1, true) or string.find(name, "Spider", 1, true))
                    if isMob and (clearing:IsA("Model") or clearing:IsA("BasePart")) then
                        if dodge.isMobAlive(clearing) and not table.find(cache.activeAuraMobs, clearing) then
                            table.insert(cache.activeAuraMobs, clearing)
                        end
                    end
                end
            end
        end

        local mithrilFolder = cache.getMithrilCaveSpidersFolder()
        if mithrilFolder and (not resources or not resources:FindFirstChild("MithrilCaveSpiders")) then
            for _, chamber in ipairs(mithrilFolder:GetChildren()) do
                dodge.collectSpidersFromChamber(chamber)
            end
        end

        -- Field raid enemies (NorthRiverRaidView actors with CowBiteTargetKind "RaidMob")
        if fieldraid.inRaid() then
            fieldraid.scan(os.clock(), true)
            for _, part in ipairs(fieldraid.mobs) do
                table.insert(cache.activeAuraMobs, part)
            end
        end
    else
        if #cache.activeAuraMobs > 0 then
            table.clear(cache.activeAuraMobs)
        end
        table.clear(cache.mithrilCaveMobSet)
    end

    cache.isCachingBackground = false
end


function cache.getRipplePosition(ripple)
    if not ripple or not ripple.Parent then
        cache.ripplePos[ripple] = nil
        return nil
    end
    local pos = cache.ripplePos[ripple]
    if pos then return pos end
    pos = ripple:IsA("Model") and ripple:GetPivot().Position or (ripple:IsA("BasePart") and ripple.Position)
    if pos then
        cache.ripplePos[ripple] = pos
    end
    return pos
end

function cache.isSpotAvailable(spot)
    if not spot or not spot.Parent then return false end
    local spotPos = cache.getSpotPosition(spot)
    if not spotPos then return false end

    -- 1. Check direct surface on spot first (fastest non-allocating check)
    local directSurface = spot:FindFirstChild("FishingWaterSurface")
    if directSurface and directSurface.Enabled then
        return true
    end

    -- 2. Check direct ripple child on spot
    local directRipple = spot:FindFirstChild("CowFishingWaterRipples") or spot:FindFirstChild("FishingWaterRipples")
    if directRipple and directRipple.Parent then
        local surfaceGui = directRipple:FindFirstChild("FishingWaterSurface")
        if (surfaceGui and surfaceGui.Enabled) or not surfaceGui then
            return true
        end
    end

    -- 3. Check tracked active ripples (within 7 studs squared = 49 or descendant)
    for ripple, _ in pairs(cache.activeRipples) do
        if ripple and ripple.Parent then
            local ripplePos = cache.getRipplePosition(ripple)
            if ripplePos and (get3DDistanceSq(spotPos, ripplePos) <= 49 or ripple:IsDescendantOf(spot)) then
                local surfaceGui = ripple:FindFirstChild("FishingWaterSurface")
                if (surfaceGui and surfaceGui.Enabled) or not surfaceGui then
                    return true
                end
            end
        else
            cache.activeRipples[ripple] = nil
            cache.ripplePos[ripple] = nil
        end
    end

    return false
end

function penESP.update()
    if penESP.show and farm.on and farm.anchorPos then
        if not penESP.visualizer then
            penESP.visualizer = Instance.new("Part")
            penESP.visualizer.Name = "CowPenESP"
            penESP.visualizer.Anchored = true
            penESP.visualizer.CanCollide = false
            penESP.visualizer.Shape = Enum.PartType.Cylinder
            penESP.visualizer.Material = Enum.Material.Neon
            penESP.visualizer.Color = Color3.fromRGB(255, 105, 180)
            penESP.visualizer.Transparency = 0.85
            penESP.visualizer.CastShadow = false
            penESP.visualizer.Parent = workspace
        end
        penESP.visualizer.Size = Vector3.new(0.5, farm.radius * 2, farm.radius * 2)
        penESP.visualizer.CFrame = CFrame.new(farm.anchorPos) * CFrame.Angles(0, 0, math.rad(90))
    else
        if penESP.visualizer then
            pcall(function() penESP.visualizer:Destroy() end)
            penESP.visualizer = nil
        end
    end
end

-- Helper to identify team chest models
do
    local function isTeamChest(inst)
        if not inst then return false end
        -- DescendantAdded fires thousands of times a second (grass): reject on name before IsA / string.lower
        if not string.find(inst.Name, "[Cc][Hh][Ee][Ss][Tt]") then return false end
        if not (inst:IsA("Model") or inst:IsA("BasePart")) then return false end
        local parent = inst.Parent
        if parent and parent:IsA("Model") then
            local pLower = string.lower(parent.Name)
            if string.find(pLower, "teamchest", 1, true) or string.find(pLower, "team_chest", 1, true) then
                return false
            end
        end
        local lowerName = string.lower(inst.Name)
        return string.find(lowerName, "teamchest", 1, true) ~= nil or string.find(lowerName, "team_chest", 1, true) ~= nil
    end

    -- Remove a specific chest ESP visual
    function chestESP.removeVisual(model)
        local visual = chestESP.visuals[model]
        if not visual then return end
        if visual.ancestryConn then
            pcall(function() visual.ancestryConn:Disconnect() end)
        end
        if visual.highlight then
            pcall(function() visual.highlight:Destroy() end)
        end
        if visual.billboard then
            pcall(function() visual.billboard:Destroy() end)
        end
        chestESP.visuals[model] = nil
    end

    -- Cleanup all chest ESP instances
    function chestESP.cleanup()
        if chestESP.espConn then
            pcall(function() chestESP.espConn:Disconnect() end)
            chestESP.espConn = nil
        end
        for model in pairs(chestESP.visuals) do
            chestESP.removeVisual(model)
        end
        table.clear(chestESP.visuals)
        table.clear(chestESP.pending)
    end

    -- Attach ESP to a loaded chest model/part
    function chestESP.attach(trackedChest)
        if not chestESP.show or not trackedChest or not trackedChest.Parent then return end
        if chestESP.visuals[trackedChest] then return end

        local chestPart = trackedChest:IsA("Model") and (trackedChest.PrimaryPart or trackedChest:FindFirstChildWhichIsA("BasePart")) or (trackedChest:IsA("BasePart") and trackedChest)
        if not chestPart then
            chestPart = trackedChest:FindFirstChildWhichIsA("BasePart", true)
        end
        if not chestPart then
            chestESP.pending[trackedChest] = true
            return
        end
        chestESP.pending[trackedChest] = nil

        local highlight = Instance.new("Highlight")
        highlight.Name = "ChestHighlight"
        highlight.Adornee = trackedChest
        highlight.FillColor = Color3.fromRGB(255, 215, 0)
        highlight.FillTransparency = 0.5
        highlight.OutlineColor = Color3.fromRGB(255, 255, 255)
        highlight.OutlineTransparency = 0
        highlight.Parent = trackedChest

        local billboard = Instance.new("BillboardGui")
        billboard.Name = "ChestESPText"
        billboard.Adornee = chestPart
        billboard.Size = UDim2.new(0, 150, 0, 50)
        billboard.StudsOffset = Vector3.new(0, 3, 0)
        billboard.AlwaysOnTop = true

        local textLabel = Instance.new("TextLabel")
        textLabel.Name = "Label"
        textLabel.Size = UDim2.new(1, 0, 1, 0)
        textLabel.BackgroundTransparency = 1
        textLabel.TextColor3 = Color3.fromRGB(255, 215, 0)
        textLabel.TextStrokeTransparency = 0
        textLabel.TextSize = 14
        textLabel.Font = Enum.Font.GothamBold
        local displayName = (trackedChest.Name == "LocalTeamChest" or trackedChest.Name == "TeamChest") and "Team Chest" or trackedChest.Name
        textLabel.Text = "📦 " .. displayName
        textLabel.Parent = billboard

        billboard.Parent = trackedChest

        local visual = {
            highlight = highlight,
            billboard = billboard,
            label = textLabel,
            chestPart = chestPart,
            displayName = displayName,
            lastDist = -1,
            ancestryConn = nil,
        }

        visual.ancestryConn = trackedChest.AncestryChanged:Connect(function(_, parent)
            if not parent then
                chestESP.removeVisual(trackedChest)
            end
        end)

        chestESP.visuals[trackedChest] = visual
    end

    -- Dynamic load/unload watcher for TeamChest models
    function chestESP.update()
        if chestESP.show then
            for _, desc in ipairs(workspace:GetDescendants()) do
                if isTeamChest(desc) then
                    chestESP.attach(desc)
                end
            end

            if not chestESP.descendantAddedConn then
                chestESP.descendantAddedConn = hub.track(workspace.DescendantAdded:Connect(function(desc)
                    if chestESP.show and isTeamChest(desc) then
                        task.wait(0.1)
                        chestESP.attach(desc)
                    end
                end))
            end

            if not chestESP.descendantRemovingConn then
                chestESP.descendantRemovingConn = hub.track(workspace.DescendantRemoving:Connect(function(desc)
                    if chestESP.visuals[desc] then
                        chestESP.removeVisual(desc)
                    end
                end))
            end

            if not chestESP.espConn then
                local lastChestUpdate = 0
                local lastScan = 0
                chestESP.espConn = hub.track(RunService.Heartbeat:Connect(function()
                    if not chestESP.show then
                        chestESP.cleanup()
                        return
                    end
                    local now = os.clock()
                    if now - lastScan > 2.0 then
                        lastScan = now
                        for _, child in ipairs(workspace:GetChildren()) do
                            if isTeamChest(child) and not chestESP.visuals[child] then
                                chestESP.attach(child)
                            end
                        end
                        for pendingChest in pairs(chestESP.pending) do
                            if pendingChest.Parent and not chestESP.visuals[pendingChest] then
                                chestESP.attach(pendingChest)
                            else
                                chestESP.pending[pendingChest] = nil
                            end
                        end
                    end

                    if now - lastChestUpdate > 0.1 then
                        lastChestUpdate = now
                        local rPos = getRootPos(root)
                        if rPos then
                            for trackedChest, visual in pairs(chestESP.visuals) do
                                if not trackedChest or not trackedChest.Parent or not visual.chestPart or not visual.chestPart.Parent then
                                    chestESP.removeVisual(trackedChest)
                                else
                                    local dist = math.floor(get2DDistance(rPos, visual.chestPart.Position))
                                    if dist ~= visual.lastDist then
                                        visual.lastDist = dist
                                        visual.label.Text = "📦 " .. visual.displayName .. "\n[" .. dist .. " studs]"
                                    end
                                end
                            end
                        end
                    end
                end))
            end
        else
            if chestESP.descendantAddedConn then
                pcall(function() chestESP.descendantAddedConn:Disconnect() end)
                chestESP.descendantAddedConn = nil
            end
            if chestESP.descendantRemovingConn then
                pcall(function() chestESP.descendantRemovingConn:Disconnect() end)
                chestESP.descendantRemovingConn = nil
            end
            if chestESP.childAddedConn then
                pcall(function() chestESP.childAddedConn:Disconnect() end)
                chestESP.childAddedConn = nil
            end
            if chestESP.childRemovedConn then
                pcall(function() chestESP.childRemovedConn:Disconnect() end)
                chestESP.childRemovedConn = nil
            end
            chestESP.cleanup()
        end
    end
end

-- @file 16-ore-esp.lua
-- ==========================
-- MANATITE ESP VISUALIZER
-- ==========================
function manatite.cleanupVisuals()
    if manatite.espConn then
        pcall(function() manatite.espConn:Disconnect() end)
        manatite.espConn = nil
    end
    for model, visual in pairs(manatite.visuals) do
        if visual.highlight then pcall(function() visual.highlight:Destroy() end) end
        if visual.billboard then pcall(function() visual.billboard:Destroy() end) end
    end
    table.clear(manatite.visuals)
end

function manatite.updateESP()
    if manatite.showESP then
        if not manatite.espConn then
            local lastEspUpdate = 0
            manatite.espConn = hub.track(RunService.Heartbeat:Connect(function()
                if not manatite.showESP then
                    manatite.cleanupVisuals()
                    return
                end
                local now = os.clock()
                if now - lastEspUpdate > 0.4 then
                    lastEspUpdate = now
                    for model, visual in pairs(manatite.visuals) do
                        if not model or not model.Parent then
                            if visual.highlight then pcall(function() visual.highlight:Destroy() end) end
                            if visual.billboard then pcall(function() visual.billboard:Destroy() end) end
                            manatite.visuals[model] = nil
                        end
                    end
                    local models = manatite.getModels()
                    for _, model in ipairs(models) do
                        if model.Parent then
                            local target = manatite.getGrazeTarget(model)
                            if target then
                                local available = manatite.isAvailable(target, model)
                                local visual = manatite.visuals[model]
                                if not visual then
                                    local highlight = Instance.new("Highlight")
                                    highlight.Name = "ManatiteHighlight"
                                    highlight.Adornee = model
                                    highlight.FillTransparency = 0.5
                                    highlight.OutlineColor = Color3.fromRGB(255, 255, 255)
                                    highlight.OutlineTransparency = 0.2
                                    highlight.Parent = model

                                    local bb = Instance.new("BillboardGui")
                                    bb.Name = "ManatiteESPText"
                                    bb.Adornee = target
                                    bb.Size = UDim2.new(0, 160, 0, 40)
                                    bb.StudsOffset = Vector3.new(0, 2.5, 0)
                                    bb.AlwaysOnTop = true

                                    local lbl = Instance.new("TextLabel")
                                    lbl.Name = "Label"
                                    lbl.Size = UDim2.new(1, 0, 1, 0)
                                    lbl.BackgroundTransparency = 1
                                    lbl.TextStrokeTransparency = 0
                                    lbl.TextSize = 13
                                    lbl.Font = Enum.Font.GothamBold
                                    lbl.Parent = bb
                                    bb.Parent = model

                                    visual = {highlight = highlight, billboard = bb, label = lbl}
                                    manatite.visuals[model] = visual
                                end

                                if visual.highlight and visual.label then
                                    if available then
                                        local yieldVal = manatite.getGrazeTargetYield(target, model)
                                        local yieldSuffix = yieldVal > 0 and (" [" .. yieldVal .. "]") or ""
                                        visual.highlight.FillColor = Color3.fromRGB(0, 220, 255)
                                        visual.label.TextColor3 = Color3.fromRGB(0, 255, 200)
                                        visual.label.Text = "💎 " .. model.Name .. yieldSuffix .. "\n[AVAILABLE]"
                                    else
                                        visual.highlight.FillColor = Color3.fromRGB(120, 120, 120)
                                        visual.label.TextColor3 = Color3.fromRGB(180, 180, 180)
                                        visual.label.Text = "⚪ " .. model.Name .. "\n[DEPLETED]"
                                    end
                                end
                            end
                        end
                    end
                end
            end))
        end
    else
        manatite.cleanupVisuals()
    end
end

-- ==========================
-- MITHRIL ESP VISUALIZER
-- ==========================
function mithril.cleanupVisuals()
    if mithril.espConn then
        pcall(function() mithril.espConn:Disconnect() end)
        mithril.espConn = nil
    end
    for model, visual in pairs(mithril.visuals) do
        if visual.highlight then pcall(function() visual.highlight:Destroy() end) end
        if visual.billboard then pcall(function() visual.billboard:Destroy() end) end
    end
    table.clear(mithril.visuals)
end

function mithril.updateESP()
    if mithril.showESP then
        if not mithril.espConn then
            local lastEspUpdate = 0
            mithril.espConn = hub.track(RunService.Heartbeat:Connect(function()
                if not mithril.showESP then
                    mithril.cleanupVisuals()
                    return
                end
                local now = os.clock()
                if now - lastEspUpdate > 0.4 then
                    lastEspUpdate = now
                    for model, visual in pairs(mithril.visuals) do
                        if not model or not model.Parent then
                            if visual.highlight then pcall(function() visual.highlight:Destroy() end) end
                            if visual.billboard then pcall(function() visual.billboard:Destroy() end) end
                            mithril.visuals[model] = nil
                        end
                    end
                    local models = mithril.getModels()
                    for _, model in ipairs(models) do
                        if model.Parent then
                            local orePart = mithril.getOrePart(model)
                            if orePart then
                                local available = mithril.isAvailable(orePart, model)
                                local visual = mithril.visuals[model]
                                if not visual then
                                    local highlight = Instance.new("Highlight")
                                    highlight.Name = "MithrilHighlight"
                                    highlight.Adornee = model
                                    highlight.FillTransparency = 0.5
                                    highlight.OutlineColor = Color3.fromRGB(255, 255, 255)
                                    highlight.OutlineTransparency = 0.2
                                    highlight.Parent = model

                                    local bb = Instance.new("BillboardGui")
                                    bb.Name = "MithrilESPText"
                                    bb.Adornee = orePart
                                    bb.Size = UDim2.new(0, 160, 0, 40)
                                    bb.StudsOffset = Vector3.new(0, 2.5, 0)
                                    bb.AlwaysOnTop = true

                                    local lbl = Instance.new("TextLabel")
                                    lbl.Name = "Label"
                                    lbl.Size = UDim2.new(1, 0, 1, 0)
                                    lbl.BackgroundTransparency = 1
                                    lbl.TextStrokeTransparency = 0
                                    lbl.TextSize = 13
                                    lbl.Font = Enum.Font.GothamBold
                                    lbl.Parent = bb
                                    bb.Parent = model

                                    visual = {highlight = highlight, billboard = bb, label = lbl}
                                    mithril.visuals[model] = visual
                                end

                                if visual.highlight and visual.label then
                                    if available then
                                        visual.highlight.FillColor = Color3.fromRGB(80, 190, 255)
                                        visual.label.TextColor3 = Color3.fromRGB(120, 220, 255)
                                        visual.label.Text = "⛏️ " .. model.Name .. "\n[AVAILABLE]"
                                    else
                                        visual.highlight.FillColor = Color3.fromRGB(120, 120, 120)
                                        visual.label.TextColor3 = Color3.fromRGB(180, 180, 180)
                                        visual.label.Text = "⚪ " .. model.Name .. "\n[DEPLETED]"
                                    end
                                end
                            end
                        end
                    end
                end
            end))
        end
    else
        mithril.cleanupVisuals()
    end
end

local function formatNumber(n)
    if not n then return "N/A" end
    local formatted = tostring(n)
    local k
    repeat
        formatted, k = string.gsub(formatted, "^(-?%d+)(%d%d%d)", "%1,%2")
    until k == 0
    return formatted
end

local function formatCompact(n)
    if not n or n ~= n then return "0" end
    local abs = math.abs(n)
    local sign = n < 0 and "-" or ""
    if abs >= 1e12 then
        return string.format("%s%.2fT", sign, abs / 1e12)
    elseif abs >= 1e9 then
        return string.format("%s%.2fB", sign, abs / 1e9)
    elseif abs >= 1e6 then
        return string.format("%s%.2fM", sign, abs / 1e6)
    elseif abs >= 1e3 then
        return string.format("%s%.2fK", sign, abs / 1e3)
    else
        return string.format("%s%.0f", sign, abs)
    end
end

-- @file 17-live-auction.lua
-- ==========================
-- LIVE AUCTION HOUSE DISPLAY
-- ==========================
function auction.getLocalDisplayName()
    return tostring(plr:GetAttribute("DisplayName") or plr.DisplayName or plr.Name)
end

-- One lot read the way SkinAuctionController:_lots does; nil when missing or empty
function auction.readLot(lotName)
    local lot = skinAuction:FindFirstChild(lotName)
    if not lot then return nil, "missing" end
    local skinId = lot:GetAttribute("SkinId")
    if type(skinId) ~= "string" or skinId == "" or skinId == "None" then return nil, "empty" end

    local def
    local config = cosmetics.getConfig()
    if config then
        local ok, d = pcall(config.Get, skinId)
        def = ok and d or nil
    end
    local bid = tonumber(lot:GetAttribute("Bid")) or 0
    local leaderId = lot:GetAttribute("LeaderId")
    local leaderName = lot:GetAttribute("LeaderName")
    local leading
    if leaderId ~= nil then
        leading = bid > 0 and leaderId == plr.UserId
    else
        leading = leaderName ~= nil and (leaderName == auction.getLocalDisplayName() or leaderName == plr.Name)
    end
    return {
        SkinId = skinId,
        SkinName = lot:GetAttribute("SkinName") or (def and def.DisplayName) or skinId,
        Rarity = (def and def.Rarity) or "Common",
        Bid = bid,
        MinimumBid = lot:GetAttribute("MinimumBid") or lot:GetAttribute("StartingBid"),
        Round = lot:GetAttribute("Round"),
        EndsAt = lot:GetAttribute("EndsAt"),
        LeaderName = (leaderName ~= "" and leaderName ~= "None") and leaderName or nil,
        Leading = leading,
        Owned = cosmetics.isOwned(skinId),
    }
end

function auction.checkLots()
    if not httpRequest or WEBHOOK_URL == "" then return end

    for _, lotName in ipairs(auction.lotNames) do
        local lot = skinAuction:FindFirstChild(lotName)

        if lot then
            local currentSkinId = lot:GetAttribute("SkinId")
            local endsAt = lot:GetAttribute("EndsAt")

            local currentSignature = tostring(currentSkinId) .. "_" .. tostring(endsAt)

            if currentSkinId and currentSkinId ~= "" and currentSignature ~= auction.previousSignatures[lotName] then
                auction.previousSignatures[lotName] = currentSignature

                local skinName = lot:GetAttribute("SkinName") or "Unknown Skin"
                local lotInfo = auction.readLot(lotName)
                local rarity = (lotInfo and lotInfo.Rarity) or "Default"
                local scope = lot:GetAttribute("Scope") or "N/A"
                local bid = lot:GetAttribute("Bid")
                local minBid = lot:GetAttribute("MinimumBid")

                local embedColor = fps.rarityColors[rarity] or fps.rarityColors["Default"]

                local endsAtDisplay = "N/A"
                if endsAt then
                    endsAtDisplay = "<t:" .. tostring(endsAt) .. ":t> (<t:" .. tostring(endsAt) .. ":R>)"
                end

                local embed = {
                    ["title"] = "Skin : " .. tostring(skinName),
                    ["color"] = embedColor,
                    ["fields"] = {
                        {["name"] = "Skin", ["value"] = "`" .. tostring(currentSkinId) .. "`", ["inline"] = true},
                        {["name"] = "✨ Rarity", ["value"] = "**" .. tostring(rarity) .. "**", ["inline"] = true},
                        {["name"] = "Scope", ["value"] = tostring(scope), ["inline"] = true},
                        {["name"] = "Current Bid", ["value"] = "🪙 " .. formatNumber(bid), ["inline"] = true},
                        {["name"] = "Minimum Bid", ["value"] = "🪙 " .. formatNumber(minBid), ["inline"] = true},
                        {["name"] = "⏳ Ends At", ["value"] = endsAtDisplay, ["inline"] = true}
                    },
                    ["footer"] = {["text"] = "Auction Scanner • " .. os.date("%X")}
                }

                local payload = { ["embeds"] = {embed} }

                if rarity == "Super Rare" or rarity == "Mythic" or rarity == "Unique" then
                    payload["content"] = "@everyone 🚨 **High-tier skin detected in auction!**"
                end

                httpRequest({
                    Url = WEBHOOK_URL,
                    Method = "POST",
                    Headers = {["Content-Type"] = "application/json"},
                    Body = HttpService:JSONEncode(payload)
                })

                task.wait(0.5)
            end
        end
    end
end

function auction.debouncedCheckLots()
    if auction.isChecking then return end
    auction.isChecking = true
    task.spawn(function()
        auction.checkLots()
        auction.isChecking = false
    end)
end

-- ==========================
-- PERIODIC MEMORY SANITATION & GC ASSISTANCE
-- ==========================
function cache.sanitizeMemory(now)
    if now - cache.lastSanitationTime > 15 then
        cache.lastSanitationTime = now

        for node, _ in pairs(cache.nodeIDs) do
            if not node or not node.Parent then
                cache.nodeIDs[node] = nil
            end
        end

        for part, _ in pairs(cache.solidObstacle) do
            if not part or not part.Parent then
                cache.solidObstacle[part] = nil
            end
        end

        for spot, _ in pairs(cache.fishingSpotPos) do
            if not spot or not spot.Parent then
                cache.fishingSpotPos[spot] = nil
            end
        end

        for ripple, _ in pairs(cache.activeRipples) do
            if not ripple or not ripple.Parent then
                cache.activeRipples[ripple] = nil
                cache.ripplePos[ripple] = nil
            end
        end

        for mob, _ in pairs(cache.mobAttackOriginPart) do
            if not mob or not mob.Parent then
                cache.mobAttackOriginPart[mob] = nil
                cache.mobHumanoid[mob] = nil
                cache.mobWarning[mob] = nil
                cache.mobWarningCheckTime[mob] = nil
                cache.spiderIdentifier[mob] = nil
            end
        end

        if spiderLogger and spiderLogger.currentUnknownMob then
            if not spiderLogger.currentUnknownMob.Parent or (now - spiderLogger.currentUnknownTime > 8) then
                spiderLogger.currentUnknownMob = nil
                spiderLogger.currentUnknownTime = 0
            end
        end

        cache.cleanupNodeBlacklist(now)
        if manatite and manatite.cleanupBlacklist then
            manatite.cleanupBlacklist(now)
        end
        if mithril and mithril.cleanupBlacklist then
            mithril.cleanupBlacklist(now)
        end
    end
end

-- @file 20-dodge.lua
-- ==========================
-- MAIN ENGINE HEARTBEAT LOOP
-- ==========================
-- ==========================
-- HEARTBEAT SUB-SYSTEM HANDLERS (Modularized for Luau frame register limits < 200)
-- ==========================
function aerial.process(now, rootPos)
    local elapsed = now - aerial.startTime
    if elapsed < aerial.duration then
        if aerial.cframe and root and root.Parent then
            char:PivotTo(aerial.cframe)
            root.CFrame = aerial.cframe
            root.AssemblyLinearVelocity = Vector3.zero
            root.AssemblyAngularVelocity = Vector3.zero
        end
    else
        aerial.active = false
        if root and root.Parent then
            root.Anchored = false
            if aerial.preCFrame then
                char:PivotTo(aerial.preCFrame)
                root.CFrame = aerial.preCFrame
                for _, part in ipairs(charBaseParts) do
                    part.AssemblyLinearVelocity = Vector3.zero
                    part.AssemblyAngularVelocity = Vector3.zero
                end
            end
        end
        aerial.cframe = nil
        aerial.preCFrame = nil
        if dodge.notifyOnDodge then
            Window:Notify({
                Title = "Aerial Retreat: Complete",
                Content = "Returned to mining position. Resuming autofarm.",
                Duration = 2,
            })
        end
    end
end

function aerial.checkHealth(now, rootPos)
    local currentHearts = dodge.getLocalPlayerHearts()
    -- Emergency only (hearts at or below 34% of normal); smaller hits go to dodge.process (Run / Teleport Away)
    local low = currentHearts and dodge.normalPlayerHearts > 0 and currentHearts <= dodge.normalPlayerHearts * 0.34
    if low and dodge.lastRecordedHearts ~= nil and currentHearts < dodge.lastRecordedHearts then
        if dodge.retreatOnThreat then
            if manatite and manatite.auto then
                local retreated = manatite.retreatToSafeCrystal(now, rootPos)
                if retreated then
                    dodge.lastRecordedHearts = currentHearts
                    return
                end
            elseif mithril and mithril.auto then
                local retreated = mithril.retreatToSafeOre(now, rootPos)
                if retreated then
                    dodge.lastRecordedHearts = currentHearts
                    return
                end
            end
        end

        if (now - aerial.lastTime) >= aerial.cooldown and not aerial.active then
            aerial.active = true
            aerial.startTime = now
            aerial.lastTime = now
            if dodge.isDodging or dodge.isUnderground then
                dodge.goBack()
                rootPos = getRootPos(root) or rootPos
            end
            aerial.preCFrame = dodge.home(root.CFrame)
            dodge.lastRecordedHearts = currentHearts
            local hoverPos = rootPos + Vector3.new(0, aerial.height, 0)
            aerial.cframe = CFrame.new(hoverPos) * root.CFrame.Rotation
            char:PivotTo(aerial.cframe)
            root.CFrame = aerial.cframe
            -- Not anchored: an anchored root doesn't replicate, so the server would keep the cow on the ground.
            -- aerial.process re-pins the CFrame and zeroes velocity every frame instead.
            for _, part in ipairs(charBaseParts) do
                part.AssemblyLinearVelocity = Vector3.zero
                part.AssemblyAngularVelocity = Vector3.zero
            end
            if manatite and manatite.auto and manatite.model then
                manatite.blacklist[manatite.model] = now
                manatite.model = nil
                manatite.target = nil
                manatite.payload = nil
            end
            if mithril and mithril.auto and mithril.model then
                mithril.blacklist[mithril.model] = now
                mithril.model = nil
                mithril.orePart = nil
                mithril.payload = nil
            end
            if dodge.notifyOnDodge then
                Window:Notify({
                    Title = "Aerial Retreat: Low Health!",
                    Content = string.format("Retreating %d studs up for %ds. Mining paused.", aerial.height, aerial.duration),
                    Duration = 3,
                })
            end
        end
    end
    -- dodge.process runs next and has to see the loss too, so it records the hearts
end

-- Nearest alive mob within maxDistSq (2D) of pos, for retreats with no telegraphed attacker
function dodge.nearestMob(pos, maxDistSq)
    local best, bestSq = nil, maxDistSq
    for _, mob in ipairs(cache.activeAuraMobs) do
        if mob.Parent then
            local mobPos = dodge.getMobAttackOrigin(mob)
            if mobPos then
                local dSq = get2DDistanceSq(pos, mobPos)
                if dSq <= bestSq and dodge.isMobAlive(mob) then
                    best, bestSq = mob, dSq
                end
            end
        end
    end
    return best
end

-- DODGE BACK BEGIN (scripts/test_autopilot.py runs this block with stubs)
-- Where a dodge ends: where it started, or the last dry spot if that was in the river
function dodge.home(cf)
    if not farm.isWaterAt(cf.Position) then return cf end
    local dry = dodge.dryCFrame
    return dry and (dry.Position - cf.Position).Magnitude < dodge.BACK_LIMIT and dry or cf
end

function dodge.place(cf)
    char:PivotTo(cf)
    root.CFrame = cf
    for _, part in ipairs(charBaseParts) do
        part.AssemblyLinearVelocity = Vector3.zero
        part.AssemblyAngularVelocity = Vector3.zero
    end
end

-- Ends a dodge: puts the cow back, whichever way it got away. Hiding underground is also what "Teleport Away" does
-- when no spot around is free.
function dodge.goBack()
    local at = getRootPos(root)
    if dodge.isUnderground then
        root.Anchored = false
        if dodge.lastSurfaceCFrame then dodge.place(dodge.home(dodge.lastSurfaceCFrame) + Vector3.new(0, 0.5, 0)) end
        for _, part in ipairs(charBaseParts) do
            if part.Name == "HumanoidRootPart" or part.Name == "UpperTorso" or part.Name == "Torso" then part.CanCollide = true end
        end
        dodge.isUnderground = false
        dodge.lastSurfaceCFrame, dodge.lastSurfacePos, dodge.undergroundCFrame = nil, nil, nil
    elseif dodge.preDodgeCFrame and at and (dodge.method == "Teleport Away (Surface)" or farm.isWaterAt(at)) then
        -- Not when something else has taken the cow away meanwhile (a raid, a trip)
        if (at - dodge.preDodgeCFrame.Position).Magnitude < dodge.BACK_LIMIT then dodge.place(dodge.home(dodge.preDodgeCFrame)) end
    end
    if humanoid then
        -- Read at another time it can be 0 (the cow still loading), which would leave the cow standing
        if dodge.originalWalkSpeed then humanoid.WalkSpeed = dodge.originalWalkSpeed end
        if not farm.on then humanoid:Move(Vector3.zero, false) end
    end
    dodge.originalWalkSpeed = nil
    dodge.isDodging = false
    dodge.currentAttackingMob, dodge.preDodgePos, dodge.preDodgeCFrame = nil, nil, nil
end

-- Ends the low-health hover and any dodge. Left as it was, a hover carried on whenever the farms were next switched on
function dodge.stop()
    if aerial.active then
        local at, back = root and getRootPos(root), aerial.preCFrame
        aerial.active, aerial.cframe, aerial.preCFrame = false, nil, nil
        if at and back and (at - back.Position).Magnitude < aerial.height + dodge.BACK_LIMIT then dodge.place(back) end
    end
    if root and (dodge.isDodging or dodge.isUnderground) then dodge.goBack() end
end

-- Remembers dry ground, and takes a cow that is farming out of the river
function dodge.keepDry(now, rootPos)
    if dodge.isDodging or dodge.isUnderground or now < (dodge.dryAt or 0) or plr:GetAttribute("CowRaftingTeam") then return end
    dodge.dryAt = now + 0.25
    if farm.isWaterAt(rootPos) then
        local cf = root.CFrame
        local home = dodge.home(cf)
        if farm.on and home ~= cf then dodge.place(home) end
    elseif humanoid and humanoid.FloorMaterial ~= Enum.Material.Air then
        dodge.dryCFrame = root.CFrame
    end
end
-- DODGE BACK END

function dodge.process(now, rootPos)
    local currentHearts = dodge.getLocalPlayerHearts()
    local heartsDecreased = false

    if currentHearts then
        if dodge.normalPlayerHearts == 0 or currentHearts > dodge.normalPlayerHearts then
            dodge.normalPlayerHearts = currentHearts
        end
        local maxAttr = dodge.getLocalPlayerMaxHearts()
        if maxAttr and maxAttr > dodge.normalPlayerHearts then
            dodge.normalPlayerHearts = maxAttr
        end

        if dodge.lastRecordedHearts ~= nil and currentHearts < dodge.lastRecordedHearts then
            heartsDecreased = true
        end
        dodge.lastRecordedHearts = currentHearts
    end

    local currentArmor = dodge.getLocalPlayerArmor()
    local armorDecreased = false
    local armorAtZero = false

    if currentArmor ~= nil then
        if dodge.normalPlayerArmor == 0 or currentArmor > dodge.normalPlayerArmor then
            dodge.normalPlayerArmor = currentArmor
        end
        local maxArmorAttr = dodge.getLocalPlayerMaxArmor()
        if maxArmorAttr and maxArmorAttr > dodge.normalPlayerArmor then
            dodge.normalPlayerArmor = maxArmorAttr
        end

        if dodge.lastRecordedArmor ~= nil and currentArmor < dodge.lastRecordedArmor then
            armorDecreased = true
        end
        if currentArmor <= 0.05 then
            armorAtZero = true
        end
        dodge.lastRecordedArmor = currentArmor
    else
        armorAtZero = true
    end

    local attackingMobFound = false
    local attackingMobInstance = nil

    dodge.keepDry(now, rootPos)
    local checkOrigin = (dodge.isUnderground and dodge.lastSurfacePos) or rootPos
    local losOrigin = checkOrigin + Vector3.new(0, 0.5, 0)
    -- After a hop: is the place to go back to under attack?
    local hopped = dodge.isDodging and not dodge.isUnderground and dodge.method == "Teleport Away (Surface)" and dodge.preDodgePos or nil
    local homeAttacked = false
    if hopped then
        for _, mob in ipairs(cache.activeAuraMobs) do
            local mobPos = mob.Parent and dodge.getMobAttackOrigin(mob)
            if mobPos and get2DDistanceSq(hopped, mobPos) <= dodge.detectionRadiusSq and dodge.isMobAlive(mob)
                and dodge.isWarningActive(dodge.findAttackWarning(mob), mob) then
                homeAttacked = true
                break
            end
        end
    end
    for _, mob in ipairs(cache.activeAuraMobs) do
        if mob.Parent then
            local mobPos = dodge.getMobAttackOrigin(mob)
            if mobPos and get2DDistanceSq(checkOrigin, mobPos) <= dodge.detectionRadiusSq then
                if dodge.isMobAlive(mob) then
                    local warning = dodge.findAttackWarning(mob)
                    if dodge.isWarningActive(warning, mob) then
                        if dodge.hasLineOfSight(losOrigin, mobPos, mob) then
                            attackingMobFound = true
                            attackingMobInstance = mob
                            dodge.currentAttackingMob = mob
                            break
                        end
                    end
                end
            end
        end
    end

    local damageRetreatTriggered = false
    if dodge.dodgeOnHeartsDecreased then
        if armorDecreased and armorAtZero then
            damageRetreatTriggered = true
            dodge.lastDamageRetreatTime = now
        elseif armorAtZero and heartsDecreased and not dodge.isDodging and (now - dodge.lastDamageRetreatTime > 2.0) then
            damageRetreatTriggered = true
            dodge.lastDamageRetreatTime = now
        end
    end

    if damageRetreatTriggered then
        -- No telegraphed attacker: run from the nearest mob, and keep running long enough to get clear
        if not attackingMobInstance then
            attackingMobInstance = dodge.nearestMob(checkOrigin, dodge.detectionRadiusSq * 4)
            dodge.currentAttackingMob = attackingMobInstance or dodge.currentAttackingMob
        end
    end

    local shouldRetreat = (attackingMobFound and attackingMobInstance) or damageRetreatTriggered
    if hopped then
        if attackingMobFound and not homeAttacked and now - dodge.startTime > 0.3 then
            dodge.goBack() -- it came after the cow: the first spot is the safe one now
            return
        elseif homeAttacked then
            dodge.lastWarningSeenTime = math.max(now, dodge.lastWarningSeenTime)
        end
    end

    if shouldRetreat then
        -- A damage-only retreat holds at least 2.5 s (0.6 s linger after now + 1.9)
        dodge.lastWarningSeenTime = damageRetreatTriggered and not attackingMobFound and (now + 1.9) or math.max(now, dodge.lastWarningSeenTime)

        if dodge.retreatOnThreat then
            if manatite and manatite.auto then
                local retreated = manatite.retreatToSafeCrystal(now, rootPos)
                if retreated then return end
            elseif mithril and mithril.auto then
                local retreated = mithril.retreatToSafeOre(now, rootPos)
                if retreated then return end
            end
        end

        if not dodge.isDodging then
            dodge.isDodging = true
            dodge.startTime = now
            dodge.preDodgePos = rootPos
            dodge.preDodgeCFrame = root.CFrame

            if farm.on then
                farm.currentTargetNode = nil
            end

            if dodge.notifyOnDodge then
                Window:Notify({
                    Title = "Mob Attack Incoming!",
                    Content = string.format("Evading attack (%s).", dodge.method),
                    Duration = 2,
                })
            end

            if dodge.method == "Underground" then
                dodge.lastSurfaceCFrame = root.CFrame
                dodge.lastSurfacePos = rootPos

                local attackOrigin = (attackingMobInstance and dodge.getMobAttackOrigin(attackingMobInstance)) or rootPos
                local awayDir = rootPos - attackOrigin
                local away2D = Vector3.new(awayDir.X, 0, awayDir.Z)
                away2D = (away2D.Magnitude > 0.1) and away2D.Unit or Vector3.new(0, 0, 1)

                local horizontalOffset = away2D * 15
                dodge.currentUndergroundRetreatOffset = horizontalOffset
                dodge.undergroundCFrame = CFrame.new(rootPos + horizontalOffset - Vector3.new(0, dodge.undergroundDepth, 0)) * root.CFrame.Rotation

                char:PivotTo(dodge.undergroundCFrame)
                root.CFrame = dodge.undergroundCFrame
                root.Anchored = true
                dodge.isUnderground = true

                for _, part in ipairs(charBaseParts) do
                    part.AssemblyLinearVelocity = Vector3.zero
                    part.AssemblyAngularVelocity = Vector3.zero
                    if part.Name == "HumanoidRootPart" or part.Name == "UpperTorso" or part.Name == "Torso" then
                        part.CanCollide = false
                    end
                end
            elseif dodge.method == "Run Away (Surface)" then
                if humanoid then
                    dodge.originalWalkSpeed = humanoid.WalkSpeed
                    humanoid.WalkSpeed = dodge.walkSpeed

                    local attackOrigin = (attackingMobInstance and dodge.getMobAttackOrigin(attackingMobInstance)) or rootPos
                    local awayDir = rootPos - attackOrigin
                    local away2D = Vector3.new(awayDir.X, 0, awayDir.Z)
                    away2D = (away2D.Magnitude > 0.1) and away2D.Unit or Vector3.new(0, 0, 1)

                    local rotatedAway = CFrame.Angles(0, math.rad(dodge.retreatAngle), 0):VectorToWorldSpace(away2D)
                    humanoid:MoveTo(rootPos + rotatedAway * dodge.retreatDistance) -- MoveTo: the ControlModule overwrites Move() every frame
                end
            elseif dodge.method == "Teleport Away (Surface)" then
                local attackOrigin = (attackingMobInstance and dodge.getMobAttackOrigin(attackingMobInstance)) or rootPos
                local awayDir = rootPos - attackOrigin
                local away2D = Vector3.new(awayDir.X, 0, awayDir.Z)
                away2D = (away2D.Magnitude > 0.1) and away2D.Unit or Vector3.new(0, 0, 1)

                local safeDodgeCFrame, safeDodgeDist = dodge.findSafeDodgePosition(rootPos, root.CFrame, away2D, 25, attackingMobInstance)

                if safeDodgeCFrame then
                    char:PivotTo(safeDodgeCFrame)
                    root.CFrame = safeDodgeCFrame
                    dodge.lastTeleportDodgeDist = safeDodgeDist

                    for _, part in ipairs(charBaseParts) do
                        part.AssemblyLinearVelocity = Vector3.zero
                        part.AssemblyAngularVelocity = Vector3.zero
                    end
                    if humanoid then
                        humanoid:Move(Vector3.zero, false)
                    end
                else
                    dodge.lastSurfaceCFrame = root.CFrame
                    dodge.lastSurfacePos = rootPos
                    dodge.undergroundCFrame = CFrame.new(rootPos - Vector3.new(0, dodge.undergroundDepth, 0)) * root.CFrame.Rotation
                    char:PivotTo(dodge.undergroundCFrame)
                    root.CFrame = dodge.undergroundCFrame
                    root.Anchored = true
                    dodge.isUnderground = true
                    for _, part in ipairs(charBaseParts) do
                        part.AssemblyLinearVelocity = Vector3.zero
                        part.AssemblyAngularVelocity = Vector3.zero
                        if part.Name == "HumanoidRootPart" or part.Name == "UpperTorso" or part.Name == "Torso" then
                            part.CanCollide = false
                        end
                    end
                end
            end
        else
            if dodge.isUnderground and dodge.undergroundCFrame then
                char:PivotTo(dodge.undergroundCFrame)
                root.CFrame = dodge.undergroundCFrame
                root.AssemblyLinearVelocity = Vector3.zero
                root.AssemblyAngularVelocity = Vector3.zero
            elseif dodge.method == "Run Away (Surface)" then
                if humanoid then
                    if humanoid.WalkSpeed ~= dodge.walkSpeed then
                        humanoid.WalkSpeed = dodge.walkSpeed
                    end
                    local fleeFrom = attackingMobInstance or (dodge.currentAttackingMob and dodge.currentAttackingMob.Parent and dodge.currentAttackingMob)
                    local attackOrigin = (fleeFrom and dodge.getMobAttackOrigin(fleeFrom)) or (dodge.preDodgePos or rootPos)
                    local currentDist = get2DDistance(rootPos, attackOrigin)
                    if currentDist < dodge.retreatDistance then
                        local awayDir = rootPos - attackOrigin
                        local away2D = Vector3.new(awayDir.X, 0, awayDir.Z)
                        away2D = (away2D.Magnitude > 0.1) and away2D.Unit or Vector3.new(0, 0, 1)
                        local rotatedAway = CFrame.Angles(0, math.rad(dodge.retreatAngle), 0):VectorToWorldSpace(away2D)
                        humanoid:MoveTo(rootPos + rotatedAway * dodge.retreatDistance) -- MoveTo: the ControlModule overwrites Move() every frame
                    else
                        humanoid:MoveTo(rootPos) -- far enough: stop here
                    end
                end
            end
        end
    else
        if dodge.isDodging then
            if (now - dodge.lastWarningSeenTime >= dodge.lingerDelay) then
                dodge.goBack()

                if farm.on then
                    farm.currentTargetNode = nil
                end

                if dodge.notifyOnDodge then
                    Window:Notify({
                        Title = "Attack Cleared",
                        Content = "Safe from attack. Resumed normal activity.",
                        Duration = 1.2,
                    })
                end
            else
                if dodge.method == "Run Away (Surface)" then
                    if humanoid then
                        if humanoid.WalkSpeed ~= dodge.walkSpeed then
                            humanoid.WalkSpeed = dodge.walkSpeed
                        end
                        local attackOrigin = (dodge.currentAttackingMob and dodge.getMobAttackOrigin(dodge.currentAttackingMob)) or (dodge.preDodgePos or rootPos)
                        local currentDist = get2DDistance(rootPos, attackOrigin)
                        if currentDist < dodge.retreatDistance then
                            local awayDir = rootPos - attackOrigin
                            local away2D = Vector3.new(awayDir.X, 0, awayDir.Z)
                            away2D = (away2D.Magnitude > 0.1) and away2D.Unit or Vector3.new(0, 0, 1)
                            humanoid:Move(away2D, false)
                        else
                            humanoid:Move(Vector3.zero, false)
                        end
                    end
                elseif dodge.isUnderground and dodge.undergroundCFrame then
                    char:PivotTo(dodge.undergroundCFrame)
                    root.CFrame = dodge.undergroundCFrame
                    root.AssemblyLinearVelocity = Vector3.zero
                    root.AssemblyAngularVelocity = Vector3.zero
                end
            end
        end
    end
end

function dodge.cleanup()
    dodge.goBack()
end

function dodge.checkNearbyThreat(now, rootPos, prioritizedMobThisFrame)
    local hasNearbyThreat = false
    if (manatite and manatite.auto) or (mithril and mithril.auto) or (farm.autoChompMobs and farm.on) then
        local threatOrigin = dodge.isUnderground and (dodge.lastSurfacePos or rootPos) or rootPos
        local losOrigin = threatOrigin + Vector3.new(0, 0.5, 0)
        for _, mob in ipairs(cache.activeAuraMobs) do
            if mob.Parent and dodge.isMobAlive(mob) then
                local mobPos = dodge.getMobAttackOrigin(mob)
                if mobPos and get3DDistanceSq(threatOrigin, mobPos) <= dodge.manatiteThreatRadiusSq then
                    if dodge.hasLineOfSight(losOrigin, mobPos, mob) then
                        hasNearbyThreat = true
                        break
                    end
                end
            end
        end
    end

    if hasNearbyThreat then
        if dodge.retreatOnThreat then
            local retreated = false
            if manatite and manatite.auto then
                retreated = manatite.retreatToSafeCrystal(now, rootPos)
            elseif mithril and mithril.auto then
                retreated = mithril.retreatToSafeOre(now, rootPos)
            end
            if retreated then
                dodge.threatStartTime = 0
                return false
            end
        end

        if not prioritizedMobThisFrame then
            hasNearbyThreat = false
        end

        if hasNearbyThreat then
            if dodge.threatStartTime == 0 then
                dodge.threatStartTime = now
            elseif (now - dodge.threatStartTime > 1.5) then
                if manatite and manatite.auto and manatite.model then
                    manatite.blacklist[manatite.model] = now
                    manatite.model = nil
                    manatite.target = nil
                    manatite.payload = nil
                end
                if mithril and mithril.auto and mithril.model then
                    mithril.blacklist[mithril.model] = now
                    mithril.model = nil
                    mithril.orePart = nil
                    mithril.payload = nil
                end
                if root then
                    pcall(function() root.Anchored = false end)
                end
                dodge.threatStartTime = 0
                hasNearbyThreat = false
            end
        else
            dodge.threatStartTime = 0
        end
    else
        dodge.threatStartTime = 0
    end

    if hasNearbyThreat and dodge.prioritizeMobsOverManatite and root.Anchored and not dodge.isUnderground then
        pcall(function() root.Anchored = false end)
    end

    return hasNearbyThreat
end

-- @file 21-movement.lua
-- Checks if a part represents a solid physical barrier (wall, building, fence, rock)
function farm.isSolidObstacle(instance)
    if not instance or not instance:IsA("BasePart") then return false end
    local cached = cache.solidObstacle[instance]
    if cached ~= nil then return cached end

    if not instance.CanCollide then
        cache.solidObstacle[instance] = false
        return false
    end
    if char and instance:IsDescendantOf(char) then
        cache.solidObstacle[instance] = false
        return false
    end
    if cache.grassFolder and instance:IsDescendantOf(cache.grassFolder) then
        cache.solidObstacle[instance] = false
        return false
    end
    local name = instance.Name
    if name == "VirtualGrass" or name == "Grass" or string.find(name, "Grass", 1, true) then
        cache.solidObstacle[instance] = false
        return false
    end
    local model = instance:FindFirstAncestorOfClass("Model")
    if model and model ~= workspace and (model:FindFirstChildOfClass("Humanoid") or model:FindFirstChild("Mob") or model:FindFirstChild("Monster")) then
        cache.solidObstacle[instance] = false
        return false
    end
    cache.solidObstacle[instance] = true
    return true
end

-- Raycasts between startPos and endPos to determine if a solid wall or obstacle obstructs the path
function farm.hasWallBetween(startPos, endPos)
    if not startPos or not endPos then return false end
    local startElevated = startPos + ELEVATED_OFFSET
    local endElevated = endPos + ELEVATED_OFFSET
    local fullDir = endElevated - startElevated
    local totalDist = fullDir.Magnitude
    if totalDist < 1.0 then return false end

    local dirUnit = fullDir.Unit
    local curOrigin = startElevated
    local remainingDist = totalDist
    local maxIterations = 3

    while remainingDist > 0.5 and maxIterations > 0 do
        maxIterations = maxIterations - 1
        local rayDir = dirUnit * remainingDist
        local hit = workspace:Raycast(curOrigin, rayDir, wallRaycastParams)
        if not hit then
            return false
        end

        if farm.isSolidObstacle(hit.Instance) then
            if hit.Normal.Y <= 0.65 then
                return true
            end
        end

        local stepDist = (hit.Position - curOrigin).Magnitude + 0.15
        if stepDist >= remainingDist then
            break
        end
        remainingDist = remainingDist - stepDist
        curOrigin = hit.Position + (dirUnit * 0.15)
    end

    return false
end

-- Checks for forward obstacles: jumps over low obstacles or calculates deflection along wall tangents
function farm.checkForwardWall(rootPos, moveDir, checkDist)
    local dist = checkDist or 4.5
    local dir = moveDir * dist
    local originLow = rootPos + LOW_OFFSET
    local originHigh = rootPos + HIGH_OFFSET
    local originJump = rootPos + JUMP_OFFSET

    local hitLow = workspace:Raycast(originLow, dir, wallRaycastParams)
    local hitHigh = workspace:Raycast(originHigh, dir, wallRaycastParams)

    local lowSolid = hitLow and farm.isSolidObstacle(hitLow.Instance) and (hitLow.Normal.Y <= 0.65)
    local highSolid = hitHigh and farm.isSolidObstacle(hitHigh.Instance) and (hitHigh.Normal.Y <= 0.65)

    if not lowSolid and not highSolid then
        return nil, false
    end

    -- Case 1: Low obstacle (small fence, curb, rock), but high clearance is completely open
    if lowSolid and not highSolid then
        local hitJump = workspace:Raycast(originJump, dir, wallRaycastParams)
        local jumpBlocked = hitJump and farm.isSolidObstacle(hitJump.Instance) and (hitJump.Normal.Y <= 0.65)
        if not jumpBlocked then
            return nil, true
        end
    end

    -- Case 2: Solid wall or obstacle blocking forward motion -> calculate deflection along wall normal
    local hitToUse = highSolid and hitHigh or hitLow
    local hitNormal = hitToUse and hitToUse.Normal
    if hitNormal then
        local norm2D = Vector3.new(hitNormal.X, 0, hitNormal.Z)
        if norm2D.Magnitude > 0.05 then
            norm2D = norm2D.Unit
            local tan1 = Vector3.new(-norm2D.Z, 0, norm2D.X)
            local tan2 = Vector3.new(norm2D.Z, 0, -norm2D.X)

            local chosenTan = (moveDir:Dot(tan1) >= moveDir:Dot(tan2)) and tan1 or tan2
            local steerDir = (chosenTan * 0.85 + norm2D * 0.45).Unit

            -- Check if primary tangent is blocked by an adjacent corner
            local cornerCheck = workspace:Raycast(originHigh, steerDir * 3.0, wallRaycastParams)
            if cornerCheck and farm.isSolidObstacle(cornerCheck.Instance) and (cornerCheck.Normal.Y <= 0.65) then
                local altTan = (chosenTan == tan1) and tan2 or tan1
                steerDir = (altTan * 0.85 + norm2D * 0.45).Unit
            end

            local adjustedPos = rootPos + (steerDir * math.max(4.0, dist))
            return adjustedPos, false
        end
    end

    return nil, false
end

do
    local ESCAPE_ANGLES = {
        0,
        math.pi * 0.25,
        math.pi * 0.5,
        math.pi * 0.75,
        math.pi,
        -math.pi * 0.75,
        -math.pi * 0.5,
        -math.pi * 0.25
    }

    -- Scans 8 radial directions around the player to locate the clearest escape route
    function farm.findClearEscapeDirection(rootPos)
        local bestDir = nil
        local bestScore = -math.huge
        local rayOrigin = rootPos + ELEVATED_OFFSET
        local scanDist = 16.0

        for _, angle in ipairs(ESCAPE_ANGLES) do
            local dir = Vector3.new(math.cos(angle), 0, math.sin(angle))
            local hit = workspace:Raycast(rayOrigin, dir * scanDist, wallRaycastParams)
            local clearDist = scanDist
            if hit and farm.isSolidObstacle(hit.Instance) and (hit.Normal.Y <= 0.65) then
                clearDist = (hit.Position - rayOrigin).Magnitude
            end

            local score = clearDist
            if farm.isWaterAt(rootPos + dir * 8.0) then
                score = score - 20.0
            end
            if farm.anchorPos then
                local testPos = rootPos + (dir * 8.0)
                local distFromAnchorSq = get2DDistanceSq(farm.anchorPos, testPos)
                if distFromAnchorSq > farm.radiusSq then
                    score = score - 8.0
                else
                    score = score + 4.0
                end
            end

            if score > bestScore then
                bestScore = score
                bestDir = dir
            end
        end

        if not bestDir then
            local rootCF = getRootCFrame(root)
            local look = rootCF and rootCF.LookVector or Vector3.new(0, 0, -1)
            bestDir = -Vector3.new(look.X, 0, look.Z).Unit
        end

        return bestDir
    end
end

-- Edible by the server's rule: Available == true (grass is edible again while still Growing).
-- Falls back to GrowthState == "Mature" for nodes without the attribute.
function farm.isEdible(node)
    local avail = node:GetAttribute("Available")
    if avail == nil and node:IsA("Model") and node.PrimaryPart then avail = node.PrimaryPart:GetAttribute("Available") end
    if avail ~= nil then return avail == true end
    local growth = node:GetAttribute("GrowthState") or node:GetAttribute("growthState") or node:GetAttribute("growth_state")
    return growth ~= nil and string.lower(tostring(growth)) == "mature"
end

-- True when the ground under pos is terrain water (the Fjord river)
function farm.isWaterAt(pos)
    local hit = workspace:Raycast(pos + Vector3.new(0, 25, 0), Vector3.new(0, -60, 0), wallRaycastParams)
    return hit ~= nil and hit.Material == Enum.Material.Water
end

-- Random wander point inside the radius: not over water, not behind a wall. Falls back to the anchor.
function farm.pickWanderPos(rootPos)
    local maxDist = math.max(5, math.floor(farm.radius))
    local minDist = math.min(5, maxDist)
    for _ = 1, 8 do
        local angle = math.random() * (math.pi * 2)
        local dist = math.random(minDist, maxDist)
        local pos = farm.anchorPos + Vector3.new(math.cos(angle) * dist, 0, math.sin(angle) * dist)
        if not farm.isWaterAt(pos) and not (farm.collisionDetection and farm.hasWallBetween(rootPos, pos)) then
            return pos
        end
    end
    return farm.anchorPos
end

-- Grazing bait drops live in Workspace.GrazingBaitFind: a Folder of drops, or the drop itself.
-- Position as in bait_drop_esp.lua: PrimaryPart, else the first BasePart.
do
    local function baitPosition(inst)
        if inst:IsA("BasePart") then return inst.Position end
        if inst:IsA("Model") then
            local part = inst.PrimaryPart or inst:FindFirstChildWhichIsA("BasePart", true)
            return part and part.Position or nil
        end
        return nil
    end

    -- Closest bait drop inside the farm radius, not over water and not skipped
    function farm.findBait(rootPos, now)
        if now - farm.lastBaitScan >= 0.5 then
            farm.lastBaitScan = now
            table.clear(farm.baits)
            for _, child in ipairs(workspace:GetChildren()) do
                if child.Name == "GrazingBaitFind" then
                    if child:IsA("Folder") then
                        for _, drop in ipairs(child:GetChildren()) do
                            if drop.Name ~= "AnimalTamingMeal" then table.insert(farm.baits, drop) end
                        end
                    else
                        table.insert(farm.baits, child)
                    end
                end
            end
        end
        local best, bestPos, bestSq = nil, nil, math.huge
        for _, drop in ipairs(farm.baits) do
            local skipUntil = farm.baitSkip[drop]
            if drop.Parent and not (skipUntil and now < skipUntil) then
                local pos = baitPosition(drop)
                if pos and get2DDistanceSq(farm.anchorPos, pos) <= farm.radiusSq and not farm.isWaterAt(pos) then
                    local dSq = get2DDistanceSq(rootPos, pos)
                    if dSq < bestSq then
                        best, bestPos, bestSq = drop, pos, dSq
                    end
                end
            end
        end
        return best, bestPos
    end
end

-- Teleport the character; re-home the autofarm so it doesn't walk back to the old anchor
function farm.teleportTo(target)
    if not root or not char then return end
    char:PivotTo(target)
    root.CFrame = target
    stopCharacterVelocity()
    for _, part in ipairs(charBaseParts) do
        part.AssemblyLinearVelocity = Vector3.zero
        part.AssemblyAngularVelocity = Vector3.zero
    end
    if farm.on then
        farm.anchorPos = target.Position
        farm.currentTargetNode = nil
        farm.currentNodeStartTime = 0
        farm.nextRandomPos = nil
    end
end

-- Calories a bite on this node earns relative to a full-grown plain node:
-- maturity (GrowthProgress 0-1) x 2 when Golden (FoodConfig.Modifiers.Golden.Multiplier)
function farm.nodeValue(node)
    local progress = tonumber(node:GetAttribute("GrowthProgress") or node:GetAttribute("GrowProgress")) or 1
    progress = math.clamp(progress, 0, 1)
    return progress * (node:GetAttribute("Golden") == true and 2 or 1)
end

function farm.processMovement(dt, now, rootPos)
    farm.patternTimer = farm.patternTimer + (dt * farm.patternSpeed)

    -- Anti-Stuck & Real-Time Progress Monitor
    if farm.collisionDetection then
        if now - farm.lastStuckCheckTime >= 0.4 then
            if farm.lastStuckCheckPos then
                local distMovedSq = get2DDistanceSq(rootPos, farm.lastStuckCheckPos)
                if distMovedSq < 1.0 then
                    farm.stuckCounter = farm.stuckCounter + 1
                else
                    farm.stuckCounter = math.max(0, farm.stuckCounter - 1)
                end
            end
            farm.lastStuckCheckPos = rootPos
            farm.lastStuckCheckTime = now

            -- Step 1: Minor stuck (0.8s stationary) -> jump and drop blocked node
            if farm.stuckCounter >= 2 then
                if humanoid then humanoid.Jump = true end
                if farm.currentTargetNode then
                    cache.nodeBlacklist[farm.currentTargetNode] = now + 15
                    farm.currentTargetNode = nil
                    farm.currentNodeStartTime = 0
                end
                farm.nextRandomPos = nil
            end

            -- Step 2: Major stuck (1.2s stationary) -> active unstick escape maneuver
            if farm.stuckCounter >= 3 then
                farm.isUnsticking = true
                farm.unstickEndTime = now + 1.2
                local escapeDir = farm.findClearEscapeDirection(rootPos)
                farm.unstickTargetPos = rootPos + (escapeDir * 12.0)
                farm.stuckCounter = 0
            end
        end

        -- Check if active unsticking period has concluded
        if farm.isUnsticking and now >= farm.unstickEndTime then
            farm.isUnsticking = false
            farm.unstickTargetPos = nil
            farm.stuckCounter = 0
            farm.lastStuckCheckPos = rootPos
        end
    end

    local targetPos

    -- Bait drop to collect (walked over), checked after unsticking and before the pattern
    local bait, baitPos
    if farm.collectBait then
        bait, baitPos = farm.findBait(rootPos, now)
        if bait ~= farm.baitTarget then
            if chomp.debug then chomp.log("bait", { act = bait and "target" or "gone", name = bait and bait.Name or nil, class = bait and bait.ClassName or nil, dist = baitPos and math.sqrt(get2DDistanceSq(rootPos, baitPos)) or nil, held = farm.baitTarget and (now - farm.baitStart) or nil }) end
            farm.baitTarget = bait
            farm.baitStart = now
        elseif bait and now - farm.baitStart > 8 then
            if chomp.debug then chomp.log("bait", { act = "timeout", name = bait.Name }) end
            farm.baitSkip[bait] = now + 30 -- not picked up in time; leave it for a while
            bait, baitPos = nil, nil
            farm.baitTarget = nil
        end
    end

    -- If actively escaping/unsticking, prioritize escape target
    if farm.collisionDetection and farm.isUnsticking and farm.unstickTargetPos then
        targetPos = farm.unstickTargetPos
        if humanoid then humanoid.Jump = true end
    elseif baitPos then
        targetPos = baitPos
        farm.currentTargetNode = nil
        farm.currentNodeStartTime = 0
    elseif farm.pattern == "Guided Zigzag (Nodes)" then
        local ghostX = math.sin(farm.patternTimer * 1.3) * farm.radius
        local ghostZ = math.cos(farm.patternTimer * 1.9) * farm.radius
        local ghostPos = farm.anchorPos + Vector3.new(ghostX, 0, ghostZ)

        local needNewNode = false
        if not farm.currentTargetNode or not farm.currentTargetNode.Parent then
            if now - farm.lastNodeSearchTime >= 0.25 then
                needNewNode = true
            end
        else
            local tPos = cache.getNodePosition(farm.currentTargetNode)
            local distSq = get2DDistanceSq(rootPos, tPos)
            if distSq < 16 then
                if farm.autoChomp and (now - farm.lastRaycastChompTime >= chomp.getInterval()) then
                    farm.processGrassChomp(now, rootPos)
                end
                if not farm.currentTargetNode or (farm.currentNodeStartTime > 0 and (now - farm.currentNodeStartTime > 2.0)) then
                    needNewNode = true
                end
            elseif farm.onlyMatureGrass then
                if not farm.isEdible(farm.currentTargetNode) then
                    cache.nodeBlacklist[farm.currentTargetNode] = now + 5
                    farm.currentTargetNode = nil
                    farm.currentNodeStartTime = 0
                    needNewNode = true
                end
            elseif farm.currentNodeStartTime > 0 and (now - farm.currentNodeStartTime > 4.5) then
                -- Timeout: couldn't reach node within 4.5 seconds
                cache.nodeBlacklist[farm.currentTargetNode] = now + 15
                farm.currentTargetNode = nil
                farm.currentNodeStartTime = 0
                needNewNode = true
            elseif farm.collisionDetection and farm.stuckCounter >= 1 and farm.hasWallBetween(rootPos, tPos) then
                -- Impassable wall blocking the target node while stalled
                cache.nodeBlacklist[farm.currentTargetNode] = now + 15
                farm.currentTargetNode = nil
                farm.currentNodeStartTime = 0
                needNewNode = true
            end
        end

        if needNewNode then
            farm.lastNodeSearchTime = now
            local nearestDistSq = math.huge
            local nearestNode = nil
            local fallbackNode = nil
            local fallbackDistSq = math.huge
            -- Vertical slack: the farm radius is 2D, the spatial query is a sphere
            local grassNodes = cache.grassNear(farm.anchorPos, farm.radius + 30)
            local inRadius, edible, cooled, walled = 0, 0, 0, 0

            for _, node in ipairs(grassNodes) do
                if node.Parent then
                    local nodePos = cache.getNodePosition(node)
                    if get2DDistanceSq(farm.anchorPos, nodePos) <= farm.radiusSq then
                        inRadius += 1
                        if not farm.onlyMatureGrass or farm.isEdible(node) then
                            edible += 1
                            local nodeId = cache.getNodeID(node)
                            if nodeId then
                                -- Prefer Golden / fully grown grass: value 2 counts as half the distance
                                local value = math.max(farm.nodeValue(node), 0.05)
                                local distFromGhostSq = get2DDistanceSq(ghostPos, nodePos) / (value * value)
                                local blacklistedAt = cache.nodeBlacklist[node]
                                if blacklistedAt and now - blacklistedAt <= 10 then
                                    cooled += 1
                                else
                                    if distFromGhostSq < fallbackDistSq then
                                        fallbackDistSq = distFromGhostSq
                                        fallbackNode = node
                                    end

                                    if distFromGhostSq < nearestDistSq then
                                        local isBlocked = false
                                        if farm.collisionDetection then
                                            isBlocked = farm.hasWallBetween(rootPos, nodePos)
                                        end

                                        if isBlocked then
                                            walled += 1
                                        else
                                            nearestDistSq = distFromGhostSq
                                            nearestNode = node
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end

            local chosenNode = nearestNode or (not farm.collisionDetection and fallbackNode)
            if chomp.debug then
                if now - (chomp.lastPickLog or 0) >= 1 then
                    chomp.lastPickLog = now
                    chomp.log("pick", { inRadius = inRadius, edible = edible, cooled = cooled, walled = walled, chosen = chosenNode and cache.getNodeID(chosenNode) or nil, dist = chosenNode and math.sqrt(get2DDistanceSq(rootPos, cache.getNodePosition(chosenNode))) or nil, x = rootPos.X, z = rootPos.Z })
                end
            end
            if chosenNode then
                farm.currentTargetNode = chosenNode
                farm.currentNodeStartTime = now
                cache.nodeBlacklist[chosenNode] = now
                farm.lastNodeSearchTime = 0
            else
                farm.currentTargetNode = nil
                farm.currentNodeStartTime = 0
                if not farm.nextRandomPos or get2DDistanceSq(rootPos, farm.nextRandomPos) < 25 then
                    farm.nextRandomPos = farm.pickWanderPos(rootPos)
                end
            end
        end

        if farm.currentTargetNode and farm.currentTargetNode.Parent then
            targetPos = cache.getNodePosition(farm.currentTargetNode)
        else
            targetPos = farm.nextRandomPos
        end

    elseif farm.pattern == "Circle" then
        local currentRadius = farm.radius * math.abs(math.sin(farm.patternTimer * 0.2))
        local angle = farm.patternTimer * 1.5
        targetPos = farm.anchorPos + Vector3.new(math.cos(angle) * currentRadius, 0, math.sin(angle) * currentRadius)

    elseif farm.pattern == "Square" then
        targetPos = farm.anchorPos + Vector3.new(math.sin(farm.patternTimer * 1.8) * farm.radius, 0, math.cos(farm.patternTimer * 0.2) * farm.radius)

    elseif farm.pattern == "Zigzag" then
        targetPos = farm.anchorPos + Vector3.new(math.sin(farm.patternTimer * 1.3) * farm.radius, 0, math.cos(farm.patternTimer * 1.9) * farm.radius)

    elseif farm.pattern == "Random" then
        if not farm.nextRandomPos or get2DDistanceSq(rootPos, farm.nextRandomPos) < 25 then
            farm.nextRandomPos = farm.pickWanderPos(rootPos)
        end
        targetPos = farm.nextRandomPos
    end

    if targetPos and (now - farm.lastMoveTime > 0.05) then
        -- Forward obstacle check & dynamic wall deflection
        if farm.collisionDetection and not farm.isUnsticking then
            local moveVec = targetPos - rootPos
            local moveDist = Vector3.new(moveVec.X, 0, moveVec.Z).Magnitude
            if moveDist > 1.5 then
                local moveDir = Vector3.new(moveVec.X, 0, moveVec.Z).Unit
                local adjustedPos, shouldJump = farm.checkForwardWall(rootPos, moveDir, math.min(moveDist, 5.0))
                if shouldJump and humanoid then
                    humanoid.Jump = true
                end
                if adjustedPos then
                    targetPos = adjustedPos
                end
            end
        end

        local offX = targetPos.X - farm.anchorPos.X
        local offZ = targetPos.Z - farm.anchorPos.Z
        local distSq = offX * offX + offZ * offZ
        if distSq > farm.radiusSq then
            local scale = farm.radius / math.sqrt(distSq)
            targetPos = Vector3.new(farm.anchorPos.X + offX * scale, targetPos.Y, farm.anchorPos.Z + offZ * scale)
        end

        humanoid:MoveTo(targetPos)
        farm.lastMoveTime = now
    end
end

-- @file 30-fieldraid.lua
-- ==========================
-- FIELD RAID ENGINE (North River raid: wheat, raid mobs, chests, bank & restart)
-- ==========================
function fieldraid.runId()
    return plr:GetAttribute("CowFieldRaidId")
end

function fieldraid.inRaid()
    return fieldraid.runId() ~= nil
end

function fieldraid.fire(...)
    local remote = fieldraid.request
    if not remote or not remote.Parent then
        remote = cowRemotes:FindFirstChild("FieldRaidRequest")
        fieldraid.request = remote
    end
    if not remote then return false end
    return (pcall(remote.FireServer, remote, ...))
end

function fieldraid.setStatus(text)
    if fieldraid.status == text then return end
    fieldraid.status = text
    if fieldraid.statusCard then
        pcall(function()
            if fieldraid.statusCard.SetTitle then fieldraid.statusCard:Set(text) else fieldraid.statusCard:Set({ Title = "Field Raid", Content = text }) end
        end)
    end
end

function fieldraid.isRaidMob(part)
    return typeof(part) == "Instance" and part:IsA("BasePart") and part:GetAttribute("CowBiteTargetKind") == "RaidMob"
end

function fieldraid.mobAlive(part)
    return part.Parent ~= nil and (tonumber(part:GetAttribute("Health")) or 0) > 0
end

-- One pass over NorthRiverRaidView (hundreds of wheat cells): live mobs + available food, at most every 0.25 s
function fieldraid.scan(now, force)
    if not force and now - fieldraid.lastScan < 0.25 then return end
    fieldraid.lastScan = now
    local mobs, wheat = fieldraid.mobs, fieldraid.wheat
    table.clear(mobs)
    table.clear(wheat)
    local view = workspace:FindFirstChild("NorthRiverRaidView")
    if not view then return end
    for _, model in ipairs(view:GetChildren()) do
        local part = model:IsA("Model") and model.PrimaryPart
        if part then
            local kind = part:GetAttribute("CowBiteTargetKind")
            if kind == "RaidMob" then
                if fieldraid.mobAlive(part) then
                    mobs[#mobs + 1] = part
                elseif model.Name == "FieldOgre" then
                    fieldraid.boss.hp = 0 -- dead Ogre still in view
                end
            elseif kind == "RaidFood" and part:GetAttribute("Available") == true then
                wheat[#wheat + 1] = part
            end
        end
    end
end

-- Closest point of a wheat cell to pos (the game bites the nearest edge: FieldRaidLayout.MouthfulPoint)
function fieldraid.cellPoint(part, pos)
    local cf, half = part.CFrame, part.Size * 0.5
    local lp = cf:PointToObjectSpace(pos)
    return cf:PointToWorldSpace(Vector3.new(
        math.clamp(lp.X, -half.X, half.X), math.clamp(lp.Y, -half.Y, half.Y), math.clamp(lp.Z, -half.Z, half.Z)))
end

-- Best edible food: in reach, ripe first (like InputController), then richest (BaseCalories), then nearest;
-- otherwise the nearest. Skips cells we just bit.
function fieldraid.findWheat(rootPos, now)
    local best, bestDist, bestRipe, bestValue = nil, math.huge, false, 0
    local backLimit = fieldraid.backLimit(rootPos)
    for _, part in ipairs(fieldraid.wheat) do
        if part.Parent and part:GetAttribute("Available") == true then
            local id = part:GetAttribute("NodeId")
            local skipUntil = id and chomp.skip[id]
            local d = (id and not (skipUntil and now < skipUntil)) and (fieldraid.cellPoint(part, rootPos) - rootPos).Magnitude
            if d and (d <= chomp.REACH or part.Position.Z <= backLimit) then
                local inReach = d <= chomp.REACH
                local ripe = inReach and part:GetAttribute("RaidRipe") == true
                local value = inReach and (tonumber(part:GetAttribute("BaseCalories")) or 0) or 0
                local better
                if ripe ~= bestRipe then
                    better = ripe
                elseif value ~= bestValue then
                    better = value > bestValue
                else
                    better = d < bestDist
                end
                if better then
                    best, bestDist, bestRipe, bestValue = part, d, ripe, value
                end
            end
        end
    end
    return best, bestDist
end

function fieldraid.nearestMob(rootPos)
    local best, bestDist = nil, math.huge
    for _, part in ipairs(fieldraid.mobs) do
        if fieldraid.mobAlive(part) then
            local d = (part.Position - rootPos).Magnitude
            if d < bestDist then best, bestDist = part, d end
        end
    end
    return best, bestDist
end

-- ---------- Telegraph dodge: the game's own hit test (FieldRaidCombat.Contains) on server windups ----------
function fieldraid.combatMods()
    if fieldraid.combat and fieldraid.enemies then return fieldraid.combat, fieldraid.enemies end
    local shared = cowGame:FindFirstChild("Shared")
    local okC, combat = pcall(function() return require(shared.FieldRaidCombat) end)
    local okE, enemies = pcall(function() return require(shared.FieldRaidEnemies) end)
    if okC and okE then fieldraid.combat, fieldraid.enemies = combat, enemies end
    return fieldraid.combat, fieldraid.enemies
end

-- Windup / ProjectileAim / BarrageMark: Attack = { Move, Origin, Point, Forward, At, StrikeAt, EndsAt, WebStart, WebEnd, ... }
function fieldraid.addHazard(msg)
    local attack = msg.Attack
    if type(attack) ~= "table" or type(attack.StrikeAt) ~= "number" then return end
    local _, enemies = fieldraid.combatMods()
    if not enemies then return end
    local ok, def = pcall(enemies.Move, msg.Species, attack.Move)
    if not ok or type(def) ~= "table" or not def.Shape then return end
    -- Projectile windup (StrikeAt = release): sidestep just before the shot locks onto the cow
    if def.Projectile and msg.Kind == "Windup" and typeof(msg.Frame) == "CFrame" and root then
        local shooter = msg.Frame.Position
        if (root.Position - shooter).Magnitude <= (def.Range or 60) + 10 then
            local lead = attack.StrikeAt - workspace:GetServerTimeNow()
            task.delay(math.max(0, lead - 0.12), function() fieldraid.jink(shooter) end)
        end
    end
    local ends = tonumber(attack.EndsAt) or (attack.StrikeAt + 0.35)
    if def.Shape == "Tripline" then ends = math.max(ends, attack.StrikeAt + (def.ActiveSeconds or 1.6)) end
    local list = fieldraid.hazards
    -- Barrage marks add circles; other casts replace the actor's previous telegraph
    if msg.Kind ~= "BarrageMark" then
        for i = #list, 1, -1 do
            if list[i].id == msg.Id and not list[i].mark then table.remove(list, i) end
        end
    end
    if type(attack.Points) == "table" and not attack.Point then
        -- IceBarrage windup: one circle per pulse point
        local pulses = type(attack.PulseTimes) == "table" and attack.PulseTimes or {}
        for i, point in ipairs(attack.Points) do
            local strike = tonumber(pulses[i]) or attack.StrikeAt
            local one = table.clone(attack)
            one.Point, one.StrikeAt = point, strike
            list[#list + 1] = { id = msg.Id, def = def, attack = one, strike = strike, ends = strike + 0.35, mark = true }
        end
    else
        list[#list + 1] = { id = msg.Id, def = def, attack = attack, strike = attack.StrikeAt, ends = ends, mark = msg.Kind == "BarrageMark" }
    end
    -- React now (the warning arrives ~0.4 s before the hit) and once more just before it resolves
    task.defer(fieldraid.blinkDodge)
    local lead = attack.StrikeAt - workspace:GetServerTimeNow()
    if lead > 0.2 then task.delay(lead - 0.15, fieldraid.blinkDodge) end
end

-- Open, forward-only spot: ground under it and no wall/fence between the cow and it
function fieldraid.spotClear(from, spot)
    local up = Vector3.new(0, 2, 0)
    local dir = spot - from
    if workspace:Raycast(from + up, Vector3.new(dir.X, 0, dir.Z), raycastParams) then return false end
    local ground = workspace:Raycast(spot + Vector3.new(0, 6, 0), Vector3.new(0, -14, 0), raycastParams)
    return ground ~= nil and math.abs(ground.Position.Y - (from.Y - 3)) < 6
end

-- Arrows, stones and boulders aim at the cow's forecast when released and then fly too fast to react to:
-- blink 5-10 studs perpendicular to the shooter right before release, alternating sides
function fieldraid.jink(shooterPos)
    if not (fieldraid.auto or fieldraid.dodgeAssist) then return end
    if not root or not root.Parent or root.Anchored or not fieldraid.inRaid() then return end
    local pos = root.Position
    local toCow = Vector3.new(pos.X - shooterPos.X, 0, pos.Z - shooterPos.Z)
    if toCow.Magnitude < 0.5 then return end
    local side = Vector3.new(-toCow.Z, 0, toCow.X).Unit
    local serverNow = workspace:GetServerTimeNow()
    local first = fieldraid.jinkSide or 1
    for _, dist in ipairs({ 7, 10, 5 }) do
        for _, sgn in ipairs({ first, -first }) do
            local spot = pos + side * (dist * sgn)
            if spot.Z <= fieldraid.backLimit(pos) and not fieldraid.danger(spot, serverNow, 2.5) and fieldraid.spotClear(pos, spot) then
                fieldraid.jinkSide = -sgn
                fieldraid.lastBlink = os.clock()
                local look = root.CFrame.LookVector
                setRootCFrame(CFrame.lookAt(spot, spot + Vector3.new(look.X, 0, look.Z)))
                root.AssemblyLinearVelocity = Vector3.zero
                fieldraid.path, fieldraid.pathTarget = nil, nil
                fieldraid.jinks = (fieldraid.jinks or 0) + 1
                return true
            end
        end
    end
    return false
end

-- Instant step out of a telegraph that would land on the cow within ~1.2 s (walking is too slow)
function fieldraid.blinkDodge()
    if not (fieldraid.auto or fieldraid.dodgeAssist) then return end
    if not root or not root.Parent or root.Anchored or not fieldraid.inRaid() then return end
    local now = os.clock()
    if now - fieldraid.lastBlink < 0.18 then return end
    local serverNow = workspace:GetServerTimeNow()
    local pos = root.Position
    if not fieldraid.danger(pos, serverNow, 1.2) then return end
    local best, bestScore = nil, math.huge
    for _, r in ipairs({ 4, 7, 10, 14, 19, 25 }) do
        for k = 0, 15 do
            local a = k * math.pi / 8
            local spot = pos + Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
            if spot.Z <= fieldraid.backLimit(pos) and not fieldraid.danger(spot, serverNow, 2.5) then
                local score = r + (spot.Z - pos.Z) * 0.08
                if score < bestScore and fieldraid.spotClear(pos, spot) then best, bestScore = spot, score end
            end
        end
        if best then break end
    end
    if not best then return end
    fieldraid.lastBlink = now
    local look = root.CFrame.LookVector
    setRootCFrame(CFrame.lookAt(best, best + Vector3.new(look.X, 0, look.Z)))
    root.AssemblyLinearVelocity = Vector3.zero
    fieldraid.path, fieldraid.pathTarget = nil, nil
    fieldraid.blinks = (fieldraid.blinks or 0) + 1
end

function fieldraid.dropHazards(id)
    local list = fieldraid.hazards
    for i = #list, 1, -1 do
        if list[i].id == id then table.remove(list, i) end
    end
end

-- Would standing at pos be hit by a telegraph resolving within `horizon` s? (webs: while active)
-- Safety margin around the cow: latency and the game's forecast aim land hits 1-2 studs outside the
-- exact shape (hit log: GuardArrow hits at 2.6-2.8 studs from a 2.7-stud circle)
local DANGER_MARGIN = 1.6
local MARGIN_OFFSETS = {
    Vector3.zero, Vector3.new(DANGER_MARGIN, 0, 0), Vector3.new(-DANGER_MARGIN, 0, 0),
    Vector3.new(0, 0, DANGER_MARGIN), Vector3.new(0, 0, -DANGER_MARGIN),
}

-- Flat distance from p to segment a-b
local function segDist(p, a, b)
    local ab = Vector3.new(b.X - a.X, 0, b.Z - a.Z)
    local ap = Vector3.new(p.X - a.X, 0, p.Z - a.Z)
    local len2 = ab:Dot(ab)
    if len2 < 1e-4 then return ap.Magnitude end
    local s = math.clamp(ap:Dot(ab) / len2, 0, 1)
    return (ap - ab * s).Magnitude
end

function fieldraid.danger(pos, serverNow, horizon)
    local combat = fieldraid.combat
    if not combat then return false end
    for _, h in ipairs(fieldraid.hazards) do
        if serverNow <= h.ends and h.strike - serverNow <= horizon then
            local a = h.attack
            if typeof(a.Launch) == "Vector3" and typeof(a.FlightEnd) == "Vector3" then
                -- Aimed projectile: it hits anything along its flight (FieldRaidCombat.ArrowContact)
                if segDist(pos, a.Launch, a.FlightEnd) <= (h.def.Radius or 3) + DANGER_MARGIN then return true end
            elseif h.def.Shape == "Tripline" then
                local ok, hit = pcall(combat.Contains, h.def, a, pos, 4)
                if ok and hit then return true end
            else
                for _, off in ipairs(MARGIN_OFFSETS) do
                    local ok, hit = pcall(combat.Contains, h.def, a, pos + off, 5)
                    if ok and hit then return true end
                end
            end
        end
    end
    return false
end


-- Nearest safe spot on rings around the cow; prefers spots away from the casters. Returns nil if none needed.
function fieldraid.dodgeStep(now, rootPos)
    local list = fieldraid.hazards
    if #list == 0 then return false end
    fieldraid.blinkDodge()
    local serverNow = workspace:GetServerTimeNow()
    for i = #list, 1, -1 do
        if serverNow > list[i].ends then table.remove(list, i) end
    end
    local vel = root and root.AssemblyLinearVelocity or Vector3.zero
    -- Also look where the cow will be: barrage marks and webs are aimed ahead of a moving cow
    local flatVel = Vector3.new(vel.X, 0, vel.Z)
    local ahead = rootPos + flatVel * 0.35
    local farAhead = rootPos + flatVel * 0.8
    if not fieldraid.danger(rootPos, serverNow, 1.6) and not fieldraid.danger(ahead, serverNow, 1.6)
        and not fieldraid.danger(farAhead, serverNow, 1.6) then
        if fieldraid.dodgeTarget and now < fieldraid.dodgeUntil then
            humanoid:MoveTo(fieldraid.dodgeTarget)
            return true
        end
        fieldraid.dodgeTarget = nil
        return false
    end
    local best, bestScore = nil, math.huge
    for _, r in ipairs({ 6, 10, 15, 21 }) do
        for k = 0, 15 do
            local a = k * math.pi / 8
            local spot = rootPos + Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
            if spot.Z <= fieldraid.backLimit(rootPos) and not fieldraid.danger(spot, serverNow, 2.5) then
                -- prefer short moves that keep heading deeper (-Z)
                local score = r + (spot.Z - rootPos.Z) * 0.08
                if score < bestScore then best, bestScore = spot, score end
            end
        end
        if best then break end
    end
    if best then
        fieldraid.dodgeTarget, fieldraid.dodgeUntil = best, now + 0.6
        fieldraid.path, fieldraid.pathTarget = nil, nil
        humanoid:MoveTo(best)
        fieldraid.lastMove = now
        fieldraid.setStatus("Dodging telegraph")
    end
    return true
end

function fieldraid.face(pos)
    if not root then return end
    local rp = root.Position
    local dx, dz = pos.X - rp.X, pos.Z - rp.Z
    local len = math.sqrt(dx * dx + dz * dz)
    if len <= 0.1 then return end
    -- Already inside the bite cone (dot >= 0.9): don't snap the root, it stutters the walk
    local look = root.CFrame.LookVector
    if (look.X * dx + look.Z * dz) / len >= 0.95 then return end
    root.CFrame = CFrame.lookAt(rp, Vector3.new(pos.X, rp.Y, pos.Z))
end

-- The server pairs raid bites with an active raid graze (FieldRaidGraze.Hold sends GrazeStart once per run)
function fieldraid.ensureGraze()
    local run = fieldraid.runId()
    if run and fieldraid.grazeRun ~= run then
        fieldraid.grazeRun = run
        fieldraid.fire("GrazeStart", run)
    end
end

-- The one packed supply (FieldRaidLoadout.PackedSupplies holds one): id, unused?. nil until State.Loadout arrives.
function fieldraid.packedSupply()
    local charges = fieldraid.charges
    if type(charges) ~= "table" then return nil, nil end
    for _, id in ipairs(fieldraid.SUPPLY_ORDER) do
        if charges[id] ~= nil then return id, charges[id] == 1 end
    end
    return nil, nil
end

-- Fire the packed supply at its moment: luck pot on reaching LUCK_LEVEL, Wind Charge at once, heal/armor
-- supplies at <= 40% hearts. Resent every 3 s until State reports the charge spent (max 5 tries).
-- Without Loadout data both luck pots are tried once at LUCK_LEVEL (the server rejects the unpacked one).
function fieldraid.useSupplies(run, now)
    if not fieldraid.suppliesOn then return end
    if fieldraid.supplyRun ~= run then
        fieldraid.supplyRun, fieldraid.supplyTries, fieldraid.supplyAt, fieldraid.supplyDone = run, 0, 0, false
    end
    if fieldraid.supplyDone then return end
    local id, ready = fieldraid.packedSupply()
    if id and not ready then
        fieldraid.supplyDone = true
        return
    end
    if fieldraid.supplyTries >= 5 or now - fieldraid.supplyAt < 3 then return end
    local hearts = tonumber(plr:GetAttribute("Hearts")) or 0
    local maxHearts = tonumber(plr:GetAttribute("MaxHealth")) or 0
    local ids
    if not id then
        if fieldraid.level < fieldraid.LUCK_LEVEL then return end
        ids, fieldraid.supplyDone = { "PotOfGreed", "PotOfLuck" }, true
    elseif fieldraid.LUCK_SECONDS[id] then
        if fieldraid.level < fieldraid.LUCK_LEVEL then return end
        ids = { id }
    elseif id == "WindCharge" then
        ids = { id }
    else
        if maxHearts <= 0 or hearts / maxHearts > 0.4 then return end
        ids = { id }
    end
    fieldraid.supplyTries += 1
    fieldraid.supplyAt = now
    for _, sid in ipairs(ids) do
        fieldraid.fire("UseSupply", { Run = run, Id = sid })
        local secs = fieldraid.LUCK_SECONDS[sid]
        if secs and not fieldraid.luckUntil then fieldraid.luckUntil = now + secs end
    end
end

-- Leave from anywhere in the run (skips the ferry/gate exit bonuses)
function fieldraid.quickLeave()
    local run = fieldraid.runId()
    if run then fieldraid.fire("QuickLeave", run) end
end

function fieldraid.leaveNow()
    local now = os.clock()
    if now - (fieldraid.lastQuickLeave or 0) < 3 then return end
    fieldraid.lastQuickLeave = now
    fieldraid.quickLeave()
end

-- Opening a chest: bites (auto-chomp, mob aura, raid farm) would turn the cow off the prompt and keep it grazing
function fieldraid.chestNear(now)
    return now - (fieldraid.chestEngageAt or 0) < 0.5
end

function fieldraid.chompWheat(now, rootPos)
    if not fieldraid.inRaid() or fieldraid.chestBusy or fieldraid.chestNear(now) then return false end
    fieldraid.scan(now)
    local part, dist = fieldraid.findWheat(rootPos, now)
    if not part or dist > chomp.REACH then return false end
    fieldraid.ensureGraze()
    if now - chomp.lastFire < chomp.getInterval(part) then return true end
    fieldraid.face(part.Position)
    if chomp.send(part:GetAttribute("NodeId"), part, now) then fieldraid.xpSent(part) end
    return true
end

-- Mob bite: same wire; the client only targets a raid mob it faces (dot >= 0.9), so face it first
function fieldraid.biteMob(part, now)
    if fieldraid.chestBusy or fieldraid.chestNear(now) then return false end
    if farm.lastChompedMob == part and now - farm.mobChompCooldown <= farm.mobAuraDelay then return false end
    if not dodge.isUnderground and not dodge.isDodging then
        fieldraid.face(part.Position)
    end
    fieldraid.ensureGraze()
    if chomp.send(part:GetAttribute("NodeId"), part, now) then
        fieldraid.xpSent(part)
        farm.lastChompedMob = part
        farm.mobChompCooldown = now
        chomp.onMobAttack(now)
        return true
    end
    return false
end

-- Forward-only (fields deepen toward -Z): pull any goal behind the cow up to its own row.
-- Only a manual Bank & Leave may walk back.
function fieldraid.forward(target, rootPos)
    local limit = fieldraid.backLimit(rootPos)
    if target.Z <= limit then return target end
    return Vector3.new(target.X, target.Y, math.max(rootPos.Z, math.min(limit, target.Z)))
end

-- Deepest field to walk to: XP Focus always runs to field 10 (Ogre's Acre)
function fieldraid.maxField()
    return fieldraid.focus == "XP Focus" and 10 or fieldraid.maxLevel
end

-- Z span of a field level (FieldRaidLayout.Band): depth runs from the planting's +Z edge toward -Z.
-- Returns entryZ (near edge), farZ; nil until the run's Planting is known.
local FIELD_DEPTHS = { 0, 55, 115, 180, 250, 325, 405, 490, 585, 690, 810.42096 }
-- Private arena Planting seen on every run so far (Reset event); used until the live one arrives
local PLANTING_FALLBACK = { Frame = CFrame.new(54.6875, 701.7, 30476.408), Size = Vector3.new(1080.0925, 1, 4052.1047) }
function fieldraid.bandZ(level)
    local planting = fieldraid.planting or PLANTING_FALLBACK
    if type(planting) ~= "table" or typeof(planting.Frame) ~= "CFrame" or typeof(planting.Size) ~= "Vector3" then return nil end
    level = math.clamp(level, 1, 10)
    local k = planting.Size.Z / FIELD_DEPTHS[11]
    local front = planting.Frame.Position.Z + planting.Size.Z * 0.5
    return front - FIELD_DEPTHS[level] * k, front - FIELD_DEPTHS[level + 1] * k
end

-- Furthest +Z the cow may aim. In the max field it roams the whole field (back to its entry line),
-- elsewhere only a couple of studs behind itself: never back into an earlier field.
function fieldraid.backLimit(rootPos)
    if fieldraid.leaving and fieldraid.exitVia == "gate" then return math.huge end
    if fieldraid.leaving and fieldraid.exitVia == "ferry" then
        local _, fpos = fieldraid.exitSpot("ferry")
        return math.max(rootPos.Z + fieldraid.BACK_SLACK, fpos.Z + 12)
    end
    local entry = fieldraid.farmEntryZ
    if entry and fieldraid.level >= fieldraid.maxField() then
        return math.max(rootPos.Z + fieldraid.BACK_SLACK, entry - 8)
    end
    return rootPos.Z + fieldraid.BACK_SLACK
end

-- Open field: direct MoveTo (smooth). After a snag (fence, rail, cart) jump + sidestep, then follow a
-- PathfindingService path for PATH_SECONDS. `free` skips the forward-only clamp (chests, the Ogre).
local PATH_SECONDS = 6
function fieldraid.walkTo(target, now, free)
    if not humanoid or not root then return end
    local here = root.Position
    if not free then target = fieldraid.forward(target, here) end
    if not fieldraid.stuckPos or (here - fieldraid.stuckPos).Magnitude > 2 then
        fieldraid.stuckPos, fieldraid.stuckAt = here, now
    elseif now - fieldraid.stuckAt > 2.5 then
        fieldraid.stuckPos, fieldraid.stuckAt = here, now
        fieldraid.path, fieldraid.pathTarget, fieldraid.pathAt = nil, nil, 0
        fieldraid.pathUntil = now + 1.2 + PATH_SECONDS
        fieldraid.nudgeDir = -fieldraid.nudgeDir
        fieldraid.nudgeUntil = now + 1.2
        humanoid.Jump = true
    end
    if now < fieldraid.nudgeUntil then
        local dir = Vector3.new(target.X - here.X, 0, target.Z - here.Z)
        local side = dir.Magnitude > 0.1 and Vector3.new(-dir.Z, 0, dir.X).Unit or Vector3.new(1, 0, 0)
        fieldraid.moveGoal(here + side * (12 * fieldraid.nudgeDir), now)
        return
    end
    local usePath = now < (fieldraid.pathUntil or 0) or (fieldraid.leaving and fieldraid.exitVia == "gate")
    if not usePath or (target - here).Magnitude < 30 then
        fieldraid.path, fieldraid.pathTarget = nil, nil
        fieldraid.moveGoal(target, now)
        return
    end
    if fieldraid.pathTarget and ((fieldraid.pathTarget - target).Magnitude > 40 or now - fieldraid.pathAt > PATH_SECONDS) then
        fieldraid.path, fieldraid.pathTarget = nil, nil
    end
    if not fieldraid.path and not fieldraid.pathBusy and now - fieldraid.pathAt > 2 then
        fieldraid.pathBusy, fieldraid.pathAt = true, now
        local from = here
        task.spawn(function()
            local ok, waypoints = pcall(function()
                local path = PathfindingService:CreatePath({ AgentRadius = 2.5, AgentHeight = 5, AgentCanJump = true })
                path:ComputeAsync(from, target)
                if path.Status ~= Enum.PathStatus.Success then return nil end
                return path:GetWaypoints()
            end)
            fieldraid.pathBusy = false
            if ok and waypoints and #waypoints > 1 then
                fieldraid.path, fieldraid.pathTarget, fieldraid.pathIndex = waypoints, target, 2
            end
        end)
    end
    local goal = target
    local path = fieldraid.path
    if path then
        local wp = path[fieldraid.pathIndex]
        while wp and (Vector3.new(wp.Position.X, 0, wp.Position.Z) - Vector3.new(here.X, 0, here.Z)).Magnitude < 3 do
            fieldraid.pathIndex += 1
            wp = path[fieldraid.pathIndex]
        end
        if wp then
            goal = free and wp.Position or fieldraid.forward(wp.Position, here)
            if wp.Action == Enum.PathWaypointAction.Jump then humanoid.Jump = true end
        else
            fieldraid.path, fieldraid.pathTarget = nil, nil
        end
    end
    fieldraid.moveGoal(goal, now)
end

-- MoveTo only when the goal really moved (or every second, MoveTo times out at 8 s): steady heading
function fieldraid.moveGoal(goal, now)
    local last = fieldraid.lastGoal
    -- lastMove == goalAt: no other MoveTo (dodge, meadow, start) redirected the cow since
    if last and fieldraid.lastMove == fieldraid.goalAt and now - fieldraid.goalAt < 1 then
        local moved = (last - goal).Magnitude
        if moved < 1.5 or (now - fieldraid.goalAt < 0.15 and moved < 8) then return end
    end
    fieldraid.lastGoal, fieldraid.lastMove, fieldraid.goalAt = goal, now, now
    humanoid:MoveTo(goal)
end

function fieldraid.stopWalk()
    fieldraid.path, fieldraid.pathTarget, fieldraid.lastGoal = nil, nil, nil
    if humanoid and root and fieldraid.lastMove > 0 then
        fieldraid.lastMove = 0
        humanoid:MoveTo(root.Position)
    end
end

-- @file 31-fieldraid-run.lua
-- Raid arenas are separate models (PrivateFieldRaids, FR<course id>, ...) at different X offsets:
-- the cow's arena is the one (with HarvestLandings) whose pivot is nearest the cow
function fieldraid.arena()
    local cowWorld = workspace:FindFirstChild("CowWorld")
    local geometry = cowWorld and cowWorld:FindFirstChild("Geometry")
    if not geometry then return nil end
    local from = root and root.Parent and root.Position
    if not from then return geometry:FindFirstChild("PrivateFieldRaids") end
    local best, bestD = nil, math.huge
    for _, model in ipairs(geometry:GetChildren()) do
        if (model.Name == "PrivateFieldRaids" or string.sub(model.Name, 1, 2) == "FR") and model:IsA("Model") and model:FindFirstChild("HarvestLandings") then
            local ok, pivot = pcall(function() return model:GetPivot().Position end)
            local d = ok and math.abs(pivot.X - from.X) or math.huge
            if d < bestD then best, bestD = model, d end
        end
    end
    return best
end

-- Chest + gate prompts of the private arena (rescanned every 1.5 s: they stream in as the cow moves)
function fieldraid.prompts(now)
    if now - fieldraid.lastPromptScan < 1.5 then return end
    fieldraid.lastPromptScan = now
    table.clear(fieldraid.chestPrompts)
    fieldraid.gatePrompt, fieldraid.ferryPrompt = nil, nil
    local arena = fieldraid.arena()
    if not arena then return end
    for _, d in ipairs(arena:GetDescendants()) do
        if d:IsA("ProximityPrompt") then
            if d.Name == "OpenHarvestChest" then
                table.insert(fieldraid.chestPrompts, d)
            elseif d.Name == "GateExit" then
                fieldraid.gatePrompt = d
            elseif d.Name == "RiverExit" then
                fieldraid.ferryPrompt = d
            end
        end
    end
end

function fieldraid.promptPos(prompt)
    local holder = prompt.Parent
    if holder and holder:IsA("BasePart") then return holder.Position end
    if holder and holder:IsA("Attachment") then return holder.WorldPosition end
    if holder and holder:IsA("Model") then return holder:GetPivot().Position end
    return nil
end

function fieldraid.firePrompt(prompt)
    if fireproximityprompt then
        return (pcall(fireproximityprompt, prompt))
    end
    return false
end

-- Walk to and open the nearest earned chest (prompt enabled for us, model not Open). Whole field width,
-- up to CHEST_BACK studs behind the cow (CHEST_BACK_TRIED once fired at: the server drops some fires).
-- Re-fired every CHEST_REFIRE s, holding still meanwhile; after CHEST_FAST fires every 6 s; CHEST_MAX gives up.
local CHEST_RANGE, CHEST_BACK, CHEST_BACK_TRIED = 600, 25, 150
local CHEST_REFIRE, CHEST_FAST, CHEST_MAX = 1.2, 5, 8
function fieldraid.tryChest(now, rootPos)
    local best, bestPos, bestD = nil, nil, CHEST_RANGE
    for _, prompt in ipairs(fieldraid.chestPrompts) do
        local owner = prompt:GetAttribute("RaidChestOwner")
        local fires = fieldraid.chestFires[prompt] or 0
        local model = prompt:FindFirstAncestorOfClass("Model")
        if prompt.Parent and prompt.Enabled and (owner == nil or owner == plr.UserId) and fires < CHEST_MAX
            and not (model and model:GetAttribute("Open") == true) then
            local since = now - (fieldraid.chestTried[prompt] or 0)
            if since <= CHEST_REFIRE then
                -- Fired just now: stay put (no dodge/blitz) until ChestOpening sets chestBusy or the refire
                fieldraid.stopWalk()
                return true
            end
            local pos = since > (fires < CHEST_FAST and CHEST_REFIRE or 6) and fieldraid.promptPos(prompt)
            local d = pos and (pos - rootPos).Magnitude or math.huge
            if d < bestD and pos.Z <= rootPos.Z + (fires > 0 and CHEST_BACK_TRIED or CHEST_BACK) then
                best, bestPos, bestD = prompt, pos, d
            end
        end
    end
    if not best then return false end
    if bestD <= 20 then
        fieldraid.chestEngageAt = now
        fieldraid.face(bestPos)
    end
    if bestD > math.max(4, best.MaxActivationDistance - 2) then
        fieldraid.walkTo(bestPos, now, true)
        fieldraid.setStatus(string.format("Walking to harvest chest (%d studs)", math.floor(bestD)))
    else
        fieldraid.stopWalk()
        fieldraid.chestTried[best] = now
        fieldraid.chestFires[best] = (fieldraid.chestFires[best] or 0) + 1
        -- End the raid graze first (FieldRaidGraze sends GrazeStop on release); ensureGraze restarts it after
        local run = fieldraid.runId()
        if run and fieldraid.grazeRun == run then
            fieldraid.fire("GrazeStop", run)
            fieldraid.grazeRun = nil
        end
        fieldraid.firePrompt(best)
        fieldraid.setStatus("Opening harvest chest")
    end
    return true
end

-- Plot chests line up on one lane (CHEST_LANE_X from the Planting center): X to steer for while chest
-- plots remain ahead (fields 1-9), so they stream in and land in reach. nil = no lane.
function fieldraid.chestLaneX()
    if fieldraid.level > fieldraid.LAST_CHEST_LEVEL then return nil end
    local planting = fieldraid.planting or PLANTING_FALLBACK
    if type(planting) ~= "table" or typeof(planting.Frame) ~= "CFrame" then return nil end
    return planting.Frame.Position.X + fieldraid.CHEST_LANE_X
end

function fieldraid.fmtCal(n)
    if n >= 1e9 then return string.format("%.2fB", n / 1e9) end
    if n >= 1e6 then return string.format("%.1fM", n / 1e6) end
    return tostring(math.floor(n))
end

-- Leave the run through an exit prompt: the River ferry (RiverExit, end of field 10, forward) or the
-- Mill gate (GateExit, back at the start). Prompts stream in late, so walk to the known spot meanwhile.
function fieldraid.exitSpot(via)
    local prompt = via == "ferry" and fieldraid.ferryPrompt or fieldraid.gatePrompt
    local pos = prompt and prompt.Parent and fieldraid.promptPos(prompt)
    if pos then return prompt, pos end
    local planting = fieldraid.planting or PLANTING_FALLBACK
    return nil, planting.Frame.Position + (via == "ferry" and fieldraid.FERRY_REL or fieldraid.GATE_REL)
end

-- Manual Bank & Leave picks the nearer exit; Loot Runs always take the ferry (never walk back)
function fieldraid.pickExit(rootPos)
    local _, ferry = fieldraid.exitSpot("ferry")
    local _, gate = fieldraid.exitSpot("gate")
    return (ferry - rootPos).Magnitude <= (gate - rootPos).Magnitude and "ferry" or "gate"
end

function fieldraid.bank(now, rootPos)
    local via = fieldraid.exitVia or fieldraid.pickExit(rootPos)
    fieldraid.exitVia = via
    local prompt, pos = fieldraid.exitSpot(via)
    local label = via == "ferry" and "River ferry" or "Mill gate"
    local d = (pos - rootPos).Magnitude
    if not prompt and now - (fieldraid.lastStream or 0) > 5 and d < 400 then
        fieldraid.lastStream = now
        task.spawn(function() pcall(function() plr:RequestStreamAroundAsync(pos, 5) end) end)
    end
    if prompt and d <= math.max(4, prompt.MaxActivationDistance - 1.5) then
        fieldraid.stopWalk()
        if now - (fieldraid.lastGateFire or 0) > 3 then
            fieldraid.lastGateFire = now
            fieldraid.firePrompt(prompt)
            fieldraid.setStatus("Leaving at the " .. label)
        end
        return
    end
    fieldraid.travel(pos, now)
    fieldraid.setStatus(string.format("Leaving (%s): %d studs to the %s", tostring(fieldraid.leaving), math.floor(d), label))
end

-- Harvest meadow (after the ferry; player attribute CowFieldRaidRewardRoom): open our gold chest
-- (CowWorld.Dynamic, RaidChestOwner = us), then "Return to town" (Meadow gate HomePrompt)
function fieldraid.meadow(now, rootPos)
    if fieldraid.chestBusy then
        if fieldraid.chestToken and not fieldraid.chestClosed and now - fieldraid.chestOpenedAt > 0.6 then
            fieldraid.chestClosed = true
            fieldraid.fire("CloseChest", fieldraid.chestToken)
        end
        fieldraid.setStatus("Harvest meadow: collecting gold chest")
        return
    end
    -- The gold chest streams in after arrival: rescan fast until it's found, and never take the gate
    -- before it is open (or 10 s passed with no chest)
    local room = plr:GetAttribute("CowFieldRaidRewardRoom")
    if fieldraid.meadowRoom ~= room then
        fieldraid.meadowRoom, fieldraid.meadowAt, fieldraid.meadowOpened = room, now, false
    end
    if now - (fieldraid.lastMeadowScan or 0) > (fieldraid.meadowChest and 2 or 0.5) then
        fieldraid.lastMeadowScan = now
        fieldraid.meadowChest, fieldraid.homePrompt = nil, nil
        local cowWorld = workspace:FindFirstChild("CowWorld")
        local dynamic = cowWorld and cowWorld:FindFirstChild("Dynamic")
        if dynamic then
            for _, d in ipairs(dynamic:GetDescendants()) do
                local model = d:IsA("ProximityPrompt") and d.Name == "OpenHarvestChest" and d:FindFirstAncestorOfClass("Model")
                if model and (d:GetAttribute("RaidChestOwner") or model:GetAttribute("RaidChestOwner")) == plr.UserId then
                    fieldraid.meadowChest = d
                end
            end
        end
        local arena = fieldraid.arena()
        local landings = arena and arena:FindFirstChild("HarvestLandings")
        if landings then
            for _, d in ipairs(landings:GetDescendants()) do
                if d:IsA("ProximityPrompt") and d.Name == "HomePrompt" then fieldraid.homePrompt = d end
            end
        end
    end
    local chest = fieldraid.meadowChest
    local chestModel = chest and chest:FindFirstAncestorOfClass("Model")
    local chestUnopened = chest and chest.Parent and chest.Enabled and not (chestModel and chestModel:GetAttribute("Open") == true)
    if chest and chest.Parent and not chestUnopened then fieldraid.meadowOpened = true end
    local target, label = nil, nil
    if chestUnopened then
        target, label = chest, "gold chest"
    elseif not fieldraid.meadowOpened and now - fieldraid.meadowAt < 10 then
        fieldraid.setStatus("Harvest meadow: waiting for the gold chest")
        return
    elseif fieldraid.homePrompt and fieldraid.homePrompt.Parent and fieldraid.homePrompt.Enabled then
        target, label = fieldraid.homePrompt, "Meadow gate"
    end
    if not target then
        fieldraid.setStatus("Harvest meadow: waiting for prompts")
        return
    end
    local pos = fieldraid.promptPos(target)
    if not pos then return end
    local d = (pos - rootPos).Magnitude
    if d > math.max(4, target.MaxActivationDistance - 2) then
        if humanoid and now - fieldraid.lastMove > 0.25 then
            fieldraid.lastMove = now
            humanoid:MoveTo(pos)
        end
        fieldraid.setStatus("Harvest meadow: walking to " .. label)
        return
    end
    if now - (fieldraid.lastMeadowFire or 0) > 3 then
        fieldraid.lastMeadowFire = now
        if target == chest then fieldraid.chestTried[chest] = now end
        fieldraid.firePrompt(target)
        fieldraid.setStatus(target == chest and "Harvest meadow: opening gold chest" or "Harvest meadow: returning to town")
    end
end

-- Outside a raid: walk to the camp sign-up ("Set out") and start a solo run
-- Green gathering zone by the sign-up counter: the server only starts a run for a cow standing inside it.
-- Its floor (GatheringFloor, 48x35) sits ~18 studs inside the arc wall, so its center is a safe spot.
function fieldraid.gatherSpot()
    local node = workspace:FindFirstChild("CowWorld")
    for _, name in ipairs({ "Decorations", "HayRaidEntrance", "Gathering Markers", "GatheringBoundary", "GatheringFloor" }) do
        node = node and node:FindFirstChild(name)
    end
    return node and node:IsA("BasePart") and node.Position or nil
end

function fieldraid.startRun(now, rootPos)
    if now - fieldraid.returnedAt < 6 then
        -- The harvest meadow can open a moment after the run ends: hold on until it can't any more
        if now - fieldraid.returnedAt > 2 then autopilot.release("raid") end
        fieldraid.setStatus("Back at camp")
        return
    end
    if autopilot.enabled then
        -- A start that was already sent can still land: keep the claim until the server has answered
        local pending = now - fieldraid.lastStartTry < fieldraid.START_WAIT
        local nextUp = not pending and autopilot.nextUp()
        if nextUp then
            fieldraid.stopWalk()
            autopilot.release("raid")
            fieldraid.setStatus("Waiting: " .. nextUp .. " goes first")
            return
        end
        if not autopilot.claim("raid") then
            fieldraid.setStatus("Waiting: " .. tostring(autopilot.holder()) .. " has the cow")
            return
        end
    end
    local cowWorld = workspace:FindFirstChild("CowWorld")
    local geometry = cowWorld and cowWorld:FindFirstChild("Geometry")
    local camp = geometry and geometry:FindFirstChild("FieldRaids")
    local entry = camp and camp:FindFirstChild("Entry")
    local signup = entry and entry.Value
    if not signup or not signup:IsA("BasePart") then
        if not fieldraid.campTeleport(now) then fieldraid.setStatus("Go to the Field Raid camp (sign-up not loaded)") end
        return
    end
    -- The server ignores "Solo" unless the cow stands in the green gathering zone: walk onto its center
    local spot = fieldraid.gatherSpot() or signup.Position
    local off = spot - rootPos
    local d = Vector3.new(off.X, 0, off.Z).Magnitude
    if d > 3 then
        if d > 250 then
            if not fieldraid.campTeleport(now) then
                fieldraid.setStatus(string.format("Go to the Field Raid camp (%d studs)", math.floor(d)))
            end
            return
        end
        if d < 30 and humanoid then
            -- direct MoveTo: walkTo's forward-only clamp would stall short of the circle
            fieldraid.path, fieldraid.pathTarget = nil, nil
            fieldraid.lastMove = now
            humanoid:MoveTo(spot)
        else
            fieldraid.walkTo(spot, now)
        end
        fieldraid.setStatus("Walking into raid gathering zone")
        return
    end
    fieldraid.stopWalk()
    if now - fieldraid.lastStartTry < 12 then return end
    fieldraid.lastStartTry = now
    fieldraid.startTries += 1
    local prompt = signup:FindFirstChildWhichIsA("ProximityPrompt", true)
    if prompt then fieldraid.firePrompt(prompt) end
    task.delay(0.8, function()
        if fieldraid.auto and not fieldraid.inRaid() and autopilot.claim("raid") then fieldraid.fire("Solo", 1) end
    end)
    fieldraid.setStatus("Starting solo raid (try " .. fieldraid.startTries .. ")")
end

function fieldraid.setSprint(on, now)
    if fieldraid.sprinting == on and now - (fieldraid.sprintAt or 0) < 5 then return end
    fieldraid.sprinting, fieldraid.sprintAt = on, now
    local remote = cowRemotes:FindFirstChild("SprintRequest")
    if remote then pcall(remote.FireServer, remote, on) end
end

function fieldraid.travel(target, now, free)
    fieldraid.setSprint(true, now)
    fieldraid.walkTo(target, now, free)
end

-- Teleport onto the camp gathering zone (sign-up counter until the zone streams in). Not mid-run or in the meadow.
function fieldraid.campTeleport(now)
    if fieldraid.inRaid() or plr:GetAttribute("CowFieldRaidRewardRoom") or not root or not root.Parent then return false end
    local t = os.clock()
    if now and t - fieldraid.lastCampTp < 5 then return false end
    if caravan.blocked() or not caravan.groundAt(fieldraid.gatherSpot() or fieldraid.CAMP_POS) then return false end
    fieldraid.lastCampTp = t
    fieldraid.stopWalk()
    setRootCFrame(CFrame.new((fieldraid.gatherSpot() or fieldraid.CAMP_POS) + Vector3.new(0, 4, 0)))
    fieldraid.setStatus("Teleported to the Field Raid camp")
    return true
end

-- Field Ogre: part (when in view), position, worth chasing (alive and its HP moved within OGRE_GIVEUP s), hp
function fieldraid.ogreState(now)
    local b = fieldraid.boss
    local part
    for _, p in ipairs(fieldraid.mobs) do
        if p.Parent and p.Parent.Name == "FieldOgre" then part = p break end
    end
    local hp = part and (tonumber(part:GetAttribute("Health")) or 0) or b.hp
    if hp <= 0 then return nil, nil, false, 0 end
    if hp ~= b.seenHp then b.seenHp, b.seenAt = hp, now end
    local pos = part and part.Position or b.pos
    return part, pos, typeof(pos) == "Vector3" and now - b.seenAt < fieldraid.OGRE_GIVEUP, hp
end

-- Kill Field Ogre: chase and bite it (hitbox surface within MOB_RANGE) until it dies or the chase stalls
function fieldraid.huntOgre(now, rootPos)
    if not fieldraid.killOgre or fieldraid.level < 10 then return false end
    local part, pos, chase, hp = fieldraid.ogreState(now)
    if not chase then return false end
    if part then
        if (fieldraid.cellPoint(part, rootPos) - rootPos).Magnitude <= fieldraid.MOB_RANGE then fieldraid.biteMob(part, now) end
    elseif now - (fieldraid.lastStream or 0) > 5 then
        fieldraid.lastStream = now
        task.spawn(function() pcall(function() plr:RequestStreamAroundAsync(pos, 5) end) end)
    end
    if (pos - rootPos).Magnitude > 4 then fieldraid.travel(pos, now, true) end
    fieldraid.setStatus(string.format("Hunting Field Ogre %d/%d HP", math.ceil(hp), fieldraid.boss.max))
    return true
end

-- @file 32-fieldraid-xp.lua
-- ==========================
-- XP FOCUS (port of field_raid_xp.lua Rush & Reset: blitz to F10, best XP/s target, marginal exit)
-- ==========================
fieldraid.xp = {
    est = 0, clock = 0, lastTick = 0, log = {}, hits = {}, sent = {}, runStartAt = nil, visitedMid = false, sweepDir = 1,
    -- FieldRaidPowerups kill XP; F10 food: wheat 1+3L, secondary 20+10L (GoldenApple 120)
    KILL_XP = { Spider = 20, Farmer = 40, VillageGuard = 70, VillageArcher = 75, CityGuard = 100, Warlock = 150, FieldOgre = 500 },
    SECONDARY = { GoldenApple = true, GoldMushroom = true, Mushroom = true, Clover = true, WildBarley = true },
    HIGH_PACK = { FieldOgre = true, Warlock = true, VillageArcher = true },
    EXIT_BONUS = 1500, EXIT_OVERHEAD = 8, RATE_WINDOW = 10, RUN_SPEED = 32,
}

function fieldraid.xpReset(now)
    local x = fieldraid.xp
    x.est, x.clock, x.lastTick, x.runStartAt, x.visitedMid = 0, 0, 0, now, false
    table.clear(x.log)
    table.clear(x.hits)
    table.clear(x.sent)
end

function fieldraid.xpSent(part)
    if fieldraid.focus ~= "XP Focus" then return end
    local id = part:GetAttribute("NodeId")
    if id then fieldraid.xp.sent[id] = part end
end

function fieldraid.xpSpecies(part)
    local model = part and part.Parent
    return model and model.Name or ""
end

function fieldraid.xpSecondary(part)
    local x = fieldraid.xp
    if x.SECONDARY[fieldraid.xpSpecies(part)] then return true end
    local fk = part:GetAttribute("FoodKind")
    return fk ~= nil and fk ~= "Wheat" and x.SECONDARY[tostring(fk)] == true
end

function fieldraid.xpGain(amt)
    local x = fieldraid.xp
    x.est += amt
    x.log[#x.log + 1] = { c = x.clock, amt = amt }
end

-- GrazeResult for one of our raid bites: food XP lands now, mob XP on EnemyDefeated
function fieldraid.xpResult(nodeId, accepted)
    local x = fieldraid.xp
    local part = x.sent[nodeId]
    if not part then return end
    x.sent[nodeId] = nil
    if not accepted then return end
    if part:GetAttribute("CowBiteTargetKind") == "RaidMob" then
        x.hits[nodeId] = fieldraid.xpSpecies(part)
    else
        local lv = math.clamp(tonumber(string.match(tostring(nodeId), "_F(%d+)_")) or fieldraid.level, 1, 10)
        fieldraid.xpGain(fieldraid.xpSecondary(part) and (20 + 10 * lv) or (1 + 3 * lv))
    end
end

-- XP/s over the last RATE_WINDOW seconds of F10 farming (drops older log entries)
function fieldraid.xpRate()
    local x = fieldraid.xp
    local log, cutoff, sum, keep = x.log, x.clock - x.RATE_WINDOW, 0, 0
    for i = 1, #log do
        local e = log[i]
        if e.c >= cutoff then
            keep += 1
            log[keep] = e
            sum += e.amt
        end
    end
    for i = #log, keep + 1, -1 do log[i] = nil end
    return sum / x.RATE_WINDOW
end

-- Leave when recent F10 XP/s drops below the whole run's XP/s (incl. exit bonus + time to the ferry)
function fieldraid.xpMarginalExit(now, rootPos)
    local x = fieldraid.xp
    if not x.runStartAt or x.clock < x.RATE_WINDOW or x.est < 300 then return false end
    local _, ferry = fieldraid.exitSpot("ferry")
    local exitSecs = (ferry - rootPos).Magnitude / x.RUN_SPEED + x.EXIT_OVERHEAD
    return fieldraid.xpRate() < (x.est + x.EXIT_BONUS) / math.max(1, now - x.runStartAt + exitSecs)
end

-- Best XP/s target inside field 10: part, pos, kind ("Secondary"|"Wheat"|"Mob"|"OgreFar"), label, high pack seen
function fieldraid.xpPick(rootPos, now, nearZ, farZ, allowFarmers)
    local x = fieldraid.xp
    local bestPart, bestPos, bestKind, bestLabel, bestScore = nil, nil, nil, nil, -1
    local highPack, ogreSeen = false, false
    for _, part in ipairs(fieldraid.wheat) do
        local pz = part.Position.Z
        local id = part:GetAttribute("NodeId")
        local skipUntil = id and chomp.skip[id]
        if part.Parent and id and pz <= nearZ + 12 and pz >= farZ - 12 and not (skipUntil and now < skipUntil) then
            local pt = fieldraid.cellPoint(part, rootPos)
            local d = (pt - rootPos).Magnitude
            local score, kind, label
            if fieldraid.xpSecondary(part) then
                score, kind, label = 120 / (0.6 + d / 32), "Secondary", fieldraid.xpSpecies(part)
            elseif d <= 45 then
                score, kind, label = 31 / (0.5 + d / 32), "Wheat", "F10 Wheat"
            end
            if score and score > bestScore then
                bestPart, bestPos, bestKind, bestLabel, bestScore = part, pt, kind, label, score
            end
        end
    end
    for _, part in ipairs(fieldraid.mobs) do
        local pz = part.Position.Z
        if fieldraid.mobAlive(part) and pz <= nearZ + 15 and pz >= farZ - 15 then
            local sp = fieldraid.xpSpecies(part)
            if x.HIGH_PACK[sp] then highPack = true end
            if sp == "FieldOgre" then ogreSeen = true end
            local d = (part.Position - rootPos).Magnitude
            if sp ~= "Farmer" or allowFarmers or d <= 28 then
                local hp = math.max(1, tonumber(part:GetAttribute("Health")) or 20)
                local score = ((x.KILL_XP[sp] or 40) * (x.HIGH_PACK[sp] and 1.35 or 1)) / math.max(0.5, hp / 22 + d / 32)
                if score > bestScore then
                    bestPart, bestPos, bestKind, bestLabel, bestScore = part, part.Position, "Mob", sp, score
                end
            end
        end
    end
    -- Ogre not streamed into NorthRiverRaidView yet: head for the server-reported boss position
    local b = fieldraid.boss
    if not ogreSeen and b.hp > 0 and typeof(b.pos) == "Vector3" and b.pos.Z <= nearZ + 15 and b.pos.Z >= farZ - 15 then
        local score = x.KILL_XP.FieldOgre / math.max(0.5, b.hp / 22 + (b.pos - rootPos).Magnitude / 32)
        if score > bestScore then
            bestPart, bestPos, bestKind, bestLabel = nil, b.pos, "OgreFar", "FieldOgre (far)"
        end
    end
    return bestPart, bestPos, bestKind, bestLabel, highPack
end

function fieldraid.biteFood(part, now)
    if fieldraid.chestBusy or fieldraid.chestNear(now) or now - chomp.lastFire < chomp.getInterval(part) then return end
    fieldraid.ensureGraze()
    fieldraid.face(part.Position)
    if chomp.send(part:GetAttribute("NodeId"), part, now) then fieldraid.xpSent(part) end
end

function fieldraid.xpTick(now, rootPos)
    local x = fieldraid.xp
    if fieldraid.level < 10 then
        -- Blitz: snatch golden foods within 35 studs ahead in F8/F9, else run on (along the chest lane)
        if fieldraid.level >= 8 then
            for _, part in ipairs(fieldraid.wheat) do
                if part.Parent and fieldraid.xpSecondary(part) then
                    local pt = fieldraid.cellPoint(part, rootPos)
                    local d = (pt - rootPos).Magnitude
                    if d <= 35 and pt.Z <= rootPos.Z + 8 then
                        if d <= chomp.REACH then fieldraid.biteFood(part, now) else fieldraid.travel(pt, now, true) end
                        fieldraid.setStatus(string.format("XP: F%d detour %s", fieldraid.level, fieldraid.xpSpecies(part)))
                        return
                    end
                end
            end
        end
        fieldraid.travel(Vector3.new(fieldraid.chestLaneX() or rootPos.X, rootPos.Y, rootPos.Z - 40), now)
        fieldraid.setStatus(string.format("XP: blitzing field %d -> 10 | ~%d XP", fieldraid.level, math.floor(x.est)))
        return
    end
    local nearZ, farZ = fieldraid.bandZ(10)
    if not nearZ then
        fieldraid.travel(rootPos + Vector3.new(0, 0, -40), now)
        return
    end
    local minX, maxX = fieldraid.sweepBounds()
    minX, maxX = minX or (rootPos.X - 180), maxX or (rootPos.X + 180)
    x.clock += x.lastTick > 0 and math.min(1, now - x.lastTick) or 0.1
    x.lastTick = now
    local midZ = (nearZ + farZ) * 0.5
    if rootPos.Z <= midZ + 15 then x.visitedMid = true end
    local part, pos, kind, label, highPack = fieldraid.xpPick(rootPos, now, nearZ, farZ, x.est < 550)
    local _, _, ogreAlive = fieldraid.ogreState(now)
    local ogreDead = fieldraid.boss.max > 0 and fieldraid.boss.hp <= 0
    local cleared = (x.visitedMid or ogreDead) and not highPack and not ogreAlive and kind ~= "Secondary"
    if cleared and fieldraid.xpMarginalExit(now, rootPos) then
        fieldraid.leaving, fieldraid.exitVia = "xp rate dropped", "ferry"
        fieldraid.path, fieldraid.pathTarget = nil, nil
        return
    end
    local tag = string.format(" (~%d XP)", math.floor(x.est))
    if pos then
        local d = (pos - rootPos).Magnitude
        if kind == "OgreFar" and now - (fieldraid.lastStream or 0) > 5 then
            fieldraid.lastStream = now
            task.spawn(function() pcall(function() plr:RequestStreamAroundAsync(pos, 5) end) end)
        end
        if part and kind == "Mob" then
            -- Big mobs (Ogre Scale 2.2): measure to the hitbox surface, keep closing in while chewing
            if (fieldraid.cellPoint(part, rootPos) - rootPos).Magnitude <= fieldraid.MOB_RANGE then
                fieldraid.biteMob(part, now)
                if d > 4 then fieldraid.travel(pos, now, true) end
                fieldraid.setStatus("XP F10: " .. label .. tag)
                return
            end
        elseif part and d <= chomp.REACH then
            fieldraid.biteFood(part, now)
            fieldraid.setStatus("XP F10: " .. label .. tag)
            return
        end
        fieldraid.travel(Vector3.new(math.clamp(pos.X, minX, maxX), rootPos.Y, math.clamp(pos.Z, farZ + 6, nearZ - 6)), now, true)
        fieldraid.setStatus(string.format("XP F10: %s (%d studs)%s", label, math.floor(d), tag))
        return
    end
    if not x.visitedMid then
        fieldraid.travel(Vector3.new(math.clamp(rootPos.X, minX, maxX), rootPos.Y, midZ), now, true)
        fieldraid.setStatus("XP F10: advancing to Ogre / Warlocks" .. tag)
        return
    end
    if (x.sweepDir > 0 and rootPos.X >= maxX - 20) or (x.sweepDir < 0 and rootPos.X <= minX + 20) then
        x.sweepDir = -x.sweepDir
    end
    fieldraid.travel(Vector3.new(x.sweepDir > 0 and maxX or minX, rootPos.Y, midZ), now, true)
    fieldraid.setStatus("XP F10: patrolling" .. tag)
end

function fieldraid.tick(now, rootPos)
    if now - fieldraid.lastTick < 0.1 then return end
    fieldraid.lastTick = now
    local run = fieldraid.runId()
    if not run then
        if fieldraid.run then
            fieldraid.run, fieldraid.leaving, fieldraid.grazeRun, fieldraid.exitVia, fieldraid.chestBusy = nil, false, nil, nil, false
            fieldraid.returnedAt = now
            fieldraid.stopWalk()
            fieldraid.setSprint(false, now)
        end
        if plr:GetAttribute("CowFieldRaidRewardRoom") then
            fieldraid.returnedAt = now
            fieldraid.meadow(now, rootPos)
            return
        end
        local blocked = caravan.blocked()
        if blocked then
            fieldraid.stopWalk()
            fieldraid.setStatus("Waiting: " .. blocked)
            return
        end
        fieldraid.startRun(now, rootPos)
        return
    end
    if fieldraid.run ~= run then
        fieldraid.run, fieldraid.runStartedAt, fieldraid.leaving, fieldraid.startTries, fieldraid.exitVia = run, now, false, 0, nil
        fieldraid.lastWheatSeen, fieldraid.farmEntryZ, fieldraid.sweepZ = now, nil, nil
        fieldraid.charges, fieldraid.luckUntil = nil, nil
        local b = fieldraid.boss
        b.hp, b.max, b.pos, b.seenHp, b.seenAt = 0, 0, nil, nil, 0
        table.clear(fieldraid.chestLevels)
        fieldraid.xpReset(now)
    end
    autopilot.claim("raid") -- also after a reload mid-raid
    fieldraid.useSupplies(run, now)
    if not fieldraid.planting and now - (fieldraid.lastSnapshotAsk or 0) > 10 then
        -- Reloaded mid-run: ask for the run snapshot (the game does this on join) to learn the Planting
        fieldraid.lastSnapshotAsk = now
        fieldraid.fire("Snapshot")
    end
    local maxField = fieldraid.maxField()
    if fieldraid.level >= maxField and not fieldraid.farmEntryZ then
        local entryZ = fieldraid.bandZ(maxField)
        fieldraid.farmEntryZ = entryZ or rootPos.Z
    end
    fieldraid.scan(now)
    fieldraid.prompts(now)
    local deeper = fieldraid.level < maxField
    -- Chest reveal: the server anchors the cow but it takes no damage (Hurt "chest_opening") and hearts
    -- refill. Stay in it until hearts are full, then close it and press on.
    if fieldraid.chestBusy then
        local hearts = tonumber(plr:GetAttribute("Hearts")) or 0
        local maxHearts = tonumber(plr:GetAttribute("MaxHealth")) or 0
        local left = math.max(0, math.floor(fieldraid.chestUntil - now))
        if fieldraid.chestToken and not fieldraid.chestClosed
            and now - fieldraid.chestOpenedAt > 0.6 and hearts >= maxHearts then
            fieldraid.chestClosed = true
            fieldraid.fire("CloseChest", fieldraid.chestToken)
        end
        fieldraid.setStatus(string.format("Chest reveal: healing %s/%s (%ds)", tostring(hearts), tostring(maxHearts), left))
        return
    end
    -- Max Run Time: once elapsed >= maxMinutes, head forward to the River ferry to finish and collect the meadow chest
    if fieldraid.maxMinutes > 0 and not fieldraid.leaving
        and now - fieldraid.runStartedAt >= fieldraid.maxMinutes * 60 then
        fieldraid.leaving, fieldraid.exitVia = "time limit", "ferry"
        fieldraid.path, fieldraid.pathTarget = nil, nil
        safeNotify({ Title = "Field Raid", Content = string.format("Max run time (%d min) reached: heading to the River ferry.", fieldraid.maxMinutes), Duration = 5, Image = 4483362458 })
    end
    -- Loot Runs: once the last chest plot within Max Field is opened (or passed), bank and start over
    if fieldraid.focus == "Loot Runs" and not fieldraid.leaving then
        local last = math.min(maxField, fieldraid.LAST_CHEST_LEVEL)
        if last % 2 == 0 then last -= 1 end
        if fieldraid.chestLevels[last] or fieldraid.level > last or fieldraid.level >= maxField then
            fieldraid.leaving, fieldraid.exitVia = "loot run complete", "ferry"
            fieldraid.path, fieldraid.pathTarget = nil, nil
            safeNotify({ Title = "Field Raid", Content = "Loot run complete: heading to the River ferry.", Duration = 5, Image = 4483362458 })
        end
    end
    -- Luck pot running out: head for the ferry so the meadow gold chest (tier 3) still rolls with it
    if fieldraid.luckUntil and fieldraid.focus ~= "Grazing" and fieldraid.level >= 9 and not fieldraid.leaving
        and now >= fieldraid.luckUntil - 15 then
        fieldraid.leaving, fieldraid.exitVia = "luck pot ending", "ferry"
        fieldraid.path, fieldraid.pathTarget = nil, nil
    end
    -- An open-able chest heals and shields: take it before anything else (also when hurt or leaving)
    if fieldraid.tryChest(now, rootPos) then
        fieldraid.setSprint(true, now)
        return
    end
    -- Telegraphs: movement belongs to the dodge; bites in reach still fire
    if humanoid and fieldraid.dodgeStep(now, rootPos) then
        local mob, md = fieldraid.nearestMob(rootPos)
        if mob and md <= fieldraid.MOB_RANGE then
            fieldraid.biteMob(mob, now)
        else
            fieldraid.chompWheat(now, rootPos)
        end
        return
    end
    if (not fieldraid.leaving or fieldraid.leaving == "loot run complete") and fieldraid.huntOgre(now, rootPos) then
        return
    end
    if fieldraid.leaving then
        local mob, md = fieldraid.nearestMob(rootPos)
        if mob and md <= fieldraid.MOB_RANGE then fieldraid.biteMob(mob, now) end
        fieldraid.setSprint(true, now)
        fieldraid.bank(now, rootPos)
        return
    end
    -- Never stop: a cow that keeps sprinting outruns the telegraphs (aimed at where it was). Bites only
    -- happen on the move (mob first, else best wheat in reach).
    local mob, md = fieldraid.nearestMob(rootPos)
    if mob and md <= fieldraid.MOB_RANGE then
        fieldraid.biteMob(mob, now)
    else
        local wheat, wd = fieldraid.findWheat(rootPos, now)
        if wheat and wd <= chomp.REACH then
            fieldraid.lastWheatSeen = now
            fieldraid.chompWheat(now, rootPos)
        end
    end
    local timerTag = ""
    if fieldraid.maxMinutes > 0 then
        local rem = math.max(0, math.ceil(fieldraid.maxMinutes * 60 - (now - fieldraid.runStartedAt)))
        timerTag = string.format(" | %d:%02d left", math.floor(rem / 60), rem % 60)
    end
    if fieldraid.focus == "XP Focus" then
        fieldraid.xpTick(now, rootPos)
        return
    end
    if deeper then
        fieldraid.travel(Vector3.new(fieldraid.chestLaneX() or rootPos.X, rootPos.Y, rootPos.Z - 40), now)
        fieldraid.setStatus(string.format("L%d pushing deeper | bag %s cal | %d mobs%s", fieldraid.level, fieldraid.fmtCal(fieldraid.bagCalories), #fieldraid.mobs, timerTag))
        return
    end
    fieldraid.sweep(now, rootPos)
    fieldraid.setStatus(string.format("L%d sweeping | bag %s cal | %d wheat, %d mobs%s", fieldraid.level, fieldraid.fmtCal(fieldraid.bagCalories), #fieldraid.wheat, #fieldraid.mobs, timerTag))
end

-- Farming the deepest field: sweep across it (lateral passes, inching forward), biting on the move.
-- Lateral bounds come from the run's Planting (Reset event); fallback = FieldSoil width.
function fieldraid.sweepBounds()
    local planting = fieldraid.planting or PLANTING_FALLBACK
    if type(planting) == "table" and typeof(planting.Frame) == "CFrame" and typeof(planting.Size) == "Vector3" then
        local cx, half = planting.Frame.Position.X, planting.Size.X * 0.5 - 25
        return cx - half, cx + half
    end
    local arena = fieldraid.arena()
    local soil = arena and arena:FindFirstChild("FieldSoil")
    if soil then
        local half = soil.Size.X * 0.5 - 25
        return soil.Position.X - half, soil.Position.X + half
    end
    return nil
end

function fieldraid.sweep(now, rootPos)
    local minX, maxX = fieldraid.sweepBounds()
    if not minX then
        fieldraid.travel(rootPos + Vector3.new(0, 0, -20), now)
        return
    end
    -- Head for the richest wheat cluster ahead if one is visible, else run the lateral pass
    local wheat, wd = fieldraid.findWheat(rootPos, now)
    if wheat and wd > chomp.REACH and wd < 60 then
        local through = wheat.Position + (wheat.Position - rootPos).Unit * 6
        fieldraid.travel(through, now)
        return
    end
    -- Rows run between the field's entry line and its far edge, bouncing back and forth
    local _, bandFar = fieldraid.bandZ(fieldraid.level)
    local farZ = bandFar and (bandFar + 12) or (rootPos.Z - 200)
    local nearZ = math.max(farZ, (fieldraid.farmEntryZ or rootPos.Z) - 12)
    local dir = fieldraid.sweepDir or 1
    local z = fieldraid.sweepZ or rootPos.Z
    if (dir > 0 and rootPos.X >= maxX) or (dir < 0 and rootPos.X <= minX) then
        dir = -dir
        local zDir = fieldraid.sweepZDir or -1
        z += zDir * 12
        if z <= farZ or z >= nearZ then
            fieldraid.sweepZDir = -zDir
            z = math.clamp(z, farZ, nearZ)
        end
    end
    fieldraid.sweepDir, fieldraid.sweepZ = dir, z
    fieldraid.travel(Vector3.new(dir > 0 and maxX or minX, rootPos.Y, z), now)
end

-- Server raid events: level, bag, chest reveal, run end; blacksmith shift replies
do
    local clientEvent = cowRemotes:FindFirstChild("ClientEvent")
    if clientEvent and clientEvent:IsA("RemoteEvent") then
        table.insert(scriptConnections, clientEvent.OnClientEvent:Connect(function(name, msg)
            if name ~= "FieldRaid" or type(msg) ~= "table" then return end
            local kind = msg.Kind
            if kind == "SmithJob" then
                fieldraid.smithEvent(msg)
            elseif kind == "Reset" or kind == "FieldChanged" or kind == "State" then
                if tonumber(msg.Level) then fieldraid.level = tonumber(msg.Level) end
                local loadout = msg.Loadout
                if type(loadout) == "table" and type(loadout.Charges) == "table" then fieldraid.charges = loadout.Charges end
                local b = fieldraid.boss
                if typeof(msg.BossPosition) == "Vector3" then b.pos = msg.BossPosition end
                if tonumber(msg.BossHealth) then b.hp = tonumber(msg.BossHealth) end
                if tonumber(msg.BossMax) then b.max = tonumber(msg.BossMax) end
                if kind == "Reset" then
                    fieldraid.bagCalories = 0
                    if fieldraid.run ~= msg.Run or not fieldraid.planting then fieldraid.farmEntryZ = nil end
                    fieldraid.planting = msg.Planting
                    fieldraid.sweepZ = nil
                end
            elseif kind == "Windup" or kind == "ProjectileAim" or kind == "BarrageMark" then
                fieldraid.addHazard(msg)
            elseif kind == "CancelWarning" or kind == "EnemyDefeated" then
                fieldraid.dropHazards(msg.Id)
                if kind == "EnemyDefeated" then
                    local x = fieldraid.xp
                    local sp = x.hits[msg.Id]
                    if sp then
                        x.hits[msg.Id] = nil
                        fieldraid.xpGain(x.KILL_XP[sp] or 40)
                    end
                    if msg.Species == "FieldOgre" or sp == "FieldOgre" then fieldraid.boss.hp = 0 end
                end
            elseif kind == "Bag" then
                fieldraid.bagCalories = tonumber(msg.Calories) or fieldraid.bagCalories
            elseif kind == "ChestOpening" then
                fieldraid.chestBusy = true
                fieldraid.chestToken, fieldraid.chestOpenedAt, fieldraid.chestClosed = msg.Token, os.clock(), false
                fieldraid.chestLevels[fieldraid.level] = true
                local untilT = tonumber(msg.Until)
                local secs = untilT and math.clamp(untilT - workspace:GetServerTimeNow(), 1, 90) or 8
                fieldraid.chestUntil = os.clock() + secs
                task.delay(secs, function()
                    fieldraid.chestBusy = false
                end)
            elseif kind == "ChestOpeningEnded" then
                fieldraid.chestBusy = false
            elseif kind == "Ended" or kind == "Leaving" then
                fieldraid.leaving, fieldraid.grazeRun, fieldraid.chestBusy = false, nil, false
                table.clear(fieldraid.hazards)
            end
        end))
    end
end

-- @file 33-blacksmith.lua
-- ==========================
-- BLACKSMITH ANVIL SHIFT (part-time job: accept, 5 strikes, turn in)
-- ==========================
function fieldraid.smithRules()
    local s = fieldraid.smith
    if s.rules and s.cycleMod then return s.rules, s.cycleMod end
    local shared = cowGame:FindFirstChild("Shared")
    local okR, rules = pcall(function() return require(shared.SmithingRules) end)
    local okC, cycle = pcall(function() return require(shared.DayNightCycle) end)
    if okR and okC then s.rules, s.cycleMod = rules, cycle end
    return s.rules, s.cycleMod
end

function fieldraid.smithStatus(text)
    local s = fieldraid.smith
    if s.status == text then return end
    s.status = text
    if s.statusCard then
        pcall(function()
            if s.statusCard.SetTitle then s.statusCard:Set(text) else s.statusCard:Set({ Title = "Blacksmith Shift", Content = text }) end
        end)
    end
end

-- Perfect strike: aim where the X will be at the strike time (SmithingRules.Mark), after a human-ish delay
function fieldraid.smithEvent(msg)
    local s = fieldraid.smith
    local ev = msg.Event
    if ev == "Status" then
        s.state, s.cycle, s.score, s.statusAt, s.message = msg.State, msg.Cycle, msg.Score, os.clock(), msg.Message
    elseif ev == "Mark" and s.enabled and type(msg.Mark) == "table" then
        local rules = fieldraid.smithRules()
        if not rules then return end
        s.jobId = msg.Id
        local id, index, mark = msg.Id, msg.Index, msg.Mark
        task.delay(0.35 + math.random() * 0.35, function()
            local t = math.max(tonumber(mark.Start) or 0, workspace:GetServerTimeNow())
            local p = rules.Mark(mark, t)
            fieldraid.fire("SmithJobStrike", { Id = id, Index = index, Time = t, X = math.clamp(p.X, 0, 1), Y = math.clamp(p.Y, 0, 1) })
            fieldraid.smithStatus(string.format("Hammering %d/%d%s", index, rules.Blows, msg.Last and (" | last " .. tostring(msg.Last)) or ""))
        end)
    elseif ev == "Finished" then
        s.state, s.score = "Ready", msg.Score
        fieldraid.smithStatus("Sheet done: " .. tostring(msg.Score) .. "/100")
    elseif ev == "Stop" then
        s.jobId = nil
    end
end

function fieldraid.smithHead()
    local cowWorld = workspace:FindFirstChild("CowWorld")
    local decorations = cowWorld and cowWorld:FindFirstChild("Decorations")
    local smith = decorations and decorations:FindFirstChild("Blacksmith")
    local activity = smith and smith:GetAttribute("Activity")
    if activity ~= "Heating" and activity ~= "Hammering" and activity ~= "ToForge" and activity ~= "ToAnvil" then return nil end
    local head = smith:FindFirstChild("Head")
    return head and head:IsA("BasePart") and head or nil
end

function fieldraid.smithAnvilPos()
    local cowWorld = workspace:FindFirstChild("CowWorld")
    local decorations = cowWorld and cowWorld:FindFirstChild("Decorations")
    local outfitters = decorations and decorations:FindFirstChild("NorthRiverOutfitters")
    local house = outfitters and outfitters:FindFirstChild("BlacksmithHouseAndPorch")
    local shop = house and house:FindFirstChild("Blacksmith Shop")
    local anvil = shop and shop:FindFirstChild("AnvilCollider")
    return anvil and anvil.Position or fieldraid.smith.ANVIL_POS
end

-- Within `range` of pos? If not, teleports there; never walks the cow
function fieldraid.smithReach(pos, range)
    local s = fieldraid.smith
    if not root or not pos then return false end
    local d = (pos - root.Position).Magnitude
    if d <= range then return true end
    -- One hop per 4 s: the smith walks forge <-> anvil, chasing him every tick pins the cow in place
    local t = os.clock()
    if t - (s.lastTp or 0) < 4 or caravan.blocked() or not caravan.groundAt(pos) then return false end
    s.lastTp = t
    if not s.returnCF then s.returnCF, s.progressAt = root.CFrame, t end
    local flat = Vector3.new(root.Position.X - pos.X, 0, root.Position.Z - pos.Z)
    local dir = flat.Magnitude > 0.1 and flat.Unit or Vector3.new(0, 0, 1)
    local stand = pos + dir * math.max(2.5, range - 3) + Vector3.new(0, 3, 0)
    setRootCFrame(CFrame.lookAt(stand, Vector3.new(pos.X, stand.Y, pos.Z)))
    return false
end

function fieldraid.smithReturn()
    local s = fieldraid.smith
    if s.returnCF then
        caravan.land(s.returnCF)
        s.returnCF = nil
    end
    autopilot.release("smith")
end

-- Is there a Blacksmith shift left to do this Day? Also returns the seconds left to take it or turn it in.
-- He only hires during Day; a shift already taken can be finished until one minute into Night.
function fieldraid.smithDue()
    local s = fieldraid.smith
    if not s.enabled then return false end
    local rules, cycleMod = fieldraid.smithRules()
    if not rules then return false end
    local sample = cycleMod.Sample()
    if s.doneCycle == sample.CycleIndex or not rules.Open(sample) then return false end
    if sample.Phase == "Day" then return true, cycleMod.DaySeconds * (1 - sample.PhaseProgress) end
    local atAnvil = plr:GetAttribute("SmithJobAtAnvil")
    if atAnvil ~= "Active" and atAnvil ~= "Ready" then return false end
    if sample.Phase == "Twilight" then return true, cycleMod.TwilightSeconds * (1 - sample.PhaseProgress) + 60 end
    return true, 60 - cycleMod.NightSeconds * sample.PhaseProgress
end

function fieldraid.smithTick()
    local s = fieldraid.smith
    local rules, cycleMod = fieldraid.smithRules()
    if not rules then
        fieldraid.smithStatus("SmithingRules not loaded")
        return
    end
    if fieldraid.inRaid() or caravan.active or autopilot.active or farm.botCheckActive then
        fieldraid.smithStatus("Paused (raid/caravan/rebirth/bot check)")
        return
    end
    local blocked = caravan.blocked()
    if blocked then
        fieldraid.smithStatus("Waiting: " .. blocked)
        return
    end
    if rafting.onTeam() then -- a raft left without its crew sinks
        fieldraid.smithStatus("Waiting: the raft is out")
        return
    end
    local sample = cycleMod.Sample()
    local now = os.clock()
    if not rules.Open(sample) then
        fieldraid.smithReturn()
        fieldraid.smithStatus("Closed until Day (" .. tostring(sample.Phase) .. ")")
        return
    end
    local cycle = sample.CycleIndex
    if s.doneCycle == cycle then
        fieldraid.smithReturn()
        fieldraid.smithStatus("Paid for this Day | last score " .. tostring(s.score))
        return
    end
    if autopilot.enabled then
        if autopilot.holder() ~= "smith" then
            if not fieldraid.smithDue() then
                fieldraid.smithStatus("He only hires during Day")
                return
            end
            if autopilot.gear.due or (caravan.enabled and caravan.live) or not autopilot.claim("smith") then
                fieldraid.smithStatus("Waiting: " .. tostring(autopilot.holder() or autopilot.gear.due or "caravan") .. " goes first")
                return
            end
            s.claimedAt = now
        elseif now - (s.claimedAt or now) > 180 then
            -- A shift that hangs may not hold the cow for the whole Day
            s.doneCycle = cycle
            fieldraid.smithReturn()
            return
        end
    end
    -- Walk-by dialogue: the blacksmith answers within ~16 studs of his head (Status / Accept / Claim) and
    -- hammering needs the anvil (8 studs; he stands at it while working). Never walks the cow: it acts
    -- when the player passes by, or teleports there only when opted in.
    if not root or not root.Parent then return end
    local head = fieldraid.smithHead()
    local anvilPos = fieldraid.smithAnvilPos()
    local pos = root.Position
    local dHead = head and (head.Position - pos).Magnitude or math.huge
    local dAnvil = (anvilPos - pos).Magnitude
    local atAnvil = plr:GetAttribute("SmithJobAtAnvil")
    -- A "come back next Day" reply can omit Cycle: accept it as this cycle's
    local fresh = s.statusAt > 0 and now - s.statusAt < 6 and (s.cycle == nil or s.cycle == cycle)
    -- Teleported but the shift isn't moving (no state / anvil change in 20 s): go back, skip this Day
    local key = tostring(s.state) .. "|" .. tostring(atAnvil)
    if key ~= s.progressKey then s.progressKey, s.progressAt = key, now end
    if s.returnCF and now - (s.progressAt or now) > 20 then
        s.doneCycle = cycle
        fieldraid.smithReturn()
        fieldraid.smithStatus("No shift progress in 20 s: skipped this Day (" .. tostring(s.message or s.state) .. ")")
        return
    end
    -- Sheet turned in and no shift left: done for this Day, teleport straight back
    if s.claimedCycle == cycle and atAnvil ~= "Ready" and atAnvil ~= "Active" and now - s.lastClaim > 2 then
        s.doneCycle = cycle
        fieldraid.smithReturn()
        fieldraid.smithStatus("Paid for this Day | score " .. tostring(s.score))
        return
    end
    -- Teleport: to the anvil while on shift, else beside the blacksmith to talk (accept / status / claim)
    local onShift = atAnvil == "Active" or (fresh and s.state == "Active")
    if onShift and dAnvil > 7 then
        fieldraid.smithReach(anvilPos, 7)
        return
    elseif not onShift and dHead > 14 and not (atAnvil == "Ready" and dAnvil <= 7) then
        if head then
            fieldraid.smithReach(Vector3.new(head.Position.X, anvilPos.Y, head.Position.Z), 12)
        elseif dAnvil > 7 then
            fieldraid.smithReach(anvilPos, 7)
        end
        if head or dAnvil > 7 then return end
    end
    local talk = dHead <= 14
    local nearAnvil = dAnvil <= 7
    -- Finished sheet: turn it in (at the anvil or with him)
    if atAnvil == "Ready" or s.state == "Ready" then
        if now - s.lastClaim > 5 then
            s.lastClaim, s.claimedCycle = now, cycle
            fieldraid.fire("SmithJobClaim", cycle)
            fieldraid.smithStatus("Turning in sheet (" .. tostring(s.score) .. "/100)")
            s.state, s.statusAt = nil, 0
        end
        return
    end
    -- On shift: hammer at the anvil (marks come back as SmithJob Mark events -> perfect strikes)
    if atAnvil == "Active" or (fresh and s.state == "Active") then
        if nearAnvil then
            if now - s.lastStart > 12 then
                s.lastStart = now
                fieldraid.fire("SmithJobStart")
                fieldraid.smithStatus("Hammering sheet")
            end
        else
            fieldraid.smithStatus("On shift: pass by the anvil to hammer")
        end
        return
    end
    if not talk then
        -- At the anvil but out of his talk range: refresh the shift attributes like the game does
        if now - s.lastAsk > 5 then
            s.lastAsk = now
            fieldraid.fire("SmithJobRefresh")
        end
        fieldraid.smithStatus("At the anvil: waiting to talk to the blacksmith")
        return
    end
    -- Talk: Status, then Accept the shift (Paid = done for this Day)
    if fresh then
        if s.state == "Available" and now - (s.lastAccept or 0) > 4 then
            s.lastAccept = now
            fieldraid.fire("SmithJobAccept", cycle)
            fieldraid.smithStatus("Taking the shift")
            s.statusAt = 0
        elseif s.state == "Paid" or (s.state ~= "Available" and s.state ~= "Active" and s.state ~= "Ready"
            and (s.message or plr:GetAttribute("SmithJobCycle") == cycle)) then
            -- Already paid / no shift today: done for this Day, back to where the cow was
            s.doneCycle = cycle
            fieldraid.smithReturn()
            fieldraid.smithStatus("Done for this Day" .. (s.message and (": " .. tostring(s.message)) or ""))
        elseif s.message then
            fieldraid.smithStatus("Blacksmith: " .. tostring(s.message))
        end
    elseif now - s.lastAsk > 4 then
        s.lastAsk = now
        fieldraid.fire("SmithJobStatus")
        fieldraid.smithStatus("Talking to the blacksmith")
    end
end

function fieldraid.smithStart()
    local s = fieldraid.smith
    if s.running then return end
    s.running = true
    local token = {}
    _G.CowHubSmithToken = token
    hub.spawn(function()
        while s.enabled and _G.CowHubLoaded and _G.CowHubSmithToken == token do
            local ok, err = pcall(fieldraid.smithTick)
            if not ok then fieldraid.smithStatus("Error: " .. tostring(err)) end
            task.wait(1)
        end
        if _G.CowHubSmithToken == token then pcall(fieldraid.smithReturn) end
        s.running = false
    end)
end

-- @file 34-farm-steps.lua
function farm.processMobAura(now, rootPos)
    local auraOrigin = dodge.isUnderground and (dodge.lastSurfacePos or rootPos) or rootPos
    local closestMob = nil
    local closestDistSq = math.huge
    local closestMobPos = nil

    for _, mob in ipairs(cache.activeAuraMobs) do
        if mob.Parent then
            local mobPos = dodge.getMobAttackOrigin(mob) or (mob:IsA("Model") and mob:GetPivot().Position or mob.Position)
            if mobPos then
                local distSq = get3DDistanceSq(auraOrigin, mobPos)
                if distSq <= farm.mobAuraRadiusSq and distSq < closestDistSq then
                    if dodge.isMobAlive(mob) then
                        closestDistSq = distSq
                        closestMob = mob
                        closestMobPos = mobPos
                    end
                end
            end
        end
    end

    if closestMob then
        local mob = closestMob
        local mobPos = closestMobPos
        if fieldraid.isRaidMob(mob) then
            fieldraid.biteMob(mob, now)
            return true
        end
        local isCaveMob = dodge.isMithrilCaveMob(mob)

        if isCaveMob then
            if (now - farm.mobChompCooldown > farm.mobAuraDelay) or (farm.lastChompedMob ~= mob) then
                if not dodge.isUnderground and not dodge.isDodging then
                    local lookDx = mobPos.X - rootPos.X
                    local lookDz = mobPos.Z - rootPos.Z
                    if (lookDx * lookDx + lookDz * lookDz) > 0.01 then
                        root.CFrame = CFrame.lookAt(rootPos, Vector3.new(mobPos.X, rootPos.Y, mobPos.Z))
                    end
                end

                local spiderId = cache.findSpiderIdentifier(mob)
                if spiderId then
                    local payloadName = "Cavern_Mob_Spider_" .. tostring(spiderId)
                    if spiderLogger then spiderLogger.isInternalFire = true end
                    chompEvent:FireServer(payloadName)
                    if spiderLogger then spiderLogger.isInternalFire = false end
                else
                    if spiderLogger then
                        spiderLogger.currentUnknownMob = mob
                        spiderLogger.currentUnknownTime = now
                        spiderLogger.isInternalFire = true

                        -- 1. Reference all known identifiers logged from the server in SpiderIdentifiers.json
                        if spiderLogger.data and spiderLogger.data.identifiers then
                            for _, knownId in ipairs(spiderLogger.data.identifiers) do
                                chompEvent:FireServer("Cavern_Mob_Spider_" .. tostring(knownId))
                            end
                        end
                    end

                    -- 2. Fallbacks
                    local fallbackPayload = cache.getMobPayload(mob.Name)
                    if fallbackPayload then
                        chompEvent:FireServer(fallbackPayload)
                    end
                    chompEvent:FireServer("Cavern_Mob_Spider")
                    chompEvent:FireServer(mob.Name)

                    if spiderLogger then spiderLogger.isInternalFire = false end
                end

                if fireproximityprompt then
                    local prompt = mob:FindFirstChildWhichIsA("ProximityPrompt", true)
                    if prompt and prompt.Enabled then
                        pcall(function() fireproximityprompt(prompt) end)
                    end
                end

                pressE()

                farm.lastChompedMob = mob
                farm.mobChompCooldown = now
                chomp.onMobAttack(now)
                return true
            else
                return true
            end
        else
            local payloadName = cache.getMobPayload(mob.Name)

            if payloadName ~= farm.lastChompedMob or (now - farm.mobChompCooldown > farm.mobAuraDelay) then
                if not dodge.isUnderground and not dodge.isDodging then
                    local lookDx = mobPos.X - rootPos.X
                    local lookDz = mobPos.Z - rootPos.Z
                    if (lookDx * lookDx + lookDz * lookDz) > 0.01 then
                        root.CFrame = CFrame.lookAt(rootPos, Vector3.new(mobPos.X, rootPos.Y, mobPos.Z))
                    end
                end
                chompEvent:FireServer(payloadName)
                farm.lastChompedMob = payloadName
                farm.mobChompCooldown = now
                chomp.onMobAttack(now)
                return true
            else
                return true
            end
        end
    end
    return false
end

function farm.processGrassChomp(now, rootPos)
    if chomp.mode ~= "Remote" or farm.botCheckActive then return end
    -- In a field raid there is no pasture grass: bite raid wheat cells instead
    if fieldraid.inRaid() then
        fieldraid.chompWheat(now, rootPos)
        return
    end
    local chompDelay = chomp.getInterval()
    if (now - farm.lastRaycastChompTime >= chompDelay) then
        if farm.chompOnlyWhileMoving then
            local isMoving = (humanoid and humanoid.MoveDirection.Magnitude > 0.05)
                or (root and Vector3.new(root.AssemblyLinearVelocity.X, 0, root.AssemblyLinearVelocity.Z).Magnitude > 0.5)
            if not isMoving then
                return
            end
        end
        farm.lastRaycastChompTime = now

        local targetNodeId = nil
        local targetInstance = nil

        -- Accept a candidate only if the server would (see chomp.canTarget)
        local function tryCandidate(inst, id, src)
            if not id and inst then
                id = cache.getNodeID(inst) or cache.extractGrassNodeId(inst)
            end
            local ok, dist, dot = chomp.canTarget(inst, id, rootPos, now)
            if not ok then return false end
            targetNodeId = id
            targetInstance = inst
            local t = chomp.target
            t.src, t.dist, t.dot, t.value = src, dist, dot, nil
            return true
        end

        -- 0. Highest-value valid node in reach (Golden, fully grown); every bite costs the same chew time.
        -- Used only when it beats the game's own prediction (step 1): taking it on every tick cost ~10%
        -- throughput and doubled OutOfRange (chomp_1794121346), while 97% of nodes are value 1 anyway.
        local valueBest, valueBestId, valueBestValue = nil, nil, 0
        -- One spatial query per tick serves the value scan and the closest-node fallback (+4: sphere vs 2D reach)
        local nearby = cache.grassNear(rootPos, chomp.REACH + 4)
        do
            local reachSq = chomp.REACH * chomp.REACH
            -- Rank: higher value, then safe before risky (far + side-on), then closer (Plan 1.12)
            local best, bestId, bestValue, bestDistSq, bestRisky = nil, nil, 0, math.huge, true
            for _, node in ipairs(nearby) do
                if node.Parent then
                    local dSq = get2DDistanceSq(rootPos, cache.getNodePosition(node))
                    if dSq <= reachSq then
                        local value = farm.nodeValue(node)
                        if value > bestValue or (value == bestValue and (bestRisky or dSq < bestDistSq)) then
                            local id = cache.getNodeID(node)
                            local ok, dist, dot = chomp.canTarget(node, id, rootPos, now)
                            if ok then
                                local risky = dist >= chomp.RISK_DIST and dot < chomp.RISK_DOT
                                if value > bestValue or (bestRisky and not risky) or (risky == bestRisky and dSq < bestDistSq) then
                                    best, bestId, bestValue, bestDistSq, bestRisky = node, id, value, dSq, risky
                                end
                            end
                        end
                    end
                end
            end
            valueBest, valueBestId, valueBestValue = best, bestId, bestValue
        end

        -- 1. Primary: Game's native CowGrassPrediction SelectionBox in Camera (mouth/view target)
        local camera = workspace.CurrentCamera or workspace:FindFirstChildOfClass("Camera") or workspace:FindFirstChild("Camera")
        local predBox = camera and camera:FindFirstChild("CowGrassPrediction")
        if predBox then
            local adornee = nil
            local pcallOk, propVal = pcall(function() return predBox.Adornee end)
            if pcallOk and propVal then
                adornee = propVal
            else
                adornee = predBox:GetAttribute("Adornee") or predBox:GetAttribute("Target") or predBox:GetAttribute("Node")
            end

            if adornee then
                local resolved = (typeof(adornee) == "Instance" and cache.resolveGrassNode(adornee)) or adornee
                if typeof(resolved) == "Instance" then
                    local id = cache.extractGrassNodeId(resolved) or cache.getNodeID(resolved)
                    tryCandidate(resolved, id, "pred")
                end
            end
        end

        -- Prediction loses only to a strictly better node (Golden or riper)
        local predValue = targetNodeId and typeof(targetInstance) == "Instance" and farm.nodeValue(targetInstance) or nil
        if valueBest and (not predValue or predValue < valueBestValue) then
            targetNodeId = nil
            if tryCandidate(valueBest, valueBestId, "value") then
                chomp.target.value = valueBestValue
            end
        elseif predValue then
            chomp.target.value = predValue
        end

        -- 2. Physical Downward Raycast: Directly detect grass beneath character
        if not targetNodeId then
            local hit = workspace:Raycast(rootPos, RAYCAST_DOWN, raycastParams)
            if hit and hit.Instance then
                local rayNode = cache.resolveGrassNode(hit.Instance)
                if rayNode then
                    tryCandidate(rayNode, cache.getNodeID(rayNode), "ray")
                end
            end
        end

        -- 3. Current autofarm target node
        if not targetNodeId and farm.currentTargetNode and farm.currentTargetNode.Parent then
            tryCandidate(farm.currentTargetNode, cache.getNodeID(farm.currentTargetNode), "target")
        end

        -- 4. Closest valid grass node in CowVirtualGrass
        if not targetNodeId then
            local reachSq = chomp.REACH * chomp.REACH
            local best, bestDistSq, bestId = nil, math.huge, nil
            local why = chomp.idleWhy
            table.clear(why)
            for _, node in ipairs(nearby) do
                if node and node.Parent then
                    local nodePos = cache.getNodePosition(node)
                    if nodePos then
                        local dSq = get2DDistanceSq(rootPos, nodePos)
                        if dSq <= reachSq and dSq < bestDistSq then
                            local id = cache.getNodeID(node)
                            local ok, _, _, reason = chomp.canTarget(node, id, rootPos, now)
                            if ok then
                                best, bestDistSq, bestId = node, dSq, id
                            else
                                why[reason] = (why[reason] or 0) + 1
                            end
                        end
                    end
                end
            end
            if best then
                tryCandidate(best, bestId, "near")
            end
            if chomp.debug then
                if not best and now - chomp.lastIdleLog >= 1 then
                    chomp.lastIdleLog = now
                    chomp.log("idle", { why = why, speed = Vector3.new(root.AssemblyLinearVelocity.X, 0, root.AssemblyLinearVelocity.Z).Magnitude })
                end
            end
        end

        -- 5. Fire Chomp Request (pacing + wire shape owned by chomp.fire)
        if targetNodeId then
            local resolvedNode = typeof(targetInstance) == "Instance" and targetInstance or nil
            if chomp.fire(targetNodeId, resolvedNode, now) then
                if farm.currentTargetNode then
                    local currId = cache.getNodeID(farm.currentTargetNode)
                    if farm.currentTargetNode == targetInstance
                        or farm.currentTargetNode.Name == targetNodeId
                        or (targetInstance and typeof(targetInstance) == "Instance" and farm.currentTargetNode.Name == targetInstance.Name)
                        or (currId and currId == targetNodeId) then
                        farm.currentTargetNode = nil
                        farm.currentNodeStartTime = 0
                        farm.lastNodeSearchTime = 0
                    end
                end
            end
        end
    end
end

function farm.processFishing(now, rootPos)
    if not fishingEvent and cowRemotes then
        fishingEvent = cowRemotes:FindFirstChild("FishingRequest")
    end
    if fishingEvent and (now - farm.castCooldown > 3) and (now - farm.lastFishingSearchTime > 0.3) then
        farm.lastFishingSearchTime = now
        local nearestSpot = nil
        local shortestDistSq = 2500
        local fishingSpots = cache.getFishingSpots()

        for _, spot in ipairs(fishingSpots) do
            if spot.Parent then
                local spotPos = cache.getSpotPosition(spot)
                if spotPos then
                    local distSq = get2DDistanceSq(rootPos, spotPos)
                    if distSq < shortestDistSq and cache.isSpotAvailable(spot) then
                        shortestDistSq = distSq
                        nearestSpot = spot
                    end
                end
            end
        end

        if nearestSpot then
            fishingEvent:FireServer("Cast", nearestSpot)
            farm.castCooldown = now
        end
    end
end

do
    local function processOreFarm(oreState, isMithril, now, rootPos)
        oreState.cleanupBlacklist(now)

        local targetPart = isMithril and oreState.orePart or oreState.target
        local targetValid = oreState.model
            and targetPart
            and oreState.model.Parent
            and targetPart.Parent
            and oreState.isAvailable(targetPart, oreState.model)
            and (now - oreState.startTime <= 15)

        if not targetValid then
            if oreState.model and (now - oreState.startTime > 15) then
                oreState.blacklist[oreState.model] = now
            end

            oreState.model = nil
            if isMithril then
                oreState.orePart = nil
            else
                oreState.target = nil
            end
            oreState.payload = nil

            if (now - oreState.lastSearchTime > 0.1) then
                oreState.lastSearchTime = now
                local nextModel, nextPart = oreState.findNext(rootPos)
                if nextModel and nextPart then
                    oreState.model = nextModel
                    if isMithril then
                        oreState.orePart = nextPart
                    else
                        oreState.target = nextPart
                    end
                    oreState.payload = oreState.getPayload(nextModel.Name)
                    oreState.startTime = now
                    oreState.teleport(nextPart, nextModel)
                    oreState.lastTeleportTime = now
                    oreState.lastChompTime = 0
                end
            end
        else
            local targetPos = targetPart.Position + Vector3.new(0, oreState.heightOffset, 0)

            if dodge.retreatOnThreat and (now - oreState.lastSearchTime > 0.25) then
                local checkPos = targetPart.Position
                if isPositionNearThreatMob(checkPos, dodge.manatiteThreatRadiusSq) or isPositionNearThreatMob(rootPos, dodge.manatiteThreatRadiusSq) then
                    if isMithril then
                        oreState.retreatToSafeOre(now, rootPos)
                    else
                        oreState.retreatToSafeCrystal(now, rootPos)
                    end
                    return
                end
            end

            if get3DDistanceSq(rootPos, targetPos) > 36 then
                if (now - oreState.lastTeleportTime > 0.4) then
                    oreState.teleport(targetPart, oreState.model)
                    oreState.lastTeleportTime = now
                end
            end

            if (now - oreState.lastChompTime >= oreState.delay) then
                oreState.lastChompTime = now
                chompEvent:FireServer(oreState.payload)
            end
        end
    end

    function manatite.process(now, rootPos)
        processOreFarm(manatite, false, now, rootPos)
    end

    function mithril.process(now, rootPos)
        processOreFarm(mithril, true, now, rootPos)
    end
end

-- @file 35-main-loop.lua
-- ==========================
-- MAIN ENGINE HEARTBEAT LOOP (Concise Dispatcher)
-- ==========================
function updateHeartbeatConnection()
    if farm.on or farm.autoChomp or farm.autoFish or farm.autoChompMobs or dodge.auto or fieldraid.auto or (manatite and manatite.auto) or (mithril and mithril.auto) then
        if not HeartbeatConnection then
            HeartbeatConnection = hub.track(RunService.Heartbeat:Connect(function(dt)
            _G.CowHubHeartbeat = HeartbeatConnection
                if not root or not root.Parent or not root:IsA("BasePart") then
                    local currentCharacter = resolveCharacter()
                    if currentCharacter then
                        char = currentCharacter
                        root = resolveRoot(currentCharacter)
                    end
                end
                if not humanoid or not humanoid.Parent then
                    local currentCharacter = resolveCharacter()
                    if currentCharacter then
                        humanoid = resolveHumanoid(currentCharacter)
                    end
                end

                if not root or not humanoid or not root.Parent or not humanoid.Parent or humanoid.Health <= 0 then
                    if dodge.isUnderground then
                        dodge.isUnderground = false
                        pcall(function() if root and root:IsA("BasePart") then root.Anchored = false end end)
                    end
                    if dodge.isDodging then
                        dodge.isDodging = false
                        dodge.currentAttackingMob = nil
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
                    return
                end

                local now = os.clock()
                local rootPos = getRootPos(root)
                if not rootPos then return end
                if chomp.debug then chomp.flushLog(false) end
                if farm.botCheckActive then return end
                -- Caravan raid owns the character while it runs: every farm below pauses
                if caravan.active or autopilot.active or autopilot.mine.running or autopilot.gear.running or autopilot.owner == "smith" then return end

                -- Targeted background caches refresh (only when mobs need caching)
                if (farm.autoChompMobs or dodge.auto) and (now - cache.lastBackgroundTime > 1.5) then
                    cache.lastBackgroundTime = now
                    task.spawn(cache.cacheBackgroundElements)
                end

                -- Comprehensive memory sanitation
                cache.sanitizeMemory(now)

                -- 0. Priority Mob Attack Warning & Dodge Logic (Run Away & Surface Retreat)
                -- === AERIAL RETREAT: Low-Health Emergency Hover ===
                if aerial.active then
                    aerial.process(now, rootPos)
                    rootPos = getRootPos(root) or rootPos -- it may just have come down: no dodge from up there
                elseif dodge.auto and dodge.dodgeOnHeartsDecreased then
                    aerial.checkHealth(now, rootPos)
                end

                if dodge.auto and not aerial.active then
                    dodge.process(now, rootPos)
                elseif dodge.isDodging or dodge.isUnderground then
                    dodge.cleanup()
                end

                if chomp.debug then
                    if now - (chomp.lastFarmLog or 0) >= 5 then
                        chomp.lastFarmLog = now
                        local tgt = farm.currentTargetNode
                        chomp.log("farm", {
                            on = farm.on == true, pattern = farm.pattern, radius = farm.radius,
                            anchorDist = farm.anchorPos and math.sqrt(get2DDistanceSq(rootPos, farm.anchorPos)) or nil,
                            manatite = (manatite and manatite.auto) == true, mithril = (mithril and mithril.auto) == true,
                            dodging = dodge.isDodging == true, underground = dodge.isUnderground == true,
                            onlyMature = farm.onlyMatureGrass, stuck = farm.stuckCounter, unsticking = farm.isUnsticking == true,
                            target = tgt and tgt.Parent and cache.getNodeID(tgt) or nil,
                            nodes = #cache.grassNodes,
                        })
                    end
                end

                -- 1. Movement Logic
                -- Field raid autofarm owns movement while a run is live
                local raidOwnsMove = fieldraid.auto and fieldraid.inRaid()
                if fieldraid.auto then
                    fieldraid.tick(now, rootPos)
                end

                if farm.on and not (manatite and manatite.auto) and not (mithril and mithril.auto) and farm.anchorPos and not raidOwnsMove and not dodge.isDodging and not dodge.isUnderground then
                    farm.processMovement(dt, now, rootPos)
                end

                local prioritizedMobThisFrame = false

                -- 2. Priority Mob Aura Logic
                if farm.autoChompMobs then
                    prioritizedMobThisFrame = farm.processMobAura(now, rootPos)
                end

                -- 3. Raycast Grass Chomp Logic (Yields to Mobs & Dodging)
                if farm.autoChomp and chomp.mode == "Natural" and fieldraid.chestNear(now) then
                    chomp.release() -- let go of the graze key while a raid chest is being opened
                elseif farm.autoChomp and chomp.mode == "Natural" then
                    -- Natural: the game's InputController targets and paces; we keep E engaged
                    if not (manatite and manatite.auto) and not (mithril and mithril.auto) and not dodge.isUnderground then
                        chomp.tickNatural(now)
                    end
                elseif farm.autoChomp and not (manatite and manatite.auto) and not (mithril and mithril.auto) and not prioritizedMobThisFrame and not dodge.isUnderground and not dodge.isDodging then
                    farm.processGrassChomp(now, rootPos)
                end

                -- 4. Auto-Fishing Logic
                if farm.autoFish and not (manatite and manatite.auto) and not (mithril and mithril.auto) then
                    farm.processFishing(now, rootPos)
                end

                -- Threat clearing detection
                local hasNearbyThreat = dodge.checkNearbyThreat(now, rootPos, prioritizedMobThisFrame)

                -- 5. Manatite Farm Logic
                if manatite and manatite.auto and not dodge.isUnderground and not dodge.isDodging and not aerial.active and not (dodge.prioritizeMobsOverManatite and hasNearbyThreat) then
                    manatite.process(now, rootPos)
                end

                -- 6. Mithril Ore Farm Logic
                if mithril and mithril.auto and not dodge.isUnderground and not dodge.isDodging and not aerial.active and not (dodge.prioritizeMobsOverManatite and hasNearbyThreat) then
                    mithril.process(now, rootPos)
                end
            end))
        end
    else
        if HeartbeatConnection then
            HeartbeatConnection:Disconnect()
            HeartbeatConnection = nil
            _G.CowHubHeartbeat = nil
        end
        dodge.stop()
        if not farm.on and humanoid then humanoid:Move(Vector3.zero, false) end
    end
end

-- @file 40-ui-farm.lua
-- ==========================
-- UI SETUP: Main Farming Tab
-- ==========================
local MainTab = tabs.Farm
do

    MainTab:CreateSection({ Name = "Main Toggles" })

    -- One switch for everything that pops up: chest reveals and reward boxes (rafting.dismissChestRewardGui),
    -- and every other window that can be turned down (hub.dismissPrompts)
    MainTab:CreateToggle({
        Name = "Auto-Dismiss Prompts",
        CurrentValue = true,
        Flag = "Toggle_AutoDismissRewards",
        Callback = function(Value)
            -- Kept on fieldraid (declared early): Gen2 may apply the saved flag before rafting exists
            fieldraid.autoDismiss = Value
            if rafting then
                rafting.autoDismissRewardGui = Value
                rafting.autoAcceptRewards = Value
            end
        end,
    })

    MainTab:CreateToggle({
        Name = "Enable Autofarm (Movement)",
        CurrentValue = false,
        Flag = "Toggle_Farm",
        Callback = function(Value)
            farm.on = Value
            farm.patternTimer = 0
            farm.nextRandomPos = nil
            farm.currentTargetNode = nil
            farm.currentNodeStartTime = 0
            farm.isUnsticking = false
            farm.unstickTargetPos = nil
            farm.stuckCounter = 0
            farm.lastStuckCheckPos = nil
            farm.lastStuckCheckTime = 0
            farm.lastNodeSearchTime = 0

            if Value then
                farm.collisionDetection = true
                farm.isUnsticking = false
                farm.unstickTargetPos = nil
                farm.stuckCounter = 0
                farm.anchorPos = getRootPos(root) or Vector3.zero

                Window:Notify({
                    Title = "Autofarm Enabled",
                    Content = "Absolute static home base set. Walking started with anti-stuck enabled.",
                    Duration = 3,
                    Image = 4483362458,
                })
            end

            penESP.update()
            updateHeartbeatConnection()
        end,
    })

    MainTab:CreateToggle({
        Name = "Enable Auto-Chomper (Grass)",
        CurrentValue = false,
        Flag = "Toggle_Chomp",
        Callback = function(Value)
            farm.autoChomp = Value
            if not Value and chomp.mode == "Natural" then
                chomp.stopNatural()
            end
            if Value then
                chomp.resetCalories()
            end
            chomp.log("toggle", { autoChomp = Value, mode = chomp.mode })
            updateHeartbeatConnection()
        end,
    })


    MainTab:CreateToggle({
        Name = "Enable Mob Aura (Priority)",
        CurrentValue = false,
        Flag = "Toggle_MobAura",
        Callback = function(Value)
            farm.autoChompMobs = Value
            updateHeartbeatConnection()
        end,
    })

    MainTab:CreateToggle({
        Name = "Enable Auto-Fishing",
        CurrentValue = false,
        Flag = "Toggle_Fish",
        Callback = function(Value)
            farm.autoFish = Value
            if Value then
                cache.initRippleTracking()
            else
                cache.cleanupRippleTracking()
            end
            updateHeartbeatConnection()
        end,
    })

    MainTab:CreateToggle({
        Name = "Enable Mob Attack Dodge",
        CurrentValue = false,
        Flag = "Toggle_AutoDodge",
        Callback = function(Value)
            dodge.auto = Value
            if not Value then dodge.stop() end
            updateHeartbeatConnection()
        end,
    })


    MainTab:CreateSection({ Name = "Chomp, Aura & Walking" })

    MainTab:CreateDropdown({
        Name = "Chomp Mode",
        Options = { "Remote (Auto Max)", "Natural (E Key)" },
        CurrentOption = { "Remote (Auto Max)" },
        MultipleOptions = false,
        Flag = "Dropdown_ChompMode",
        Callback = function(Option)
            local selection = tostring(type(Option) == "table" and Option[1] or Option)
            local newMode = string.find(selection, "Natural", 1, true) and "Natural" or "Remote"
            if newMode == chomp.mode then return end
            if chomp.mode == "Natural" then chomp.stopNatural() end
            chomp.mode = newMode
            chomp.log("mode", { mode = newMode })
        end,
    })

    ui.optionDropdown(MainTab, "Chomp Options", "Dropdown_ChompOptions", {
        { label = "Auto Max Speed", default = true, fn = function(Value)
            chomp.autoMax = Value
            chomp.log("autoMax", { on = Value })
        end },
        { label = "Only While Moving", default = true, fn = function(Value)
            farm.chompOnlyWhileMoving = Value
        end },
        { label = "Mature Grass Only", default = true, fn = function(Value)
            farm.onlyMatureGrass = Value
        end },
        { label = "Collect Bait Drops", default = false, fn = function(Value)
            farm.collectBait = Value
            farm.baitTarget = nil
        end },
    })

    -- STAGING ONLY BEGIN
    MainTab:CreateDropdown({
        Name = "Manual Chomp Speed (when Auto Max off)",
        Options = { "0.4s", "0.5s", "0.6s", "0.7s (Game Base)", "1.0s", "1.5s" },
        CurrentOption = { "0.4s" },
        MultipleOptions = false,
        Flag = "Dropdown_GrassSpeed",
        Callback = function(Option)
            local selection = tostring(type(Option) == "table" and Option[1] or Option)
            chomp.manualDelay = math.max(chomp.MIN, tonumber(string.match(selection, "(%d+%.?%d*)")) or chomp.MIN)
        end,
    })
    -- STAGING ONLY END

    -- Debug Logs dropdown (Settings) calls this
    function chomp.setDebug(Value)
        if Value then
            chomp.debug = true
            chomp.logPath = nil
            chomp.log("start", {
                placeId = game.PlaceId, jobId = game.JobId, mode = chomp.mode, autoMax = chomp.autoMax,
                manualDelay = chomp.manualDelay, toggleSetting = plr:GetAttribute("CowGrazeToggle") == true,
                chewCooldown = plr:GetAttribute("ChewCooldown"), mult = plr:GetAttribute("CowGrazingSpeedMultiplier"),
                statsBefore = chomp.stats,
            })
            chomp.flushLog(true)
            chomp.watchStats(true)
            safeNotify({ Title = "Chomp Debug Log", Content = "Writing to " .. tostring(chomp.logPath), Duration = 6 })
        else
            chomp.log("stop", { stats = chomp.stats })
            chomp.watchStats(false)
            chomp.flushLog(true)
            chomp.debug = false
        end
    end

    do
        local title, body = "Chomp: --", "Interval: --"
        if MainTab.CreateText then
            pcall(function() chomp.statusCard = MainTab:CreateText({ name = title, text = body }) end)
        end
        if not chomp.statusCard and MainTab.CreateParagraph then
            pcall(function() chomp.statusCard = MainTab:CreateParagraph({ Title = title, Content = body }) end)
        end
        hub.spawn(function()
            while chomp.statusCard and _G.CowHubConnections == scriptConnections do
                task.wait(1)
                if farm.autoChomp then
                    chomp.updateCalories()
                    local now = os.clock()
                    local cal = chomp.calories
                    if cal.lastTimestamp == 0 then cal.lastTimestamp = now end
                    local dt = now - cal.lastTimestamp
                    cal.lastTimestamp = now
                    if not farm.botCheckActive and dt > 0 and dt < 5 then
                        cal.activeDuration = cal.activeDuration + dt
                    end

                    if cal.activeDuration >= 3 and cal.sessionGained > 0 then
                        cal.ratePerHour = (cal.sessionGained / cal.activeDuration) * 3600
                    end

                    local calRateStr = "--"
                    if cal.activeDuration >= 3 and cal.ratePerHour > 0 then
                        calRateStr = string.format("%s/hr (%s)", formatCompact(cal.ratePerHour), formatNumber(math.floor(cal.ratePerHour)))
                    elseif cal.activeDuration < 3 then
                        calRateStr = "Calculating..."
                    end

                    local rebirthEtaStr = "--"
                    local progress = tonumber(plr:GetAttribute("CowGrowthProgress")) or 0
                    local currentCal = chomp.getCalories() or 0
                    local remainingCal = nil
                    if progress >= 1.0 then
                        remainingCal = 0
                        rebirthEtaStr = "Ready! (100%)"
                    elseif progress > 0 then
                        local targetCal = currentCal / progress
                        cal.lastTargetCal = targetCal
                        remainingCal = math.max(0, targetCal - currentCal)
                    elseif cal.lastTargetCal then
                        remainingCal = math.max(0, cal.lastTargetCal - currentCal)
                    end

                    if progress < 1.0 then
                        if cal.activeDuration < 3 or cal.ratePerHour <= 0 then
                            rebirthEtaStr = "Calculating..."
                        elseif remainingCal and cal.ratePerHour > 0 then
                            local hours = remainingCal / cal.ratePerHour
                            if hours < 1 then
                                rebirthEtaStr = string.format("~%.2fh (%dm)", hours, math.max(1, math.ceil(hours * 60)))
                            else
                                rebirthEtaStr = string.format("~%.1fh (%.1f%%)", hours, progress * 100)
                            end
                        end
                    end

                    local st = chomp.stats
                    local t = string.format("Chomp: %s%s", chomp.mode, farm.botCheckActive and " | PAUSED (bot check)" or "")
                    local reasons = {}
                    for r, c in pairs(st.reasons) do table.insert(reasons, { r, c }) end
                    table.sort(reasons, function(a, b) return a[2] > b[2] end)
                    for i, rc in ipairs(reasons) do reasons[i] = rc[1] .. " " .. rc[2] end
                    local b = string.format("Interval: %.3fs (server %.3fs + margin %.3fs) | RTT %dms\nSent %d | OK %d | Rejected %d (%.0f%%)\nRejects: %s\nGrazing: %s\nAvg Calories/hr: %s\nNext Rebirth: %s",
                        chomp.getInterval(), chomp.serverInterval(), chomp.margin, math.floor(chomp.rtt * 1000),
                        st.sent, st.accepted, st.rejected, st.sent > 0 and st.rejected / st.sent * 100 or 0,
                        #reasons > 0 and table.concat(reasons, ", ") or "none",
                        tostring(chomp.isGrazing()), calRateStr, rebirthEtaStr)
                    pcall(function()
                        if chomp.statusCard.SetTitle then
                            chomp.statusCard:SetTitle(t)
                            chomp.statusCard:Set(b)
                        elseif chomp.statusCard.Set then
                            chomp.statusCard:Set({ Title = t, Content = b })
                        end
                    end)
                end
            end
        end)
    end

    MainTab:CreateDropdown({
        Name = "Mob Aura Speed",
        Options = {"Slow (1.0s)", "Normal (0.5s)", "Fast (0.1s)"},
        CurrentOption = {"Fast (0.1s)"},
        MultipleOptions = false,
        Flag = "Dropdown_MobSpeed",
        Callback = function(Option)
            local selection = type(Option) == "table" and Option[1] or Option
            if selection == "Slow (1.0s)" then farm.mobAuraDelay = 1.0
            elseif selection == "Normal (0.5s)" then farm.mobAuraDelay = 0.5
            elseif selection == "Fast (0.1s)" then farm.mobAuraDelay = 0.1
            end
        end,
    })

    MainTab:CreateDropdown({
        Name = "Walking Pattern",
        Options = {"Guided Zigzag (Nodes)", "Circle", "Square", "Zigzag", "Random"},
        CurrentOption = {"Guided Zigzag (Nodes)"},
        MultipleOptions = false,
        Flag = "Dropdown_Pattern",
        Callback = function(Option) farm.pattern = type(Option) == "table" and Option[1] or Option end,
    })

    MainTab:CreateDropdown({
        Name = "Walking Speed",
        Options = {"Very Slow (0.4x)", "Slow (0.6x)", "Normal (1.0x)", "Fast (1.6x)"},
        CurrentOption = { speedToOption[farm.patternSpeed] or "Normal (1.0x)" },
        MultipleOptions = false,
        Flag = "Dropdown_Speed",
        Callback = function(Option)
            local selection = type(Option) == "table" and Option[1] or Option
            if selection == "Very Slow (0.4x)" then farm.patternSpeed = 0.4
            elseif selection == "Slow (0.6x)" then farm.patternSpeed = 0.6
            elseif selection == "Normal (1.0x)" then farm.patternSpeed = 1.0
            elseif selection == "Fast (1.6x)" then farm.patternSpeed = 1.6
            end
            settings.save()
        end,
    })

    MainTab:CreateSlider({
        Name = "Farm Radius (Studs)",
        Range = {10, 300},
        Increment = 1,
        Suffix = "Studs",
        CurrentValue = 75,
        Flag = "Slider_Radius",
        Callback = function(Value)
            farm.radius = Value
            farm.radiusSq = farm.radius * farm.radius
            if penESP and penESP.update then
                pcall(penESP.update)
            end
        end,
    })

    MainTab:CreateSection({ Name = "Mob Attack Dodge" })

    MainTab:CreateDropdown({
        Name = "Dodge Method",
        Options = {"Underground", "Run Away (Surface)", "Teleport Away (Surface)"},
        CurrentOption = {"Teleport Away (Surface)"},
        MultipleOptions = false,
        Flag = "Dropdown_DodgeMethod",
        Callback = function(Option)
            dodge.method = type(Option) == "table" and Option[1] or Option
            if dodge.method ~= "Underground" and dodge.isUnderground and root and dodge.lastSurfaceCFrame then
                setRootCFrame(dodge.lastSurfaceCFrame + Vector3.new(0, 0.5, 0))
                pcall(function() root.Anchored = false end)
                dodge.isUnderground = false
            end
        end,
    })

    ui.optionDropdown(MainTab, "Dodge Options", "Dropdown_DodgeOptions", {
        { label = "Notify on Dodge", default = false, fn = function(Value)
            dodge.notifyOnDodge = Value
        end },
        { label = "Retreat on Damage", default = true, fn = function(Value)
            dodge.dodgeOnHeartsDecreased = Value
        end },
    })

    -- STAGING ONLY BEGIN
    MainTab:CreateSlider({
        Name = "Dodge Detection Range (Studs)",
        Range = {10, 50},
        Increment = 1,
        Suffix = "Studs",
        CurrentValue = 15,
        Flag = "Slider_DodgeRange",
        Callback = function(Value)
            dodge.detectionRadiusSq = Value * Value
        end,
    })

    MainTab:CreateSlider({
        Name = "Retreat Distance (Studs)",
        Range = {10, 60},
        Increment = 1,
        Suffix = "Studs",
        CurrentValue = 25,
        Flag = "Slider_DodgeRetreat",
        Callback = function(Value)
            dodge.retreatDistance = Value
        end,
    })

    MainTab:CreateSlider({
        Name = "Retreat Angle (Degrees)",
        Range = {0, 90},
        Increment = 5,
        Suffix = "°",
        CurrentValue = 45,
        Flag = "Slider_DodgeAngle",
        Callback = function(Value)
            dodge.retreatAngle = Value
        end,
    })

    MainTab:CreateSlider({
        Name = "Retreat Walk Speed",
        Range = {16, 50},
        Increment = 1,
        Suffix = "studs/s",
        CurrentValue = dodge.walkSpeed or 26,
        Flag = "Slider_DodgeSpeed",
        Callback = function(Value)
            dodge.walkSpeed = Value
            settings.save()
        end,
    })

    MainTab:CreateSlider({
        Name = "Underground Depth (Studs)",
        Range = {0, 50},
        Increment = 1,
        Suffix = "Studs",
        CurrentValue = 20,
        Flag = "Slider_DodgeDepth",
        Callback = function(Value)
            dodge.undergroundDepth = Value
        end,
    })

    MainTab:CreateSlider({
        Name = "Dodge Return Delay (Seconds)",
        Range = {0.05, 2.5},
        Increment = 0.05,
        Suffix = "s",
        CurrentValue = 0.6,
        Flag = "Slider_DodgeLinger",
        Callback = function(Value)
            dodge.lingerDelay = Value
        end,
    })
    -- STAGING ONLY END


end


-- @file 41-ui-ore.lua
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

-- @file 42-ui-scanner.lua
-- ==========================
-- UI SETUP: Scanner Tab
-- ==========================
do
    local ScannerTab = tabs.Auction

    ScannerTab:CreateSection({ Name = "Auction House: Discord Webhook" })

    ScannerTab:CreateInput({
        Name = "Discord Webhook URL",
        Placeholder = WEBHOOK_URL ~= "" and "Saved webhook loaded! Paste to overwrite." or "Paste your Webhook URL here",
        RemoveTextAfterFocusLost = false,
        Flag = "Input_DiscordWebhook",
        Callback = function(Text)
            if Text:match("discord%.com/api/webhooks") then
                WEBHOOK_URL = Text
                saveWebhook(Text)
                Window:Notify({ Title = "Webhook Saved", Content = "Your Webhook URL has been saved locally.", Duration = 3 })
            else
                Window:Notify({ Title = "Invalid URL", Content = "Please enter a valid Discord webhook URL.", Duration = 3 })
            end
        end,
    })

    ScannerTab:CreateToggle({
        Name = "Enable Discord Webhook",
        CurrentValue = true,
        Flag = "ScannerToggle",
        Callback = function(Value)
            auction.scannerRunning = Value

            if auction.scannerRunning then
                if not httpRequest then
                    Window:Notify({ Title = "Unsupported", Content = "Your executor does not support HTTP requests.", Duration = 4 })
                    auction.scannerRunning = false
                    return
                elseif WEBHOOK_URL == "" then
                    Window:Notify({ Title = "No Webhook", Content = "Please enter a valid Discord Webhook URL first.", Duration = 4 })
                    auction.scannerRunning = false
                    return
                end

                for _, lotName in ipairs(auction.lotNames) do
                    local lot = skinAuction:FindFirstChild(lotName)
                    if lot then
                        local conn = hub.track(lot:GetAttributeChangedSignal("SkinId"):Connect(function()
                            task.wait(1)
                            if auction.scannerRunning then auction.debouncedCheckLots() end
                        end))
                        table.insert(auction.connections, conn)
                    end
                end

                auction.debouncedCheckLots()
            else
                for _, conn in ipairs(auction.connections) do conn:Disconnect() end
                table.clear(auction.connections)
            end
        end,
    })


    -- Counts down against server time, as the game's SkinAuctionController does
    function auction.formatRemainingTime(endsAt)
        if not endsAt or type(endsAt) ~= "number" then return "N/A" end
        local remaining = math.max(0, math.floor(endsAt - workspace:GetServerTimeNow()))
        if remaining <= 0 then
            return "Ended / Rotating"
        end
        return string.format("%dm %02ds", math.floor(remaining / 60), remaining % 60)
    end


    local function ownedMark(owned)
        if owned == true then return "✅" elseif owned == false then return "❌" end
        return "?"
    end

    function auction.getLotDisplayInfo(lotName)
        local info, why = auction.readLot(lotName)
        if not info then
            if why == "missing" then
                return lotName .. ": [Not Found]", "Lot folder does not exist in ReplicatedStorage."
            end
            return lotName .. ": [Empty / Inactive]", "No skin currently on auction in this lot."
        end

        local leaderStatus
        if not info.LeaderName then
            leaderStatus = "None (No bids yet)"
        elseif info.Leading then
            leaderStatus = "⭐ YOU (" .. tostring(info.LeaderName) .. ") - Leading"
        else
            leaderStatus = "👤 " .. tostring(info.LeaderName) .. " (Outbid)"
        end

        local title = string.format("%s: %s [%s]", lotName, tostring(info.SkinName), tostring(info.Rarity))
        local body = string.format("Current Bid: 🪙 %s | Next Min: 🪙 %s\nLeader: %s\nRound: %s | Ends In: %s\nOwned: %s",
            formatNumber(info.Bid),
            formatNumber(info.MinimumBid),
            leaderStatus,
            tostring(info.Round or "N/A"),
            auction.formatRemainingTime(info.EndsAt),
            ownedMark(info.Owned)
        )

        return title, body
    end

    -- All lots on one live card for the "Live Auction House Display" section
    function auction.getOverviewInfo()
        local lines, active = {}, 0
        for _, lotName in ipairs(auction.lotNames) do
            local info = auction.readLot(lotName)
            if info then
                active += 1
                local leader = info.Leading and "⭐ You" or (info.LeaderName and ("👤 " .. info.LeaderName)) or "—"
                table.insert(lines, string.format("%s: %s [%s] · %s · Min 🪙 %s · %s · %s",
                    lotName, tostring(info.SkinName), tostring(info.Rarity), ownedMark(info.Owned),
                    formatNumber(info.MinimumBid), leader, auction.formatRemainingTime(info.EndsAt)))
            else
                table.insert(lines, lotName .. ": Empty")
            end
        end
        return string.format("Live Auction House · %d active lots", active), table.concat(lines, "\n")
    end

    local function setCard(card, title, body)
        if not card then return end
        pcall(function()
            if card.SetTitle then
                card:SetTitle(title)
                card:Set(body)
            elseif card.Set then
                card:Set({ Title = title, Content = body })
            end
        end)
    end

    function auction.updateLotDisplay(lotName)
        local card = auction.cards[lotName]
        if not card then return end
        setCard(card, auction.getLotDisplayInfo(lotName))
    end

    function auction.updateAllLotDisplays()
        for _, lotName in ipairs(auction.lotNames) do
            auction.updateLotDisplay(lotName)
        end
        setCard(auction.overviewCard, auction.getOverviewInfo())
    end

    ScannerTab:CreateSection({ Name = "Live Auction House Display" })

    do
        local title, body = auction.getOverviewInfo()
        if ScannerTab.CreateText then
            pcall(function() auction.overviewCard = ScannerTab:CreateText({ name = title, text = body }) end)
        end
        if not auction.overviewCard and ScannerTab.CreateParagraph then
            pcall(function() auction.overviewCard = ScannerTab:CreateParagraph({ Title = title, Content = body }) end)
        end
    end

    ScannerTab:CreateSection({ Name = "Auction House Tools" })

    do
        local row = ScannerTab:CreateGroup()
        row:CreateButton({
            Name = "Refresh Auction Display",
            Callback = function()
                auction.updateAllLotDisplays()
                Window:Notify({ Title = "Refreshed", Content = "Auction lot displays updated.", Duration = 2 })
            end,
        })

        -- Single Open Auction House Proximity Prompt Button
        row:CreateButton({
            Name = "Open Auction House",
            Callback = function()
                local prompt = nil
                pcall(function()
                    prompt = workspace.CowWorld.Decorations.SkinAuctionHall.Lot1.Pedestal.CowAuctionBid
                end)

                if not prompt then
                    pcall(function()
                        local pedestal = workspace:FindFirstChild("CowWorld")
                            and workspace.CowWorld:FindFirstChild("Decorations")
                            and workspace.CowWorld.Decorations:FindFirstChild("SkinAuctionHall")
                            and workspace.CowWorld.Decorations.SkinAuctionHall:FindFirstChild("Lot1")
                            and workspace.CowWorld.Decorations.SkinAuctionHall.Lot1:FindFirstChild("Pedestal")
                        if pedestal then
                            prompt = pedestal:FindFirstChild("CowAuctionBid")
                                or pedestal:FindFirstChildWhichIsA("ProximityPrompt", true)
                        end
                    end)
                end

                if not prompt then
                    pcall(function()
                        local hall = workspace:FindFirstChild("CowWorld")
                            and workspace.CowWorld:FindFirstChild("Decorations")
                            and workspace.CowWorld.Decorations:FindFirstChild("SkinAuctionHall")
                        if hall then
                            prompt = hall:FindFirstChild("CowAuctionBid", true)
                                or hall:FindFirstChildWhichIsA("ProximityPrompt", true)
                        end
                    end)
                end

                if not prompt then
                    Window:Notify({ Title = "Error", Content = "Auction House proximity prompt (CowAuctionBid) not found.", Duration = 4 })
                    return
                end

                local fired = false
                if fireproximityprompt then
                    pcall(function()
                        fireproximityprompt(prompt)
                        fired = true
                    end)
                end

                if not fired then
                    pcall(function()
                        prompt:InputHoldBegin()
                        task.wait(prompt.HoldDuration + 0.05)
                        prompt:InputHoldEnd()
                        fired = true
                    end)
                end

                if fired then
                    Window:Notify({ Title = "Prompt Fired", Content = "Auction House prompt opened.", Duration = 3 })
                else
                    Window:Notify({ Title = "Error", Content = "Failed to fire auction prompt.", Duration = 4 })
                end
            end,
        })
    end

    function auction.executeBid(lotName, customAmount, isManual)
        if type(customAmount) == "boolean" and isManual == nil then
            isManual = customAmount
            customAmount = nil
        end

        if not auction.remote then
            auction.remote = cowRemotes:FindFirstChild("SkinAuctionRequest")
            if not auction.remote then
                if isManual then
                    Window:Notify({ Title = "Error", Content = "SkinAuctionRequest remote not found.", Duration = 4 })
                end
                return false
            end
        end

        local lot = skinAuction:FindFirstChild(lotName)
        if not lot then
            if isManual then
                Window:Notify({ Title = "Error", Content = lotName .. " not found in SkinAuction.", Duration = 4 })
            end
            return false
        end

        local skinId = lot:GetAttribute("SkinId")
        if not skinId or skinId == "" or skinId == "None" then
            if isManual then
                Window:Notify({ Title = "Error", Content = lotName .. " has no active skin.", Duration = 4 })
            end
            return false
        end

        local round = lot:GetAttribute("Round")
        local slot = lot:GetAttribute("Slot") or tonumber(lotName:match("%d+")) or 1
        local minBid = lot:GetAttribute("MinimumBid")

        if not round or not minBid or type(minBid) ~= "number" or minBid <= 0 then
            if isManual then
                Window:Notify({ Title = "Error", Content = lotName .. " missing valid Round/MinimumBid.", Duration = 4 })
            end
            return false
        end

        local amount = tonumber(customAmount) or tonumber(auction.customBidAmounts[lotName]) or tonumber(minBid) or minBid

        local success, result = pcall(function()
            return auction.remote:InvokeServer({
                Slot = slot,
                Round = round,
                Action = "Bid",
                Amount = amount
            })
        end)

        if success then
            local skinName = lot:GetAttribute("SkinName") or skinId
            Window:Notify({
                Title = isManual and "Manual Bid Placed" or "Auto Bid Placed!",
                Content = string.format("%s (%s)\nAmount: 🪙 %s", lotName, tostring(skinName), formatNumber(amount)),
                Duration = 4
            })
            task.spawn(function()
                task.wait(0.5)
                auction.updateLotDisplay(lotName)
            end)
            return true
        else
            if isManual then
                Window:Notify({
                    Title = "Bid Failed",
                    Content = lotName .. ": " .. tostring(result),
                    Duration = 4
                })
            end
            return false
        end
    end

    function auction.parseAmount(input)
        if not input then return nil end
        local str = type(input) == "table" and (input.CurrentValue or input.Text or input[1]) or tostring(input)
        str = str:gsub("%$", ""):gsub(",", ""):gsub("_", ""):gsub("%s+", "")
        if str == "" then return nil end

        local mult = 1
        local lower = str:lower()
        if lower:sub(-1) == "k" then
            mult = 1000
            str = str:sub(1, -2)
        elseif lower:sub(-1) == "m" then
            mult = 1000000
            str = str:sub(1, -2)
        elseif lower:sub(-1) == "b" then
            mult = 1000000000
            str = str:sub(1, -2)
        end

        local num = tonumber(str)
        if num and num > 0 then
            return math.floor(num * mult)
        end
        return nil
    end

    function auction.findTextBox(lotName)
        local parent = nil
        if gethui then
            pcall(function() parent = gethui() end)
        end
        if not parent then
            pcall(function() parent = game:GetService("CoreGui") end)
        end
        if not parent and plr then
            pcall(function() parent = plr:FindFirstChild("PlayerGui") end)
        end
        if not parent then return nil end

        local searchPattern = "Bid Amount (" .. lotName .. ")"
        for _, desc in ipairs(parent:GetDescendants()) do
            if desc:IsA("TextBox") then
                local p = desc.Parent
                while p and p ~= parent do
                    local title = p:FindFirstChild("Title")
                    if title and title:IsA("TextLabel") and title.Text == searchPattern then
                        return desc
                    end
                    p = p.Parent
                end
            end
        end
        return nil
    end

    function auction.resolveCustomAmount(lotName)
        local val = auction.customBidAmounts[lotName]
        if val and val > 0 then return val end

        local flagName = "Input_SkinBid_" .. lotName
        if Window and Window.Flags and Window.Flags[flagName] ~= nil then
            val = auction.parseAmount(Window.Flags[flagName])
            if val and val > 0 then
                auction.customBidAmounts[lotName] = val
                return val
            end
        end

        if Rayfield and Rayfield.Flags and Rayfield.Flags[flagName] ~= nil then
            val = auction.parseAmount(Rayfield.Flags[flagName])
            if val and val > 0 then
                auction.customBidAmounts[lotName] = val
                return val
            end
        end

        local tb = auction.findTextBox(lotName)
        if tb and tb.Text and tb.Text ~= "" then
            val = auction.parseAmount(tb.Text)
            if val and val > 0 then
                auction.customBidAmounts[lotName] = val
                return val
            end
        end

        return nil
    end

    function auction.setupLotUI(tab, lotName)
        tab:CreateSection({ Name = "Skin Lot: " .. lotName })

        local initialTitle, initialBody = auction.getLotDisplayInfo(lotName)
        local card = nil
        if tab.CreateText then
            pcall(function()
                card = tab:CreateText({
                    name = initialTitle,
                    text = initialBody
                })
            end)
        end
        if not card and tab.CreateParagraph then
            pcall(function()
                card = tab:CreateParagraph({
                    Title = initialTitle,
                    Content = initialBody
                })
            end)
        end
        auction.cards[lotName] = card

        tab:CreateInput({
            Name = "Bid Amount (" .. lotName .. ")",
            CurrentValue = "",
            PlaceholderText = "Enter custom amount (e.g. 50000 or 50k)",
            RemoveTextAfterFocusLost = false,
            Flag = "Input_SkinBid_" .. lotName,
            Callback = function(Text)
                local num = auction.parseAmount(Text)
                if num and num > 0 then
                    auction.customBidAmounts[lotName] = num
                else
                    auction.customBidAmounts[lotName] = nil
                end
            end,
        })

        task.spawn(function()
            task.wait(0.2)
            local tb = auction.findTextBox(lotName)
            if tb then
                tb:GetPropertyChangedSignal("Text"):Connect(function()
                    local num = auction.parseAmount(tb.Text)
                    if num and num > 0 then
                        auction.customBidAmounts[lotName] = num
                    end
                end)
            end
        end)

        do
            local row = tab:CreateGroup()
            row:CreateButton({
                Name = "Min Bid",
                Callback = function()
                    auction.executeBid(lotName, nil, true)
                end,
            })

            row:CreateButton({
                Name = "Custom Bid",
                Callback = function()
                    local custom = auction.resolveCustomAmount(lotName)
                    if not custom then
                        Window:Notify({ Title = "No Amount", Content = "Please enter an amount in the input above first.", Duration = 3 })
                        return
                    end
                    auction.executeBid(lotName, custom, true)
                end,
            })
        end
    end

    for _, lotName in ipairs(auction.lotNames) do
        auction.setupLotUI(ScannerTab, lotName)
    end

    -- ==========================
    -- AUTO OUTBID SYSTEM
    -- ==========================

    -- Lot is a candidate: toggled per lot / all, or unowned mode (ownership checked in checkAndAutoBidLot)
    function auction.lotAutoBidEnabled(lotName)
        return auction.autoBidAll or auction.autoBidActive[lotName] == true or auction.autoBidUnowned
    end

    function auction.hasAnyAutoBidActive()
        if auction.autoBidAll or auction.autoBidUnowned then return true end
        for _, active in pairs(auction.autoBidActive) do
            if active then return true end
        end
        return false
    end

    function auction.checkAndAutoBidLot(lotName)
        local toggled = auction.autoBidAll or auction.autoBidActive[lotName] == true
        if not (toggled or auction.autoBidUnowned) then return end
        if not auction.remote then
            auction.remote = cowRemotes:FindFirstChild("SkinAuctionRequest")
            if not auction.remote then return end
        end

        local lot = skinAuction:FindFirstChild(lotName)
        if not lot then return end

        local skinId = lot:GetAttribute("SkinId")
        if not skinId or skinId == "" or skinId == "None" then return end
        -- Unowned mode bids only when the game confirms the skin isn't owned (unknown never bids)
        if not toggled and cosmetics.isOwned(skinId) ~= false then return end

        local round = lot:GetAttribute("Round")
        local slot = lot:GetAttribute("Slot") or tonumber(lotName:match("%d+")) or 1
        local minBid = lot:GetAttribute("MinimumBid")
        if not round or not minBid or type(minBid) ~= "number" or minBid <= 0 then return end

        if auction.maxAutoBidLimit > 0 and minBid > auction.maxAutoBidLimit then
            return
        end

        local leaderName = lot:GetAttribute("LeaderName")

        -- Already leading: by LeaderId, as the game decides (readLot)
        local info = auction.readLot(lotName)
        if info and info.Leading then
            return
        end

        -- Throttle to avoid duplicate rapid requests
        local now = os.clock()
        if auction.isAutoBiddingLot[lotName] then return end
        if auction.lastAutoBidTime[lotName] and (now - auction.lastAutoBidTime[lotName] < 1.5) then return end

        auction.isAutoBiddingLot[lotName] = true
        auction.lastAutoBidTime[lotName] = now

        task.spawn(function()
            local success, result = pcall(function()
                return auction.remote:InvokeServer({
                    Slot = slot,
                    Round = round,
                    Action = "Bid",
                    Amount = minBid
                })
            end)

            auction.isAutoBiddingLot[lotName] = false

            if success then
                local skinName = lot:GetAttribute("SkinName") or skinId
                Window:Notify({
                    Title = "Auto Outbid Placed!",
                    Content = lotName .. " (" .. tostring(skinName) .. ")\nAmount: " .. formatNumber(minBid) .. "\nOutbidding: " .. tostring(leaderName or "None"),
                    Duration = 4
                })
                task.spawn(function()
                    task.wait(0.5)
                    auction.updateLotDisplay(lotName)
                end)
            end
        end)
    end

    -- Hook attribute changes for instant reaction & live display updates
    for _, lotName in ipairs(auction.lotNames) do
        local lot = skinAuction:FindFirstChild(lotName)
        if lot then
            local function onLotAttributeChanged()
                auction.updateLotDisplay(lotName)
                if auction.lotAutoBidEnabled(lotName) then
                    auction.checkAndAutoBidLot(lotName)
                end
            end

            local c1 = hub.track(lot:GetAttributeChangedSignal("LeaderName"):Connect(onLotAttributeChanged))
            local c2 = hub.track(lot:GetAttributeChangedSignal("MinimumBid"):Connect(onLotAttributeChanged))
            local c3 = hub.track(lot:GetAttributeChangedSignal("Bid"):Connect(function() auction.updateLotDisplay(lotName) end))
            local c4 = hub.track(lot:GetAttributeChangedSignal("Round"):Connect(onLotAttributeChanged))
            local c5 = hub.track(lot:GetAttributeChangedSignal("SkinId"):Connect(onLotAttributeChanged))
            local c6 = hub.track(lot:GetAttributeChangedSignal("SkinName"):Connect(function() auction.updateLotDisplay(lotName) end))
            local c7 = hub.track(lot:GetAttributeChangedSignal("EndsAt"):Connect(function() auction.updateLotDisplay(lotName) end))

            table.insert(auction.autoBidConnections, c1)
            table.insert(auction.autoBidConnections, c2)
            table.insert(auction.autoBidConnections, c3)
            table.insert(auction.autoBidConnections, c4)
            table.insert(auction.autoBidConnections, c5)
            table.insert(auction.autoBidConnections, c6)
            table.insert(auction.autoBidConnections, c7)
        end
    end

    -- 1-second live countdown ticker and periodic outbid check
    task.spawn(function()
        while auction.autoBidLoopRunning do
            task.wait(1)
            auction.updateAllLotDisplays()
            if auction.hasAnyAutoBidActive() then
                for _, lotName in ipairs(auction.lotNames) do
                    if auction.lotAutoBidEnabled(lotName) then
                        auction.checkAndAutoBidLot(lotName)
                    end
                end
            end
        end
    end)

    ScannerTab:CreateSection({ Name = "Auto Outbid (When Not Leading)" })

    do
        local autoBidOptions = {
            { label = "All Lots", default = false, fn = function(Value)
                auction.autoBidAll = Value
                if Value then
                    for _, lotName in ipairs(auction.lotNames) do
                        task.spawn(function() auction.checkAndAutoBidLot(lotName) end)
                    end
                end
            end },
            { label = "Unowned Skins", default = false, fn = function(Value)
                auction.autoBidUnowned = Value
                if Value then
                    for _, lotName in ipairs(auction.lotNames) do
                        task.spawn(function() auction.checkAndAutoBidLot(lotName) end)
                    end
                end
            end },
        }
        for _, lotName in ipairs(auction.lotNames) do
            table.insert(autoBidOptions, { label = lotName, default = false, fn = function(Value)
                auction.autoBidActive[lotName] = Value
                if Value then
                    task.spawn(function() auction.checkAndAutoBidLot(lotName) end)
                end
            end })
        end
        ui.optionDropdown(ScannerTab, "Auto Outbid", "Dropdown_AuctionAutoBid", autoBidOptions)
    end

    ScannerTab:CreateInput({
        Name = "Max Auto Bid Limit (0 = Unlimited)",
        CurrentValue = "",
        PlaceholderText = "Enter max coins (e.g. 5000000 or 5m)",
        RemoveTextAfterFocusLost = false,
        Flag = "Input_MaxAutoBid",
        Callback = function(Text)
            local num = auction.parseAmount(Text) or 0
            auction.maxAutoBidLimit = num
            Window:Notify({
                Title = "Limit Updated",
                Content = num == 0 and "Max bid limit set to Unlimited." or ("Max bid limit set to: " .. formatNumber(num)),
                Duration = 3
            })
        end,
    })
end

-- @file 43-town-auction.lua
-- ==========================
-- TOWN AUCTION LOGIC & UI SETUP
-- ==========================
function townAuction.getFitoutModel()
    if townAuction.fitoutModel and townAuction.fitoutModel.Parent then
        return townAuction.fitoutModel
    end
    local cowWorld = workspace:FindFirstChild("CowWorld")
    local geom = cowWorld and cowWorld:FindFirstChild("Geometry")
    local townUpdate = geom and geom:FindFirstChild("Cow Town WIP Update (DO NOT DELETE UNDER ANY CIRCUMSTANCES)")
    local village = townUpdate and townUpdate:FindFirstChild("RoundaboutVillage")
    local creamery = village and village:FindFirstChild("ButtercupCreamery")
    local fitout = creamery and creamery:FindFirstChild("TownStoreFitout")
    if not fitout then
        local now = os.clock()
        if not townAuction.lastFitoutSearch or (now - townAuction.lastFitoutSearch >= 3.0) then
            townAuction.lastFitoutSearch = now
            fitout = workspace:FindFirstChild("TownStoreFitout", true)
        end
    end
    townAuction.fitoutModel = fitout
    return fitout
end

function townAuction.getRemote()
    if townAuction.remote and townAuction.remote.Parent then
        return townAuction.remote
    end
    if cowRemotes then
        townAuction.remote = cowRemotes:FindFirstChild("CowTownAuctionRequest")
    end
    if not townAuction.remote then
        pcall(function()
            local cg = game:GetService("ReplicatedStorage"):WaitForChild("CowGame", 2)
            local rem = cg and cg:WaitForChild("Remotes", 2)
            townAuction.remote = rem and rem:FindFirstChild("CowTownAuctionRequest")
        end)
    end
    return townAuction.remote
end

-- Card text for "Owned:" — closet count from the game, plus listable duplicates from the auction snapshot
function townAuction.formatOwnership(itemId)
    if not itemId then return "-" end
    local listable = townAuction.ownedCopies[itemId] or 0
    local extra = listable > 0 and string.format(" (%d listable)", listable) or ""
    local config = cosmetics.getConfig()
    if config then
        local okDef, def = pcall(config.Get, itemId)
        if okDef and not def then return "n/a" end
        local profile = okDef and cosmetics.getProfile()
        if profile then
            local okOwned, owned = pcall(config.IsOwned, itemId, profile)
            if okOwned then
                if owned ~= true then return "❌" end
                local okCount, count = pcall(config.GetOwnedCount, itemId, profile)
                count = okCount and tonumber(count) or nil
                if count and count > 0 then return string.format("✅ ×%d%s", count, extra) end
                return "✅" .. extra
            end
        end
    end
    if listable > 0 then return "✅" .. extra end
    return "? (Closet unavailable)"
end

-- Redraw cards after the server pushes a profile Snapshot (buy/win/list changes ownership)
function townAuction.initOwnershipListener()
    local clientEvent = cowRemotes and cowRemotes:FindFirstChild("ClientEvent")
    if not (clientEvent and clientEvent:IsA("RemoteEvent")) then return end
    table.insert(townAuction.connections, hub.track(clientEvent.OnClientEvent:Connect(function(name)
        if name ~= "Snapshot" or townAuction.ownershipRedrawQueued then return end
        townAuction.ownershipRedrawQueued = true
        -- let the game's own handler apply the new profile first
        task.delay(0.25, function()
            townAuction.ownershipRedrawQueued = false
            townAuction.updateAllCards()
        end)
    end)))
end

function townAuction.formatRemainingTime(endsAt)
    if not endsAt or type(endsAt) ~= "number" or endsAt <= 0 then return "N/A" end
    local nowTime = os.time()
    if townAuction.serverNow and townAuction.snapshotTimestamp and townAuction.snapshotTimestamp > 0 then
        nowTime = townAuction.serverNow + (os.time() - townAuction.snapshotTimestamp)
    end
    local remaining = math.max(0, endsAt - nowTime)
    if remaining <= 0 then
        return "Ended / Rotating"
    end
    local days = math.floor(remaining / 86400)
    local hours = math.floor((remaining % 86400) / 3600)
    local minutes = math.floor((remaining % 3600) / 60)
    local seconds = remaining % 60
    if days > 0 then
        return string.format("%dd %02dh %02dm", days, hours, minutes)
    elseif hours > 0 then
        return string.format("%dh %02dm %02ds", hours, minutes, seconds)
    else
        return string.format("%dm %02ds", minutes, seconds)
    end
end

function townAuction.getSlotDisplayInfo(slotName)
    local lot = townAuction.lotsBySlot[slotName]
        or (slotName == "BuyNow" and townAuction.lotsBySlot["BuyNow1"])
        or (slotName == "BuyNow1" and townAuction.lotsBySlot["BuyNow"])
    local fitout = townAuction.getFitoutModel()
    local model = fitout and (fitout:FindFirstChild(slotName)
        or (slotName == "BuyNow" and fitout:FindFirstChild("BuyNow1"))
        or (slotName == "BuyNow1" and fitout:FindFirstChild("BuyNow")))

    local category = townAuction.slotCategories[slotName] or "Auction"

    local itemName = (lot and lot.Name)
        or (model and (model:GetAttribute("TownAuctionName") or model:GetAttribute("Name") or model:GetAttribute("TownAuctionItemID")))
        or "[Unknown Item]"
    local itemId = (lot and lot.ItemId)
        or (model and (model:GetAttribute("TownAuctionItemID") or model:GetAttribute("ItemId")))
        or "N/A"
    local rarity = (lot and lot.Rarity)
        or (model and (model:GetAttribute("TownAuctionRarity") or model:GetAttribute("Rarity")))
        or "Common"
    local scope = (lot and lot.Scope)
        or (model and (model:GetAttribute("TownAuctionScope") or model:GetAttribute("Scope")))
        or category
    local round = (lot and lot.Round)
        or (model and (model:GetAttribute("TownAuctionRound") or model:GetAttribute("Round")))
        or "N/A"
    local endsAt = (lot and lot.EndsAt)
        or (model and (model:GetAttribute("TownAuctionEndsAt") or model:GetAttribute("EndsAt")))
    local price = (lot and lot.Price)
        or (model and (model:GetAttribute("TownAuctionPrice") or model:GetAttribute("Price")))
    local bid = (lot and lot.Bid)
        or (model and (model:GetAttribute("TownAuctionBid") or model:GetAttribute("Bid")))
        or 0
    local minBid = (lot and lot.Minimum)
        or (model and (model:GetAttribute("TownAuctionMinimum") or model:GetAttribute("Minimum")))
        or (price or 1)
    local currency = (lot and lot.Currency) or townAuction.currency or "MooBucks"
    local isEmpty = (lot and lot.Empty == true)
        or (model and model:GetAttribute("TownAuctionEmpty") == true)
        or (itemId == "N/A" and (not lot or not lot.Name))

    if isEmpty then
        local title = string.format("%s: [Empty / Inactive] (%s)", slotName, scope)
        local body = string.format("Status: Empty Lot\nNo active item listed for this slot.\nScope: %s | Round: %s", scope, tostring(round))
        return title, body, nil, minBid, round
    end

    local leaderName = (lot and lot.Leader) or (model and model:GetAttribute("Leader"))
    local leaderId = (lot and lot.LeaderId) or (model and model:GetAttribute("LeaderId"))
    local myDisplayName = tostring(plr:GetAttribute("DisplayName") or plr.DisplayName or plr.Name)
    local myUsername = plr.Name
    local myUserId = plr.UserId

    local leaderStatus
    if not leaderName or leaderName == "" or leaderName == "None" then
        leaderStatus = "None (No bids yet)"
    elseif (leaderId and leaderId == myUserId) or leaderName == myDisplayName or leaderName == myUsername then
        leaderStatus = "⭐ YOU (" .. tostring(leaderName) .. ") - Leading"
    else
        leaderStatus = "👤 " .. tostring(leaderName) .. " (Outbid)"
    end

    local isBuyNow = string.find(slotName, "BuyNow") ~= nil
    local title = string.format("%s: %s [%s] (%s)", slotName, tostring(itemName), tostring(rarity), tostring(scope))
    local priceLine = ""
    if isBuyNow then
        priceLine = string.format("Price: 🪙 %s %s", formatNumber(price or minBid or 0), currency)
    elseif price and price > 0 then
        priceLine = string.format("Price: 🪙 %s %s | Next Min: 🪙 %s %s", formatNumber(price), currency, formatNumber(minBid), currency)
    else
        priceLine = string.format("Current Bid: 🪙 %s %s | Next Min: 🪙 %s %s", formatNumber(bid), currency, formatNumber(minBid), currency)
    end

    local body = string.format("%s\nLeader: %s\nRound: %s | Ends In: %s\nItem ID: %s | Owned: %s",
        priceLine,
        leaderStatus,
        tostring(round),
        townAuction.formatRemainingTime(endsAt),
        tostring(itemId),
        townAuction.formatOwnership(itemId)
    )

    return title, body, itemName, minBid, round
end

function townAuction.updateCard(slotName)
    local card = townAuction.cards[slotName]
    if not card then return end
    local title, body = townAuction.getSlotDisplayInfo(slotName)
    pcall(function()
        if card.SetTitle then
            card:SetTitle(title)
            card:Set(body)
        elseif card.Set then
            card:Set({ Title = title, Content = body })
        end
    end)
end

function townAuction.updateInfoCard()
    if not townAuction.infoCard then return end
    local balanceStr = formatNumber(townAuction.balance)
    local taxPct = string.format("%.1f%%", (townAuction.taxBasisPoints or 1000) / 100)
    local lastUpdated = townAuction.lastSnapshotTime > 0
        and os.date("%I:%M:%S %p", townAuction.lastSnapshotTime)
        or "Not fetched yet"
    local activeCount = 0
    for _, slotName in ipairs(townAuction.slots) do
        local lot = townAuction.lotsBySlot[slotName]
        if lot and not lot.Empty then
            activeCount = activeCount + 1
        end
    end

    local title = string.format("Town Auction Overview | %s %s", balanceStr, townAuction.currency)
    local body = string.format(
        "🪙 Balance: %s %s | Tax Basis: %s\n📦 Delivery Held: %s | Held: %s\n🏷️ Active Lots: %d / %d | Last Sync: %s",
        balanceStr,
        townAuction.currency,
        taxPct,
        formatNumber(townAuction.deliveryHeld or 0),
        formatNumber(townAuction.held or 0),
        activeCount,
        #townAuction.slots,
        lastUpdated
    )

    pcall(function()
        if townAuction.infoCard.SetTitle then
            townAuction.infoCard:SetTitle(title)
            townAuction.infoCard:Set(body)
        elseif townAuction.infoCard.Set then
            townAuction.infoCard:Set({ Title = title, Content = body })
        end
    end)
end

function townAuction.updateAllCards()
    for _, slotName in ipairs(townAuction.slots) do
        townAuction.updateCard(slotName)
    end
    townAuction.updateInfoCard()
end

do
    local townAuctionResultMessages = {
        Purchased = "Purchased! Your item is being delivered.",
        Accepted = "Your bid is now the highest.",
        Listed = "Your exact item copy is listed.",
        PurchaseSaving = "Your purchase is saving. It will not charge twice if you try again.",
        Pending = "Confirmation is pending. Your funds or item remain reserved.",
        Saving = "Saving your reservation. Please try again shortly.",
        SlotOccupied = "That player auction spot was taken. Your item is being returned.",
        InventoryFull = "There is no room for another copy of this item.",
        OfferChanged = "That offer has changed. The current offers are shown below.",
        AlreadyLeading = "You are already the highest bidder.",
        BidTooLow = "A higher bid is required.",
        UnequipRequired = "Unequip this item before listing it.",
        Cancelled = "Listing cancelled. Your exact copy returns when your inventory has room.",
        BidsAlreadyPlaced = "This listing already has bids and must finish its auction.",
        ListingNotFound = "That listing has already finished. Your inventory is up to date.",
        RoundBusy = "This round is busy. Please use another auction or wait for the next offer.",
        DuplicateRequired = "You need a duplicate. Your first copy stays in your Closet.",
        RarityNotEligible = "Player auctions accept Super Rare and Mythic duplicates only. Your first copy cannot be sold."
    }

    function townAuction.handleSnapshotResult(res)
        if not res or type(res) ~= "table" or not res.Ok then return end
        townAuction.snapshot = res
        townAuction.lastSnapshotTime = os.time()
        townAuction.snapshotTimestamp = os.time()
        townAuction.serverNow = res.Now or os.time()
        townAuction.balance = res.Balance or 0
        townAuction.currency = res.Currency or "MooBucks"
        townAuction.taxBasisPoints = res.PlayerTaxBasisPoints or 1000
        townAuction.deliveryHeld = res.DeliveryHeld or 0
        townAuction.held = res.Held or 0

        table.clear(townAuction.lotsBySlot)
        if type(res.Lots) == "table" then
            for _, lot in ipairs(res.Lots) do
                if lot.Slot then
                    local slotId = tostring(lot.Slot)
                    local roundStr = tostring(lot.Round or "")
                    if slotId == "BuyNow2" or string.find(roundStr, "BuyNow2") then
                        townAuction.lotsBySlot["BuyNow2"] = lot
                    elseif slotId == "BuyNow" or slotId == "BuyNow1" or string.find(roundStr, "BuyNow_") or string.find(roundStr, "BuyNow1") then
                        if not townAuction.lotsBySlot["BuyNow"] then
                            townAuction.lotsBySlot["BuyNow"] = lot
                            townAuction.lotsBySlot["BuyNow1"] = lot
                        else
                            townAuction.lotsBySlot["BuyNow2"] = lot
                        end
                    else
                        townAuction.lotsBySlot[slotId] = lot
                    end
                end
            end
        end

        table.clear(townAuction.ownedCopies)
        if type(res.Copies) == "table" then
            for _, copy in ipairs(res.Copies) do
                if copy.Id then
                    townAuction.ownedCopies[copy.Id] = copy.OwnedCount or 1
                end
            end
        end

        townAuction.updateAllCards()

        if townAuction.hasAnyAutoBidActive and townAuction.hasAnyAutoBidActive() then
            for _, slotName in ipairs(townAuction.slots) do
                if townAuction.slotAutoBidEnabled(slotName) then
                    task.spawn(function() townAuction.checkAndAutoBidSlot(slotName) end)
                end
            end
        end
    end

    function townAuction.fetchSnapshot(isManual)
        if townAuction.isFetching then return false end
        townAuction.isFetching = true
        local remote = townAuction.getRemote()
        if not remote then
            townAuction.isFetching = false
            if isManual then
                Window:Notify({ Title = "Error", Content = "CowTownAuctionRequest remote not found.", Duration = 4 })
            end
            return false
        end

        local success, result = pcall(function()
            return remote:InvokeServer({ Action = "Snapshot" })
        end)

        townAuction.isFetching = false

        if success and type(result) == "table" and result.Ok then
            townAuction.handleSnapshotResult(result)
            if isManual then
                Window:Notify({
                    Title = "Snapshot Updated",
                    Content = string.format("Balance: %s %s | Synced %d lots.", formatNumber(townAuction.balance), townAuction.currency, #townAuction.slots),
                    Duration = 3
                })
            end
            return true
        else
            if isManual then
                local err = (type(result) == "table" and (result.Error or result.Message)) or tostring(result)
                Window:Notify({ Title = "Fetch Failed", Content = tostring(err), Duration = 4 })
            end
            return false
        end
    end

    function townAuction.parseAmount(input)
        if not input then return nil end
        local str = type(input) == "table" and (input.CurrentValue or input.Text or input[1]) or tostring(input)
        str = str:gsub("%$", ""):gsub(",", ""):gsub("_", ""):gsub("%s+", "")
        if str == "" then return nil end

        local mult = 1
        local lower = str:lower()
        if lower:sub(-1) == "k" then
            mult = 1000
            str = str:sub(1, -2)
        elseif lower:sub(-1) == "m" then
            mult = 1000000
            str = str:sub(1, -2)
        elseif lower:sub(-1) == "b" then
            mult = 1000000000
            str = str:sub(1, -2)
        end

        local num = tonumber(str)
        if num and num > 0 then
            return math.floor(num * mult)
        end
        return nil
    end

    function townAuction.findTextBox(slotName)
        local parent = nil
        if gethui then
            pcall(function() parent = gethui() end)
        end
        if not parent then
            pcall(function() parent = game:GetService("CoreGui") end)
        end
        if not parent and plr then
            pcall(function() parent = plr:FindFirstChild("PlayerGui") end)
        end
        if not parent then return nil end

        local searchPattern = "Bid Amount (" .. slotName .. ")"
        for _, desc in ipairs(parent:GetDescendants()) do
            if desc:IsA("TextBox") then
                local p = desc.Parent
                while p and p ~= parent do
                    local title = p:FindFirstChild("Title")
                    if title and title:IsA("TextLabel") and title.Text == searchPattern then
                        return desc
                    end
                    p = p.Parent
                end
            end
        end
        return nil
    end

    function townAuction.resolveCustomAmount(slotName)
        local val = townAuction.customBidAmounts[slotName]
        if val and val > 0 then return val end

        local flagName = "Input_TownBid_" .. slotName
        if Window and Window.Flags and Window.Flags[flagName] ~= nil then
            val = townAuction.parseAmount(Window.Flags[flagName])
            if val and val > 0 then
                townAuction.customBidAmounts[slotName] = val
                return val
            end
        end

        if Rayfield and Rayfield.Flags and Rayfield.Flags[flagName] ~= nil then
            val = townAuction.parseAmount(Rayfield.Flags[flagName])
            if val and val > 0 then
                townAuction.customBidAmounts[slotName] = val
                return val
            end
        end

        local tb = townAuction.findTextBox(slotName)
        if tb and tb.Text and tb.Text ~= "" then
            val = townAuction.parseAmount(tb.Text)
            if val and val > 0 then
                townAuction.customBidAmounts[slotName] = val
                return val
            end
        end

        return nil
    end

    -- Slot is a candidate: toggled per slot / all, or unowned mode (ownership checked in checkAndAutoBidSlot)
    function townAuction.slotAutoBidEnabled(slotName)
        return townAuction.autoBidAll or townAuction.autoBidActive[slotName] == true or townAuction.autoBidUnowned
    end

    function townAuction.hasAnyAutoBidActive()
        if townAuction.autoBidAll or townAuction.autoBidUnowned then return true end
        for _, active in pairs(townAuction.autoBidActive) do
            if active then return true end
        end
        return false
    end

    function townAuction.checkAndAutoBidSlot(slotName)
        local toggled = townAuction.autoBidAll or townAuction.autoBidActive[slotName] == true
        if not (toggled or townAuction.autoBidUnowned) then return end

        local remote = townAuction.getRemote()
        if not remote then return end

        local lot = townAuction.lotsBySlot[slotName]
            or (slotName == "BuyNow" and townAuction.lotsBySlot["BuyNow1"])
            or (slotName == "BuyNow1" and townAuction.lotsBySlot["BuyNow"])
        local fitout = townAuction.getFitoutModel()
        local model = fitout and (fitout:FindFirstChild(slotName)
            or (slotName == "BuyNow" and fitout:FindFirstChild("BuyNow1"))
            or (slotName == "BuyNow1" and fitout:FindFirstChild("BuyNow")))

        local isEmpty = (lot and lot.Empty == true)
            or (model and model:GetAttribute("TownAuctionEmpty") == true)
        if isEmpty then return end

        local itemId = (lot and lot.ItemId)
            or (model and (model:GetAttribute("TownAuctionItemID") or model:GetAttribute("ItemId")))
        if not itemId or itemId == "" or itemId == "N/A" then return end
        -- Unowned mode bids only when the game confirms the cosmetic isn't owned (unknown never bids)
        if not toggled and cosmetics.isOwned(itemId) ~= false then return end

        local round = (lot and lot.Round)
            or (model and (model:GetAttribute("TownAuctionRound") or model:GetAttribute("Round")))
        if not round or round == "" or round == "N/A" then return end

        local isBuyNow = string.find(slotName, "BuyNow") ~= nil
        local price = (lot and lot.Price)
            or (model and (model:GetAttribute("TownAuctionPrice") or model:GetAttribute("Price")))
        local minBid = (lot and lot.Minimum)
            or (model and (model:GetAttribute("TownAuctionMinimum") or model:GetAttribute("Minimum")))
            or (price or 1)

        local amount = isBuyNow and (price or minBid or 1) or (minBid or 1)
        if not amount or type(amount) ~= "number" or amount <= 0 then return end

        if townAuction.maxAutoBidLimit > 0 and amount > townAuction.maxAutoBidLimit then
            return
        end

        -- Check if we are already leading
        local leaderName = (lot and lot.Leader) or (model and model:GetAttribute("Leader"))
        local leaderId = (lot and lot.LeaderId) or (model and model:GetAttribute("LeaderId"))
        local myDisplayName = tostring(plr:GetAttribute("DisplayName") or plr.DisplayName or plr.Name)
        local myUsername = plr.Name
        local myUserId = plr.UserId

        if (leaderId and leaderId == myUserId)
            or (leaderName and (leaderName == myDisplayName or leaderName == myUsername or leaderName == plr.DisplayName)) then
            return
        end

        -- Throttle to avoid duplicate rapid requests
        local now = os.clock()
        if townAuction.isAutoBiddingSlot[slotName] then return end
        if townAuction.lastAutoBidTime[slotName] and (now - townAuction.lastAutoBidTime[slotName] < 1.5) then return end

        townAuction.isAutoBiddingSlot[slotName] = true
        townAuction.lastAutoBidTime[slotName] = now

        task.spawn(function()
            local targetSlot = slotName == "BuyNow1" and "BuyNow" or slotName
            local success, result = pcall(function()
                if isBuyNow then
                    return remote:InvokeServer({
                        Round = round,
                        Action = "Buy",
                        Slot = targetSlot
                    })
                else
                    return remote:InvokeServer({
                        Slot = targetSlot,
                        Round = round,
                        Action = "Bid",
                        Amount = amount
                    })
                end
            end)

            townAuction.isAutoBiddingSlot[slotName] = false

            if success then
                local isOk = (type(result) == "table" and result.Ok ~= false) or (result == true or result == nil)
                local code = type(result) == "table" and result.Code
                local translatedMsg = code and (townAuctionResultMessages[code] or code)

                if isOk then
                    local itemName = (lot and lot.Name)
                        or (model and (model:GetAttribute("TownAuctionName") or model:GetAttribute("TownAuctionItemID")))
                        or slotName
                    local statusLine = translatedMsg and ("\n" .. translatedMsg) or ""
                    Window:Notify({
                        Title = isBuyNow and "Auto Buy Placed!" or "Auto Outbid Placed!",
                        Content = string.format("%s (%s)\nAmount: 🪙 %s %s%s",
                            slotName,
                            tostring(itemName),
                            formatNumber(amount),
                            townAuction.currency,
                            isBuyNow and statusLine or ("\nOutbidding: " .. tostring(leaderName or "None"))),
                        Duration = 4
                    })
                    task.delay(0.5, function()
                        townAuction.fetchSnapshot(false)
                    end)
                end
            end
        end)
    end

    function townAuction.executeBid(slotName, customAmount, forcePrice)
        local remote = townAuction.getRemote()
        if not remote then
            Window:Notify({ Title = "Error", Content = "CowTownAuctionRequest remote not found.", Duration = 4 })
            return false
        end

        local lot = townAuction.lotsBySlot[slotName]
            or (slotName == "BuyNow" and townAuction.lotsBySlot["BuyNow1"])
            or (slotName == "BuyNow1" and townAuction.lotsBySlot["BuyNow"])
        local fitout = townAuction.getFitoutModel()
        local model = fitout and (fitout:FindFirstChild(slotName)
            or (slotName == "BuyNow" and fitout:FindFirstChild("BuyNow1"))
            or (slotName == "BuyNow1" and fitout:FindFirstChild("BuyNow")))

        local round = (lot and lot.Round)
            or (model and (model:GetAttribute("TownAuctionRound") or model:GetAttribute("Round")))

        local isBuyNow = string.find(slotName, "BuyNow") ~= nil
        local price = (lot and lot.Price)
            or (model and (model:GetAttribute("TownAuctionPrice") or model:GetAttribute("Price")))
        local minAmount = (lot and (lot.Minimum or lot.Price))
            or (model and (model:GetAttribute("TownAuctionMinimum") or model:GetAttribute("TownAuctionPrice") or model:GetAttribute("Minimum") or model:GetAttribute("Price")))
            or 1

        local amount
        if forcePrice or (isBuyNow and not customAmount) then
            amount = tonumber(price) or tonumber(minAmount) or 1
        elseif customAmount then
            amount = tonumber(customAmount) or 1
        else
            amount = tonumber(minAmount) or 1
        end

        if not round or round == "" or round == "N/A" then
            Window:Notify({ Title = "Error", Content = slotName .. " has no active round.", Duration = 4 })
            return false
        end

        local targetSlot = slotName == "BuyNow1" and "BuyNow" or slotName

        local success, result = pcall(function()
            if isBuyNow then
                return remote:InvokeServer({
                    Round = round,
                    Action = "Buy",
                    Slot = targetSlot
                })
            else
                return remote:InvokeServer({
                    Slot = targetSlot,
                    Round = round,
                    Action = "Bid",
                    Amount = amount
                })
            end
        end)

        if success then
            local isOk = (type(result) == "table" and result.Ok ~= false) or (result == true or result == nil)
            local itemName = (lot and lot.Name)
                or (model and (model:GetAttribute("TownAuctionName") or model:GetAttribute("TownAuctionItemID")))
                or slotName

            local code = type(result) == "table" and result.Code
            local translatedMsg = code and (townAuctionResultMessages[code] or code)

            if isOk then
                local actionTitle = isBuyNow and "Purchase Placed!" or "Bid Placed!"
                local statusLine = translatedMsg and ("\n" .. translatedMsg) or ""
                Window:Notify({
                    Title = actionTitle,
                    Content = string.format("%s (%s)\nAmount: 🪙 %s %s%s", slotName, tostring(itemName), formatNumber(amount), townAuction.currency, statusLine),
                    Duration = 4
                })
                task.delay(0.5, function()
                    townAuction.fetchSnapshot(false)
                end)
                return true
            else
                local errMsg = (type(result) == "table" and (translatedMsg or result.Error or result.Message or result.Reason)) or tostring(result)
                Window:Notify({
                    Title = isBuyNow and "Purchase Rejected" or "Bid Rejected",
                    Content = string.format("%s: %s", slotName, tostring(errMsg)),
                    Duration = 4
                })
                return false
            end
        else
            Window:Notify({
                Title = isBuyNow and "Purchase Failed" or "Bid Failed",
                Content = string.format("%s: %s", slotName, tostring(result)),
                Duration = 4
            })
            return false
        end
    end
end

function townAuction.teleportToStore()
    if caravan.active or autopilot.active then return end -- caravan raid / barn trip owns the character
    if root then
        stopCharacterVelocity()
        root.CFrame = CFrame.new(-1551, 706, 562)
        Window:Notify({ Title = "Teleported", Content = "Teleported to the Town Auction.", Duration = 3 })
    end
end

function townAuction.startAutoRefresh()
    townAuction.stopAutoRefresh()
    townAuction.autoRefresh = true
    townAuction.autoRefreshThread = task.spawn(function()
        while townAuction.autoRefresh do
            townAuction.fetchSnapshot(false)
            local waited = 0
            while townAuction.autoRefresh and waited < (townAuction.autoRefreshInterval or 5) do
                task.wait(1)
                waited = waited + 1
                townAuction.updateAllCards()
            end
        end
    end)
end

function townAuction.stopAutoRefresh()
    townAuction.autoRefresh = false
    townAuction.autoRefreshThread = nil
end

function townAuction.cleanup()
    townAuction.stopAutoRefresh()
    townAuction.autoBidLoopRunning = false
    townAuction.autoBidAll = false
    townAuction.autoBidUnowned = false
    for _, conn in ipairs(townAuction.connections) do
        if conn and conn.Disconnect then
            pcall(function() conn:Disconnect() end)
        end
    end
    for _, conn in ipairs(townAuction.autoBidConnections) do
        if conn and conn.Disconnect then
            pcall(function() conn:Disconnect() end)
        end
    end
    table.clear(townAuction.connections)
    table.clear(townAuction.autoBidConnections)
    table.clear(townAuction.cards)
    table.clear(townAuction.lotsBySlot)
    table.clear(townAuction.ownedCopies)
    cosmetics.profileStore = nil
    table.clear(townAuction.customBidAmounts)
    table.clear(townAuction.autoBidActive)
end

function townAuction.initWorkspaceListeners()
    local fitout = townAuction.getFitoutModel()
    if not fitout then return end
    for _, slotName in ipairs(townAuction.slots) do
        local model = fitout:FindFirstChild(slotName)
            or (slotName == "BuyNow" and fitout:FindFirstChild("BuyNow1"))
            or (slotName == "BuyNow1" and fitout:FindFirstChild("BuyNow"))
        if model then
            local conn = model.AttributeChanged:Connect(function()
                townAuction.updateCard(slotName)
                if townAuction.slotAutoBidEnabled(slotName) then
                    townAuction.checkAndAutoBidSlot(slotName)
                end
            end)
            table.insert(townAuction.connections, conn)
            table.insert(townAuction.autoBidConnections, conn)
        end
    end
end

function townAuction.setupSlotUI(tab, slotName)
    local initialTitle, initialBody = townAuction.getSlotDisplayInfo(slotName)
    local card = nil
    if tab.CreateText then
        pcall(function()
            card = tab:CreateText({
                name = initialTitle,
                text = initialBody
            })
        end)
    end
    if not card and tab.CreateParagraph then
        pcall(function()
            card = tab:CreateParagraph({
                Title = initialTitle,
                Content = initialBody
            })
        end)
    end
    townAuction.cards[slotName] = card

    tab:CreateInput({
        Name = "Bid Amount (" .. slotName .. ")",
        CurrentValue = "",
        PlaceholderText = "Enter custom amount (e.g. 50000 or 50k)",
        RemoveTextAfterFocusLost = false,
        Flag = "Input_TownBid_" .. slotName,
        Callback = function(Text)
            local num = townAuction.parseAmount(Text)
            if num and num > 0 then
                townAuction.customBidAmounts[slotName] = num
            else
                townAuction.customBidAmounts[slotName] = nil
            end
        end,
    })

    task.spawn(function()
        task.wait(0.2)
        local tb = townAuction.findTextBox(slotName)
        if tb then
            tb:GetPropertyChangedSignal("Text"):Connect(function()
                local num = townAuction.parseAmount(tb.Text)
                if num and num > 0 then
                    townAuction.customBidAmounts[slotName] = num
                end
            end)
        end
    end)

    local isBuyNow = string.find(slotName, "BuyNow") ~= nil
    local btnName = isBuyNow and "Buy Now" or "Min Bid"
    do
        local row = tab:CreateGroup()
        row:CreateButton({
            Name = btnName,
            Callback = function()
                townAuction.executeBid(slotName, nil, isBuyNow)
            end,
        })

        row:CreateButton({
            Name = "Custom Bid",
            Callback = function()
                local custom = townAuction.resolveCustomAmount(slotName)
                if not custom then
                    Window:Notify({ Title = "No Amount", Content = "Please enter an amount in the input above first.", Duration = 3 })
                    return
                end
                townAuction.executeBid(slotName, custom)
            end,
        })
    end
end

-- Option labels of the "Auto Outbid / Buy" dropdown, shared with the AFK resume path.
townAuction.AUTO_BID_FLAG = "Dropdown_TownAutoBid"
townAuction.AUTO_BID_ALL = "All Lots"
townAuction.AUTO_BID_UNOWNED = "Unowned Lots"
function townAuction.autoBidLabel(slotName)
    return string.find(slotName, "BuyNow") ~= nil and (slotName .. " (Buy Now)") or slotName
end

-- ==========================
-- UI SETUP: Town Auction Tab
-- ==========================
do
    local TownAuctionTab = tabs.Auction

    TownAuctionTab:CreateSection({ Name = "Town Store & Live Controls" })

    local initialInfoTitle = string.format("Town Auction Overview | 0 %s", townAuction.currency)
    local initialInfoBody = "Snapshot not loaded yet. Click 'Fetch Snapshot Now' below."
    if TownAuctionTab.CreateText then
        pcall(function()
            townAuction.infoCard = TownAuctionTab:CreateText({
                name = initialInfoTitle,
                text = initialInfoBody
            })
        end)
    end
    if not townAuction.infoCard and TownAuctionTab.CreateParagraph then
        pcall(function()
            townAuction.infoCard = TownAuctionTab:CreateParagraph({
                Title = initialInfoTitle,
                Content = initialInfoBody
            })
        end)
    end

    TownAuctionTab:CreateButton({
        Name = "Fetch Snapshot Now",
        Callback = function()
            townAuction.fetchSnapshot(true)
        end,
    })

    TownAuctionTab:CreateToggle({
        Name = "Auto-Refresh Snapshot (5s)",
        CurrentValue = false,
        Flag = "Toggle_TownAutoRefresh",
        Callback = function(Value)
            if Value then
                townAuction.startAutoRefresh()
            else
                townAuction.stopAutoRefresh()
            end
        end,
    })

    TownAuctionTab:CreateSection({ Name = "Auto Outbid & Auto Buy (When Not Leading)" })

    do
        local autoBidOptions = {
            { label = townAuction.AUTO_BID_ALL, default = false, fn = function(Value)
                townAuction.autoBidAll = Value
                if Value then
                    for _, slotName in ipairs(townAuction.slots) do
                        task.spawn(function() townAuction.checkAndAutoBidSlot(slotName) end)
                    end
                end
            end },
            { label = townAuction.AUTO_BID_UNOWNED, default = false, fn = function(Value)
                townAuction.autoBidUnowned = Value
                if Value then
                    for _, slotName in ipairs(townAuction.slots) do
                        task.spawn(function() townAuction.checkAndAutoBidSlot(slotName) end)
                    end
                end
            end },
        }
        for _, slotName in ipairs(townAuction.slots) do
            table.insert(autoBidOptions, { label = townAuction.autoBidLabel(slotName), default = false, fn = function(Value)
                townAuction.autoBidActive[slotName] = Value
                if Value then
                    task.spawn(function() townAuction.checkAndAutoBidSlot(slotName) end)
                end
            end })
        end
        ui.optionDropdown(TownAuctionTab, "Auto Outbid / Buy", townAuction.AUTO_BID_FLAG, autoBidOptions)
    end

    TownAuctionTab:CreateInput({
        Name = "Max Auto Bid Limit (0 = Unlimited)",
        CurrentValue = "",
        PlaceholderText = "Enter max MooBucks (e.g. 5000000 or 5m)",
        RemoveTextAfterFocusLost = false,
        Flag = "Input_TownMaxAutoBid",
        Callback = function(Text)
            local num = townAuction.parseAmount(Text) or 0
            townAuction.maxAutoBidLimit = num
            Window:Notify({
                Title = "Limit Updated",
                Content = num == 0 and "Max bid limit set to Unlimited." or ("Max bid limit set to: " .. formatNumber(num) .. " " .. townAuction.currency),
                Duration = 3
            })
        end,
    })

    TownAuctionTab:CreateSection({ Name = "Global Auction Lots" })
    townAuction.setupSlotUI(TownAuctionTab, "Global1")
    townAuction.setupSlotUI(TownAuctionTab, "Global2")

    TownAuctionTab:CreateSection({ Name = "Server Auction Lots" })
    townAuction.setupSlotUI(TownAuctionTab, "Server2")
    townAuction.setupSlotUI(TownAuctionTab, "Server3")

    TownAuctionTab:CreateSection({ Name = "Buy Now Store Lots" })
    townAuction.setupSlotUI(TownAuctionTab, "BuyNow")
    townAuction.setupSlotUI(TownAuctionTab, "BuyNow2")

    TownAuctionTab:CreateSection({ Name = "Player Consignment Lots" })
    townAuction.setupSlotUI(TownAuctionTab, "Player1")
    townAuction.setupSlotUI(TownAuctionTab, "Player2")
end

townAuction.initWorkspaceListeners()
townAuction.initOwnershipListener()

task.spawn(function()
    while townAuction.autoBidLoopRunning do
        task.wait(1)
        if townAuction.hasAnyAutoBidActive and townAuction.hasAnyAutoBidActive() then
            for _, slotName in ipairs(townAuction.slots) do
                if townAuction.slotAutoBidEnabled(slotName) then
                    townAuction.checkAndAutoBidSlot(slotName)
                end
            end
        end
    end
end)

task.spawn(function()
    task.wait(1.5)
    townAuction.fetchSnapshot(false)
end)

-- @file 50-rafting-sites.lua
-- ==========================
-- FJORD RAFTING AUTOMATION SYSTEM
-- ==========================
rafting = {
    enabled = false,
    autoLoop = false,
    naturalMode = false,
    route = "Hybrid Dynamic Explorer", -- "Leftmost Clearings & Caves (Far-North / Left-Left-Forward)", "Hybrid Dynamic Explorer", "Clearing & Chest Explorer", "Fast Sea Run (Center/Direct)", "North Channels (Caves & Drops)", "South Channels (Scenic & Clearings)"
    selectedByZone = {
        [1] = { ["Clearing_02"] = true },
        [2] = { ["Clearing_03"] = true, ["Clearing_04"] = true },
        [3] = { ["Clearing_05"] = true, ["Clearing_06"] = true, ["Clearing_07"] = true, ["Clearing_08"] = true },
        [4] = { ["Clearing_09"] = true, ["Clearing_10"] = true },
    },
    selectedClearings = {
        ["Clearing_02"] = true,
        ["Clearing_03"] = true,
        ["Clearing_04"] = true,
        ["Clearing_05"] = true,
        ["Clearing_06"] = true,
        ["Clearing_07"] = true,
        ["Clearing_08"] = true,
        ["Clearing_09"] = true,
        ["Clearing_10"] = true,
    },
    autoContinueFromDock = true,
    autoAcceptRewards = fieldraid.autoDismiss ~= false,
    autoDismissRewardGui = fieldraid.autoDismiss ~= false,
    autoBoost = true,
    minBoostStamina = 40,
    isBoosting = false,
    nextBoostAt = 0,
    autoRepair = true,
    emergencyReturnHp = 25,
    emergencyDocked = false,
    isEndingVoyage = false,
    lastSessionEndNotify = 0,
    autoEvadeHobgoblins = true,
    autoRecoverOverboard = true,
    incomingRocks = {},
    isEvadingRock = false,
    currentDockSite = nil,
    lastRockHitTime = 0,
    remote = nil,
    clientEventConn = nil,
    heartbeatConn = nil,
    renderSteppedConn = nil,
    lastSteerKey = nil,
    lastStepTime = 0,
    lastLootedSite = nil,
    visitedSites = {},
    isDockedState = false,
    targetDeckX = 0,
    errorZ = 0,
    whiskerClearances = {},
    lastSensorAt = 0,
    lastRemoteCalls = {},
    lastProgressPos = nil,
    lastProgressX = nil,
    lastProgressTime = 0,
    stuckDuration = 0,
    isUnsticking = false,
    unstickDirection = 0,
    unstickStartTime = 0,
    currentSnapshot = nil,
    teamChests = nil,
    teamChestSite = nil,
    lastLootedChestId = nil,
    isCastingOff = false,
    sessionId = nil,
    raftModel = nil,
    deckPart = nil,
    status = "Idle",
    statusText = "Idle at Raft Yard",
    teleportAttempts = 0,
    lastRepairTime = 0,
    lastSnapshotTime = 0,
    diedConn = nil,
    isSailing = false,
    dockMaxWaitSeconds = 4,
    connections = {},
    statusCard = nil,
    telemetryCard = nil,
    infoCard = nil,
}

function rafting.getRemote()
    if rafting.remote and rafting.remote.Parent then
        return rafting.remote
    end
    if cowRemotes then
        rafting.remote = cowRemotes:FindFirstChild("RaftingRequest")
    end
    if not rafting.remote then
        pcall(function()
            local cg = game:GetService("ReplicatedStorage"):WaitForChild("CowGame", 2)
            local rem = cg and cg:WaitForChild("Remotes", 2)
            rafting.remote = rem and rem:FindFirstChild("RaftingRequest")
        end)
    end
    return rafting.remote
end

function rafting.fireRemoteSafely(action, arg, debounceSec)
    local rem = rafting.getRemote()
    if not rem then return false end
    debounceSec = debounceSec or 0.4
    local now = os.clock()
    local lastCall = rafting.lastRemoteCalls[action] or 0
    if (now - lastCall) < debounceSec then
        return false
    end
    rafting.lastRemoteCalls[action] = now
    local success = pcall(function()
        if arg ~= nil then
            rem:FireServer(action, arg)
        else
            rem:FireServer(action)
        end
    end)
    return success
end

-- Session a deck belongs to: its RaftSessionId attribute, else the TeamRaft_<id> model name
function rafting.deckSessionOf(deck, model)
    local id = deck:GetAttribute("RaftSessionId")
    if id == nil and model and model.Name:sub(1, 9) == "TeamRaft_" then
        id = model.Name:sub(10)
    end
    return id and tostring(id) or nil
end

-- Other crews' rafts share the folder, so a deck is only trusted (and cached) once it is known to be ours
function rafting.getRaftDeck()
    local sessionId = rafting.sessionId or (rafting.currentSnapshot and rafting.currentSnapshot.Id)
    sessionId = sessionId and tostring(sessionId) or nil
    local cached, cachedModel = rafting.deckPart, rafting.raftModel
    if cached and cached.Parent and cachedModel and cachedModel.Parent then
        local owner = rafting.deckSessionOf(cached, cachedModel)
        if not (sessionId and owner and owner ~= sessionId) then
            return cached, cachedModel
        end
    end
    rafting.deckPart = nil
    rafting.raftModel = nil

    local candidates = {}
    if char then
        local cowDeck = char:FindFirstChild("CowRaftingDeck")
        if cowDeck and cowDeck:IsA("ObjectValue") and cowDeck.Value and cowDeck.Value:IsA("BasePart") then
            table.insert(candidates, cowDeck.Value)
        end
    end
    local fjordFolder = workspace:FindFirstChild("FjordRafting") or (workspace:FindFirstChild("CowWorld") and workspace.CowWorld:FindFirstChild("FjordRafting"))
    local folders = fjordFolder and { fjordFolder, workspace } or { workspace }
    for _, folder in ipairs(folders) do
        if sessionId then
            local model = folder:FindFirstChild("TeamRaft_" .. sessionId)
            local deck = model and model:FindFirstChild("Deck")
            if deck then table.insert(candidates, deck) end
        end
        for _, child in ipairs(folder:GetChildren()) do
            if child:IsA("Model") and (child.Name:sub(1, 9) == "TeamRaft_" or folder == fjordFolder) then
                local deck = child:FindFirstChild("Deck")
                if deck then table.insert(candidates, deck) end
            end
        end
    end

    local fallback
    for _, deck in ipairs(candidates) do
        if deck:IsA("BasePart") and deck.Parent then
            local owner = rafting.deckSessionOf(deck, deck.Parent)
            if sessionId and owner == sessionId then
                rafting.deckPart = deck
                rafting.raftModel = deck.Parent
                return deck, deck.Parent
            elseif not fallback and (not sessionId or not owner) then
                fallback = deck
            end
        end
    end
    -- Unverified match: usable this call, never cached, so the next call re-checks once the session id arrives
    if fallback then
        return fallback, fallback.Parent
    end
    return nil, nil
end

local FjordZones
local getFjordLevel
do
    local FjordContentConfig
    pcall(function()
        local cg = game:GetService("ReplicatedStorage"):FindFirstChild("CowGame")
        local shared = cg and cg:FindFirstChild("Shared")
        local fzMod = shared and shared:FindFirstChild("FjordZones")
        if fzMod and fzMod:IsA("ModuleScript") then
            FjordZones = require(fzMod)
        end
        local fccMod = shared and shared:FindFirstChild("FjordContentConfig")
        if fccMod and fccMod:IsA("ModuleScript") then
            FjordContentConfig = require(fccMod)
        end
    end)

    function getFjordLevel(posX)
        if FjordContentConfig and FjordContentConfig.Level then
            local lvl = FjordContentConfig.Level(posX)
            if lvl then return lvl end
        end
        if posX < 1350 then return 1
        elseif posX < 2650 then return 2
        elseif posX < 4100 then return 3
        else return 4 end
    end
end

local function getHarbourZ(posX)
    if FjordZones and FjordZones.RibbonAt then
        local cz = FjordZones.RibbonAt(posX)
        if cz then return cz end
    end
    return -37.81
end

local reachData = nil
local getReachData
local getReachIndex

local clearingSites = {}
rafting.clearingSites = clearingSites
rafting.allSites = {}
rafting.sitesById = {}
rafting.sitesInitialized = false
rafting.collectAllLootChests = true
rafting.lootedChestSites = {}
rafting.isLootingChest = false

local function placeCowAboveDeck(deck)
    if not deck or not root then return end
    stopCharacterVelocity()
    local deckTopY = (deck.Size and deck.Size.Y * 0.5) or 1.0
    root.CFrame = deck.CFrame * CFrame.new(0, deckTopY + 5.5, 0)
    if humanoid then
        humanoid:Move(Vector3.zero, false)
        humanoid:MoveTo(root.Position)
    end
end

local function isCowOnDeck(deck)
    if not deck or not root then return false end
    local cowRel = deck.CFrame:PointToObjectSpace(root.Position)
    local onDeckX = math.abs(cowRel.X) <= 5.8
    local onDeckZ = math.abs(cowRel.Z) <= 14.0
    local onDeckY = cowRel.Y >= -0.5 and cowRel.Y <= 8.5
    return onDeckX and onDeckZ and onDeckY
end
rafting.isCowOnDeck = isCowOnDeck

-- A cave can have several entrances. Use one that opens onto the channel the site's corridor arrives in,
-- and the widest of those: a 32-long raft fits a 120-wide door far more reliably than a 42-wide one.
function rafting.pickCaveEntrance(siteId, coves)
    local caveSub = string.gsub(siteId, "^Cave_", "")
    local corridor = rafting.siteCorridors and rafting.siteCorridors[siteId]
    local arrivalZ = nil
    if corridor then
        local lastReach = 0
        for reachIdx, chZ in pairs(corridor) do
            if reachIdx > lastReach then
                lastReach = reachIdx
                arrivalZ = chZ
            end
        end
    end

    local best, bestFacing, bestWidth = nil, false, -1
    for _, c in ipairs(coves) do
        local owner = c[6] == "Cave" and string.match(c[7], "^(.-)::")
        if owner == caveSub or (caveSub == "12" and owner == "Cubby06") then
            local facing = arrivalZ ~= nil and math.abs(c[2] - arrivalZ) <= 90
            if (facing and not bestFacing) or (facing == bestFacing and c[3] > bestWidth) then
                best, bestFacing, bestWidth = c, facing, c[3]
            end
        end
    end
    return best
end

function rafting.ensureDynamicSites()
    if rafting.sitesInitialized and #clearingSites > 0 then return end
    if not FjordZones then
        pcall(function()
            local cg = game:GetService("ReplicatedStorage"):FindFirstChild("CowGame")
            local shared = cg and cg:FindFirstChild("Shared")
            local fzMod = shared and shared:FindFirstChild("FjordZones")
            if fzMod and fzMod:IsA("ModuleScript") then
                FjordZones = require(fzMod)
            end
        end)
    end
    if not FjordZones or not FjordZones.Sites then return end

    local sitesList = {}
    local clearingsList = {}
    local byId = {}
    local coves = FjordZones.Coves or {}

    for _, s in ipairs(FjordZones.Sites) do
        local sid = s.Id
        local kind = s.Kind or "Clearing"
        local bank = s.BankSide or (if s.MaxZ < -37.81 then "North" else "South")
        local floorY = s.FloorY or 700.7

        local matchedCove = nil
        if kind == "Cave" then
            matchedCove = rafting.pickCaveEntrance(sid, coves)
        else
            local clearingSub = string.gsub(sid, "^Clearing_", "")
            for _, c in ipairs(coves) do
                if c[6] == kind and c[7] == clearingSub then
                    matchedCove = c
                    break
                end
            end
        end

        local coveX = matchedCove and matchedCove[1] or ((s.MinX + s.MaxX) * 0.5)
        local coveZ = matchedCove and matchedCove[2] or ((s.MinZ + s.MaxZ) * 0.5)
        local mouthZ = if bank == "North" then s.MaxZ else s.MinZ
        local mouthPos = Vector3.new(coveX, 700.5, mouthZ)
        local landPos = Vector3.new(coveX, floorY + 1.8, coveZ)

        if sid == "Cave_Cubby04" then
            bank = "North"
            coveX = 4503.58
            coveZ = -551.46
            mouthZ = -542.46
            mouthPos = Vector3.new(coveX, 700.5, mouthZ)
            landPos = Vector3.new(coveX, floorY + 1.8, coveZ)
        elseif sid == "Clearing_09" then
            bank = "South"
            coveX = 6014.58
            coveZ = -772.66
            mouthZ = -885.26
            mouthPos = Vector3.new(5920.0, 700.5, mouthZ)
            landPos = Vector3.new(coveX, floorY + 1.8, coveZ)
        elseif sid == "Cave_Cubby05" then
            bank = "South"
            coveX = 6348.58
            coveZ = -874.16
            mouthZ = -883.16
            mouthPos = Vector3.new(coveX, 700.5, mouthZ)
            landPos = Vector3.new(6444.58, floorY + 1.8, -551.46)
        end

        local siteData = {
            Id = sid,
            Kind = kind,
            Name = (if kind == "Clearing" then "Clearing " .. string.gsub(sid, "^Clearing_", "") else "Cave " .. string.gsub(sid, "^Cave_", "")) .. " (" .. bank .. ")",
            BankSide = bank,
            Mouth = mouthPos,
            MinX = s.MinX,
            MaxX = s.MaxX,
            MinZ = s.MinZ,
            MaxZ = s.MaxZ,
            FloorY = floorY,
            LandPos = landPos,
            ShoreZ = coveZ,
            MouthHalfWidth = matchedCove and (matchedCove[3] * 0.5) or nil,
            FjordLevel = getFjordLevel(coveX),
            Reach = (getReachIndex and getReachIndex(coveX)) or 1,
        }
        table.insert(sitesList, siteData)
        if kind == "Clearing" then
            table.insert(clearingsList, siteData)
        end
        byId[sid] = siteData
    end

    table.sort(sitesList, function(a, b) return a.MinX < b.MinX end)
    table.sort(clearingsList, function(a, b) return a.MinX < b.MinX end)
    for i, s in ipairs(clearingsList) do
        clearingSites[i] = s
    end
    rafting.clearingSites = clearingSites
    rafting.allSites = sitesList
    rafting.sitesById = byId
    rafting.sitesInitialized = true
    reachData = nil
    getReachData()
end

function rafting.getSiteChannelZ(site)
    if not site then return -37.81 end
    if FjordZones and FjordZones.Channels then
        local reach = getReachIndex(site.MinX)
        local bestZ = -37.81
        local minDiff = math.huge
        for _, ch in ipairs(FjordZones.Channels) do
            if ch[7] == reach then
                local diff = math.abs(ch[2] - site.ShoreZ)
                if diff < minDiff then
                    minDiff = diff
                    bestZ = ch[2]
                end
            end
        end
        return bestZ
    end
    return -37.81
end

function rafting.getClearingById(siteId)
    rafting.ensureDynamicSites()
    return rafting.sitesById[siteId]
end

function rafting.getNearbyClearing(posX, posZ)
    rafting.ensureDynamicSites()
    for _, site in ipairs(rafting.allSites) do
        if posX >= site.MinX and posX <= site.MaxX and posZ >= site.MinZ and posZ <= site.MaxZ then
            return site
        end
    end
    return nil
end

getReachData = function()
    if reachData then return reachData end
    reachData = {
        maxReach = 7,
        forkX = { 1844.58, 2844.58, 3294.58, 4294.58, 4744.58, 5844.58, 6594.58 },
        channelsByReach = {},
    }
    for r = 1, 7 do
        reachData.channelsByReach[r] = {}
    end
    if FjordZones and FjordZones.Channels then
        local maxR = 1
        for _, ch in ipairs(FjordZones.Channels) do
            local rIdx = ch[7] or 1
            if rIdx > maxR then maxR = rIdx end
            if not reachData.channelsByReach[rIdx] then
                reachData.channelsByReach[rIdx] = {}
            end
            table.insert(reachData.channelsByReach[rIdx], ch)
            -- Only straight channels define a fork: HalfLength on a diagonal runs along its sloped axis
            if math.abs(ch[4] or 0) < 0.001 then
                local endX = ch[1] + ch[5]
                if not reachData.forkX[rIdx] or endX > reachData.forkX[rIdx] then
                    reachData.forkX[rIdx] = endX
                end
            end
        end
        reachData.maxReach = maxR
    end
    return reachData
end

getReachIndex = function(posX)
    local rd = getReachData()
    for r = 1, rd.maxReach do
        if posX <= rd.forkX[r] then
            return r
        end
    end
    return rd.maxReach
end

-- @file 51-rafting-channels.lua
local getDownstreamChannelZ, zoneSites, siteZoneMap, siteCorridors
do
    local reachChannelZ = {
        [1] = { -37.81 },
        [2] = { -262.81, -37.81, 187.19 },
        [3] = { -487.81, -262.81, -37.81, 412.19 },
        [4] = { -712.81, -487.81, -37.81, 412.19, 637.19 },
        [5] = { -937.81, -487.81, -37.81, 187.19, 412.19, 862.19 },
        [6] = { -1162.81, -937.81, -487.81, -37.81, 412.19, 862.19, 1087.19 },
        [7] = { -1387.81, -937.81, -487.81, -37.81, 412.19, 862.19, 1312.19 },
    }

    function rafting.findChannel(reachIdx, nominalChZ)
        if not (FjordZones and FjordZones.Channels and nominalChZ) then return nil end
        local bestCh = nil
        local minDiff = 40
        for _, ch in ipairs(FjordZones.Channels) do
            if ch[7] == reachIdx then
                local diff = math.abs(ch[2] - nominalChZ)
                if diff < minDiff then
                    minDiff = diff
                    bestCh = ch
                end
            end
        end
        return bestCh
    end

    function rafting.getChannelCenterZ(reachIdx, nominalChZ, posX)
        if not nominalChZ then return -37.81 end
        local ch = rafting.findChannel(reachIdx, nominalChZ)
        if ch then
            local dirX = ch[3] or 1
            local dirZ = ch[4] or 0
            if math.abs(dirX) > 0.01 and math.abs(dirZ) > 0.001 and posX then
                return ch[2] + (dirZ / dirX) * (posX - ch[1])
            end
            return ch[2]
        end
        return nominalChZ
    end

    -- Centre line the raft should follow on a route. Differs from the geometric centre in two places:
    -- * Crossovers overlap the middle channel before they cross it, so hold the middle until the crossing.
    -- * Diagonals leave a fork from the same centre as the straight branch, so start on the branch's own
    --   side and ease back, putting the hull on the correct side of the divider before it begins.
    function rafting.getRouteCenterZ(reachIdx, nominalChZ, posX)
        local center = rafting.getChannelCenterZ(reachIdx, nominalChZ, posX)
        local ch = rafting.findChannel(reachIdx, nominalChZ)
        local dirZ = ch and ch[4] or 0
        if math.abs(dirZ) < 0.001 then return center end

        if type(ch[8]) == "string" then
            local middleZ = (FjordZones and FjordZones.CenterlineZ) or -37.81
            return if dirZ < 0 then math.min(center, middleZ) else math.max(center, middleZ)
        end

        local prevForkX = reachIdx > 1 and getReachData().forkX[reachIdx - 1]
        if prevForkX and posX then
            local past = posX - prevForkX
            if past >= -0.5 and past < 200 then
                local side = if dirZ < 0 then -25 else 25
                return center + side * (1 - math.max(past, 0) / 200)
            end
        end
        return center
    end

    -- Channel the raft is physically in. Uses the nearest route centre rather than FjordZones.ChannelAt,
    -- which returns the first overlapping rectangle and so picks the north branch at every fork.
    -- Returns axisX, axisZ, cross-channel offset, along-channel offset; a straight +X axis outside a channel.
    function rafting.channelFrame(posX, posZ)
        local chZ, reachIdx = rafting.getCurrentChannel(posX, posZ)
        local ch = rafting.findChannel(reachIdx, chZ)
        if ch then
            local dx = posX - ch[1]
            local dz = posZ - ch[2]
            local along = dx * ch[3] + dz * ch[4]
            local cross = -dx * ch[4] + dz * ch[3]
            if math.abs(along) <= ch[5] + 10 and math.abs(cross) <= ch[6] + 10 then
                return ch[3], ch[4], cross, along
            end
        end
        return 1, 0, nil, nil
    end

    function rafting.getCurrentChannel(posX, posZ)
        local reachIdx = getReachIndex(posX)
        local channels = reachChannelZ[reachIdx] or { -37.81 }
        local bestZ = channels[1]
        local minDiff = math.huge
        local z = posZ or -37.81
        local middleZ = (FjordZones and FjordZones.CenterlineZ) or -37.81
        for _, chZ in ipairs(channels) do
            -- A crossover overlaps the middle channel, so a raft inside the middle channel is in the middle channel
            local ch = rafting.findChannel(reachIdx, chZ)
            local isCrossover = ch and type(ch[8]) == "string"
            if not (isCrossover and math.abs(z - middleZ) <= 54.65) then
                local centerZ = rafting.getRouteCenterZ(reachIdx, chZ, posX)
                local diff = math.abs(centerZ - z)
                if diff < minDiff then
                    minDiff = diff
                    bestZ = chZ
                end
            end
        end
        return bestZ, reachIdx
    end

    local channelTransitions = {
        [1] = {
            [-37.81] = { -262.81, -37.81, 187.19 },
        },
        [2] = {
            [-262.81] = { -487.81 },
            [-37.81]  = { -262.81, -37.81 },
            [187.19]  = { 412.19 },
        },
        [3] = {
            [-487.81] = { -712.81, -487.81 },
            [-262.81] = { -712.81, -487.81 },
            [-37.81]  = { -37.81 },
            [412.19]  = { 412.19, 637.19 },
        },
        [4] = {
            [-712.81] = { -937.81 },
            [-487.81] = { -487.81 },
            [-37.81]  = { -37.81, 187.19 },
            [412.19]  = { 412.19 },
            [637.19]  = { 862.19 },
        },
        [5] = {
            [-937.81] = { -1162.81, -937.81 },
            [-487.81] = { -487.81 },
            [-37.81]  = { -37.81 },
            [187.19]  = { 412.19 },
            [412.19]  = { 412.19 },
            [862.19]  = { 862.19, 1087.19 },
        },
        [6] = {
            [-1162.81] = { -1387.81 },
            [-937.81]  = { -937.81 },
            [-487.81]  = { -487.81 },
            [-37.81]   = { -37.81 },
            [412.19]   = { 412.19 },
            [862.19]   = { 862.19 },
            [1087.19]  = { 1312.19 },
        },
    }

    local pipelineCorridors = {
        ["North"]    = { [1] = -37.81, [2] = -262.81, [3] = -487.81, [4] = -487.81, [5] = -487.81, [6] = -487.81, [7] = -487.81 },
        ["NorthFar"] = { [1] = -37.81, [2] = -262.81, [3] = -487.81, [4] = -712.81, [5] = -937.81, [6] = -937.81, [7] = -937.81 },
        ["South"]    = { [1] = -37.81, [2] = 187.19,  [3] = 412.19,  [4] = 412.19,  [5] = 412.19,  [6] = 412.19,  [7] = 412.19 },
        ["SouthFar"] = { [1] = -37.81, [2] = 187.19,  [3] = 412.19,  [4] = 637.19,  [5] = 862.19,  [6] = 1087.19,  [7] = 1312.19 },
        ["Center"]   = { [1] = -37.81, [2] = -37.81,  [3] = -37.81,  [4] = -37.81,  [5] = -37.81,  [6] = -37.81,   [7] = -37.81 },
    }

    function rafting.selectOptimalPipeline()
        local route = rafting.route or "Hybrid Dynamic Explorer"
        if route:find("Fast Sea") or route:find("Center") then
            return "Center"
        elseif route:find("Leftmost") then
            return "NorthFar"
        elseif route:find("North Channels") then
            return "North"
        elseif route:find("South Channels") then
            return "South"
        end

        local northCount = 0
        local southCount = 0
        local wantsFarNorth = false
        local wantsFarSouth = false

        local sitesToScan = rafting.allSites or clearingSites or {}
        for _, site in ipairs(sitesToScan) do
            if rafting.isSiteSelected(site) then
                local shoreZ = site.ShoreZ or (site.Mouth and site.Mouth.Z) or -37.81
                if shoreZ < -100 then
                    northCount = northCount + 1
                    if shoreZ < -700 then
                        wantsFarNorth = true
                    end
                elseif shoreZ > 50 then
                    southCount = southCount + 1
                    if shoreZ > 700 then
                        wantsFarSouth = true
                    end
                end
            end
        end

        if northCount >= southCount and northCount > 0 then
            return if wantsFarNorth then "NorthFar" else "North"
        elseif southCount > 0 then
            return if wantsFarSouth then "SouthFar" else "South"
        end

        return "North"
    end

    function getDownstreamChannelZ(reachIdx, curChZ, prefRoute)
        local rTrans = channelTransitions[reachIdx]
        if not rTrans then return curChZ end
        local validNext = nil
        local minDiff = 40
        for keyZ, list in pairs(rTrans) do
            local diff = math.abs(keyZ - curChZ)
            if diff < minDiff then
                minDiff = diff
                validNext = list
            end
        end
        if not validNext or #validNext == 0 then return curChZ end
        if #validNext == 1 then return validNext[1] end

        local pipeline = rafting.selectOptimalPipeline()
        local pCorr = pipelineCorridors[pipeline] or pipelineCorridors["North"]
        local nextReach = reachIdx + 1
        if pCorr and pCorr[nextReach] then
            local targetPZ = pCorr[nextReach]
            local bestPZ = validNext[1]
            local minPDiff = math.huge
            for _, z in ipairs(validNext) do
                local diff = math.abs(z - targetPZ)
                if diff < minPDiff then
                    minPDiff = diff
                    bestPZ = z
                end
            end
            return bestPZ
        end

        local r = prefRoute or rafting.route or ""
        if r:find("Leftmost") or r:find("North") or r:find("Left") then
            local minZ = math.huge
            for _, z in ipairs(validNext) do
                if z < minZ then minZ = z end
            end
            return minZ
        elseif r:find("South") or r:find("Right") then
            local maxZ = -math.huge
            for _, z in ipairs(validNext) do
                if z > maxZ then maxZ = z end
            end
            return maxZ
        else
            local bestNext = validNext[1]
            local closestDiff = math.huge
            for _, z in ipairs(validNext) do
                local diff = math.abs(z - curChZ)
                if diff < closestDiff then
                    closestDiff = diff
                    bestNext = z
                end
            end
            return bestNext
        end
    end

    local function getReachableChannelsInReach(curReach, curChZ, targetReach)
        local currentSet = { [curChZ] = true }
        if curReach >= targetReach then
            return currentSet
        end
        for r = curReach, targetReach - 1 do
            local nextSet = {}
            local rTransitions = channelTransitions[r]
            if rTransitions then
                for chZ in pairs(currentSet) do
                    local matchedTrans = nil
                    local minDiff = 40
                    for transKey, targets in pairs(rTransitions) do
                        local diff = math.abs(transKey - chZ)
                        if diff < minDiff then
                            minDiff = diff
                            matchedTrans = targets
                        end
                    end
                    if matchedTrans then
                        for _, nextZ in ipairs(matchedTrans) do
                            nextSet[nextZ] = true
                        end
                    end
                end
            end
            if not next(nextSet) then
                return currentSet
            end
            currentSet = nextSet
        end
        return currentSet
    end

    zoneSites = {
        [1] = { "Clearing_01", "Cave_Cubby02", "Cave_Cubby01", "Clearing_02" },
        [2] = { "Clearing_03", "Cave_Cubby03", "Clearing_04" },
        [3] = { "Clearing_05", "Clearing_07", "Clearing_06", "Cave_Cubby04", "Clearing_08" },
        [4] = { "Clearing_09", "Cave_11", "Clearing_10", "Cave_12", "Cave_Cubby05" },
    }

    siteZoneMap = {
        ["Clearing_01"] = 1, ["Cave_Cubby02"] = 1, ["Cave_Cubby01"] = 1, ["Clearing_02"] = 1,
        ["Clearing_03"] = 2, ["Cave_Cubby03"] = 2, ["Clearing_04"] = 2,
        ["Clearing_05"] = 3, ["Clearing_07"] = 3, ["Clearing_06"] = 3, ["Cave_Cubby04"] = 3, ["Clearing_08"] = 3,
        ["Clearing_09"] = 4, ["Cave_11"] = 4, ["Clearing_10"] = 4, ["Cave_12"] = 4, ["Cave_Cubby05"] = 4,
    }

    local siteReach = {
        ["Clearing_01"] = 1, ["Cave_Cubby02"] = 1, ["Clearing_02"] = 1, ["Cave_Cubby01"] = 1,
        ["Clearing_03"] = 3, ["Cave_Cubby03"] = 3, ["Clearing_04"] = 3,
        ["Clearing_05"] = 5, ["Clearing_06"] = 5, ["Cave_Cubby04"] = 5, ["Clearing_07"] = 5, ["Clearing_08"] = 5,
        ["Cave_11"] = 7, ["Clearing_09"] = 7, ["Clearing_10"] = 7, ["Cave_Cubby05"] = 7, ["Cave_12"] = 7,
    }

    siteCorridors = {
        -- Level 1 & 2 (Reach 1)
        ["Clearing_01"] = { [1] = -37.81 },
        ["Clearing_02"] = { [1] = -37.81 },
        ["Cave_Cubby01"] = { [1] = -37.81 },
        ["Cave_Cubby02"] = { [1] = -37.81 },

        -- Level 3 (Reach 3)
        ["Clearing_03"] = { [1] = -37.81, [2] = -262.81, [3] = -487.81 },
        ["Clearing_04"] = { [1] = -37.81, [2] = 187.19,  [3] = 412.19 },
        ["Cave_Cubby03"] = { [1] = -37.81, [2] = -37.81,  [3] = -37.81 },

        -- Level 4 Delta (Reach 5)
        ["Clearing_05"] = { [1] = -37.81, [2] = -262.81, [3] = -487.81, [4] = -712.81, [5] = -937.81 },
        ["Clearing_06"] = { [1] = -37.81, [2] = -262.81, [3] = -487.81, [4] = -487.81, [5] = -487.81 },
        ["Cave_Cubby04"] = { [1] = -37.81, [2] = -262.81, [3] = -487.81, [4] = -487.81, [5] = -487.81 },
        -- Clearing 07 opens onto the 862 channel (its MaxZ is that channel's north wall), not the 412 channel
        ["Clearing_07"] = { [1] = -37.81, [2] = 187.19,  [3] = 412.19,  [4] = 637.19,  [5] = 862.19 },
        ["Clearing_08"] = { [1] = -37.81, [2] = 187.19,  [3] = 412.19,  [4] = 637.19,  [5] = 862.19 },

        -- Level 4 Terminus (Reach 7)
        ["Cave_Cubby05"]      = { [1] = -37.81, [2] = -262.81, [3] = -487.81, [4] = -712.81, [5] = -937.81, [6] = -937.81,  [7] = -937.81 },
        ["Clearing_09"]       = { [1] = -37.81, [2] = -262.81, [3] = -487.81, [4] = -712.81, [5] = -937.81, [6] = -937.81,  [7] = -937.81 },
        -- Clearing 10 opens onto the centre channel (its MaxZ is that channel's north wall), not the -487 channel
        ["Clearing_10"]       = { [1] = -37.81, [2] = -37.81,  [3] = -37.81,  [4] = -37.81,  [5] = -37.81,  [6] = -37.81,   [7] = -37.81 },
        ["Cave_11"]           = { [1] = -37.81, [2] = 187.19,  [3] = 412.19,  [4] = 412.19,  [5] = 412.19,  [6] = 412.19,   [7] = 412.19 },
        ["Cave_12"]           = { [1] = -37.81, [2] = 187.19,  [3] = 412.19,  [4] = 637.19,  [5] = 862.19,  [6] = 1087.19,  [7] = 1312.19 },
    }
    rafting.siteCorridors = siteCorridors

    function rafting.isSiteReachable(site, posX, currentZ)
        if not site then return false end
        local maxX = site.MaxX or site.MinX
        if posX > (maxX + 25) then
            return false
        end
        if currentZ == nil then
            return true
        end

        local mouthX = site.Mouth and site.Mouth.X or ((site.MinX + site.MaxX) * 0.5)
        local shoreZ = site.ShoreZ or ((site.MinZ + site.MaxZ) * 0.5)

        -- If already inside cove or close proximity to mouth, reachable
        if posX >= (mouthX - 100) and posX <= (maxX + 25) then
            if math.abs(currentZ - shoreZ) <= 150 then
                return true
            end
        end

        -- Branches overlap for the first stretch past a fork, so the raft can be in several channels at once.
        -- The site is reachable if any of them leads to it.
        local curChZ, curReach = rafting.getCurrentChannel(posX, currentZ)
        if rafting.channelLeadsToSite(curChZ, curReach, site, mouthX) then
            return true
        end
        if FjordZones and FjordZones.Channels then
            for _, ch in ipairs(FjordZones.Channels) do
                if not ch[8] then
                    local dx, dz = posX - ch[1], currentZ - ch[2]
                    if math.abs(dx * ch[3] + dz * ch[4]) <= ch[5] and math.abs(-dx * ch[4] + dz * ch[3]) <= ch[6]
                        and rafting.channelLeadsToSite(ch[2], ch[7], site, mouthX) then
                        return true
                    end
                end
            end
        end
        return false
    end

    function rafting.channelLeadsToSite(curChZ, curReach, site, mouthX)
        local sReach = siteReach[site.Id] or getReachIndex(mouthX)

        if curReach > sReach then
            return false
        end

        local corridors = siteCorridors[site.Id]
        local siteTargetChZ = corridors and corridors[sReach]

        if curReach == sReach then
            if siteTargetChZ and math.abs(curChZ - siteTargetChZ) > 40 then
                if site.Id == "Cave_12" and (math.abs(curChZ - 862.19) <= 40 or math.abs(curChZ - 1312.19) <= 40) then
                    return true
                end
                return false
            end
            return true
        else
            local reachableSet = getReachableChannelsInReach(curReach, curChZ, sReach)
            if siteTargetChZ then
                if reachableSet[siteTargetChZ] then
                    return true
                end
                if site.Id == "Cave_12" and (reachableSet[862.19] or reachableSet[1312.19]) then
                    return true
                end
                return false
            end
            return true
        end
    end

    local function getEndCaveSite(currentZ)
        rafting.ensureDynamicSites()
        local z = currentZ or -37.81
        local bestCave = nil
        local minDiff = math.huge
        if rafting.allSites then
            for _, s in ipairs(rafting.allSites) do
                if s.Kind == "Cave" and (s.MaxX or s.MinX) >= 5800 then
                    local diff = math.abs((s.ShoreZ or -37.81) - z)
                    if diff < minDiff then
                        minDiff = diff
                        bestCave = s
                    end
                end
            end
        end
        return bestCave or rafting.sitesById["Cave_Cubby05"]
    end

    local leftmostSites = {
        ["Clearing_01"] = true,
        ["Cave_Cubby01"] = true,
        ["Clearing_03"] = true,
        ["Clearing_05"] = true,
        ["Cave_Cubby05"] = true,
    }

    local northPresetSites = {
        ["Clearing_01"] = true,
        ["Cave_Cubby01"] = true,
        ["Clearing_03"] = true,
        ["Cave_Cubby04"] = true,
        ["Clearing_05"] = true,
        ["Cave_Cubby05"] = true,
    }

    local southPresetSites = {
        ["Cave_Cubby02"] = true,
        ["Clearing_02"] = true,
        ["Cave_Cubby03"] = true,
        ["Clearing_04"] = true,
        ["Clearing_07"] = true,
        ["Clearing_08"] = true,
        ["Cave_11"] = true,
        ["Cave_12"] = true,
    }

    function rafting.isSiteSelected(site)
        if not site then return false end
        if rafting.goingHome then return true end -- any shore will do
        if rafting.voyage and rafting.voyage.sites then return rafting.voyage.sites[site.Id] == true end
        local route = rafting.route or "Hybrid Dynamic Explorer"
        if string.find(route, "Fast Sea Run", 1, true) then
            return false
        end
        if string.find(route, "Leftmost", 1, true) then
            return leftmostSites[site.Id] == true
        end
        if string.find(route, "North Channels", 1, true) then
            return northPresetSites[site.Id] == true
        end
        if string.find(route, "South Channels", 1, true) then
            return southPresetSites[site.Id] == true
        end
        if string.find(route, "Clearing & Chest Explorer", 1, true) or rafting.selectAllClearings then
            return site.Kind == "Clearing"
        end
        if rafting.selectAllSites then
            return true
        end
        if rafting.selectedClearings then
            return rafting.selectedClearings[site.Id] == true
        end
        return false
    end

    -- Logs each change of steering target, with the selected sites already marked visited, so a skipped dock
    -- shows whether it was never chosen, marked visited early, or dropped mid-approach.
    function rafting.logTargetChange(site, posX, posZ)
        local siteId = site and site.Id or "none"
        if siteId == rafting.lastTargetId then return end
        rafting.lastTargetId = siteId
        local visited = {}
        for id in pairs(rafting.visitedSites or {}) do
            local s = rafting.sitesById and rafting.sitesById[id]
            if s and rafting.isSiteSelected(s) then table.insert(visited, id) end
        end
        table.sort(visited)
        rafting.telemetryEvent("RaftTarget", {
            Site = siteId,
            X = math.floor(posX + 0.5),
            Z = math.floor(posZ + 0.5),
            Visited = table.concat(visited, " "),
            Abandoned = rafting.abandonedSiteId,
        })
    end

    function rafting.getNextTargetClearing(posX, currentZ)
        rafting.ensureDynamicSites()
        local route = rafting.route or "Hybrid Dynamic Explorer"
        if string.find(route, "Fast Sea Run", 1, true) then
            rafting.isSelfCorrecting = false
            return nil
        end

        local bestSite = nil
        local bestCost = math.huge

        local pipeline = rafting.selectOptimalPipeline()
        local pCorr = pipelineCorridors[pipeline] or pipelineCorridors["North"]

        local sitesToScan = rafting.allSites or clearingSites
        for _, site in ipairs(sitesToScan) do
            local isCandidate = rafting.isSiteSelected(site)

            if isCandidate and not rafting.visitedSites[site.Id] then
                if posX <= (site.MaxX or site.MinX) + 25 then
                    local sReach = siteReach[site.Id] or getReachIndex(site.MinX)
                    local expectedChZ = pCorr[sReach] or -37.81
                    local corridors = siteCorridors[site.Id]
                    local siteTargetChZ = (corridors and corridors[sReach]) or expectedChZ

                    -- Dynamic reachability: site must be physically accessible downstream from current position
                    if currentZ == nil or rafting.isSiteReachable(site, posX, currentZ) then
                        local mouthX = site.Mouth and site.Mouth.X or site.MinX
                        local dx = math.max(0, mouthX - posX)
                        local dz = math.abs((site.ShoreZ or -37.81) - (currentZ or -37.81))
                        -- Prefer sites aligned with active pipeline, but reachable sites are always valid (autocorrect for weather)
                        local pipelinePenalty = (math.abs(siteTargetChZ - expectedChZ) <= 50) and 0 or 250
                        local cost = dx + dz * 0.4 + pipelinePenalty
                        if cost < bestCost then
                            bestCost = cost
                            bestSite = site
                        end
                    end
                else
                    rafting.visitedSites[site.Id] = true
                end
            end
        end

        if bestSite then
            rafting.isSelfCorrecting = false
            return bestSite
        end

        -- End Cave fallback ONLY if route explicitly specifies caves OR site was selected by user
        local routeWantsCaves = string.find(route, "Leftmost", 1, true) or string.find(route, "North Channels", 1, true)
        local cubby05 = rafting.sitesById["Cave_Cubby05"]
        local userSelectedCubby05 = cubby05 and rafting.isSiteSelected(cubby05)
        if (routeWantsCaves or userSelectedCubby05) and cubby05 and not rafting.visitedSites[cubby05.Id] and posX <= (cubby05.MaxX or cubby05.MinX) + 25 and rafting.isSiteReachable(cubby05, posX, currentZ) then
            rafting.isSelfCorrecting = false
            return cubby05
        end

        local routeWantsSouthCaves = string.find(route, "South Channels", 1, true)
        local southCave = rafting.sitesById["Cave_12"] or rafting.sitesById["Cave_11"]
        local userSelectedSouthCave = southCave and rafting.isSiteSelected(southCave)
        if (routeWantsSouthCaves or userSelectedSouthCave) and southCave and not rafting.visitedSites[southCave.Id] and posX <= (southCave.MaxX or southCave.MinX) + 25 and rafting.isSiteReachable(southCave, posX, currentZ) then
            rafting.isSelfCorrecting = false
            return southCave
        end

        -- Opportunistic Self-Correction Fallback:
        -- Only run when no specific sites are selected (e.g. general exploration or selectAllSites/selectAllClearings)
        local hasSpecificSelections = rafting.selectedClearings and next(rafting.selectedClearings) ~= nil and not (rafting.selectAllSites or rafting.selectAllClearings)
        if not hasSpecificSelections and rafting.allSites then
            local bestFallback = nil
            local bestFallbackCost = math.huge
            for _, site in ipairs(rafting.allSites) do
                if not rafting.visitedSites[site.Id] and posX <= (site.MaxX or site.MinX) + 25 then
                    if rafting.isSiteReachable(site, posX, currentZ) then
                        local mouthX = site.Mouth and site.Mouth.X or site.MinX
                        local dx = math.max(0, mouthX - posX)
                        local dz = math.abs((site.ShoreZ or -37.81) - (currentZ or -37.81))
                        local cost = dz * 1.5 + dx
                        if cost < bestFallbackCost then
                            bestFallbackCost = cost
                            bestFallback = site
                        end
                    end
                end
            end
            if bestFallback then
                rafting.isSelfCorrecting = true
                return bestFallback
            end
        end

        rafting.isSelfCorrecting = false

        if rafting.selectAllSites then
            local ec = getEndCaveSite(currentZ)
            if ec and rafting.isSiteReachable(ec, posX, currentZ) then return ec end
        end
        if rafting.selectedClearings then
            for sId, active in pairs(rafting.selectedClearings) do
                if active and (string.sub(sId, 1, 4) == "Cave") then
                    local ec = getEndCaveSite(currentZ)
                    if ec and rafting.isSiteReachable(ec, posX, currentZ) then return ec end
                end
            end
        end

        -- When clearings only selected and all passed downriver, return nil (steer straight to sea)
        return nil
    end
end

do
    local function parseSiteId(opt)
        if not opt or type(opt) ~= "string" then return nil end
        local cubbyNum = string.match(opt, "Cubby%s*(%d+)")
        if cubbyNum then
            return string.format("Cave_Cubby%02d", tonumber(cubbyNum))
        end
        local clearingNum = string.match(opt, "Clearing%s*(%d+)")
        if clearingNum then
            return string.format("Clearing_%02d", tonumber(clearingNum))
        end
        local caveNum = string.match(opt, "Cave%s*(%d+)")
        if caveNum then
            return string.format("Cave_%s", caveNum)
        end
        return nil
    end

    local zone1Sites = { ["Clearing_01"] = true, ["Cave_Cubby01"] = true, ["Cave_Cubby02"] = true, ["Clearing_02"] = true }
    local zone2Sites = { ["Clearing_03"] = true, ["Cave_Cubby03"] = true, ["Clearing_04"] = true }
    local zone3Sites = { ["Clearing_05"] = true, ["Cave_Cubby04"] = true, ["Clearing_06"] = true, ["Clearing_07"] = true, ["Clearing_08"] = true }
    local zone4Sites = { ["Cave_Cubby05"] = true, ["Clearing_09"] = true, ["Clearing_10"] = true, ["Cave_11"] = true, ["Cave_12"] = true }

    function rafting.getSiteZone(siteOrId)
        local sid = type(siteOrId) == "table" and siteOrId.Id or siteOrId
        if not sid then return 1 end
        if zone1Sites[sid] then return 1 end
        if zone2Sites[sid] then return 2 end
        if zone3Sites[sid] then return 3 end
        if zone4Sites[sid] then return 4 end

        -- Fallback by X coordinate
        local x = type(siteOrId) == "table" and ((siteOrId.MinX + siteOrId.MaxX) * 0.5) or 0
        if x > 0 then
            if x < 2000 then return 1
            elseif x < 3600 then return 2
            elseif x < 5400 then return 3
            else return 4 end
        end
        return 1
    end

    function rafting.updateZoneSites(zoneIdx, options)
        rafting.ensureDynamicSites()
        if not rafting.selectedByZone then
            rafting.selectedByZone = { [1] = {}, [2] = {}, [3] = {}, [4] = {} }
        end
        local zoneSet = {}
        if type(options) == "table" then
            for k, v in pairs(options) do
                local optStr = type(k) == "number" and v or k
                local sid = parseSiteId(optStr)
                if sid then
                    zoneSet[sid] = true
                end
            end
        elseif type(options) == "string" then
            local sid = parseSiteId(options)
            if sid then
                zoneSet[sid] = true
            end
        end

        rafting.selectedByZone[zoneIdx] = zoneSet

        local combined = {}
        for z = 1, 4 do
            local zMap = rafting.selectedByZone[z]
            if zMap then
                for sid, active in pairs(zMap) do
                    if active then combined[sid] = true end
                end
            end
        end
        rafting.selectedClearings = combined
        rafting.selectAllSites = false
        rafting.selectAllClearings = false
        rafting.updateCards()
    end

    function rafting.updateTargetClearings(options)
        rafting.ensureDynamicSites()
        local selected = {}
        local selectAllSites = false
        local selectAllClearings = false
        local hasSpecific = false

        local function parseOption(opt)
            if not opt or type(opt) ~= "string" then return end
            if string.find(opt, "All Sites", 1, true) then
                selectAllSites = true
                return
            end
            if opt == "All Clearings" or string.find(opt, "All Clearings", 1, true) then
                selectAllClearings = true
                return
            end
            local sid = parseSiteId(opt)
            if sid then
                selected[sid] = true
                hasSpecific = true
            end
        end

        if type(options) == "table" then
            for k, v in pairs(options) do
                if type(k) == "number" and type(v) == "string" then
                    parseOption(v)
                elseif type(k) == "string" and v == true then
                    parseOption(k)
                end
            end
        elseif type(options) == "string" then
            parseOption(options)
        end

        if hasSpecific then
            selectAllSites = false
            selectAllClearings = false
        elseif selectAllSites and rafting.allSites then
            for _, s in ipairs(rafting.allSites) do
                selected[s.Id] = true
            end
        elseif selectAllClearings and rafting.allSites then
            for _, s in ipairs(rafting.allSites) do
                if s.Kind == "Clearing" then
                    selected[s.Id] = true
                end
            end
        end

        rafting.selectAllSites = selectAllSites
        rafting.selectAllClearings = selectAllClearings
        rafting.selectedClearings = selected
        rafting.updateCards()
    end
end

do
    local whiskerRayParams = RaycastParams.new()
    whiskerRayParams.FilterType = Enum.RaycastFilterType.Exclude
    whiskerRayParams.IgnoreWater = true

    function rafting.getWhiskerClearances(deck)
        local now = os.clock()
        if (now - (rafting.lastSensorAt or 0)) < 0.08 and rafting.whiskerClearances and next(rafting.whiskerClearances) then
            return rafting.whiskerClearances
        end
        rafting.lastSensorAt = now

        local filterList = {}
        if char then table.insert(filterList, char) end
        if rafting.raftModel then table.insert(filterList, rafting.raftModel) end
        if deck then table.insert(filterList, deck) end
        whiskerRayParams.FilterDescendantsInstances = filterList

        -- Origins placed on perimeter: bow center at Z = -14.0, bow shoulders at X = +/- 5.0, Z = -12.0
        local bowCenterOrigin  = deck.CFrame:PointToWorldSpace(Vector3.new(0, 2.5, -14.0))
        local bowLeftOrigin    = deck.CFrame:PointToWorldSpace(Vector3.new(-5.0, 2.5, -12.0))
        local bowRightOrigin   = deck.CFrame:PointToWorldSpace(Vector3.new(5.0, 2.5, -12.0))
        local midLeftOrigin    = deck.CFrame:PointToWorldSpace(Vector3.new(-6.0, 2.5, 0.0))
        local midRightOrigin   = deck.CFrame:PointToWorldSpace(Vector3.new(6.0, 2.5, 0.0))
        local sternLeftOrigin  = deck.CFrame:PointToWorldSpace(Vector3.new(-6.0, 2.5, 12.0))
        local sternRightOrigin = deck.CFrame:PointToWorldSpace(Vector3.new(6.0, 2.5, 12.0))

        -- Extended phased raycast shield to sense rock facades and divider islands far in advance
        local whiskers = {
            Forward        = { origin = bowCenterOrigin,  dir = Vector3.new(0, 0, -1), range = 110 },
            ForwardLeft    = { origin = bowLeftOrigin,    dir = Vector3.new(-0.2588, 0, -0.9659), range = 95 },
            ForwardRight   = { origin = bowRightOrigin,   dir = Vector3.new(0.2588, 0, -0.9659), range = 95 },
            LeftOblique    = { origin = bowLeftOrigin,    dir = Vector3.new(-0.5736, 0, -0.8192), range = 75 },
            RightOblique   = { origin = bowRightOrigin,   dir = Vector3.new(0.5736, 0, -0.8192), range = 75 },
            LeftLateral    = { origin = midLeftOrigin,    dir = Vector3.new(-1, 0, 0), range = 45 },
            RightLateral   = { origin = midRightOrigin,   dir = Vector3.new(1, 0, 0), range = 45 },
            LeftStern      = { origin = sternLeftOrigin,  dir = Vector3.new(-1, 0, 0), range = 40 },
            RightStern     = { origin = sternRightOrigin, dir = Vector3.new(1, 0, 0), range = 40 },
        }

        local distances = {}
        for name, w in pairs(whiskers) do
            local worldDir = deck.CFrame:VectorToWorldSpace(w.dir)
            local result = workspace:Raycast(w.origin, worldDir * w.range, whiskerRayParams)
            local isSolid = false
            if result and result.Instance then
                if result.Instance:IsA("Terrain") then
                    isSolid = (result.Material ~= Enum.Material.Water)
                elseif result.Instance.CanCollide then
                    isSolid = true
                end
            end
            if isSolid then
                distances[name] = (result.Position - w.origin).Magnitude
            else
                distances[name] = w.range
            end
        end

        -- Mathematical Canal Boundary Enclosure (Harbour: Dock to Delta Entrance)
        if deck and FjordZones and FjordZones.RibbonAt then
            local posX = deck.Position.X
            local posZ = deck.Position.Z
            if posX <= 1094.58 then
                local cz, hw = FjordZones.RibbonAt(posX)
                if cz and hw then
                    local distToNorthBank = math.max(0, posZ - (cz - hw))
                    local distToSouthBank = math.max(0, (cz + hw) - posZ)
                    distances.LeftLateral = math.min(distances.LeftLateral, distToNorthBank)
                    distances.LeftOblique = math.min(distances.LeftOblique, distToNorthBank * 1.25)
                    distances.LeftStern = math.min(distances.LeftStern, distToNorthBank)
                    distances.RightLateral = math.min(distances.RightLateral, distToSouthBank)
                    distances.RightOblique = math.min(distances.RightOblique, distToSouthBank * 1.25)
                    distances.RightStern = math.min(distances.RightStern, distToSouthBank)
                end
            end
        end

        rafting.whiskerClearances = distances
        return distances
    end
end

function rafting.getTargetZ(posX, currentZ, clearances)
    -- In Harbour canal (Dock at -241 to Reach 1 Canyon entrance at 200), follow official canal ribbon
    if posX <= 200 then
        return getHarbourZ(posX)
    end
    local riverZ = rafting.getRiverTargetZ(posX, currentZ, clearances)
    -- Ease from the ribbon onto the river route so the hand-over is not a step in the steering target
    if posX < 400 then
        local rawT = (posX - 200) / 200
        local t = (1 - math.cos(rawT * math.pi)) * 0.5
        local harbourZ = getHarbourZ(posX)
        return harbourZ + t * (riverZ - harbourZ)
    end
    return riverZ
end

function rafting.getRiverTargetZ(posX, currentZ, clearances)
    -- If currently inside or departing a visited clearing cove, steer back towards the reach channel
    local departSiteId = rafting.currentDockSite or rafting.lastDepartSite
    local departSite = departSiteId and (rafting.sitesById[departSiteId] or rafting.getClearingById(departSiteId))
    if departSite then
        local isDeparting = (os.clock() - (rafting.lastCastOffTime or 0)) < 6.0
        local insideCoveBounds = posX >= (departSite.MinX - 60) and posX <= (departSite.MaxX + 40)
        local rd = getReachData()
        local reachIdx = getReachIndex(posX)
        local forkX = rd and rd.forkX and rd.forkX[reachIdx]
        local nearUpcomingFork = forkX and (posX >= (forkX - 100))
        if (isDeparting or insideCoveBounds) and not nearUpcomingFork then
            return rafting.getSiteChannelZ(departSite)
        end
    end

    -- Find next upcoming selected, unvisited, and reachable clearing
    local targetSite = rafting.getNextTargetClearing(posX, currentZ)
    local rd = getReachData()
    local reachIdx = getReachIndex(posX)
    local r = rafting.route or "Hybrid Dynamic Explorer"

    if not targetSite then
        local curChZ, rIdx = rafting.getCurrentChannel(posX, currentZ)
        local curCenterZ = rafting.getRouteCenterZ(rIdx, curChZ, posX)
        local forkX = rd.forkX[rIdx]
        local forkLead = 320.0
        if forkX and posX >= (forkX - forkLead) and posX <= forkX then
            local nextReach = math.min(rIdx + 1, rd.maxReach)
            local nextChZ = getDownstreamChannelZ(rIdx, curChZ, r)
            local targetThroatZ = rafting.getRouteCenterZ(nextReach, nextChZ, forkX)
            local rawT = math.clamp((posX - (forkX - forkLead)) / forkLead, 0, 1)
            local t = (1 - math.cos(rawT * math.pi)) * 0.5
            return curCenterZ + t * (targetThroatZ - curCenterZ)
        end
        return curCenterZ
    end

    local minX = targetSite.MinX
    local maxX = targetSite.MaxX
    local mouthX = targetSite.Mouth and targetSite.Mouth.X or ((minX + maxX) * 0.5)
    local mouthZ = targetSite.Mouth and targetSite.Mouth.Z or (targetSite.ShoreZ or -37.81)
    local shoreZ = targetSite.ShoreZ or mouthZ

    local corridors = siteCorridors[targetSite.Id]
    local nominalChZ = (corridors and corridors[reachIdx]) or rafting.getSiteChannelZ(targetSite)
    local currentChZ = rafting.getRouteCenterZ(reachIdx, nominalChZ, posX)

    -- Physical channel clamp: prevent commanding cross-canyon Z if raft is in a different branch.
    -- Suppressed during fork transitions (320 studs before fork and 150 studs after fork).
    local physicalChZ = rafting.getCurrentChannel(posX, currentZ)
    local forkX = rd.forkX[reachIdx]
    local nearFork = (forkX and posX >= (forkX - 320)) or (reachIdx > 1 and posX <= ((rd.forkX[reachIdx - 1] or 0) + 150))
    if not nearFork and math.abs(physicalChZ - nominalChZ) > 40 then
        currentChZ = rafting.getRouteCenterZ(reachIdx, physicalChZ, posX)
        nominalChZ = physicalChZ
    end

    -- Bank-Side Channel Lane Biasing: Pre-align raft with target site's bank side (North/South lane)
    local bankLaneOffset = if targetSite.BankSide == "North" then -10.0 else 10.0
    -- Fade the lane in and out around forks so entering or leaving a fork zone is not a 10-stud step
    local laneWeight = 0
    if not nearFork and math.abs(physicalChZ - nominalChZ) <= 40 then
        laneWeight = 1
        if forkX then
            laneWeight = math.min(laneWeight, math.clamp((forkX - 320 - posX) / 100, 0, 1))
        end
        if reachIdx > 1 and rd.forkX[reachIdx - 1] then
            laneWeight = math.min(laneWeight, math.clamp((posX - (rd.forkX[reachIdx - 1] + 150)) / 100, 0, 1))
        end
    end
    local channelBaselineZ = currentChZ + bankLaneOffset * laneWeight

    -- Pre-Fork Spline Guidance: smooth continuous S-curve into the next reach channel (320 studs lead)
    local forkLead = 320.0
    if forkX and posX >= (forkX - forkLead) and posX <= forkX then
        local nextReach = math.min(reachIdx + 1, rd.maxReach)
        local nextNominalZ = (corridors and corridors[nextReach]) or getDownstreamChannelZ(reachIdx, nominalChZ, r)
        local targetThroatZ = rafting.getRouteCenterZ(nextReach, nextNominalZ, forkX)
        local rawT = math.clamp((posX - (forkX - forkLead)) / forkLead, 0, 1)
        local t = (1 - math.cos(rawT * math.pi)) * 0.5
        channelBaselineZ = currentChZ + t * (targetThroatZ - currentChZ)
    end

    -- Two-Stage Cove Approach:
    if targetSite.Id == "Clearing_09" then
        local fork6X = 5844.58
        -- Before Fork 6 in Reach 6: stay safely inside Channel 2, bias smoothly towards South lane (-925.0)
        if posX >= (fork6X - 250.0) and posX < fork6X then
            local rawT = math.clamp((posX - (fork6X - 250.0)) / 250.0, 0, 1)
            local t = (1 - math.cos(rawT * math.pi)) * 0.5
            return currentChZ + t * (-925.0 - currentChZ)
        end
        -- Past Fork 6 into Clearing 09: smoothly track through mouth opening directly to interior landing dock
        if posX >= fork6X and posX <= (maxX + 25) then
            local leadIn = math.max(1.0, (maxX + 25) - fork6X)
            local rawT = math.clamp((posX - fork6X) / leadIn, 0, 1)
            local t = (1 - math.cos(rawT * math.pi)) * 0.5
            return -925.0 + t * (shoreZ - (-925.0))
        end
    else
        local approachLead = 360.0
        local targetLeadZ = mouthZ
        if targetSite.Kind == "Cave" then
            -- Blend mouth with interior for cubbies so trajectory angles directly into throat
            targetLeadZ = mouthZ * 0.7 + shoreZ * 0.3
        end
        -- Stage 1 (Approaching mouth from river): align with mouth opening in river bank.
        -- A mouth just past a fork must wait for the fork, or the blend cuts the corner into the divider.
        local approachStartX = mouthX - approachLead
        local mouthReach = getReachIndex(mouthX)
        local mouthPrevForkX = mouthReach > 1 and rd.forkX[mouthReach - 1]
        if mouthPrevForkX and mouthPrevForkX > approachStartX and mouthPrevForkX < mouthX then
            approachStartX = mouthPrevForkX
        end
        if posX >= approachStartX and posX < mouthX then
            local rawT = math.clamp((posX - approachStartX) / (mouthX - approachStartX), 0, 1)
            local t = (1 - math.cos(rawT * math.pi)) * 0.5
            local approachZ = channelBaselineZ + t * (targetLeadZ - channelBaselineZ)
            -- Until the whole hull is past the start of the opening, keep it clear of the facade beside it:
            -- 6 studs of panel thickness + 7 of half-beam. The stern needs 16 more studs (half-length).
            local openingStartX = mouthX - (targetSite.MouthHalfWidth or 0) + 16
            local laneCh = rafting.findChannel(reachIdx, nominalChZ)
            if laneCh and posX < openingStartX then
                local clearHalfWidth = (laneCh[6] - 13) / math.max(laneCh[3], 0.1)
                approachZ = math.clamp(approachZ, currentChZ - clearHalfWidth, currentChZ + clearHalfWidth)
            end
            return approachZ
        end
        -- Stage 2 (Passing through mouth into interior): steer from mouth to landing dock
        if posX >= mouthX and posX <= (maxX + 25) then
            local leadIn = math.max(1.0, (maxX + 25) - mouthX)
            local rawT = math.clamp((posX - mouthX) / leadIn, 0, 1)
            local t = (1 - math.cos(rawT * math.pi)) * 0.5
            return targetLeadZ + t * (shoreZ - targetLeadZ)
        end
    end

    return channelBaselineZ
end

-- @file 52-rafting-boarding.lua
local naturalWalkTo
do
    local function walkToPosition(targetPos, timeout, stopDistance)
        if not humanoid or not root then return false end
        timeout = timeout or 3.5
        stopDistance = stopDistance or 3.5
        humanoid.WalkSpeed = 24
        humanoid.AutoRotate = true
        if root then pcall(function() root.Anchored = false end) end
        humanoid:MoveTo(targetPos)

        local start = os.clock()
        local lastPos = root.Position
        local lastMoveTime = os.clock()

        while (os.clock() - start) < timeout do
            if not root or not humanoid then return false end
            local d = (Vector3.new(root.Position.X, 0, root.Position.Z) - Vector3.new(targetPos.X, 0, targetPos.Z)).Magnitude
            if d <= stopDistance then
                humanoid:Move(Vector3.zero, false)
                return true
            end
            if (root.Position - lastPos).Magnitude > 0.5 then
                lastPos = root.Position
                lastMoveTime = os.clock()
            elseif (os.clock() - lastMoveTime) > 1.2 then
                break
            end
            task.wait(0.1)
        end
        return false
    end

    function naturalWalkTo(targetWorldPos, timeout, stopDistance)
        if not humanoid or not root then return false end
        timeout = timeout or 8.0
        stopDistance = stopDistance or 3.5

        -- ComputeAsync has no timeout of its own and the caller holds the loot lock, so wait for it 2.5 s at most
        -- and walk straight there otherwise
        local path = nil
        if PathfindingService then
            local candidate, computed = nil, false
            local fromPos = root.Position
            task.spawn(function()
                pcall(function()
                    candidate = PathfindingService:CreatePath({
                        AgentRadius = 3.0,
                        AgentHeight = 5.0,
                        AgentCanJump = true,
                        WaypointSpacing = 4.0,
                        Costs = { Water = math.huge }
                    })
                    candidate:ComputeAsync(fromPos, targetWorldPos)
                end)
                computed = true
            end)
            local computeStart = os.clock()
            while not computed and (os.clock() - computeStart) < 2.5 do task.wait(0.05) end
            if computed then path = candidate end
        end

        if path and path.Status == Enum.PathStatus.Success then
            local waypoints = path:GetWaypoints()
            -- Each waypoint may take 2 s, so bound the whole walk as well
            local walkDeadline = os.clock() + timeout + (root.Position - targetWorldPos).Magnitude / 12
            for _, wp in ipairs(waypoints) do
                if not root or not humanoid then return false end
                if os.clock() > walkDeadline then break end
                if wp.Action == Enum.PathWaypointAction.Jump then
                    humanoid.Jump = true
                end
                humanoid.WalkSpeed = 24
                humanoid.AutoRotate = true
                if root then pcall(function() root.Anchored = false end) end
                humanoid:MoveTo(wp.Position)

                local wpStart = os.clock()
                local lastP = root.Position
                local lastMoveT = os.clock()
                while os.clock() - wpStart < 2.0 do
                    if not root or not humanoid then return false end
                    local d = (Vector3.new(root.Position.X, 0, root.Position.Z) - Vector3.new(wp.Position.X, 0, wp.Position.Z)).Magnitude
                    if d <= stopDistance then break end
                    if (root.Position - lastP).Magnitude > 0.4 then
                        lastP = root.Position
                        lastMoveT = os.clock()
                    elseif (os.clock() - lastMoveT) > 0.8 then
                        humanoid.Jump = true
                        break
                    end
                    task.wait(0.08)
                end
            end
            local finalDist = (Vector3.new(root.Position.X, 0, root.Position.Z) - Vector3.new(targetWorldPos.X, 0, targetWorldPos.Z)).Magnitude
            if finalDist <= stopDistance then
                humanoid:Move(Vector3.zero, false)
                return true
            end
        end

        return walkToPosition(targetWorldPos, timeout, stopDistance)
    end
end
rafting.naturalWalkTo = naturalWalkTo

local function ensureCowOnDeck(deck, timeoutSecs)
    if not deck or not root then return false end
    timeoutSecs = timeoutSecs or 5.0
    local startT = os.clock()
    while (os.clock() - startT) < timeoutSecs and rafting.enabled do
        if isCowOnDeck(deck) then
            return true
        end
        local elapsed = os.clock() - startT
        if naturalWalkTo and elapsed <= 3.0 then
            local deckTarget = deck.CFrame:PointToWorldSpace(Vector3.new(0, 3.45, 0))
            naturalWalkTo(deckTarget, 2.5, 2.5)
            local rel = deck.CFrame:PointToObjectSpace(root.Position)
            if math.abs(rel.X) > 5.8 or math.abs(rel.Z) > 14.0 or rel.Y < -0.5 then
                if humanoid then humanoid.Jump = true end
            end
        else
            placeCowAboveDeck(deck)
        end
        task.wait(0.2)
    end
    return isCowOnDeck(deck)
end
rafting.ensureCowOnDeck = ensureCowOnDeck

local function triggerChestNatively(chestModel)
    local prompt = chestModel and chestModel:FindFirstChildWhichIsA("ProximityPrompt", true)
    if prompt and prompt.Enabled then
        if fireproximityprompt then
            pcall(fireproximityprompt, prompt)
            return true
        end
        if getconnections then
            local conns = getconnections(prompt.Triggered)
            if conns and #conns > 0 then
                for _, conn in ipairs(conns) do
                    if conn.Function then
                        pcall(conn.Function)
                        return true
                    end
                end
            end
        end
    end
    return false
end

local function sendRaftKey(keyCode, holdSec)
    if VirtualInput and VirtualInput.SendKeyEvent then
        pcall(function()
            VirtualInput:SendKeyEvent(true, keyCode, false, game)
            task.wait(holdSec or 0.25)
            VirtualInput:SendKeyEvent(false, keyCode, false, game)
        end)
    end
end

local isContinueButtonActive, isBoardingAnimationActive, triggerRaftingCommand
do
    local localPlayer = plr or Players.LocalPlayer

    local function getContinueButton()
        local playerGui = (localPlayer or plr or Players.LocalPlayer) and (localPlayer or plr or Players.LocalPlayer):FindFirstChildWhichIsA("PlayerGui")
        if not playerGui then return nil end
        local hud = playerGui:FindFirstChild("FjordRaftingHUD")
        if hud then
            local btn = hud:FindFirstChild("Continue", true)
            if btn and btn:IsA("GuiButton") then return btn end
        end
        for _, gui in ipairs(playerGui:GetChildren()) do
            if string.find(gui.Name, "Raft", 1, true) then
                local btn = gui:FindFirstChild("Continue", true)
                if btn and btn:IsA("GuiButton") then return btn end
            end
        end
        return nil
    end
    rafting.getContinueButton = getContinueButton

    function isContinueButtonActive()
        local btn = getContinueButton()
        return btn and btn.Visible and btn.Active or false
    end
    rafting.isContinueButtonActive = isContinueButtonActive

    function isBoardingAnimationActive()
        if isContinueButtonActive() then
            return false
        end
        local char = character or (localPlayer and localPlayer.Character)
        if char then
            local cowDeck = char:FindFirstChild("CowRaftingDeck")
            if cowDeck and cowDeck:GetAttribute("RaftBoarding") == true then
                return true
            end
            if char:GetAttribute("CowMoofCutscene") == true then
                return true
            end
        end
        if localPlayer and localPlayer:GetAttribute("CowMoofCutscene") == true then
            return true
        end
        local hum = humanoid or (char and char:FindFirstChildOfClass("Humanoid"))
        if hum then
            local ok, tracks = pcall(function() return hum:GetPlayingAnimationTracks() end)
            if ok and tracks then
                for _, t in ipairs(tracks) do
                    if t.IsPlaying then
                        local anim = t.Animation
                        local aName = anim and anim.Name and anim.Name:lower() or ""
                        local tName = t.Name and t.Name:lower() or ""
                        if aName:find("board") or tName:find("board") or aName:find("cutscene") or tName:find("cutscene") then
                            return true
                        end
                    end
                end
            end
        end
        local snap = rafting.currentSnapshot
        if snap and snap.AllAboard == false and snap.Status ~= "Travelling" then
            return true
        end
        return false
    end
    rafting.isBoardingAnimationActive = isBoardingAnimationActive

    function triggerRaftingCommand(cmd)
        if cmd == "Sail" or cmd == "Continue" or cmd == "Start" or cmd == "Vote" then
            sendRaftKey(Enum.KeyCode.N, 0.25)
        end
        -- No key for "Return": H is the pet "Spend time" / "Meet rabbit" prompt key and opened the pet menu.
        -- Return goes through the raft button below and the RaftingRequest remote.

        local candidateNames = { cmd, cmd .. "Button" }
        if cmd == "Sail" or cmd == "Start" or cmd == "Vote" then
            table.insert(candidateNames, "Continue")
            table.insert(candidateNames, "ContinueButton")
        end

        local playerGui = localPlayer and localPlayer:FindFirstChildWhichIsA("PlayerGui")
        if playerGui then
            for _, gui in ipairs(playerGui:GetChildren()) do
                if string.find(gui.Name, "Raft", 1, true) then
                    for _, name in ipairs(candidateNames) do
                        local btn = gui:FindFirstChild(name, true)
                        if btn and btn:IsA("GuiButton") and btn.Visible and btn.Active then
                            if firesignal then
                                pcall(function() firesignal(btn.Activated) end)
                            end
                            if getconnections then
                                local conns = getconnections(btn.Activated)
                                if conns and #conns > 0 then
                                    for _, c in ipairs(conns) do
                                        if c.Function then pcall(c.Function); return true end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        return false
    end

    function rafting.castOff()
        local rem = rafting.getRemote()
        if not rem or rafting.goingHome then return end
        if rafting.isCastingOff then return end
        rafting.isCastingOff = true
        rafting.lastCastOffTime = os.clock()
        rafting.lastProgressPos = nil
        rafting.lastProgressX = nil
        rafting.lastProgressTime = 0
        rafting.stuckDuration = 0
        rafting.isUnsticking = false
        rafting.unstickDirection = 0
        rafting.unstickStartTime = 0
        rafting.dockedStartTime = nil
        rafting.statusText = "Boarding raft..."
        rafting.updateCards()

        task.spawn(function()
            local t0, status = os.clock(), rafting.serverStatus()
            while rafting.enabled and not rafting.goingHome and rafting.onTeam() and (status == "Docked" or status == "Ready")
                and os.clock() - t0 < 15 do
                if ensureCowOnDeck(rafting.getRaftDeck(), 6.0) then
                    task.wait(0.3) -- the server has to see the cow aboard
                    -- A dock only answers Continue; Sail is for the harbour
                    rafting.fireRemoteSafely(if status == "Docked" then "Continue" else "Sail", nil, 1.5)
                    if os.clock() - t0 > 6 then triggerRaftingCommand("Continue") end
                end
                task.wait(0.4)
                status = rafting.serverStatus()
            end
            rafting.isCastingOff = false
            if status == "Docked" or status == "Ready" or rafting.goingHome then return end

            -- Resume sailing state
            rafting.status = "Travelling"
            rafting.isDockedState = false
            rafting.currentDockSite = nil
            rafting.isSailing = true
            rafting.statusText = "Resuming voyage..."
            rafting.isCastingOff = false
            rafting.updateCards()
        end)
    end

    function rafting.updateCards()
        local snap = rafting.currentSnapshot
        local statusTitle = "Fjord Rafting: " .. tostring(rafting.statusText)
        local nextSite = snap and snap.Frame and typeof(snap.Frame) == "CFrame" and rafting.getNextTargetClearing(snap.Frame.Position.X, snap.Frame.Position.Z)
        local nextSiteStr = nextSite and nextSite.Id or "Sea (Finish)"
        if nextSite and rafting.isSelfCorrecting then
            nextSiteStr = nextSiteStr .. " (Self-Corrected)"
        end
        local pipeline = rafting.selectOptimalPipeline and rafting.selectOptimalPipeline() or "North"
        local statusContent = string.format("Session: %s | Auto-Pilot: %s | Target: %s\nRoute: %s (%s Pipeline) | Natural: %s | Auto-Loop: %s",
            tostring(rafting.status),
            rafting.enabled and "Active" or "Disabled",
            nextSiteStr,
            tostring(rafting.route),
            tostring(pipeline),
            rafting.naturalMode and "ON" or "OFF",
            rafting.autoLoop and "ON" or "OFF"
        )

        if rafting.statusCard then
            pcall(function()
                if rafting.statusCard.SetTitle then
                    rafting.statusCard:SetTitle(statusTitle)
                    rafting.statusCard:Set(statusContent)
                elseif rafting.statusCard.Set then
                    rafting.statusCard:Set({ Title = statusTitle, Content = statusContent })
                end
            end)
        end

        if rafting.telemetryCard then
            local hp = snap and snap.Health or 0
            local maxHp = snap and snap.MaxHealth or 120
            local nrg = snap and snap.Energy or 0
            local maxNrg = snap and snap.MaxEnergy or 326
            local spd = snap and snap.Speed or 0
            local steer = snap and snap.Steering or 0
            local posStr = "N/A"
            if snap and snap.Frame and typeof(snap.Frame) == "CFrame" then
                posStr = string.format("X: %d | Z: %d", math.floor(snap.Frame.Position.X), math.floor(snap.Frame.Position.Z))
            end

            local w = rafting.whiskerClearances or {}
            local whiskerStr = string.format("Whiskers: L:%.0f | F:%.0f | R:%.0f", w.LeftLateral or 25, w.Forward or 50, w.RightLateral or 25)

            local telemTitle = string.format("Raft Telemetry | HP: %d/%d | Energy: %d/%d", hp, maxHp, nrg, maxNrg)
            local telemBody = string.format("Speed: %.1f kts | Steering: %+.2f | Pos: %s\nReach: %s | Boosting: %s | %s",
                spd,
                steer,
                posStr,
                tostring(snap and snap.Reach or "Harbour"),
                tostring(snap and snap.Boosting == true),
                whiskerStr
            )
            pcall(function()
                if rafting.telemetryCard.SetTitle then
                    rafting.telemetryCard:SetTitle(telemTitle)
                    rafting.telemetryCard:Set(telemBody)
                elseif rafting.telemetryCard.Set then
                    rafting.telemetryCard:Set({ Title = telemTitle, Content = telemBody })
                end
            end)
        end
    end

    function rafting.handleHobgoblinRock(rock)
        if not rock or typeof(rock) ~= "table" or not rock.Id or not rock.Landing then return end
        if rock.RaftId and rafting.sessionId and tostring(rock.RaftId) ~= tostring(rafting.sessionId) then
            return
        end

        rock.ReceivedAt = os.clock()
        rafting.incomingRocks[rock.Id] = rock
    end

    function rafting.handleHobgoblinLanded(landed)
        if not landed or typeof(landed) ~= "table" or not landed.Id then return end
        rafting.incomingRocks[landed.Id] = nil
        if landed.Hit then
            rafting.lastRockHitTime = os.clock()
        end
    end

    -- Hull size as rocks see it, measured from 56 logged rocks: every hit landed within 30 studs along the hull
    -- and 9 across it, though the deck itself is only 32 x 14. Across includes margin for prediction error.
    local ROCK_HALF_LENGTH = 31
    local ROCK_HALF_BEAM = 11.5
    local STEER_SPEED = 10
    local STEER_LAG = 0.3 -- seconds for the cow to reach a new deck position
    local DECK_STEER_RANGE = 5.8

    function rafting.getRockThreats(deck)
        local threats = {}
        local rocks = rafting.incomingRocks
        if not rocks or not rafting.autoEvadeHobgoblins then return threats end

        local snap = rafting.currentSnapshot
        local speed = (snap and snap.Speed) or 0
        local serverNow = workspace:GetServerTimeNow()
        local clockNow = os.clock()
        for rockId, rock in pairs(rocks) do
            local flight = rock.Flight or 1.9
            local timeLeft = if rock.ReleaseAt then rock.ReleaseAt + flight - serverNow else flight - (clockNow - (rock.ReceivedAt or clockNow))
            if timeLeft < -0.5 or timeLeft > 6 then
                rocks[rockId] = nil
            elseif timeLeft > 0.05 and typeof(rock.Landing) == "Vector3" then
                local rel = deck.CFrame:PointToObjectSpace(rock.Landing)
                if math.abs(-rel.Z - speed * timeLeft) <= ROCK_HALF_LENGTH then
                    table.insert(threats, { across = rel.X, timeLeft = timeLeft })
                end
            end
        end
        return threats
    end

    -- Leaves the wanted deck position alone unless it ends in a rock hit, and then moves it as little as clears
    -- every rock in flight. Checking the wanted course is what stops a dodge or a lane return steering into a
    -- second rock, which is how most logged hits happened.
    -- Route error (studs) beyond which a dodge may ease the correction but not reverse it
    rafting.ROCK_COMMIT_ERROR = 25

    function rafting.avoidRocks(deck, wantedDeckX, leftClear, rightClear, isCommitted)
        local threats = rafting.getRockThreats(deck)
        if #threats == 0 then
            rafting.isEvadingRock = false
            return wantedDeckX, false
        end

        local snap = rafting.currentSnapshot
        local steerNow = (snap and snap.Steering) or 0
        local function penalty(steer)
            local cost, wallMove = 0, 0
            for _, threat in ipairs(threats) do
                local lag = math.min(STEER_LAG, threat.timeLeft)
                local moved = STEER_SPEED * (steerNow * lag + steer * (threat.timeLeft - lag))
                if math.abs(threat.across - moved) <= ROCK_HALF_BEAM then
                    cost = cost + 1
                end
                if math.abs(moved) > math.abs(wallMove) then wallMove = moved end
            end
            -- A crash costs about what a rock does, and also stops the raft
            local room = if wallMove < 0 then leftClear else rightClear
            if room - 7 - math.abs(wallMove) < 2 then
                cost = cost + 1
            end
            return cost
        end

        local wantedSteer = math.clamp(wantedDeckX / DECK_STEER_RANGE, -1, 1)
        local bestSteer, bestCost = wantedSteer, penalty(wantedSteer)
        if bestCost == 0 then
            rafting.isEvadingRock = false
            return wantedDeckX, false
        end
        for _, steer in ipairs({ 0, 0.35, -0.35, 0.7, -0.7, 1, -1 }) do
            local allowed = not isCommitted or wantedSteer == 0 or (steer * wantedSteer > 0 and math.abs(steer) >= 0.7)
            local cost = if allowed then penalty(steer) else math.huge
            if cost < bestCost or (cost == bestCost and math.abs(steer - wantedSteer) < math.abs(bestSteer - wantedSteer)) then
                bestSteer, bestCost = steer, cost
            end
        end
        rafting.isEvadingRock = bestSteer ~= wantedSteer
        return bestSteer * DECK_STEER_RANGE, rafting.isEvadingRock
    end

    rafting.CHEST_RETRY_NOTICES = { ChestBlocked = true, ApproachChest = true }
    rafting.CHEST_DONE_NOTICES = { ChestAlreadyClaimed = true, ChestUnavailable = true }
    rafting.CHEST_ABORT_NOTICES = { NotAtRaftingStop = true, InventoryFull = true }

    function rafting.dismissChestRewardGui(force)
        if not force and rafting.autoDismissRewardGui == false and rafting.autoAcceptRewards == false then return false end
        local p = plr or Players.LocalPlayer or localPlayer
        local pg = nil
        pcall(function() pg = p and p:FindFirstChildWhichIsA("PlayerGui") end)
        if not pg then return false end
        local dismissed = false
        local vi = VirtualInput

        -- 1. Targeted dismissal for known reward / reveal modal ScreenGuis (RewardBoxReveal from TeamChestController, etc.)
        local targetGuiNames = { "RewardBoxReveal", "CaravanCrateReveal", "CowFavoriteReward", "FavoriteRewardPrompt", "QuestModal" }
        -- Field raid chest heal keeps its reveal open until hearts are full (fieldraid closes it)
        local raidHealing = not force and fieldraid.auto and fieldraid.chestBusy and fieldraid.inRaid()
        for _, tName in ipairs(targetGuiNames) do
            if raidHealing and tName == "RewardBoxReveal" then continue end
            local rGui = nil
            pcall(function() rGui = pg:FindFirstChild(tName) end)
            local isTargetActive = false
            pcall(function()
                if rGui and rGui:IsA("ScreenGui") and rGui.Enabled then
                    if tName == "RewardBoxReveal" then
                        local panel = rGui:FindFirstChild("Backdrop") and rGui.Backdrop:FindFirstChild("Panel")
                        if rGui:GetAttribute("RewardBox") ~= nil or (panel and panel:IsA("CanvasGroup") and panel.GroupTransparency < 0.9) then
                            isTargetActive = true
                        end
                    else
                        isTargetActive = true
                    end
                end
            end)
            if isTargetActive then
                local descs = nil
                pcall(function() descs = rGui:GetDescendants() end)
                if descs then
                    for _, desc in ipairs(descs) do
                        if isRewardDismissButton(desc) then
                            if activateGuiButton(desc, vi) then
                                dismissed = true
                            end
                        end
                    end
                end
                if dismissed or (rGui:GetAttribute("RewardBox") ~= nil) then
                    if vi and vi.SendKeyEvent and not game:GetService("GuiService").MenuIsOpen then
                        pcall(function()
                            vi:SendKeyEvent(true, Enum.KeyCode.Escape, false, game)
                            task.wait(0.04)
                            vi:SendKeyEvent(false, Enum.KeyCode.Escape, false, game)
                        end)
                    end
                    pcall(function() rGui.Enabled = false end)
                    dismissed = true
                end
            end
        end

        -- 2. General search across reward ScreenGuis and BillboardGuis
        local children = nil
        pcall(function() children = pg:GetChildren() end)
        if children then
            local ignoredGuiNames = {
                rayfield = true, cowhub = true, fjordraftinghud = true, trickortreatsign = true,
                fieldhud = true, barnbook = true, quickmenus = true, adminpanel = true,
                herdmenu = true, updatesmenu = true, cosmeticdetail = true, playermailbox = true,
                npcshoppanel = true, plotpanel = true, constructionpanel = true, atlaspage = true,
                gardenpanel = true, robloxgui = true, chat = true
            }
            for _, gui in ipairs(children) do
                local canCheck = false
                local gName = ""
                pcall(function()
                    if (gui:IsA("ScreenGui") or gui:IsA("BillboardGui")) and gui.Enabled then
                        gName = gui.Name:lower()
                        if not ignoredGuiNames[gName] and not gName:find("rayfield") and not gName:find("cowhub") and not gName:find("hud") then
                            if gui:GetAttribute("RewardBox") ~= nil
                                or gName:find("reward") or gName:find("reveal") or gName:find("chest")
                                or gName:find("crate") or gName:find("prize") or gName:find("loot") then
                                canCheck = true
                            end
                        end
                    end
                end)
                if canCheck then
                    local descs = nil
                    pcall(function() descs = gui:GetDescendants() end)
                    if descs then
                        for _, desc in ipairs(descs) do
                            if isRewardDismissButton(desc) then
                                if activateGuiButton(desc, vi) then
                                    dismissed = true
                                end
                            end
                        end
                    end
                end
            end
        end

        -- Escape toggles the Roblox menu when no reveal sinks it: never send it while the menu is up
        if dismissed and vi and vi.SendKeyEvent and not game:GetService("GuiService").MenuIsOpen then
            pcall(function()
                vi:SendKeyEvent(true, Enum.KeyCode.Escape, false, game)
                task.wait(0.04)
                vi:SendKeyEvent(false, Enum.KeyCode.Escape, false, game)
            end)
        end

        return dismissed
    end
end

function rafting.pollRewardGuiUntilDismissed(timeoutSecs, force)
    if not force and rafting.autoDismissRewardGui == false and rafting.autoAcceptRewards == false then return end
    timeoutSecs = timeoutSecs or 8.0
    task.spawn(function()
        local startTime = os.clock()
        while (os.clock() - startTime) < timeoutSecs do
            if not force and rafting.autoDismissRewardGui == false and rafting.autoAcceptRewards == false then break end
            local dismissed = rafting.dismissChestRewardGui(force)
            if dismissed then
                task.wait(0.3)
                if not rafting.dismissChestRewardGui(force) then
                    break
                end
            end
            task.wait(0.15)
        end
    end)
end

-- @file 53-prompts-ground.lua
-- PROMPT DISMISS BEGIN (scripts/test_autopilot.py runs this block with stubs)
-- Windows the game opens by itself: quest offers, feedback, update notes, invites. Only their "no" button is
-- pressed, never one that accepts, buys, joins or sends something.
hub.PROMPT_WORDS = { ["no thanks"] = true, ["not now"] = true, ["maybe later"] = true, ["later"] = true, ["got it"] = true, ["dismiss"] = true }
hub.PROMPT_CLOSE = { -- windows whose "no" button says something else
    CowStartupUpdates = "Close", CowOldPartyBugReport = "CloseReport", CowEpochBlueInvite = "NotNow",
    CowPrimordialSeal = "Dismiss", CowFeedbackPrompt = "DismissFeedback", NorthRiverFieldRaids = "Close",
}
-- One window for the raid summary, the sign-up, the blacksmith and herd invitations: only the summary closes by itself
hub.PROMPT_TITLE = { NorthRiverFieldRaids = "Back from the fields" }
-- The human check is the player's to answer; the others are opened on purpose, by the player or the hub
hub.PROMPT_KEEP = { "botcheck", "npcdialogue", "menulayer", "votekick", "joinup", "profilesetup", "tutorial", "raftyard",
    "communitycode", "crafting", "rayfield", "cowhub", "hud", "shop", "plot", "construction", "auction", "loading" }
hub.promptTries = setmetatable({}, { __mode = "k" })

function hub.promptTitle(gui)
    local label = gui:FindFirstChild("Title", true)
    return label and label:IsA("TextLabel") and label.Text or nil
end

function hub.promptButton(gui)
    if not gui:IsA("ScreenGui") or not gui.Enabled then return nil end
    local name = string.lower(gui.Name)
    for _, keep in ipairs(hub.PROMPT_KEEP) do
        if string.find(name, keep, 1, true) then return nil end
    end
    local close, title = hub.PROMPT_CLOSE[gui.Name], hub.PROMPT_TITLE[gui.Name]
    if title and hub.promptTitle(gui) ~= title then return nil end
    for _, d in ipairs(gui:GetDescendants()) do
        if d:IsA("GuiButton") then
            local text = d:IsA("TextButton") and string.match(string.lower(d.Text), "^%s*(.-)%s*$") or ""
            if (d.Name == close or hub.PROMPT_WORDS[text]) and hub.guiVisible(d) then return d end
        end
    end
    return nil
end

-- Three tries per button: one that stays up belongs to something else
function hub.dismissPrompts()
    local pg = plr:FindFirstChildOfClass("PlayerGui")
    if fieldraid.autoDismiss == false or farm.botCheckActive or not pg then return end
    for _, gui in ipairs(pg:GetChildren()) do
        local button = hub.promptButton(gui)
        if button and (hub.promptTries[button] or 0) < 3 then
            hub.promptTries[button] = (hub.promptTries[button] or 0) + 1
            hub.pressButton(button)
        end
    end
end
-- PROMPT DISMISS END

-- GROUND RECOVERY BEGIN (scripts/test_autopilot.py runs this block with stubs)
-- A cow whose feet are under the floor can't walk: MoveTo and jumps do nothing (measured 2026-12-29 in a field raid,
-- hooves 2.4 studs under the ground, over 3 minutes). Standing normally the hooves are level with it.
hub.ground = {
    SINK = 1,          -- studs the hooves may be under the floor
    HOLD = 1.5,        -- seconds stuck on the same spot before it is moved
    DRAG = 3,          -- seconds under the floor while still sliding along
    TRIES = 4, REST = 60, -- still buried after this many moves: leave it alone for a minute
    FALL = 40,         -- studs under the last good spot, falling, with nothing below
    NEAR = 150,        -- the last good spot is only used this close by
    tries = 0, restUntil = 0, count = 0,
    heldAt = -math.huge, -- last teleport by a farm
}

function hub.floorRay(from, length)
    local params = RaycastParams.new()
    params.FilterDescendantsInstances = { resolveCharacter() }
    params.RespectCanCollide = true
    params.IgnoreWater = true
    local r = caravan.root()
    if r then params.CollisionGroup = r.CollisionGroup end -- only what can hold the cow
    return workspace:Raycast(from, Vector3.new(0, -length, 0), params)
end

function hub.insideSolid(r)
    local params = OverlapParams.new()
    params.FilterDescendantsInstances = { resolveCharacter() }
    params.RespectCanCollide = true
    if #workspace:GetPartsInPart(r, params) > 0 then return true end
    local cell = Vector3.new(2, 2, 2)
    local ok, materials, fill = pcall(function()
        return workspace.Terrain:ReadVoxels(Region3.new(r.Position - cell, r.Position + cell):ExpandToGrid(4), 4)
    end)
    if not ok then return false end
    local m = materials[1][1][1]
    return m ~= Enum.Material.Air and m ~= Enum.Material.Water and fill[1][1][1] > 0.5
end

-- "buried", studs under the floor | "wedged" (inside something, no floor under it) | "falling" (out of the map) | nil
function hub.groundTrouble(r, feet)
    local floor = hub.floorRay(r.Position, 500)
    local sink = floor and floor.Position.Y - feet or -math.huge
    if sink > hub.ground.SINK then return "buried", sink end
    local good = hub.ground.good
    if not floor and good and r.AssemblyLinearVelocity.Y < -50 and r.Position.Y < good.Position.Y - hub.ground.FALL then return "falling" end
    if sink < -1.5 and math.abs(r.AssemblyLinearVelocity.Y) < 5 and hub.insideSolid(r) then return "wedged" end
    return nil, sink
end

-- Where to put the cow: straight up onto the floor it is under, else back to where it last stood normally
function hub.groundSpot(r, feet, kind, sink)
    local g = hub.ground
    if g.tries <= 2 and kind == "buried" then return r.CFrame + Vector3.new(0, sink + 1, 0) end
    if g.tries <= 2 and kind == "wedged" then
        for up = 4, 24, 4 do
            local top = hub.floorRay(r.Position + Vector3.new(0, up, 0), up + 4)
            if top and top.Position.Y > feet + 1 then return r.CFrame + Vector3.new(0, top.Position.Y - feet + 1, 0) end
        end
    end
    -- Ashore on a voyage the last good spot may be a deck that has moved on
    if g.good and not rafting.onTeam() and (g.good.Position - r.Position).Magnitude < g.NEAR then
        return g.good + Vector3.new(0, 1, 0)
    end
    return nil
end

function hub.recoverGround(now)
    local g = hub.ground
    local c, r, h = resolveCharacter(), caravan.root(), caravan.humanoid()
    local hoof = c and c:FindFirstChild("HoofCollider", true)
    if not r or not h or not hoof or r.Anchored or h.Sit or h.PlatformStand or caravan.blocked()
        or c:GetAttribute("CowSitting") == true or plr:GetAttribute("CowRebirthing") == true
        or dodge.isUnderground or aerial.active
        or now - g.heldAt < 1 then -- a farm holds it there: the miner keeps its hooves inside the ore
        g.since = nil
        return
    end
    local feet = hoof.Position.Y - hoof.Size.Y / 2
    local kind, sink = hub.groundTrouble(r, feet)
    if not kind then
        g.since = nil
        if math.abs(sink) < 0.5 then
            if not rafting.onTeam() then g.good = r.CFrame end
            -- Standing for a while, not just dropping back in
            g.fineAt = g.fineAt or now
            if now - g.fineAt > 3 then g.tries = 0 end
        end
        return
    end
    g.fineAt = nil
    if now < g.restUntil then return end
    if not g.since or g.kind ~= kind then
        g.kind, g.since, g.stillAt, g.pos = kind, now, now, r.Position
        return
    end
    if (r.Position - g.pos).Magnitude > 1 then g.stillAt, g.pos = now, r.Position end
    if not (now - g.stillAt >= g.HOLD or kind == "buried" and now - g.since >= g.DRAG or kind == "falling" and now - g.since >= 0.4) then return end
    g.since = nil
    g.tries += 1
    if g.tries > g.TRIES then
        g.tries, g.restUntil = 0, now + g.REST
        return
    end
    local spot = hub.groundSpot(r, feet, kind, sink)
    if not spot then return end
    g.count += 1
    g.last = string.format("%s%s at %s, try %d", kind, sink and string.format(" %.1f studs", sink) or "", tostring(r.Position), g.tries)
    caravan.teleport(spot)
    g.heldAt = -math.huge
end
-- GROUND RECOVERY END

hub.spawn(function()
    while true do
        task.wait(0.25)
        pcall(hub.recoverGround, os.clock())
    end
end)

function hub.pressButton(button)
    if firesignal then
        pcall(firesignal, button.Activated)
    else
        activateGuiButton(button)
    end
end

hub.spawn(function()
    while true do
        task.wait(1)
        pcall(hub.dismissPrompts)
    end
end)

do
    local ProximityPromptService = game:GetService("ProximityPromptService")
    if ProximityPromptService then
        pcall(function()
            hub.track(ProximityPromptService.PromptTriggered:Connect(function(prompt, playerWhoTriggered)
                if playerWhoTriggered == (plr or Players.LocalPlayer) and prompt then
                    local promptName = ""
                    local pName = ""
                    local grandParentName = ""
                    pcall(function()
                        promptName = prompt.Name:lower()
                        if prompt.Parent then
                            pName = prompt.Parent.Name:lower()
                            if prompt.Parent.Parent then
                                grandParentName = prompt.Parent.Parent.Name:lower()
                            end
                        end
                    end)
                    -- Field Raid harvest chests close via the game's CloseChest flow; a dismiss Escape there opens the Roblox menu
                    if promptName == "openharvestchest" then return end
                    if promptName:find("chest") or pName:find("chest") or grandParentName:find("chest") or pName == "localteamchest" or grandParentName == "localteamchest" then
                        rafting.pollRewardGuiUntilDismissed(8.0)
                    end
                end
            end))
        end)
    end
end

task.spawn(function()
    local pg = nil
    pcall(function()
        pg = (plr or Players.LocalPlayer):WaitForChild("PlayerGui", 5)
    end)
    if pg then
        hub.track(pg.ChildAdded:Connect(function(child)
            local childName = nil
            pcall(function() childName = child.Name end)
            if not childName then return end

            if rafting.autoDismissRewardGui and (childName == "RewardBoxReveal" or childName:find("Reveal") or childName:find("Reward")) then
                task.wait(0.2)
                rafting.dismissChestRewardGui()
            end
        end))
    end
end)

-- @file 54-rafting-loot.lua
function rafting.lootSingleSite(targetSite)
    if not root or not targetSite or rafting.cancelLooting or rafting.isEndingVoyage then return false end
    local landPos = targetSite.LandPos or Vector3.new((targetSite.MinX + targetSite.MaxX) * 0.5, targetSite.FloorY + 2.5, (targetSite.MinZ + targetSite.MaxZ) * 0.5)

    -- Request stream replication for distant / unrendered clearings. In its own thread: the call yields, and
    -- the snapshot poll below already waits for the site.
    rafting.lootStep = "Stream " .. targetSite.Id
    task.spawn(pcall, function()
        local lp = game:GetService("Players").LocalPlayer
        if lp and lp.RequestStreamAroundAsync then
            lp:RequestStreamAroundAsync(landPos, 5)
        end
    end)

    rafting.lootStep = "Land " .. targetSite.Id
    if rafting.naturalMode then
        -- Natural mode: debark and walk from raft deck onto shore landing
        naturalWalkTo(landPos, 8.0, 3.5)
    else
        -- Teleport onto landing ground: triggers client/server to spawn LocalTeamChest
        stopCharacterVelocity()
        root.CFrame = CFrame.new(landPos.X, landPos.Y + 1.5, landPos.Z)
        root.Anchored = true
        if humanoid then
            humanoid:Move(Vector3.zero, false)
            humanoid:MoveTo(root.Position)
        end
        task.wait(0.25)
        root.Anchored = false
    end
    -- Paced landing settle: allows server physics to register touchdown and stream TeamChestSnapshot
    task.wait(0.5)

    -- Only this site's own snapshot names its chest. The LocalTeamChest model and the latest snapshot can still
    -- belong to the previous site, which opened the wrong chest and marked this one as looted.
    local chest, wasOpened
    rafting.lootStep = "Snapshot " .. targetSite.Id
    local pollStart = os.clock()
    while (os.clock() - pollStart) < 4.0 do
        if rafting.cancelLooting or rafting.isEndingVoyage then return false end
        chest, wasOpened = rafting.findSiteChest(targetSite.Id)
        if chest or wasOpened then break end
        task.wait(0.1)
    end

    local result = if wasOpened then "AlreadyOpen" else "NoSnapshot"
    local attempts = 0
    while chest and attempts < 3 and not (rafting.cancelLooting or rafting.isEndingVoyage or rafting.abortSweep) do
        attempts = attempts + 1
        rafting.lootStep = "Open " .. targetSite.Id
        local opened, detail = rafting.openChest(chest)
        result = detail
        if not opened then
            -- A second chest at the site still gets its own try, but this one has used up its positions
            break
        end
        task.wait(0.2)
        chest, wasOpened = rafting.findSiteChest(targetSite.Id)
    end
    rafting.telemetryEvent("TeamChestResult", { Site = targetSite.Id, Result = result })

    local looted = (not chest) and (wasOpened or result == "Opened" or result == "AlreadyClaimed")
    if looted then
        rafting.lootedChestSites[targetSite.Id] = true
        rafting.visitedSites[targetSite.Id] = true
        -- Dailies single-chest voyage: lets the owner end the run after this chest
        if rafting.onChestLooted then pcall(rafting.onChestLooted, targetSite.Id) end
    end
    return looted
end

function rafting.findSiteChest(siteId)
    local chestSnap = rafting.chestSnapshots and rafting.chestSnapshots[siteId]
    if not chestSnap or not chestSnap.Chests then return nil, false end
    local anyOpened = false
    for _, chest in ipairs(chestSnap.Chests) do
        if not chest.Opened and not (rafting.chestRewards and rafting.chestRewards[chest.Id]) then
            return chest, false
        end
        anyOpened = true
    end
    return nil, anyOpened
end

-- Waits for the server's answer to a chest request. Returns "Opened", "AlreadyClaimed", "Retry", "Abort" or nil.
function rafting.awaitChestOutcome(chest, timeout)
    local start = os.clock()
    while (os.clock() - start) < timeout do
        if rafting.chestRewards[chest.Id] then return "Opened" end
        local chestSnap = rafting.chestSnapshots[rafting.siteIdOfChest(chest)]
        if chestSnap and chestSnap.Chests then
            for _, known in ipairs(chestSnap.Chests) do
                if known.Id == chest.Id and known.Opened then return "Opened" end
            end
        end
        local notice = rafting.lastChestNotice
        if notice then
            if rafting.CHEST_DONE_NOTICES[notice] then return "AlreadyClaimed" end
            if rafting.CHEST_RETRY_NOTICES[notice] then return "Retry" end
            if rafting.CHEST_ABORT_NOTICES[notice] then return "Abort" end
        end
        task.wait(0.08)
    end
    return nil
end

function rafting.siteIdOfChest(chest)
    return string.match(tostring(chest.Id), ":([^:]+):%d+$") or ""
end

-- Height of the root above the floor when the cow stands: ~4.8 on grass in the voyage logs
function rafting.cowStandHeight()
    local height = nil
    pcall(function()
        if humanoid and root and root:IsA("BasePart") and humanoid.HipHeight > 0 then
            height = humanoid.HipHeight + root.Size.Y * 0.5
        end
    end)
    if not height or height < 2.5 or height > 8 then height = 4.8 end
    return height
end

-- Places the cow standing on the chest's ground, facing it. The old spot was 1.5 above the chest pivot, which
-- is the ground itself, so the cow spawned ~3 studs into the floor and physics ejected it, often down under
-- the map: 98 of the logged ChestBlocked answers came with the cow FallingDown below ground.
function rafting.placeCowAtChest(chest, standPos)
    stopCharacterVelocity()
    local chestPos = chest.CFrame.Position
    root.CFrame = CFrame.lookAt(standPos, Vector3.new(chestPos.X, standPos.Y, chestPos.Z))
    if humanoid then
        pcall(function()
            local state = humanoid:GetState()
            if state == Enum.HumanoidStateType.FallingDown or state == Enum.HumanoidStateType.Ragdoll
                or state == Enum.HumanoidStateType.Freefall or state == Enum.HumanoidStateType.Physics then
                humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
            end
        end)
        humanoid:Move(Vector3.zero, false)
        humanoid:MoveTo(root.Position)
    end
end

-- Stands beside the chest and opens it, trying other sides if the server says the spot is blocked or too far.
-- Only a reward, an opened snapshot or a "claimed" notice counts as done.
function rafting.openChest(chest)
    local remotes = cowRemotes or (game:GetService("ReplicatedStorage"):FindFirstChild("CowGame") and game.ReplicatedStorage.CowGame:FindFirstChild("Remotes"))
    local teamChestReq = remotes and remotes:FindFirstChild("TeamChestRequest")
    local standOffsets = { CFrame.new(0, 0, 3.5), CFrame.new(3.5, 0, 0), CFrame.new(-3.5, 0, 0), CFrame.new(0, 0, -3.5) }
    local groundY = tonumber(chest.GroundY) or chest.CFrame.Position.Y

    for _, offset in ipairs(standOffsets) do
        if rafting.cancelLooting or rafting.isEndingVoyage or not root then return false, "Cancelled" end
        local standHeight = rafting.cowStandHeight()
        local flat = (chest.CFrame * offset).Position
        local standPos = Vector3.new(flat.X, groundY + standHeight + 0.3, flat.Z)
        if rafting.naturalMode then
            naturalWalkTo(standPos, 8.0, 3.0)
        else
            rafting.placeCowAtChest(chest, standPos)
        end
        -- Paced chest settle: the server must see the new position before the request arrives
        task.wait(0.7)
        -- Sank or knocked over anyway: put it back on its feet before asking
        if not rafting.naturalMode and root and root.Position.Y < groundY + standHeight - 1.5 then
            rafting.placeCowAtChest(chest, standPos)
            task.wait(0.5)
        end

        rafting.lastChestNotice = nil
        local outcome = nil
        local model = workspace:FindFirstChild("LocalTeamChest", true)
        if model and model:IsA("Model") and (model:GetPivot().Position - chest.CFrame.Position).Magnitude < 8
            and triggerChestNatively(model) then
            outcome = rafting.awaitChestOutcome(chest, 1.0)
        end
        if not outcome and teamChestReq then
            pcall(function() teamChestReq:FireServer(chest.Id) end)
            outcome = rafting.awaitChestOutcome(chest, 1.5)
        end

        if outcome == "Opened" then
            task.wait(0.8) -- Wait for chest celebration / hat animation
            rafting.pollRewardGuiUntilDismissed(8.0)
            task.wait(0.4)
            return true, "Opened"
        elseif outcome == "AlreadyClaimed" then
            rafting.chestRewards[chest.Id] = true
            return true, "AlreadyClaimed"
        elseif outcome == "Abort" then
            rafting.abortSweep = true
            return false, tostring(rafting.lastChestNotice)
        end
    end
    return false, "NoResponse"
end

-- An error inside a spawned loot thread is otherwise silent and leaves isLootingChest set for good, which
-- also stops the steering and the dock watchdog. Two voyages sat docked at their first clearing this way.
function rafting.lootSiteGuarded(targetSite)
    local ok, result = pcall(rafting.lootSingleSite, targetSite)
    if not ok then
        rafting.telemetryEvent("RaftLootError", { Site = targetSite.Id, Step = rafting.lootStep, Error = tostring(result) })
        return false
    end
    return result
end

-- Backstop for a loot run that stalls anyway: past the deadline the cow is put back aboard and the raft sails on.
-- A full zone sweep takes about 30 s and a natural-mode walk about 25 s.
rafting.LOOT_DEADLINE = 90

function rafting.armLootDeadline(siteId)
    local run = (rafting.lootRun or 0) + 1
    rafting.lootRun = run
    rafting.lootStep = "Start"
    rafting.telemetryEvent("RaftLootStart", { Site = siteId, Sweep = rafting.collectAllLootChests and not rafting.naturalMode })
    task.delay(rafting.LOOT_DEADLINE, function()
        if rafting.lootRun ~= run then return end
        rafting.lootRun = run + 1
        rafting.abortSweep = true
        rafting.isLootingChest = false
        rafting.telemetryEvent("RaftLootTimeout", { Site = siteId, Step = rafting.lootStep })
        if rafting.enabled and rafting.isDockedState and not rafting.isEndingVoyage then
            local deck = rafting.getRaftDeck()
            if deck and root then placeCowAboveDeck(deck) end
            local rem = rafting.getRemote()
            if rem then pcall(function() rem:FireServer("Boarded") end) end
            rafting.isDockedState = false
            rafting.castOff()
        end
    end)
    return run
end

function rafting.sweepZoneChests(zoneNum, deck)
    if rafting.isLootingChest or not root or not zoneNum or rafting.cancelLooting or rafting.isEndingVoyage then return false end
    local curDeck = deck or rafting.getRaftDeck()
    if not curDeck then return false end
    local zoneList = zoneSites[zoneNum]
    if not zoneList then return false end

    local hasUnlooted = false
    for _, siteId in ipairs(zoneList) do
        if not rafting.lootedChestSites[siteId] then
            hasUnlooted = true
            break
        end
    end
    if not hasUnlooted then return false end

    rafting.isLootingChest = true
    rafting.abortSweep = false
    task.spawn(function()
        for _, siteId in ipairs(zoneList) do
            if rafting.cancelLooting or rafting.isEndingVoyage or rafting.abortSweep then break end
            local targetSite = rafting.sitesById[siteId] or (rafting.getClearingById and rafting.getClearingById(siteId))
            if not targetSite and rafting.allSites then
                for _, s in ipairs(rafting.allSites) do
                    if s.Id == siteId then targetSite = s break end
                end
            end
            if targetSite and not rafting.lootedChestSites[siteId] then
                rafting.statusText = string.format("Zone %d Sweep: Looting %s...", zoneNum, targetSite.Name or siteId)
                rafting.updateCards()
                rafting.lootSiteGuarded(targetSite)
                task.wait(0.4)
            end
        end

        local deckRef = rafting.getRaftDeck() or curDeck
        if deckRef and root and not rafting.cancelLooting and not rafting.isEndingVoyage then
            if rafting.naturalMode then
                rafting.statusText = "Boarding raft..."
                rafting.updateCards()
                naturalWalkTo(deckRef.Position, 8.0, 3.5)
                local cowRel = deckRef.CFrame:PointToObjectSpace(root.Position)
                if math.abs(cowRel.X) > 5.5 or math.abs(cowRel.Z) > 13.0 or cowRel.Y < -0.5 then
                    humanoid.Jump = true
                    naturalWalkTo(deckRef.Position, 3.0, 2.5)
                end
                task.wait(0.4)
                rafting.dismissChestRewardGui()
            else
                placeCowAboveDeck(deckRef)
                task.wait(0.4)
                rafting.dismissChestRewardGui()
            end
            local rem = rafting.getRemote()
            if rem then pcall(function() rem:FireServer("Boarded") end) end
        end

        rafting.isLootingChest = false
    end)
    return true
end

function rafting.findStation(snap, stationId)
    for _, station in ipairs((snap and snap.RepairStations) or {}) do
        if station.Id == stationId then return station end
    end
    return nil
end

-- The damaged station closest to where the cow already is, so steering is disturbed least
function rafting.pickDamagedStation(snap, cowRel)
    local best, bestDist = nil, math.huge
    for _, station in ipairs((snap and snap.RepairStations) or {}) do
        if station.Damaged and station.Id and typeof(station.Offset) == "Vector3" then
            local dist = math.abs(station.Offset.X - cowRel.X) + math.abs(station.Offset.Z - cowRel.Z)
            if dist < bestDist then
                best, bestDist = station, dist
            end
        end
    end
    return best
end

-- Energy to reach the sea at the current speed, plus enough left to leave a dock
function rafting.energyReserve(posX, snap)
    local cfg = rafting.gameConfig()
    local speed = math.max((snap and snap.Speed) or 0, 10)
    return math.max(0, 6594.58 - posX) / speed * cfg.EnergyDrainPerSecond + cfg.MinContinueEnergy
end

function rafting.gameConfig()
    if rafting.configCache then return rafting.configCache end
    local cfg = { EnergyDrainPerSecond = 0.75, MinContinueEnergy = 15, RepairHeartbeatSeconds = 0.18, RepairRange = 6.5 }
    pcall(function()
        local live = require(game:GetService("ReplicatedStorage").CowGame.Shared.RaftingConfig)
        for key in pairs(cfg) do
            if type(live[key]) == "number" then cfg[key] = live[key] end
        end
    end)
    rafting.configCache = cfg
    return cfg
end

function rafting.isHealthLow(hp, maxHp)
    -- The slider is in raft health, which is too little on a raft with hundreds of it
    return hp > 0 and hp <= math.max(rafting.emergencyReturnHp or 25, (maxHp or 0) * 0.15)
end

-- Runs in the looting thread, with the cow back aboard and the raft stopped.
function rafting.repairAtDock()
    if not rafting.autoRepair or os.clock() < (rafting.repairBlockedUntil or 0) then return end
    local rem = rafting.getRemote()
    if not rem then return end
    local cfg = rafting.gameConfig()

    for _ = 1, 4 do
        local snap = rafting.currentSnapshot
        local deck = rafting.getRaftDeck()
        if not snap or snap.Status ~= "Docked" or not deck or not root then break end
        if (snap.Health or 0) >= (snap.MaxHealth or 1) * 0.9 then break end
        if (snap.Energy or 0) < cfg.MinContinueEnergy + (snap.RepairEnergyCost or 5) + 30 then break end
        local cowRel = deck.CFrame:PointToObjectSpace(root.Position)
        local station = rafting.pickDamagedStation(snap, cowRel)
        if not station then break end

        rafting.statusText = string.format("Patching split beam %s...", tostring(station.Id))
        rafting.updateCards()
        stopCharacterVelocity()
        root.CFrame = deck.CFrame * CFrame.new(station.Offset.X, 5.4, station.Offset.Z)
        if humanoid then
            humanoid:Move(Vector3.zero, false)
            humanoid:MoveTo(root.Position)
        end
        task.wait(0.3)

        local before = snap.Health
        local finished = false
        pcall(function() rem:FireServer("RepairBegin", station.Id) end)
        local start = os.clock()
        while (os.clock() - start) < 5.0 and rafting.enabled and not rafting.cancelLooting do
            task.wait(cfg.RepairHeartbeatSeconds)
            pcall(function() rem:FireServer("RepairHeld", station.Id) end)
            local current = rafting.findStation(rafting.currentSnapshot, station.Id)
            if not current or not current.Damaged then
                finished = true
                break
            end
        end
        pcall(function() rem:FireServer("RepairRelease", station.Id) end)
        task.wait(0.3)
        rafting.telemetryEvent("RaftRepair", { Station = station.Id, Docked = true, Finished = finished,
            Before = before, After = rafting.currentSnapshot and rafting.currentSnapshot.Health })
        if not finished then
            -- Most likely out of driftwood. Do not hold up the voyage retrying.
            rafting.repairBlockedUntil = os.clock() + 60
            break
        end
    end

    local deckRef = rafting.getRaftDeck()
    if deckRef and root and not rafting.naturalMode then placeCowAboveDeck(deckRef) end
end

-- Patches while sailing: the cow only moves along the deck to the station's row. X stays with steering,
-- and the station stays in range across the whole steering width.
function rafting.stepRepairUnderway(snap, deck, posX, allowed)
    local rem = rafting.getRemote()
    local held = rafting.heldRepair
    local now = os.clock()
    local cfg = rafting.gameConfig()
    if held then
        local station = rafting.findStation(snap, held.Id)
        local timedOut = (now - held.StartedAt) > 6
        if not allowed or timedOut or not station or not station.Damaged then
            if rem then pcall(function() rem:FireServer("RepairRelease", held.Id) end) end
            rafting.telemetryEvent("RaftRepair", { Station = held.Id, Docked = false, Finished = not (station and station.Damaged),
                Before = held.Before, After = snap.Health })
            if timedOut then rafting.repairBlockedUntil = now + 60 end
            rafting.heldRepair = nil
            rafting.targetDeckZ = 0
        elseif rem and (now - held.LastPulseAt) >= cfg.RepairHeartbeatSeconds then
            held.LastPulseAt = now
            pcall(function() rem:FireServer("RepairHeld", held.Id) end)
        end
        return
    end

    rafting.targetDeckZ = 0
    if not rafting.autoRepair or not allowed or not rem or not root or now < (rafting.repairBlockedUntil or 0) then return end
    if (snap.Health or 0) >= (snap.MaxHealth or 1) * 0.7 then return end
    if (snap.Energy or 0) < rafting.energyReserve(posX, snap) + (snap.RepairEnergyCost or 5) + 10 then return end

    local cowRel = deck.CFrame:PointToObjectSpace(root.Position)
    local station = rafting.pickDamagedStation(snap, cowRel)
    if not station then return end
    rafting.targetDeckZ = station.Offset.Z
    local offX, offZ = station.Offset.X - cowRel.X, station.Offset.Z - cowRel.Z
    if math.sqrt(offX * offX + offZ * offZ) <= cfg.RepairRange - 0.5 then
        pcall(function() rem:FireServer("RepairBegin", station.Id) end)
        rafting.heldRepair = { Id = station.Id, StartedAt = now, LastPulseAt = now, Before = snap.Health }
    end
end

function rafting.lootReachChests(dockSite, deck)
    if rafting.isLootingChest or not root or not dockSite then return end
    local curDeck = deck or rafting.getRaftDeck()
    if not curDeck then return end

    task.spawn(function()
        local run = rafting.armLootDeadline(dockSite.Id)
        local zoneNum = siteZoneMap[dockSite.Id] or (dockSite.FjordLevel and math.clamp(dockSite.FjordLevel, 1, 4)) or 1

        if rafting.collectAllLootChests and not rafting.naturalMode then
            rafting.sweepZoneChests(zoneNum, curDeck)
            while rafting.isLootingChest do task.wait(0.2) end
        else
            -- Loot ONLY the clearing where the raft is physically docked
            if not rafting.lootedChestSites[dockSite.Id] then
                rafting.isLootingChest = true
                rafting.statusText = string.format("Looting %s...", dockSite.Name or dockSite.Id)
                rafting.updateCards()
                rafting.lootSiteGuarded(dockSite)
                task.wait(0.5)

                local deckRef = rafting.getRaftDeck() or curDeck
                if deckRef and root and not rafting.cancelLooting and not rafting.isEndingVoyage then
                    if rafting.naturalMode then
                        rafting.statusText = "Boarding raft..."
                        rafting.updateCards()
                        naturalWalkTo(deckRef.Position, 8.0, 3.5)
                    else
                        placeCowAboveDeck(deckRef)
                    end
                    task.wait(0.4)
                    rafting.dismissChestRewardGui()
                    local rem = rafting.getRemote()
                    if rem then pcall(function() rem:FireServer("Boarded") end) end
                end
                rafting.isLootingChest = false
            end
        end

        -- Past the deadline the raft has already sailed on without this run
        if rafting.lootRun ~= run then return end
        rafting.lootRun = run + 1
        rafting.telemetryEvent("RaftLootDone", { Site = dockSite.Id, Step = rafting.lootStep })

        -- Still flagged as looting, so the dock watchdog cannot cast off mid-patch
        rafting.isLootingChest = true
        pcall(rafting.repairAtDock)
        rafting.isLootingChest = false

        -- Check emergency docked: if health low or adrift, return to shore now that chests are looted.
        -- Below the energy needed to leave, the server will not let the raft continue either.
        local snap = rafting.currentSnapshot
        local isEmergency = rafting.emergencyDocked
            or (snap and snap.Health and rafting.isHealthLow(snap.Health, snap.MaxHealth))
            or (snap and snap.Adrift == true)
            or (snap and snap.Energy and snap.Energy < rafting.gameConfig().MinContinueEnergy)

        if isEmergency then
            rafting.emergencyDocked = false
            rafting.statusText = string.format("Emergency docked at %s: chests looted! Returning to shore...", dockSite.Id or "Clearing")
            rafting.updateCards()
            Window:Notify({
                Title = "Rafting Emergency",
                Content = "Emergency docked: chests looted! Returning to shore...",
                Duration = 4
            })
            task.wait(0.6)
            rafting.endVoyage()
            return
        end

        -- Resume voyage
        if rafting.autoContinueFromDock or rafting.autoLoop or rafting.voyage then
            local waitSecs = rafting.dockMaxWaitSeconds or 4
            rafting.statusText = string.format("Docked at %s. Reach cleared! Resuming in %ds...", dockSite.Id, waitSecs)
            rafting.updateCards()
            task.delay(waitSecs, function()
                if rafting.enabled and (rafting.status == "Docked" or rafting.isDockedState) and not rafting.isLootingChest then
                    rafting.isDockedState = false
                    rafting.castOff()
                end
            end)
        else
            rafting.statusText = string.format("Docked at %s. All chests in reach looted! Click 'Sail Now' to resume.", dockSite.Id)
            rafting.updateCards()
        end
    end)
end

rafting.lootSiteChest = rafting.lootReachChests

-- @file 55-rafting-telemetry.lua
-- Voyage telemetry: appends to a workspace file so a crash, sink or logger backlog cannot lose the record.
-- Lines are "S,..." for samples (see the header line) and "E,..." for events.
rafting.telemetry = {
    fileName = nil,
    pending = {},
    allLines = {},
    lastSampleAt = 0,
    lastFlushAt = 0,
    lastSurveyAt = 0,
    lastObserved = {},
    knownKeys = {},
    lastCross = nil,
    lastCrossAt = 0,
    facades = nil,
    facadeCells = {},
    facadesDirty = false,
    facadesSavedAt = 0,
}

do
    local telemetryIgnoredEvents = { RaftingSnapshot = true, RaftRiverLoad = true, RaftRiverKeep = true, RaftYard = true }

    function rafting.telemetryText(value, depth)
        depth = depth or 0
        if type(value) ~= "table" then return tostring(value) end
        if depth >= 3 then return "{...}" end
        local parts = {}
        for k, v in pairs(value) do
            table.insert(parts, tostring(k) .. "=" .. rafting.telemetryText(v, depth + 1))
        end
        return "{" .. table.concat(parts, " ") .. "}"
    end

    function rafting.telemetryLine(line)
        local tel = rafting.telemetry
        if not tel.fileName then return end
        table.insert(tel.pending, line)
    end

    function rafting.telemetryFlush(force)
        local tel = rafting.telemetry
        local now = os.clock()
        if not tel.fileName or #tel.pending == 0 then return end
        if not force and (now - tel.lastFlushAt) < 5 then return end
        tel.lastFlushAt = now
        local chunk = table.concat(tel.pending, "\n") .. "\n"
        tel.pending = {}
        pcall(function()
            if appendfile then
                appendfile(tel.fileName, chunk)
            elseif writefile then
                -- No append support: rewrite the file, capped so a long voyage cannot stall on it
                table.insert(tel.allLines, chunk)
                if #tel.allLines > 400 then table.remove(tel.allLines, 1) end
                writefile(tel.fileName, table.concat(tel.allLines))
            end
        end)
    end

    function rafting.telemetryStart(sessionId)
        local tel = rafting.telemetry
        if not writefile then return end
        tel.fileName = resolveCowHubPath(string.format("cowhub_raft_%d_%s.log", os.time(), string.sub(tostring(sessionId), 1, 8)), "raftlogs")
        tel.pending = {}
        tel.allLines = {}
        tel.lastObserved = {}
        tel.knownKeys = {}
        tel.lastCross = nil
        pcall(function() writefile(tel.fileName, "") end)
        rafting.telemetryLine("H,t,x,z,headingDeg,cross,along,steering,targetDeckX,targetZ,errorZ,left,right,forward,status,health,energy,speed,crash,bump,weather,gust,drift,statusText")
        local cg = game:GetService("ReplicatedStorage"):FindFirstChild("CowGame")
        if cg then
            rafting.telemetryEvent("StormAttributes", {
                Seed = cg:GetAttribute("FjordStormSeed"),
                Epoch = cg:GetAttribute("FjordStormEpoch"),
                Mask = cg:GetAttribute("FjordStormMask"),
            })
        end
        rafting.telemetryFlush(true)
    end

    function rafting.telemetryEvent(name, payload)
        if not rafting.telemetry.fileName or telemetryIgnoredEvents[name] then return end
        if type(name) ~= "string" then return end
        local isRelevant = name == "SessionEnded" or name == "StormAttributes" or name == "Snapshot"
            or string.find(name, "Raft", 1, true) or string.find(name, "Storm", 1, true) or string.find(name, "TeamChest", 1, true)
            or string.find(name, "Hobgoblin", 1, true) or string.find(name, "Hazard", 1, true) or string.find(name, "Weather", 1, true)
        if not isRelevant then return end
        local ok, text = pcall(rafting.telemetryText, payload)
        rafting.telemetryLine(string.format("E,%.2f,%s,%s", os.clock(), name, ok and text or "?"))
        rafting.telemetryFlush(true)
    end
end

-- Records snapshot transitions, and any snapshot field not seen before, as events.
function rafting.telemetryObserve(payload)
    local tel = rafting.telemetry
    if payload.Id and payload.Id ~= tel.sessionId then
        tel.sessionId = payload.Id
        rafting.telemetryStart(payload.Id)
    end
    if not tel.fileName then return end
    local seen = tel.lastObserved
    local changed = false
    for _, key in ipairs({ "Status", "Health", "CrashSerial", "BumpSerial", "Adrift", "Overboard", "LowEnergy", "Reach", "SiteKind", "Level", "AllAboard" }) do
        if payload[key] ~= seen[key] then
            rafting.telemetryLine(string.format("E,%.2f,Change,%s %s->%s", os.clock(), key, tostring(seen[key]), tostring(payload[key])))
            seen[key] = payload[key]
            changed = true
        end
    end
    for key in pairs(payload) do
        if not tel.knownKeys[key] then
            tel.knownKeys[key] = true
            rafting.telemetryLine(string.format("E,%.2f,NewKey,%s", os.clock(), tostring(key)))
        end
    end
    if changed and payload.Status == "Docked" then
        rafting.telemetryEvent("Snapshot", payload)
    end
    if changed then rafting.telemetryFlush(true) end
end

-- Current weather and predicted gust at a position, using the game's own rules. Logged only for now:
-- comparing the prediction with measured drift shows whether gusts can be fed into steering.
function rafting.telemetryWeather(pos)
    local tel = rafting.telemetry
    if tel.stormRules == nil then
        tel.stormRules = false
        pcall(function()
            local shared = game:GetService("ReplicatedStorage").CowGame.Shared
            tel.stormRules = require(shared.FjordStormRules)
        end)
    end
    if not tel.stormRules then return "?", 0 end
    local kind, gust = "Clear", 0
    pcall(function()
        local cg = game:GetService("ReplicatedStorage").CowGame
        local mask = cg:GetAttribute("FjordStormMask")
        local passage = tel.stormRules.WeatherAt(pos, mask)
        if passage then
            kind = tel.stormRules.Kind(passage, mask) or "Clear"
            local seed = cg:GetAttribute("FjordStormSeed")
            local epoch = cg:GetAttribute("FjordStormEpoch")
            if seed and epoch then
                gust = tel.stormRules.Gust(passage, seed, workspace:GetServerTimeNow() - epoch)
            end
        end
    end)
    return kind, gust
end

function rafting.telemetrySample(snap, deck, targetZ, errorZ, clearances)
    local tel = rafting.telemetry
    local now = os.clock()
    if not tel.fileName or (now - tel.lastSampleAt) < 0.2 then return end
    local dt = now - tel.lastSampleAt
    tel.lastSampleAt = now

    local ok, line = pcall(function()
        local pos = deck.Position
        local axisX, axisZ, cross, along = rafting.channelFrame(pos.X, pos.Z)
        local steering = snap.Steering or 0
        local drift = 0
        if cross and tel.lastCross and dt < 1 then
            drift = (cross - tel.lastCross) / dt - 10 * steering
        end
        tel.lastCross = cross
        local look = deck.CFrame.LookVector
        local kind, gust = rafting.telemetryWeather(pos)
        local left = math.min(clearances.LeftLateral or 45, clearances.LeftStern or 40)
        local right = math.min(clearances.RightLateral or 45, clearances.RightStern or 40)
        local forward = math.min(clearances.Forward or 110, clearances.ForwardLeft or 95, clearances.ForwardRight or 95)
        return string.format(
            "S,%.2f,%.1f,%.1f,%.1f,%.1f,%.1f,%.2f,%.2f,%.1f,%.1f,%.0f,%.0f,%.0f,%s,%s,%.0f,%.1f,%s,%s,%s,%.2f,%.1f,%s",
            now, pos.X, pos.Z, math.deg(math.atan2(look.Z, look.X)), cross or 0, along or 0, steering,
            rafting.targetDeckX or 0, targetZ, errorZ, left, right, forward, tostring(snap.Status), tostring(snap.Health),
            snap.Energy or 0, snap.Speed or 0, tostring(snap.CrashSerial), tostring(snap.BumpSerial), kind, gust, drift,
            (string.gsub(tostring(rafting.statusText or ""), ",", ";"))
        )
    end)
    if ok and line then rafting.telemetryLine(line) end
    rafting.telemetryFlush(false)

    if (now - tel.lastSurveyAt) >= 3 then
        tel.lastSurveyAt = now
        pcall(rafting.surveyFacades)
    end
end

-- Maps the cliff facades as streaming loads them, merged across voyages, so wall positions along the
-- whole river can be checked against the channel rectangles.
function rafting.surveyFacades()
    local tel = rafting.telemetry
    if not writefile then return end
    local fileName = resolveCowHubPath("cowhub_raft_facades.json")
    if not tel.facades then
        tel.facades = {}
        if isfile and readfile and isfile(fileName) then
            local ok, decoded = pcall(function() return HttpService:JSONDecode(readfile(fileName)) end)
            if ok and type(decoded) == "table" then tel.facades = decoded end
        end
    end

    local fjord = workspace:FindFirstChild("FjordDelta") or (cache.cowWorldRef and cache.cowWorldRef:FindFirstChild("FjordDelta"))
    local wall = fjord and fjord:FindFirstChild("Cliff Wall")
    if not wall then return end
    for _, cell in ipairs(wall:GetChildren()) do
        local children = cell:GetChildren()
        if #children ~= tel.facadeCells[cell.Name] then
            tel.facadeCells[cell.Name] = #children
            for _, part in ipairs(children) do
                if part:IsA("BasePart") and not tel.facades[part.Name] then
                    local look = part.CFrame.LookVector
                    tel.facades[part.Name] = {
                        x = part.Position.X, y = part.Position.Y, z = part.Position.Z,
                        sx = part.Size.X, sy = part.Size.Y, sz = part.Size.Z,
                        yaw = math.deg(math.atan2(look.X, look.Z)),
                    }
                    tel.facadesDirty = true
                end
            end
        end
    end

    if tel.facadesDirty and (os.clock() - tel.facadesSavedAt) >= 15 then
        tel.facadesDirty = false
        tel.facadesSavedAt = os.clock()
        local encoded = HttpService:JSONEncode(tel.facades)
        writefile(fileName, encoded)
    end
end

-- @file 56-rafting-steering.lua
function rafting.handleSnapshot(payload)
    if not payload or type(payload) ~= "table" then return end
    -- The server has closed this session; its late snapshots would restart steering on a finished voyage
    if payload.Id and payload.Id == rafting.endedSessionId then return end
    rafting.lastSnapshotTime = os.clock()
    if payload.Id and payload.Id ~= rafting.sessionId then
        rafting.sessionSeenAt = os.clock()
    end
    if payload.Id then
        rafting.lastSessionSnapAt = os.clock()
    end

    -- Auto-rearm steering loop whenever enabled
    if rafting.enabled then
        if not rafting.heartbeatConn or not rafting.renderSteppedConn then
            rafting.startSteeringLoop()
        end
    end

    -- Detect new session
    if payload.Id and payload.Id ~= rafting.sessionId then
        rafting.sessionId = payload.Id
        rafting.visitedSites = {}
        rafting.lootedChestSites = {}
        rafting.isLootingChest = false
        rafting.cancelLooting = false
        rafting.isEndingVoyage = false
        rafting.dockedStartTime = nil
        rafting.incomingRocks = {}
        rafting.isDockedState = false
        rafting.currentDockSite = nil
        rafting.lastLootedSite = nil
        -- Left over, this sends the raft to the previous voyage's channel for the whole early river
        rafting.lastDepartSite = nil
        rafting.chestSnapshots = {}
        rafting.chestRewards = {}
        rafting.lastChestNotice = nil
        rafting.abortSweep = false
        rafting.heldRepair = nil
        rafting.targetDeckZ = 0
        rafting.repairBlockedUntil = 0
        rafting.lastStepOkAt = nil
        rafting.lastProgressPos = nil
        rafting.lastProgressX = nil
        rafting.lastProgressTime = 0
        rafting.stuckDuration = 0
        rafting.isUnsticking = false
        rafting.unstickDirection = 0
        if rafting.enabled then
            rafting.isSailing = true
            rafting.startSteeringLoop()
        end
    end

    rafting.currentSnapshot = payload
    rafting.telemetryObserve(payload)

    -- Auto-castoff when Ready
    if payload.Status == "Ready" and rafting.enabled and not rafting.isSailing then
        rafting.cancelLooting = false
        rafting.isEndingVoyage = false
        rafting.dockedStartTime = nil
        rafting.status = "Ready"
        rafting.isSailing = true
        rafting.statusText = "Raft Ready! Casting off..."
        task.delay(0.6, function()
            if rafting.enabled and rafting.currentSnapshot and rafting.currentSnapshot.Status == "Ready" then
                rafting.castOff()
            end
        end)
    elseif payload.Status == "Departing" then
        rafting.cancelLooting = false
        rafting.isEndingVoyage = false
        rafting.dockedStartTime = nil
        rafting.status = "Departing"
        rafting.isSailing = true
        if rafting.enabled and (not rafting.heartbeatConn or not rafting.renderSteppedConn) then
            rafting.startSteeringLoop()
        end
        rafting.statusText = "Departing dock..."
    elseif payload.Status == "Travelling" then
        rafting.cancelLooting = false
        rafting.isEndingVoyage = false
        rafting.dockedStartTime = nil
        if not rafting.isDockedState and not rafting.isLootingChest then
            rafting.status = "Travelling"
            rafting.isSailing = true
            if rafting.enabled and (not rafting.heartbeatConn or not rafting.renderSteppedConn) then
                rafting.startSteeringLoop()
            end
            if not rafting.isEvadingRock then
                rafting.statusText = "Travelling down river..."
            end
        elseif rafting.isDockedState and not rafting.isLootingChest and not rafting.isCastingOff
            and (os.clock() - (rafting.dockedAt or 0)) > 2.0 then
            -- The server is sailing but we still think we are docked: nothing would steer the raft
            rafting.telemetryEvent("RaftStaleDockCleared", { Site = rafting.currentDockSite })
            rafting.isDockedState = false
            rafting.currentDockSite = nil
            rafting.status = "Travelling"
            rafting.isSailing = true
        end

        -- Log what is blocking steering if it goes quiet. The cause of a stall is otherwise invisible.
        -- Steering idles on purpose while docked or looting; restart the quiet timer so undocking
        -- isn't logged as a 10-30 s stall
        if rafting.isLootingChest or rafting.isDockedState or rafting.status == "Docked" then
            rafting.lastStepOkAt = os.clock()
        end
        if rafting.enabled and not rafting.isLootingChest and not rafting.isCastingOff then
            local quiet = os.clock() - (rafting.lastStepOkAt or os.clock())
            if quiet > 1.5 and not rafting.stallLogged then
                rafting.stallLogged = true
                rafting.telemetryEvent("RaftSteeringStalled", {
                    Quiet = quiet, Sailing = rafting.isSailing, Status = rafting.status, Docked = rafting.isDockedState,
                    Ending = rafting.isEndingVoyage, HasDeck = rafting.getRaftDeck() ~= nil, LastError = rafting.lastStepError,
                })
            end
        end
    end

    -- Check for Clearing Arrival / Docking when on "Clearing & Chest Explorer" or server docked
    if rafting.enabled and payload.Frame and typeof(payload.Frame) == "CFrame" then
        local posX = payload.Frame.Position.X
        local posZ = payload.Frame.Position.Z
        local speed = payload.Speed or 0

        -- Auto-mark clearing as visited once past its downriver exit
        local sitesToScan = rafting.allSites or clearingSites
        for _, site in ipairs(sitesToScan) do
            if not rafting.visitedSites[site.Id] and rafting.status ~= "Docked" then
                local inCove = (site.BankSide == "North" and posZ <= (site.MaxZ + 10)) or (site.BankSide == "South" and posZ >= (site.MinZ - 10))
                if posX > (site.MaxX + 25) and not inCove then
                    rafting.visitedSites[site.Id] = true
                end
            end
        end

        -- Check if landing at an unvisited clearing or server reported Docked
        local isServerDocked = (payload.Status == "Docked")
        if isServerDocked and rafting.lastCastOffTime and (os.clock() - rafting.lastCastOffTime < 6.0) then
            isServerDocked = false
        end
        if isServerDocked then
            rafting.stuckDuration = 0
            rafting.isUnsticking = false
            rafting.unstickDirection = 0
            rafting.lastProgressPos = nil
            rafting.lastProgressX = nil
        end

        if rafting.status ~= "Docked" then
            local nextSite = rafting.getNextTargetClearing(posX, posZ)
            local site = (payload.SiteId and (rafting.sitesById[payload.SiteId] or rafting.getClearingById(payload.SiteId))) or rafting.getNearbyClearing(posX, posZ) or nextSite
            local isSelectedSite = (site and rafting.isSiteSelected(site)) or isServerDocked
            if (site or isServerDocked) and isSelectedSite and ((site and not rafting.visitedSites[site.Id]) or isServerDocked) then
                -- Only the server docks a raft: it does so when the hull touches the shore of a site. All five logged
                -- docks came this way, so stopping the steering any earlier only risks leaving the raft unsteered.
                local reachedShore = isServerDocked

                if reachedShore then
                    local siteId = (site and site.Id) or payload.SiteId or "Clearing_Dock"
                    rafting.visitedSites[siteId] = true
                    rafting.status = "Docked"
                    rafting.isDockedState = true
                    rafting.currentDockSite = siteId
                    rafting.lastDepartSite = siteId
                    rafting.isSailing = false
                    rafting.dockedStartTime = os.clock()
                    rafting.dockedAt = os.clock()

                    local hp = payload.Health or 100
                    if rafting.isHealthLow(hp, payload.MaxHealth) or payload.Adrift then
                        rafting.emergencyDocked = true
                    end

                    -- Stop any active boost immediately
                    if rafting.isBoosting then
                        rafting.isBoosting = false
                        rafting.nextBoostAt = 0
                        local rem = rafting.getRemote()
                        if rem then pcall(function() rem:FireServer("BoostRelease") end) end
                    end

                    -- Stop any active steering & release all keys once
                    if VirtualInput and VirtualInput.SendKeyEvent then
                        pcall(function()
                            VirtualInput:SendKeyEvent(false, Enum.KeyCode.A, false, game)
                            VirtualInput:SendKeyEvent(false, Enum.KeyCode.D, false, game)
                        end)
                        rafting.lastSteerKey = nil
                    end
                    if humanoid then
                        pcall(function()
                            humanoid:Move(Vector3.zero, false)
                            if root then humanoid:MoveTo(root.Position) end
                            humanoid.AutoRotate = true
                        end)
                    end
                    if root then
                        pcall(function() root.Anchored = false end)
                    end
                    stopCharacterVelocity()

                    local curDeck = rafting.getRaftDeck()
                    if site and curDeck then
                        -- Paced arrival settle: pause 0.5s for boat physics to settle against shore before looting
                        task.delay(0.5, function()
                            if rafting.isDockedState and not rafting.isEndingVoyage and not rafting.goingHome then
                                rafting.lootReachChests(site, curDeck)
                            else
                                task.delay(3.0, function()
                                    if rafting.isDockedState and not rafting.isLootingChest then
                                        rafting.castOff()
                                    end
                                end)
                            end
                        end)
                    elseif curDeck then
                        placeCowAboveDeck(curDeck)
                        if rafting.emergencyDocked then
                            rafting.emergencyDocked = false
                            safeNotify({ Title = "Rafting Emergency", Content = "Emergency dock: returning to shore...", Duration = 4 })
                            task.wait(0.6)
                            rafting.endVoyage()
                        else
                            task.delay(3.0, function()
                                if rafting.isDockedState and not rafting.isLootingChest then
                                    rafting.castOff()
                                end
                            end)
                        end
                    end
                end
            end
        end

        -- Dock watchdog: if docked for >= 8.0s and not actively looting, force cast off
        if (rafting.status == "Docked" or payload.Status == "Docked") and not rafting.isLootingChest and not rafting.isEndingVoyage then
            if not rafting.dockedStartTime then
                rafting.dockedStartTime = os.clock()
            elseif (os.clock() - rafting.dockedStartTime) >= ((rafting.dockMaxWaitSeconds or 4) + 4.0) then
                rafting.dockedStartTime = os.clock()
                if rafting.enabled and not rafting.isCastingOff then
                    rafting.isDockedState = false
                    rafting.castOff()
                end
            end
        else
            if payload.Status ~= "Docked" and rafting.status ~= "Docked" then
                rafting.dockedStartTime = nil
            end
        end

        -- Water recovery check: If character touches water or is away from deck, instantly return to deck (+5.5 studs hoof clearance)
        -- Suppressed during active looting so player is not yanked off land shore
        if rafting.status == "Docked" and root and not rafting.isLootingChest then
            local deck = rafting.getRaftDeck()
            if deck then
                local distFromDeck = (root.Position - deck.Position).Magnitude
                local inWater = (root.Position.Y < 700.5 and distFromDeck > 6.0) or (root.Position.Y < 698.0) or (humanoid and humanoid.FloorMaterial == Enum.Material.Water)
                if inWater then
                    placeCowAboveDeck(deck)
                end
            else
                rafting.teleportToRaftYard()
                rafting.onSessionEnded("Raft missing while docked. Returned to launch pad.")
            end
        end
    end

    rafting.updateCards()
end

function rafting.handleBoarding(payload)
    rafting.cancelLooting = false
    rafting.isEndingVoyage = false
    rafting.dockedStartTime = nil
    rafting.status = "Boarding"
    rafting.statusText = "Boarding raft (walking aboard)..."
    rafting.zone4Swept = false
    rafting.updateCards()
end

function rafting.stepSteering(dt)
    if not rafting.enabled or not rafting.isSailing then return end

    -- Immediate death check: stop automated rafting when dead
    if not humanoid or humanoid.Health <= 0 then
        rafting.onSessionEnded("Player died. Automated rafting stopped.")
        return
    end

    -- The server only sends changes, so a docked raft is quiet: it is gone only once we are off its team
    if rafting.lastSnapshotTime and (os.clock() - rafting.lastSnapshotTime > 4.0) and not rafting.onTeam() then
        rafting.onSessionEnded("Raft session ended (snapshots timed out).")
        return
    end

    local snap = rafting.currentSnapshot
    if not snap or (snap.Status ~= "Travelling" and snap.Status ~= "Departing") then return end
    if rafting.status == "Docked" or rafting.isDockedState or rafting.isLootingChest or snap.Status == "Docked" then
        if humanoid then
            pcall(function()
                humanoid:Move(Vector3.zero, false)
                if root then humanoid:MoveTo(root.Position) end
            end)
        end
        return
    end

    local frame = snap.Frame
    if not frame or typeof(frame) ~= "CFrame" then return end

    local deck = rafting.getRaftDeck()
    if not deck then return end

    local posX = frame.Position.X
    local posZ = frame.Position.Z

    -- Reached the Sea? (SeaStartX = 6594.58). Once per session: late snapshots used to re-enter and stack restarts.
    if posX >= 6590 and not rafting.isEndingVoyage and rafting.seaEndedSessionId ~= rafting.sessionId then
        rafting.seaEndedSessionId = rafting.sessionId
        rafting.isEndingVoyage = true
        rafting.isSailing = false
        rafting.status = "Idle"
        rafting.statusText = "Reached The Sea! Ending voyage..."
        rafting.updateCards()
        safeNotify({ Title = "Voyage Finished", Content = "Reached The Sea! Returning to shore.", Duration = 4 })
        task.spawn(rafting.endVoyage)
        return
    end

    -- Adaptive lookahead: use 50 studs in channels, but short 15 studs when approaching or inside cove
    -- so lookAheadX does not overshoot the cove into the downriver channel
    local lookAhead = 50
    local nextSite = rafting.getNextTargetClearing(posX, posZ)
    if nextSite and posX >= (nextSite.MinX - 100) and posX <= (nextSite.MaxX + 25) then
        lookAhead = 15
    end
    rafting.logTargetChange(nextSite, posX, posZ)
    local lookAheadX = posX + lookAhead

    -- 1. Compute Whisker Clearances via Raycasts
    local clearances = rafting.getWhiskerClearances(deck)

    -- 2. Hybrid Target Z
    local targetZ = rafting.getTargetZ(lookAheadX, posZ, clearances)
    -- The raft's heading follows its channel, so steering only has to correct movement across the channel.
    -- Remove the channel's own slope over the lookahead (otherwise a diagonal reads as a constant error)
    -- and measure what is left across the channel axis.
    -- The axis is the raft's own heading: the server sets it to the channel it is steering along (logged -24.2°
    -- on the 0.45 diagonals, 0° on straights). Guessing the channel from position picked an overlapping -52°
    -- connector at the Reach 3 fork, read a 31-stud phantom error and steered into the wrong branch.
    local look = frame.LookVector
    local lookLen = math.sqrt(look.X * look.X + look.Z * look.Z)
    local axisX, axisZ
    if lookLen > 0.1 and look.X / lookLen > 0.3 then
        axisX, axisZ = look.X / lookLen, look.Z / lookLen
    else
        axisX, axisZ = rafting.channelFrame(posX, posZ)
    end
    local errorZ = (targetZ - (axisZ / axisX) * lookAhead - posZ) * axisX
    rafting.errorZ = errorZ

    -- 3. Flow Guidance Bias (-5.8 to +5.8 with smooth proportional ramp & deadband)
    local absErr = math.abs(errorZ)
    local flowBias = 0
    if absErr <= 1.8 then
        -- Stable deadband on straightaways: boat glides straight down channel centerline
        flowBias = 0
    elseif absErr <= 6.0 then
        local t = (absErr - 1.8) / 4.2
        local mag = 0.6 + t * 2.2
        flowBias = if errorZ > 0 then mag else -mag
    elseif absErr <= 14.0 then
        local t = (absErr - 6.0) / 8.0
        local mag = 2.8 + t * 2.4
        flowBias = if errorZ > 0 then mag else -mag
    else
        flowBias = if errorZ > 0 then 5.8 else -5.8
    end

    -- 4. Dynamic Whisker Wall Repulsion
    local whiskerRepulsion = 0
    local leftLateralDist = math.min(clearances.LeftLateral or 45, clearances.LeftStern or 40)
    local rightLateralDist = math.min(clearances.RightLateral or 45, clearances.RightStern or 40)
    local leftObliqueDist = math.min(clearances.ForwardLeft or 95, clearances.LeftOblique or 75)
    local rightObliqueDist = math.min(clearances.ForwardRight or 95, clearances.RightOblique or 75)
    local leftMinDist = math.min(leftLateralDist, leftObliqueDist)
    local rightMinDist = math.min(rightLateralDist, rightObliqueDist)
    local forwardDist = math.min(clearances.Forward or 110, clearances.ForwardLeft or 95, clearances.ForwardRight or 95)

    local minX = nextSite and nextSite.MinX or 0
    local maxX = nextSite and nextSite.MaxX or minX
    local mouthX = nextSite and nextSite.Mouth and nextSite.Mouth.X or ((minX + maxX) * 0.5)
    local mouthZ = nextSite and nextSite.Mouth and nextSite.Mouth.Z or (nextSite and nextSite.ShoreZ or -37.81)
    local shoreZ = nextSite and nextSite.ShoreZ or -37.81
    local isDeparting = (os.clock() - (rafting.lastCastOffTime or 0)) < 6.0

    -- True cove interior check (past the river bank line):
    local isInsideCoveInterior = false
    if nextSite and posX >= (minX - 10) and posX <= (maxX + 25) then
        if nextSite.BankSide == "North" and posZ <= (mouthZ - 15) then
            isInsideCoveInterior = true
        elseif nextSite.BankSide == "South" and posZ >= (mouthZ + 15) then
            isInsideCoveInterior = true
        end
    end

    local coveLeadIn = 360
    local isHeadingToNorthCove = (not isDeparting) and nextSite and nextSite.BankSide == "North" and posX >= (mouthX - coveLeadIn) and posX <= (maxX + 25)
    local isHeadingToSouthCove = (not isDeparting) and nextSite and nextSite.BankSide == "South" and posX >= (mouthX - coveLeadIn) and posX <= (maxX + 25)

    -- Stand-Off Buffer: deck half-width is 7.0 studs.
    -- Begin repelling when wall is closer than 32 studs from center (25 studs from railing).
    -- Full lock repel when closer than 18 studs from center (11 studs from railing).
    if leftMinDist < 32.0 then
        local push = math.clamp((32.0 - leftMinDist) / 14.0, 0, 1)
        if not isHeadingToNorthCove or leftMinDist < 6.0 then
            local rep = if leftMinDist < 8.0 then 4.0 else push * 5.8
            whiskerRepulsion = whiskerRepulsion + (if isHeadingToNorthCove then math.min(rep, 2.5) else rep)
        end
    end
    if rightMinDist < 32.0 then
        local push = math.clamp((32.0 - rightMinDist) / 14.0, 0, 1)
        if not isHeadingToSouthCove or rightMinDist < 6.0 then
            local rep = if rightMinDist < 8.0 then 4.0 else push * 5.8
            whiskerRepulsion = whiskerRepulsion - (if isHeadingToSouthCove then math.min(rep, 2.5) else rep)
        end
    end

    -- Forward Facade & Divider Headwall Deflection (suppressed when actively tracking into a clearing cove)
    local isHeadingToCove = isHeadingToNorthCove or isHeadingToSouthCove
    if not isHeadingToCove then
        if forwardDist < 60.0 then
            local steerAway = 5.8
            if leftMinDist > rightMinDist + 2.0 then
                steerAway = -5.8
            elseif rightMinDist > leftMinDist + 2.0 then
                steerAway = 5.8
            else
                steerAway = if (errorZ < 0) then -5.8 else 5.8
            end
            whiskerRepulsion = steerAway
            rafting.statusText = "FACADE CRITICAL! Hard lock deflection..."
        elseif forwardDist < 85.0 then
            local pushT = (85.0 - forwardDist) / 25.0
            local steerSign = 1
            if leftMinDist > rightMinDist + 1.5 then
                steerSign = -1
            elseif rightMinDist > leftMinDist + 1.5 then
                steerSign = 1
            else
                steerSign = if (errorZ < 0) then -1 else 1
            end
            local forwardDeflection = steerSign * (2.5 + pushT * 3.3)
            if math.abs(forwardDeflection) > math.abs(whiskerRepulsion) then
                whiskerRepulsion = forwardDeflection
            end
            rafting.statusText = "FACADE AHEAD! Raycast whiskers early deflection..."
        elseif math.abs(whiskerRepulsion) > 1.0 then
            rafting.statusText = "WALL PROXIMITY! Raycast whiskers maintaining clearance..."
        end
    elseif math.abs(whiskerRepulsion) > 1.0 then
        rafting.statusText = "COVE APPROACH! Guiding into cove landing..."
    end

    -- Directional flow suppression: never allow flow bias to steer towards a detected wall
    if whiskerRepulsion > 0.5 and flowBias < 0 and not isHeadingToCove then
        flowBias = 0
    elseif whiskerRepulsion < -0.5 and flowBias > 0 and not isHeadingToCove then
        flowBias = 0
    end

    -- 5. Blend Flow Bias with Whisker Repulsion
    local targetDeckX = 0
    if isHeadingToNorthCove then
        -- Cut boost early so raft arrives at controlled approach speed
        if rafting.isBoosting then
            rafting.isBoosting = false
            local rem = rafting.getRemote()
            if rem then pcall(function() rem:FireServer("BoostRelease") end) end
        end
        -- Priority 1: Steer into North clearing cove along smooth curve without bouncing off entrance bank
        if leftMinDist < 6.0 then
            targetDeckX = math.clamp(whiskerRepulsion, -2.5, 2.5)
            rafting.statusText = "CORNER PROXIMITY! Cushioning cove entry..."
        else
            local steerMag = if absErr > 1.8 then math.clamp(3.8 + (absErr / 12.0) * 2.0, 3.8, 5.8) else math.abs(flowBias)
            targetDeckX = if errorZ > 0 then steerMag else -steerMag
            rafting.statusText = string.format("Approaching %s! Tracking cove entry curve...", nextSite.Id)
        end
    elseif isHeadingToSouthCove then
        -- Cut boost early so raft arrives at controlled approach speed
        if rafting.isBoosting then
            rafting.isBoosting = false
            local rem = rafting.getRemote()
            if rem then pcall(function() rem:FireServer("BoostRelease") end) end
        end
        -- Priority 1: Steer into South clearing cove along smooth curve without bouncing off entrance bank
        if rightMinDist < 6.0 then
            targetDeckX = math.clamp(whiskerRepulsion, -2.5, 2.5)
            rafting.statusText = "CORNER PROXIMITY! Cushioning cove entry..."
        else
            local steerMag = if absErr > 1.8 then math.clamp(3.8 + (absErr / 12.0) * 2.0, 3.8, 5.8) else math.abs(flowBias)
            targetDeckX = if errorZ > 0 then steerMag else -steerMag
            rafting.statusText = string.format("Approaching %s! Tracking cove entry curve...", nextSite.Id)
        end
    elseif forwardDist < 60.0 or leftMinDist < 20.0 or rightMinDist < 20.0 or math.abs(whiskerRepulsion) > 1.2 then
        -- Complete obstacle avoidance dominance: no dilution by flow bias
        targetDeckX = whiskerRepulsion
    else
        targetDeckX = flowBias
    end

    -- 5b. Wall Scraping / Contact Watchdog & Active Dislodge Maneuver
    local now = os.clock()
    local isScrapingLeft = (leftMinDist < 16.0)
    local isScrapingRight = (rightMinDist < 16.0)
    local isScrapingWall = isScrapingLeft or isScrapingRight

    if not rafting.lastProgressX then
        rafting.lastProgressX = posX
        rafting.lastProgressTime = now
        rafting.stuckDuration = 0
        rafting.isUnsticking = false
    else
        local timeSinceCheck = now - (rafting.lastProgressTime or now)
        -- A network stall freezes the snapshot (logged: 1.3 s at full speed) and reads as no progress,
        -- so give no verdict until fresh data arrives. Snapshots are normally under 0.25 s old.
        local isSnapshotStale = rafting.lastSnapshotTime and (now - rafting.lastSnapshotTime) > 0.35
        if isSnapshotStale then
            rafting.lastProgressTime = now
            rafting.lastProgressX = posX
        elseif timeSinceCheck >= 0.4 then
            local dxMoved = posX - (rafting.lastProgressX or posX)
            -- River flows down +X. If dx < 1.2 studs over 0.4s while travelling, boat is not making progress
            local isMakingProgress = dxMoved >= 1.2
            if not isMakingProgress and (snap.Status == "Travelling" or snap.Status == "Departing") then
                rafting.stuckDuration = (rafting.stuckDuration or 0) + timeSinceCheck
            else
                rafting.stuckDuration = math.max(0, (rafting.stuckDuration or 0) - timeSinceCheck * 1.5)
                if rafting.isUnsticking and dxMoved >= 3.0 and (not rafting.coveDislodgeUntil or now >= rafting.coveDislodgeUntil) then
                    rafting.isUnsticking = false
                    rafting.unstickDirection = 0
                end
            end
            rafting.lastProgressX = posX
            rafting.lastProgressTime = now
        end
    end

    -- Cove corner trap watchdog: if blocked attempting to enter an unselected cove or truly wedged for extended duration, abandon site
    local isApproachingCoveMouth = nextSite and posX >= (minX - 80) and posX <= (maxX + 25) and not isInsideCoveInterior
    local isUserSelected = nextSite and rafting.isSiteSelected(nextSite)
    local maxCoveWait = if isUserSelected then 6.0 else 1.8
    local isCoveBlocked = isApproachingCoveMouth and (rafting.stuckDuration or 0) >= maxCoveWait

    if isCoveBlocked then
        local blockedSiteId = nextSite.Id
        -- Only permanently mark visited if boat is already past the mouth entrance or not a selected target
        if not isUserSelected or posX >= (mouthX + 40) then
            rafting.visitedSites[blockedSiteId] = true
        end
        rafting.abandonedSiteId = blockedSiteId
        rafting.coveDislodgeUntil = now + 2.5
        rafting.coveDislodgeDir = if nextSite.BankSide == "North" then 5.8 else -5.8
        rafting.stuckDuration = 0
        rafting.isUnsticking = true
        rafting.unstickStartTime = now
        print(string.format("[Rafting] Cove corner blocked for >= %.1fs! Dislodging downstream...", maxCoveWait))
    end

    local isWallStuck = (rafting.stuckDuration or 0) >= 0.6
    local isActivelyDislodging = (rafting.coveDislodgeUntil and now < rafting.coveDislodgeUntil) or isWallStuck

    if rafting.coveDislodgeUntil and now < rafting.coveDislodgeUntil then
        targetDeckX = rafting.coveDislodgeDir or 5.8
        rafting.statusText = "DISLODGING FROM COVE CORNER! Pushing off bank..."
    elseif isWallStuck then
        if not rafting.isUnsticking then
            rafting.isUnsticking = true
            rafting.unstickStartTime = now
            -- Hard counter-steer away from contact side:
            if isScrapingLeft then
                rafting.unstickDirection = 5.8
            elseif isScrapingRight then
                rafting.unstickDirection = -5.8
            else
                local prevSteer = rafting.targetDeckX or 0
                rafting.unstickDirection = if (prevSteer <= 0) then 5.8 else -5.8
            end
        else
            -- Alternate counter-steer (wiggle) every 1.2s if still wedged
            local elapsed = now - (rafting.unstickStartTime or now)
            local cycle = math.floor(elapsed / 1.2) % 2
            if cycle == 1 then
                rafting.unstickDirection = if (rafting.unstickDirection > 0) then -5.8 else 5.8
            end
        end

        targetDeckX = rafting.unstickDirection
        rafting.statusText = string.format("WALL SCRAPING! Dislodging: hard counter-steer (%+.1f)...", targetDeckX)

    end

    -- 6. Hobgoblin rocks: keep the course unless it ends in a hit. Applies to forks and cove approaches too,
    -- because the smallest correction that clears a rock rarely costs the turn.
    if not isActivelyDislodging then
        -- Far off the route with a site still ahead, a dodge that reverses the correction can cost the branch
        -- (aimed rocks lead the raft, so they land on the side it is steering to). A hit costs ~12 HP.
        local hp, maxHp = (snap and snap.Health) or 0, (snap and snap.MaxHealth) or 0
        local isCommitted = nextSite ~= nil and math.abs(errorZ) >= rafting.ROCK_COMMIT_ERROR
            and maxHp > 0 and hp >= maxHp * 0.5
        local clearDeckX, isDodging = rafting.avoidRocks(deck, targetDeckX, leftLateralDist, rightLateralDist, isCommitted)
        if isDodging then
            targetDeckX = clearDeckX
            rafting.statusText = "DODGING HOBGOBLIN ROCK! Steering clear of impact..."
        end
    end

    rafting.targetDeckX = math.clamp(targetDeckX, -5.8, 5.8)
    rafting.telemetrySample(snap, deck, targetZ, errorZ, clearances)

    -- Active Steering via Humanoid:MoveTo & Overboard Safety Check
    if root and char and humanoid and humanoid.Health > 0 then
        local cowPos = root.Position
        local cowRel = deck.CFrame:PointToObjectSpace(cowPos)
        local distFromDeck = (cowPos - deck.Position).Magnitude

        -- If character is separated from the raft (jumped off, thrown, or fell in water)
        if distFromDeck > 30.0 and not rafting.isDockedState and not rafting.isLootingChest then
            if rafting.autoRecoverOverboard and deck and deck.Parent then
                placeCowAboveDeck(deck)
                local rem = rafting.getRemote()
                if rem then pcall(function() rem:FireServer("Boarded") end) end
                return
            else
                rafting.teleportToRaftYard()
                rafting.onSessionEnded("Character separated from raft. Returned to dock.")
                return
            end
        end

        -- Oriented Bounding Box Deck Check: Longboat is 14 wide (X: -7 to +7), 32 long (Z: -16 to +16).
        -- Deck top is at Y = 0.6; character root is at Y in [1.5, 5.0].
        local isOnDeck = math.abs(cowRel.X) <= 6.8 and math.abs(cowRel.Z) <= 16.2 and cowRel.Y >= -1.0

        if not isOnDeck and cowRel.Y < -2.0 and distFromDeck <= 25.0 then
            -- Character genuinely slipped off into water adjacent to boat: require sustained duration before recovery
            if not rafting.overboardStartTime then
                rafting.overboardStartTime = os.clock()
            elseif os.clock() - rafting.overboardStartTime > 0.35 then
                placeCowAboveDeck(deck)
                rafting.overboardStartTime = nil
                local rem = rafting.getRemote()
                if rem then pcall(function() rem:FireServer("Boarded") end) end
            end
        else
            rafting.overboardStartTime = nil

            -- Deck Railing Clamp: Never allow character center beyond +/- 6.2 on the deck (deck boundary is +/- 7.0)
            if math.abs(cowRel.X) > 6.2 then
                local clampedX = math.clamp(cowRel.X, -5.8, 5.8)
                root.CFrame = deck.CFrame * CFrame.new(clampedX, math.max(cowRel.Y, 3.45), cowRel.Z)
                stopCharacterVelocity()
            end

            humanoid.WalkSpeed = 24
            humanoid.AutoRotate = true
            local targetZOffset = rafting.targetDeckZ or 0.0
            if isActivelyDislodging then targetZOffset = 7.0 end
            local targetWorldPos = deck.CFrame:PointToWorldSpace(Vector3.new(rafting.targetDeckX, 3.45, targetZOffset))
            humanoid:MoveTo(targetWorldPos)
        end
    end

    rafting.lastStepOkAt = os.clock()
    rafting.stallLogged = false

    -- Auto-Boost on straightaways: strictly conserve stamina & suppress in cove or near facades
    local rem = rafting.getRemote()
    local rd = getReachData()
    local reachIdx = getReachIndex(posX)
    local forkX = rd and rd.forkX and rd.forkX[reachIdx]
    local approachingFork = forkX and (posX >= forkX - 160) and (posX <= forkX)
    local coveLead = 320
    local approachingCove = nextSite and posX >= (mouthX - coveLead) and posX <= (nextSite.MaxX + 25)
    local nearFacade = (forwardDist < 75.0) or (leftMinDist < 22.0) or (rightMinDist < 22.0)
    local suppressBoost = isInsideCoveInterior or approachingCove or approachingFork or nearFacade or isWallStuck or rafting.isUnsticking or isActivelyDislodging

    if rafting.autoBoost and not suppressBoost then
        local energy = snap.Energy or 0
        local maxEnergy = snap.MaxEnergy or 100
        local energyPct = (energy / math.max(maxEnergy, 1)) * 100
        local isStraight = (math.abs(errorZ) <= 8 and not snap.LowEnergy and (snap.Speed or 0) > 5)
        local minEnergyThreshold = math.max(rafting.minBoostStamina, 40)
        -- At zero energy the raft cannot be steered, so never spend what is needed to reach the sea
        local hasSpare = energy > rafting.energyReserve(posX, snap) * 1.15 + 15
        local shouldBoost = (energyPct >= minEnergyThreshold) and not snap.LowEnergy and isStraight and hasSpare

        if shouldBoost then
            if not rafting.isBoosting or os.clock() >= (rafting.nextBoostAt or 0) then
                rafting.isBoosting = true
                rafting.nextBoostAt = os.clock() + 0.25
                rafting.fireRemoteSafely("BoostHeld", nil, 0.2)
            end
        else
            if rafting.isBoosting then
                rafting.isBoosting = false
                rafting.nextBoostAt = 0
                rafting.fireRemoteSafely("BoostRelease", nil, 0.2)
            end
        end
    else
        if rafting.isBoosting then
            rafting.isBoosting = false
            rafting.nextBoostAt = 0
            rafting.fireRemoteSafely("BoostRelease", nil, 0.2)
        end
    end

    -- Auto-Repair split beams on open water, never where steering has work to do
    local repairAllowed = not (approachingCove or approachingFork or nearFacade or isWallStuck or isActivelyDislodging
        or rafting.isEvadingRock or isInsideCoveInterior)
    rafting.stepRepairUnderway(snap, deck, posX, repairAllowed)

    -- Emergency Health Return (Debounced & Single-Trigger)
    local hp = snap.Health or 100
    if (rafting.isHealthLow(hp, snap.MaxHealth) or snap.Adrift) and not rafting.isEndingVoyage and not rafting.goingHome then
        if rafting.status == "Docked" or rafting.isDockedState or rafting.isLootingChest then
            if not rafting.emergencyDocked then
                rafting.emergencyDocked = true
                rafting.statusText = "Emergency: low health / adrift while docked! Looting chests first..."
                rafting.updateCards()
            end
            return
        end

        rafting.isEndingVoyage = true
        rafting.isSailing = false
        rafting.status = "Idle"
        rafting.statusText = "Emergency return to shore (low health / adrift)..."
        rafting.updateCards()
        Window:Notify({ Title = "Rafting Emergency", Content = "Low health or adrift! Returning to shore...", Duration = 4 })
        task.spawn(rafting.endVoyage)
        return
    end
end

function rafting.stepSteeringAnimation(dt)
    if not rafting.enabled or not rafting.isSailing then return end
    if not humanoid or humanoid.Health <= 0 then return end
    local snap = rafting.currentSnapshot
    if not snap or (snap.Status ~= "Travelling" and snap.Status ~= "Departing") then return end
    if rafting.status == "Docked" or snap.Status == "Docked" then return end

    local deck = rafting.getRaftDeck()
    if not deck then return end

    local targetDeckX = math.clamp(rafting.targetDeckX or 0, -5.8, 5.8)

    -- 1. Humanoid Walk Direction: focus purely on lateral displacement (X on deck) to railing
    if root and char and humanoid and humanoid.Health > 0 then
        local distFromDeck = (root.Position - deck.Position).Magnitude
        if distFromDeck <= 16 then
            local cowRel = deck.CFrame:PointToObjectSpace(root.Position)
            local deltaX = targetDeckX - cowRel.X
            local deltaZ = (rafting.targetDeckZ or 0) - cowRel.Z
            if math.abs(deltaZ) <= 1.5 then deltaZ = 0 end
            if math.abs(deltaX) > 0.35 or deltaZ ~= 0 then
                if humanoid.WalkSpeed < 24 then
                    humanoid.WalkSpeed = 24
                end
                local localMove = Vector3.new(deltaX, 0, deltaZ)
                local worldMove = deck.CFrame:VectorToWorldSpace(localMove)
                humanoid:Move(Vector3.new(worldMove.X, 0, worldMove.Z).Unit, false)
            else
                humanoid:Move(Vector3.zero, false)
            end
        end
    end

    -- 2. VirtualInput Key Safety: Ensure steering keys never remain stuck down
    if VirtualInput and VirtualInput.SendKeyEvent and rafting.lastSteerKey then
        pcall(function()
            VirtualInput:SendKeyEvent(false, Enum.KeyCode.A, false, game)
            VirtualInput:SendKeyEvent(false, Enum.KeyCode.D, false, game)
        end)
        rafting.lastSteerKey = nil
    end
end

-- @file 57-rafting-voyage.lua
function rafting.getLaunchTarget()
    local fjord = workspace:FindFirstChild("FjordRafting") or (workspace:FindFirstChild("CowWorld") and workspace.CowWorld:FindFirstChild("FjordRafting"))
    if fjord then
        local construct = fjord:FindFirstChild("ConstructionLaunch")
        if construct and construct:IsA("BasePart") then
            local prompt = construct:FindFirstChildWhichIsA("ProximityPrompt")
            return construct, prompt, construct.CFrame * CFrame.new(0, 3.5, 0)
        end
        local launch = fjord:FindFirstChild("Launch")
        if launch and launch:IsA("BasePart") then
            local prompt = launch:FindFirstChildWhichIsA("ProximityPrompt")
            return launch, prompt, launch.CFrame * CFrame.new(0, 3.5, 0)
        end
    end
    return nil, nil, CFrame.new(-240.12, 705.5, 12.35)
end

-- Server status of the voyage the cow is on: Boarding, Ready, Departing, Travelling, Docked or nil
function rafting.serverStatus()
    return Players.LocalPlayer:GetAttribute("CowRaftingStatus")
end

-- Starts a voyage and stays with it until the raft is under way. Returns false and the reason if it isn't.
-- "Start" only needs the cow at the launch: no prompt, no key, no focused window.
rafting.START_TRIES = 3
rafting.BOARD_LIMIT = 60 -- seconds; the game's own walk aboard takes about 5
function rafting.startVoyage()
    if not rafting.getRemote() then
        Window:Notify({ Title = "Error", Content = "RaftingRequest remote not found.", Duration = 4 })
        return false, "RaftingRequest remote not found"
    end
    rafting.enabled = true
    rafting.cancelLooting = false
    rafting.isLootingChest = false
    rafting.sessionId = nil
    rafting.deckPart = nil
    rafting.raftModel = nil
    rafting.isCastingOff = false
    rafting.lastCastOffTime = nil
    rafting.visitedSites = {}
    rafting.isDockedState = false
    rafting.currentDockSite = nil
    rafting.incomingRocks = {}
    rafting.isEvadingRock = false
    rafting.lastLootedSite = nil
    rafting.currentSnapshot = nil
    rafting.targetDeckX = 0
    rafting.lastProgressPos = nil
    rafting.lastProgressX = nil
    rafting.lastProgressTime = 0
    rafting.stuckDuration = 0
    rafting.isUnsticking = false
    rafting.unstickDirection = 0
    rafting.unstickStartTime = 0
    rafting.isSelfCorrecting = false
    rafting.abandonedSiteId = nil
    rafting.coveDislodgeUntil = nil
    rafting.isEndingVoyage = false
    rafting.emergencyDocked = false
    rafting.isSailing = false
    rafting.initClientListener()

    local function fail(reason)
        rafting.telemetryEvent("RaftBoardingFailed", { Reason = reason, Deck = rafting.getRaftDeck() ~= nil })
        rafting.releaseMuster()
        rafting.onSessionEnded(reason)
        return false, reason
    end

    for try = 1, rafting.START_TRIES do
        if rafting.onTeam() or not rafting.enabled then break end
        rafting.statusText = "Going to the Harbour launch..."
        rafting.updateCards()
        local part, _, launchCF = rafting.getLaunchTarget()
        local at = part and part.Position or launchCF.Position
        if not root or (root.Position - at).Magnitude > 12 or try > 1 then
            if not caravan.land(launchCF, 30) then return fail("Couldn't reach the Harbour launch") end
        end
        task.wait(1) -- the server has to see the cow there first
        rafting.statusText = "Launching the raft..."
        rafting.updateCards()
        rafting.fireRemoteSafely("Start", nil, 1.0)
        local t0 = os.clock()
        while not rafting.onTeam() and os.clock() - t0 < 10 do task.wait(0.2) end
    end
    if not rafting.onTeam() then return fail("The raft yard didn't launch a raft") end

    rafting.startSteeringLoop()
    rafting.statusText = "Boarding the raft..."
    rafting.updateCards()
    local t0 = os.clock()
    while rafting.enabled and rafting.onTeam() and os.clock() - t0 < rafting.BOARD_LIMIT do
        local status, waited = rafting.serverStatus(), os.clock() - t0
        if status == "Travelling" or status == "Departing" or status == "Docked" then
            rafting.isSailing = true
            rafting.status = "Travelling"
            rafting.statusText = "Voyage underway! Steering engaged..."
            rafting.updateCards()
            return true
        elseif status == "Ready" then
            rafting.fireRemoteSafely("Sail", nil, 2.0)
            if waited > 30 then triggerRaftingCommand("Continue") end
        elseif waited > 14 then
            -- The game's walk aboard got stuck: skip it, then put the cow on the deck ourselves
            rafting.fireRemoteSafely("BoardSkip", nil, 5.0)
            if waited > 22 then ensureCowOnDeck(rafting.getRaftDeck(), 2.0) end
        end
        task.wait(0.3)
    end
    return fail(rafting.enabled and "Boarding failed: never got aboard" or "Voyage start cancelled")
end

-- Leave a session that is still mustering (not under way): only Cancel releases the raft team
function rafting.releaseMuster()
    local lp = Players.LocalPlayer
    local status = rafting.serverStatus()
    if lp and lp:GetAttribute("CowRaftingTeam") ~= nil and (status == nil or status == "Boarding" or status == "Ready") then
        rafting.fireRemoteSafely("Cancel", nil, 1.0)
        local t0 = os.clock()
        while lp:GetAttribute("CowRaftingTeam") ~= nil and os.clock() - t0 < 5 do task.wait(0.25) end
        return lp:GetAttribute("CowRaftingTeam") == nil
    end
    return true
end

function rafting.rescue(oldDeck)
    if root then
        local rPos = root.Position
        local inRiver = (rPos.X > 50) or (rPos.Y < 703.0) or (humanoid and humanoid.FloorMaterial == Enum.Material.Water)
        if inRiver then
            local deck = (not rafting.isEndingVoyage) and (rafting.getRaftDeck() or oldDeck)
            if deck and deck.Parent and (root.Position - deck.Position).Magnitude <= 35.0 then
                placeCowAboveDeck(deck)
                safeNotify({ Title = "Rafting Recovered", Content = "Returned safely to boat deck.", Duration = 3 })
            else
                rafting.teleportToRaftYard()
                safeNotify({ Title = "River Failsafe", Content = "Rescued from river! Returned to dock.", Duration = 3 })
            end
        end
    end
end

function rafting.onSessionEnded(reason)
    rafting.telemetryEvent("SessionEnded", reason)
    rafting.telemetryFlush(true)
    rafting.isSailing = false
    rafting.isEndingVoyage = false
    rafting.cancelLooting = true
    rafting.isLootingChest = false
    rafting.isDockedState = false
    rafting.emergencyDocked = false
    rafting.currentSnapshot = nil
    rafting.status = "Idle"
    rafting.visitedSites = {}
    rafting.currentDockSite = nil
    rafting.lastDepartSite = nil
    rafting.heldRepair = nil
    rafting.targetDeckZ = 0
    rafting.incomingRocks = {}
    rafting.isEvadingRock = false
    rafting.targetDeckX = 0
    rafting.lastSnapshotTime = nil
    rafting.lastProgressPos = nil
    rafting.lastProgressX = nil
    rafting.lastProgressTime = 0
    rafting.stuckDuration = 0
    rafting.isUnsticking = false
    rafting.unstickDirection = 0
    rafting.unstickStartTime = 0
    rafting.isSelfCorrecting = false
    rafting.abandonedSiteId = nil
    rafting.coveDislodgeUntil = nil
    local oldDeck = rafting.deckPart
    rafting.deckPart = nil
    rafting.raftModel = nil
    if not (rafting.autoLoop and rafting.enabled) then
        rafting.stopSteeringLoop()
    end

    -- River rescue failsafe: ensure player is never abandoned in river water
    rafting.rescuing = true -- a voyage isn't over before this is
    task.spawn(function()
        task.wait(0.5)
        rafting.rescue(oldDeck)
        rafting.rescuing = false
    end)

    if reason then
        rafting.statusText = reason
        local now = os.clock()
        if (now - (rafting.lastSessionEndNotify or 0)) > 3.0 then
            rafting.lastSessionEndNotify = now
            safeNotify({ Title = "Rafting Stopped", Content = reason, Duration = 4 })
        end
    else
        rafting.statusText = "Rafting session ended."
    end
    rafting.updateCards()
    rafting.scheduleLoopRestart()
end

-- The one place the auto loop starts the next voyage. Every ending (sea, Return, sinking, death, river rescue)
-- lands here, and a newer call replaces an older one, so an ending reported several times starts one voyage.
-- A start that does not produce a session (logged: the cow died and respawned elsewhere mid-start) is retried.
rafting.LOOP_RETRY_SECONDS = 30
function rafting.scheduleLoopRestart()
    if not (rafting.autoLoop and rafting.enabled) then return end
    local gen = (rafting.loopGen or 0) + 1
    rafting.loopGen = gen
    task.spawn(function()
        local function isCurrent()
            return rafting.loopGen == gen and rafting.autoLoop and rafting.enabled
        end
        task.wait(3)
        -- Until the server closes the session, the cow belongs on the raft: a Return can be refused mid-river,
        -- and the voyage then carries on with steering.
        while isCurrent() do
            local sessionLive = rafting.lastSessionSnapAt and (os.clock() - rafting.lastSessionSnapAt) < 4
            if not sessionLive or rafting.endedSessionId == rafting.sessionId then break end
            task.wait(0.5)
        end
        -- After a death, wait for the respawned character
        while isCurrent() and not (root and root.Parent and humanoid and humanoid.Health > 0) do
            task.wait(0.5)
        end
        if not isCurrent() then return end
        rafting.telemetryEvent("RaftLoopRestart", { Gen = gen })
        local attemptAt = os.clock()
        rafting.startVoyage()
        task.wait(rafting.LOOP_RETRY_SECONDS)
        if isCurrent() and (rafting.sessionSeenAt or 0) < attemptAt then
            rafting.telemetryEvent("RaftLoopRetry", { Gen = gen })
            rafting.scheduleLoopRestart()
        end
    end)
end

function rafting.endVoyage()
    if rafting.goingHome then -- already on the way: callers expect the raft to be home when this returns
        while rafting.goingHome do task.wait(0.2) end
        return
    end
    -- A muster (crew still on shore) needs Cancel, a voyage needs Return
    local team, status = Players.LocalPlayer:GetAttribute("CowRaftingTeam"), rafting.serverStatus()
    local session = rafting.sessionId
    rafting.cancelLooting = true
    if team ~= nil and (status == "Boarding" or status == "Ready") then
        rafting.releaseMuster()
    elseif team ~= nil then
        rafting.goingHome = true
        local ok, err = pcall(rafting.returnToLaunch, team)
        rafting.goingHome = false
        if not ok then rafting.telemetryEvent("RaftReturnError", tostring(err)) end
    end
    -- The server's RaftingEnded event may have closed it already
    if session == nil or rafting.endedSessionId ~= session then rafting.onSessionEnded("Voyage ended. Returned to shore.") end
end

-- RAFT HOME BEGIN (scripts/test_autopilot.py runs this block with stubs)
-- The server only takes the raft back at a shore ("Wait for a shoreline stop.") with the crew on deck. Mid-river the
-- raft steers on to the nearest shore first. Leaving it instead would sink it: the boat would be gone.
rafting.RETURN_LIMIT = 360
function rafting.returnToLaunch(team)
    local lp = Players.LocalPlayer
    local t0, tries = os.clock(), 0
    local wasEnabled = rafting.enabled
    rafting.enabled = true -- keeps the steering going
    rafting.initClientListener()
    while lp:GetAttribute("CowRaftingTeam") == team and os.clock() - t0 < rafting.RETURN_LIMIT do
        local snap = rafting.currentSnapshot
        local x = snap and snap.Frame and snap.Frame.Position.X or 0
        if farm.botCheckActive then
            task.wait(1)
        elseif rafting.serverStatus() == "Docked" or x >= 6590 then
            rafting.cancelLooting = true
            local deck = rafting.getRaftDeck()
            if deck and not rafting.isCowOnDeck(deck) then
                rafting.reboard()
                task.wait(1.5) -- the server has to see the cow aboard
            end
            tries += 1
            rafting.statusText = "Returning to the launch..."
            rafting.telemetryEvent("RaftReturn", { Try = tries, OnDeck = deck ~= nil and rafting.isCowOnDeck(deck) })
            rafting.fireRemoteSafely("Return", nil, 1.0)
            local sent = os.clock()
            while lp:GetAttribute("CowRaftingTeam") == team and os.clock() - sent < 5 do task.wait(0.2) end
        else
            -- Under way: the dock and snapshot handlers may have left the steering off
            rafting.isEndingVoyage, rafting.isDockedState, rafting.isLootingChest = false, false, false
            rafting.status, rafting.isSailing = "Travelling", true
            rafting.statusText = "Heading for the nearest shore to return..."
            rafting.startSteeringLoop()
            rafting.keepAboard()
            task.wait(0.5)
        end
    end
    rafting.enabled = wasEnabled
    if lp:GetAttribute("CowRaftingTeam") ~= team then return true end
    -- Give up on this raft: nothing may wait for it any longer
    rafting.strandedTeam = team
    rafting.telemetryEvent("RaftReturnFailed", { Team = tostring(team) })
    return false
end
-- RAFT HOME END

-- Puts the cow on the raft, wherever it is by now, and holds it there until the deck has loaded
function rafting.reboard()
    local t0 = os.clock()
    while os.clock() - t0 < 15 and rafting.onTeam() and not caravan.blocked() do
        local deck, snap = rafting.getRaftDeck(), rafting.currentSnapshot
        local frame = deck and deck.CFrame or snap and snap.Frame
        if not frame or not root then return false end
        if deck and isCowOnDeck(deck) and caravan.groundAt(root.Position) then return true end
        stopCharacterVelocity()
        root.CFrame = frame * CFrame.new(0, 6, 0)
        caravan.groundAt(frame.Position) -- asks for the area
        task.wait()
    end
    return false
end

-- A cow that died, fell in or was carried off belongs back on a raft that is under way
function rafting.keepAboard()
    local status = rafting.serverStatus()
    if (status ~= "Travelling" and status ~= "Departing") or rafting.isLootingChest or caravan.blocked() or not root then return end
    local deck, snap = rafting.getRaftDeck(), rafting.currentSnapshot
    local frame = deck and deck.CFrame or snap and snap.Frame
    local off = frame and (root.Position - frame.Position).Magnitude or 0
    if off <= 25 then rafting.offDeckAt = nil return end
    rafting.offDeckAt = rafting.offDeckAt or os.clock()
    if os.clock() - rafting.offDeckAt < 3 then return end -- the game lifts a swimming cow back by itself
    rafting.offDeckAt = nil
    rafting.telemetryEvent("RaftReboard", { Off = math.floor(off) })
    rafting.reboard()
end

-- RAFT DOCK BEGIN (scripts/test_autopilot.py runs this block with stubs)
-- Nothing arrives from the server while the raft lies at a shore, so this has its own clock: cast off again when
-- nobody is looting, and go home when the raft doesn't get away
rafting.DOCK_IDLE, rafting.DOCK_TRIES = 12, 4
function rafting.watchDock(run)
    if rafting.serverStatus() ~= "Docked" or rafting.isLootingChest or rafting.isCastingOff then
        if rafting.serverStatus() ~= "Docked" then run.dockTries = 0 end
        run.dockIdleAt = os.clock()
        return
    end
    if os.clock() - (run.dockIdleAt or os.clock()) < rafting.DOCK_IDLE then return end
    run.dockIdleAt = os.clock()
    run.dockTries = (run.dockTries or 0) + 1
    rafting.telemetryEvent("RaftDockIdle", { Try = run.dockTries })
    if run.dockTries > rafting.DOCK_TRIES then
        run.home = "couldn't leave the shore"
    else
        rafting.castOff()
    end
end
-- RAFT DOCK END

-- One whole voyage; returns when the raft is home (or lost) and the cow is free.
--   sites: set of site ids to stop at (nil = the Rafting tab's choice) · oneChest: go home after the first one
--   alive: false = bring the raft home now
-- Returns whether the raft got under way, how it ended, and the number of chests.
rafting.VOYAGE_LIMIT = 1200
function rafting.runVoyage(o)
    local run = { sites = o.sites, chests = 0 }
    rafting.voyage = run
    rafting.autoLoop = false
    local ok, sailed, why = pcall(function()
        if not run.sites then
            rafting.ensureDynamicSites()
            local any = false
            for _, site in ipairs(rafting.allSites or {}) do any = any or rafting.isSiteSelected(site) end
            if not any then run.sites = o.fallback end
        end
        rafting.onChestLooted = function(siteId)
            run.chests += 1
            if o.oneChest and (not run.sites or run.sites[siteId]) then run.home = "chest opened" end
        end
        if rafting.onTeam() then rafting.endVoyage() end -- a raft left over from before
        local started, reason = rafting.startVoyage()
        if not started then return false, reason end
        local t0 = os.clock()
        while rafting.onTeam() do
            if not o.alive() then
                run.home = "stopped"
            elseif not run.home and os.clock() - t0 > rafting.VOYAGE_LIMIT then
                run.home = "time limit"
            end
            if run.home then
                rafting.endVoyage()
                break
            end
            rafting.keepAboard()
            rafting.watchDock(run)
            task.wait(0.5)
        end
        return true, run.home or rafting.statusText
    end)
    local t0 = os.clock()
    while rafting.rescuing and os.clock() - t0 < 40 do task.wait(0.2) end
    rafting.onChestLooted = nil
    rafting.voyage = nil
    rafting.enabled = false
    pcall(rafting.stopSteeringLoop)
    if not ok then return false, "error: " .. tostring(sailed), run.chests end
    return sailed, why, run.chests
end

-- On a raft team the server still holds us to (a raft that would not return doesn't count)
function rafting.onTeam()
    local team = Players.LocalPlayer:GetAttribute("CowRaftingTeam")
    return team ~= nil and team ~= rafting.strandedTeam
end

function rafting.teleportToRaftYard()
    if root and char then
        stopCharacterVelocity()
        local _, _, targetCF = rafting.getLaunchTarget()
        if not caravan.land(targetCF, 30) then return end
        safeNotify({ Title = "Teleported", Content = "Teleported to Fjord Raft Launch Pad.", Duration = 3 })
    end
end

function rafting.teleportToDeck()
    local deck = rafting.getRaftDeck()
    if root and deck then
        placeCowAboveDeck(deck)
        safeNotify({ Title = "Teleported", Content = "Placed safely ~3 studs above raft deck.", Duration = 3 })
    else
        safeNotify({ Title = "Teleport Failed", Content = "Raft deck not found.", Duration = 3 })
    end
end

function rafting.initClientListener()
    if rafting.clientEventConn then return end
    local clientEvent = cowRemotes and cowRemotes:FindFirstChild("ClientEvent")
    if not clientEvent then
        pcall(function()
            local cg = game:GetService("ReplicatedStorage"):WaitForChild("CowGame", 2)
            local rem = cg and cg:WaitForChild("Remotes", 2)
            clientEvent = rem and rem:FindFirstChild("ClientEvent")
        end)
    end
    if clientEvent then
        rafting.clientEventConn = clientEvent.OnClientEvent:Connect(function(eventName, payload)
            rafting.telemetryEvent(eventName, payload)
            if eventName == "RaftingSnapshot" then
                rafting.handleSnapshot(payload)
            elseif eventName == "RaftingPatch" then
                -- Server streams deltas after one full RaftingSnapshot; merge onto a copy, then reuse the snapshot path
                if type(payload) == "table" then
                    local base = rafting.currentSnapshot
                    local merged = {}
                    if base and base.Id == payload.Id then
                        for k, v in pairs(base) do merged[k] = v end
                    end
                    for k, v in pairs(payload) do
                        if k ~= "Removed" then merged[k] = v end
                    end
                    -- Hub reloaded mid-river: the full snapshot was missed, the player attribute still has the status
                    if merged.Status == nil then merged.Status = Players.LocalPlayer:GetAttribute("CowRaftingStatus") end
                    if type(payload.Removed) == "table" then
                        for _, k in ipairs(payload.Removed) do merged[k] = nil end
                    end
                    rafting.handleSnapshot(merged)
                end
            elseif eventName == "RaftingBoard" then
                rafting.handleBoarding(payload)
            elseif eventName == "RaftingEnded" then
                rafting.endedSessionId = rafting.sessionId
                rafting.onSessionEnded("Rafting session ended on server.")
            elseif eventName == "RaftingSinking" then
                rafting.endedSessionId = rafting.sessionId
                rafting.onSessionEnded("Raft sank! Session ended.")
            elseif eventName == "HobgoblinRock" then
                rafting.handleHobgoblinRock(payload)
            elseif eventName == "HobgoblinLanded" then
                rafting.handleHobgoblinLanded(payload)
            elseif eventName == "TeamChestSnapshot" then
                if payload and payload.Chests then
                    rafting.teamChests = payload.Chests
                    rafting.teamChestSite = payload.SiteId
                    if payload.SiteId then
                        rafting.chestSnapshots = rafting.chestSnapshots or {}
                        rafting.chestSnapshots[payload.SiteId] = payload
                    end
                end
            elseif eventName == "TeamChestReward" then
                if payload and payload.Id then
                    rafting.chestRewards = rafting.chestRewards or {}
                    rafting.chestRewards[payload.Id] = true
                end
            elseif eventName == "TeamChestClear" then
                rafting.teamChests = nil
                rafting.teamChestSite = nil
            elseif eventName == "RaftingNotice" or eventName == "WeatherEvent" or eventName == "RiverHazard" or eventName == "HazardWarning" then
                if payload and typeof(payload.Text) == "string" then
                    if rafting.CHEST_RETRY_NOTICES[payload.Text] or rafting.CHEST_DONE_NOTICES[payload.Text] or rafting.CHEST_ABORT_NOTICES[payload.Text] then
                        rafting.lastChestNotice = payload.Text
                    elseif string.find(payload.Text, "Hobgoblin") then
                        rafting.statusText = "Hobgoblins spotted on cliffs! Evasion armed."
                    else
                        rafting.statusText = "Weather / river threat detected! Evasion armed."
                    end
                    rafting.updateCards()
                end
            end
        end)
        table.insert(rafting.connections, rafting.clientEventConn)
    end
end

function rafting.startSteeringLoop()
    if rafting.heartbeatConn or rafting.renderSteppedConn then return end
    rafting.lastStepTime = os.clock()

    if humanoid then
        if rafting.diedConn then pcall(function() rafting.diedConn:Disconnect() end) end
        rafting.diedConn = humanoid.Died:Connect(function()
            rafting.onSessionEnded("Player died. Automated rafting stopped.")
        end)
        table.insert(rafting.connections, rafting.diedConn)
    end

    rafting.heartbeatConn = RunService.Heartbeat:Connect(function(dt)
        if rafting.enabled then
            local ok, err = pcall(rafting.stepSteering, dt)
            -- An error here silently stops the steering, so record each distinct one
            if not ok and tostring(err) ~= rafting.lastStepError then
                rafting.lastStepError = tostring(err)
                rafting.telemetryEvent("RaftStepError", rafting.lastStepError)
            end
        end
    end)
    table.insert(rafting.connections, rafting.heartbeatConn)

    rafting.renderSteppedConn = RunService.RenderStepped:Connect(function(dt)
        if rafting.enabled then
            pcall(rafting.stepSteeringAnimation, dt)
        end
    end)
    table.insert(rafting.connections, rafting.renderSteppedConn)
end

function rafting.stopSteeringLoop()
    if rafting.diedConn then
        pcall(function() rafting.diedConn:Disconnect() end)
        rafting.diedConn = nil
    end
    if rafting.isBoosting then
        rafting.isBoosting = false
        rafting.nextBoostAt = 0
        local rem = rafting.getRemote()
        if rem then pcall(function() rem:FireServer("BoostRelease") end) end
    end
    if VirtualInput and VirtualInput.SendKeyEvent then
        pcall(function()
            VirtualInput:SendKeyEvent(false, Enum.KeyCode.A, false, game)
            VirtualInput:SendKeyEvent(false, Enum.KeyCode.D, false, game)
        end)
        rafting.lastSteerKey = nil
    end
    if rafting.heartbeatConn then
        pcall(function() rafting.heartbeatConn:Disconnect() end)
        rafting.heartbeatConn = nil
    end
    if rafting.renderSteppedConn then
        pcall(function() rafting.renderSteppedConn:Disconnect() end)
        rafting.renderSteppedConn = nil
    end
    if root then pcall(function() root.Anchored = false end) end
    if humanoid then
        pcall(function()
            humanoid:Move(Vector3.zero, false)
            humanoid.AutoRotate = true
        end)
    end
end

function rafting.cleanup()
    rafting.enabled = false
    rafting.autoLoop = false
    rafting.visitedSites = {}
    rafting.isDockedState = false
    rafting.currentDockSite = nil
    rafting.teamChests = nil
    rafting.teamChestSite = nil
    rafting.lastLootedChestId = nil
    rafting.isCastingOff = false
    rafting.incomingRocks = {}
    rafting.isEvadingRock = false
    rafting.stopSteeringLoop()
    if root then pcall(function() root.Anchored = false end) end
    if humanoid then
        pcall(function()
            humanoid:Move(Vector3.zero, false)
            humanoid.AutoRotate = true
        end)
    end
    for _, conn in ipairs(rafting.connections) do
        if conn and conn.Disconnect then
            pcall(function() conn:Disconnect() end)
        end
    end
    table.clear(rafting.connections)
    rafting.clientEventConn = nil
    rafting.heartbeatConn = nil
    rafting.renderSteppedConn = nil
    rafting.currentSnapshot = nil
    rafting.deckPart = nil
    rafting.raftModel = nil
end
_G.CowHubRaftingCleanup = rafting.cleanup

-- @file 58-ui-rafting.lua
-- ==========================
-- UI SETUP: Fjord Rafting Tab
-- ==========================
do
    local RaftingTab = tabs.Rafting

    RaftingTab:CreateSection({ Name = "Live Voyage Telemetry" })

    local initialRaftStatusTitle = "Fjord Rafting: Idle at Raft Yard"
    local initialRaftStatusBody = "Rafting inactive. Click 'Start Rafting Voyage' to begin."
    if RaftingTab.CreateText then
        pcall(function()
            rafting.statusCard = RaftingTab:CreateText({
                name = initialRaftStatusTitle,
                text = initialRaftStatusBody
            })
        end)
    end
    if not rafting.statusCard and RaftingTab.CreateParagraph then
        pcall(function()
            rafting.statusCard = RaftingTab:CreateParagraph({
                Title = initialRaftStatusTitle,
                Content = initialRaftStatusBody
            })
        end)
    end

    local initialTelemTitle = "Raft Telemetry | HP: --/-- | Energy: --/--"
    local initialTelemBody = "Speed: 0.0 kts | Steering: 0.00 | Pos: N/A\nReach: Harbour | Boosting: false | Adrift: false"
    if RaftingTab.CreateText then
        pcall(function()
            rafting.telemetryCard = RaftingTab:CreateText({
                name = initialTelemTitle,
                text = initialTelemBody
            })
        end)
    end
    if not rafting.telemetryCard and RaftingTab.CreateParagraph then
        pcall(function()
            rafting.telemetryCard = RaftingTab:CreateParagraph({
                Title = initialTelemTitle,
                Content = initialTelemBody
            })
        end)
    end

    RaftingTab:CreateSection({ Name = "Session Controls" })

    RaftingTab:CreateToggle({
        Name = "Enable Automated Rafting",
        CurrentValue = false,
        Flag = "Toggle_Rafting_Enabled",
        Callback = function(Value)
            rafting.enabled = Value
            rafting.telemetryEvent("RaftAutoPilot", { Enabled = Value, Status = rafting.status })
            if Value then
                rafting.cancelLooting = false
                rafting.isEndingVoyage = false
                rafting.lastStepOkAt = nil
                rafting.initClientListener()
                rafting.startSteeringLoop()
                Window:Notify({ Title = "Rafting Auto-Pilot", Content = "Auto-Pilot enabled. Raft will steer along the selected route.", Duration = 3 })
            else
                rafting.stopSteeringLoop()
            end
            rafting.updateCards()
        end,
    })

    RaftingTab:CreateToggle({
        Name = "Auto-Loop Voyages (Repeat Runs)",
        CurrentValue = false,
        Flag = "Toggle_Rafting_AutoLoop",
        Callback = function(Value)
            rafting.autoLoop = Value
        end,
    })

    do
        local row = RaftingTab:CreateGroup()
        row:CreateButton({
            Name = "Start Rafting Voyage",
            Callback = function()
                task.spawn(rafting.startVoyage)
            end,
        })

        row:CreateButton({
            Name = "Sail Now / Cast Off",
            Callback = function()
                rafting.castOff()
                Window:Notify({ Title = "Sailing", Content = "Cast off signal sent!", Duration = 3 })
            end,
        })

        row:CreateButton({
            Name = "Return to Shore / Dock",
            Callback = function()
                rafting.endVoyage()
            end,
        })
    end

    RaftingTab:CreateSection({ Name = "Route Navigation Settings" })

    RaftingTab:CreateDropdown({
        Name = "Rafting Route Profile",
        Options = {
            "Leftmost Clearings & Caves (Far-North / Left-Left-Forward)",
            "Hybrid Dynamic Explorer (Custom Selection)",
            "Clearing & Chest Explorer (All Clearings)",
            "North Channels (Caves & Drops)",
            "South Channels (Scenic & Clearings)",
            "Fast Sea Run (Center/Direct)"
        },
        CurrentOption = {"Hybrid Dynamic Explorer (Custom Selection)"},
        Flag = "Dropdown_Rafting_Route",
        Callback = function(Option)
            local chosen = type(Option) == "table" and Option[1] or Option
            rafting.route = chosen or "Hybrid Dynamic Explorer (Custom Selection)"
            rafting.updateCards()
        end,
    })

    RaftingTab:CreateSection({ Name = "Target Sites Selection by Level & River Bank" })

    RaftingTab:CreateDropdown({
        Name = "Zone 1: Level 1 Sites (Upper Fjord - Reach 1)",
        Options = {
            "[Left] Clearing 01 (Level 1, North Bank)",
            "[Left] Cubby 01 Cave (Level 1, North Bank)",
            "[Right] Cubby 02 Cave (Level 1, South Bank)",
            "[Right] Clearing 02 (Level 1, South Bank)"
        },
        CurrentOption = {
            "[Right] Clearing 02 (Level 1, South Bank)"
        },
        MultipleOptions = true,
        Flag = "Dropdown_Rafting_Zone1",
        Callback = function(Options)
            rafting.updateZoneSites(1, Options)
        end,
    })

    RaftingTab:CreateDropdown({
        Name = "Zone 2: Level 2 Sites (Mid-Fjord Canyon - Reach 3)",
        Options = {
            "[Left] Clearing 03 (Level 2, North Bank)",
            "[Center] Cubby 03 Cave (Level 2, Center/South Bank)",
            "[Right] Clearing 04 (Level 2, South Bank)"
        },
        CurrentOption = {
            "[Left] Clearing 03 (Level 2, North Bank)",
            "[Right] Clearing 04 (Level 2, South Bank)"
        },
        MultipleOptions = true,
        Flag = "Dropdown_Rafting_Zone2",
        Callback = function(Options)
            rafting.updateZoneSites(2, Options)
        end,
    })

    RaftingTab:CreateDropdown({
        Name = "Zone 3: Level 3 Delta Sites (Lower Fjord - Reach 5)",
        Options = {
            "[Far-Left] Clearing 05 (Level 3, North 1 Channel)",
            "[Left] Cubby 04 Cave (Level 3, North 2 Channel)",
            "[Mid-Left] Clearing 06 (Level 3, North-Center Channel)",
            "[Mid-Right] Clearing 07 (Level 3, South-Center Channel)",
            "[Far-Right] Clearing 08 (Level 3, South 1 Channel)"
        },
        CurrentOption = {
            "[Far-Left] Clearing 05 (Level 3, North 1 Channel)",
            "[Mid-Left] Clearing 06 (Level 3, North-Center Channel)",
            "[Mid-Right] Clearing 07 (Level 3, South-Center Channel)",
            "[Far-Right] Clearing 08 (Level 3, South 1 Channel)"
        },
        MultipleOptions = true,
        Flag = "Dropdown_Rafting_Zone3",
        Callback = function(Options)
            rafting.updateZoneSites(3, Options)
        end,
    })

    RaftingTab:CreateDropdown({
        Name = "Zone 4: Level 4 Terminus Sites (Delta Terminus - Reach 7 & Caves)",
        Options = {
            "[Left] Cubby 05 Cave (Level 4, North 1 Channel)",
            "[Mid-Left] Clearing 09 (Level 4, North 2 Channel)",
            "[Mid-Left] Clearing 10 (Level 4, North 2 Channel)",
            "[Mid-Right] Cave 11 (Level 4, South 2 Channel)",
            "[Far-Right] Cave 12 (Level 4, South Terminus)"
        },
        CurrentOption = {
            "[Mid-Left] Clearing 09 (Level 4, North 2 Channel)",
            "[Mid-Left] Clearing 10 (Level 4, North 2 Channel)"
        },
        MultipleOptions = true,
        Flag = "Dropdown_Rafting_Zone4",
        Callback = function(Options)
            rafting.updateZoneSites(4, Options)
        end,
    })

    do
        local row = RaftingTab:CreateGroup()
        row:CreateButton({
            Name = "Select All Sites (All 4 Zones)",
            Callback = function()
                rafting.selectAllSites = true
                rafting.selectAllClearings = false
                if rafting.allSites then
                    local combined = {}
                    for _, s in ipairs(rafting.allSites) do
                        combined[s.Id] = true
                    end
                    rafting.selectedClearings = combined
                end
                rafting.updateCards()
            end,
        })

        row:CreateButton({
            Name = "Clear All Sites (All 4 Zones)",
            Callback = function()
                rafting.selectAllSites = false
                rafting.selectAllClearings = false
                rafting.selectedClearings = {}
                rafting.selectedByZone = { [1] = {}, [2] = {}, [3] = {}, [4] = {} }
                rafting.updateCards()
            end,
        })
    end

    ui.optionDropdown(RaftingTab, "Voyage Options", "Dropdown_RaftVoyageOptions", {
        { label = "Auto-Continue", default = true, fn = function(Value)
            rafting.autoContinueFromDock = Value
        end },
        { label = "Collect All Chests", default = true, fn = function(Value)
            rafting.collectAllLootChests = Value
            rafting.updateCards()
        end },
    })

    RaftingTab:CreateSection({ Name = "Automation & Safety" })

    ui.optionDropdown(RaftingTab, "Safety Options", "Dropdown_RaftSafety", {
        { label = "Natural Mode (no teleports)", default = false, fn = function(Value)
            rafting.naturalMode = Value
            rafting.updateCards()
        end },
        { label = "Auto-Recover", default = true, fn = function(Value)
            rafting.autoRecoverOverboard = Value
        end },
        { label = "Auto-Boost", default = true, fn = function(Value)
            rafting.autoBoost = Value
        end },
        { label = "Auto-Evade", default = true, fn = function(Value)
            rafting.autoEvadeHobgoblins = Value
        end },
        { label = "Auto-Repair Beams", default = true, fn = function(Value)
            rafting.autoRepair = Value
        end },
    })

    -- STAGING ONLY BEGIN
    RaftingTab:CreateSlider({
        Name = "Min Stamina to Boost (%)",
        Range = {10, 90},
        Increment = 5,
        Suffix = "%",
        CurrentValue = rafting.minBoostStamina,
        Flag = "Slider_Rafting_MinBoostStamina",
        Callback = function(Value)
            rafting.minBoostStamina = Value
        end,
    })

    RaftingTab:CreateSlider({
        Name = "Emergency Return Health",
        Range = {10, 80},
        Increment = 5,
        Suffix = " HP",
        CurrentValue = rafting.emergencyReturnHp,
        Flag = "Slider_Rafting_EmergencyReturnHp",
        Callback = function(Value)
            rafting.emergencyReturnHp = Value
        end,
    })

    RaftingTab:CreateSlider({
        Name = "Dock Stop Delay (Seconds)",
        Range = {2, 30},
        Increment = 1,
        Suffix = "s",
        CurrentValue = rafting.dockMaxWaitSeconds,
        Flag = "Slider_Rafting_DockWait",
        Callback = function(Value)
            rafting.dockMaxWaitSeconds = Value
        end,
    })
    -- STAGING ONLY END
end

-- @file 60-caravan.lua
-- ==========================
-- CARAVAN RAID (Plan 1.3; proven in luascripts/caravan_autofarm.lua, UAT runs 1-5)
-- Scare the guide with moos until it stops, hold-kick every crate, graze one barrel at a time,
-- close the crate reveal, then hand the character back. While caravan.active is set the
-- heartbeat farms, grass chomp and the store teleport all stand down.
-- ==========================
do
    local CollectionService = game:GetService("CollectionService")
    local caravanShared = cowGame:FindFirstChild("Shared")
    local function sharedModule(name)
        local m = caravanShared and caravanShared:FindFirstChild(name)
        if not m then return nil end
        local ok, res = pcall(require, m)
        return ok and res or nil
    end

    caravan.CONFIG = {
        LOOP_DT = 0.1,
        MOO_INTERVAL = 1.6,      -- client cooldown 1.5 s; server bucket 2 cap / 0.667 per s
        KICK_INTERVAL = 0.4,     -- server bucket 4 cap / 3 per s
        KICK_KEEP = 0.4,         -- InputController:_updateKickHold sends "Keep" every 0.4 s
        KICK_HOLD_CONFIRM = 1,   -- hold dropped if CowKickHolding isn't set after 1 s
        KICK_HOLD_MAX = 8,
        KICK_RETRY = 1.5,
        GUIDE_LEAD = 3,          -- walk this far ahead of the guide; CloseRadius 4 gives +2 per moo
        TARGET_SCAN = 0.25,
        REVEAL_RETRY = 1,
        SCARE_RADIUS = 14,       -- Intimidation.Radius 15
        ACT_REACH = 5,
        SCARE_SECONDS = 60,      -- 600 fear at 19 per 1.6 s
        LOOT_MIN = 20,           -- a stopped caravan is worth walking to with this many seconds of loot left
        HOME_SECONDS = 120,      -- longest walk back to the interrupted farm
        BARN_POS = Vector3.new(-528, 705, 610), -- inside CowWorld.SafetyVolumes.Barn (z 579-674), which sets CowInBarn
        GRUMPY_MISSES = 3,
        GRUMPY_UNANSWERED = 5,   -- in-range Grumpy sends with no Fear rise -> plain Moo
        FEAR_LOG_INTERVAL = 5,
        LOG_FOLDER = "cowhub/caravanlogs",
    }
    local CFG = caravan.CONFIG
    caravan.NUM_ATTRS = { "EventId", "StartAt", "EndsAt", "Speed", "StopDistance", "StoppedAt", "LootEndsAt", "GoneAt", "LeftAt", "Fear", "FearAt" }
    caravan.KINDS = {
        Started = true, FrightSoon = true, Stopped = true, Escaped = true, PackedUp = true,
        Fright = true, FrightMissed = true, Loot = true, CrateOpened = true, Crate = true,
    }
    caravan.Config = sharedModule("CaravanConfig")
    caravan.Rules = sharedModule("CaravanRules")
    caravan.Route = sharedModule("CaravanRoute")

    caravan.debug = false
    caravan.grumpyState = "unknown" -- unknown / ok / rejected
    caravan.grumpyMisses = 0
    caravan.grumpyUnanswered = 0
    caravan.grumpyFear0 = 0
    caravan.lastMooStyle = nil
    caravan.hold = nil              -- { part, since, lastKeep } during a held kick
    caravan.kickBackoff = 0
    caravan.kickId = 100000         -- above the game's own RequestId counter
    caravan.savedCF = nil
    caravan.reface = false
    caravan.barrelLock = nil
    caravan.crates, caravan.barrels = {}, {}
    caravan.routes = {}
    caravan.folder = nil
    caravan.lastPhase, caravan.lastEventId = nil, nil
    caravan.lastMoo, caravan.lastKick, caravan.lastScan, caravan.lastReveal, caravan.lastFearLog = 0, 0, 0, 0, 0
    caravan.status = "Idle"
    caravan.stats = { caravans = 0, stopped = 0, moos = 0, frights = 0, missed = 0, kicks = 0, kickOk = 0, kickBad = 0, opened = 0, skins = 0, bites = 0, grazeOk = 0, grazeBad = 0, loot = 0 }
    caravan.logFile, caravan.logBuf, caravan.lastFlush = nil, {}, 0

    function caravan.serverNow()
        return workspace:GetServerTimeNow()
    end

    function caravan.root()
        local r = resolveRoot(resolveCharacter())
        return (r and r:IsA("BasePart")) and r or nil
    end

    function caravan.humanoid()
        return resolveHumanoid(resolveCharacter())
    end

    function caravan.flatDist(a, b)
        local dx, dz = a.X - b.X, a.Z - b.Z
        return math.sqrt(dx * dx + dz * dz)
    end

    -- For the other farms (barn trip, mining). The caravan farm itself only walks.
    function caravan.teleport(cf)
        local r = caravan.root()
        if not r then return end
        setRootCFrame(cf, r)
        hub.ground.heldAt = os.clock()
        pcall(function()
            r.AssemblyLinearVelocity = Vector3.zero
            r.AssemblyAngularVelocity = Vector3.zero
        end)
    end

    -- CARAVAN LAND BEGIN (scripts/test_autopilot.py runs this block with stubs)
    -- Teleport and hold the cow there until the ground under it has loaded. Waits for the cow itself to load
    -- first. False = the cow died, was stopped or the ground never came; it is not moved any further then.
    function caravan.land(cf, timeout)
        local t0 = os.clock()
        while caravan.loading() and os.clock() - t0 < 60 do task.wait(0.2) end
        t0 = os.clock()
        while os.clock() - t0 < (timeout or 60) do
            if caravan.blocked() then return false end
            caravan.teleport(cf)
            if caravan.groundAt(cf.Position) then return true end
            task.wait()
        end
        return false
    end
    -- CARAVAN LAND END

    function caravan.teleportBarn()
        return caravan.land(CFrame.new(CFG.BARN_POS))
    end

    function caravan.blocked()
        if farm.botCheckActive then return "bot check" end
        local c = resolveCharacter()
        for _, a in ipairs(chomp.BLOCK_ATTRS) do
            if plr:GetAttribute(a) == true or (c and c:GetAttribute(a) == true) then return a end
        end
        local h = caravan.humanoid()
        if not h or h.Health <= 0 then return "dead" end
        if caravan.loading() then return "cow is still loading" end
        return nil
    end

    function caravan.fire(name, ...)
        local rem = cowRemotes:FindFirstChild(name)
        if not rem then return false end
        local args = table.pack(...)
        return (pcall(function() rem:FireServer(table.unpack(args, 1, args.n)) end))
    end

    -- ---------- Debug log (JSONL in cowhub/caravanlogs) ----------
    -- Own sanitizer: the chomp debug helpers are staging-only (removed on promote)
    function caravan.sanitize(v, depth)
        local t = typeof(v)
        if t == "nil" or t == "boolean" or t == "string" then return v end
        if t == "number" then return (v ~= v or v == math.huge or v == -math.huge) and tostring(v) or v end
        if t == "Instance" then
            local ok, n = pcall(v.GetFullName, v)
            return ok and n or tostring(v)
        end
        if t == "table" then
            if depth >= 4 then return "<table>" end
            local out = {}
            for k, x in pairs(v) do out[tostring(k)] = caravan.sanitize(x, depth + 1) end
            return out
        end
        return tostring(v)
    end

    function caravan.log(kind, data)
        if not caravan.debug or not writefile then return end
        if not caravan.logFile then
            pcall(function()
                if makefolder then
                    if not (isfolder and isfolder("cowhub")) then pcall(makefolder, "cowhub") end
                    if not (isfolder and isfolder(CFG.LOG_FOLDER)) then pcall(makefolder, CFG.LOG_FOLDER) end
                end
                local name = CFG.LOG_FOLDER .. "/caravan_" .. os.date("%Y%m%d_%H%M%S") .. ".jsonl"
                writefile(name, "")
                caravan.logFile = name
            end)
            if not caravan.logFile then return end
        end
        local ok, line = pcall(HttpService.JSONEncode, HttpService, {
            t = math.floor(caravan.serverNow() * 1000) / 1000, k = kind, d = caravan.sanitize(data, 0),
        })
        if ok then table.insert(caravan.logBuf, line) end
    end

    function caravan.flushLog(force)
        if not caravan.logFile or #caravan.logBuf == 0 then return end
        local now = os.clock()
        if not force and now - caravan.lastFlush < 1 then return end
        caravan.lastFlush = now
        local chunk = table.concat(caravan.logBuf, "\n") .. "\n"
        table.clear(caravan.logBuf)
        pcall(function()
            if appendfile then
                appendfile(caravan.logFile, chunk)
            else
                writefile(caravan.logFile, (readfile and readfile(caravan.logFile) or "") .. chunk)
            end
        end)
    end

    -- ---------- Caravan state (CowGame.CaravanState attributes) ----------
    local function decode(v)
        if type(v) ~= "string" or v == "" then return nil end
        local ok, res = pcall(HttpService.JSONDecode, HttpService, v)
        return ok and res or nil
    end

    function caravan.readState()
        local f = caravan.folder
        if not f or not f.Parent then
            f = cowGame:FindFirstChild("CaravanState") -- the folder can be recreated
            caravan.folder = (f and f:IsA("Folder")) and f or nil
            f = caravan.folder
            if not f then return nil end
        end
        local st = {
            Phase = f:GetAttribute("Phase"),
            Kind = f:GetAttribute("Kind") or "Supply",
            Route = f:GetAttribute("Route"),
        }
        for _, k in ipairs(caravan.NUM_ATTRS) do
            local v = f:GetAttribute(k)
            st[k] = type(v) == "number" and v or nil
        end
        local kind = caravan.Config and caravan.Config.Kind and caravan.Config.Kind(st.Kind)
        st.Goal = (kind and kind.GuideGoal) or 1000
        st.Active = (st.Phase == "OnRoad" or st.Phase == "Stopped") and st.EventId ~= nil
        return st
    end

    -- The road of this caravan: { Points, Lengths, Length }, a point every 2 studs
    function caravan.getRoute(st)
        local Rules, Route = caravan.Rules, caravan.Route
        if not (Rules and Route and type(st.Route) == "string") then return nil end
        local route = caravan.routes[st.Route]
        if not route then
            local ok, built = pcall(Route.Build, st.Route)
            if not ok then return nil end
            route = built
            caravan.routes[st.Route] = route
        end
        return route
    end

    -- Same math the client uses to place the convoy (CaravanController:_distance / _pose)
    function caravan.routePose(st, lead)
        local route = caravan.getRoute(st)
        if not route then return nil end
        local ok, cf = pcall(caravan.Rules.Pose, route, caravan.guideDist(route, st, caravan.serverNow()) + (lead or 0))
        return ok and cf or nil
    end

    -- CARAVAN ROAD BEGIN (scripts/test_autopilot.py runs this block with stubs)
    -- Studs along the road where the guide is at server time `at`
    function caravan.guideDist(route, st, at)
        if st.Phase == "OnRoad" and st.StartAt and st.Speed then
            return caravan.Rules.Travelled(route, st.StartAt, st.Speed, at)
        end
        return st.StopDistance or 0
    end

    -- Where a cow at `pos` should join the road to get `goal` studs along it: point index and studs to walk.
    -- Off-road studs count double, so it takes the road unless that is a real detour
    function caravan.joinRoad(route, pos, goal)
        local best, bestCost = 1, math.huge
        for i, p in ipairs(route.Points) do
            local cost = 2 * caravan.flatDist(pos, p) + math.abs(route.Lengths[i] - goal)
            if cost < bestCost then best, bestCost = i, cost end
        end
        return best, bestCost
    end

    -- Can the cow walk there in time to scare the guide (or, once stopped, to loot)?
    function caravan.canReach(st, from, speed)
        local route = caravan.getRoute(st)
        if not route then return false end
        local onRoad, now = st.Phase == "OnRoad", caravan.serverNow()
        local left = (onRoad and st.EndsAt or st.LootEndsAt or now) - now - (onRoad and CFG.SCARE_SECONDS or CFG.LOOT_MIN)
        for t = 5, left, 5 do
            local _, studs = caravan.joinRoad(route, from, caravan.guideDist(route, st, now + t))
            if studs <= speed * t then return true end
        end
        return false
    end
    -- CARAVAN ROAD END

    -- Where the walk would start: a raid, the mine and the smithy put the cow back first
    function caravan.startPos()
        if fieldraid.inRaid() or plr:GetAttribute("CowFieldRaidRewardRoom") then return fieldraid.CAMP_POS end
        if autopilot.mine.running and autopilot.mine.home then return autopilot.mine.home.Position end
        if autopilot.gear.running and autopilot.gear.home then return autopilot.gear.home.Position end
        if fieldraid.smith.returnCF then return fieldraid.smith.returnCF.Position end
        local r = caravan.root()
        return r and r.Position
    end

    -- One step along the road toward `goal` studs, sprinting
    function caravan.walkRoad(route, goal, now)
        local r = caravan.root()
        if not r then return end
        local i = caravan.joinRoad(route, r.Position, goal)
        local target = route.Points[i]
        if caravan.flatDist(r.Position, target) <= 8 then
            local at = route.Lengths[i]
            target = caravan.Rules.Sample(route, at + math.clamp(goal - at, -12, 12))
        end
        fieldraid.travel(target, now, true)
    end

    function caravan.halt(now)
        fieldraid.stopWalk()
        fieldraid.setSprint(false, now)
        fieldraid.stuckPos = nil -- standing still on purpose is not being stuck
    end

    -- Back to the farm the caravan interrupted, on foot. The raid farm finds its own way to camp. True while walking
    function caravan.walkHome(now)
        local r, home = caravan.root(), caravan.savedCF and caravan.savedCF.Position
        if not r or not home or fieldraid.auto then return false end
        caravan.homeSince = caravan.homeSince or now
        local d = caravan.flatDist(r.Position, home)
        if d < 6 or now - caravan.homeSince > CFG.HOME_SECONDS then return false end
        local route = caravan.lastRoute
        if route and d > 60 then
            local exit, exitD = 1, math.huge -- road point nearest to home
            for i, p in ipairs(route.Points) do
                local off = caravan.flatDist(home, p)
                if off < exitD then exit, exitD = i, off end
            end
            if caravan.flatDist(r.Position, route.Points[exit]) > 12 and exitD < d then
                caravan.walkRoad(route, route.Lengths[exit], now)
                return true
            end
        end
        fieldraid.travel(home, now, true)
        return true
    end

    function caravan.guidePos(st)
        local convoy = workspace:FindFirstChild("CaravanConvoy")
        local guide = convoy and convoy:FindFirstChild("CaravanGuide", true)
        local hrp = guide and guide:FindFirstChild("HumanoidRootPart")
        if hrp and hrp:IsA("BasePart") then return hrp.Position, "model" end
        local cf = caravan.routePose(st)
        if cf then return cf.Position, "route" end
        return nil, "none"
    end

    -- Wool, Dye, Crazy Coal and event items; Wheat, Apples and Pumpkins (FoodKind) are left alone
    function caravan.isMaterial(barrel)
        local goods = caravan.Config and caravan.Config.Goods
        local good = goods and goods[barrel:GetAttribute("Goods")]
        return not (good and good.FoodKind)
    end

    -- Open targets exactly as CaravanController shows them to the local player
    function caravan.scanTargets()
        local barrels, crates = {}, {}
        for _, p in ipairs(CollectionService:GetTagged("CowBiteTarget")) do
            if p:IsA("BasePart") and p:GetAttribute("CowBiteTargetKind") == "CaravanBarrel"
                and p:GetAttribute("Available") == true
                and (tonumber(p:GetAttribute("PortionsRemaining")) or 0) > 0 and caravan.isMaterial(p) then
                table.insert(barrels, p)
            end
        end
        local convoy = workspace:FindFirstChild("CaravanConvoy")
        if convoy then
            for _, d in ipairs(convoy:GetDescendants()) do
                if d:IsA("BillboardGui") and d.Name == "CrateKickPrompt" and d.Enabled
                    and d.Adornee and d.Adornee:IsA("BasePart") then
                    table.insert(crates, d.Adornee)
                end
            end
        end
        caravan.barrels, caravan.crates = barrels, crates
    end

    -- ---------- Server replies: ClientEvent("Caravan" | "KickEmote" | "GrazeResult", payload) ----------
    function caravan.onClientEvent(name, a)
        if type(a) ~= "table" then return end
        if name == "KickEmote" then
            if type(a.RequestId) == "number" and a.RequestId >= 100000 then
                local s = caravan.stats
                if a.Ok == true then s.kickOk += 1 else s.kickBad += 1 end
                caravan.log("kick_result", a)
            end
            return
        end
        if name == "GrazeResult" then
            if type(a.NodeId) == "string" and string.match(a.NodeId, "^Caravan%d+_B%d+$") then
                if a.Accepted == true then
                    caravan.stats.grazeOk += 1
                else
                    caravan.stats.grazeBad += 1
                    if a.Reason == "OutsideCone" then caravan.reface = true end
                    caravan.log("graze_rejected", { node = a.NodeId, reason = a.Reason })
                end
            end
            return
        end
        if name ~= "Caravan" or not caravan.KINDS[a.Kind] then return end
        local s = caravan.stats
        local mine = tostring(a.ActorId) == tostring(plr.UserId)
        if a.Kind == "Fright" and mine then
            s.frights += 1
            caravan.grumpyUnanswered = 0
            if a.Action == "GrumpyMoo" then
                caravan.grumpyState, caravan.grumpyMisses = "ok", 0
            elseif a.Action == "Moo" and caravan.lastMooStyle == "GrumpyMoo" and caravan.grumpyState == "unknown" then
                caravan.grumpyMisses += 1
                if caravan.grumpyMisses >= CFG.GRUMPY_MISSES then
                    caravan.grumpyState = "rejected"
                    caravan.log("grumpy_rejected", { why = "credited_as_moo" })
                end
            end
        elseif a.Kind == "FrightMissed" then
            s.missed += 1
        elseif a.Kind == "CrateOpened" and mine then
            s.opened += 1
        elseif a.Kind == "Loot" then
            s.loot += 1
        elseif a.Kind == "Crate" then
            s.skins += 1
        end
        if not (a.Kind == "Fright" and not mine) then caravan.log("in", { mine = mine, payload = a }) end
    end

    -- ---------- Moo (Grumpy, falling back to plain Moo if the server doesn't credit it) ----------
    function caravan.tryMoo(now, st)
        if now - caravan.lastMoo < CFG.MOO_INTERVAL then return end
        caravan.lastMoo = now
        local grumpy = caravan.grumpyState ~= "rejected"
        local ok
        if grumpy then
            ok = caravan.fire("MooRequest", "Grumpy")
            if caravan.grumpyState == "unknown" and st then
                local fear = st.Fear or 0
                if caravan.grumpyUnanswered == 0 then caravan.grumpyFear0 = fear end
                caravan.grumpyUnanswered += 1
                if caravan.grumpyUnanswered > CFG.GRUMPY_UNANSWERED then
                    if fear <= caravan.grumpyFear0 then
                        caravan.grumpyState = "rejected"
                        caravan.log("grumpy_rejected", { why = "no_fear_rise", fear = fear })
                    end
                    caravan.grumpyUnanswered = 0
                end
            end
        else
            ok = caravan.fire("MooRequest")
        end
        caravan.lastMooStyle = grumpy and "GrumpyMoo" or "Moo"
        if ok then caravan.stats.moos += 1 end
    end

    -- Walk up to a part of the stopped caravan. True once within reach, facing it
    function caravan.approach(part, st, now)
        local r = caravan.root()
        if not r then return false end
        local d = caravan.flatDist(r.Position, part.Position)
        if d > CFG.ACT_REACH then
            local route = d > 40 and caravan.getRoute(st)
            if route then
                caravan.walkRoad(route, st.StopDistance or 0, now)
            else
                fieldraid.travel(part.Position, now, true)
            end
            caravan.reface = true
            return false
        end
        caravan.halt(now)
        if caravan.reface then
            fieldraid.face(part.Position)
            caravan.reface = false
        end
        return true
    end

    -- ---------- Held kick: "Hold" once (Target = crate model), "Keep" every 0.4 s, "Release" ----------
    function caravan.kickReady(now)
        if (tonumber(plr:GetAttribute("CowUpgrade_HindStrength")) or 0) < 1 then return false, "no_hind_strength" end
        if now - caravan.lastKick < CFG.KICK_INTERVAL then return false, "spacing" end
        local gate = math.max(tonumber(plr:GetAttribute("CowNextKickAt")) or 0, tonumber(plr:GetAttribute("CowKickPendingUntil")) or 0)
        if caravan.serverNow() < gate then return false, "server_cooldown" end
        return true
    end

    function caravan.kickAim(part, withTarget)
        caravan.kickId = caravan.kickId % 2147483647 + 1
        local aim = { Position = part.Position, RequestId = caravan.kickId }
        if withTarget then
            local model = part.Parent
            aim.Target = (model and model:IsA("Model")) and model or part
        end
        return aim
    end

    function caravan.releaseKick(why)
        if not caravan.hold then return end
        caravan.fire("KickRequest", nil, "Release")
        caravan.log("kick_release", { why = why, held = os.clock() - caravan.hold.since })
        caravan.hold = nil
    end

    function caravan.grounded()
        local h = caravan.humanoid()
        return h ~= nil and h.FloorMaterial ~= Enum.Material.Air and not h.Sit
    end

    function caravan.holdKick(part, now)
        local hold = caravan.hold
        if hold and hold.part ~= part then
            caravan.releaseKick("target_changed")
            hold = nil
        end
        if not hold then
            if now < caravan.kickBackoff then return "backoff" end
            if not caravan.grounded() then return "airborne" end
            local ok, why = caravan.kickReady(now)
            if not ok then return why end
            caravan.lastKick = now
            if caravan.fire("KickRequest", caravan.kickAim(part, true), "Hold") then caravan.stats.kicks += 1 end
            caravan.hold = { part = part, since = now, lastKeep = now }
            caravan.log("kick_hold", { part = part, id = caravan.kickId })
            return "hold"
        end
        if now - hold.since > CFG.KICK_HOLD_MAX then
            caravan.releaseKick("timeout")
            caravan.kickBackoff = now + CFG.KICK_RETRY
            return "timeout"
        end
        if now - hold.lastKeep < CFG.KICK_KEEP then return "holding" end
        local c = resolveCharacter()
        if now - hold.since > CFG.KICK_HOLD_CONFIRM and not (c and c:GetAttribute("CowKickHolding") == true) then
            caravan.releaseKick("not_holding")
            caravan.kickBackoff = now + CFG.KICK_RETRY
            return "dropped"
        end
        if not caravan.grounded() then
            caravan.releaseKick("airborne")
            return "airborne"
        end
        hold.lastKeep = now
        caravan.fire("KickRequest", caravan.kickAim(part), "Keep")
        return "holding"
    end

    -- ---------- Crate reveal: the hub's safe dismiss matcher (never wear / equip) ----------
    function caravan.closeReveal(now)
        if plr:GetAttribute("CowCrateRevealOpen") ~= true then return end
        if now - caravan.lastReveal < CFG.REVEAL_RETRY then return end
        caravan.lastReveal = now
        local pg = plr:FindFirstChildOfClass("PlayerGui")
        local gui = pg and pg:FindFirstChild("CaravanCrateReveal")
        if not gui then return end
        for _, d in ipairs(gui:GetDescendants()) do
            if isRewardDismissButton(d) and activateGuiButton(d, VirtualInput) then
                caravan.log("reveal_close", { button = d.Name })
                return
            end
        end
        caravan.log("reveal_stuck", {})
    end

    -- ---------- Takeover / handback ----------
    -- Stops what the heartbeat farms were doing so nothing fights the caravan for the character
    function caravan.takeover()
        caravan.active = true
        chomp.release()
        if dodge.isDodging or dodge.isUnderground then pcall(dodge.cleanup) end
        aerial.active = false
        local r, h = caravan.root(), caravan.humanoid()
        if r then pcall(function() r.Anchored = false end) end -- an interrupted farm may have left it anchored
        if h then pcall(function() h:Move(Vector3.zero, false) end) end
        caravan.savedCF = r and r.CFrame
        caravan.log("takeover")
    end

    function caravan.handback(why)
        caravan.releaseKick("handback")
        caravan.halt(os.clock())
        caravan.savedCF, caravan.barrelLock, caravan.homeSince = nil, nil, nil
        farm.lastStuckCheckPos, farm.lastStuckCheckTime, farm.currentTargetNode = nil, 0, nil
        caravan.active = false
        autopilot.release("caravan")
        caravan.log("handback", { why = why })
    end

    -- A raft voyage keeps running: teleporting off a moving raft would lose it
    function caravan.raftBusy()
        return rafting.enabled == true and rafting.isSailing == true
    end

    -- ---------- Phases ----------
    function caravan.scareStep(st, now)
        local pos, src = caravan.guidePos(st)
        if not pos then
            caravan.status = "OnRoad: guide not found"
            return
        end
        local r = caravan.root()
        if not r then return end
        local d, route = caravan.flatDist(r.Position, pos), caravan.getRoute(st)
        if d > 12 and route then
            caravan.walkRoad(route, caravan.guideDist(route, st, caravan.serverNow()), now)
        else
            -- Beside him: walk with the caravan, a little ahead of the guide
            local cf = caravan.routePose(st)
            fieldraid.setSprint(false, now)
            fieldraid.stuckPos = nil
            fieldraid.moveGoal(pos + (cf and cf.LookVector * CFG.GUIDE_LEAD or Vector3.zero), now)
        end
        if d <= CFG.SCARE_RADIUS then caravan.tryMoo(now, st) end
        caravan.status = string.format("%s (%s) · fear %d/%d · %.0f studs",
            d <= CFG.SCARE_RADIUS and "Scaring" or "Walking to the caravan", src, math.floor(st.Fear or 0), st.Goal, d)
        if now - caravan.lastFearLog >= CFG.FEAR_LOG_INTERVAL then
            caravan.lastFearLog = now
            caravan.log("fear", { fear = st.Fear, goal = st.Goal, src = src, dist = d, at = r.Position })
        end
    end

    -- The target already being worked on while it is still open, else the closest one
    function caravan.nearest(list, current)
        if current and current.Parent and table.find(list, current) then return current end
        local r, best, bestD = caravan.root(), nil, math.huge
        for _, part in ipairs(list) do
            local d = r and part.Parent and caravan.flatDist(r.Position, part.Position) or math.huge
            if d < bestD then best, bestD = part, d end
        end
        return best
    end

    function caravan.lootStep(st, now)
        -- A farmer is hitting the cow: moos scare farmers off (CaravanConfig.Intimidation.FarmerGoal)
        if now - (caravan.stunnedAt or -math.huge) < 8 then caravan.tryMoo(now) end
        if now - caravan.lastScan >= CFG.TARGET_SCAN then
            caravan.lastScan = now
            caravan.scanTargets()
        end
        -- Can't kick without HindStrength: graze instead
        local crate = (tonumber(plr:GetAttribute("CowUpgrade_HindStrength")) or 0) >= 1
            and caravan.nearest(caravan.crates, caravan.hold and caravan.hold.part)
        if crate then
            local why = caravan.approach(crate, st, now) and caravan.holdKick(crate, now) or "walking"
            caravan.status = string.format("Kicking crates · %d left · %s", #caravan.crates, why)
            return
        end
        caravan.releaseKick("no_crate")
        -- One barrel at a time until it empties (rotating between barrels just hits ChewCooldown)
        local lock = caravan.nearest(caravan.barrels, caravan.barrelLock)
        caravan.barrelLock = lock
        if not lock then
            caravan.halt(now)
            caravan.status = "Looted"
            -- Only food left: done with this caravan. The cargo can take a moment to show up after the stop
            if caravan.serverNow() - (st.StoppedAt or 0) > 5 and plr:GetAttribute("CowCrateRevealOpen") ~= true then
                caravan.doneEvent = st.EventId
            end
            return
        end
        local nodeId = lock:GetAttribute("CowBiteTargetId") or lock:GetAttribute("NodeId")
        if caravan.approach(lock, st, now) and type(nodeId) == "string" and chomp.fireBarrel(nodeId, lock, now) then
            caravan.stats.bites += 1
        end
        caravan.status = string.format("Collecting %s · %d barrels left · %ds", tostring(lock:GetAttribute("DisplayName")), #caravan.barrels,
            math.max(0, math.floor((st.LootEndsAt or 0) - caravan.serverNow())))
    end

    function caravan.onPhase(st, prev)
        caravan.log("phase", { from = prev, to = st and st.Phase, event = st and st.EventId, fear = st and st.Fear })
        if st and st.Phase == "OnRoad" and prev ~= "OnRoad" then
            caravan.stats.caravans += 1
            caravan.barrelLock = nil
        elseif st and st.Phase == "Stopped" then
            caravan.stats.stopped += 1
        end
    end

    function caravan.step(now)
        local st = caravan.readState()
        local phase, eventId = st and st.Phase, st and st.EventId
        if phase ~= caravan.lastPhase or eventId ~= caravan.lastEventId then
            local prev = caravan.lastPhase
            caravan.lastPhase, caravan.lastEventId = phase, eventId
            caravan.onPhase(st, prev)
        end
        if not caravan.enabled then
            if caravan.active then caravan.handback("toggle_off") end
            caravan.status = "Off"
            return
        end
        if autopilot.enabled and autopilot.gear.due == autopilot.gear.ARMOR then
            if caravan.active then caravan.handback("armor") end
            caravan.status = "Waiting: " .. autopilot.gear.ARMOR .. " goes first"
            return
        end
        if caravan.active then caravan.closeReveal(now) end
        local live = st and st.Active and st.EventId ~= caravan.doneEvent
        if live and now - (caravan.lastReach or 0) > 2 then
            caravan.lastReach = now
            local from = caravan.startPos()
            caravan.reachable = from ~= nil and caravan.canReach(st, from, tonumber(plr:GetAttribute("WalkSpeed")) or 16)
        end
        caravan.live = live == true and (caravan.active or caravan.reachable == true)
        if not live then
            if not caravan.active then
                caravan.status = st and st.Active and "Caravan looted" or "Waiting for caravan"
                return
            end
            local why = caravan.blocked()
            if why then caravan.status = "Paused: " .. why return end
            if caravan.walkHome(now) then caravan.status = "Walking back" return end
            caravan.handback(st and st.Active and "looted" or "caravan_left")
            caravan.status = "Waiting for caravan"
            return
        end
        if not caravan.active then
            if not caravan.live then
                caravan.status = "Caravan " .. tostring(phase) .. " · too far to walk there in time"
                return
            end
            if autopilot.active then
                caravan.status = "Waiting for the rebirth"
                return
            end
            if caravan.raftBusy() then
                caravan.status = "Caravan " .. tostring(phase) .. " · waiting for the raft voyage"
                return
            end
            if fieldraid.inRaid() then
                fieldraid.leaveNow()
                caravan.status = "Leaving the field raid for the caravan"
                return
            end
            if plr:GetAttribute("CowFieldRaidRewardRoom") then
                caravan.status = "Caravan " .. tostring(phase) .. " · waiting for the harvest meadow"
                return
            end
            if not autopilot.claim("caravan") then
                caravan.status = "Caravan " .. tostring(phase) .. " · waiting for " .. tostring(autopilot.holder()) .. " to finish"
                return
            end
            caravan.takeover()
        end
        local why = caravan.blocked()
        if why then
            caravan.releaseKick("blocked")
            if why ~= "bot check" then caravan.halt(now) end
            if why == "CowStunned" then caravan.stunnedAt = now end
            caravan.status = "Paused: " .. why
            return
        end
        caravan.lastRoute = caravan.getRoute(st)
        if phase == "OnRoad" then
            caravan.scareStep(st, now)
        elseif phase == "Stopped" then
            caravan.lootStep(st, now)
        end
    end

    local clientEvent = cowRemotes:FindFirstChild("ClientEvent")
    if clientEvent and clientEvent:IsA("RemoteEvent") then
        table.insert(scriptConnections, clientEvent.OnClientEvent:Connect(function(name, payload)
            if caravan.enabled then caravan.onClientEvent(name, payload) end
        end))
    end

    -- Own loop: runs whether or not any heartbeat farm is on; ends with this hub instance
    hub.spawn(function()
        while _G.CowHubConnections == scriptConnections do
            local ok, err = pcall(caravan.step, os.clock())
            if not ok then
                caravan.status = "Error: " .. tostring(err)
                caravan.log("step_error", { err = tostring(err) })
            end
            if caravan.debug then caravan.flushLog(false) end
            task.wait(CFG.LOOP_DT)
        end
        if caravan.active then pcall(caravan.handback, "unload") end
        caravan.enabled = false
        caravan.flushLog(true)
    end)
end

-- ==========================
-- UI SETUP: Caravan Raid Tab
-- ==========================
do
    local CaravanTab = tabs.Raids

    CaravanTab:CreateSection({ Name = "Caravan Raid" })

    CaravanTab:CreateToggle({
        Name = "Caravan Autofarm (overrides other farms)",
        CurrentValue = false,
        Flag = "Toggle_CaravanAutofarm",
        Callback = function(Value)
            caravan.enabled = Value == true
            if caravan.enabled then
                caravan.grumpyState, caravan.grumpyMisses, caravan.grumpyUnanswered = "unknown", 0, 0
            end
        end,
    })

    -- Debug Logs dropdown (Settings) calls this
    function caravan.setDebug(Value)
        caravan.debug = Value == true
        if not caravan.debug then caravan.flushLog(true) end
    end

    do
        local card
        local title, body = "Caravan: --", "Waiting for caravan"
        if CaravanTab.CreateText then
            pcall(function() card = CaravanTab:CreateText({ name = title, text = body }) end)
        end
        if not card and CaravanTab.CreateParagraph then
            pcall(function() card = CaravanTab:CreateParagraph({ Title = title, Content = body }) end)
        end
        hub.spawn(function()
            while card and _G.CowHubConnections == scriptConnections do
                task.wait(1)
                local s, st = caravan.stats, caravan.readState()
                local t = string.format("Caravan: %s", caravan.status)
                local b = string.format(
                    "Grumpy: %s · Override: %s\nPhase: %s · Kind: %s\nCaravans %d · Stopped %d\nMoos %d · Frights %d · Missed %d\nKicks %d (ok %d / rejected %d) · Crates opened %d · Skins %d\nBites %d (ok %d / rejected %d) · Loot drops %d%s",
                    caravan.grumpyState,
                    caravan.active and "ACTIVE" or "idle",
                    tostring(st and st.Phase or "none"), tostring(st and st.Kind or "-"),
                    s.caravans, s.stopped, s.moos, s.frights, s.missed, s.kicks, s.kickOk, s.kickBad, s.opened, s.skins,
                    s.bites, s.grazeOk, s.grazeBad, s.loot,
                    caravan.debug and caravan.logFile and ("\nLog: " .. caravan.logFile) or "")
                pcall(function()
                    if card.SetTitle then
                        card:SetTitle(t)
                        card:Set(b)
                    elseif card.Set then
                        card:Set({ Title = t, Content = b })
                    end
                end)
            end
        end)
    end
end

-- @file 61-dailies.lua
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

-- @file 62-crates-ui-dailies.lua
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

-- @file 63-bakehouse.lua
-- ==========================
-- NORTH RIVER BAKEHOUSE (Auto Bread Maker)
-- ==========================
-- Automates dough mixing, kneading, and baking at CowWorld.Decorations.NorthRiverOutfitters["North River Bakehouse"].
-- Wire protocol from BakehouseController: ProximityPrompt "FieldRaidMixingTable" opens a session via
-- ClientEvent("FieldRaid", {Kind="Bakehouse", Stage="Choose", Token, Step=0, Stock}).
-- Actions sent via FieldRaidRequest:FireServer("Bakehouse", {Token, Action, Step, Recipe}):
--   Stage "Choose" -> Action "Mix"   -> Stage "Knead" (Step 0)
--   Stage "Knead"  -> Action "Knead" -> Stage "Knead" (Step 1..2) -> Stage "Ready" (Step 3)
--   Stage "Ready"  -> Action "Bake"  -> Stage "Done"  (consumes grain, grants 1 bread brick)
--   Stage "Done"   -> Action "Again" -> Stage "Choose" (new Token) or Action "Close" when finished.
-- ==========================
local bake = {
    enabled = false,
    running = false,
    recipe = "Hardtack",
    mode = "Maximum",            -- "Custom" | "Maximum"
    customAmount = 1,
    bakedCount = 0,
    status = "Idle",
    statusCard = nil,
    recipeDropdown = nil,
    stock = nil,                 -- latest { WheatGrain, BarleyGrain, OatGrain, RyeGrain }
    packet = nil,                -- latest Bakehouse packet from ClientEvent
    packetSeq = 0,
    config = nil,
    order = { "Hardtack", "OatZwieback", "Pumpernickel" },
    recipes = {
        Hardtack = { Name = "Hardtack", Ingredients = { WheatGrain = 4, BarleyGrain = 2 } },
        OatZwieback = { Name = "Oat Zwieback", Ingredients = { WheatGrain = 3, OatGrain = 3 } },
        Pumpernickel = { Name = "Pumpernickel", Ingredients = { RyeGrain = 5, BarleyGrain = 1 } },
    },
    grainNames = { WheatGrain = "Wheat", BarleyGrain = "Barley", OatGrain = "Oats", RyeGrain = "Rye" },
    grainOrder = { "WheatGrain", "BarleyGrain", "OatGrain", "RyeGrain" },
    kneadsPerLoaf = 3,
    labelToId = {},
}

function bake.loadConfig()
    if bake.config then return end
    local ok, cfg = pcall(function()
        return require(ReplicatedStorage.CowGame.Shared.CraftingConfig)
    end)
    if ok and type(cfg) == "table" then
        bake.config = cfg
        if type(cfg.BreadOrder) == "table" and #cfg.BreadOrder > 0 then bake.order = cfg.BreadOrder end
        if type(cfg.Breads) == "table" then bake.recipes = cfg.Breads end
        if type(cfg.RaidGrains) == "table" then bake.grainNames = cfg.RaidGrains end
        if type(cfg.RaidGrainOrder) == "table" then bake.grainOrder = cfg.RaidGrainOrder end
        if type(cfg.KneadsPerLoaf) == "number" then bake.kneadsPerLoaf = cfg.KneadsPerLoaf end
    end
    if not bake.recipes[bake.recipe] and bake.order[1] then
        bake.recipe = bake.order[1]
    end
end

function bake.getStock()
    if type(bake.stock) == "table" then return bake.stock end
    if cosmetics.getProfile() and cosmetics.profileStore then
        local ok, state = pcall(function() return cosmetics.profileStore:GetState() end)
        local p = ok and type(state) == "table" and state.Profile
        if type(p) == "table" then
            local g = (type(p.FieldRaid) == "table" and p.FieldRaid.Grains) or p.RaidGrains or p.Grains or p.Materials
            if type(g) == "table" then
                for _, k in ipairs(bake.grainOrder) do
                    if type(g[k]) == "number" then return g end
                end
            end
        end
    end
    return nil
end

function bake.pauseOthers()
    if bake.paused then return end
    local paused = {}
    if rafting.enabled and rafting.isSailing then
        bake.setStatus("Pausing: returning current voyage to dock")
        pcall(rafting.endVoyage)
    end
    for _, p in ipairs(dailies.PAUSABLE) do
        if p.on() then
            table.insert(paused, p.flag)
            dailies.setFlag(p.flag, false)
        end
    end
    if caravan.active then
        bake.setStatus("Pausing: waiting for caravan raid handback")
        local t0 = os.clock()
        while caravan.active and os.clock() - t0 < 90 do task.wait(1) end
    end
    bake.paused = paused
end

function bake.resumeOthers()
    if not bake.paused then return end
    local list = bake.paused
    bake.paused = nil
    for i = #list, 1, -1 do dailies.setFlag(list[i], true) end
    if #list > 0 then
        safeNotify({ Title = "Auto Bakehouse", Content = "Baking finished. Resumed: " .. table.concat(list, ", "), Duration = 4 })
    end
end

function bake.affordable(recipeId, stock)
    stock = stock or bake.getStock()
    local def = bake.recipes[recipeId]
    if not (def and type(def.Ingredients) == "table") then return 0 end
    if type(stock) ~= "table" then return nil end
    local maxCount = math.huge
    for grain, needed in pairs(def.Ingredients) do
        if type(needed) == "number" and needed > 0 then
            local owned = tonumber(stock[grain]) or 0
            local can = math.floor(owned / needed)
            if can < maxCount then maxCount = can end
        end
    end
    return maxCount == math.huge and 0 or maxCount
end

function bake.recipeCostText(recipeId)
    local def = bake.recipes[recipeId]
    if not (def and type(def.Ingredients) == "table") then return "" end
    local parts = {}
    for _, grain in ipairs(bake.grainOrder) do
        local n = def.Ingredients[grain]
        if type(n) == "number" and n > 0 then
            table.insert(parts, string.format("%d %s", n, bake.grainNames[grain] or grain))
        end
    end
    return table.concat(parts, " + ")
end

function bake.optionLabel(recipeId, stock)
    local def = bake.recipes[recipeId]
    local name = (def and def.Name) or recipeId
    local can = bake.affordable(recipeId, stock)
    if can ~= nil then
        return string.format("%s (%d makeable)", name, can)
    end
    local cost = bake.recipeCostText(recipeId)
    return cost ~= "" and string.format("%s (%s)", name, cost) or name
end

function bake.buildOptions(stock)
    bake.loadConfig()
    local opts = {}
    local currentLabel
    for _, id in ipairs(bake.order) do
        local def = bake.recipes[id]
        local name = (def and def.Name) or id
        local label = bake.optionLabel(id, stock)
        bake.labelToId[label] = id
        bake.labelToId[name] = id
        bake.labelToId[id] = id
        table.insert(opts, label)
        if id == bake.recipe then currentLabel = label end
    end
    return opts, currentLabel or opts[1]
end

function bake.parseRecipeOption(opt)
    local raw = type(opt) == "table" and opt[1] or opt
    if type(raw) ~= "string" then return bake.recipe end
    if bake.labelToId[raw] then return bake.labelToId[raw] end
    for _, id in ipairs(bake.order) do
        local def = bake.recipes[id]
        local name = (def and def.Name) or id
        if raw:sub(1, #name) == name or raw:find(id, 1, true) then
            return id
        end
    end
    return bake.recipe
end

function bake.stockSummary(stock)
    stock = stock or bake.getStock()
    if type(stock) ~= "table" then return "Stock: open oven once to read grain" end
    local parts = {}
    for _, id in ipairs(bake.order) do
        local def = bake.recipes[id]
        local name = (def and def.Name) or id
        local can = bake.affordable(id, stock) or 0
        table.insert(parts, string.format("%s: %d", name, can))
    end
    local grains = {}
    for _, g in ipairs(bake.grainOrder) do
        table.insert(grains, string.format("%s %d", bake.grainNames[g] or g, tonumber(stock[g]) or 0))
    end
    return "Makeable: " .. table.concat(parts, " | ") .. "\nGrains: " .. table.concat(grains, " · ")
end

function bake.setStatus(text)
    bake.status = text
    if bake.statusCard then
        local full = text .. "\n" .. bake.stockSummary()
        pcall(function()
            if bake.statusCard.SetTitle then
                bake.statusCard:SetTitle("Auto Bakehouse")
                bake.statusCard:Set(full)
            else
                bake.statusCard:Set({ Title = "Auto Bakehouse", Content = full })
            end
        end)
    end
end

function bake.station()
    local ok, model = pcall(function()
        return workspace.CowWorld.Decorations.NorthRiverOutfitters["North River Bakehouse"]
    end)
    if not (ok and model) then return nil, nil, nil end
    local tablePart = model:FindFirstChild("MixingTable")
    local prompt = (tablePart and tablePart:FindFirstChild("FieldRaidMixingTable"))
        or model:FindFirstChildWhichIsA("ProximityPrompt", true)
    return model, tablePart, prompt
end

function bake.send(action, pkt)
    pkt = pkt or bake.packet
    while farm.botCheckActive do task.wait(1) end -- nothing is sent during a human check
    if not (pkt and pkt.Token) then return false end
    return dailies.fire("FieldRaidRequest", "Bakehouse", {
        Token = pkt.Token,
        Action = action,
        Step = pkt.Step or 0,
        Recipe = bake.recipe,
    })
end

function bake.alive(token)
    return bake.enabled and _G.CowHubLoaded and _G.CowHubBakeToken == token and (not bake.guard or bake.guard())
end

function bake.openSession(token, tablePart, prompt)
    -- If a Bakehouse Choose session is already open at this station, reuse it
    if bake.packet and bake.packet.Stage == "Choose" and bake.packet.Token then
        return bake.packet
    end
    while farm.botCheckActive do task.wait(1) end
    local startSeq = bake.packetSeq
    local function waitChoose(sec)
        local t0 = os.clock()
        while os.clock() - t0 < sec and bake.alive(token) do
            if bake.packetSeq > startSeq and bake.packet and bake.packet.Stage ~= "Closed" then
                return bake.packet
            end
            task.wait(0.1)
        end
        return nil
    end

    local hold = ((prompt and prompt.HoldDuration) or 0.12) + 0.15
    if prompt and fireproximityprompt then
        pcall(fireproximityprompt, prompt)
        local p = waitChoose(2.5)
        if p then return p end
    end
    if prompt then
        pcall(function()
            prompt:InputHoldBegin()
            task.wait(hold)
            prompt:InputHoldEnd()
        end)
        local p = waitChoose(2.5)
        if p then return p end
    end
    if dailies.windowActive() then
        local r = root
        if r and tablePart then
            setRootCFrame(CFrame.new(r.Position, Vector3.new(tablePart.Position.X, r.Position.Y, tablePart.Position.Z)), r)
        end
        sendRaftKey(Enum.KeyCode.E, hold)
        local p = waitChoose(2.5)
        if p then return p end
    end
    return nil
end

function bake.sendAction(token, action, checkFn, timeout)
    local t0 = os.clock()
    local limit = timeout or 6
    local lastSend = 0
    local prevSeq = bake.packetSeq
    while os.clock() - t0 < limit and bake.alive(token) do
        local pkt = bake.packet
        if not pkt or pkt.Stage == "Closed" then
            return pkt
        end
        if bake.packetSeq > prevSeq then
            prevSeq = bake.packetSeq
            if checkFn(pkt) then
                return pkt
            end
            if pkt.Message then
                return pkt
            end
        end
        local now = os.clock()
        if now - lastSend >= 0.45 then
            lastSend = now
            bake.send(action, pkt)
        end
        task.wait(0.05)
    end
    local pkt = bake.packet
    if pkt and checkFn(pkt) then return pkt end
    return nil
end

function bake.run(token)
    bake.loadConfig()
    local model, tablePart, prompt = bake.station()
    if not (model and tablePart and prompt) then
        bake.setStatus("Bakehouse not streamed in; teleporting to North River Bakehouse")
        local r = root
        if r then
            setRootCFrame(CFrame.new(Vector3.new(-318.3, 706.5, -198.6), Vector3.new(-318.3, 704.6, -202.6)), r)
            stopCharacterVelocity()
            task.wait(1.5)
        end
        model, tablePart, prompt = bake.station()
        if not (model and tablePart and prompt) then
            bake.setStatus("Stopped: North River Bakehouse not found")
            return
        end
    end

    bake.pauseOthers()
    -- Clear stale session state from prior runs so openSession waits for a fresh packet if needed
    if bake.packet and bake.packet.Stage ~= "Choose" then
        bake.packet = nil
    end
    local stopReason = "Stopped"
    local ev = cowRemotes:FindFirstChild("ClientEvent")
    local conn = ev and ev.OnClientEvent:Connect(function(name, data)
        if name == "FieldRaid" and type(data) == "table" and data.Kind == "Bakehouse" then
            bake.packet = data
            bake.packetSeq += 1
            if type(data.Stock) == "table" then
                bake.stock = data.Stock
            end
        end
    end)

    local targetPos = tablePart.Position
    local here = root and getRootCFrame(root)
    dailies.atPos(targetPos, function()
        task.wait(0.4)
        bake.setStatus("Opening Mixing Table...")
        local pkt = bake.openSession(token, tablePart, prompt)
        if not pkt then
            stopReason = dailies.windowActive() and "No reply from Mixing Table prompt" or "Focus the Roblox window to trigger Mixing Table prompt"
            return
        end

        local target
        if bake.mode == "Maximum" then
            target = bake.affordable(bake.recipe, pkt.Stock) or 0
        else
            target = math.max(1, math.floor(tonumber(bake.customAmount) or 1))
        end

        local def = bake.recipes[bake.recipe]
        local breadName = (def and def.Name) or bake.recipe
        if target <= 0 then
            stopReason = "Not enough grain for " .. breadName
            return
        end

        bake.bakedCount = 0
        local reopenTries = 0
        while bake.alive(token) and bake.bakedCount < target do
            if not pkt or pkt.Stage == "Closed" then
                reopenTries += 1
                if reopenTries > 3 then
                    stopReason = string.format("Session closed after %d / %d %s", bake.bakedCount, target, breadName)
                    break
                end
                bake.packet = nil
                task.wait(0.3)
                pkt = bake.openSession(token, tablePart, prompt)
                if not pkt then
                    stopReason = string.format("Could not reopen Mixing Table (%d / %d %s)", bake.bakedCount, target, breadName)
                    break
                end
            end

            local canNow = bake.affordable(bake.recipe, pkt.Stock)
            if canNow ~= nil and canNow <= 0 then
                stopReason = string.format("Out of grain: baked %d / %d %s", bake.bakedCount, target, breadName)
                break
            end

            -- 0. If session is still on Done from previous loaf, advance to Choose
            if pkt.Stage == "Done" then
                pkt = bake.sendAction(token, "Again", function(p) return p.Stage == "Choose" end, 6)
                if not pkt or pkt.Stage == "Closed" then
                    pkt = nil
                    continue
                end
            end

            -- 1. Choose -> Mix
            if pkt.Stage == "Choose" then
                bake.setStatus(string.format("Mixing %s (%d / %d)", breadName, bake.bakedCount + 1, target))
                pkt = bake.sendAction(token, "Mix", function(p) return p.Stage == "Knead" or p.Stage == "Ready" end, 6)
                if not pkt or pkt.Stage == "Closed" then
                    pkt = nil
                    continue
                end
                if pkt.Message and pkt.Stage == "Choose" then
                    stopReason = string.format("%s (%d / %d %s)", tostring(pkt.Message), bake.bakedCount, target, breadName)
                    break
                end
            end

            -- 2. Knead x3 -> Ready
            local kneadFailed = false
            while bake.alive(token) and pkt and pkt.Stage == "Knead" do
                local curStep = tonumber(pkt.Step) or 0
                bake.setStatus(string.format("Kneading %s (%d/%d) · loaf %d/%d",
                    breadName, curStep + 1, bake.kneadsPerLoaf, bake.bakedCount + 1, target))
                pkt = bake.sendAction(token, "Knead", function(p)
                    return p.Stage == "Ready" or (p.Stage == "Knead" and (tonumber(p.Step) or 0) > curStep)
                end, 6)
                if not pkt or pkt.Stage == "Closed" then
                    pkt = nil
                    kneadFailed = true
                    break
                end
            end
            if kneadFailed then continue end
            if not (pkt and pkt.Stage == "Ready") then
                pkt = nil
                continue
            end

            -- 3. Ready -> Bake -> Done
            bake.setStatus(string.format("Baking %s (%d / %d)", breadName, bake.bakedCount + 1, target))
            pkt = bake.sendAction(token, "Bake", function(p) return p.Stage == "Done" end, 6)
            if not pkt or pkt.Stage == "Closed" then
                pkt = nil
                continue
            end
            if pkt.Stage ~= "Done" then
                if pkt.Message then
                    stopReason = string.format("%s (%d / %d %s)", tostring(pkt.Message), bake.bakedCount, target, breadName)
                    break
                end
                pkt = nil
                continue
            end

            reopenTries = 0
            bake.bakedCount += 1
            if bake.mode == "Maximum" then
                local rem = bake.affordable(bake.recipe, pkt.Stock)
                if rem ~= nil then
                    target = bake.bakedCount + rem
                end
            end
            bake.setStatus(string.format("Baked %d / %d %s", bake.bakedCount, target, breadName))

            if bake.bakedCount >= target or not bake.alive(token) then
                stopReason = string.format("Done: baked %d %s", bake.bakedCount, breadName)
                break
            end

            -- 4. Done -> Again -> Choose
            pkt = bake.sendAction(token, "Again", function(p) return p.Stage == "Choose" end, 6)
            if not pkt or pkt.Stage == "Closed" then
                pkt = nil
                continue
            end
        end

        if bake.packet and bake.packet.Token and bake.packet.Stage ~= "Closed" then
            pcall(bake.send, "Close", bake.packet)
        end
    end)
    while farm.botCheckActive do task.wait(1) end
    if here then caravan.land(here, 20) end

    if conn then conn:Disconnect() end
    if bake.stock and bake.recipeDropdown and bake.recipeDropdown.Refresh then
        local opts, cur = bake.buildOptions(bake.stock)
        pcall(function() bake.recipeDropdown:Refresh(opts, cur) end)
    end
    pcall(bake.resumeOthers)
    bake.setStatus(stopReason)
    safeNotify({ Title = "Auto Bakehouse", Content = stopReason, Duration = 4 })
end

function bake.start()
    if bake.running then return end
    bake.running = true
    local token = {}
    _G.CowHubBakeToken = token
    task.spawn(function()
        local ok, err = pcall(bake.run, token)
        if not ok then
            bake.setStatus("Error: " .. tostring(err))
        end
        bake.running = false
        if bake.enabled then
            bake.enabled = false
            dailies.setFlag("Toggle_AutoBake", false)
        end
    end)
end

_G.CowHubBake = bake

-- ==========================
-- UI SETUP: Dailies -> North River Bakehouse Section
-- ==========================
do
    tabs.Dailies:CreateSection({ Name = "North River Bakehouse (Auto Bread Maker)" })

    if tabs.Dailies.CreateText then
        pcall(function() bake.statusCard = tabs.Dailies:CreateText({ name = "Auto Bakehouse", text = bake.status }) end)
    end
    if not bake.statusCard and tabs.Dailies.CreateParagraph then
        pcall(function() bake.statusCard = tabs.Dailies:CreateParagraph({ Title = "Auto Bakehouse", Content = bake.status }) end)
    end
    bake.setStatus("Idle")

    local initialOptions, initialChoice = bake.buildOptions()
    bake.recipeDropdown = tabs.Dailies:CreateDropdown({
        Name = "Bread Recipe",
        Options = initialOptions,
        CurrentOption = { initialChoice },
        MultipleOptions = false,
        Flag = "Dropdown_BakeRecipe",
        Callback = function(Option)
            bake.recipe = bake.parseRecipeOption(Option)
            local def = bake.recipes[bake.recipe]
            bake.setStatus("Selected: " .. ((def and def.Name) or bake.recipe))
        end,
    })

    tabs.Dailies:CreateDropdown({
        Name = "Crafting Mode",
        Options = { "Custom", "Maximum" },
        CurrentOption = { "Maximum" },
        MultipleOptions = false,
        Flag = "Dropdown_BakeMode",
        Callback = function(Option)
            local chosen = tostring((type(Option) == "table" and Option[1]) or Option or "Maximum")
            bake.mode = string.find(chosen:lower(), "custom", 1, true) and "Custom" or "Maximum"
            bake.setStatus(string.format("Mode: %s", bake.mode == "Custom" and ("Custom (" .. tostring(bake.customAmount) .. ")") or "Maximum"))
        end,
    })

    tabs.Dailies:CreateInput({
        Name = "Custom Amount",
        Placeholder = "Enter loaves to bake (default 1)",
        RemoveTextAfterFocusLost = false,
        Flag = "Input_BakeAmount",
        Callback = function(Text)
            local n = tonumber(Text)
            if n and n >= 1 then
                bake.customAmount = math.floor(n)
                bake.setStatus(string.format("Custom amount set to %d", bake.customAmount))
            end
        end,
    })

    tabs.Dailies:CreateToggle({
        Name = "Auto Bake Bread",
        CurrentValue = false,
        Flag = "Toggle_AutoBake",
        Callback = function(Value)
            bake.enabled = Value
            if Value then
                bake.start()
            else
                _G.CowHubBakeToken = nil
                if bake.packet and bake.packet.Token and bake.packet.Stage ~= "Closed" then
                    pcall(bake.send, "Close", bake.packet)
                end
                bake.setStatus("Idle")
            end
        end,
    })
end

-- @file 64-ui-raids.lua
-- ==========================
-- UI SETUP: Field Raid Tab
-- ==========================
do
    local RaidTab = tabs.Raids
    -- Horizontal row (Gen2 groups); falls back to the tab when groups are unavailable
    local function row()
        local ok, group = pcall(function() return RaidTab:CreateGroup({ direction = "row" }) end)
        fieldraid.uiRows = (fieldraid.uiRows or 0) + ((ok and group) and 1 or 0)
        return ok and group or RaidTab
    end

    RaidTab:CreateSection({ Name = "North River Field Raid" })
    if RaidTab.CreateParagraph then
        pcall(function() fieldraid.statusCard = RaidTab:CreateParagraph({ Title = "Field Raid", Content = fieldraid.status }) end)
    end

    RaidTab:CreateToggle({
        Name = "Auto Field Raid (forward only)",
        CurrentValue = false,
        Flag = "Toggle_FieldRaidAuto",
        Callback = function(Value)
            fieldraid.auto = Value
            if not Value then
                fieldraid.stopWalk()
                fieldraid.setStatus("Idle")
            end
            updateHeartbeatConnection()
        end,
    })

    RaidTab:CreateDropdown({
        Name = "Raid Focus",
        Options = { "Grazing", "Loot Runs", "XP Focus" },
        CurrentOption = { "Grazing" },
        MultipleOptions = false,
        Flag = "Dropdown_FieldRaidFocus",
        Callback = function(Options)
            local pick = (type(Options) == "table" and Options[1]) or Options
            fieldraid.focus = (pick == "Loot Runs" or pick == "XP Focus") and pick or "Grazing"
        end,
    })

    ui.optionDropdown(RaidTab, "Raid Options", "Dropdown_FieldRaidOptions", {
        { label = "Dodge Assist (manual play)", default = false, fn = function(Value) fieldraid.dodgeAssist = Value end },
        { label = "Kill Field Ogre", default = false, fn = function(Value) fieldraid.killOgre = Value end },
        { label = "Use Supplies (luck pot at Field 8)", default = false, fn = function(Value) fieldraid.suppliesOn = Value end },
    })

    RaidTab:CreateSlider({
        Name = "Max Field Level (deeper = richer wheat)",
        Range = {1, 10},
        Increment = 1,
        Suffix = "Field",
        CurrentValue = 10,
        Flag = "Slider_FieldRaidMaxLevel",
        Callback = function(Value) fieldraid.maxLevel = Value end,
    })

    RaidTab:CreateSlider({
        Name = "Max Run Time (0 = off)",
        Range = {0, 60},
        Increment = 1,
        Suffix = " min",
        CurrentValue = 0,
        Flag = "Slider_FieldRaidMaxMinutes",
        Callback = function(Value) fieldraid.maxMinutes = Value end,
    })

    local actions = row()
    actions:CreateButton({
        Name = "Teleport to Raid Camp",
        Callback = function()
            if not fieldraid.campTeleport() then
                safeNotify({ Title = "Field Raid", Content = "Not possible right now: in a raid or the harvest meadow, or the cow or the camp is still loading.", Duration = 4, Image = 4483362458 })
            end
        end,
    })
    actions:CreateButton({
        Name = "Bank & Leave",
        Callback = function()
            if fieldraid.inRaid() then
                fieldraid.leaving, fieldraid.exitVia = "manual", nil
                if not fieldraid.auto then
                    safeNotify({ Title = "Field Raid", Content = "Turn on Auto Field Raid to walk to the gate.", Duration = 5, Image = 4483362458 })
                end
            end
        end,
    })

    actions:CreateButton({
        Name = "Quick Leave",
        Callback = function() fieldraid.quickLeave() end,
    })

    -- Blacksmith shift lives on the Dailies tab
    local SmithTab = tabs.Dailies
    SmithTab:CreateSection({ Name = "Blacksmith Anvil Shift (Day)" })
    if SmithTab.CreateParagraph then
        pcall(function() fieldraid.smith.statusCard = SmithTab:CreateParagraph({ Title = "Blacksmith Shift", Content = fieldraid.smith.status }) end)
    end

    SmithTab:CreateToggle({
        Name = "Auto Blacksmith Shift",
        CurrentValue = false,
        Flag = "Toggle_SmithShift",
        Callback = function(Value)
            fieldraid.smith.enabled = Value
            if Value then fieldraid.smithStart() else fieldraid.smithStatus("Idle") end
        end,
    })
end

_G.CowHubFieldRaid = fieldraid -- debug handle (executor-side tests)

-- @file 70-autopilot.lua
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

-- Calories earned per hour over at least RATE_SAMPLE seconds, all sources (spending is ignored)
function autopilot.trackRate(held)
    local r, now = autopilot.rate, os.clock()
    -- Not while the other farms go first: they earn little, and the rebirth would look further off than it is
    if r.lastAt and not autopilot.lanternWait then
        r.gained += math.max(held - r.lastHeld, 0)
        r.seconds += math.min(now - r.lastAt, 60)
    end
    r.lastHeld, r.lastAt = held, now
    if r.seconds >= autopilot.RATE_SAMPLE then r.perHour = r.gained / r.seconds * 3600 end
end

-- Kept on disk: after a reload Autopilot would raid for half an hour just to find out again that the rebirth is too far off
function autopilot.keepRate(rebirths)
    local r, path = autopilot.rate, hub.accountPath(autopilot.RATE_FILE, true)
    if not r.loaded then
        r.loaded, r.savedAt = true, os.clock()
        local ok, data = pcall(function() return isfile(path) and HttpService:JSONDecode(readfile(path)) end)
        if ok and type(data) == "table" and data.rebirths == rebirths and r.seconds == 0
            and tonumber(data.gained) and tonumber(data.seconds) then
            r.gained, r.seconds = tonumber(data.gained), tonumber(data.seconds)
        end
    elseif os.clock() - r.savedAt > 60 and writefile then
        r.savedAt = os.clock()
        pcall(writefile, path, HttpService:JSONEncode({ rebirths = rebirths, gained = r.gained, seconds = r.seconds }))
    end
end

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
            autopilot.upgradeFails += 1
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
        autopilot.rate.gained, autopilot.rate.seconds = 0, 0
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

-- @file 71-autopilot-mine.lua
-- AUTOPILOT MINE BEGIN (scripts/test_autopilot.py runs this block with stubs)
-- In farming order: ores (rarest first), wood, fishing
autopilot.mine.RESOURCES = {
    { id = "MithrilOre", label = "Mithril Ore" },
    { id = "GoldOre", label = "Gold Ore" },
    { id = "ManatiteCrystal", label = "Manatite Crystals" },
    { id = "CrazyCoal", label = "Crazy Coal" },
    { id = "PigIron", label = "Pig Iron" },
    { id = "CowCopper", label = "Cow Copper" },
    { id = "FjordenBluwoodLogs", label = "Fjorden Bluwood Logs", kind = "wood" },
    { id = "MapleLogs", label = "Maple Logs", kind = "wood" },
    { id = "WeepingWillowLogs", label = "Weeping Willow Logs", kind = "wood" },
    { id = "DarkOakLogs", label = "Dark Oak Logs", kind = "wood" },
    { id = "OakWood", label = "Oak Wood", kind = "wood" },
    { id = "BirchWood", label = "Birch Wood", kind = "wood" },
    { id = "SpruceWood", label = "Spruce Wood", kind = "wood" },
    { id = "WillowWood", label = "Willow Wood", kind = "wood" },
    { id = "Applewood", label = "Applewood", kind = "wood" },
    { id = "Diamond", label = "Diamond", kind = "fish" },
    { id = "Sapphire", label = "Sapphire", kind = "fish" },
    { id = "Aquamarine", label = "Aquamarine", kind = "fish" },
    { id = "Obsidian", label = "Obsidian", kind = "fish" },
    { id = "Pearl", label = "Pearl", kind = "fish" },
    { id = "GoldNugget", label = "Gold Nugget", kind = "fish" },
    { id = "Chicken", label = "Chicken", kind = "fish" },
    { id = "Catfish", label = "Catfish", kind = "fish" },
    { id = "CopperIngot", label = "Copper Ingot", kind = "fish" },
    { id = "Rubber", label = "Rubber", kind = "fish" },
    { id = "Stone", label = "Stone", kind = "fish" },
    { id = "Glass", label = "Glass", kind = "fish" },
    { id = "Driftwood", label = "Driftwood", kind = "fish" },
}

-- Goal from the text field; nil = not a number
function autopilot.mineGoal(text)
    text = string.lower((string.gsub(tostring(text or ""), "[%s,]", "")))
    if text == "" then return 0 end
    local num, unit = string.match(text, "^(%d+%.?%d*)([km]?)$")
    if not num then return nil end
    return math.floor(tonumber(num) * (unit == "k" and 1e3 or unit == "m" and 1e6 or 1))
end

function autopilot.mineKind(id)
    for _, r in ipairs(autopilot.mine.RESOURCES) do
        if r.id == id then return r.kind or "ore" end
    end
end

function autopilot.mineNeeds(id, mats)
    if not autopilot.mine.on[autopilot.mineKind(id)] then return false end
    if autopilot.gear.need and (autopilot.gear.need[id] or 0) > 0 then return true end
    if not autopilot.mine.pick[id] then return false end
    local goal = autopilot.mine.goal[id] or 0
    return goal <= 0 or luckyCrates.count(mats, id) < goal
end

-- The next armor needs ores, and no Mithril: nothing to wait for
function autopilot.armorOres()
    local need, ores = autopilot.gear.need, false
    for id in pairs(need or {}) do ores = ores or autopilot.mineKind(id) == "ore" end
    return ores and not need.MithrilOre
end

function autopilot.mineDue(mats)
    local m, filler = autopilot.mine, autopilot.fillerNow()
    if m.running then return false end
    -- Between raids a cycle is only worth it with Mithril back; without raids one follows the other
    local gate = (autopilot.armorOres() or filler == autopilot.FARMS) and m.restAt or m.mithrilAt
    if not m.cut and os.clock() < gate then return false end
    -- One cycle per raid or voyage; while the rebirth waits for lanterns, as soon as Mithril is back
    if (filler == "Field Raid" or filler == "River Rafting") and not m.raided and not autopilot.lanternWait then return false end
    for _, r in ipairs(m.RESOURCES) do
        if autopilot.mineNeeds(r.id, mats) then return true end
    end
    return false
end

-- "Mithril Ore 68/100 · Cow Copper 2437 (no limit)"
function autopilot.mineSummary(mats)
    local parts = {}
    for _, r in ipairs(autopilot.mine.RESOURCES) do
        if autopilot.mine.pick[r.id] and autopilot.mine.on[r.kind or "ore"] then
            local have, goal = luckyCrates.count(mats, r.id), autopilot.mine.goal[r.id] or 0
            table.insert(parts, r.label .. " " .. have .. (goal > 0 and ("/" .. goal .. (have >= goal and " done" or "")) or " (no limit)"))
        end
    end
    return table.concat(parts, " · ")
end
-- AUTOPILOT MINE END

function autopilot.mineNodes(id)
    if id == "ManatiteCrystal" then return table.clone(manatite.getModels() or {}) end
    local list, resources = {}, getResourcesFolder()
    for _, m in ipairs(resources and resources:GetDescendants() or {}) do
        if m:IsA("Model") and string.match(m.Name, "^(%a+)_?%d+$") == id then table.insert(list, m) end
    end
    return list
end

-- One node: go there, let it stream in, bite until it is gone. Returns "mined", "empty" (not grown back),
-- "skip" (mob next to one that takes several bites), "weak" (Bite Strength too low), "failed" or "stop"
function autopilot.mineNode(id, model, go)
    local crystal = id == "ManatiteCrystal"
    local function target()
        if crystal then return manatite.getGrazeTarget(model) end
        local ore = model:FindFirstChild("Ore")
        return ore and ore:IsA("BasePart") and ore or nil
    end
    local home = model:GetPivot().Position
    task.spawn(function() pcall(function() plr:RequestStreamAroundAsync(home, 5) end) end)
    local t0, lastBite, bites = os.clock(), 0, 0
    local part = target()
    -- The first node of a far-off cave can take a while to stream in
    while os.clock() - t0 < ((not part or crystal and bites > 0) and 15 or 6) do
        if not go() then return "stop" end
        if not model.Parent then return "failed" end
        part = target()
        -- Held in place every step: there is no floor to stand on until the area has streamed in
        caravan.teleport(CFrame.new((part and part.Position or home) + Vector3.new(0, 2.5, 0)))
        if part then
            if bites == 0 and lastBite == 0 then t0, lastBite = os.clock(), 0.1 end -- arrived: the bite clock starts now
            local open
            if crystal then open = manatite.isAvailable(part, model) else open = part:GetAttribute("Available") ~= false end
            if not open then return bites > 0 and "mined" or "empty" end
            local spare = (tonumber(plr:GetAttribute("CowBiteStrength")) or math.huge) - (tonumber(part:GetAttribute("MinBiteStrength")) or 0)
            if spare < 0 then return "weak" end
            -- CavernConfig.GetMiningDamage; an ore that breaks in one bite is gone before a mob can hit
            local oneBite = not crystal and math.floor(spare / 2) + 1 >= (tonumber(part:GetAttribute("Health")) or math.huge)
            if not oneBite and mithril.isPositionNearMob(part.Position) then return "skip" end
            -- The first bite waits until the server has seen the cow arrive
            if os.clock() - math.max(lastBite, t0) >= 0.3 then
                lastBite = os.clock()
                bites += 1
                chompEvent:FireServer(part:GetAttribute("NodeId") or (crystal and manatite or mithril).getPayload(model.Name))
            end
        end
        task.wait(0.1)
    end
    return "failed"
end

-- Every node of one resource, nearest first. Returns false when the whole pass has to end.
function autopilot.mineResource(r, go)
    local m = autopilot.mine
    local nodes, mined, failed = autopilot.mineNodes(r.id), 0, 0
    local total = #nodes
    while #nodes > 0 do
        local mats = (cosmetics.getProfile() or {}).Materials or {}
        if not autopilot.mineNeeds(r.id, mats) then return true end
        if not go() then return false end
        local at, best, bestD = getRootPos(root) or Vector3.zero, nil, math.huge
        for i, model in ipairs(nodes) do
            local d = model.Parent and (model:GetPivot().Position - at).Magnitude or math.huge
            if d < bestD then best, bestD = i, d end
        end
        if not best then return true end
        local goal = m.goal[r.id] or 0
        m.status = string.format("mining %s, node %d of %d · have %d%s", r.label, total - #nodes + 1, total,
            luckyCrates.count(mats, r.id), goal > 0 and (" of " .. goal) or "")
        local got = autopilot.mineNode(r.id, table.remove(nodes, best), go)
        m.last = r.id .. " " .. got
        m.tally[got] = (m.tally[got] or 0) + 1
        if got == "stop" then return false end
        if got == "weak" then
            m.note = "Bite Strength is too low for " .. r.label
            return true
        end
        if got ~= "empty" then m.anyUp = true end
        if got == "mined" and r.id == "MithrilOre" then m.mithrilAt = os.clock() + m.RESPAWN end
        if got == "mined" then mined, failed = mined + 1, 0 elseif got == "failed" then failed += 1 end
        if failed >= 5 then
            m.note = r.label .. ": 5 nodes in a row gave nothing"
            return true
        end
    end
    return true
end

-- ---------- Wood: kick a tree down, eat its logs ----------
autopilot.wood = {
    STAND = 6,           -- studs from the middle of the trunk; a kick reaches about 9 from its bark
    CYCLE = 180,         -- one turn at the trees per resource cycle
    kickId = 0,
}

-- Every standing tree that gives a wanted wood. Trees on players' plots are left alone.
function autopilot.woodTrees(wants)
    local combat = require(cowGame.Shared.KickCombat)
    local hind = tonumber(plr:GetAttribute("CowUpgrade_HindStrength")) or 0
    local world, list, weak = workspace:FindFirstChild("CowWorld"), {}, nil
    for _, folder in ipairs({ getResourcesFolder() or false, world and world:FindFirstChild("Geometry") or false }) do
        for _, m in ipairs(folder and folder:GetDescendants() or {}) do
            if m:IsA("Model") and m:GetAttribute("CowGeneratedTree") == true and m:GetAttribute("CowTreeFelled") ~= true
                and not m:GetAttribute("PlotOwnerUserId") and (tonumber(m:GetAttribute("GrowthProgress")) or 1) >= 1 then
                local species = m:GetAttribute("Species")
                local id = combat.WoodBySpecies[species]
                if id and wants(id) then
                    if hind >= combat.TreeRequiredLevel(species) then
                        local base = m:GetAttribute("BasePosition")
                        table.insert(list, { model = m, id = id, pos = typeof(base) == "Vector3" and base or m:GetPivot().Position })
                    else
                        weak = id
                    end
                end
            end
        end
    end
    return list, weak
end

-- The main loop, and Mob Aura with it, is paused while a resource farm has the cow: bite what attacks it from here.
-- True while there is something in reach.
function autopilot.fightOff()
    local at = farm.autoChompMobs and getRootPos(root)
    return at and farm.processMobAura(os.clock(), at) or false
end

-- One tree. Returns "mined", "failed" or "stop"
function autopilot.chopTree(t, go)
    local w, tree = autopilot.wood, t.model
    local away = ((getRootPos(root) or t.pos) - t.pos) * Vector3.new(1, 0, 1)
    away = away.Magnitude > 1 and away.Unit or Vector3.xAxis
    local spot = t.pos + away * w.STAND + Vector3.new(0, 3.5, 0)
    local stand = CFrame.lookAt(spot, Vector3.new(t.pos.X, spot.Y, t.pos.Z))
    if not caravan.land(stand, 15) then return go() and "failed" or "stop" end
    local t0, fought = os.clock(), false
    while tree.Parent and tree:GetAttribute("CowTreeFelled") ~= true do
        if not go() then return "stop" end
        if os.clock() - t0 > 30 then return "failed" end
        if autopilot.fightOff() then
            fought = true
            task.wait(0.1)
            continue
        elseif fought then -- the fight turned the cow away from the tree
            fought = false
            caravan.teleport(stand)
        end
        local trunk, r, now = tree:FindFirstChild("Trunk"), caravan.root(), os.clock()
        if trunk and trunk:IsA("BasePart") and r then
            if caravan.flatDist(r.Position, spot) > 4 then
                caravan.teleport(stand)
            elseif caravan.grounded() and caravan.kickReady(now) then
                caravan.lastKick = now
                w.kickId += 1
                caravan.fire("KickRequest", { Position = trunk:GetClosestPointOnSurface(r.Position), RequestId = w.kickId, Target = tree })
            end
        end
        task.wait(0.1)
    end
    -- The logs drop about two seconds after the tree starts to fall
    local last, tried, eaten = os.clock(), {}, 0
    t0 = last
    while os.clock() - last < 4 and os.clock() - t0 < 30 do
        if not go() then return "stop" end
        if autopilot.fightOff() then
            last = os.clock()
            task.wait(0.1)
            continue
        end
        local r, log, logD = caravan.root(), nil, 45
        for _, part in ipairs(game:GetService("CollectionService"):GetTagged("CowWoodTarget")) do
            if part:IsA("BasePart") and part:IsDescendantOf(workspace) and part:GetAttribute("Available") ~= false
                and (tried[part] or 0) < 12 and caravan.flatDist(part.Position, t.pos) < logD then
                log, logD = part, caravan.flatDist(part.Position, t.pos)
            end
        end
        if log and r then
            last = os.clock()
            if not tried[log] then eaten += 1 end
            tried[log] = (tried[log] or 0) + 1
            if (r.Position - log.Position).Magnitude > 5 then caravan.teleport(CFrame.new(log.Position + Vector3.new(0, 2.5, 0))) end
            chompEvent:FireServer(log:GetAttribute("NodeId"))
            task.wait(0.25)
        else
            task.wait(0.1)
        end
    end
    return eaten > 0 and "mined" or "failed"
end

-- One turn at the trees, nearest first. Returns false when the whole pass has to end.
function autopilot.woodSession(go)
    local m = autopilot.mine
    local function mats() return (cosmetics.getProfile() or {}).Materials or {} end
    local wanted = false
    for _, r in ipairs(m.RESOURCES) do
        if r.kind == "wood" and autopilot.mineNeeds(r.id, mats()) then wanted = true break end
    end
    if not wanted then return true end
    local last, note, tally = autopilot.chopTrees(go, function(id) return autopilot.mineNeeds(id, mats()) end, function(id)
        m.status = "chopping " .. id .. " · have " .. luckyCrates.count(mats(), id)
    end)
    m.last, m.note = last, note or m.note
    for got, n in pairs(tally) do m.tally[got] = (m.tally[got] or 0) + n end
    return not tally.stop
end

-- Chops the trees whose wood `wants`, nearest first. Returns the last result, a note and the results counted.
function autopilot.chopTrees(go, wants, status)
    local since, failed, last, tally = os.clock(), 0, nil, {}
    local trees, weak = autopilot.woodTrees(wants)
    if #trees == 0 and weak then return last, "Hind Strength is too low for the trees you picked", tally end
    while #trees > 0 and os.clock() - since < autopilot.wood.CYCLE do
        if not go() then
            tally.stop = 1
            return last, nil, tally
        end
        local at, best, bestD = getRootPos(root) or Vector3.zero, nil, math.huge
        for i = #trees, 1, -1 do
            local t = trees[i]
            if not t.model.Parent or t.model:GetAttribute("CowTreeFelled") == true or not wants(t.id) then
                table.remove(trees, i)
            end
        end
        for i, t in ipairs(trees) do
            local d = (t.pos - at).Magnitude
            if d < bestD then best, bestD = i, d end
        end
        if not best then break end
        local t = table.remove(trees, best)
        status(t.id)
        local got = autopilot.chopTree(t, go)
        last = t.id .. " " .. got
        tally[got] = (tally[got] or 0) + 1
        if got == "stop" then return last, nil, tally end
        failed = got == "failed" and failed + 1 or 0
        if failed >= 4 then return last, "Wood: 4 trees in a row gave nothing", tally end
    end
    return last, nil, tally
end

-- ---------- Fishing: every fishing goal shares one session, as each cast can bring any of them ----------
autopilot.fish = {
    DOCK = Vector3.new(-673, 700.5, 50), -- Fisherman's dock: the spots only exist on the client around here
    RANGE = 16,          -- FishingConfig.SpotRange 18
    COOLDOWN = 8.2,      -- FishingConfig.CooldownSeconds 8, counted from the start of the cast
    MAX_REFUSED = 8,
    CYCLE = 135,         -- FishingConfig.SpotCycleSeconds: one turn at the water per resource cycle
    readyAt = 0, casts = 0,
}

function autopilot.onFishing(a)
    local f, now = autopilot.fish, workspace:GetServerTimeNow()
    f.phase, f.code = a.Phase, a.Code
    if a.Phase == "Casting" then
        f.readyAt = (tonumber(a.StartedAt) or now) + f.COOLDOWN
        f.casts += 1
    elseif a.Phase == "Result" then
        f.caught = type(a.Result) == "table" and (a.Result.Id or a.Result.Kind) or nil
    elseif a.Phase == "Denied" then
        f.readyAt = tonumber(a.ReadyAt) and a.ReadyAt + 0.2 or now + 1
    end
end

do
    local clientEvent = cowRemotes:FindFirstChild("ClientEvent")
    if clientEvent and clientEvent:IsA("RemoteEvent") then
        table.insert(scriptConnections, clientEvent.OnClientEvent:Connect(function(name, a)
            if name == "FishingEvent" and type(a) == "table" then autopilot.onFishing(a) end
        end))
    end
end

-- Nearest spot with fish in it, its position, its distance; and how many spots are loaded
function autopilot.fishingSpot()
    local at = getRootPos(root) or Vector3.zero
    local best, bestPos, bestD, loaded = nil, nil, math.huge, 0
    for _, spot in ipairs(game:GetService("CollectionService"):GetTagged("CowFishingSpot")) do
        if spot:IsDescendantOf(workspace) then
            loaded += 1
            local pos = spot:IsA("BasePart") and spot.Position or spot:GetPivot().Position
            local d = (pos - at).Magnitude
            if d < bestD and spot:GetAttribute("CowFishingSpotActive") == true then best, bestPos, bestD = spot, pos, d end
        end
    end
    return best, bestPos, bestD, loaded
end

-- Fishes until no fishing goal is left. Returns false when the whole pass has to end.
function autopilot.fishSession(go)
    local m, f = autopilot.mine, autopilot.fish
    local function wanted()
        local mats, list = (cosmetics.getProfile() or {}).Materials or {}, {}
        for _, r in ipairs(m.RESOURCES) do
            if r.kind == "fish" and autopilot.mineNeeds(r.id, mats) then table.insert(list, r.label) end
        end
        return #list > 0 and table.concat(list, ", ") or nil
    end
    if not wanted() then return true end
    if (cosmetics.getProfile() or {}).FishermanQuestCompleted ~= true then
        m.note = "Fishing needs the Fisherman's Quest finished first"
        return true
    end
    m.status = "going fishing"
    if select(4, autopilot.fishingSpot()) == 0 then
        if not caravan.land(CFrame.new(f.DOCK + Vector3.new(0, 3.5, 0))) then
            m.note = "The dock didn't load"
            return not caravan.blocked()
        end
        local t0 = os.clock()
        while select(4, autopilot.fishingSpot()) == 0 do
            if not go() then return false end
            if os.clock() - t0 > 20 then
                m.note = "No fishing spots loaded at the dock"
                return true
            end
            task.wait(0.2)
        end
    end
    local refused, since = 0, os.clock()
    while true do
        local goals = wanted()
        if not goals or os.clock() - since > f.CYCLE then return true end
        if not go() then return false end
        local spot, pos, d = autopilot.fishingSpot()
        m.status = (spot and "fishing for " or "waiting for fish: ") .. goals .. (f.caught and (" · last catch " .. f.caught) or "")
        if spot and d > f.RANGE then
            caravan.teleport(CFrame.lookAt(pos + Vector3.new(0, 4, 8), pos + Vector3.new(0, 4, 0)))
            task.wait(0.5) -- the server has to see the cow at the spot first
        elseif spot and workspace:GetServerTimeNow() >= f.readyAt then
            f.phase, f.code = nil, nil
            dailies.fire("FishingRequest", "Cast", spot)
            autopilot.waitFor(3, function() return f.phase ~= nil end)
            if f.phase == "Casting" then
                -- The cow stays until the catch is in, whatever else is waiting
                autopilot.waitFor(10, function() return f.phase ~= "Casting" end)
            end
            m.last = "cast " .. tostring(f.phase) .. " " .. tostring(f.phase == "Result" and f.caught or f.code)
            if f.code == "QuestLocked" or f.code == "InventoryFull" then
                m.note = f.code == "InventoryFull" and "Inventory is full: fishing stopped" or "Fishing needs the Fisherman's Quest finished first"
                return true
            end
            refused = f.phase == "Result" and 0 or refused + 1
            if refused >= f.MAX_REFUSED then
                m.note = "Fishing stopped: " .. refused .. " casts refused (" .. tostring(f.code or "no answer") .. ")"
                return true
            end
            if f.phase == nil then f.readyAt = workspace:GetServerTimeNow() + 2 end
        end
        task.wait(0.2)
    end
end

-- One pass over every resource below its goal, then the cow goes back where it was
function autopilot.minePass(token)
    local m = autopilot.mine
    local started, interrupted = os.clock(), false
    local savedCF, cow = getRootCFrame(root), resolveCharacter()
    -- Loaded in the middle of a mining trip: the cave is no place to come back to
    if (savedCF.Position - fieldraid.CAMP_POS).Magnitude > 2500 then savedCF = CFrame.new(fieldraid.CAMP_POS + Vector3.new(0, 4, 0)) end
    m.home = savedCF
    if chomp.mode == "Natural" then chomp.stopNatural() end
    fieldraid.stopWalk()
    local function stop(why)
        m.why = why
        return false
    end
    local function go()
        if not autopilot.alive(token) then return stop("Autopilot off") end
        if m.spent + os.clock() - started > m.LIMIT then return stop("time limit") end
        local blocked = caravan.blocked()
        if blocked and blocked ~= "bot check" and blocked ~= "dead" then -- a stun passes
            autopilot.waitFor(10, function() return not caravan.blocked() end)
            blocked = caravan.blocked()
        end
        if blocked then return stop(blocked) end
        local hearts = dodge.getLocalPlayerHearts()
        if hearts and dodge.normalPlayerHearts > 0 and hearts <= dodge.normalPlayerHearts * 0.34 then return stop("low hearts") end
        local first = autopilot.nextUp()
        if first then interrupted = true return stop(first) end
        local now = os.clock()
        if now - cache.lastBackgroundTime > 1.5 then -- the main loop is paused: keep the mob list fresh
            cache.lastBackgroundTime = now
            task.spawn(cache.cacheBackgroundElements)
        end
        return true
    end
    m.note, m.why, m.tally = nil, "cycle done", {}
    if not m.cut then m.spent = 0 end
    local WOOD, FISH = #m.RESOURCES + 1, #m.RESOURCES + 2
    local stage = m.cut or 1
    local ok, err = pcall(function()
        for i, r in ipairs(m.RESOURCES) do
            if i < stage then continue end
            m.anyUp = false
            if not r.kind then
                stage = i
                if not autopilot.mineResource(r, go) then return end
            end
            -- Somebody else mined it: back to raiding, the rest waits for Mithril too
            if r.id == "MithrilOre" and autopilot.mineNeeds(r.id, (cosmetics.getProfile() or {}).Materials or {}) and not m.anyUp
                and not autopilot.armorOres() and autopilot.fillerNow() ~= autopilot.FARMS then
                m.mithrilAt = os.clock() + m.RECHECK -- not a trip to the cave after every raid
                stop("Mithril not back yet")
                return
            end
        end
        if stage <= WOOD then
            stage = WOOD
            if not autopilot.woodSession(go) then return end
        end
        stage = FISH
        autopilot.fishSession(go)
    end)
    if not ok then m.note = "Resource farming error: " .. tostring(err) end
    -- Never move the cow out of a human check
    while farm.botCheckActive do task.wait(1) end
    pcall(function()
        -- A cow that died on the way is already back in town
        if resolveCharacter() == cow then caravan.land(savedCF) end
        farm.lastStuckCheckPos, farm.lastStuckCheckTime, farm.currentTargetNode = nil, 0, nil
    end)
    -- Mithril wasn't part of it (goal reached or not picked): its respawn time still sets the pace
    if not interrupted and not autopilot.mineNeeds("MithrilOre", (cosmetics.getProfile() or {}).Materials or {}) then
        m.mithrilAt = math.max(m.mithrilAt, os.clock() + m.RESPAWN)
    end
    -- Cut short: the same cycle carries on afterwards from where it was, still within its time limit
    if interrupted then
        m.cut, m.spent = stage, m.spent + os.clock() - started
    else
        m.cut, m.raided, m.restAt = nil, false, os.clock() + 30
    end
    fieldraid.returnedAt = os.clock() -- gives the daily queue its turn before the next raid
    m.running = false
    autopilot.release("resources")
end

-- @file 72-autopilot-gear.lua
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

-- @file 73-autopilot-settings.lua
-- AUTOPILOT LOCK BEGIN (scripts/test_autopilot.py runs this block with stubs)
-- One farm has the cow at a time. Each claims it before its first move and releases it after its last one.
-- Claiming never yields, so two farms can't both succeed. Without Autopilot there is no lock.

-- Who really has the cow, from live state: also right after a reload, when nobody has claimed anything
function autopilot.holder()
    if autopilot.active then return "rebirth" end
    if caravan.active then return "caravan" end
    if fieldraid.inRaid() or plr:GetAttribute("CowFieldRaidRewardRoom") ~= nil then return "raid" end
    if dailies.paused or dailies.raftOwned or dailies.fishOwned then return "dailies" end
    if rafting.voyage or rafting.goingHome or rafting.isSailing or rafting.onTeam() then return "rafting" end
    if bake.running then return "bakehouse" end
    if fieldraid.smith.returnCF then return "smith" end
    if autopilot.mine.running then return "resources" end
    if autopilot.gear.running then return "gear" end
    -- Requested but not visible yet: a raid start that was just sent, a caravan about to be taken over
    return autopilot.owner
end

function autopilot.claim(who)
    if not autopilot.enabled then return true end
    local holder = autopilot.holder()
    if holder ~= nil and holder ~= who then return false end
    autopilot.owner = who
    return true
end

function autopilot.release(who)
    if autopilot.owner == who then autopilot.owner = nil end
end

-- Safety net, once per scheduler step: a farm that was switched off or crashed can't keep its claim
autopilot.OWNER_ALIVE = {
    rebirth = function() return autopilot.active end,
    caravan = function() return caravan.active end,
    raid = function()
        return fieldraid.inRaid() or plr:GetAttribute("CowFieldRaidRewardRoom") ~= nil or fieldraid.auto
            or os.clock() - (fieldraid.lastStartTry or 0) < fieldraid.START_WAIT
    end,
    dailies = function() return dailies.paused ~= nil or dailies.raftOwned or dailies.fishOwned end,
    smith = function() return fieldraid.smith.enabled end,
    resources = function() return autopilot.mine.running end,
    gear = function() return autopilot.gear.running end,
    rafting = function() return rafting.voyage ~= nil end,
}
function autopilot.checkOwner()
    local alive = autopilot.OWNER_ALIVE[autopilot.owner]
    if alive and not alive() then autopilot.owner = nil end
end

-- Something that goes before the next raid or the daily queue is ready to run
function autopilot.nextUp()
    if autopilot.gear.due then return autopilot.gear.due end
    if caravan.enabled and caravan.live then return "caravan" end
    if autopilot.rebirthReady then return "rebirth" end
    if fieldraid.smithDue() then return "Blacksmith shift" end
    if autopilot.dailiesDue then return autopilot.DAILIES end
    if autopilot.mine.due then return "resource farming" end
    return nil
end
-- AUTOPILOT LOCK END

-- AUTOPILOT SETTINGS BEGIN (scripts/test_autopilot.py runs this block with stubs)
-- The settings Autopilot runs with: { flag, want } for toggles, plus a label for one entry of a multi dropdown
function autopilot.wanted()
    local list = {}
    local function set(flag, want, label) table.insert(list, { flag = flag, want = want, label = label }) end
    set("Toggle_AutoDismissRewards", true)
    local filler, rush = autopilot.fillerNow(), autopilot.rush == true
    if filler ~= "Keep Current" then
        local raid = filler == "Field Raid"
        set("Toggle_Fish", false)
        set("Toggle_OreFarm", false)
        set("Toggle_Rafting_AutoLoop", false)
        set("Toggle_Rafting_Enabled", false)
        set("Toggle_AutoBake", false)
        set("Toggle_Farm", filler == "Grazing" or filler == autopilot.CLEARING) -- its home radius would fight the walk to the raid camp
        set("Toggle_FieldRaidAuto", raid)
        set("Toggle_Chomp", true)
        set("Toggle_MobAura", true)
        if filler == autopilot.CLEARING then set("Toggle_AutoDodge", true) end -- fjord spiders and blue snakes
    end
    if autopilot.caravans then
        set("Toggle_CaravanAutofarm", not rush)
    end
    if autopilot.smith then
        set("Toggle_SmithShift", not rush)
        set("Dropdown_LuckyCrates", true, "Blacksmith Crate")
    end
    if autopilot.lanterns then -- lanterns drop from the two quest boxes
        set("Dropdown_LuckyCrates", true, "Sly Moon Box")
        set("Dropdown_LuckyCrates", true, "Fisherman Box")
    end
    if not autopilot.crates then
        set("Toggle_LuckyCrates", false)
    elseif autopilot.smith or autopilot.lanterns then
        set("Toggle_LuckyCrates", true)
    end
    if autopilot.dailies then
        for _, opt in ipairs(ui.optionDropdowns.Dropdown_DailiesQueue.options) do
            set("Dropdown_DailiesQueue", true, opt.label)
        end
        set("Toggle_Dailies", not rush)
    end
    return list
end

autopilot.READ = {
    Toggle_AutoDismissRewards = function() return fieldraid.autoDismiss == true end,
    Toggle_AutoBake = function() return bake.enabled == true end,
    Toggle_AutoDodge = function() return dodge.auto == true end,
    Toggle_LuckyCrates = function() return luckyCrates.enabled == true end,
    Toggle_Dailies = function() return dailies.enabled == true end,
}
for _, p in ipairs(dailies.PAUSABLE) do autopilot.READ[p.flag] = p.on end

function autopilot.readSetting(e)
    if e.label then return ui.optionDropdowns[e.flag].state[e.label] == true end
    return autopilot.READ[e.flag]()
end

function autopilot.writeSetting(e, value)
    if e.label then ui.setOption(e.flag, e.label, value) else dailies.setFlag(e.flag, value) end
end

function autopilot.settingKey(e) return e.flag .. (e.label and ("|" .. e.label) or "") end

-- Kept on disk: after a rejoin the hub loads Autopilot's settings, so the user's own are only in this file
function autopilot.loadSettings()
    if autopilot.saved then return end
    autopilot.saved = {}
    local path = hub.accountPath(autopilot.SETTINGS_FILE)
    local ok, data = pcall(function() return isfile(path) and HttpService:JSONDecode(readfile(path)) end)
    if not ok or type(data) ~= "table" then return end
    for key, e in pairs(data) do
        if type(e) == "table" and type(e.flag) == "string" and type(e.value) == "boolean"
            and (e.label == nil and autopilot.READ[e.flag]
                or e.label and ui.optionDropdowns[e.flag] and ui.optionDropdowns[e.flag].state[e.label] ~= nil) then
            autopilot.saved[key] = e
        end
    end
end

function autopilot.storeSettings()
    if writefile then
        pcall(writefile, hub.accountPath(autopilot.SETTINGS_FILE), HttpService:JSONEncode(autopilot.saved or {}))
    end
end

-- Puts one of the user's settings back. Farms the daily queue holds paused are changed in its resume list instead.
function autopilot.restoreSetting(e)
    if dailies.paused and not e.label then
        for _, p in ipairs(dailies.PAUSABLE) do
            if p.flag == e.flag then
                local at = table.find(dailies.paused, e.flag)
                if e.value and not at then table.insert(dailies.paused, e.flag)
                elseif at and not e.value then table.remove(dailies.paused, at) end
                dailies.savePaused()
                return
            end
        end
    end
    if autopilot.readSetting(e) ~= e.value then autopilot.writeSetting(e, e.value) end
end

-- Remembers the user's settings, then keeps the hub on Autopilot's
function autopilot.applySettings()
    if dailies.paused or bake.running or rafting.voyage or rafting.goingHome then return end -- they put back what they changed
    if rafting.isSailing or rafting.onTeam() then
        -- Let the voyage end, but don't start another
        if autopilot.filler ~= "Keep Current" and rafting.autoLoop then
            autopilot.loadSettings()
            autopilot.saved.Toggle_Rafting_AutoLoop = autopilot.saved.Toggle_Rafting_AutoLoop
                or { flag = "Toggle_Rafting_AutoLoop", value = true }
            autopilot.storeSettings()
            dailies.setFlag("Toggle_Rafting_AutoLoop", false)
        end
        return
    end
    autopilot.loadSettings()
    local list, managed, changed = autopilot.wanted(), {}, false
    for _, e in ipairs(list) do
        local key = autopilot.settingKey(e)
        managed[key] = true
        if not autopilot.saved[key] then
            autopilot.saved[key], changed = { flag = e.flag, label = e.label, value = autopilot.readSetting(e) }, true
        end
    end
    -- An Autopilot option was switched off: that part goes back to how the user had it
    for key, e in pairs(autopilot.saved) do
        if not managed[key] then
            autopilot.restoreSetting(e)
            autopilot.saved[key], autopilot.applied[key], changed = nil, nil, true
        end
    end
    if changed then autopilot.storeSettings() end -- before touching anything
    for _, e in ipairs(list) do
        local key = autopilot.settingKey(e)
        if autopilot.readSetting(e) ~= e.want then
            autopilot.writeSetting(e, e.want)
            if autopilot.applied[key] == 1 then
                autopilot.applied[key] = 2 -- say it once per setting
                safeNotify({ Title = "Autopilot", Content = "Autopilot controls " .. (e.label or string.gsub(e.flag, "^%a+_", ""))
                    .. ". Turn Autopilot off to change it.", Duration = 5 })
            end
        end
        autopilot.applied[key] = autopilot.applied[key] or 1
    end
end

function autopilot.restoreSettings()
    autopilot.loadSettings()
    local dailiesEntry = autopilot.saved.Toggle_Dailies
    for key, e in pairs(autopilot.saved) do
        if key ~= "Toggle_Dailies" then autopilot.restoreSetting(e) end
    end
    if dailiesEntry then autopilot.restoreSetting(dailiesEntry) end -- last: stopping it resumes what it paused
    autopilot.saved, autopilot.applied = {}, {}
    autopilot.storeSettings()
    autopilot.saved = nil
end

-- AUTOPILOT SETTINGS END

-- @file 74-autopilot-loop.lua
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

-- @file 75-ui-autopilot.lua
-- ==========================
-- UI SETUP: Autopilot Tab
-- ==========================
do
    local AutoTab = tabs.Autopilot

    AutoTab:CreateSection({ Name = "Autopilot" })
    if AutoTab.CreateParagraph then
        pcall(function() autopilot.statusCard = AutoTab:CreateParagraph({ Title = "Autopilot", Content = autopilot.status }) end)
    end

    AutoTab:CreateToggle({
        Name = "Enable Autopilot",
        CurrentValue = false,
        Flag = "Toggle_Autopilot",
        Callback = function(Value)
            autopilot.enabled = Value
            if Value then autopilot.start() else autopilot.stop() end
        end,
    })

    ui.optionDropdown(AutoTab, "Autopilot Options", "Dropdown_AutopilotOptions", {
        { label = "Auto Upgrades", default = true, fn = function(Value) autopilot.upgrades = Value end },
        { label = "Auto Aura", default = true, fn = function(Value) autopilot.aura = Value end },
        { label = "Auto Dailies", default = true, fn = function(Value) autopilot.dailies = Value end },
        { label = "Spirit Lanterns", default = true, fn = function(Value) autopilot.lanterns = Value end },
        { label = "Caravans", default = true, fn = function(Value) autopilot.caravans = Value end },
        { label = "Blacksmith Crates", default = true, fn = function(Value) autopilot.smith = Value end },
    })

    AutoTab:CreateToggle({
        Name = "Open Crates (off = only collect them)",
        CurrentValue = true,
        Flag = "Toggle_AutopilotCrates",
        Callback = function(Value) autopilot.crates = Value end,
    })

    AutoTab:CreateToggle({
        Name = "Auto-Upgrade and Aura While Autopilot Is Off",
        CurrentValue = false,
        Flag = "Toggle_AutoUpgrade",
        Callback = autopilot.setAutoUpgrade,
    })

    AutoTab:CreateSection({ Name = "Farms, First One Goes First" })
    for _, f in ipairs({
        { "1. Rebirth", "Rebirth", function(Value) autopilot.rebirth = Value end },
        { "2. Mining", "Mining", function(Value) autopilot.mine.on.ore = Value end },
        { "3. Wood", "Wood", function(Value) autopilot.mine.on.wood = Value end },
        { "4. Fishing", "Fishing", function(Value) autopilot.mine.on.fish = Value end },
    }) do
        AutoTab:CreateToggle({ Name = f[1], CurrentValue = true, Flag = "Toggle_Autopilot" .. f[2], Callback = f[3] })
    end

    AutoTab:CreateDropdown({
        Name = "Farm Between Tasks",
        Options = { "Field Raid", "River Rafting", "Grazing", autopilot.CLEARING, "Keep Current" },
        CurrentOption = { "Field Raid" },
        MultipleOptions = false,
        Flag = "Dropdown_AutopilotFiller",
        Callback = function(Options)
            autopilot.filler = (type(Options) == "table" and Options[1]) or Options or "Field Raid"
        end,
    })

    for _, group in ipairs({
        { section = "Resource Farming", name = "Resources to Farm", flag = "Dropdown_AutopilotResources", kind = nil },
        { section = "Wood", name = "Wood to Farm", flag = "Dropdown_AutopilotWood", kind = "wood" },
        { section = "Fishing Materials", name = "Materials to Fish For", flag = "Dropdown_AutopilotFishing", kind = "fish" },
    }) do
        AutoTab:CreateSection({ Name = group.section })
        local options = {}
        for _, r in ipairs(autopilot.mine.RESOURCES) do
            if r.kind == group.kind then
                table.insert(options, { label = r.label, default = false, fn = function(Value)
                    autopilot.mine.pick[r.id] = Value
                    autopilot.mine.raided, autopilot.mine.mithrilAt, autopilot.mine.cut = true, -math.huge, nil -- a new pick starts with the next free moment
                end })
            end
        end
        ui.optionDropdown(AutoTab, group.name, group.flag, options)
        for _, r in ipairs(autopilot.mine.RESOURCES) do
            if r.kind == group.kind then
                AutoTab:CreateInput({
                    Name = r.label .. " Goal (0 = no limit)",
                    CurrentValue = "0",
                    PlaceholderText = "Stop at this many in your inventory",
                    RemoveTextAfterFocusLost = false,
                    Flag = "Input_AutopilotGoal_" .. r.id,
                    Callback = function(Text)
                        local goal = autopilot.mineGoal(Text)
                        if goal then
                            autopilot.mine.goal[r.id] = goal
                        else
                            safeNotify({ Title = "Autopilot", Content = r.label .. " goal must be a number, like 500 or 5k. Kept "
                                .. (autopilot.mine.goal[r.id] or 0) .. ".", Duration = 5 })
                        end
                    end,
                })
            end
        end
    end

    AutoTab:CreateSection({ Name = "Rebirth" })

    AutoTab:CreateSlider({
        Name = "Reasonable Rebirth Time (above it: lanterns, then other farms first)",
        Range = {0.5, 24},
        Increment = 0.5,
        Suffix = " h",
        CurrentValue = 3,
        Flag = "Slider_AutopilotTargetHours",
        Callback = function(Value) autopilot.targetHours = Value end,
    })

    AutoTab:CreateSlider({
        Name = "Stop At Rebirth (0 = never)",
        Range = {0, 100},
        Increment = 1,
        Suffix = "",
        CurrentValue = 0,
        Flag = "Slider_AutopilotStopAt",
        Callback = function(Value) autopilot.stopAt = Value end,
    })
end

-- @file 80-ui-settings.lua
-- ==========================
-- UI SETUP: Settings Tab
-- ==========================
do
    local SettingsTab = tabs.Settings

    SettingsTab:CreateSection({ Name = "Performance & Anti-Lag" })

    ui.optionDropdown(SettingsTab, "Performance", "Dropdown_Performance", {
        { label = "Map Optimizer", default = false, fn = function(Value)
            mapOptimizer.enabled = Value
            if Value then
                mapOptimizer.applyToWorld()
                mapOptimizer.startStreamHook()
                if Window and Window.Notify then
                    Window:Notify({
                        Title = "Anti-Lag Optimizer Enabled",
                        Content = "Simplified map materials, disabled heavy shadows/particles, and hooked chunk streaming.",
                        Duration = 3.5,
                    })
                end
            else
                mapOptimizer.stopStreamHook()
            end
        end },
        { label = "Auto-Clean Chunks", default = true, fn = function(Value)
            mapOptimizer.autoCleanStreamed = Value
        end },
        { label = "Disable 3D Render", default = false, fn = function(Value)
            pcall(function()
                RunService:Set3dRenderingEnabled(not Value)
            end)
        end },
    })

    SettingsTab:CreateSlider({
        Name = "FPS Cap (0 = off)",
        Range = {0, 60},
        Increment = 1,
        Suffix = "FPS",
        CurrentValue = 0,
        Flag = "Slider_FPSCapOrOff",
        Callback = function(Value)
            fps.capEnabled = Value > 0
            if fps.capEnabled then fps.currentCap = math.max(15, Value) end
            if setfpscap then pcall(function() setfpscap(fps.capEnabled and fps.currentCap or 60) end) end
        end,
    })

    SettingsTab:CreateSection({ Name = "Visuals / ESP" })

    ui.optionDropdown(SettingsTab, "ESP", "Dropdown_ESP", {
        { label = "Pen Boundary", default = false, fn = function(Value)
            penESP.show = Value
            penESP.update()
        end },
        { label = "Team Chest", default = false, fn = function(Value)
            chestESP.show = Value
            chestESP.update()
        end },
    })

    SettingsTab:CreateSection({ Name = "Teleports" })
    do
        local TELEPORTS = {
            { "Farming Area", function() farm.teleportTo(CFrame.new(6269, 706, -185)) end },
            { "Barn", function() task.spawn(caravan.teleportBarn) end },
            { "Town Auction", function() townAuction.teleportToStore() end },
            { "Fisherman Dock", function()
                -- Dock end of the Fisherman's walking route; fixed fallback if the house hasn't streamed in
                local ok, spot = pcall(function()
                    return workspace.CowWorld.Geometry.FarmerHouses.FishermansForest_FishermansHouse.FishingRoute["07_FishingSpot"]
                end)
                local pos = ok and spot and spot.Position or Vector3.new(-673, 700.5, 50)
                farm.teleportTo(CFrame.new(pos + Vector3.new(0, 3.5, 0), pos + Vector3.new(10, 3.5, 0)))
            end },
            { "Raft Yard Dock", function() rafting.teleportToRaftYard() end },
            { "Above Raft Deck", function() rafting.teleportToDeck() end },
        }
        local names, pick = {}, TELEPORTS[1][1]
        for _, t in ipairs(TELEPORTS) do table.insert(names, t[1]) end
        -- Picking only selects; the button teleports, so a saved pick never teleports on load
        SettingsTab:CreateDropdown({
            Name = "Teleport Location",
            Options = names,
            CurrentOption = { pick },
            MultipleOptions = false,
            Flag = "Dropdown_TeleportTarget",
            Callback = function(Option) pick = type(Option) == "table" and Option[1] or Option end,
        })
        SettingsTab:CreateButton({
            Name = "Teleport",
            Callback = function()
                for _, t in ipairs(TELEPORTS) do
                    if t[1] == pick then t[2]() return end
                end
            end,
        })
    end

    SettingsTab:CreateSection({ Name = "AFK Auto-Rejoin" })

    SettingsTab:CreateSlider({
        Name = "Auto-Rejoin & Resume Every (0 = off)",
        Range = {0, 12.0},
        Increment = 0.5,
        Suffix = " Hours",
        CurrentValue = 6.0,
        Flag = "Slider_AFKRejoin",
        Callback = function(Value)
            afkRelog.enabled = Value > 0
            if Value > 0 then
                afkRelog.interval = Value * 3600
                afkRelog.targetRejoinTime = os.time() + afkRelog.interval
            end
            afkRelog.updateUI()
        end,
    })

    pcall(function()
        afkRelog.statusCard = SettingsTab:CreateParagraph({
            Title = "AFK Rejoin Timer: Initializing...",
            Content = "State persistence: Ready"
        })
    end)

    SettingsTab:CreateSection({ Name = "Debug Logs & Script Controls" })

    ui.optionDropdown(SettingsTab, "Debug Logs (cowhub/chomplogs, caravan)", "Dropdown_DebugLogs", {
        { label = "Chomp Log", default = false, fn = function(Value) chomp.setDebug(Value) end },
        { label = "Caravan Log", default = false, fn = function(Value) caravan.setDebug(Value) end },
    })

    SettingsTab:CreateButton({
        Name = "Close Script & Destroy UI",
        Callback = function()
            pcall(function()
                if auction.scannerRunning and httpRequest and WEBHOOK_URL ~= "" then
                    task.spawn(function()
                        pcall(function()
                            httpRequest({
                                Url = WEBHOOK_URL,
                                Method = "POST",
                                Headers = {["Content-Type"] = "application/json"},
                                Body = HttpService:JSONEncode({["embeds"] = {{
                                    ["title"] = "🛑 Scanner Offline",
                                    ["description"] = "The script has been closed and the auction scanner is no longer active.",
                                    ["color"] = 0xFF0000,
                                    ["footer"] = {["text"] = "Auction Scanner • " .. os.date("%X")}
                                }}})
                            })
                        end)
                    end)
                end

                farm.on = false
                farm.autoChomp = false
                pcall(_G.CowHubChompCleanup)
                farm.autoChompMobs = false
                farm.autoFish = false
                autopilot.enabled = false
                autopilot.upgradeToken = nil
                _G.CowHubAutopilotToken = nil
                fieldraid.auto = false
                fieldraid.smith.enabled = false
                dailies.enabled = false
                bake.enabled = false
                _G.CowHubDailiesToken = nil
                _G.CowHubBakeToken = nil
                _G.CowHubSmithToken = nil
                cache.cleanupRippleTracking()
                dodge.auto = false

                if manatite then
                    pcall(function()
                        manatite.auto = false
                        manatite.showESP = false
                        manatite.cleanupVisuals()
                        manatite.model = nil
                        manatite.target = nil
                        manatite.payload = nil
                    end)
                end

                if mithril then
                    pcall(function()
                        mithril.auto = false
                        mithril.showESP = false
                        mithril.cleanupVisuals()
                        mithril.model = nil
                        mithril.orePart = nil
                        mithril.payload = nil
                    end)
                end

                if dodge then pcall(dodge.stop) end

                if afkRelog then
                    pcall(function()
                        afkRelog.enabled = false
                        afkRelog.isRejoining = false
                    end)
                end

                auction.scannerRunning = false
                pcall(function()
                    penESP.show = false
                    penESP.update()
                end)
                pcall(function()
                    chestESP.show = false
                    chestESP.update()
                end)

                pcall(function() table.clear(cache.activeAuraMobs) end)
                pcall(function() table.clear(cache.mithrilCaveMobSet) end)

                pcall(function()
                    if successVIM and VirtualInput then
                        VirtualInput:SendKeyEvent(false, Enum.KeyCode.E, false, game)
                    elseif keyrelease then
                        keyrelease(0x45)
                    elseif VirtualUser then
                        VirtualUser:SetKeyUp("0x65")
                    end
                end)

                for _, conn in ipairs(auction.connections) do
                    if conn and conn.Disconnect then
                        pcall(function() conn:Disconnect() end)
                    end
                end
                table.clear(auction.connections)

                auction.autoBidLoopRunning = false
                for _, conn in ipairs(auction.autoBidConnections) do
                    if conn and conn.Disconnect then
                        pcall(function() conn:Disconnect() end)
                    end
                end
                table.clear(auction.autoBidConnections)
                table.clear(auction.cards)
                table.clear(auction.customBidAmounts)

                if townAuction and townAuction.cleanup then
                    pcall(function() townAuction.cleanup() end)
                end

                if rafting and rafting.cleanup then
                    pcall(function() rafting.cleanup() end)
                end

                for _, conn in ipairs(scriptConnections) do
                    if conn and conn.Disconnect then
                        pcall(function() conn:Disconnect() end)
                    end
                end
                pcall(dailies.stop)
                hub.killAll()
                chomp.watchStats(false)
                if mapOptimizer and mapOptimizer.stopStreamHook then
                    pcall(function() mapOptimizer.stopStreamHook() end)
                end
                table.clear(scriptConnections)

                pcall(function() RunService:Set3dRenderingEnabled(true) end)
                if setfpscap then pcall(function() setfpscap(60) end) end

                if HeartbeatConnection then
                    pcall(function() HeartbeatConnection:Disconnect() end)
                    HeartbeatConnection = nil
                end
                pcall(function() if humanoid then humanoid:Move(Vector3.zero, false) end end)

                _G.CowHubLoaded = nil
                _G.CowHubRayfield = nil
                _G.CowHubWindow = nil
                _G.CowHubConnections = nil
                _G.CowHubHeartbeat = nil
            end)

            task.delay(0.05, function()
                pcall(function()
                    if Rayfield and Rayfield.Destroy then
                        Rayfield:Destroy()
                    elseif Window and Window.Unload then
                        Window:Unload()
                    end
                end)
            end)
        end,
    })

    -- Gen2 buttons have no text-alignment option, so centre this label on the built GUI.
    task.spawn(function()
        local text = "Close Script & Destroy UI"
        for _ = 1, 10 do
            task.wait(0.5)
            local roots = {}
            if gethui then pcall(function() table.insert(roots, gethui()) end) end
            pcall(function() table.insert(roots, game:GetService("CoreGui")) end)
            for _, guiRoot in ipairs(roots) do
                local ok, descendants = pcall(guiRoot.GetDescendants, guiRoot)
                if ok then
                    for _, label in ipairs(descendants) do
                        if (label:IsA("TextLabel") or label:IsA("TextButton")) and label.Text == text then
                            pcall(function()
                                label.TextXAlignment = Enum.TextXAlignment.Center
                                label.AutomaticSize = Enum.AutomaticSize.None
                                label.AnchorPoint = Vector2.new(0, label.AnchorPoint.Y)
                                label.Position = UDim2.new(0, 0, label.Position.Y.Scale, label.Position.Y.Offset)
                                label.Size = UDim2.new(1, 0, label.Size.Y.Scale, label.Size.Y.Offset)
                            end)
                            return
                        end
                    end
                end
            end
        end
    end)
end

-- ==========================
-- BOOT: Initialize 6-Hour AFK Timer & State Resume
-- (no asset preload: PreloadAsync on CowGame pulled every texture/mesh/sound into memory)
-- ==========================
afkRelog.startTimer()
afkRelog.checkAndResumeState()
-- @build cc5335e2dc432b16
