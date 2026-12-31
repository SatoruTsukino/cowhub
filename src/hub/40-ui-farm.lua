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


