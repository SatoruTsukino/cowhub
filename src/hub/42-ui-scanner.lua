-- ==========================
-- UI SETUP: Scanner Tab
-- ==========================
do
    local ScannerTab = tabs.Auction

    ScannerTab:CreateSection({ Name = "Auction House: Discord Webhook" })

    ScannerTab:CreateInput({
        Name = "Discord Webhook URL",
        Placeholder = WEBHOOK_URL ~= "" and "Saved webhook loaded! Paste to overwrite." or "Paste your Webhook URL here",
        RemoveTextAfterFocusLost = false,
        Flag = "Input_DiscordWebhook",
        Callback = function(Text)
            if Text:match("discord%.com/api/webhooks") then
                WEBHOOK_URL = Text
                saveWebhook(Text)
                Window:Notify({ Title = "Webhook Saved", Content = "Your Webhook URL has been saved locally.", Duration = 3 })
            else
                Window:Notify({ Title = "Invalid URL", Content = "Please enter a valid Discord webhook URL.", Duration = 3 })
            end
        end,
    })

    ScannerTab:CreateToggle({
        Name = "Enable Discord Webhook",
        CurrentValue = true,
        Flag = "ScannerToggle",
        Callback = function(Value)
            auction.scannerRunning = Value

            if auction.scannerRunning then
                if not httpRequest then
                    Window:Notify({ Title = "Unsupported", Content = "Your executor does not support HTTP requests.", Duration = 4 })
                    auction.scannerRunning = false
                    return
                elseif WEBHOOK_URL == "" then
                    Window:Notify({ Title = "No Webhook", Content = "Please enter a valid Discord Webhook URL first.", Duration = 4 })
                    auction.scannerRunning = false
                    return
                end

                for _, lotName in ipairs(auction.lotNames) do
                    local lot = skinAuction:FindFirstChild(lotName)
                    if lot then
                        local conn = hub.track(lot:GetAttributeChangedSignal("SkinId"):Connect(function()
                            task.wait(1)
                            if auction.scannerRunning then auction.debouncedCheckLots() end
                        end))
                        table.insert(auction.connections, conn)
                    end
                end

                auction.debouncedCheckLots()
            else
                for _, conn in ipairs(auction.connections) do conn:Disconnect() end
                table.clear(auction.connections)
            end
        end,
    })


    -- Counts down against server time, as the game's SkinAuctionController does
    function auction.formatRemainingTime(endsAt)
        if not endsAt or type(endsAt) ~= "number" then return "N/A" end
        local remaining = math.max(0, math.floor(endsAt - workspace:GetServerTimeNow()))
        if remaining <= 0 then
            return "Ended / Rotating"
        end
        return string.format("%dm %02ds", math.floor(remaining / 60), remaining % 60)
    end


    local function ownedMark(owned)
        if owned == true then return "✅" elseif owned == false then return "❌" end
        return "?"
    end

    function auction.getLotDisplayInfo(lotName)
        local info, why = auction.readLot(lotName)
        if not info then
            if why == "missing" then
                return lotName .. ": [Not Found]", "Lot folder does not exist in ReplicatedStorage."
            end
            return lotName .. ": [Empty / Inactive]", "No skin currently on auction in this lot."
        end

        local leaderStatus
        if not info.LeaderName then
            leaderStatus = "None (No bids yet)"
        elseif info.Leading then
            leaderStatus = "⭐ YOU (" .. tostring(info.LeaderName) .. ") - Leading"
        else
            leaderStatus = "👤 " .. tostring(info.LeaderName) .. " (Outbid)"
        end

        local title = string.format("%s: %s [%s]", lotName, tostring(info.SkinName), tostring(info.Rarity))
        local body = string.format("Current Bid: 🪙 %s | Next Min: 🪙 %s\nLeader: %s\nRound: %s | Ends In: %s\nOwned: %s",
            formatNumber(info.Bid),
            formatNumber(info.MinimumBid),
            leaderStatus,
            tostring(info.Round or "N/A"),
            auction.formatRemainingTime(info.EndsAt),
            ownedMark(info.Owned)
        )

        return title, body
    end

    -- All lots on one live card for the "Live Auction House Display" section
    function auction.getOverviewInfo()
        local lines, active = {}, 0
        for _, lotName in ipairs(auction.lotNames) do
            local info = auction.readLot(lotName)
            if info then
                active += 1
                local leader = info.Leading and "⭐ You" or (info.LeaderName and ("👤 " .. info.LeaderName)) or "—"
                table.insert(lines, string.format("%s: %s [%s] · %s · Min 🪙 %s · %s · %s",
                    lotName, tostring(info.SkinName), tostring(info.Rarity), ownedMark(info.Owned),
                    formatNumber(info.MinimumBid), leader, auction.formatRemainingTime(info.EndsAt)))
            else
                table.insert(lines, lotName .. ": Empty")
            end
        end
        return string.format("Live Auction House · %d active lots", active), table.concat(lines, "\n")
    end

    local function setCard(card, title, body)
        if not card then return end
        pcall(function()
            if card.SetTitle then
                card:SetTitle(title)
                card:Set(body)
            elseif card.Set then
                card:Set({ Title = title, Content = body })
            end
        end)
    end

    function auction.updateLotDisplay(lotName)
        local card = auction.cards[lotName]
        if not card then return end
        setCard(card, auction.getLotDisplayInfo(lotName))
    end

    function auction.updateAllLotDisplays()
        for _, lotName in ipairs(auction.lotNames) do
            auction.updateLotDisplay(lotName)
        end
        setCard(auction.overviewCard, auction.getOverviewInfo())
    end

    ScannerTab:CreateSection({ Name = "Live Auction House Display" })

    do
        local title, body = auction.getOverviewInfo()
        if ScannerTab.CreateText then
            pcall(function() auction.overviewCard = ScannerTab:CreateText({ name = title, text = body }) end)
        end
        if not auction.overviewCard and ScannerTab.CreateParagraph then
            pcall(function() auction.overviewCard = ScannerTab:CreateParagraph({ Title = title, Content = body }) end)
        end
    end

    ScannerTab:CreateSection({ Name = "Auction House Tools" })

    do
        local row = ScannerTab:CreateGroup()
        row:CreateButton({
            Name = "Refresh Auction Display",
            Callback = function()
                auction.updateAllLotDisplays()
                Window:Notify({ Title = "Refreshed", Content = "Auction lot displays updated.", Duration = 2 })
            end,
        })

        -- Single Open Auction House Proximity Prompt Button
        row:CreateButton({
            Name = "Open Auction House",
            Callback = function()
                local prompt = nil
                pcall(function()
                    prompt = workspace.CowWorld.Decorations.SkinAuctionHall.Lot1.Pedestal.CowAuctionBid
                end)

                if not prompt then
                    pcall(function()
                        local pedestal = workspace:FindFirstChild("CowWorld")
                            and workspace.CowWorld:FindFirstChild("Decorations")
                            and workspace.CowWorld.Decorations:FindFirstChild("SkinAuctionHall")
                            and workspace.CowWorld.Decorations.SkinAuctionHall:FindFirstChild("Lot1")
                            and workspace.CowWorld.Decorations.SkinAuctionHall.Lot1:FindFirstChild("Pedestal")
                        if pedestal then
                            prompt = pedestal:FindFirstChild("CowAuctionBid")
                                or pedestal:FindFirstChildWhichIsA("ProximityPrompt", true)
                        end
                    end)
                end

                if not prompt then
                    pcall(function()
                        local hall = workspace:FindFirstChild("CowWorld")
                            and workspace.CowWorld:FindFirstChild("Decorations")
                            and workspace.CowWorld.Decorations:FindFirstChild("SkinAuctionHall")
                        if hall then
                            prompt = hall:FindFirstChild("CowAuctionBid", true)
                                or hall:FindFirstChildWhichIsA("ProximityPrompt", true)
                        end
                    end)
                end

                if not prompt then
                    Window:Notify({ Title = "Error", Content = "Auction House proximity prompt (CowAuctionBid) not found.", Duration = 4 })
                    return
                end

                local fired = false
                if fireproximityprompt then
                    pcall(function()
                        fireproximityprompt(prompt)
                        fired = true
                    end)
                end

                if not fired then
                    pcall(function()
                        prompt:InputHoldBegin()
                        task.wait(prompt.HoldDuration + 0.05)
                        prompt:InputHoldEnd()
                        fired = true
                    end)
                end

                if fired then
                    Window:Notify({ Title = "Prompt Fired", Content = "Auction House prompt opened.", Duration = 3 })
                else
                    Window:Notify({ Title = "Error", Content = "Failed to fire auction prompt.", Duration = 4 })
                end
            end,
        })
    end

    function auction.executeBid(lotName, customAmount, isManual)
        if type(customAmount) == "boolean" and isManual == nil then
            isManual = customAmount
            customAmount = nil
        end

        if not auction.remote then
            auction.remote = cowRemotes:FindFirstChild("SkinAuctionRequest")
            if not auction.remote then
                if isManual then
                    Window:Notify({ Title = "Error", Content = "SkinAuctionRequest remote not found.", Duration = 4 })
                end
                return false
            end
        end

        local lot = skinAuction:FindFirstChild(lotName)
        if not lot then
            if isManual then
                Window:Notify({ Title = "Error", Content = lotName .. " not found in SkinAuction.", Duration = 4 })
            end
            return false
        end

        local skinId = lot:GetAttribute("SkinId")
        if not skinId or skinId == "" or skinId == "None" then
            if isManual then
                Window:Notify({ Title = "Error", Content = lotName .. " has no active skin.", Duration = 4 })
            end
            return false
        end

        local round = lot:GetAttribute("Round")
        local slot = lot:GetAttribute("Slot") or tonumber(lotName:match("%d+")) or 1
        local minBid = lot:GetAttribute("MinimumBid")

        if not round or not minBid or type(minBid) ~= "number" or minBid <= 0 then
            if isManual then
                Window:Notify({ Title = "Error", Content = lotName .. " missing valid Round/MinimumBid.", Duration = 4 })
            end
            return false
        end

        local amount = tonumber(customAmount) or tonumber(auction.customBidAmounts[lotName]) or tonumber(minBid) or minBid

        local success, result = pcall(function()
            return auction.remote:InvokeServer({
                Slot = slot,
                Round = round,
                Action = "Bid",
                Amount = amount
            })
        end)

        if success then
            local skinName = lot:GetAttribute("SkinName") or skinId
            Window:Notify({
                Title = isManual and "Manual Bid Placed" or "Auto Bid Placed!",
                Content = string.format("%s (%s)\nAmount: 🪙 %s", lotName, tostring(skinName), formatNumber(amount)),
                Duration = 4
            })
            task.spawn(function()
                task.wait(0.5)
                auction.updateLotDisplay(lotName)
            end)
            return true
        else
            if isManual then
                Window:Notify({
                    Title = "Bid Failed",
                    Content = lotName .. ": " .. tostring(result),
                    Duration = 4
                })
            end
            return false
        end
    end

    function auction.parseAmount(input)
        if not input then return nil end
        local str = type(input) == "table" and (input.CurrentValue or input.Text or input[1]) or tostring(input)
        str = str:gsub("%$", ""):gsub(",", ""):gsub("_", ""):gsub("%s+", "")
        if str == "" then return nil end

        local mult = 1
        local lower = str:lower()
        if lower:sub(-1) == "k" then
            mult = 1000
            str = str:sub(1, -2)
        elseif lower:sub(-1) == "m" then
            mult = 1000000
            str = str:sub(1, -2)
        elseif lower:sub(-1) == "b" then
            mult = 1000000000
            str = str:sub(1, -2)
        end

        local num = tonumber(str)
        if num and num > 0 then
            return math.floor(num * mult)
        end
        return nil
    end

    function auction.findTextBox(lotName)
        local parent = nil
        if gethui then
            pcall(function() parent = gethui() end)
        end
        if not parent then
            pcall(function() parent = game:GetService("CoreGui") end)
        end
        if not parent and plr then
            pcall(function() parent = plr:FindFirstChild("PlayerGui") end)
        end
        if not parent then return nil end

        local searchPattern = "Bid Amount (" .. lotName .. ")"
        for _, desc in ipairs(parent:GetDescendants()) do
            if desc:IsA("TextBox") then
                local p = desc.Parent
                while p and p ~= parent do
                    local title = p:FindFirstChild("Title")
                    if title and title:IsA("TextLabel") and title.Text == searchPattern then
                        return desc
                    end
                    p = p.Parent
                end
            end
        end
        return nil
    end

    function auction.resolveCustomAmount(lotName)
        local val = auction.customBidAmounts[lotName]
        if val and val > 0 then return val end

        local flagName = "Input_SkinBid_" .. lotName
        if Window and Window.Flags and Window.Flags[flagName] ~= nil then
            val = auction.parseAmount(Window.Flags[flagName])
            if val and val > 0 then
                auction.customBidAmounts[lotName] = val
                return val
            end
        end

        if Rayfield and Rayfield.Flags and Rayfield.Flags[flagName] ~= nil then
            val = auction.parseAmount(Rayfield.Flags[flagName])
            if val and val > 0 then
                auction.customBidAmounts[lotName] = val
                return val
            end
        end

        local tb = auction.findTextBox(lotName)
        if tb and tb.Text and tb.Text ~= "" then
            val = auction.parseAmount(tb.Text)
            if val and val > 0 then
                auction.customBidAmounts[lotName] = val
                return val
            end
        end

        return nil
    end

    function auction.setupLotUI(tab, lotName)
        tab:CreateSection({ Name = "Skin Lot: " .. lotName })

        local initialTitle, initialBody = auction.getLotDisplayInfo(lotName)
        local card = nil
        if tab.CreateText then
            pcall(function()
                card = tab:CreateText({
                    name = initialTitle,
                    text = initialBody
                })
            end)
        end
        if not card and tab.CreateParagraph then
            pcall(function()
                card = tab:CreateParagraph({
                    Title = initialTitle,
                    Content = initialBody
                })
            end)
        end
        auction.cards[lotName] = card

        tab:CreateInput({
            Name = "Bid Amount (" .. lotName .. ")",
            CurrentValue = "",
            PlaceholderText = "Enter custom amount (e.g. 50000 or 50k)",
            RemoveTextAfterFocusLost = false,
            Flag = "Input_SkinBid_" .. lotName,
            Callback = function(Text)
                local num = auction.parseAmount(Text)
                if num and num > 0 then
                    auction.customBidAmounts[lotName] = num
                else
                    auction.customBidAmounts[lotName] = nil
                end
            end,
        })

        task.spawn(function()
            task.wait(0.2)
            local tb = auction.findTextBox(lotName)
            if tb then
                tb:GetPropertyChangedSignal("Text"):Connect(function()
                    local num = auction.parseAmount(tb.Text)
                    if num and num > 0 then
                        auction.customBidAmounts[lotName] = num
                    end
                end)
            end
        end)

        do
            local row = tab:CreateGroup()
            row:CreateButton({
                Name = "Min Bid",
                Callback = function()
                    auction.executeBid(lotName, nil, true)
                end,
            })

            row:CreateButton({
                Name = "Custom Bid",
                Callback = function()
                    local custom = auction.resolveCustomAmount(lotName)
                    if not custom then
                        Window:Notify({ Title = "No Amount", Content = "Please enter an amount in the input above first.", Duration = 3 })
                        return
                    end
                    auction.executeBid(lotName, custom, true)
                end,
            })
        end
    end

    for _, lotName in ipairs(auction.lotNames) do
        auction.setupLotUI(ScannerTab, lotName)
    end

    -- ==========================
    -- AUTO OUTBID SYSTEM
    -- ==========================

    -- Lot is a candidate: toggled per lot / all, or unowned mode (ownership checked in checkAndAutoBidLot)
    function auction.lotAutoBidEnabled(lotName)
        return auction.autoBidAll or auction.autoBidActive[lotName] == true or auction.autoBidUnowned
    end

    function auction.hasAnyAutoBidActive()
        if auction.autoBidAll or auction.autoBidUnowned then return true end
        for _, active in pairs(auction.autoBidActive) do
            if active then return true end
        end
        return false
    end

    function auction.checkAndAutoBidLot(lotName)
        local toggled = auction.autoBidAll or auction.autoBidActive[lotName] == true
        if not (toggled or auction.autoBidUnowned) then return end
        if not auction.remote then
            auction.remote = cowRemotes:FindFirstChild("SkinAuctionRequest")
            if not auction.remote then return end
        end

        local lot = skinAuction:FindFirstChild(lotName)
        if not lot then return end

        local skinId = lot:GetAttribute("SkinId")
        if not skinId or skinId == "" or skinId == "None" then return end
        -- Unowned mode bids only when the game confirms the skin isn't owned (unknown never bids)
        if not toggled and cosmetics.isOwned(skinId) ~= false then return end

        local round = lot:GetAttribute("Round")
        local slot = lot:GetAttribute("Slot") or tonumber(lotName:match("%d+")) or 1
        local minBid = lot:GetAttribute("MinimumBid")
        if not round or not minBid or type(minBid) ~= "number" or minBid <= 0 then return end

        if auction.maxAutoBidLimit > 0 and minBid > auction.maxAutoBidLimit then
            return
        end

        local leaderName = lot:GetAttribute("LeaderName")

        -- Already leading: by LeaderId, as the game decides (readLot)
        local info = auction.readLot(lotName)
        if info and info.Leading then
            return
        end

        -- Throttle to avoid duplicate rapid requests
        local now = os.clock()
        if auction.isAutoBiddingLot[lotName] then return end
        if auction.lastAutoBidTime[lotName] and (now - auction.lastAutoBidTime[lotName] < 1.5) then return end

        auction.isAutoBiddingLot[lotName] = true
        auction.lastAutoBidTime[lotName] = now

        task.spawn(function()
            local success, result = pcall(function()
                return auction.remote:InvokeServer({
                    Slot = slot,
                    Round = round,
                    Action = "Bid",
                    Amount = minBid
                })
            end)

            auction.isAutoBiddingLot[lotName] = false

            if success then
                local skinName = lot:GetAttribute("SkinName") or skinId
                Window:Notify({
                    Title = "Auto Outbid Placed!",
                    Content = lotName .. " (" .. tostring(skinName) .. ")\nAmount: " .. formatNumber(minBid) .. "\nOutbidding: " .. tostring(leaderName or "None"),
                    Duration = 4
                })
                task.spawn(function()
                    task.wait(0.5)
                    auction.updateLotDisplay(lotName)
                end)
            end
        end)
    end

    -- Hook attribute changes for instant reaction & live display updates
    for _, lotName in ipairs(auction.lotNames) do
        local lot = skinAuction:FindFirstChild(lotName)
        if lot then
            local function onLotAttributeChanged()
                auction.updateLotDisplay(lotName)
                if auction.lotAutoBidEnabled(lotName) then
                    auction.checkAndAutoBidLot(lotName)
                end
            end

            local c1 = hub.track(lot:GetAttributeChangedSignal("LeaderName"):Connect(onLotAttributeChanged))
            local c2 = hub.track(lot:GetAttributeChangedSignal("MinimumBid"):Connect(onLotAttributeChanged))
            local c3 = hub.track(lot:GetAttributeChangedSignal("Bid"):Connect(function() auction.updateLotDisplay(lotName) end))
            local c4 = hub.track(lot:GetAttributeChangedSignal("Round"):Connect(onLotAttributeChanged))
            local c5 = hub.track(lot:GetAttributeChangedSignal("SkinId"):Connect(onLotAttributeChanged))
            local c6 = hub.track(lot:GetAttributeChangedSignal("SkinName"):Connect(function() auction.updateLotDisplay(lotName) end))
            local c7 = hub.track(lot:GetAttributeChangedSignal("EndsAt"):Connect(function() auction.updateLotDisplay(lotName) end))

            table.insert(auction.autoBidConnections, c1)
            table.insert(auction.autoBidConnections, c2)
            table.insert(auction.autoBidConnections, c3)
            table.insert(auction.autoBidConnections, c4)
            table.insert(auction.autoBidConnections, c5)
            table.insert(auction.autoBidConnections, c6)
            table.insert(auction.autoBidConnections, c7)
        end
    end

    -- 1-second live countdown ticker and periodic outbid check
    task.spawn(function()
        while auction.autoBidLoopRunning do
            task.wait(1)
            auction.updateAllLotDisplays()
            if auction.hasAnyAutoBidActive() then
                for _, lotName in ipairs(auction.lotNames) do
                    if auction.lotAutoBidEnabled(lotName) then
                        auction.checkAndAutoBidLot(lotName)
                    end
                end
            end
        end
    end)

    ScannerTab:CreateSection({ Name = "Auto Outbid (When Not Leading)" })

    do
        local autoBidOptions = {
            { label = "All Lots", default = false, fn = function(Value)
                auction.autoBidAll = Value
                if Value then
                    for _, lotName in ipairs(auction.lotNames) do
                        task.spawn(function() auction.checkAndAutoBidLot(lotName) end)
                    end
                end
            end },
            { label = "Unowned Skins", default = false, fn = function(Value)
                auction.autoBidUnowned = Value
                if Value then
                    for _, lotName in ipairs(auction.lotNames) do
                        task.spawn(function() auction.checkAndAutoBidLot(lotName) end)
                    end
                end
            end },
        }
        for _, lotName in ipairs(auction.lotNames) do
            table.insert(autoBidOptions, { label = lotName, default = false, fn = function(Value)
                auction.autoBidActive[lotName] = Value
                if Value then
                    task.spawn(function() auction.checkAndAutoBidLot(lotName) end)
                end
            end })
        end
        ui.optionDropdown(ScannerTab, "Auto Outbid", "Dropdown_AuctionAutoBid", autoBidOptions)
    end

    ScannerTab:CreateInput({
        Name = "Max Auto Bid Limit (0 = Unlimited)",
        CurrentValue = "",
        PlaceholderText = "Enter max coins (e.g. 5000000 or 5m)",
        RemoveTextAfterFocusLost = false,
        Flag = "Input_MaxAutoBid",
        Callback = function(Text)
            local num = auction.parseAmount(Text) or 0
            auction.maxAutoBidLimit = num
            Window:Notify({
                Title = "Limit Updated",
                Content = num == 0 and "Max bid limit set to Unlimited." or ("Max bid limit set to: " .. formatNumber(num)),
                Duration = 3
            })
        end,
    })
end

