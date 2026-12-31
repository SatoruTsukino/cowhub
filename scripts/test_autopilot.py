#!/usr/bin/env python3
"""Runs the WOOD, WOOD LOGS, FISHING, WOOD TURN, FISHING TURN, GRASS PICK, RAID CHEST, RAID WALK, AUTOPILOT RATE, AUTOPILOT MATH, MINE, GEAR, LOCK and SETTINGS blocks, the CARAVAN ROAD, LAND and COAL blocks, and the RAFT HOME,
RAFT DOCK, PROMPT DISMISS, GROUND RECOVERY and DAILIES QUEST blocks of the hub (src/hub) under the luau CLI.

Usage: python3 scripts/test_autopilot.py
"""
import pathlib
import subprocess
import sys
import tempfile

import hub  # scripts/hub.py

STUB = """
local autopilot = {}
-- Same curves as the game's UpgradeConfig (Dec 2026 dump)
local defs = { BitePower = {135, 1.55, 25}, HindStrength = {250, 1.55, 10}, ChewSpeed = {175, 1.65, 15}, Rumen = {350, 1.72, 10} }
local UC = { Order = { "BitePower", "HindStrength", "ChewSpeed", "Rumen" } }
function UC.GetCost(id, level)
    local d = defs[id]
    if level >= d[3] then return nil end
    return math.floor(d[1] * d[2] ^ level / 5 + 0.5) * 5
end
"""

CHECKS = """
local P = autopilot.upgradePlan
assert(#P(UC, {}, 100, 25) == 0, "can't afford any")
local first = P(UC, {}, 135 + 175, 25)
assert(#first == 2 and first[1] == "BitePower" and first[2] == "ChewSpeed", "cheapest first, never more than held")
assert(#P(UC, {}, 1e12, 25) == 25, "one burst at a time")
assert(#P(UC, {}, 1e12, 1000, 500) == 9, "nothing dearer than the cap")
local all, levels = P(UC, {}, 1e12, 1000), {}
for _, id in ipairs(all) do levels[id] = (levels[id] or 0) + 1 end
assert(levels.BitePower == 25 and levels.HindStrength == 10 and levels.ChewSpeed == 15 and levels.Rumen == 10, "everything maxed")
assert(#P(UC, levels, 1e12, 25) == 0, "all maxed: nothing to buy")

local function need(full) return function(k) return math.ceil(full / 2 ^ k) end end
local L = autopilot.lanternsNeeded
assert(L(need(1000), 0, 1000, 5) == 0, "affordable: none")
assert(L(need(1000), 0, 300, 5) == 2, "fewest that reach the budget, not all five")
assert(L(need(1000), 0, 300, 1) == 1 and L(need(1e6), 0, 1, 6) == 6, "out of reach even with all: all are needed")
assert(L(need(1000), 0, 300, 0) == 0, "none owned")
assert(L(need(1000), 300, 300, 5) == 1, "held Calories cut the number needed")
assert(L(need(1000), 800, 300, 5) == 0, "nearly there: none")
autopilot.WAIT_SAMPLE = 1800
autopilot.filler, autopilot.upgradesLeft, autopilot.lanternWait = "Field Raid", true, true
assert(not autopilot.raidsDone(100) and not autopilot.raidsDone(nil), "upgrades left: keep raiding, whatever the rebirth does")
autopilot.upgradesLeft = false
assert(autopilot.raidsDone(100) and autopilot.raidsDone(nil), "all bought, rebirth too far off or not wanted")
autopilot.lanternWait = false assert(not autopilot.raidsDone(100), "raiding for the rebirth")
autopilot.filler = "Grazing" assert(not autopilot.raidsDone(nil), "not raiding anyway")
local H, T = autopilot.rebirthHours, autopilot.tooLong
assert(H(nil, 0, { perHour = 5, seconds = 9999 }) == nil and H(100, 0, { seconds = 9999 }) == nil, "no rebirth wanted, no rate yet")
assert(H(100, 0, { perHour = 5, seconds = 600 }) == nil, "ten minutes of income decide nothing")
assert(H(100, 50, { perHour = 5, seconds = 1800 }) == 10 and H(100, 120, { perHour = 5, seconds = 1800 }) == 0, "hours left")
assert(H(100, 0, { perHour = 0, seconds = 1800 }) == math.huge, "no income at all")
assert(not T(false, nil, 3) and not T(true, nil, 3), "unknown: farm on")
assert(not T(false, 3.5, 3) and T(false, 4, 3) and T(true, 3.5, 3) and not T(true, 3, 3), "no flapping around the target")
print("autopilot math ok")
"""


MINE_STUB = """
local autopilot = { filler = "Field Raid", gear = {}, mine = { running = false, raided = true, mithrilAt = -math.huge, pick = {}, goal = {},
    on = { ore = true, wood = true, fish = true } } }
autopilot.FARMS, autopilot.mine.restAt = "Resource Farming", -math.huge
function autopilot.fillerNow() return autopilot.filler end
local luckyCrates = {}
function luckyCrates.count(mats, id) return mats[id] or 0 end
"""

MINE_CHECKS = """
local G, m = autopilot.mineGoal, autopilot.mine
assert(G("") == 0 and G("0") == 0 and G("250") == 250 and G(" 1,500 ") == 1500, "plain numbers; blank = no limit")
assert(G("5k") == 5000 and G("1.5M") == 1500000, "k and m")
assert(G("abc") == nil and G("-5") == nil and G("5x") == nil and G("1.2.3") == nil, "not a number")
local mats = { MithrilOre = 68 }
assert(not autopilot.mineDue(mats) and autopilot.mineSummary(mats) == "", "nothing picked")
m.goal.MithrilOre = 100
assert(not autopilot.mineDue(mats), "a goal alone does not farm")
m.pick.MithrilOre = true
assert(autopilot.mineDue(mats), "below the goal")
mats.MithrilOre = 100
assert(not autopilot.mineDue(mats), "goal reached")
m.goal.MithrilOre = 0
assert(autopilot.mineDue(mats), "0 = no limit")
m.raided = false
assert(not autopilot.mineDue(mats), "one cycle, then a raid")
autopilot.lanternWait = true assert(autopilot.mineDue(mats), "waiting for lanterns: no raid in between") autopilot.lanternWait = false
autopilot.filler = "Grazing"
assert(autopilot.mineDue(mats), "no raids to wait for")
autopilot.filler, m.raided = "Field Raid", true
m.mithrilAt = os.clock() + 100
assert(not autopilot.mineDue(mats), "Mithril not back: keep raiding")
m.pick.CowCopper = true
assert(not autopilot.mineDue(mats), "the other ores wait for Mithril as well")
m.cut = 4
assert(autopilot.mineDue(mats), "a cycle cut short carries on")
m.cut = nil
autopilot.filler, m.raided = autopilot.FARMS, false
assert(autopilot.mineDue(mats), "no raids: neither Mithril nor a raid to wait for")
m.restAt = os.clock() + 30 assert(not autopilot.mineDue(mats), "a short rest between two cycles") m.restAt = -math.huge
assert(autopilot.mineRest("cycle done", { more = 1 }) == 0, "only out of time: straight on")
assert(autopilot.mineRest("cycle done", {}) == 30, "nothing left to get: rest")
assert(autopilot.mineRest("low hearts", { more = 1 }) == 30, "stopped for a reason: rest")
autopilot.filler, m.raided = "Field Raid", true
m.mithrilAt, m.running = -math.huge, true
assert(not autopilot.mineDue(mats), "one pass at a time")
m.running, m.pick, m.goal = false, { MithrilOre = true }, { MithrilOre = 100 }
m.mithrilAt = os.clock() + 100
autopilot.gear.need = { PigIron = 7, Chitin = 1 }
assert(autopilot.mineNeeds("PigIron", {}) and not autopilot.mineNeeds("CrazyCoal", {}), "ores for armor are mined without a pick")
assert(autopilot.mineDue({}), "they don't wait for Mithril")
m.raided = false assert(not autopilot.mineDue({}), "still one cycle per raid") m.raided = true
m.on.ore = false assert(not autopilot.mineDue({}), "Mining toggle off") m.on.ore = true
autopilot.gear.need = { PigIron = 7, MithrilOre = 2 } assert(not autopilot.mineDue({}), "Mithril armor waits for Mithril")
autopilot.gear.need = { Chitin = 1 } assert(not autopilot.mineDue({}), "no ore missing")
autopilot.gear.need, m.mithrilAt, m.goal = nil, -math.huge, {}
m.pick = { MapleLogs = true }
assert(autopilot.mineDue({}), "wood alone is farmed too")
m.on.wood = false
assert(not autopilot.mineDue({}) and autopilot.mineSummary({}) == "", "Wood toggle off")
m.on.wood = true
local rank, last = { ore = 1, wood = 2, fish = 3 }, 1
for _, r in ipairs(m.RESOURCES) do
    local k = rank[autopilot.mineKind(r.id)]
    assert(k >= last, "mining, then wood, then fishing")
    last = k
end
print("autopilot mine ok")
"""

ROAD_STUB = """
local CFG = { SCARE_SECONDS = 60, LOOT_MIN = 20 }
local caravan, clock = { Rules = {} }, 0
local function P(x, z) return { X = x, Y = 700, Z = z } end
function caravan.flatDist(a, b) return math.sqrt((a.X - b.X) ^ 2 + (a.Z - b.Z) ^ 2) end
function caravan.serverNow() return clock end
function caravan.Rules.Travelled(route, start, speed, at) return math.clamp((at - start) * speed, 0, route.Length) end
-- 1000 studs north, then 100 east and 1000 back south: like the real loops, the road passes close to itself
local route = { Points = {}, Lengths = {} }
local function add(x, z)
    local last = route.Points[#route.Points]
    table.insert(route.Points, P(x, z))
    table.insert(route.Lengths, last and route.Lengths[#route.Lengths] + caravan.flatDist(last, P(x, z)) or 0)
end
for z = 0, 1000, 2 do add(0, z) end
for x = 2, 100, 2 do add(x, 1000) end
for z = 998, 0, -2 do add(100, z) end
route.Length = route.Lengths[#route.Lengths]
function caravan.getRoute(st) return st.Route and route or nil end
"""

ROAD_CHECKS = """
local i, studs = caravan.joinRoad(route, P(0, 100), 400)
assert(math.abs(route.Lengths[i] - 100) <= 4 and math.abs(studs - 300) <= 4, "on the road: walk along it")
i = caravan.joinRoad(route, P(30, 100), 400)
assert(route.Points[i].X == 0, "beside it: get on at the near side")
i = caravan.joinRoad(route, P(50, 100), 1990)
assert(route.Points[i].X == 100, "guide on the way back: take the return side, not the whole loop")
local st = { Route = "r", Phase = "OnRoad", StartAt = 0, Speed = 9, EndsAt = 180 }
assert(caravan.guideDist(route, st, 50) == 450, "guide position")
assert(caravan.canReach(st, P(0, -130), 20), "raid camp: catches up")
assert(not caravan.canReach(st, P(6000, 0), 20), "other end of the map")
clock = 125
assert(not caravan.canReach(st, P(0, 1000), 20), "too late to scare the guide")
clock = 0
assert(not caravan.canReach({ Phase = "OnRoad" }, P(0, 0), 20), "unknown road")
local stopped = { Route = "r", Phase = "Stopped", StopDistance = 500, LootEndsAt = 90 }
assert(caravan.canReach(stopped, P(0, 0), 20), "stopped nearby: loot it")
assert(not caravan.canReach(stopped, P(0, -1500), 20), "loot gone before the cow is there")
print("caravan road ok")
"""

GEAR_STUB = """
local dailies = { slyMoon = true }
local autopilot = { dailies = true, filler = "Field Raid", gear = { running = false, retryAt = 0, ARMOR = "armor", CLAD = "clad",
    LADDER = { "MithrilCowArmor", "SteelCowArmor" }, cladCost = {}, cladRetryAt = 0, BOAT = "boat", LOGS = "logs",
    WOOD = "FjordenBluwoodLogs", BOAT_LOGS = 10, STOCK = 30, boatRetryAt = 0 } }
-- CraftingConfig, Dec 2026 dump
local crafting = {
    RecipeOrder = { "SteelIngot", "GoldBarFromNuggets", "GoldBarFromOre", "MithrilIngot", "SteelCowArmor", "MithrilCowArmor" },
    Materials = { PigIron = { DisplayName = "Pig Iron" } },
    Armor = { CopperCowArmor = { DisplayName = "Copper", MaxDurability = 250 }, SteelCowArmor = { DisplayName = "Steel", MaxDurability = 1000 },
        MithrilCowArmor = { DisplayName = "Mithril", MaxDurability = 1500 } },
    Recipes = {
        SteelIngot = { Ingredients = { PigIron = 2, CrazyCoal = 3 }, Output = "SteelIngot", Amount = 1 },
        GoldBarFromNuggets = { Ingredients = { GoldNugget = 12 }, Output = "GoldBar", Amount = 1 },
        GoldBarFromOre = { Ingredients = { GoldOre = 2 }, Output = "GoldBar", Amount = 1 },
        MithrilIngot = { Ingredients = { MithrilOre = 2, GoldBar = 1, CrazyCoal = 5 }, Output = "MithrilIngot", Amount = 1 },
        SteelCowArmor = { Ingredients = { Chitin = 3, SteelIngot = 5 }, ArmorId = "SteelCowArmor" },
        MithrilCowArmor = { Ingredients = { Chitin = 3, MithrilIngot = 5, SteelIngot = 3, GoldBar = 3 }, ArmorId = "MithrilCowArmor" },
    },
}
local bake = { affordable = function(_, mats) return math.min(math.floor((mats.RyeGrain or 0) / 5), mats.BarleyGrain or 0) end }
local ORES = { PigIron = true, CrazyCoal = true, GoldOre = true, MithrilOre = true }
function autopilot.mineKind(id) return ORES[id] and "ore" or nil end
"""

GEAR_CHECKS = """
local function plan(mats) return autopilot.craftPlan(crafting.Recipes, crafting.RecipeOrder, mats, "MithrilCowArmor") end
-- Crafts a plan for real and makes sure nothing goes below zero
local function works(mats)
    local p = assert(plan(mats))
    local have = table.clone(mats)
    for _, id in ipairs(p) do
        local r = crafting.Recipes[id]
        for item, n in pairs(r.Ingredients) do
            have[item] = (have[item] or 0) - n
            assert(have[item] >= 0, id .. " short of " .. item)
        end
        if r.Output then have[r.Output] = (have[r.Output] or 0) + 1 end
    end
    assert(p[#p] == "MithrilCowArmor", "armor last")
    return #p
end
assert(works({ Chitin = 3, MithrilIngot = 5, SteelIngot = 3, GoldBar = 3 }) == 1, "all there")
assert(works({ Chitin = 9, MithrilIngot = 12, SteelIngot = 9, GoldNugget = 829 }) == 4, "three gold bars first")
assert(works({ Chitin = 3, MithrilOre = 10, GoldNugget = 60, GoldOre = 6, CrazyCoal = 34, PigIron = 6 }) == 17, "everything from raw materials, both kinds of gold")
local none, missing = plan({ Chitin = 3, MithrilOre = 9, GoldNugget = 900, CrazyCoal = 99, PigIron = 99 })
assert(none == nil and missing == "MithrilIngot", "names what is missing")

local g, full = autopilot.gear, { Chitin = 3, MithrilIngot = 5, SteelIngot = 3, GoldBar = 3, FjordenBluwoodLogs = 10 }
local boat, worn = { Raft = { Wood = "MapleLogs" } }, { Equipped = "MithrilCowArmor", Pieces = { MithrilCowArmor = { Durability = 5 } } }
local function due(armor, raft, mats) return autopilot.gearDue({ Materials = mats or full, Armor = armor, Rafting = raft }, crafting) end
assert(due(worn, boat) == nil, "nothing broken: never crafts or builds over a boat")
assert(due(nil, nil) == nil, "profile not complete yet: does nothing")
assert(due({ Pieces = {} }, boat) == "armor" and #g.plan == 1, "armor broke")
assert(due({ Pieces = { MithrilCowArmor = { Durability = 0 } } }, {}) == "armor", "armor before the boat")
assert(due(worn, {}) == "boat", "no boat")
g.boatOutAt = os.clock() assert(due(worn, {}) == nil, "the boat is on the water") g.boatOutAt = nil
assert(due(worn, {}, {}) == "logs" and due(worn, boat, { FjordenBluwoodLogs = 9 }) == "logs", "too few logs for a boat: chop first")
g.WOOD = nil assert(due(worn, {}, {}) == nil and due(worn, boat, {}) == nil, "no wood it could use: farms on") g.WOOD = "FjordenBluwoodLogs"
-- RaftBuild and KickCombat, Dec 2026 dump
local build = { WoodCost = 10, LevelFromXp = function(xp) return xp end, WoodOrder = { "OakWood", "BirchWood", "DarkOakLogs", "MapleLogs", "FjordenBluwoodLogs" },
    Woods = { OakWood = { MinLevel = 0, Health = 100 }, BirchWood = { MinLevel = 0, Health = 100 }, DarkOakLogs = { MinLevel = 5, Health = 150 },
        MapleLogs = { MinLevel = 10, Health = 200 }, FjordenBluwoodLogs = { MinLevel = 15, Health = 300 } } }
local need = { Oak = 0, Birch = 0, DarkOak = 3, Maple = 5, FjordenBluwood = 7 }
local combat = { TreeRequiredLevel = function(sp) return need[sp] end,
    WoodBySpecies = { Oak = "OakWood", Birch = "BirchWood", DarkOak = "DarkOakLogs", Maple = "MapleLogs", FjordenBluwood = "FjordenBluwoodLogs" } }
local function wood(level, hind, mats) return autopilot.boatWood(build, combat, { Rafting = { Xp = level }, Materials = mats }, hind) end
assert(wood(1, 10, { OakWood = 21, FjordenBluwoodLogs = 26, DarkOakLogs = 10 }) == "OakWood", "level 1: the yard refuses anything better")
assert(wood(1, 10, { OakWood = 3, BirchWood = 12 }) == "BirchWood", "between equals what it has")
assert(wood(20, 10, {}) == "FjordenBluwoodLogs", "strongest, chopped first")
assert(wood(20, 5, {}) == "MapleLogs" and wood(20, 5, { FjordenBluwoodLogs = 10 }) == "FjordenBluwoodLogs", "too weak to chop it: only if owned")
assert(autopilot.boatWood(build, combat, {}, 10) == nil, "profile not complete yet")
dailies.slyMoon = false assert(due(worn, {}) == nil and due(worn, {}, {}) == nil, "nothing to sail for: no boat")
autopilot.filler = "River Rafting" assert(due(worn, {}) == "boat", "voyages") autopilot.filler, dailies.slyMoon = "Field Raid", true
g.boatRetryAt = os.clock() + 60 assert(due(worn, {}) == nil and due(worn, {}, {}) == nil, "a boat it couldn't build waits")
assert(due({ Pieces = {} }, {}) == "armor", "broken armor doesn't wait for that") g.boatRetryAt = 0
assert(due({ Pieces = {} }, boat, { FjordenBluwoodLogs = 10 }) == nil and g.note ~= nil, "no materials: says so and farms on")
-- Low account in Copper armor: Steel first, then Mithril
local copper = { Equipped = "CopperCowArmor", Pieces = { CopperCowArmor = { Durability = 189 } } }
local function ladder(mats) mats.FjordenBluwoodLogs = 10 return due(copper, boat, mats) end
g.hadMithril = nil
assert(ladder({ Chitin = 9, PigIron = 3, GoldOre = 13, MithrilOre = 2 }) == nil, "Steel not affordable yet")
assert(g.need.PigIron == 7 and g.need.CrazyCoal == 15 and not g.need.Chitin and not g.need.MithrilOre, "mines what Steel misses, not what Mithril would")
assert(string.find(g.note, "7 Pig Iron", 1, true), "says so")
assert(ladder({ Chitin = 9, PigIron = 10, CrazyCoal = 15 }) == "armor" and g.armorId == "SteelCowArmor" and #g.plan == 6 and not g.urgent, "Steel, after the raid")
local steel = { Equipped = "SteelCowArmor", Pieces = { SteelCowArmor = { Durability = 900 }, CopperCowArmor = { Durability = 9 } } }
copper = steel assert(ladder({ Chitin = 3 }) == nil, "then Mithril")
assert(g.need.MithrilOre == 10 and g.need.GoldOre == 16 and g.need.CrazyCoal == 34 and g.need.PigIron == 6 and not g.need.GoldNugget, "all of it from ores")
steel.Equipped = "CopperCowArmor" steel.Pieces.CopperCowArmor.Durability = 0
assert(ladder({}) == "armor" and g.armorId == "SteelCowArmor" and #g.plan == 0 and g.urgent, "what it wore broke: puts on the one it has")
-- Coating
steel.Equipped = "SteelCowArmor"
assert(ladder({ RyeGrain = 60 }) == nil, "no barley: no bread")
assert(ladder({ RyeGrain = 60, BarleyGrain = 1 }) == "clad" and ladder({ Pumpernickel = 1 }) == "clad", "bakes or uses what is there")
g.cladCost.SteelCowArmor = 4
assert(ladder({ RyeGrain = 60, BarleyGrain = 1, Pumpernickel = 2 }) == nil and ladder({ RyeGrain = 60, BarleyGrain = 2, Pumpernickel = 2 }) == "clad", "only when it reaches the quoted price")
steel.Pieces.SteelCowArmor.Cladding = 200 assert(ladder({ Pumpernickel = 9 }) == nil, "still coated")
steel.Pieces.SteelCowArmor.Cladding = 100 assert(ladder({ Pumpernickel = 9 }) == "clad", "nearly worn off")
steel.Pieces.SteelCowArmor.Bread = "Hardtack" assert(ladder({ Pumpernickel = 9 }) == nil, "the user's own bread stays")
steel.Pieces.SteelCowArmor.Bread, steel.Pieces.SteelCowArmor.Cladding = nil, nil
g.cladRetryAt = os.clock() + 60 assert(ladder({ Pumpernickel = 9 }) == nil, "waits after a failure") g.cladRetryAt = 0
g.retryAt = os.clock() + 60 assert(due({ Pieces = {} }, boat) == nil, "waits after a failure")
print("autopilot gear ok")
"""

LOCK_STUB = """
local autopilot = { enabled = true, mine = {}, gear = {} }
local attrs, raidId = {}, nil
local plr = { GetAttribute = function(_, k) return attrs[k] end }
local caravan, dailies, rafting, bake = {}, {}, { team = false }, {}
local fieldraid = { smith = { enabled = true }, START_WAIT = 8, lastStartTry = -100 }
function fieldraid.inRaid() return raidId ~= nil end
function fieldraid.smithDue() return fieldraid.due == true end
function rafting.onTeam() return rafting.team end
"""

LOCK_CHECKS = """
local FARMS = { "raid", "caravan", "smith", "dailies", "rebirth", "resources", "gear", "rafting" }
local function onlyClaim(who, why)
    for _, f in ipairs(FARMS) do
        local before = autopilot.owner
        assert(autopilot.claim(f) == (f == who), why .. ": " .. f)
        if f ~= who then assert(autopilot.owner == before, why .. ": a refused claim changes nothing") end
    end
end
-- Every farm keeps every other one out until it lets go
for _, f in ipairs(FARMS) do
    assert(autopilot.claim(f), f .. " claims a free cow")
    onlyClaim(f, "claimed by " .. f)
    for _, other in ipairs(FARMS) do if other ~= f then autopilot.release(other) end end
    assert(autopilot.owner == f, "only the holder releases")
    autopilot.release(f)
    assert(autopilot.holder() == nil, "free again")
end
-- Live state counts even when nobody claimed (hub reloaded in the middle of it)
raidId = "r" onlyClaim("raid", "in a raid") raidId, autopilot.owner = nil, nil
attrs.CowFieldRaidRewardRoom = "x" onlyClaim("raid", "harvest meadow") attrs.CowFieldRaidRewardRoom, autopilot.owner = nil, nil
caravan.active = true onlyClaim("caravan", "caravan") caravan.active, autopilot.owner = nil, nil
dailies.fishOwned = true onlyClaim("dailies", "last cast still out") dailies.fishOwned, autopilot.owner = nil, nil
rafting.team = true dailies.raftOwned = true onlyClaim("dailies", "daily voyage") dailies.raftOwned, autopilot.owner = nil, nil
onlyClaim("rafting", "unowned voyage") rafting.team, autopilot.owner = false, nil
rafting.voyage = {} onlyClaim("rafting", "voyage") rafting.voyage, autopilot.owner = nil, nil
rafting.goingHome = true onlyClaim("rafting", "on the way home") rafting.goingHome, autopilot.owner = nil, nil
autopilot.mine.running = true onlyClaim("resources", "mining") autopilot.mine.running, autopilot.owner = nil, nil
autopilot.gear.running = true onlyClaim("gear", "crafting") autopilot.gear.running, autopilot.owner = nil, nil
bake.running = true onlyClaim(nil, "bakehouse") bake.running = nil
-- A dead claim is dropped, a live one is not; a sent raid start stays claimed until the server has answered
autopilot.claim("caravan") autopilot.checkOwner() assert(autopilot.owner == nil, "caravan never started")
autopilot.claim("raid") fieldraid.lastStartTry = os.clock() autopilot.checkOwner() assert(autopilot.owner == "raid", "start pending")
fieldraid.lastStartTry = -100 autopilot.checkOwner() assert(autopilot.owner == nil, "raid farm off")
-- Order of what goes next
autopilot.lanternWait = true assert(autopilot.nextUp() == nil, "no voyage of its own while waiting for lanterns")
autopilot.mine.due = true assert(autopilot.nextUp() == "resource farming")
autopilot.DAILIES = "daily queue" autopilot.dailiesDue = true assert(autopilot.nextUp() == "daily queue", "before the farms")
fieldraid.due = true assert(autopilot.nextUp() == "Blacksmith shift")
autopilot.rebirthReady = true assert(autopilot.nextUp() == "rebirth")
caravan.enabled, caravan.live = true, true assert(autopilot.nextUp() == "caravan")
autopilot.gear.due = "new Mithril armor" assert(autopilot.nextUp() == "new Mithril armor", "broken armor goes before everything")
print("autopilot lock ok")
"""

SETTINGS_STUB = """
local autopilot = { filler = "Field Raid", caravans = true, smith = true, lanterns = true, dailies = true, crates = true,
    SETTINGS_FILE = "s.json", saved = nil, applied = {} }
autopilot.CLEARING, autopilot.noRaids = "Clearing 10 Grazing", false
function autopilot.fillerNow() return autopilot.noRaids and autopilot.CLEARING or autopilot.filler end
local dodge = {}
local on = {} -- the hub's toggles
local disk, notices = nil, 0
local dailies = { enabled = false, paused = nil }
local function flag(f) return { flag = f, on = function() return on[f] == true end } end
dailies.PAUSABLE = { flag("Toggle_SmithShift"), flag("Toggle_CaravanAutofarm"), flag("Toggle_Rafting_AutoLoop"),
    flag("Toggle_Rafting_Enabled"), flag("Toggle_OreFarm"), flag("Toggle_FieldRaidAuto"), flag("Toggle_MobAura"),
    flag("Toggle_Chomp"), flag("Toggle_Fish"), flag("Toggle_Farm") }
function dailies.savePaused() end
local fieldraid, bake, luckyCrates, rafting = { smith = {} }, {}, {}, {}
function dailies.setFlag(f, v)
    on[f] = v
    if f == "Toggle_AutoDismissRewards" then fieldraid.autoDismiss = v
    elseif f == "Toggle_AutoBake" then bake.enabled = v
    elseif f == "Toggle_AutoDodge" then dodge.auto = v
    elseif f == "Toggle_LuckyCrates" then luckyCrates.enabled = v
    elseif f == "Toggle_Rafting_AutoLoop" then rafting.autoLoop = v
    elseif f == "Toggle_Dailies" then
        dailies.enabled = v
        if not v and dailies.paused then
            local list = dailies.paused
            dailies.paused = nil
            for _, x in ipairs(list) do on[x] = true end
        end
    end
end
local ui = { optionDropdowns = {} }
local function dropdown(f, labels)
    local e = { options = {}, state = {} }
    for label, v in pairs(labels) do table.insert(e.options, { label = label }) e.state[label] = v end
    ui.optionDropdowns[f] = e
end
dropdown("Dropdown_LuckyCrates", { ["Blacksmith Crate"] = false, ["Sly Moon Box"] = false, ["Fisherman Box"] = true })
dropdown("Dropdown_DailiesQueue", { ["Daily Gift"] = false, ["Fisherman Daily"] = true })
function ui.setOption(f, label, v) ui.optionDropdowns[f].state[label] = v end
local plr = { GetAttribute = function() return nil end }
function rafting.onTeam() return false end
local hub = { accountPath = function(x) return x end }
local function isfile() return disk ~= nil end
local function readfile() return disk end
local function writefile(_, v) disk = v end
local HttpService = {}
function HttpService:JSONEncode(t) return table.clone(t) end
function HttpService:JSONDecode(t) return table.clone(t) end
local function safeNotify() notices += 1 end
"""

SETTINGS_CHECKS = """
local function user() -- the user's own setup
    for _, p in ipairs(dailies.PAUSABLE) do on[p.flag] = false end
    dailies.setFlag("Toggle_Farm", true)
    dailies.setFlag("Toggle_Rafting_Enabled", true)
end
user()
autopilot.applySettings()
assert(on.Toggle_FieldRaidAuto and on.Toggle_CaravanAutofarm and on.Toggle_SmithShift and dailies.enabled, "farms on")
assert(not on.Toggle_Farm and not on.Toggle_Rafting_Enabled, "interfering farms off")
assert(ui.optionDropdowns.Dropdown_DailiesQueue.state["Daily Gift"], "every daily selected")
on.Toggle_Fish = true
autopilot.applySettings()
on.Toggle_Fish = true
autopilot.applySettings()
assert(not on.Toggle_Fish and notices == 1, "drift corrected, said once")

-- Rejoin: memory is gone, the hub loads Autopilot's settings, the file still has the user's
disk["Dropdown_Gone|Old"] = { flag = "Dropdown_Gone", label = "Old", value = true } -- control removed by an update
disk.Toggle_Gone = { flag = "Toggle_Gone", value = true }
autopilot.saved, autopilot.applied = nil, {}
autopilot.applySettings()
-- Too few rebirths for raids: graze Clearing 10 with the dodge on, and nothing else until then
autopilot.noRaids, autopilot.rush = true, true
autopilot.applySettings()
assert(on.Toggle_Farm and on.Toggle_Chomp and on.Toggle_MobAura and dodge.auto, "grazes and dodges")
assert(not (on.Toggle_FieldRaidAuto or on.Toggle_CaravanAutofarm or on.Toggle_SmithShift or dailies.enabled), "only rebirths")
autopilot.noRaids, autopilot.rush = false, false
autopilot.applySettings()
assert(on.Toggle_FieldRaidAuto and on.Toggle_CaravanAutofarm and dailies.enabled, "raids and the rest from then on")
assert(not on.Toggle_Farm and not dodge.auto, "grazing over")
-- Crates: collected but never opened
assert(luckyCrates.enabled, "opens them by default")
autopilot.crates = false
autopilot.applySettings()
assert(not luckyCrates.enabled and on.Toggle_SmithShift and dailies.enabled, "still farmed, not opened")
autopilot.crates = true
autopilot.applySettings()
assert(luckyCrates.enabled)
-- One option off hands only that part back
autopilot.caravans = false
autopilot.applySettings()
assert(not on.Toggle_CaravanAutofarm, "caravans back")
assert(on.Toggle_FieldRaidAuto, "the rest stays")

-- Stop while the daily queue holds the farms paused
dailies.paused = {}
for _, f in ipairs({ "Toggle_SmithShift", "Toggle_FieldRaidAuto", "Toggle_MobAura", "Toggle_Chomp" }) do
    on[f] = false
    table.insert(dailies.paused, f)
end
autopilot.applySettings()
assert(not on.Toggle_FieldRaidAuto, "never fights the daily queue")
autopilot.restoreSettings()
assert(on.Toggle_Farm and on.Toggle_Rafting_Enabled, "user's farms back")
assert(not (on.Toggle_FieldRaidAuto or on.Toggle_Chomp or on.Toggle_SmithShift or dailies.enabled), "Autopilot's farms off")
assert(ui.optionDropdowns.Dropdown_DailiesQueue.state["Daily Gift"] == false and next(disk) == nil, "options back, file cleared")
print("autopilot settings ok")
"""


LAND_CHECKS = """
local clock = 0
local os = { clock = function() return clock end }
local task = { wait = function(t) clock += t or 0.016 end }
local moves, loadedAt, groundAt, diesAt = 0, 0, 0, math.huge
local caravan = {
    loading = function() return clock < loadedAt end,
    blocked = function() return clock >= diesAt and "dead" or clock < loadedAt and "loading" or nil end,
    teleport = function() assert(clock >= loadedAt, "moved before the cow had loaded") moves += 1 end,
    groundAt = function() return clock >= groundAt end,
}
local function run(loaded, ground, dies)
    clock, moves, loadedAt, groundAt, diesAt = 0, 0, loaded, ground, dies or math.huge
    return caravan.land({ Position = 1 })
end
--LAND
assert(run(0, 0) and moves == 1, "all loaded: one move")
assert(run(5, 8) and moves > 100 and clock >= 8, "waits for the cow, then holds it until there is ground")
assert(not run(0, 9, 3) and clock < 3.1, "died on the way: leaves it alone")
assert(not run(1000, 0) and moves == 0, "never loads: never moved")
assert(not run(0, 1000) and clock < 62, "no ground: gives up")
print("caravan land ok")
"""


HOME_CHECKS = """
local clock, team, status, returns, aboard, x = 0, "t1", "Travelling", 0, true, 500
local os = { clock = function() return clock end }
local task = { wait = function(t) clock += t or 1/60 end }
local lp = { GetAttribute = function(_, name) return team end }
local Players = { LocalPlayer = lp }
local farm = {}
local rafting = { enabled = false, currentSnapshot = { Frame = { Position = { X = 500 } } }, steering = 0, early = 0 }
function rafting.serverStatus() return status end
function rafting.initClientListener() end
function rafting.telemetryEvent() end
function rafting.getRaftDeck() return {} end
function rafting.isCowOnDeck() return aboard end
function rafting.reboard() aboard = true end
function rafting.keepAboard() end
local dockAt, accept = 60, true
function rafting.startSteeringLoop()
    assert(rafting.enabled and rafting.isSailing, "steering is on")
    rafting.steering += 1
    if clock >= dockAt then status = "Docked" end
end
function rafting.fireRemoteSafely(action)
    assert(action == "Return" and aboard, "Return with the cow aboard only")
    if status ~= "Docked" and rafting.currentSnapshot.Frame.Position.X < 6590 then rafting.early += 1 end
    returns += 1
    if accept then team = nil end
end
--HOME
assert(rafting.returnToLaunch("t1") and returns == 1 and rafting.early == 0, "steers to a shore first, then returns once")
assert(clock >= 60 and rafting.steering > 10 and rafting.enabled == false, "steered all the way, switch put back")
team, status, returns, aboard = "t2", "Docked", 0, false
assert(rafting.returnToLaunch("t2") and returns == 1 and aboard, "a cow ashore is put on the raft before Return")
team, status, returns, dockAt = "t3", "Travelling", 0, math.huge
rafting.currentSnapshot.Frame.Position.X = 6600
assert(rafting.returnToLaunch("t3") and returns == 1, "at the sea it returns without a dock")
team, status, returns, accept, clock = "t4", "Docked", 0, false, 0
assert(not rafting.returnToLaunch("t4") and rafting.strandedTeam == "t4" and clock < 380, "gives up in the end")
print("raft home ok")
"""


QUEST_CHECKS = """
local clock, serverTime = 1000, 20817 * 86400 + 5
local os = { clock = function() return clock end }
local workspace = { GetServerTimeNow = function() return serverTime end }
local profile = {}
local cosmetics = { getProfile = function() return profile end }
local sent = 0
local dailies = { enabled = true, gift = true, cookie = true, furniture = true, fisherman = true, slyMoon = true,
    raftTries = 3, raftRetryAt = 0, furnitureRetryAt = 0, fishRetryAt = 0, restUntil = 0, newDay = false,
    QUEST_REMOTES = { Fisherman = "F", SlyMoon = "R" } }
function dailies.fire(_, action) assert(action == "DailyStatus") sent += 1 end
function dailies.snapshot() return { Profile = profile } end
--QUEST
local function day(d, f, r, boat, gift)
    profile = { FishermanQuestStage = "Completed", FishermanDailyQuest = { Day = d, State = f }, RaftingDailyQuest = { Day = d, State = r },
        Rafting = { Raft = boat and { Wood = "DarkOakLogs" } or nil }, DailyRewards = { LastFurnitureGiftDay = gift or d } }
    return dailies.hasWork({ Profile = profile }, dailies.today())
end
assert(not day(20817, "Claimed", "Claimed", true), "all done today")
assert(day(20816, "Claimed", "Claimed", true, 20817), "yesterday's quests: today's are waiting")
assert(day(20817, "Claimed", "Claimed", true, 20816), "gift chest")
assert(day(20817, "Claimed", "Active", true) and not day(20817, "Claimed", "Active", false), "a voyage needs a boat")
dailies.raftRetryAt = 2000
assert(not day(20817, "Claimed", "Active", true), "voyage failed: pause before the next")
assert(day(20817, "Claimed", "Ready", false), "claiming needs no boat")
assert(dailies.checkDay() == 20817 and not dailies.newDay and sent == 0, "first look is not a new day")
serverTime += 86400
dailies.restUntil, dailies.fishRetryAt = 9999, 9999
assert(dailies.checkDay() == 20818 and dailies.newDay and sent == 2, "new day: both boards asked")
assert(dailies.restUntil == 0 and dailies.raftRetryAt == 0 and dailies.raftTries == 0 and dailies.fishRetryAt == 0, "nothing put off")
dailies.checkDay()
assert(sent == 2, "once a day")
assert(dailies.waiting() == true, "wants the cow")
dailies.paused = {}
assert(not dailies.waiting(), "has it already")
print("dailies queue ok")
"""


DOCK_CHECKS = """
local clock, status, casts = 0, "Docked", 0
local os = { clock = function() return clock end }
local rafting = { serverStatus = function() return status end, telemetryEvent = function() end }
function rafting.castOff() casts += 1 end
--DOCK
local run = {}
local function pass(seconds) for _ = 1, seconds * 2 do clock += 0.5 rafting.watchDock(run) end end
rafting.isLootingChest = true pass(60)
assert(casts == 0, "never while looting")
rafting.isLootingChest = false pass(10)
assert(casts == 0, "the normal departure gets its time")
pass(5)
assert(casts == 1, "quiet dock: cast off")
status = "Travelling" pass(5) assert(run.dockTries == 0 and not run.home, "away again")
status = "Docked" pass(70)
assert(casts == 5 and run.home, "four tries, then home")
print("raft dock ok")
"""


PROMPT_CHECKS = """
local plr, fieldraid, farm = {}, { autoDismiss = true }, {}
local hub, pressed = {}, {}
function hub.guiVisible(b) return b.Visible ~= false end
local guis = {}
function plr:FindFirstChildOfClass() return { GetChildren = function() return guis end } end
local function button(name, text) return { Name = name, Text = text, IsA = function(_, c) return c == "GuiButton" or c == "TextButton" end } end
local function gui(name, ...) local b = { ... } return { Name = name, Enabled = true, IsA = function(_, c) return c == "ScreenGui" end, GetDescendants = function() return b end } end
--PROMPT
function hub.pressButton(b) table.insert(pressed, b.Name) end
local function run(...) guis, pressed = { ... }, {} hub.dismissPrompts() return table.concat(pressed, ",") end
assert(run(gui("QuestModal", button("PrimaryAction", "Start quest"), button("SecondaryAction", "Maybe later"))) == "SecondaryAction", "turns the quest down, never starts it")
assert(run(gui("CowStartupUpdates", button("Continue", "Let's play"), button("Close", "x"))) == "Close", "update notes")
assert(run(gui("SomethingNew", button("Join", "Join"), button("No", " Not now "))) == "No", "windows it doesn't know")
assert(run(gui("SomethingNew", button("Buy", "Buy"), button("Close", "x"))) == "", "a plain close button could be any menu")
local function raid(title)
    local g = gui("NorthRiverFieldRaids", button("Accept", "Accept"), button("Close", "x"))
    g.FindFirstChild = function() return title and { Text = title, IsA = function(_, c) return c == "TextLabel" end } end
    return g
end
assert(run(raid("Back from the fields")) == "Close", "raid summary")
assert(run(raid("Herd invitation")) == "" and run(raid("Field Raids")) == "" and run(raid("Blacksmith")) == "" and run(raid(nil)) == "", "the other raid windows stay")
assert(run(gui("CowBotCheckUI", button("A", "Got it"))) == "", "never the human check")
assert(run(gui("MenuLayer", button("A", "Dismiss")), gui("NPCDialogue", button("B", "Got it"))) == "", "menus and talks stay")
farm.botCheckActive = true assert(run(gui("QuestModal", button("A", "Maybe later"))) == "", "nothing during a human check") farm.botCheckActive = nil
fieldraid.autoDismiss = false assert(run(gui("QuestModal", button("A", "Maybe later"))) == "", "switched off") fieldraid.autoDismiss = true
local stuck = gui("Stuck", button("A", "Dismiss"))
assert(run(stuck) == "A" and run(stuck) == "A" and run(stuck) == "A" and run(stuck) == "", "three tries")
print("prompt dismiss ok")
"""


GROUND_CHECKS = """
local V = {}
V.__index = function(v, k) if k == "Magnitude" then return math.sqrt(v.X ^ 2 + v.Y ^ 2 + v.Z ^ 2) end return V[k] end
local Vector3 = { new = function(x, y, z) return setmetatable({ X = x, Y = y, Z = z }, V) end }
V.__add = function(a, b) return Vector3.new(a.X + b.X, a.Y + b.Y, a.Z + b.Z) end
V.__sub = function(a, b) return Vector3.new(a.X - b.X, a.Y - b.Y, a.Z - b.Z) end
V.__tostring = function(v) return string.format("%g, %g, %g", v.X, v.Y, v.Z) end
local C = {} -- a CFrame that is only a position
C.__index = C
C.__add = function(a, v) return setmetatable({ Position = a.Position + v }, C) end
local function at(x, y, z) return setmetatable({ Position = Vector3.new(x, y, z) }, C) end
local hub, attrs, onTeam, blocked, moves = {}, {}, false, nil, 0
local r = { Anchored = false }
local hoof = { Size = Vector3.new(2, 0.8, 4) }
local h = {}
local char = { FindFirstChild = function() return hoof end, GetAttribute = function(_, k) return attrs[k] end }
local plr = { GetAttribute = function(_, k) return attrs[k] end }
local dodge, aerial = {}, {}
local rafting = { onTeam = function() return onTeam end }
local function resolveCharacter() return char end
local caravan = { root = function() return r end, humanoid = function() return h end, blocked = function() return blocked end }
local function put(cf) r.CFrame, r.Position = cf, cf.Position hoof.Position = cf.Position - Vector3.new(0, 4.4, 0) r.AssemblyLinearVelocity = Vector3.new(0, 0, 0) end
function caravan.teleport(cf) moves += 1 put(cf) end
--GROUND
local ground, solid = 100, false
function hub.floorRay(from) return ground and from.Y > ground and { Position = Vector3.new(from.X, ground, from.Z) } or nil end
function hub.insideSolid() return solid end
local now = 0
local function run(seconds) moves = 0 for _ = 1, seconds * 4 do now += 0.25 hub.recoverGround(now) end return moves end
local function gap() return hoof.Position.Y - 0.4 - ground end
put(at(0, 104.8, 0))
assert(run(10) == 0 and hub.ground.good.Position.Y == 104.8, "standing normally: left alone, spot remembered")
put(at(5, 102.4, 0)) assert(run(1) == 0, "not at once") assert(run(2) == 1 and gap() > 0, "hooves 2.4 under the floor: up onto it")
put(at(5, 104.8, 0)) run(5)
put(at(5, 102.4, 0)) moves = 0 for _ = 1, 40 do now += 0.25 put(r.CFrame + Vector3.new(1.5, 0, 0)) hub.recoverGround(now) end assert(moves == 1 and gap() > 0, "sliding along under the floor: up as well")
put(at(5, 104.8, 0)) run(5)
moves = 0 for i = 1, 40 do now += 0.25 put(at(i, i % 4 == 0 and 102.4 or 104.8, 0)) hub.recoverGround(now) end assert(moves == 0, "walking over steps and rocks: left alone")
for _, why in ipairs({ "sit", "anchored", "blocked", "rest", "underground" }) do
    put(at(5, 102.4, 0))
    h.Sit, r.Anchored, blocked = why == "sit", why == "anchored", why == "blocked" and "bot check" or nil
    attrs.CowSitting, dodge.isUnderground = why == "rest", why == "underground"
    assert(run(10) == 0, why)
end
h.Sit, r.Anchored, blocked, attrs.CowSitting, dodge.isUnderground = false, false, nil, false, false
put(at(5, 102.4, 0)) moves = 0 for _ = 1, 40 do now += 0.25 hub.ground.heldAt = now hub.recoverGround(now) end assert(moves == 0, "held in the ore by the miner")
assert(run(3) == 1, "let go and still under: up")
put(at(0, 104.8, 0)) run(5)
put(at(20, 90, 0)) solid = true assert(run(2) == 1 and gap() > 0 and r.Position.X == 20, "deep inside a rock: straight up out of it") solid = false
put(at(0, 104.8, 0)) run(5)
put(at(20, 90, 0)) assert(run(10) == 0, "nothing solid around it: not stuck")
-- Something keeps pushing it back in: up twice, back to the good spot, then a minute's rest
put(at(0, 104.8, 0)) run(5)
local spots = {}
moves = 0
for _ = 1, 100 do now += 0.25 put(at(30, 102.4, 0)) local n = moves hub.recoverGround(now) if moves > n then table.insert(spots, r.Position.X) end end
assert(table.concat(spots, ",") == "30,30,0,0", "gives up after four: " .. table.concat(spots, ","))
now += 100
-- Out of the map
put(at(0, 104.8, 0)) run(5) ground = nil
put(at(10, 60, 0)) r.AssemblyLinearVelocity = Vector3.new(0, -80, 0) assert(run(1) == 1 and r.Position.X == 0, "falling with nothing below: back up")
hub.ground.tries = 0 onTeam = true put(at(10, 60, 0)) r.AssemblyLinearVelocity = Vector3.new(0, -80, 0) assert(run(1) == 0, "on a voyage the old spot may be open water")
print("ground recovery ok")
"""


DODGE_CHECKS = """
local V = {}
V.__index = function(v, k) if k == "Magnitude" then return math.sqrt(v.X ^ 2 + v.Y ^ 2 + v.Z ^ 2) end end
local function vec(x, y, z) return setmetatable({ X = x, Y = y, Z = z }, V) end
V.__sub = function(a, b) return vec(a.X - b.X, a.Y - b.Y, a.Z - b.Z) end
local Vector3 = { new = vec, zero = vec(0, 0, 0) }
local C = { __add = function(c, v) return nil end }
local function at(x, y) return setmetatable({ Position = vec(x, y or 0, 0) }, C) end
C.__add = function(c, v) return at(c.Position.X + v.X, c.Position.Y + v.Y) end
local Enum = { Material = { Air = 0, Grass = 1 } }
local farm = { on = true, isWaterAt = function(p) return p.X > 100 end } -- the river starts at x = 100
local root = { CFrame = at(0), Anchored = false }
local function getRootPos(r) return r.CFrame.Position end
local char = { PivotTo = function() end }
local charBaseParts = { { Name = "Torso", CanCollide = true } }
local humanoid = { WalkSpeed = 26, FloorMaterial = 1, Move = function() end }
local raft
local plr = { GetAttribute = function() return raft end }
local aerial = { height = 200 }
local dodge = { BACK_LIMIT = 150, method = "Teleport Away (Surface)" }
--DODGE
local function start(from, to)
    root.CFrame = from
    dodge.isDodging, dodge.preDodgeCFrame, dodge.preDodgePos = true, from, from.Position
    root.CFrame = to
end
local function x() return root.CFrame.Position.X end
start(at(10), at(35)) dodge.goBack()
assert(x() == 10 and not dodge.isDodging and dodge.preDodgeCFrame == nil, "back where it hopped from")
-- No free spot: hidden underground, with "Teleport Away" picked
start(at(10), at(10, -20)) dodge.isUnderground, dodge.lastSurfaceCFrame, root.Anchored = true, at(10), true
charBaseParts[1].CanCollide = false
dodge.goBack()
assert(root.CFrame.Position.Y == 0.5 and not root.Anchored and not dodge.isUnderground and charBaseParts[1].CanCollide, "up again")
-- The river
dodge.keepDry(1, at(90).Position) root.CFrame = at(90) dodge.keepDry(2, root.CFrame.Position)
start(at(110), at(120)) dodge.goBack() assert(x() == 90, "hit in the river: back to dry ground")
root.CFrame = at(130) dodge.keepDry(3, root.CFrame.Position) assert(x() == 90, "a farming cow doesn't stay in the river")
root.CFrame = at(130) raft = "t" dodge.keepDry(4, root.CFrame.Position) assert(x() == 130, "not off a raft") raft = nil
farm.on = false dodge.keepDry(5, root.CFrame.Position) assert(x() == 130, "nor someone swimming by hand") farm.on = true
dodge.method = "Run Away (Surface)"
start(at(10), at(35)) dodge.goBack() assert(x() == 35, "ran: stays")
start(at(90), at(110)) dodge.goBack() assert(x() == 90, "ran into the river: back")
dodge.method = "Teleport Away (Surface)"
start(at(10), at(-900)) dodge.goBack() assert(x() == -900, "taken elsewhere meanwhile: left there")
aerial.active, aerial.preCFrame = true, at(20) root.CFrame = at(20, 200) dodge.stop()
assert(x() == 20 and root.CFrame.Position.Y == 0 and not aerial.active, "switched off while hovering: down again, hover over")
aerial.active, aerial.preCFrame = true, at(20) root.CFrame = at(900) dodge.stop() assert(x() == 900 and not aerial.active, "hover left behind")
humanoid.WalkSpeed = 40 dodge.originalWalkSpeed = nil
start(at(10), at(35)) dodge.goBack() assert(humanoid.WalkSpeed == 40, "a hop leaves the walking speed alone")
dodge.originalWalkSpeed = 33 start(at(10), at(35)) dodge.goBack()
assert(humanoid.WalkSpeed == 33 and dodge.originalWalkSpeed == nil, "running away gives it back")
print("dodge back ok")
"""


FISHING_CHECKS = """
local clock, active = 100, false
local Vector3 = { new = function() end }
local plr = { GetAttribute = function() return active end }
local workspace = { GetServerTimeNow = function() return clock end }
local autopilot = {}
--FISHING
local f, on = autopilot.fish, autopilot.onFishing
assert(autopilot.fishReady(), "first cast")
active = true on({ Phase = "Casting", StartedAt = 100 })
clock = 104.7 on({ Phase = "Result", Result = { Id = "Pike" } })
clock = 108.2 assert(f.caught == "Pike" and not autopilot.fishReady(), "the catch is still being shown")
clock, active = 108.9, false assert(autopilot.fishReady(), "free again: at once")
active = true on({ Phase = "Casting", StartedAt = 109 }) active = false
clock = 113 assert(not autopilot.fishReady(), "cast cancelled: the cooldown still counts")
on({ Phase = "Denied", Code = "Cooldown", ReadyAt = 117 }) clock = 117.1 assert(not autopilot.fishReady()) clock = 117.3 assert(autopilot.fishReady())
on({ Phase = "Denied", Code = "SpotInactive" }) clock = 117.6 assert(autopilot.fishReady(), "quiet spot: on to the next")
on({ Phase = "Denied", Code = "TooFar" }) clock = 118 assert(not autopilot.fishReady())
print("fishing ok")
"""


WOOD_CHECKS = """
local autopilot = {}
--WOOD
local mt = { __sub = function(a, b) return { Magnitude = math.abs(a.x - b.x) } end }
local function P(x) return setmetatable({ x = x }, mt) end
local function T(x, logs, hp) return { pos = P(x), logs = logs, hp = hp } end
local best = autopilot.bestTree
assert(best({}, P(0), nil, 117, 0.5) == nil, "no trees")
assert(best({ T(30, 5, 170), T(10, 5, 170) }, P(0), nil, 117, 0.5) == 2, "same size: the nearest")
assert(best({ T(10, 5, 170), T(60, 12, 400) }, P(0), nil, 117, 0.5) == 2, "a big tree is worth the way")
assert(best({ T(10, 5, 170), T(2000, 12, 400) }, P(0), nil, 117, 0.5) == 1, "but not across the map")
assert(best({ T(10, 5, 600), T(20, 5, 170) }, P(0), nil, 117, 0.5) == 2, "fewer kicks first")
assert(best({ T(300, 12, 400) }, P(0), 100, 117, 0.5) == nil, "nothing near enough")
assert(best({ T(10, 5, 170) }, P(0), nil, 0, 0.5) == 1, "no damage known: no division by zero")
print("wood ok")
"""


LOGS_CHECKS = """
local clock, cow, lift, logs, bites, fights = 0, nil, 0, {}, {}, 0
local os = { clock = function() return clock end }
local task = { wait = function(t) clock += t or 0.02 end }
local mt = {}
local function V(x, y) return setmetatable({ X = x, Y = y, Magnitude = math.sqrt(x * x + y * y) }, mt) end
mt.__sub = function(a, b) return V(a.X - b.X, a.Y - b.Y) end
mt.__add = function(a, b) return V(a.X + b.X, a.Y + b.Y) end
local Vector3, CFrame = { new = function(x, y) return V(x, y) end }, { new = function(v) return v end }
local workspace, plr = {}, { GetAttribute = function() return 0.4 end }
local game = { GetService = function() return { GetTagged = function() return logs end } end }
local caravan = { root = function() return { Position = cow } end, flatDist = function(a, b) return math.abs(a.X - b.X) end,
    teleport = function(to) cow = V(to.X, to.Y - 2.5 + lift) end }
local autopilot = { wood = { DROP = 2.7, REACH = 7, GIVE_UP = 4, nextBite = 0, ateAt = 0 },
    fightOff = function() fights -= 1 return fights >= 0 end }
local chompEvent = { FireServer = function(_, id) bites[id] = (bites[id] or 0) + 1 end }
local function Log(id, x, edible)
    local log = { Position = V(x, 0), IsA = function() return true end }
    log.GetAttribute = function(_, k) if k == "NodeId" then return id end end
    log.IsDescendantOf = function() return not (edible and bites[id]) end
    return log
end
--LOGS
local function eat(height, list, fought)
    clock, cow, lift, logs, bites, fights = 100, V(20, 0), height, list, {}, fought or 0
    autopilot.wood.nextBite, autopilot.wood.ateAt = 0, 0
    return autopilot.eatLogs({ pos = V(0, 0), fellAt = 97 }, function() return true end), clock - 100
end
local got, took = eat(4.6, { Log("a", 1, true), Log("b", 5, true) })
assert(got == "mined" and bites.a == 1 and bites.b == 1 and took < 2, "flat ground: one bite each")
got, took = eat(5.3, { Log("a", 1, true), Log("b", 5, true) })
assert(got == "mined" and bites.a == 1 and bites.b == 1 and took < 2, "pushed up on a slope: still bitten")
got, took = eat(4.6, { Log("a", 1, true), Log("b", 5, false) })
assert(got == "mined" and bites.a == 1 and took < 6, "a log that can't be eaten doesn't hold up the others")
got, took = eat(9, { Log("a", 1, true) })
assert(got == "failed" and not bites.a and took < 5, "out of reach: given up")
got = eat(4.6, { Log("a", 1, true) }, 60)
assert(got == "mined" and bites.a == 1, "eaten after a long fight")
print("logs ok")
"""


COAL_CHECKS = """
local caravan = {}
--COAL
local function B(goods) return { goods = goods, GetAttribute = function(s) return s.goods end } end
local coal, wool, dye = B("CrazyCoal"), B("Wool"), B("Dye")
local list = caravan.coalLast({ coal, wool, dye })
assert(#list == 2 and list[1] == wool and list[2] == dye, "everything else first")
assert(caravan.coalLast({ coal })[1] == coal, "then the coal")
assert(#caravan.coalLast({}) == 0, "empty caravan")
print("coal ok")
"""


TURN_CHECKS = """
local clock, spots, refuse, felled = 0, 1, false, 0
local os = { clock = function() return clock end }
local task = { wait = function(t) clock += t end }
local Vector3 = { zero = 0, new = function() return 0 end }
local CFrame = { new = function() end, lookAt = function() end }
local workspace = { GetServerTimeNow = os.clock }
local plr = { GetAttribute = function() return nil end }
local root, getRootPos = nil, function() end
local cosmetics = { getProfile = function() return { FishermanQuestCompleted = true, Materials = {} } end }
local luckyCrates = { count = function() return 0 end }
local caravan = { land = function() return true end, teleport = function() end, blocked = function() end }
local cowGame, require = { Shared = {} }, function() return { TreeDamage = function() return 117 end, Power = function() return 1 end } end
local need, go = {}, function() return true end
local autopilot = {
    mine = { tally = {}, RESOURCES = { { id = "Stone", label = "Stone", kind = "fish" }, { id = "OakWood", label = "Oak", kind = "wood" } } },
    fish = { DOCK = 0, RANGE = 16, CYCLE = 135, MAX_REFUSED = 8, readyAt = 0 },
    wood = { CYCLE = 180, NEAR = 100 },
    mineNeeds = function(id) return need[id] end,
    fishReady = function() return true end,
    fishingSpot = function() return spots > 0 and {} or nil, 0, 0, spots end,
    waitFor = function() clock += 4 end,
    bestTree = function(trees) return #trees > 0 and #trees or nil end,
    fellTree = function() clock += 5 felled += 1 return "felled" end,
    eatLogs = function() return "mined" end,
}
local m, f = autopilot.mine, autopilot.fish
local dailies = { fire = function() f.phase, f.code = refuse and "Denied" or "Result", refuse and "TooFar" or nil end }
--TURNS
need.Stone = true
assert(autopilot.fishSession(go) and clock > 135 and m.tally.more, "fishing ran out of time: more to get")
m.tally, refuse = {}, true
assert(autopilot.fishSession(go) and not m.tally.more and m.note, "casts refused: rest")
m.tally, refuse, spots = {}, false, 0
assert(autopilot.fishSession(go) and not m.tally.more, "no spots: rest")
m.tally, need = {}, {}
assert(autopilot.fishSession(go) and not m.tally.more, "goal reached: rest")
need.OakWood = true
local function trees(n)
    autopilot.woodTrees = function()
        local list = {}
        for i = 1, n do list[i] = { id = "OakWood", pos = 0, model = { Parent = true, GetAttribute = function() end } } end
        return list
    end
end
trees(100)
assert(autopilot.woodSession(go) and m.tally.more and felled < 100, "wood ran out of time: more to get")
m.tally, felled = {}, 0 trees(3)
assert(autopilot.woodSession(go) and not m.tally.more and felled == 3 and m.tally.mined == 3, "every tree cut: rest")
print("turns ok")
"""


GRASS_CHECKS = """
local V = function(x, z) return { X = x, Y = 0, Z = z } end
local function get2DDistanceSq(a, b) return (a.X - b.X) ^ 2 + (a.Z - b.Z) ^ 2 end
local root, getRootCFrame = nil, function() return { LookVector = V(1, 0) } end
local walls, grass = {}, {}
local chomp = { skip = {} }
local cache = { nodeBlacklist = {}, getNodeID = function(n) return n.id end, getNodePosition = function(n) return n.pos end,
    grassNear = function() return grass end }
local farm = { anchorPos = V(0, 0), radius = 75, radiusSq = 5625, onlyMatureGrass = true, autoChomp = true, collisionDetection = true,
    stuckCounter = 0, currentNodeStartTime = 100,
    isEdible = function(n) return n.value > 0.3 end, nodeValue = function(n) return n.value end,
    hasWallBetween = function(_, pos) return walls[pos] == true end }
--GRASS
local function G(id, x, z, value) local n = { id = id, pos = V(x, z), value = value or 1, Parent = true } table.insert(grass, n) return n end
local function pick() local n = farm.pickGrass(V(0, 0), 100) return n and n.id end
assert(pick() == nil, "no grass")
local far, near = G("far", 60, 0), G("near", 10, 0)
assert(pick() == "near", "the nearest")
local behind = G("behind", -8, 0) assert(pick() == "near", "ahead before a little nearer behind")
local close = G("close", -1, 0) assert(pick() == "close", "but not at any price") close.Parent = nil
near.value = 0.2 assert(pick() == "behind", "not ripe yet") near.value = 1
far.value = 2 far.pos = V(18, 0) assert(pick() == "far", "Golden counts as half as far") far.pos = V(80, 0)
near.pos = V(10, 1) walls[near.pos] = true assert(pick() == "behind", "not through a wall") walls = {}
chomp.skip.near = 101 assert(pick() == "behind", "just bitten") chomp.skip.near = nil
cache.nodeBlacklist[near] = 101 assert(pick() == "behind", "given up a moment ago")
cache.nodeBlacklist[near] = 99 assert(pick() == "near", "tried again later")
behind.Parent, near.Parent = nil, nil assert(pick() == nil, "outside the radius")
near.Parent = true
local at = function(x) return farm.grassDone(near, V(x, 1), 101) end
assert(at(0) == nil and at(9) == 1.5, "on the way, then reached")
farm.autoChomp = false assert(at(9) == 10, "not biting: on to other grass") farm.autoChomp = true
chomp.skip.near = 102 assert(at(0) == 0, "bitten: on to the next") chomp.skip.near = nil
near.value = 0.1 assert(at(0) == 0, "somebody else ate it") near.value = 1
farm.stuckCounter = 1 walls[near.pos] = true assert(at(0) == 15, "stuck at a wall") walls, farm.stuckCounter = {}, 0
farm.currentNodeStartTime = 94 assert(at(0) == 15, "not reached in time")
print("grass ok")
"""


RAID_CHECKS = """
local clock, delays, moves = 0, {}, 0
local os = { clock = function() return clock end }
local task = { delay = function(t, fn) table.insert(delays, { clock + t, fn }) end }
local workspace = { GetServerTimeNow = function() return clock end }
local fieldraid = { chestLevels = {}, level = 1, lastMove = 0, goalAt = 0 }
local root = { AssemblyLinearVelocity = { X = 0, Z = -30 } }
local humanoid = { MoveTo = function() moves += 1 end }
--RAID
local function pass(t)
    clock = t
    for i = #delays, 1, -1 do if delays[i][1] <= t then table.remove(delays, i)[2]() end end
end
local f = fieldraid
f.chestEvent({ Kind = "ChestOpening", Token = "a", Until = 44 }) assert(f.chestBusy and f.chestToken == "a")
f.chestEvent({ Kind = "ChestOpeningEnded", Token = "a" }) assert(not f.chestBusy, "closed")
clock = 43 f.chestEvent({ Kind = "ChestOpening", Token = "b", Until = 87 })
pass(44) assert(f.chestBusy, "the first chest's timer leaves the second alone")
f.chestEvent({ Kind = "ChestOpeningEnded", Token = "a" }) assert(f.chestBusy, "so does its late end")
pass(87) assert(not f.chestBusy, "never closed: its own timeout")
local mt = { __sub = function(a, b) return { Magnitude = math.abs(a.x - b.x) } end }
local function P(x) return setmetatable({ x = x }, mt) end
f.moveGoal(P(0), 100) f.moveGoal(P(1), 100.3) assert(moves == 1, "same goal: steady heading")
f.moveGoal(P(9), 100.4) assert(moves == 2, "the goal moved")
root.AssemblyLinearVelocity = { X = 0, Z = 0 } f.moveGoal(P(9), 100.5) assert(moves == 3, "standing after a hop: on at once")
print("raid ok")
"""


RATE_CHECKS = """
local clock, raid, disk = 0, false, nil
local os = { clock = function() return clock end }
local fieldraid = { inRaid = function() return raid end }
local plr = { GetAttribute = function() return nil end }
local hub = { accountPath = function(p) return p end }
local HttpService = { JSONEncode = function(_, t) return t end, JSONDecode = function(_, t) return t end }
local function isfile() return disk ~= nil end
local function readfile() return disk end
local function writefile(_, t) disk = t end
local autopilot = { filler = "Field Raid", RATE_SAMPLE = 300, RATE_FILE = "f", rate = { gained = 0, seconds = 0 } }
--RATE
local r, held = autopilot.rate, 0
local function run(secs, perSecond, rebirths)
    for _ = 1, secs do clock += 1 held += perSecond autopilot.keepRate(rebirths) autopilot.trackRate(held) end
end
run(3600, 1, 18) assert(r.seconds == 0 and r.perHour == nil, "fishing says nothing about raids")
raid = true autopilot.lanternWait = true run(400, 1000, 18) raid = false run(3600, 1, 18)
assert(r.perHour > 3.4e6 and r.perHour < 3.7e6 and r.seconds < 420, "only the raid counts, also one for upgrades")
autopilot.rate = { gained = 0, seconds = 0 } r = autopilot.rate autopilot.keepRate(18) assert(r.seconds > 390, "carries on after a reload")
autopilot.keepRate(19) assert(r.seconds == 0, "another rebirth, by hand too: from the start")
disk = { rebirths = 19, gained = 8, seconds = 37352 } r.key = nil autopilot.keepRate(19) assert(r.seconds == 0, "an old file with the fishing in it")
autopilot.filler = "Grazing" run(400, 10, 19) assert(r.seconds == 0, "waiting for lanterns: the other farms earn little")
autopilot.lanternWait = false run(400, 10, 19) assert(math.abs(r.perHour - 36000) < 200, "grazing counts all the time")
print("rate ok")
"""


def block(text, name):
    begin, end = f"-- {name} BEGIN", f"-- {name} END"
    if text.count(begin) != 1 or text.count(end) != 1:
        sys.exit(f"test_autopilot: {name} markers not found exactly once")
    return text[text.index(begin):text.index(end)]


def main():
    text = hub.joined()
    runs = {"math": STUB + block(text, "AUTOPILOT MATH") + CHECKS,
            "mine": MINE_STUB + block(text, "AUTOPILOT MINE") + MINE_CHECKS,
            "wood": WOOD_CHECKS.replace("--WOOD", block(text, "WOOD")),
            "logs": LOGS_CHECKS.replace("--LOGS", block(text, "WOOD LOGS")),
            "coal": COAL_CHECKS.replace("--COAL", block(text, "CARAVAN COAL")),
            "fishing": FISHING_CHECKS.replace("--FISHING", block(text, "FISHING")),
            "turns": TURN_CHECKS.replace("--TURNS", block(text, "WOOD TURN") + "\n" + block(text, "FISHING TURN")),
            "grass": GRASS_CHECKS.replace("--GRASS", block(text, "GRASS PICK")),
            "raid": RAID_CHECKS.replace("--RAID", block(text, "RAID CHEST") + "\n" + block(text, "RAID WALK")),
            "rate": RATE_CHECKS.replace("--RATE", block(text, "AUTOPILOT RATE")),
            "road": ROAD_STUB + block(text, "CARAVAN ROAD") + ROAD_CHECKS,
            "land": LAND_CHECKS.replace("--LAND", block(text, "CARAVAN LAND")),
            "home": HOME_CHECKS.replace("--HOME", block(text, "RAFT HOME")),
            "dock": DOCK_CHECKS.replace("--DOCK", block(text, "RAFT DOCK")),
            "prompt": PROMPT_CHECKS.replace("--PROMPT", block(text, "PROMPT DISMISS")),
            "ground": GROUND_CHECKS.replace("--GROUND", block(text, "GROUND RECOVERY")),
            "dodge": DODGE_CHECKS.replace("--DODGE", block(text, "DODGE BACK")),
            "quest": QUEST_CHECKS.replace("--QUEST", block(text, "DAILIES QUEST")),
            "gear": GEAR_STUB + block(text, "AUTOPILOT GEAR") + GEAR_CHECKS,
            "lock": LOCK_STUB + block(text, "AUTOPILOT LOCK") + LOCK_CHECKS,
            "settings": SETTINGS_STUB + block(text, "AUTOPILOT SETTINGS") + SETTINGS_CHECKS}
    with tempfile.TemporaryDirectory() as tmp:
        for name, code in runs.items():
            path = pathlib.Path(tmp) / f"autopilot_{name}.luau"
            path.write_text(code)
            if subprocess.run(["luau", str(path)]).returncode:
                sys.exit(1)


if __name__ == "__main__":
    main()
