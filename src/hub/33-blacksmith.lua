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

