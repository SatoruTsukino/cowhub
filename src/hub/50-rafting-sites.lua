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

