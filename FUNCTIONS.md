# CowHub Codebase Function Navigation Index

This document indexes every function across all scripts in the CowHub repository with exact line links, signatures, and functional descriptions.

## Quick Navigation

- [Main Script Hub (`cowhub.lua` / `preview.lua`)](#main-script-hub-cowhublua--previewlua)
- [Trick or Treat Autofarm (`trick_or_treat.lua`)](#trick-or-treat-autofarm-trick_or_treatlua)
- [Voyage Telemetry Logger (`voyage_telemetry.lua`)](#voyage-telemetry-logger-voyage_telemetrylua)
- [Skin Hunter & Sniper (`skinhunter.lua`)](#skin-hunter-&-sniper-skinhunterlua)
- [Infernal Levers Solver (`infernal_levers.lua`)](#infernal-levers-solver-infernal_leverslua)
- [Bird Nest ESP (`bird_nest_esp.lua`)](#bird-nest-esp-bird_nest_esplua)
- [Hanging Honey Hive ESP (`hanging_honey_hive_esp.lua`)](#hanging-honey-hive-esp-hanging_honey_hive_esplua)
- [Field Raid Probe (`fieldraid_probe.lua`)](#field-raid-probe-fieldraid_probelua)
- [Mill Quests Automator (`mill_quests.lua`)](#mill-quests-automator-mill_questslua)
- [Field Raid XP Autofarm (`field_raid_xp.lua`)](#field-raid-xp-autofarm-field_raid_xplua)

---

## Main Script Hub (`cowhub.lua` / `preview.lua`)

**Path**: [`luascripts/cowhub.lua`](file:///Users/jsph/cowhub/luascripts/cowhub.lua) *(synchronized with [`luascripts/preview.lua`](file:///Users/jsph/cowhub/luascripts/preview.lua))*

Primary CowHub script containing autofarm engines, mining, dodging, auction scanners, and Fjord rafting.

**Total Functions**: `295`

| Line | Function Signature | Description |
| :--- | :--- | :--- |
| [213](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L213) | `safeNotify(opts)` | Displays UI notification or falls back to StarterGui:SetCore. |
| [256](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L256) | `resolveCharacter()` | Finds current player character model reliably. |
| [270](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L270) | `resolveRoot(character)` | Locates and caches HumanoidRootPart of target character. |
| [290](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L290) | `resolveHumanoid(character)` | Locates and caches Humanoid instance of character. |
| [297](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L297) | `getRootPos(targetRoot)` | Returns Vector3 position of root part with zero extra allocations. |
| [316](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L316) | `getRootCFrame(targetRoot)` | Returns CFrame of root part safely. |
| [334](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L334) | `setRootCFrame(cf, targetRoot)` | Safely teleports character root part and clears velocities. |
| [407](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L407) | `updateCharBaseParts(character)` | Caches all BaseParts in character for collision & physics manipulation. |
| [476](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L476) | `updateWallRaycastFilter()` | Rebuilds RaycastParams collision mask ignoring player & transparent parts. |
| [507](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L507) | `setupHumanoid(h)` | Hooks humanoid death & state signals for recovery. |
| [1026](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L1026) | `mapOptimizer.optimizeInstance(inst)` | Disables shadows, lowers material fidelity, or removes decorative clutter. |
| [1030](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L1030) | `mapOptimizer.applyLighting()` | Strips atmospheric effects, bloom, sunrays for maximum FPS. |
| [1047](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L1047) | `mapOptimizer.applyTerrain()` | Lowers water wave size, disables decorations on terrain. |
| [1061](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L1061) | `mapOptimizer.applyToWorld()` | Runs full optimization pass on Workspace instances. |
| [1078](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L1078) | `mapOptimizer.startStreamHook()` | Pre-emptively requests streaming replication around target areas. |
| [1089](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L1089) | `mapOptimizer.stopStreamHook()` | Cleans up streaming hooks and observers. |
| [1170](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L1170) | `stopCharacterVelocity()` | Zeros AssemblyLinearVelocity and AssemblyAngularVelocity on all character parts. |
| [1189](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L1189) | `isGuiObjectTrulyVisible(obj)` | Validates if GUI element is strictly visible (hierarchy, size, transparency). |
| [1227](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L1227) | `isRewardDismissButton(desc)` | Determines if button text/name matches reward modal dismissals (done, claim, ok). |
| [1266](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L1266) | `activateGuiButton(desc, vi)` | Simulates native click / VirtualInputManager press on GUI button. |
| [1344](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L1344) | `resolveCowHubPath(fileName, subFolder)` | Resolves path inside dedicated cowhub folder/subfolder and migrates legacy files. |
| [1416](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L1416) | `loadWebhook()` | Reads Discord webhook URL from local config file. |
| [1424](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L1424) | `saveWebhook(url)` | Saves Discord webhook URL to disk. |
| [1455](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L1455) | `settings.load()` | Loads persisted settings (walkspeeds) from CowHub_Settings.json on disk. |
| [1492](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L1492) | `settings.save()` | Persists current settings (walkspeeds) to CowHub_Settings.json on disk. |
| [1521](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L1521) | `afkRelog.saveState()` | Persists session state before scheduled 6-hour rejoin. |
| [1593](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L1593) | `afkRelog.triggerRejoin()` | Executes TeleportService rejoin into current or reserve server. |
| [1644](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L1644) | `afkRelog.checkAndResumeState()` | Detects recent reconnect and restores active autofarms. |
| [1844](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L1844) | `afkRelog.startTimer()` | Spawns countdown timer for 6-hour auto-reconnect cycle. |
| [1867](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L1867) | `afkRelog.updateUI()` | Updates UI text card showing time remaining until next relog. |
| [1912](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L1912) | `getSpiderPosKey(pos)` | Generates grid-quantized string key from spider Vector3 coordinates. |
| [1920](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L1920) | `spiderLogger.load()` | Loads known spider identifier JSON cache from disk. |
| [1946](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L1946) | `spiderLogger.save()` | Flushes identified spider entries into JSON file on disk. |
| [1958](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L1958) | `spiderLogger.extractIdentifier(val, depth)` | Scans mob model attributes and string tags for unique spider IDs. |
| [2007](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L2007) | `spiderLogger.getMobPosition(mob)` | Extracts world position of spider PrimaryPart. |
| [2022](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L2022) | `spiderLogger.recordIdentifier(idStr, source, mobInstance, extraRaw)` | Saves newly resolved spider identifier with source context. |
| [2083](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L2083) | `spiderLogger.resolveSpiderIdentifier(mob)` | Matches runtime spider instance against known cached identifiers. |
| [2123](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L2123) | `onChompRemoteReceived(source, ...)` | Listens for server chomp network confirmations. |
| [2155](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L2155) | `chompEvent.OnClientInvoke(...)` | Handles server validation callbacks for player chomp events. |
| [2717](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L2717) | `get2DDistance(p1, p2)` | Calculates 2D Euclidean distance (X, Z plane) without heap allocations. |
| [2724](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L2724) | `get2DDistanceSq(p1, p2)` | Calculates squared 2D distance for high-speed radius comparisons. |
| [2731](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L2731) | `get3DDistanceSq(p1, p2)` | Calculates squared 3D distance between two points. |
| [2744](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L2744) | `getResourcesFolder()` | Returns cached reference to workspace Resources folder. |
| [2754](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L2754) | `cache.getNodePosition(node)` | Retrieves world position of grass / crop node. |
| [2766](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L2766) | `cache.grassNear(pos, radius)` | Grass visuals near a point via GetPartBoundsInRadius (spatial index, not a full folder scan). |
| [2781](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L2781) | `cache.getGrassNodes()` | Returns cached table of harvestable grass nodes. |
| [2807](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L2807) | `cache.getFishingSpotsFolder()` | Finds fishing zones folder in workspace. |
| [2816](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L2816) | `cache.getFishingSpots()` | Collects all fishing spot models with active waters. |
| [2833](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L2833) | `cache.getSpotPosition(spot)` | Extracts Vector3 center of target fishing spot. |
| [2848](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L2848) | `isValidGrassNodeID(id)` | Validates grass node ID against invalid / barren models. |
| [2855](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L2855) | `cache.resolveGrassNode(inst)` | Locates PrimaryPart and identity of grass node model. |
| [2881](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L2881) | `cache.getNodeID(node)` | Extracts numeric node identifier from instance name or attribute. |
| [2931](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L2931) | `cache.getCleanGrassName(nodeName)` | Strips numerical suffixes from grass model names. |
| [2954](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L2954) | `cache.extractGrassNodeId(target)` | Extracts node ID from interaction target instance. |
| [2979](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L2979) | `cache.getMobPayload(mobName)` | Retrieves cached network attack payload table for mob species. |
| [preview 2325](file:///Users/jsph/cowhub/luascripts/preview.lua#L2325) | `chomp.log(event, data)` | **Staging only.** Buffers a debug JSON line while Chomp Debug Log is on. Stripped from cowhub.lua by `scripts/promote-preview.py`. |
| [preview 2334](file:///Users/jsph/cowhub/luascripts/preview.lua#L2334) | `chomp.flushLog(force)` | **Staging only.** Writes buffered debug lines to `cowhub/chomplogs/` at most every 2 s. |
| [2306](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L2306) | `chomp.serverInterval(node)` | Fastest server-accepted bite interval from live ChewCooldown / grazing multiplier (wheat & node cooldown aware). |
| [2321](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L2321) | `chomp.getInterval(node)` | Server interval + adaptive margin, floored at the manual delay when Auto Max is off. |
| [461](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L461) | `findGrassFolder()` | Returns the `CowVirtualGrass` folder the game targets (`CowClientGrassRenderer`). |
| [2342](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L2342) | `chomp.canTarget(node, id, rootPos, now)` | Mirrors the game's grass target rules: skip/reservation list, `Available`, exclusions, 8-stud reach and forward cone judged from the lag-compensated (server-view) position. |
| [2376](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L2376) | `chomp.fire(nodeId, node, now)` | Single grass ChompRequest call site; fires `(nodeId, nil, serial)` when the interval has elapsed. |
| [2489](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L2489) | `chomp.findInput(now)` | Locates the game InputController instance via `getgc` (cached, 5 s rescan throttle). |
| [2505](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L2505) | `chomp.isGrazing()` | Returns `grazing, source`: controller `_grazing`, else `CowAction` attr, else recent non-hub GrazeResult. |
| [2515](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L2515) | `chomp.canEngage()` | Blocks E input during cutscenes, capture, stun, bot check, or focused textbox. |
| [2524](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L2524) | `chomp.sendKey(down)` | Sends E key down/up through VirtualInputManager (keypress fallback). |
| [2536](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L2536) | `chomp.engage(now)` | Natural mode: taps E (Toggle Graze setting) or re-holds E (hold setting). |
| [2562](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L2562) | `chomp.release()` | Releases a held E key. |
| [2573](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L2573) | `chomp.stopNatural()` | Release + untoggle grazing when leaving Natural mode. |
| [2585](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L2585) | `chomp.tickNatural(now)` | Natural watchdog: re-engages grazing after drops and mob attacks. |
| [2613](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L2613) | `chomp.onMobAttack(now)` | Shares chew cooldown with mob bites and arms natural re-engage. |
| [2626](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L2626) | `chomp.getCalories()` | Returns current player calories from attribute or leaderstats. |
| [2639](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L2639) | `chomp.resetCalories()` | Resets active chomp session calorie counter and timer. |
| [2651](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L2651) | `chomp.updateCalories()` | Tracks positive calorie deltas during Auto-Chomp into session gained. |
| [2993](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L2993) | `cache.cleanupNodeBlacklist(now)` | Removes expired blacklisted nodes from memory. |
| [3007](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L3007) | `manatite.getFolder()` | Finds Manatite cluster folder in workspace. |
| [3068](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L3068) | `manatite.getModels()` | Collects all active Manatite crystal models. |
| [3078](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L3078) | `manatite.getGrazeTarget(model)` | Finds optimal hit point on Manatite cluster. |
| [3091](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L3091) | `manatite.getGrazeTargetYield(target, model)` | Estimates ore yield / remaining health of crystal. |
| [3222](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L3222) | `isOreAvailable(targetPart, model, checkYield)` | Checks if ore node is intact and not currently depleted. |
| [3253](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L3253) | `manatite.isAvailable(target, model)` | Verifies availability of target Manatite crystal. |
| [3257](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L3257) | `manatite.getPayload(modelName)` | Constructs network graze packet for Manatite harvesting. |
| [3282](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L3282) | `cleanupOreBlacklist(oreState, now)` | Clears expired ore node blacklist timestamps. |
| [3293](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L3293) | `manatite.cleanupBlacklist(now)` | Removes blacklisted Manatite nodes whose cooldowns elapsed. |
| [3297](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L3297) | `isPositionNearThreatMob(pos, distSq)` | Checks if target coordinates lie inside mob threat aggro radius. |
| [3313](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L3313) | `findNextOreCandidate(oreState, getTargetFn, checkYield, searchOrigin, avoidMobs)` | Scans workspace for closest valid, non-blacklisted ore candidate. |
| [3368](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L3368) | `manatite.findNext(searchOrigin, avoidMobs)` | Finds nearest valid Manatite node avoiding hostile mobs. |
| [3372](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L3372) | `teleportToOreNode(oreState, targetPart, model)` | Teleports character into harvesting position adjacent to ore node. |
| [3398](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L3398) | `manatite.teleport(grazeTarget, model)` | Moves player to target Manatite crystal. |
| [3402](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L3402) | `retreatOreNode(oreState, isMithril, title, content, now, rootPos)` | Executes emergency retreat away from dangerous ore spot. |
| [3447](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L3447) | `manatite.retreatToSafeCrystal(now, rootPos)` | Falls back to known safe crystal during threat. |
| [3452](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L3452) | `mithril.getFolder()` | Locates Mithril cave folder in workspace. |
| [3531](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L3531) | `mithril.getModels()` | Collects active Mithril ore models in cave systems. |
| [3552](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L3552) | `mithril.getOrePart(model)` | Finds interactable base part of Mithril node. |
| [3568](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L3568) | `mithril.isAvailable(orePart, model)` | Verifies Mithril ore node health and availability. |
| [3572](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L3572) | `mithril.getPayload(modelName)` | Builds network attack packet for Mithril harvesting. |
| [3598](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L3598) | `mithril.cleanupBlacklist(now)` | Purges expired entries from Mithril node blacklist. |
| [3604](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L3604) | `mithril.findNext(searchOrigin, avoidMobs)` | Finds nearest safe Mithril node in cave. |
| [3608](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L3608) | `mithril.retreatToSafeOre(now, rootPos)` | Retreats player away from hostile cave spiders. |
| [3612](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L3612) | `mithril.teleport(orePart, model)` | Teleports character to target Mithril ore part. |
| [3618](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L3618) | `dodge.getMobAttackOriginPart(mob)` | Resolves head/torso part where mob attack origin spawns. |
| [3662](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L3662) | `dodge.getMobAttackOrigin(mob)` | Calculates Vector3 world position of mob attack source. |
| [3674](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L3674) | `dodge.hasLineOfSight(origin, mobPos, mob)` | Raycasts between mob and player to verify threat line of sight. |
| [3707](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L3707) | `dodge.isMobAlive(mob)` | Verifies target mob has valid health and humanoid state. |
| [3772](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L3772) | `dodge.findAttackWarning(mob)` | Detects active red warning telegraphs or charge indicators. |
| [3833](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L3833) | `dodge.isWarningActive(warning, mob)` | Checks if detected threat warning is currently ticking. |
| [3874](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L3874) | `dodge.getLocalPlayerHearts()` | Reads current player heart count from UI / attributes. |
| [3894](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L3894) | `dodge.getLocalPlayerMaxHearts()` | Reads maximum player heart capacity. |
| [3914](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L3914) | `dodge.getLocalPlayerArmor()` | Reads current player armor durability. |
| [3943](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L3943) | `dodge.getLocalPlayerMaxArmor()` | Reads maximum player armor rating. |
| [3972](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L3972) | `dodge.findSafeDodgePosition(originPos, preCFrame, away2D, maxDist, preferredAngle, attackingMob)` | Calculates safe offset away from attack direction. |
| [4078](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L4078) | `pressE()` | Simulates pressing E key via VirtualInputManager. |
| [4107](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L4107) | `cache.findSpiderIdentifier(mob)` | Extracts unique identifier for cave spider mob. |
| [4210](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L4210) | `cache.getMithrilCaveSpidersFolder()` | Locates workspace folder containing cave spiders. |
| [4255](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L4255) | `dodge.isSpiderMobInstance(instance)` | Checks if instance is a hostile spider mob. |
| [4267](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L4267) | `dodge.isMithrilCaveMob(mob)` | Identifies if mob belongs to Mithril cave threat pool. |
| [4283](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L4283) | `dodge.collectSpidersFromChamber(chamber)` | Gathers all active spiders in specified cave chamber. |
| [4308](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L4308) | `cache.registerRipple(ripple)` | Adds newly spawned water ripple into active tracking table. |
| [4314](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L4314) | `cache.unregisterRipple(ripple)` | Removes despawned ripple from active tracking table. |
| [4321](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L4321) | `cache.cleanupRippleTracking()` | Cleans up all tracked water ripple connections. |
| [4330](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L4330) | `cache.initRippleTracking()` | Sets up workspace ChildAdded listener for water ripples. |
| [4368](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L4368) | `cache.cacheBackgroundElements()` | Updates background spatial partitions for mobs and nodes. |
| [4429](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L4429) | `cache.getRipplePosition(ripple)` | Extracts world position of water ripple part. |
| [4443](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L4443) | `cache.isSpotAvailable(spot)` | Checks if fishing spot is occupied or accessible. |
| [4482](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L4482) | `penESP.update()` | Renders bounding boxes and labels for animal pens. |
| [4525](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L4525) | `chestESP.removeVisual(model)` | Removes highlight and billboard adornments for a specific chest. |
| [4541](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L4541) | `chestESP.cleanup()` | Clears highlight and billboard adornments on all chests. |
| [4554](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L4554) | `chestESP.attach(trackedChest)` | Attaches visual ESP Adornment to newly discovered chest. |
| [4618](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L4618) | `chestESP.update()` | Refreshes chest ESP positions and distance tags. |
| [4712](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L4712) | `manatite.cleanupVisuals()` | Removes highlight adornments from Manatite crystals. |
| [4724](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L4724) | `manatite.updateESP()` | Renders ESP highlights and distance labels on Manatite nodes. |
| [4807](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L4807) | `mithril.cleanupVisuals()` | Removes highlight adornments from Mithril ore nodes. |
| [4819](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L4819) | `mithril.updateESP()` | Renders ESP highlights and distance labels on Mithril nodes. |
| [4897](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L4897) | `HandleSpam(keyName, state, delayTime)` | Debounces rapid key presses or remote invocations. |
| [4919](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L4919) | `formatNumber(n)` | Formats integers with comma separators for currency displays. |
| [4989](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L4989) | `auction.checkLots()` | Inspects active auction house lots for desired items/prices. |
| [5051](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L5051) | `auction.debouncedCheckLots()` | Debounced wrapper around auction lot scanner. |
| [5063](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L5063) | `cache.sanitizeMemory(now)` | Runs periodic garbage collection and clears stale cache references. |
| [5125](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L5125) | `aerial.process(now, rootPos)` | Maintains emergency aerial hover position during low health. |
| [5159](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L5159) | `aerial.checkHealth(now, rootPos)` | Evaluates player heart drops to trigger aerial retreat. |
| [preview 5309](file:///Users/jsph/cowhub/luascripts/preview.lua#L5309) | `dodge.nearestMob(pos, maxDistSq)` | Nearest alive aura mob, the flee origin for damage-only retreats; staging only (Plan 1.10). |
| [5236](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L5236) | `dodge.process(now, rootPos)` | Executes main evasion step (underground retreat, blink, or run away). |
| [5554](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L5554) | `dodge.cleanup()` | Resets dodge state and restores original walkspeed / collision. |
| [preview 5327](file:///Users/jsph/cowhub/luascripts/preview.lua#L5327) | `dodge.home(cf)` | **Staging only.** Where a dodge ends: its start, or the last dry spot if that is in the river. |
| [preview 5333](file:///Users/jsph/cowhub/luascripts/preview.lua#L5333) | `dodge.place(cf)` | **Staging only.** Moves the cow and stops it. |
| [preview 5344](file:///Users/jsph/cowhub/luascripts/preview.lua#L5344) | `dodge.goBack()` | **Staging only.** Ends any dodge (hop, underground, run) and puts the cow back. |
| [preview 5369](file:///Users/jsph/cowhub/luascripts/preview.lua#L5369) | `dodge.stop()` | **Staging only.** Ends the low-health hover and any dodge, when the farms or the hub are switched off. |
| [preview 5379](file:///Users/jsph/cowhub/luascripts/preview.lua#L5379) | `dodge.keepDry(now, rootPos)` | **Staging only.** Remembers dry ground; takes a farming cow out of the river. |
| [5599](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L5599) | `dodge.checkNearbyThreat(now, rootPos, prioritizedMobThisFrame)` | Scans 3D radius for approaching hostile mobs. |
| [5672](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L5672) | `farm.isSolidObstacle(instance)` | Checks if part impedes direct farming traversal. |
| [5704](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L5704) | `farm.hasWallBetween(startPos, endPos)` | Raycasts between character and target to detect walls. |
| [5743](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L5743) | `farm.checkForwardWall(rootPos, moveDir, checkDist)` | Subsystem helper / execution logic. |
| [5810](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L5810) | `farm.findClearEscapeDirection(rootPos)` | Subsystem helper / execution logic. |
| [5856](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L5856) | `farm.isEdible(node)` | Grass node edible by the server's rule (`Available == true`) (Plan 1.7). |
| [5898](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L5898) | `farm.findBait(rootPos, now)` | Closest GrazingBaitFind drop inside the farm radius (not over water, not skipped) (Plan 1.8). |
| [preview 6016](file:///Users/jsph/cowhub/luascripts/preview.lua#L6016) | `farm.teleportTo(target)` | Teleport the character and re-home the autofarm anchor; staging only (Plan 1.9). |
| [preview 6035](file:///Users/jsph/cowhub/luascripts/preview.lua#L6035) | `farm.nodeValue(node)` | Bite value: GrowthProgress × 2 when Golden; staging only (Plan 1.9). |
| [5957](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L5957) | `farm.processMovement(dt, now, rootPos)` | Controls character movement along farming patrol path. |
| [7827](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L7827) | `farm.processMobAura(now, rootPos)` | Dispatches auto-attacks against hostile mobs in aura range. |
| [7939](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L7939) | `farm.processGrassChomp(now, rootPos)` | Directs raycast grass harvesting toward nearest target. |
| [7961](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L7961) | `tryCandidate(inst, id)` | Subsystem helper / execution logic. |
| [8107](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L8107) | `farm.processFishing(now, rootPos)` | Manages automated casting, reel timing, and ripple interaction. |
| [8138](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L8138) | `processOreFarm(oreState, isMithril, now, rootPos)` | Generic mining loop step handling teleportation, grazing, and threat checks. |
| [8216](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L8216) | `manatite.process(now, rootPos)` | Heartbeat mining loop tick for Manatite farming. |
| [8220](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L8220) | `mithril.process(now, rootPos)` | Heartbeat mining loop tick for Mithril farming. |
| [8228](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L8228) | `updateHeartbeatConnection()` | Main RunService.Heartbeat connection dispatcher for all farms. |
| [4949](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L4949) | `auction.getLocalDisplayName()` | Returns local player username / display name. |
| [9113](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L9113) | `auction.formatRemainingTime(endsAt)` | Formats remaining lot duration into MM:SS format. |
| [9128](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L9128) | `auction.getLotDisplayInfo(lotName)` | Parses lot metadata, seller, bids, and current price. |
| [9189](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L9189) | `auction.updateLotDisplay(lotName)` | Subsystem helper / execution logic. |
| [9195](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L9195) | `auction.updateAllLotDisplays()` | Subsystem helper / execution logic. |
| [9292](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L9292) | `auction.executeBid(lotName, customAmount, isManual)` | Subsystem helper / execution logic. |
| [9370](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L9370) | `auction.parseAmount(input)` | Subsystem helper / execution logic. |
| [9396](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L9396) | `auction.findTextBox(lotName)` | Subsystem helper / execution logic. |
| [9425](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L9425) | `auction.resolveCustomAmount(lotName)` | Subsystem helper / execution logic. |
| [9458](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L9458) | `auction.setupLotUI(tab, lotName)` | Subsystem helper / execution logic. |
| [9554](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L9554) | `auction.checkAndAutoBidLot(lotName)` | Evaluates outbid threshold and automatically submits higher bid. |
| [9626](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L9626) | `onLotAttributeChanged()` | Triggers outbid check when lot attribute updates. |
| [9719](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L9719) | `townAuction.getFitoutModel()` | Finds Town Auction billboard and stage model in workspace. |
| [9740](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L9740) | `townAuction.getRemote()` | Locates network remote event for Town Auction bids. |
| [9797](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L9797) | `townAuction.formatRemainingTime(endsAt)` | Formats remaining Town Auction timer string. |
| [9820](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L9820) | `townAuction.getSlotDisplayInfo(slotName)` | Subsystem helper / execution logic. |
| [9905](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L9905) | `townAuction.updateCard(slotName)` | Subsystem helper / execution logic. |
| [9919](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L9919) | `townAuction.updateInfoCard()` | Subsystem helper / execution logic. |
| [9957](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L9957) | `townAuction.updateAllCards()` | Subsystem helper / execution logic. |
| [9986](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L9986) | `townAuction.handleSnapshotResult(res)` | Subsystem helper / execution logic. |
| [10040](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L10040) | `townAuction.fetchSnapshot(isManual)` | Requests snapshot of current town auction bids. |
| [10077](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L10077) | `townAuction.parseAmount(input)` | Subsystem helper / execution logic. |
| [10103](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L10103) | `townAuction.findTextBox(slotName)` | Subsystem helper / execution logic. |
| [10132](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L10132) | `townAuction.resolveCustomAmount(slotName)` | Subsystem helper / execution logic. |
| [10170](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L10170) | `townAuction.hasAnyAutoBidActive()` | Subsystem helper / execution logic. |
| [10178](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L10178) | `townAuction.checkAndAutoBidSlot(slotName)` | Subsystem helper / execution logic. |
| [10290](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L10290) | `townAuction.executeBid(slotName, customAmount, forcePrice)` | Subsystem helper / execution logic. |
| [10389](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L10389) | `townAuction.teleportToStore()` | Subsystem helper / execution logic. |
| [10398](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L10398) | `townAuction.startAutoRefresh()` | Subsystem helper / execution logic. |
| [10414](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L10414) | `townAuction.stopAutoRefresh()` | Subsystem helper / execution logic. |
| [10419](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L10419) | `townAuction.cleanup()` | Subsystem helper / execution logic. |
| [10444](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L10444) | `townAuction.initWorkspaceListeners()` | Subsystem helper / execution logic. |
| [10464](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L10464) | `townAuction.setupSlotUI(tab, slotName)` | Subsystem helper / execution logic. |
| [10768](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L10768) | `rafting.getRemote()` | Returns network remote event for Fjord Rafting commands. |
| [10785](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L10785) | `rafting.fireRemoteSafely(action, arg, debounceSec)` | Debounced network remote invocation for raft commands. |
| [10806](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L10806) | `rafting.deckSessionOf(deck, model)` | Session id a raft deck belongs to (RaftSessionId attribute or TeamRaft_ name). |
| [10815](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L10815) | `rafting.getRaftDeck()` | Finds this session's raft deck; caches only a deck whose RaftSessionId matches, never another crew's raft. |
| [10888](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L10888) | `getFjordLevel(posX)` | Subsystem helper / execution logic. |
| [10900](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L10900) | `getHarbourZ(posX)` | Subsystem helper / execution logic. |
| [10921](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L10921) | `placeCowAboveDeck(deck)` | Subsystem helper / execution logic. |
| [10932](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L10932) | `isCowOnDeck(deck)` | Subsystem helper / execution logic. |
| [10944](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L10944) | `rafting.pickCaveEntrance(siteId, coves)` | Subsystem helper / execution logic. |
| [10971](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L10971) | `rafting.ensureDynamicSites()` | Subsystem helper / execution logic. |
| [11075](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L11075) | `rafting.getSiteChannelZ(site)` | Subsystem helper / execution logic. |
| [11095](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L11095) | `rafting.getClearingById(siteId)` | Retrieves metadata for specified clearing identifier. |
| [11100](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L11100) | `rafting.getNearbyClearing(posX, posZ)` | Finds clearing closest to raft current coordinates. |
| [11164](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L11164) | `rafting.findChannel(reachIdx, nominalChZ)` | Resolves water channel segment for given reach index. |
| [11180](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L11180) | `rafting.getChannelCenterZ(reachIdx, nominalChZ, posX)` | Calculates central Z coordinate of river channel. |
| [11198](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L11198) | `rafting.getRouteCenterZ(reachIdx, nominalChZ, posX)` | Calculates target Z coordinate along selected route corridor. |
| [11223](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L11223) | `rafting.channelFrame(posX, posZ)` | Computes local coordinate frame relative to river channel. |
| [11238](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L11238) | `rafting.getCurrentChannel(posX, posZ)` | Identifies which water channel the raft currently occupies. |
| [11310](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L11310) | `rafting.selectOptimalPipeline()` | Determines best routing sequence based on selected clearings. |
| [11354](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L11354) | `getDownstreamChannelZ(reachIdx, curChZ, prefRoute)` | Calculates channel target Z coordinate for downstream reaches. |
| [11413](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L11413) | `getReachableChannelsInReach(curReach, curChZ, targetReach)` | Enumerates all reachable downstream channels from current position. |
| [11498](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L11498) | `rafting.isSiteReachable(site, posX, currentZ)` | Evaluates if clearing or cave can be reached without hitting rocks. |
| [11538](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L11538) | `rafting.channelLeadsToSite(curChZ, curReach, site, mouthX)` | Whether a channel can reach the site downstream. |
| [11571](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L11571) | `getEndCaveSite(currentZ)` | Returns final destination cave site for current route. |
| [11618](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L11618) | `rafting.isSiteSelected(site)` | Checks if clearing is checked in user configuration. |
| [11647](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L11647) | `rafting.logTargetChange(site, posX, posZ)` | Logs RaftTarget on each steering-target change, with selected sites already visited. |
| [11666](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L11666) | `rafting.getNextTargetClearing(posX, currentZ)` | Finds upcoming target clearing along travel path. |
| [11779](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L11779) | `parseSiteId(opt)` | Extracts clearing site ID from UI dropdown string. |
| [11801](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L11801) | `rafting.getSiteZone(siteOrId)` | Returns zone index (1-4) for specified clearing. |
| [11820](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L11820) | `rafting.updateZoneSites(zoneIdx, options)` | Updates selection state for all clearings in a zone. |
| [11858](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L11858) | `rafting.updateTargetClearings(options)` | Batch updates clearing selection from UI dropdown. |
| [11865](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L11865) | `parseOption(opt)` | Helper to parse UI multi-select option string. |
| [11921](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L11921) | `rafting.getWhiskerClearances(deck)` | Raycasts multi-whisker sensors ahead of raft to detect riverbanks. |
| [11999](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L11999) | `rafting.getTargetZ(posX, currentZ, clearances)` | Calculates target lateral Z position balancing route and obstacles. |
| [12015](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L12015) | `rafting.getRiverTargetZ(posX, currentZ, clearances)` | Refines target lateral position based on river current. |
| [12158](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L12158) | `walkToPosition(targetPos, timeout, stopDistance)` | Humanoid path walk to local target position with timeout. |
| [12189](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L12189) | `naturalWalkTo(targetWorldPos, timeout, stopDistance)` | Smooth movement step toward local world position. |
| [12262](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L12262) | `ensureCowOnDeck(deck, timeoutSecs)` | Safely verifies and resets character onto raft deck surface. |
| [12287](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L12287) | `triggerChestNatively(chestModel)` | Interacts with clearing chest prompt natively. |
| [12309](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L12309) | `sendRaftKey(keyCode, holdSec)` | Simulates key press (A/D) to steer raft rudder. |
| [12323](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L12323) | `getContinueButton()` | Finds dock 'Continue Voyage' UI button. |
| [12341](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L12341) | `isContinueButtonActive()` | Checks if dock continue prompt is currently visible. |
| [12347](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L12347) | `isBoardingAnimationActive()` | Checks if raft boarding camera animation is active. |
| [12388](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L12388) | `triggerRaftingCommand(cmd)` | Dispatches remote command (Board, CastOff, Repair). |
| [12427](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L12427) | `rafting.castOff()` | Casts off raft from dock to begin voyage. |
| [12489](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L12489) | `rafting.updateCards()` | Refreshes Rayfield UI cards with live voyage metrics. |
| [12554](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L12554) | `rafting.handleHobgoblinRock(rock)` | Predicts projectile impact point for thrown goblin rocks. |
| [12564](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L12564) | `rafting.handleHobgoblinLanded(landed)` | Avoids landing zone of hobgoblin rock. |
| [12580](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L12580) | `rafting.getRockThreats(deck)` | Lists rocks in flight whose landing lines up with the hull at impact. |
| [12610](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L12610) | `rafting.avoidRocks(deck, wantedDeckX, leftClear, rightClear, isCommitted)` | Keeps the wanted deck position unless it ends in a rock hit, then moves it as little as clears every rock. When committed (route error ≥ ROCK_COMMIT_ERROR), it never reverses the correction. |
| [12658](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L12658) | `rafting.dismissChestRewardGui(force)` | Dismisses clearing chest reward popup modal without equipping. |
| [12769](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L12769) | `rafting.pollRewardGuiUntilDismissed(timeoutSecs, force)` | Polls reward popup until dismissed or timeout expires. |
| [12836](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L12836) | `rafting.lootSingleSite(targetSite)` | Performs full looting sequence on target clearing / cave. |
| [12907](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L12907) | `rafting.findSiteChest(siteId)` | Returns the unopened chest named by that site's own snapshot, or whether it was already opened. |
| [12921](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L12921) | `rafting.awaitChestOutcome(chest, timeout)` | Waits for the server's answer to a chest request. |
| [12942](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L12942) | `rafting.siteIdOfChest(chest)` | Extracts the site id from a chest id. |
| [12947](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L12947) | `rafting.cowStandHeight()` | Root height above the floor when the cow stands (HipHeight + half root, fallback 4.8). |
| [12961](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L12961) | `rafting.placeCowAtChest(chest, standPos)` | Teleports the cow upright onto the chest ground facing the chest, and gets it up if it has fallen over. |
| [12980](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L12980) | `rafting.openChest(chest)` | Stands beside the chest and requests it, trying other sides if blocked; only a server answer counts. |
| [13034](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L13034) | `rafting.lootSiteGuarded(targetSite)` | Runs one site's loot under pcall and logs RaftLootError instead of leaving the loot lock held. |
| [13047](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L13047) | `rafting.armLootDeadline(siteId)` | Starts a dock's loot run; after 90 s a stalled run is abandoned, the cow reboarded and the raft cast off. |
| [13070](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L13070) | `rafting.sweepZoneChests(zoneNum, deck)` | Loots all available chests in current river zone. |
| [13132](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L13132) | `rafting.findStation(snap, stationId)` | Finds a repair station in the snapshot. |
| [13140](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L13140) | `rafting.pickDamagedStation(snap, cowRel)` | Picks the damaged station nearest the cow. |
| [13154](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L13154) | `rafting.energyReserve(posX, snap)` | Energy needed to reach the sea and leave a dock. |
| [13160](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L13160) | `rafting.gameConfig()` | Reads RaftingConfig values with fallbacks. |
| [13173](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L13173) | `rafting.isHealthLow(hp, maxHp)` | Low-health test: the slider value or 15% of max, whichever is higher. |
| [13179](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L13179) | `rafting.repairAtDock()` | Patches damaged stations with the full repair protocol while docked. |
| [13235](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L13235) | `rafting.stepRepairUnderway(snap, deck, posX, allowed)` | Patches while sailing: moves along the deck to the station row and keeps steering. |
| [13273](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L13273) | `rafting.lootReachChests(dockSite, deck)` | Loots dock and reach chests during mooring stop. |
| [13386](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L13386) | `rafting.telemetryText(value, depth)` | Formats telemetry data into structured key-value line. |
| [13397](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L13397) | `rafting.telemetryLine(line)` | Appends formatted telemetry line to buffer. |
| [13403](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L13403) | `rafting.telemetryFlush(force)` | Flushes voyage telemetry buffer to disk file. |
| [13423](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L13423) | `rafting.telemetryStart(sessionId)` | Initializes new telemetry logging session on disk. |
| [13445](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L13445) | `rafting.telemetryEvent(name, payload)` | Logs discrete telemetry event (damage, turn, dock). |
| [13459](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L13459) | `rafting.telemetryObserve(payload)` | Captures sensor observation snapshot for machine learning analysis. |
| [13489](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L13489) | `rafting.telemetryWeather(pos)` | Logs atmospheric conditions and wind vectors. |
| [13516](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L13516) | `rafting.telemetrySample(snap, deck, targetZ, errorZ, clearances)` | Records high-frequency navigation sample (speed, error, whiskers). |
| [13556](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L13556) | `rafting.surveyFacades()` | Surveys geometric cliff faces along river channel. |
| [13597](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L13597) | `rafting.handleSnapshot(payload)` | Processes server voyage state snapshot (health, distance, speed). |
| [13875](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L13875) | `rafting.handleBoarding(payload)` | Handles character seating and camera transition upon boarding. |
| [13886](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L13886) | `rafting.stepSteering(dt)` | Main PID steering tick calculating rudder corrections. |
| [14353](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L14353) | `rafting.stepSteeringAnimation(dt)` | Animates character steering wheel / oar interaction. |
| [14396](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L14396) | `rafting.getLaunchTarget()` | Calculates launch coordinates from dock into main river current. |
| [14413](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L14413) | `rafting.startVoyage()` | Initiates full autonomous rafting voyage sequence. |
| [14619](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L14619) | `rafting.onSessionEnded(reason)` | Handles voyage completion or premature termination. |
| [14694](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L14694) | `rafting.scheduleLoopRestart()` | Single auto-loop restart: waits for the server to close the session and for a live character, starts the next voyage, retries if no session appears. |
| [14726](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L14726) | `rafting.endVoyage()` | Cleans up rafting session and resets character state. |
| [preview 14870](file:///Users/jsph/cowhub/luascripts/preview.lua#L14870) | `rafting.returnToLaunch(team)` | **Staging only.** Boards the raft and asks for Return until the server closes the voyage; gives up after RETURN_TRIES. |
| [preview 15017](file:///Users/jsph/cowhub/luascripts/preview.lua#L15017) | `rafting.onTeam()` | **Staging only.** On a raft team, not counting a raft that would not return. |
| [14762](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L14762) | `rafting.teleportToRaftYard()` | Teleports player character to Fjord rafting entrance. |
| [14771](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L14771) | `rafting.teleportToDeck()` | Teleports character onto raft deck safely. |
| [14781](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L14781) | `rafting.initClientListener()` | Hooks server network events for rafting snapshots. |
| [14858](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L14858) | `rafting.startSteeringLoop()` | Starts background steering task loop. |
| [14890](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L14890) | `rafting.stopSteeringLoop()` | Stops steering task loop. |
| [14925](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L14925) | `rafting.cleanup()` | Full teardown of rafting state, timers, and connections. |
| [6201](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L6201) | `fieldraid.runId()` | Current field raid run id (player attribute `CowFieldRaidId`). |
| [6205](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L6205) | `fieldraid.inRaid()` | True while the cow is in a field raid run. |
| [6209](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L6209) | `fieldraid.fire(...)` | Fires `FieldRaidRequest` (raid start, graze, smith job) safely. |
| [6219](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L6219) | `fieldraid.setStatus(text)` | Updates the Field Raid status paragraph. |
| [6229](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L6229) | `fieldraid.isRaidMob(part)` | True for a raid enemy PrimaryPart (`CowBiteTargetKind` RaidMob). |
| [6233](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L6233) | `fieldraid.mobAlive(part)` | Raid mob is alive when its Health attribute is above 0. |
| [6238](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L6238) | `fieldraid.scan(now, force)` | Throttled pass over `NorthRiverRaidView`: live mobs and available wheat. |
| [6264](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L6264) | `fieldraid.cellPoint(part, pos)` | Closest point of a wheat cell box to a position (bite distance). |
| [6273](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L6273) | `fieldraid.findWheat(rootPos, now)` | Best food: in reach ripe, then richest BaseCalories, then nearest. |
| [6302](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L6302) | `fieldraid.nearestMob(rootPos)` | Nearest live raid mob and its distance. |
| [6314](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L6314) | `fieldraid.combatMods()` | Requires the game's FieldRaidCombat / FieldRaidEnemies modules. |
| [6324](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L6324) | `fieldraid.addHazard(msg)` | Records a server attack telegraph (Windup / ProjectileAim / BarrageMark). |
| [6434](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L6434) | `fieldraid.dropHazards(id)` | Forgets telegraphs of a cancelled or defeated mob. |
| [6460](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L6460) | `fieldraid.danger(pos, serverNow, horizon)` | Game hit test (`FieldRaidCombat.Contains`) against live telegraphs. |
| [6485](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L6485) | `fieldraid.dodgeStep(now, rootPos)` | Moves the cow to the nearest safe ring spot when a telegraph covers it. |
| [6530](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L6530) | `fieldraid.face(pos)` | Turns the root toward a target (raid mobs need facing). |
| [6543](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L6543) | `fieldraid.ensureGraze()` | Sends `GrazeStart` once per run, like FieldRaidGraze.Hold. |
| [6611](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L6611) | `fieldraid.chompWheat(now, rootPos)` | Bites the best raid wheat in reach via `chomp.send` (serial wire). |
| [6624](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L6624) | `fieldraid.biteMob(part, now)` | Bites a raid mob via `chomp.send`, shares the mob aura cooldown. |
| [6643](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L6643) | `fieldraid.forward(target, rootPos)` | Forward-only clamp: never aims behind the cow (+Z) unless banking manually. |
| [6659](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L6659) | `fieldraid.bandZ(level)` | Z span of a field level (FieldRaidLayout.Band on the run Planting). |
| [6670](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L6670) | `fieldraid.backLimit(rootPos)` | Furthest +Z allowed: whole max field when farming, else just behind the cow. |
| [6686](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L6686) | `fieldraid.walkTo(target, now)` | PathfindingService walk with stuck jump/sidestep recovery. |
| [6761](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L6761) | `fieldraid.stopWalk()` | Clears the raid path and halts movement. |
| [6771](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L6771) | `fieldraid.arena()` | Private raid arena model (`Geometry.PrivateFieldRaids`). |
| [6789](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L6789) | `fieldraid.prompts(now)` | Rescans arena chest (`OpenHarvestChest`) and `GateExit` prompts. |
| [6809](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L6809) | `fieldraid.promptPos(prompt)` | World position of a prompt holder. |
| [6817](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L6817) | `fieldraid.firePrompt(prompt)` | fireproximityprompt wrapper. |
| [6829](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L6829) | `fieldraid.tryChest(now, rootPos)` | Walks to and opens an earned harvest chest. |
| [6884](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L6884) | `fieldraid.fmtCal(n)` | Formats calories as K/M/B. |
| [6892](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L6892) | `fieldraid.exitSpot(via)` | Exit prompt + position: River ferry (RiverExit) or Mill gate (GateExit), with fallbacks. |
| [6901](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L6901) | `fieldraid.pickExit(rootPos)` | Nearer exit for manual Bank & Leave. |
| [6907](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L6907) | `fieldraid.bank(now, rootPos)` | Leaves the run: walks to the chosen exit (ferry forward / gate back) and fires its prompt. |
| [6932](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L6932) | `fieldraid.meadow(now, rootPos)` | Harvest meadow after the ferry: opens our gold chest, then Return to town. |
| [7015](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L7015) | `fieldraid.startRun(now, rootPos)` | At the camp sign-up, starts a solo raid (`Solo`, 1). |
| [7067](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L7067) | `fieldraid.setSprint(on, now)` | Throttled `SprintRequest` toggle while travelling in a raid. |
| [7074](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L7074) | `fieldraid.travel(target, now)` | Sprint + path walk. |
| [7339](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L7339) | `fieldraid.tick(now, rootPos)` | Field raid dispatcher: chest heal, blink/walk dodge, bite on the move, push deeper, sweep max field. |
| [7475](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L7475) | `fieldraid.sweepBounds()` | Lateral bounds of the raid field (Planting, else FieldSoil). |
| [7490](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L7490) | `fieldraid.sweep(now, rootPos)` | Deepest-field farming: lateral sprint passes, biting on the move. |
| [6367](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L6367) | `fieldraid.spotClear(from, spot)` | Blink target check: ground below, no wall/fence in between. |
| [6377](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L6377) | `fieldraid.jink(shooterPos)` | Sidesteps perpendicular to an archer/thrower just before release (aim locks on the forecast). |
| [6405](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L6405) | `fieldraid.blinkDodge()` | Instant forward-only step out of a telegraph landing within ~1.2 s. |
| [7583](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L7583) | `fieldraid.smithRules()` | Requires SmithingRules + DayNightCycle. |
| [7593](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L7593) | `fieldraid.smithStatus(text)` | Updates the Blacksmith Shift status paragraph. |
| [7605](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L7605) | `fieldraid.smithEvent(msg)` | Handles SmithJob Status/Mark/Finished; fires perfect `SmithJobStrike`. |
| [7629](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L7629) | `fieldraid.smithHead()` | Blacksmith NPC head when at work (BlacksmithSite.WorkingHead). |
| [7639](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L7639) | `fieldraid.smithAnvilPos()` | Blacksmith anvil position (AnvilCollider or constant). |
| [7650](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L7650) | `fieldraid.smithReach(pos, range, label)` | Gets within range: opt-in teleport, else walk when close. |
| [7672](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L7672) | `fieldraid.smithReturn()` | Teleports back to where the shift started. |
| [7681](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L7681) | `fieldraid.smithTick()` | Walk-by shift dialogue: Status → Accept → Hammer (anvil) → Turn in; never walks the cow. |
| [preview 7789](file:///Users/jsph/cowhub/luascripts/preview.lua#L7789) | `fieldraid.smithDue()` | **Staging only.** Is a Blacksmith shift left this Day, and seconds left for it. |
| [preview 6690](file:///Users/jsph/cowhub/luascripts/preview.lua#L6690) | `fieldraid.leaveNow()` | **Staging only.** Quick Leave, at most once every 3 s. |
| [7810](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L7810) | `fieldraid.smithStart()` | Starts the tokened smith loop. |
| [17795](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L17795) | `fieldraid.setFlag(flag, on)` | Sets a Rayfield flag (debug handle). |
| [17799](file:///Users/jsph/cowhub/luascripts/cowhub.lua#L17799) | `fieldraid.setOption(label, on)` | Sets one Raid Options dropdown entry (debug handle). |
| [preview 17838](file:///Users/jsph/cowhub/luascripts/preview.lua#L17838) | `autopilot.upgradePlan(upgradeConfig, levels, held, limit)` | **Staging only.** Next upgrades to buy, cheapest first, within the held Calories. |
| [preview 17858](file:///Users/jsph/cowhub/luascripts/preview.lua#L17858) | `autopilot.lanternsNeeded(cost, held, budget, owned)` | **Staging only.** Fewest Spirit Lanterns that bring the next rebirth within budget; 0 = none or keep saving. |
| [preview 17879](file:///Users/jsph/cowhub/luascripts/preview.lua#L17879) | `autopilot.setStatus(text)` | **Staging only.** Updates the Autopilot status card. |
| [preview 17892](file:///Users/jsph/cowhub/luascripts/preview.lua#L17892) | `autopilot.modules()` | **Staging only.** Requires and caches the game's Config, UpgradeConfig and AuraConfig. |
| [preview 17902](file:///Users/jsph/cowhub/luascripts/preview.lua#L17902) | `autopilot.alive(token)` | **Staging only.** True while this Autopilot loop is the current one. |
| [preview 17907](file:///Users/jsph/cowhub/luascripts/preview.lua#L17907) | `autopilot.waitFor(seconds, cond)` | **Staging only.** Polls a condition; false on timeout or as soon as a human check starts. |
| [preview 17917](file:///Users/jsph/cowhub/luascripts/preview.lua#L17917) | `autopilot.presentation()` | **Staging only.** Reads the game UI store's Presentation state. |
| [preview 17924](file:///Users/jsph/cowhub/luascripts/preview.lua#L17924) | `autopilot.busyReason()` | **Staging only.** Why the cow can't be taken over right now, or nil. |
| [preview 17944](file:///Users/jsph/cowhub/luascripts/preview.lua#L17944) | `autopilot.trackRate(held)` | **Staging only.** Measures Calories earned per hour from all sources. |
| [preview 17972](file:///Users/jsph/cowhub/luascripts/preview.lua#L17972) | `autopilot.buyUpgrades(alive, need)` | **Staging only.** Max every upgrade as fast as Calories allow, in bursts of 25, in raids too. With `need` (the rebirth cost) nothing dearer than 5% of it. |
| [preview 19462](file:///Users/jsph/cowhub/luascripts/preview.lua#L19462) | `autopilot.setAutoUpgrade(on)` | **Staging only.** Upgrades and aura points for a user playing by hand; idle while Autopilot is on. |
| [preview 18166](file:///Users/jsph/cowhub/luascripts/preview.lua#L18166) | `autopilot.fillerNow()` | **Staging only.** The farm between tasks: Clearing 10 grazing instead of raids below rebirth 10. |
| [preview 18173](file:///Users/jsph/cowhub/luascripts/preview.lua#L18173) | `autopilot.grazeClearing()` | **Staging only.** Bring the cow to Clearing 10 and keep the Autofarm home there. |
| [preview 18396](file:///Users/jsph/cowhub/luascripts/preview.lua#L18396) | `autopilot.fightOff()` | **Staging only.** Mob Aura for the wood farm, as the main loop is paused then; true while a mob is in reach. |
| [preview 18773](file:///Users/jsph/cowhub/luascripts/preview.lua#L18773) | `autopilot.boatWood(build, combat, profile, hind)` | **Staging only.** Strongest wood the raft yard takes at this rafting level that the cow has or can chop. |
| [preview 1507](file:///Users/jsph/cowhub/luascripts/preview.lua#L1507) | `hub.accountPath(fileName, fresh)` | **Staging only.** Path of a state file of this account; the first use copies the old shared file unless `fresh`. |
| [preview 18005](file:///Users/jsph/cowhub/luascripts/preview.lua#L18005) | `autopilot.spendAura(alive)` | **Staging only.** Spends free aura points in AURAS order. |
| [preview 18038](file:///Users/jsph/cowhub/luascripts/preview.lua#L18038) | `autopilot.lightLantern(profile, held)` | **Staging only.** Lights one Spirit Lantern when it brings the rebirth within the target time. |
| [preview 18070](file:///Users/jsph/cowhub/luascripts/preview.lua#L18070) | `autopilot.closeAuraBook()` | **Staging only.** Closes the Aura page the game opens after a rebirth. |
| [preview 18082](file:///Users/jsph/cowhub/luascripts/preview.lua#L18082) | `autopilot.rebirthTrip(token, before)` | **Staging only.** Barn teleport, RebirthRequest, ceremony wait, aura points. |
| [preview 18111](file:///Users/jsph/cowhub/luascripts/preview.lua#L18111) | `autopilot.doRebirth(token, profile)` | **Staging only.** Holds the cow for the barn trip, returns it and tracks failures. |
| [preview 18148](file:///Users/jsph/cowhub/luascripts/preview.lua#L18148) | `autopilot.watchRaid(held, need)` | **Staging only.** Ends a raid once the rebirth is covered the time cap is hit, or the Blacksmith is about to close. |
| [preview 19059](file:///Users/jsph/cowhub/luascripts/preview.lua#L19059) | `autopilot.holder()` | **Staging only.** Which farm has the cow, from live state first and the claim second. |
| [preview 19073](file:///Users/jsph/cowhub/luascripts/preview.lua#L19073) | `autopilot.claim(who)` | **Staging only.** Takes the cow for one farm; false while another has it. Never yields. |
| [preview 19081](file:///Users/jsph/cowhub/luascripts/preview.lua#L19081) | `autopilot.release(who)` | **Staging only.** Gives the cow back; only the holder can. |
| [preview 19099](file:///Users/jsph/cowhub/luascripts/preview.lua#L19099) | `autopilot.checkOwner()` | **Staging only.** Drops the claim of a farm that was switched off or crashed. |
| [preview 18218](file:///Users/jsph/cowhub/luascripts/preview.lua#L18218) | `autopilot.mineGoal(text)` | **Staging only.** Goal field text to a number (`5k`, `1,500`; blank = 0 = no limit); nil if it is not one. |
| [preview 18232](file:///Users/jsph/cowhub/luascripts/preview.lua#L18232) | `autopilot.mineNeeds(id, mats)` | **Staging only.** Is this resource picked and below its goal? |
| [preview 18247](file:///Users/jsph/cowhub/luascripts/preview.lua#L18247) | `autopilot.mineDue(mats)` | **Staging only.** Is a resource cycle due (something needed, a raid since the last one, Mithril respawned)? |
| [preview 18262](file:///Users/jsph/cowhub/luascripts/preview.lua#L18262) | `autopilot.mineSummary(mats)` | **Staging only.** "Mithril Ore 68/100" per picked resource, for the status card. |
| [preview 18274](file:///Users/jsph/cowhub/luascripts/preview.lua#L18274) | `autopilot.mineNodes(id)` | **Staging only.** Every node model of one resource, streamed in or not. |
| [preview 18285](file:///Users/jsph/cowhub/luascripts/preview.lua#L18285) | `autopilot.mineNode(id, model, go)` | **Staging only.** Teleport to one node, wait for it to stream in, bite until it is gone. |
| [preview 18326](file:///Users/jsph/cowhub/luascripts/preview.lua#L18326) | `autopilot.mineResource(r, go)` | **Staging only.** Every node of one resource, nearest first, until its goal. |
| [preview 18628](file:///Users/jsph/cowhub/luascripts/preview.lua#L18628) | `autopilot.minePass(token)` | **Staging only.** One cycle over all needed resources, then the cow goes back. |
| [preview 18525](file:///Users/jsph/cowhub/luascripts/preview.lua#L18525) | `autopilot.onFishing(a)` | **Staging only.** Server replies to a cast: casting, result, denied, cancelled. |
| [preview 18548](file:///Users/jsph/cowhub/luascripts/preview.lua#L18548) | `autopilot.fishingSpot()` | **Staging only.** Nearest active fishing spot, and how many are loaded. |
| [preview 18563](file:///Users/jsph/cowhub/luascripts/preview.lua#L18563) | `autopilot.fishSession(go)` | **Staging only.** Fish until every picked fishing goal is met; one cast at a time, hops to active spots. |
| [preview 19105](file:///Users/jsph/cowhub/luascripts/preview.lua#L19105) | `autopilot.nextUp()` | **Staging only.** Caravan, rebirth, Blacksmith shift or resource farming waiting to go before the next raid or dailies. |
| [preview 16485](file:///Users/jsph/cowhub/luascripts/preview.lua#L16485) | `dailies.stopFishing()` | **Staging only.** Stops the daily fishing and waits for the last cast to land. |
| [preview 19118](file:///Users/jsph/cowhub/luascripts/preview.lua#L19118) | `autopilot.wanted()` | **Staging only.** The settings Autopilot runs the hub with. |
| [preview 19170](file:///Users/jsph/cowhub/luascripts/preview.lua#L19170) | `autopilot.readSetting(e)` | **Staging only.** Current value of one managed toggle or dropdown entry. |
| [preview 19175](file:///Users/jsph/cowhub/luascripts/preview.lua#L19175) | `autopilot.writeSetting(e, value)` | **Staging only.** Sets one managed toggle or dropdown entry. |
| [preview 19179](file:///Users/jsph/cowhub/luascripts/preview.lua#L19179) | `autopilot.settingKey(e)` | **Staging only.** Key of a managed setting in the saved file. |
| [preview 19182](file:///Users/jsph/cowhub/luascripts/preview.lua#L19182) | `autopilot.loadSettings()` | **Staging only.** Loads the user's own settings saved before Autopilot took over. |
| [preview 19197](file:///Users/jsph/cowhub/luascripts/preview.lua#L19197) | `autopilot.storeSettings()` | **Staging only.** Saves them to `cowhub/AutopilotSettings.json`. |
| [preview 19204](file:///Users/jsph/cowhub/luascripts/preview.lua#L19204) | `autopilot.restoreSetting(e)` | **Staging only.** Puts one user setting back, through the daily queue's resume list while it is paused. |
| [preview 19220](file:///Users/jsph/cowhub/luascripts/preview.lua#L19220) | `autopilot.applySettings()` | **Staging only.** Saves the user's settings, then keeps the hub on Autopilot's. |
| [preview 19264](file:///Users/jsph/cowhub/luascripts/preview.lua#L19264) | `autopilot.restoreSettings()` | **Staging only.** Hands every setting back when Autopilot stops. |
| [preview 19302](file:///Users/jsph/cowhub/luascripts/preview.lua#L19302) | `autopilot.tick(token)` | **Staging only.** One scheduler step. |
| [preview 19445](file:///Users/jsph/cowhub/luascripts/preview.lua#L19445) | `autopilot.start()` | **Staging only.** Starts the Autopilot loop. |
| [preview 19482](file:///Users/jsph/cowhub/luascripts/preview.lua#L19482) | `autopilot.stop()` | **Staging only.** Stops the loop and restores the user's settings. |

---

## Trick or Treat Autofarm (`trick_or_treat.lua`)

**Path**: [`luascripts/trick_or_treat.lua`](file:///Users/jsph/cowhub/luascripts/trick_or_treat.lua)

Standalone Trick or Treat autofarm with waypoint navigation, anti-equip modal dismissal, cooldown auto-detection, and telemetry UI.

**Total Functions**: `34`

| Line | Function Signature | Description |
| :--- | :--- | :--- |
| [69](file:///Users/jsph/cowhub/luascripts/trick_or_treat.lua#L69) | `safeNotify(opts)` | Displays UI notification or falls back to StarterGui:SetCore. |
| [80](file:///Users/jsph/cowhub/luascripts/trick_or_treat.lua#L80) | `resolveRoot(targetChar)` | Locates and caches HumanoidRootPart of target character. |
| [93](file:///Users/jsph/cowhub/luascripts/trick_or_treat.lua#L93) | `resolveHumanoid(targetChar)` | Locates and caches Humanoid instance of character. |
| [100](file:///Users/jsph/cowhub/luascripts/trick_or_treat.lua#L100) | `resolveCharacter()` | Finds current player character model reliably. |
| [108](file:///Users/jsph/cowhub/luascripts/trick_or_treat.lua#L108) | `getRootPos(r)` | Returns Vector3 position of root part with zero extra allocations. |
| [114](file:///Users/jsph/cowhub/luascripts/trick_or_treat.lua#L114) | `getRootCFrame(r)` | Returns CFrame of root part safely. |
| [120](file:///Users/jsph/cowhub/luascripts/trick_or_treat.lua#L120) | `setRootCFrame(cf)` | Safely teleports character root part and clears velocities. |
| [127](file:///Users/jsph/cowhub/luascripts/trick_or_treat.lua#L127) | `cacheCharParts(c)` | Caches character parts and collision properties. |
| [214](file:///Users/jsph/cowhub/luascripts/trick_or_treat.lua#L214) | `stopCharacterVelocity()` | Zeros AssemblyLinearVelocity and AssemblyAngularVelocity on all character parts. |
| [231](file:///Users/jsph/cowhub/luascripts/trick_or_treat.lua#L231) | `safeReturnToSavedPosition(savedCF)` | Safely returns character to pre-farming CFrame upon completion. |
| [281](file:///Users/jsph/cowhub/luascripts/trick_or_treat.lua#L281) | `trickOrTreat.getTelemetry()` | Collects runtime metrics (total cycles, knocks, rewards, rate). |
| [312](file:///Users/jsph/cowhub/luascripts/trick_or_treat.lua#L312) | `trickOrTreat.detectCooldown()` | Scans workspace signs/billboards for active trick-or-treat cooldown. |
| [393](file:///Users/jsph/cowhub/luascripts/trick_or_treat.lua#L393) | `trickOrTreat.findHouse(houseName)` | Finds specific farmer house model in workspace by name. |
| [413](file:///Users/jsph/cowhub/luascripts/trick_or_treat.lua#L413) | `trickOrTreat.getHousesFolder()` | Finds folder holding trick-or-treat farmer houses. |
| [444](file:///Users/jsph/cowhub/luascripts/trick_or_treat.lua#L444) | `trickOrTreat.getHouseList()` | Collects all eligible farmer house models for the run. |
| [448](file:///Users/jsph/cowhub/luascripts/trick_or_treat.lua#L448) | `addCandidate(obj)` | Adds valid house model candidate to candidate list. |
| [504](file:///Users/jsph/cowhub/luascripts/trick_or_treat.lua#L504) | `resolveHousePart(obj)` | Locates reference primary part of house model. |
| [513](file:///Users/jsph/cowhub/luascripts/trick_or_treat.lua#L513) | `trickOrTreat.getDoorPart(houseModel)` | Finds front door / prompt part of house. |
| [524](file:///Users/jsph/cowhub/luascripts/trick_or_treat.lua#L524) | `trickOrTreat.getInsidePart(houseModel)` | Locates inside reference part for house approach. |
| [545](file:///Users/jsph/cowhub/luascripts/trick_or_treat.lua#L545) | `trickOrTreat.setHouseCollision(houseModel, canCollide)` | Toggles collision on house walls to enable walk-through. |
| [558](file:///Users/jsph/cowhub/luascripts/trick_or_treat.lua#L558) | `trickOrTreat.fireDoorPrompt(houseTarget)` | Triggers proximity prompt on house door natively. |
| [659](file:///Users/jsph/cowhub/luascripts/trick_or_treat.lua#L659) | `trickOrTreat.getTargetCFrame(houseTarget)` | Computes waypoint navigation CFrame at house door. |
| [838](file:///Users/jsph/cowhub/luascripts/trick_or_treat.lua#L838) | `trickOrTreat.getRemote()` | Finds trick-or-treat client remote event. |
| [855](file:///Users/jsph/cowhub/luascripts/trick_or_treat.lua#L855) | `trickOrTreat.initClientListener()` | Hooks client event for trick-or-treat notifications. |
| [895](file:///Users/jsph/cowhub/luascripts/trick_or_treat.lua#L895) | `isGuiObjectTrulyVisible(obj)` | Validates if GUI element is strictly visible (hierarchy, size, transparency). |
| [933](file:///Users/jsph/cowhub/luascripts/trick_or_treat.lua#L933) | `isRewardDismissButton(desc)` | Determines if button text/name matches reward modal dismissals (done, claim, ok). |
| [968](file:///Users/jsph/cowhub/luascripts/trick_or_treat.lua#L968) | `activateGuiButton(desc, vi)` | Simulates native click / VirtualInputManager press on GUI button. |
| [1000](file:///Users/jsph/cowhub/luascripts/trick_or_treat.lua#L1000) | `trickOrTreat.dismissRewardGui(force)` | Closes candy/reward popups without clicking equip buttons. |
| [1116](file:///Users/jsph/cowhub/luascripts/trick_or_treat.lua#L1116) | `trickOrTreat.pollRewardGuiUntilDismissed(timeoutSecs, force)` | Polls reward UI until fully dismissed or timed out. |
| [1135](file:///Users/jsph/cowhub/luascripts/trick_or_treat.lua#L1135) | `trickOrTreat.updateStatusUI()` | Updates live Rayfield status and telemetry text cards. |
| [1230](file:///Users/jsph/cowhub/luascripts/trick_or_treat.lua#L1230) | `trickOrTreat.visitHouse(houseTarget, i, totalHouses)` | Navigates to single house, approaches door, triggers prompt, handles rewards. |
| [1374](file:///Users/jsph/cowhub/luascripts/trick_or_treat.lua#L1374) | `trickOrTreat.runCycle()` | Executes complete neighborhood trick-or-treating cycle. |
| [1622](file:///Users/jsph/cowhub/luascripts/trick_or_treat.lua#L1622) | `trickOrTreat.startLoop()` | Starts automated continuous loop with cooldown timers. |
| [1666](file:///Users/jsph/cowhub/luascripts/trick_or_treat.lua#L1666) | `trickOrTreat.toggle(Value)` | Enables or disables Trick or Treat autofarm. |

---

## Voyage Telemetry Logger (`voyage_telemetry.lua`)

**Path**: [`luascripts/voyage_telemetry.lua`](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua)

Fjord rafting telemetry logger recording high-frequency spatial physics, sensor observations, and channel geometry.

**Total Functions**: `40`

| Line | Function Signature | Description |
| :--- | :--- | :--- |
| [94](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua#L94) | `jsonString(text)` | Escapes text for JSON output format. |
| [99](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua#L99) | `round3(n)` | Rounds float to 3 decimal places. |
| [146](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua#L146) | `cleanText(value)` | Strips whitespace and newlines from telemetry text values. |
| [154](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua#L154) | `writeLine(line)` | Appends formatted string to log buffer. |
| [160](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua#L160) | `flush(force)` | Writes buffered log data to file on disk. |
| [177](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua#L177) | `logEvent(name, data, force)` | Logs discrete event entry with timestamp and properties. |
| [182](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua#L182) | `logError(where, message)` | Logs handled error with callsite location. |
| [190](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua#L190) | `guarded(where, fn, ...)` | Executes function wrapped in pcall with error logging. |
| [195](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua#L195) | `connect(signal, fn)` | Connects signal with managed tracking for cleanup. |
| [206](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua#L206) | `channelInfo(x, z)` | Determines channel reach and index for coordinates. |
| [224](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua#L224) | `placeInfo(position)` | Resolves zone name and reach location. |
| [233](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua#L233) | `weatherInfo(position)` | Extracts current rain, fog, and storm attributes. |
| [257](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua#L257) | `findDeck()` | Locates player raft deck model in workspace. |
| [300](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua#L300) | `castRays(deck)` | Casts multi-point whiskers from deck to detect obstacles. |
| [324](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua#L324) | `characterInfo(deck)` | Extracts player position, health, and seat status on raft. |
| [359](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua#L359) | `damagedStations(snap)` | Checks damage state across all raft stations. |
| [369](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua#L369) | `headingOf(vector)` | Computes compass heading angle from direction vector. |
| [373](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua#L373) | `takeSample(now, dt)` | Captures comprehensive telemetry physics/steering sample. |
| [470](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua#L470) | `outputPath(name)` | Generates file path for output session log. |
| [475](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua#L475) | `surveyPath()` | Returns path for geometry survey JSON cache. |
| [479](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua#L479) | `loadSurvey()` | Loads cached cliff facade and cutaway survey data. |
| [502](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua#L502) | `partRecord(part)` | Extracts spatial bounding box record for geometry part. |
| [510](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua#L510) | `partKey(part)` | Generates unique identifier string for surveyed part. |
| [541](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua#L541) | `surveyFacades(fjord)` | Scans and records geometric cliff faces along river. |
| [563](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua#L563) | `surveyCutaways(fjord)` | Surveys cutaways and obstacle bounds along river. |
| [596](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua#L596) | `saveSurvey(force)` | Saves river geometry survey data to disk file. |
| [612](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua#L612) | `stormAttributes()` | Extracts active storm parameters from lighting/replicated storage. |
| [621](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua#L621) | `startSession(id)` | Initializes telemetry session file and begins logging. |
| [653](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua#L653) | `endSession(reason)` | Finalizes telemetry session and closes log file. |
| [677](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua#L677) | `observeSnapshot(snap)` | Processes server-broadcast raft position snapshot. |
| [738](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua#L738) | `dockDetails(snap)` | Parses dock station information from snapshot. |
| [752](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua#L752) | `onSnapshot(snap)` | Event listener for rafting snapshot network packets. |
| [772](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua#L772) | `onClientEvent(name, payload)` | Dispatcher for incoming client network events. |
| [803](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua#L803) | `watchStormWarnings(folder)` | Monitors workspace folder for incoming storm telegraphs. |
| [820](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua#L820) | `pollChest()` | Checks for reward chest presence in clearings. |
| [842](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua#L842) | `installOutgoingHook()` | Hooks namecall to log outgoing network requests. |
| [855](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua#L855) | `handler(self, ...)` | Namecall proxy hook handler function. |
| [870](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua#L870) | `drainOutgoing()` | Flushes captured outgoing network packets. |
| [890](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua#L890) | `createLabel()` | Creates on-screen HUD telemetry text label. |
| [914](file:///Users/jsph/cowhub/luascripts/voyage_telemetry.lua#L914) | `updateLabel()` | Refreshes on-screen HUD text with current voyage metrics. |

---

## Skin Hunter & Sniper (`skinhunter.lua`)

**Path**: [`luascripts/skinhunter.lua`](file:///Users/jsph/cowhub/luascripts/skinhunter.lua)

Auction sniper and server-hopper for rare animal and Halloween event skins with Discord webhook alerts.

**Total Functions**: `24`

| Line | Function Signature | Description |
| :--- | :--- | :--- |
| [43](file:///Users/jsph/cowhub/luascripts/skinhunter.lua#L43) | `log(msg)` | Prints formatted console log message. |
| [47](file:///Users/jsph/cowhub/luascripts/skinhunter.lua#L47) | `countKeys(tbl)` | Counts entries in dictionary table. |
| [60](file:///Users/jsph/cowhub/luascripts/skinhunter.lua#L60) | `destroyAllRayfieldGuis()` | Cleans up existing Rayfield UI instances from CoreGui. |
| [140](file:///Users/jsph/cowhub/luascripts/skinhunter.lua#L140) | `queueReload()` | Queues script reload on server hop. |
| [198](file:///Users/jsph/cowhub/luascripts/skinhunter.lua#L198) | `getTargetSkinList()` | Returns configured table of target mob skins. |
| [202](file:///Users/jsph/cowhub/luascripts/skinhunter.lua#L202) | `isTargetSkin(skinId)` | Checks if skin ID matches target list. |
| [207](file:///Users/jsph/cowhub/luascripts/skinhunter.lua#L207) | `areTargetSkinsEqual(listA, listB)` | Compares two skin configuration tables for equality. |
| [218](file:///Users/jsph/cowhub/luascripts/skinhunter.lua#L218) | `getTargetSkinsDisplayString(maxItems)` | Formats skin list into human-readable string. |
| [233](file:///Users/jsph/cowhub/luascripts/skinhunter.lua#L233) | `setTargetSkins(newList, shouldResetQueue)` | Updates configured target skins table. |
| [274](file:///Users/jsph/cowhub/luascripts/skinhunter.lua#L274) | `loadConfig()` | Restores all toggle and slider states from local config file. |
| [331](file:///Users/jsph/cowhub/luascripts/skinhunter.lua#L331) | `loadState()` | Loads persistent sniper state from disk file. |
| [373](file:///Users/jsph/cowhub/luascripts/skinhunter.lua#L373) | `prepareStorage()` | Creates cowhub/skinhunter/ and migrates legacy root state/config files. |
| [410](file:///Users/jsph/cowhub/luascripts/skinhunter.lua#L410) | `getCosmeticConfig()` | Requires and caches the game's CosmeticConfig module. |
| [421](file:///Users/jsph/cowhub/luascripts/skinhunter.lua#L421) | `getSkinRarity(skinId)` | Returns a skin's rarity from the catalogue or CosmeticConfig. |
| [432](file:///Users/jsph/cowhub/luascripts/skinhunter.lua#L432) | `getAuctionSkins()` | Builds the auction coat catalogue live from CosmeticConfig.Definitions, grouped by rarity and AuctionStatus. |
| [553](file:///Users/jsph/cowhub/luascripts/skinhunter.lua#L553) | `sendWebhook(title, description, color, fields)` | Sends Discord webhook notification for found skins. |
| [579](file:///Users/jsph/cowhub/luascripts/skinhunter.lua#L579) | `formatNumber(n)` | Formats integers with comma separators for currency displays. |
| [630](file:///Users/jsph/cowhub/luascripts/skinhunter.lua#L630) | `getAuctionData()` | Fetches raw auction house lot data from server. |
| [675](file:///Users/jsph/cowhub/luascripts/skinhunter.lua#L675) | `isServerLot(lot, lotName)` | Validates if lot belongs to current game server. |
| [693](file:///Users/jsph/cowhub/luascripts/skinhunter.lua#L693) | `getAuctionRemainingTime(skinAuction)` | Extracts remaining time on skin auction lot. |
| [715](file:///Users/jsph/cowhub/luascripts/skinhunter.lua#L715) | `formatRemainingTime(seconds)` | Formats remaining seconds into readable time string. |
| [722](file:///Users/jsph/cowhub/luascripts/skinhunter.lua#L722) | `checkForTargetSkin()` | Scans auction house for desired target skins. |
| [956](file:///Users/jsph/cowhub/luascripts/skinhunter.lua#L956) | `hopToServer(target)` | Teleports client to target server via TeleportService. |
| [1050](file:///Users/jsph/cowhub/luascripts/skinhunter.lua#L1050) | `waitForAuctionChange()` | Yields until auction house lot rotation occurs. |
| [1107](file:///Users/jsph/cowhub/luascripts/skinhunter.lua#L1107) | `checkServerLotUpdate()` | Checks if server lot attributes updated. |
| [1521](file:///Users/jsph/cowhub/luascripts/skinhunter.lua#L1521) | `rarityOrder(preferred, byRarity)` | Preferred rarity order plus any unlisted rarities found in the catalogue. |

---

## Infernal Levers Solver (`infernal_levers.lua`)

**Path**: [`luascripts/infernal_levers.lua`](file:///Users/jsph/cowhub/luascripts/infernal_levers.lua)

Infernal dungeon puzzle automation for finding, navigating to, and pulling all levers with ESP.

**Total Functions**: `19`

| Line | Function Signature | Description |
| :--- | :--- | :--- |
| [117](file:///Users/jsph/cowhub/luascripts/infernal_levers.lua#L117) | `log(msg)` | Prints formatted console log message. |
| [121](file:///Users/jsph/cowhub/luascripts/infernal_levers.lua#L121) | `getRootPart()` | Locates character HumanoidRootPart safely. |
| [127](file:///Users/jsph/cowhub/luascripts/infernal_levers.lua#L127) | `getHumanoid()` | Locates character Humanoid instance safely. |
| [132](file:///Users/jsph/cowhub/luascripts/infernal_levers.lua#L132) | `safeTeleport(cframe, extraWait)` | Teleports character to CFrame and settles physics. |
| [145](file:///Users/jsph/cowhub/luascripts/infernal_levers.lua#L145) | `cleanupCameraAndLocks()` | Restores camera zoom and controls after lever interaction. |
| [175](file:///Users/jsph/cowhub/luascripts/infernal_levers.lua#L175) | `triggerPrompt(prompt)` | Fires ProximityPrompt on lever. |
| [198](file:///Users/jsph/cowhub/luascripts/infernal_levers.lua#L198) | `getLeversFolder()` | Finds workspace folder containing dungeon levers. |
| [207](file:///Users/jsph/cowhub/luascripts/infernal_levers.lua#L207) | `resolveLevers()` | Collects all interactive lever models in dungeon. |
| [251](file:///Users/jsph/cowhub/luascripts/infernal_levers.lua#L251) | `isLeverActive(leverData)` | Checks if lever is already in pulled / activated state. |
| [261](file:///Users/jsph/cowhub/luascripts/infernal_levers.lua#L261) | `simulatePhysicalPull()` | Performs physical character interaction sequence on lever. |
| [339](file:///Users/jsph/cowhub/luascripts/infernal_levers.lua#L339) | `teleportHome()` | Returns character to dungeon safe zone. |
| [345](file:///Users/jsph/cowhub/luascripts/infernal_levers.lua#L345) | `interactSingleLever(leverData)` | Navigates to lever, aligns character, and activates prompt. |
| [376](file:///Users/jsph/cowhub/luascripts/infernal_levers.lua#L376) | `runAllLevers()` | Executes full sequence to solve all dungeon levers. |
| [420](file:///Users/jsph/cowhub/luascripts/infernal_levers.lua#L420) | `stopAutomation()` | Cancels lever automation run. |
| [432](file:///Users/jsph/cowhub/luascripts/infernal_levers.lua#L432) | `clearESP()` | Removes ESP adornments from levers. |
| [439](file:///Users/jsph/cowhub/luascripts/infernal_levers.lua#L439) | `updateESP()` | Renders ESP highlights and state text on dungeon levers. |
| [488](file:///Users/jsph/cowhub/luascripts/infernal_levers.lua#L488) | `buildRayfieldUI()` | Builds Rayfield window for Infernal Levers controller. |
| [661](file:///Users/jsph/cowhub/luascripts/infernal_levers.lua#L661) | `buildFallbackUI()` | Constructs simple fallback ScreenGui if Rayfield fails. |
| [699](file:///Users/jsph/cowhub/luascripts/infernal_levers.lua#L699) | `createBtn(text, yPos, callback)` | Helper to create button on fallback ScreenGui. |

---

## Bird Nest ESP (`bird_nest_esp.lua`)

**Path**: [`luascripts/bird_nest_esp.lua`](file:///Users/jsph/cowhub/luascripts/bird_nest_esp.lua)

Visual ESP tracker highlighting wild bird nests and resident species across the map.

**Total Functions**: `12`

| Line | Function Signature | Description |
| :--- | :--- | :--- |
| [33](file:///Users/jsph/cowhub/luascripts/bird_nest_esp.lua#L33) | `getRootPos()` | Returns Vector3 position of root part with zero extra allocations. |
| [41](file:///Users/jsph/cowhub/luascripts/bird_nest_esp.lua#L41) | `getBirdSpecies(model)` | Extracts bird species identifier from nest model. |
| [56](file:///Users/jsph/cowhub/luascripts/bird_nest_esp.lua#L56) | `parseDisplayName(model)` | Formats clean species display name for billboard. |
| [74](file:///Users/jsph/cowhub/luascripts/bird_nest_esp.lua#L74) | `isTargetResident(child)` | Validates if resident bird matches tracked species. |
| [83](file:///Users/jsph/cowhub/luascripts/bird_nest_esp.lua#L83) | `isModelVisible(model, targetPart)` | Checks if model is rendered and within max view distance. |
| [109](file:///Users/jsph/cowhub/luascripts/bird_nest_esp.lua#L109) | `removeVisual(model)` | Removes ESP Highlight and BillboardGui from nest model. |
| [131](file:///Users/jsph/cowhub/luascripts/bird_nest_esp.lua#L131) | `cleanupAllVisuals()` | Cleans up all active nest ESP visuals in workspace. |
| [138](file:///Users/jsph/cowhub/luascripts/bird_nest_esp.lua#L138) | `attach(trackedResident)` | Creates Highlight and BillboardGui for newly spawned nest. |
| [215](file:///Users/jsph/cowhub/luascripts/bird_nest_esp.lua#L215) | `hookFolder(folder)` | Hooks ChildAdded/ChildRemoved on bird nests folder. |
| [247](file:///Users/jsph/cowhub/luascripts/bird_nest_esp.lua#L247) | `initWatcher()` | Initializes folder observers and streaming listeners. |
| [275](file:///Users/jsph/cowhub/luascripts/bird_nest_esp.lua#L275) | `startLoop()` | Runs distance sorting and visual update loop. |
| [339](file:///Users/jsph/cowhub/luascripts/bird_nest_esp.lua#L339) | `nestESP.destroy()` | Full cleanup of bird nest ESP script and listeners. |

---

## Hanging Honey Hive ESP (`hanging_honey_hive_esp.lua`)

**Path**: [`luascripts/hanging_honey_hive_esp.lua`](file:///Users/jsph/cowhub/luascripts/hanging_honey_hive_esp.lua)

Visual ESP tracker highlighting harvestable hanging bee hives with distance indicators.

**Total Functions**: `10`

| Line | Function Signature | Description |
| :--- | :--- | :--- |
| [33](file:///Users/jsph/cowhub/luascripts/hanging_honey_hive_esp.lua#L33) | `getRootPos()` | Returns Vector3 position of root part with zero extra allocations. |
| [41](file:///Users/jsph/cowhub/luascripts/hanging_honey_hive_esp.lua#L41) | `isHiveModel(child)` | Identifies if workspace model is a harvestable honey hive. |
| [56](file:///Users/jsph/cowhub/luascripts/hanging_honey_hive_esp.lua#L56) | `isModelVisible(model, targetPart)` | Checks if model is rendered and within max view distance. |
| [82](file:///Users/jsph/cowhub/luascripts/hanging_honey_hive_esp.lua#L82) | `removeVisual(model)` | Removes ESP Highlight and BillboardGui from nest model. |
| [98](file:///Users/jsph/cowhub/luascripts/hanging_honey_hive_esp.lua#L98) | `cleanupAllVisuals()` | Cleans up all active nest ESP visuals in workspace. |
| [105](file:///Users/jsph/cowhub/luascripts/hanging_honey_hive_esp.lua#L105) | `attach(trackedHive)` | Creates Highlight and BillboardGui for newly spawned nest. |
| [163](file:///Users/jsph/cowhub/luascripts/hanging_honey_hive_esp.lua#L163) | `hookFolder(folder)` | Hooks ChildAdded/ChildRemoved on bird nests folder. |
| [195](file:///Users/jsph/cowhub/luascripts/hanging_honey_hive_esp.lua#L195) | `initWatcher()` | Initializes folder observers and streaming listeners. |
| [223](file:///Users/jsph/cowhub/luascripts/hanging_honey_hive_esp.lua#L223) | `startLoop()` | Runs distance sorting and visual update loop. |
| [281](file:///Users/jsph/cowhub/luascripts/hanging_honey_hive_esp.lua#L281) | `hiveESP.destroy()` | Full cleanup of honey hive ESP script and listeners. |

---

## Field Raid Probe (`fieldraid_probe.lua`)

**Path**: [`luascripts/fieldraid_probe.lua`](file:///Users/jsph/cowhub/luascripts/fieldraid_probe.lua)

One-shot dump of raid geometry, live raid targets, player raid/smith attributes and the anvil site to `cowhub/probes/`.

**Total Functions**: `7`

| Line | Function Signature | Description |
| :--- | :--- | :--- |
| [19](file:///Users/jsph/cowhub/luascripts/fieldraid_probe.lua#L19) | `add(line)` | Appends a line to the report. |
| [23](file:///Users/jsph/cowhub/luascripts/fieldraid_probe.lua#L23) | `fmtVec(v)` | Formats a Vector3. |
| [28](file:///Users/jsph/cowhub/luascripts/fieldraid_probe.lua#L28) | `fmtAttrs(inst)` | Sorted attribute summary of an instance. |
| [41](file:///Users/jsph/cowhub/luascripts/fieldraid_probe.lua#L41) | `instPos(inst)` | Position of a part or model pivot. |
| [50](file:///Users/jsph/cowhub/luascripts/fieldraid_probe.lua#L50) | `rootPos()` | Local HumanoidRootPart position. |
| [56](file:///Users/jsph/cowhub/luascripts/fieldraid_probe.lua#L56) | `promptLine(p, depth)` | Report line for a ProximityPrompt. |
| [64](file:///Users/jsph/cowhub/luascripts/fieldraid_probe.lua#L64) | `tree(inst, depth, maxDepth)` | Recursive instance tree dump with prompts. |

---

## Mill Quests Automator (`mill_quests.lua`)

**Path**: [`luascripts/mill_quests.lua`](file:///Users/jsph/cowhub/luascripts/mill_quests.lua)

Standalone automator for all 3 North River Field Raid Mill Challenges (`WindmillAtDusk` coat).

**Total Functions**: `54`

| Line | Function Signature | Description |
| :--- | :--- | :--- |
| [155](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L155) | `getChar()` | Returns current character, HumanoidRootPart, and Humanoid. |
| [162](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L162) | `setRootCFrame(cf, targetRoot)` | Teleports root part or model pivot safely. |
| [171](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L171) | `mq.fireRaid(...)` | Fires `FieldRaidRequest` remote safely. |
| [181](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L181) | `mq.loadMods()` | Lazy-requires `FieldRaidCombat` and `FieldRaidEnemies` shared modules. |
| [189](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L189) | `mq.isDone(idx)` | Checks whether challenge bit `idx` (1..3) is set in `challengesMask`. |
| [193](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L193) | `mq.c1Complete()` | Returns true when ripe wheat has been bitten in Fields 3, 4, and 5. |
| [197](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L197) | `mq.c2Complete()` | Returns true when 3 clean ripe bites in Field 8 have been recorded. |
| [201](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L201) | `mq.c3Complete()` | Returns true when Challenge 3 is saved in server Ledger bitmask. |
| [205](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L205) | `mq.activeGoal()` | Resolves next target challenge (1, 2, 3, or nil) based on `mq.mode` and progress. |
| [217](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L217) | `mq.resetRunTrackers()` | Clears per-run challenge, hazard, bell, and exit state. |
| [243](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L243) | `mq.setStatus(text)` | Updates `mq.status` and the compact UI status label. |
| [251](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L251) | `mq.refreshUI()` | Syncs UI buttons, challenge checkboxes, and current field/hearts display. |
| [295](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L295) | `mq.syncLedger()` | Reads the challenge mask from `GetSnapshot` → `Profile.FieldRaids.Challenges` (async). |
| [315](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L315) | `mq.bandZ(level)` | Computes nearZ and farZ world bounds for Field `level` using `FieldRaidLayout.Band`. |
| [326](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L326) | `mq.levelAtZ(z)` | Field level whose band contains a Z (bell → field). |
| [334](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L334) | `mq.sweepBounds()` | Returns clamped lateral X bounds across the planting field. |
| [345](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L345) | `mq.arena()` | Resolves the active `PrivateFieldRaids` or run geometry folder. |
| [363](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L363) | `mq.cellPoint(part, pos)` | Clamps `pos` onto `part`'s oriented bounding box for accurate reach checks. |
| [370](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L370) | `mq.mobAlive(part)` | Checks if a raid mob part still exists and has positive Health. |
| [374](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L374) | `mq.scan(now, force)` | Scans `NorthRiverRaidView` for live `RaidMob` and available `RaidFood` parts. |
| [396](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L396) | `mq.findOgre()` | Locates live `FieldOgre` model or boss position in Field 10. |
| [419](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L419) | `mq.findWheat(rootPos, now, ripeOnly, minZ, maxZ)` | Selects highest-priority wheat cell filtered by ripeness and Z band. |
| [451](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L451) | `mq.nearestMob(rootPos)` | Finds closest living raid mob to `rootPos`. |
| [463](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L463) | `mq.getInterval(node)` | Computes server-aligned chew cooldown interval plus adaptive margin. |
| [472](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L472) | `mq.ensureGraze()` | Sends `GrazeStart` once per active raid run. |
| [480](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L480) | `mq.face(root, pos)` | Rotates root horizontally toward target position `pos`. |
| [489](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L489) | `mq.sendChomp(nodeId, node, now, root)` | Fires `ChompRequest` with serial tracking and ripe/level metadata. |
| [528](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L528) | `mq.biteNearby(now, root, rootPos)` | Bites in-range ripe wheat, raid mobs, or regular wheat on the move. |
| [548](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L548) | `mq.addHazard(msg)` | Parses enemy telegraphs, tracks FieldOgre `HarvestStomp` for C3, and schedules blink-dodges. |
| [608](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L608) | `mq.dropHazards(id)` | Removes active hazards belonging to canceled or defeated enemy `id`. |
| [633](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L633) | `mq.danger(pos, serverNow, horizon)` | Evaluates `FieldRaidCombat.Contains` against active hazards at `pos`. |
| [657](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L657) | `mq.spotClear(char, from, spot)` | Raycasts wall/fence clearance and valid ground under candidate dodge `spot`. |
| [667](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L667) | `mq.allowedSpot(spot, rootPos, holdLevel)` | Enforces field X bounds and target Z-band clamping for dodge spots. |
| [681](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L681) | `mq.jumpSilk(humanoid, pos, serverNow)` | Jumps a SilkTripline web about to catch the cow (game hint: jump the silk). |
| [695](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L695) | `mq.blinkDodge(holdLevel)` | Micro-teleports out of imminent telegraph footprints using radial clearance scoring. |
| [732](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L732) | `mq.jink(shooterPos)` | Sidesteps perpendicular to an archer/thrower just before release, inside the held field. |
| [765](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L765) | `mq.dodgeStep(now, rootPos, humanoid, holdLevel)` | Combines blink-dodge and `Humanoid:MoveTo` evasion from active telegraphs. |
| [807](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L807) | `mq.setSprint(on, now)` | Toggles raid sprint via `SprintRequest` with rate limiting. |
| [814](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L814) | `mq.walkTo(target, now, humanoid, root)` | Pathfinding-assisted movement with stuck detection and perpendicular unstick nudges. |
| [892](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L892) | `mq.stopWalk()` | Clears active path and halts humanoid movement. |
| [901](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L901) | `mq.prompts(now)` | Caches `OpenHarvestChest`, `GateExit`, and `RiverExit` ProximityPrompts in arena. |
| [921](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L921) | `mq.promptPos(prompt)` | Resolves world position of a ProximityPrompt's parent part, attachment, or model. |
| [929](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L929) | `mq.firePrompt(prompt)` | Triggers a ProximityPrompt safely via `fireproximityprompt`. |
| [936](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L936) | `mq.tryChest(now, rootPos, humanoid, root)` | Walks to and opens nearby or healing harvest chests when hurt or adjacent. |
| [963](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L963) | `mq.exitSpot(via)` | Resolves `RiverExit` or `GateExit` prompt and world position fallback. |
| [972](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L972) | `mq.bank(now, rootPos, humanoid, root)` | Navigates to chosen raid exit and fires its prompt to bank run rewards. |
| [1000](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L1000) | `mq.meadow(now, rootPos, humanoid)` | Collects owned Harvest Meadow gold chest then interacts with `HomePrompt`. |
| [1053](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L1053) | `mq.startRun(now, rootPos, humanoid, root)` | Walks to raid camp sign-up and enters a Solo raid when outside. |
| [1096](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L1096) | `mq.huntRipeInField(now, rootPos, humanoid, root, targetLevel, statusPrefix)` | Holds inside `targetLevel` and chases `RaidRipe` wheat or announced `Bell` patches. |
| [1206](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L1206) | `mq.runChallenge3(now, rootPos, humanoid, root)` | Baits `FieldOgre` stomp in F10, confirms unhit dodge >16 studs, and exits via `RiverExit`. |
| [1260](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L1260) | `mq.tick(now)` | Main 10Hz state machine orchestrating camp start, raid progression, dodge, and exits. |
| [1550](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L1550) | `mq.buildUI()` | Builds compact draggable `CowMillQuestsUI` status and control panel. |
| [1690](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L1690) | `mq.setRunning(on)` | Starts/stops automation and pauses conflicting `_G.CowHubFieldRaid.auto`. |
| [1713](file:///Users/jsph/cowhub/luascripts/mill_quests.lua#L1713) | `mq.destroy()` | Disconnects listeners, stops movement, removes UI, and clears `_G.CowMillQuests`. |

---

## Field Raid XP Autofarm (`field_raid_xp.lua`)

**Path**: [`luascripts/field_raid_xp.lua`](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua)

Standalone Field Raid Powerup XP autofarm (`Rush & Reset` and `Camp F10` modes) with Field 10 XP/sec target scoring, telegraph blink-dodging, and live XP/hr HUD.

| Line | Function Signature | Description |
| :--- | :--- | :--- |
| [186](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L186) | `getChar()` | Resolves character, HumanoidRootPart, and Humanoid safely. |
| [193](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L193) | `setRootCFrame(cf, targetRoot)` | Teleports root part or pivots model cleanly. |
| [202](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L202) | `xp.fireRaid(...)` | Fires `FieldRaidRequest` remote with auto-resolved reference. |
| [212](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L212) | `xp.loadMods()` | Lazy-requires `FieldRaidCombat`, `FieldRaidEnemies`, and `FieldRaidPowerups`. |
| [221](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L221) | `xp.setStatus(text)` | Updates `xp.status` and the compact UI status label. |
| [229](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L229) | `xp.formatRate()` | Formats active session XP/hour rate string. |
| [239](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L239) | `xp.refreshUI()` | Syncs UI buttons, field/XP readout, session rate, and equipped powerup levels. |
| [288](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L288) | `xp.layoutUI()` | Grows the wrapped powerups label to fit and shifts the stats, status and buttons below it. |
| [305](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L305) | `xp.syncPowerups()` | Reads `Profile.FieldRaids.Powerups` from `GetSnapshot` and updates baseline/session XP. |
| [334](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L334) | `xp.resetRunTrackers()` | Clears per-run XP estimates, F10 progress, hazards, and exit state. |
| [355](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L355) | `xp.addGain(amt)` | Adds estimated action XP and logs it against the F10 farm clock. |
| [363](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L363) | `xp.recentRate()` | XP/s over the last `RATE_WINDOW` seconds of active F10 farming; prunes old log entries. |
| [379](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L379) | `xp.marginalExit(now, rootPos)` | Marginal Rush exit: leave when recent F10 XP/s < whole-run XP/s incl. exit bonus + exit time. |
| [388](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L388) | `xp.bandZ(level)` | Computes nearZ and farZ world bounds for Field `level` using `FieldRaidLayout.Band`. |
| [399](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L399) | `xp.levelAtZ(z)` | Returns the field level whose band contains world `z`. |
| [407](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L407) | `xp.sweepBounds()` | Returns clamped lateral X bounds across the planting field. |
| [416](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L416) | `xp.arena()` | Resolves the active `PrivateFieldRaids` or run geometry folder. |
| [434](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L434) | `xp.cellPoint(part, pos)` | Clamps `pos` onto `part`'s oriented bounding box for accurate reach checks. |
| [441](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L441) | `xp.mobAlive(part)` | Checks if a raid mob part still exists and has positive Health. |
| [445](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L445) | `xp.speciesOf(part)` | Returns species/model name of a raid food or mob part. |
| [450](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L450) | `xp.isSecondaryFood(part)` | Identifies high-XP secondary foods (`GoldenApple`, `GoldMushroom`, etc.). |
| [457](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L457) | `xp.scan(now, force)` | Scans `NorthRiverRaidView` for live `RaidMob` and available `RaidFood` parts. |
| [482](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L482) | `xp.getInterval(node)` | Computes server-aligned chew cooldown interval plus adaptive margin. |
| [491](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L491) | `xp.ensureGraze()` | Sends `GrazeStart` once per active raid run. |
| [499](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L499) | `xp.face(root, pos)` | Rotates root horizontally toward target position `pos`. |
| [508](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L508) | `xp.sendChomp(nodeId, node, now, root)` | Fires `ChompRequest` with serial tracking and species/secondary metadata. |
| [560](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L560) | `xp.biteNearby(now, root, rootPos)` | Bites in-range secondary foods, highest XP/HP mobs, or wheat on the move. |
| [610](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L610) | `xp.addHazard(msg)` | Parses enemy telegraphs and schedules blink-dodges or projectile jinks. |
| [656](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L656) | `xp.dropHazards(id)` | Removes active hazards belonging to canceled or defeated enemy `id`. |
| [669](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L669) | `segDist(p, a, b)` | Computes flat XZ distance from point `p` to segment `a-b`. |
| [678](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L678) | `xp.danger(pos, serverNow, horizon)` | Evaluates `FieldRaidCombat.Contains` against active hazards at `pos`. |
| [700](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L700) | `xp.spotClear(char, from, spot)` | Raycasts wall/fence clearance and valid ground under candidate dodge `spot`. |
| [710](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L710) | `xp.allowedSpot(spot, rootPos, holdF10)` | Enforces field X bounds and Field 10 Z-band clamping for dodge spots. |
| [723](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L723) | `xp.jumpSilk(humanoid, pos, serverNow)` | Jumps a SilkTripline web about to catch the cow. |
| [737](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L737) | `xp.blinkDodge(holdF10)` | Micro-teleports out of imminent telegraph footprints using radial clearance scoring. |
| [773](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L773) | `xp.jink(shooterPos)` | Sidesteps perpendicular to an archer/thrower right before projectile release. |
| [804](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L804) | `xp.dodgeStep(now, rootPos, humanoid, holdF10)` | Combines blink-dodge and `Humanoid:MoveTo` evasion from active telegraphs. |
| [851](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L851) | `xp.setSprint(on, now)` | Toggles raid sprint via `SprintRequest` with rate limiting. |
| [858](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L858) | `xp.walkTo(target, now, humanoid, root)` | Pathfinding-assisted movement with stuck detection and perpendicular unstick nudges. |
| [931](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L931) | `xp.stopWalk()` | Clears active path and halts humanoid movement. |
| [940](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L940) | `xp.prompts(now)` | Caches `OpenHarvestChest`, `GateExit`, and `RiverExit` ProximityPrompts in arena. |
| [960](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L960) | `xp.promptPos(prompt)` | Resolves world position of a ProximityPrompt's parent part, attachment, or model. |
| [968](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L968) | `xp.firePrompt(prompt)` | Triggers a ProximityPrompt safely via `fireproximityprompt`. |
| [975](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L975) | `xp.tryChest(now, rootPos, humanoid, root)` | Walks to and opens healing harvest chests when hearts are low. |
| [1011](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L1011) | `xp.exitSpot(via)` | Resolves `RiverExit` or `GateExit` prompt and world position fallback. |
| [1020](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L1020) | `xp.bank(now, rootPos, humanoid, root)` | Navigates to chosen raid exit and fires its prompt to bank run XP/rewards. |
| [1049](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L1049) | `xp.meadow(now, rootPos, humanoid)` | Collects owned Harvest Meadow gold chest then interacts with `HomePrompt`. |
| [1112](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L1112) | `xp.startRun(now, rootPos, humanoid, root)` | Walks to raid camp sign-up and enters a Solo raid when outside. |
| [1165](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L1165) | `xp.pickF10Target(rootPos, now, nearZ, farZ, allowFarmers)` | Scores Field 10 secondary foods, enemies, and wheat by estimated XP/sec. |
| [1240](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L1240) | `xp.ogreBlocking(ogrePart)` | True while the Field Ogre is alive (in view or per `BossHealth`) and still losing HP; gives up after `OGRE_GIVEUP` s. |
| [1250](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L1250) | `xp.farmF10(now, rootPos, humanoid, root)` | Executes `Rush & Reset` clear-and-exit or continuous `Camp F10` farming inside Field 10. |
| [1343](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L1343) | `xp.tick(now)` | Main 10Hz state machine orchestrating camp start, blitz to F10, farming, dodging, and exits. |
| [1561](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L1561) | `xp.buildUI()` | Builds compact draggable `CowFieldRaidXPUI` HUD and controls. |
| [1723](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L1723) | `xp.setRunning(on)` | Starts/stops automation and pauses conflicting `_G.CowHubFieldRaid.auto` and `_G.CowMillQuests`. |
| [1747](file:///Users/jsph/cowhub/luascripts/field_raid_xp.lua#L1747) | `xp.destroy()` | Disconnects listeners, stops movement, removes UI, and clears `_G.CowFieldRaidXP`. |

---
