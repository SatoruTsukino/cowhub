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

