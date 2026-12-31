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

