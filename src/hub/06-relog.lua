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

