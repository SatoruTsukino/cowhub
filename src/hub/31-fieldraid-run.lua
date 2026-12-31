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

