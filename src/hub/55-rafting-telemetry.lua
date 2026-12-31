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

