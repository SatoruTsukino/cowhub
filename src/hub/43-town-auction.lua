-- ==========================
-- TOWN AUCTION LOGIC & UI SETUP
-- ==========================
function townAuction.getFitoutModel()
    if townAuction.fitoutModel and townAuction.fitoutModel.Parent then
        return townAuction.fitoutModel
    end
    local cowWorld = workspace:FindFirstChild("CowWorld")
    local geom = cowWorld and cowWorld:FindFirstChild("Geometry")
    local townUpdate = geom and geom:FindFirstChild("Cow Town WIP Update (DO NOT DELETE UNDER ANY CIRCUMSTANCES)")
    local village = townUpdate and townUpdate:FindFirstChild("RoundaboutVillage")
    local creamery = village and village:FindFirstChild("ButtercupCreamery")
    local fitout = creamery and creamery:FindFirstChild("TownStoreFitout")
    if not fitout then
        local now = os.clock()
        if not townAuction.lastFitoutSearch or (now - townAuction.lastFitoutSearch >= 3.0) then
            townAuction.lastFitoutSearch = now
            fitout = workspace:FindFirstChild("TownStoreFitout", true)
        end
    end
    townAuction.fitoutModel = fitout
    return fitout
end

function townAuction.getRemote()
    if townAuction.remote and townAuction.remote.Parent then
        return townAuction.remote
    end
    if cowRemotes then
        townAuction.remote = cowRemotes:FindFirstChild("CowTownAuctionRequest")
    end
    if not townAuction.remote then
        pcall(function()
            local cg = game:GetService("ReplicatedStorage"):WaitForChild("CowGame", 2)
            local rem = cg and cg:WaitForChild("Remotes", 2)
            townAuction.remote = rem and rem:FindFirstChild("CowTownAuctionRequest")
        end)
    end
    return townAuction.remote
end

-- Card text for "Owned:" — closet count from the game, plus listable duplicates from the auction snapshot
function townAuction.formatOwnership(itemId)
    if not itemId then return "-" end
    local listable = townAuction.ownedCopies[itemId] or 0
    local extra = listable > 0 and string.format(" (%d listable)", listable) or ""
    local config = cosmetics.getConfig()
    if config then
        local okDef, def = pcall(config.Get, itemId)
        if okDef and not def then return "n/a" end
        local profile = okDef and cosmetics.getProfile()
        if profile then
            local okOwned, owned = pcall(config.IsOwned, itemId, profile)
            if okOwned then
                if owned ~= true then return "❌" end
                local okCount, count = pcall(config.GetOwnedCount, itemId, profile)
                count = okCount and tonumber(count) or nil
                if count and count > 0 then return string.format("✅ ×%d%s", count, extra) end
                return "✅" .. extra
            end
        end
    end
    if listable > 0 then return "✅" .. extra end
    return "? (Closet unavailable)"
end

-- Redraw cards after the server pushes a profile Snapshot (buy/win/list changes ownership)
function townAuction.initOwnershipListener()
    local clientEvent = cowRemotes and cowRemotes:FindFirstChild("ClientEvent")
    if not (clientEvent and clientEvent:IsA("RemoteEvent")) then return end
    table.insert(townAuction.connections, hub.track(clientEvent.OnClientEvent:Connect(function(name)
        if name ~= "Snapshot" or townAuction.ownershipRedrawQueued then return end
        townAuction.ownershipRedrawQueued = true
        -- let the game's own handler apply the new profile first
        task.delay(0.25, function()
            townAuction.ownershipRedrawQueued = false
            townAuction.updateAllCards()
        end)
    end)))
end

function townAuction.formatRemainingTime(endsAt)
    if not endsAt or type(endsAt) ~= "number" or endsAt <= 0 then return "N/A" end
    local nowTime = os.time()
    if townAuction.serverNow and townAuction.snapshotTimestamp and townAuction.snapshotTimestamp > 0 then
        nowTime = townAuction.serverNow + (os.time() - townAuction.snapshotTimestamp)
    end
    local remaining = math.max(0, endsAt - nowTime)
    if remaining <= 0 then
        return "Ended / Rotating"
    end
    local days = math.floor(remaining / 86400)
    local hours = math.floor((remaining % 86400) / 3600)
    local minutes = math.floor((remaining % 3600) / 60)
    local seconds = remaining % 60
    if days > 0 then
        return string.format("%dd %02dh %02dm", days, hours, minutes)
    elseif hours > 0 then
        return string.format("%dh %02dm %02ds", hours, minutes, seconds)
    else
        return string.format("%dm %02ds", minutes, seconds)
    end
end

function townAuction.getSlotDisplayInfo(slotName)
    local lot = townAuction.lotsBySlot[slotName]
        or (slotName == "BuyNow" and townAuction.lotsBySlot["BuyNow1"])
        or (slotName == "BuyNow1" and townAuction.lotsBySlot["BuyNow"])
    local fitout = townAuction.getFitoutModel()
    local model = fitout and (fitout:FindFirstChild(slotName)
        or (slotName == "BuyNow" and fitout:FindFirstChild("BuyNow1"))
        or (slotName == "BuyNow1" and fitout:FindFirstChild("BuyNow")))

    local category = townAuction.slotCategories[slotName] or "Auction"

    local itemName = (lot and lot.Name)
        or (model and (model:GetAttribute("TownAuctionName") or model:GetAttribute("Name") or model:GetAttribute("TownAuctionItemID")))
        or "[Unknown Item]"
    local itemId = (lot and lot.ItemId)
        or (model and (model:GetAttribute("TownAuctionItemID") or model:GetAttribute("ItemId")))
        or "N/A"
    local rarity = (lot and lot.Rarity)
        or (model and (model:GetAttribute("TownAuctionRarity") or model:GetAttribute("Rarity")))
        or "Common"
    local scope = (lot and lot.Scope)
        or (model and (model:GetAttribute("TownAuctionScope") or model:GetAttribute("Scope")))
        or category
    local round = (lot and lot.Round)
        or (model and (model:GetAttribute("TownAuctionRound") or model:GetAttribute("Round")))
        or "N/A"
    local endsAt = (lot and lot.EndsAt)
        or (model and (model:GetAttribute("TownAuctionEndsAt") or model:GetAttribute("EndsAt")))
    local price = (lot and lot.Price)
        or (model and (model:GetAttribute("TownAuctionPrice") or model:GetAttribute("Price")))
    local bid = (lot and lot.Bid)
        or (model and (model:GetAttribute("TownAuctionBid") or model:GetAttribute("Bid")))
        or 0
    local minBid = (lot and lot.Minimum)
        or (model and (model:GetAttribute("TownAuctionMinimum") or model:GetAttribute("Minimum")))
        or (price or 1)
    local currency = (lot and lot.Currency) or townAuction.currency or "MooBucks"
    local isEmpty = (lot and lot.Empty == true)
        or (model and model:GetAttribute("TownAuctionEmpty") == true)
        or (itemId == "N/A" and (not lot or not lot.Name))

    if isEmpty then
        local title = string.format("%s: [Empty / Inactive] (%s)", slotName, scope)
        local body = string.format("Status: Empty Lot\nNo active item listed for this slot.\nScope: %s | Round: %s", scope, tostring(round))
        return title, body, nil, minBid, round
    end

    local leaderName = (lot and lot.Leader) or (model and model:GetAttribute("Leader"))
    local leaderId = (lot and lot.LeaderId) or (model and model:GetAttribute("LeaderId"))
    local myDisplayName = tostring(plr:GetAttribute("DisplayName") or plr.DisplayName or plr.Name)
    local myUsername = plr.Name
    local myUserId = plr.UserId

    local leaderStatus
    if not leaderName or leaderName == "" or leaderName == "None" then
        leaderStatus = "None (No bids yet)"
    elseif (leaderId and leaderId == myUserId) or leaderName == myDisplayName or leaderName == myUsername then
        leaderStatus = "⭐ YOU (" .. tostring(leaderName) .. ") - Leading"
    else
        leaderStatus = "👤 " .. tostring(leaderName) .. " (Outbid)"
    end

    local isBuyNow = string.find(slotName, "BuyNow") ~= nil
    local title = string.format("%s: %s [%s] (%s)", slotName, tostring(itemName), tostring(rarity), tostring(scope))
    local priceLine = ""
    if isBuyNow then
        priceLine = string.format("Price: 🪙 %s %s", formatNumber(price or minBid or 0), currency)
    elseif price and price > 0 then
        priceLine = string.format("Price: 🪙 %s %s | Next Min: 🪙 %s %s", formatNumber(price), currency, formatNumber(minBid), currency)
    else
        priceLine = string.format("Current Bid: 🪙 %s %s | Next Min: 🪙 %s %s", formatNumber(bid), currency, formatNumber(minBid), currency)
    end

    local body = string.format("%s\nLeader: %s\nRound: %s | Ends In: %s\nItem ID: %s | Owned: %s",
        priceLine,
        leaderStatus,
        tostring(round),
        townAuction.formatRemainingTime(endsAt),
        tostring(itemId),
        townAuction.formatOwnership(itemId)
    )

    return title, body, itemName, minBid, round
end

function townAuction.updateCard(slotName)
    local card = townAuction.cards[slotName]
    if not card then return end
    local title, body = townAuction.getSlotDisplayInfo(slotName)
    pcall(function()
        if card.SetTitle then
            card:SetTitle(title)
            card:Set(body)
        elseif card.Set then
            card:Set({ Title = title, Content = body })
        end
    end)
end

function townAuction.updateInfoCard()
    if not townAuction.infoCard then return end
    local balanceStr = formatNumber(townAuction.balance)
    local taxPct = string.format("%.1f%%", (townAuction.taxBasisPoints or 1000) / 100)
    local lastUpdated = townAuction.lastSnapshotTime > 0
        and os.date("%I:%M:%S %p", townAuction.lastSnapshotTime)
        or "Not fetched yet"
    local activeCount = 0
    for _, slotName in ipairs(townAuction.slots) do
        local lot = townAuction.lotsBySlot[slotName]
        if lot and not lot.Empty then
            activeCount = activeCount + 1
        end
    end

    local title = string.format("Town Auction Overview | %s %s", balanceStr, townAuction.currency)
    local body = string.format(
        "🪙 Balance: %s %s | Tax Basis: %s\n📦 Delivery Held: %s | Held: %s\n🏷️ Active Lots: %d / %d | Last Sync: %s",
        balanceStr,
        townAuction.currency,
        taxPct,
        formatNumber(townAuction.deliveryHeld or 0),
        formatNumber(townAuction.held or 0),
        activeCount,
        #townAuction.slots,
        lastUpdated
    )

    pcall(function()
        if townAuction.infoCard.SetTitle then
            townAuction.infoCard:SetTitle(title)
            townAuction.infoCard:Set(body)
        elseif townAuction.infoCard.Set then
            townAuction.infoCard:Set({ Title = title, Content = body })
        end
    end)
end

function townAuction.updateAllCards()
    for _, slotName in ipairs(townAuction.slots) do
        townAuction.updateCard(slotName)
    end
    townAuction.updateInfoCard()
end

do
    local townAuctionResultMessages = {
        Purchased = "Purchased! Your item is being delivered.",
        Accepted = "Your bid is now the highest.",
        Listed = "Your exact item copy is listed.",
        PurchaseSaving = "Your purchase is saving. It will not charge twice if you try again.",
        Pending = "Confirmation is pending. Your funds or item remain reserved.",
        Saving = "Saving your reservation. Please try again shortly.",
        SlotOccupied = "That player auction spot was taken. Your item is being returned.",
        InventoryFull = "There is no room for another copy of this item.",
        OfferChanged = "That offer has changed. The current offers are shown below.",
        AlreadyLeading = "You are already the highest bidder.",
        BidTooLow = "A higher bid is required.",
        UnequipRequired = "Unequip this item before listing it.",
        Cancelled = "Listing cancelled. Your exact copy returns when your inventory has room.",
        BidsAlreadyPlaced = "This listing already has bids and must finish its auction.",
        ListingNotFound = "That listing has already finished. Your inventory is up to date.",
        RoundBusy = "This round is busy. Please use another auction or wait for the next offer.",
        DuplicateRequired = "You need a duplicate. Your first copy stays in your Closet.",
        RarityNotEligible = "Player auctions accept Super Rare and Mythic duplicates only. Your first copy cannot be sold."
    }

    function townAuction.handleSnapshotResult(res)
        if not res or type(res) ~= "table" or not res.Ok then return end
        townAuction.snapshot = res
        townAuction.lastSnapshotTime = os.time()
        townAuction.snapshotTimestamp = os.time()
        townAuction.serverNow = res.Now or os.time()
        townAuction.balance = res.Balance or 0
        townAuction.currency = res.Currency or "MooBucks"
        townAuction.taxBasisPoints = res.PlayerTaxBasisPoints or 1000
        townAuction.deliveryHeld = res.DeliveryHeld or 0
        townAuction.held = res.Held or 0

        table.clear(townAuction.lotsBySlot)
        if type(res.Lots) == "table" then
            for _, lot in ipairs(res.Lots) do
                if lot.Slot then
                    local slotId = tostring(lot.Slot)
                    local roundStr = tostring(lot.Round or "")
                    if slotId == "BuyNow2" or string.find(roundStr, "BuyNow2") then
                        townAuction.lotsBySlot["BuyNow2"] = lot
                    elseif slotId == "BuyNow" or slotId == "BuyNow1" or string.find(roundStr, "BuyNow_") or string.find(roundStr, "BuyNow1") then
                        if not townAuction.lotsBySlot["BuyNow"] then
                            townAuction.lotsBySlot["BuyNow"] = lot
                            townAuction.lotsBySlot["BuyNow1"] = lot
                        else
                            townAuction.lotsBySlot["BuyNow2"] = lot
                        end
                    else
                        townAuction.lotsBySlot[slotId] = lot
                    end
                end
            end
        end

        table.clear(townAuction.ownedCopies)
        if type(res.Copies) == "table" then
            for _, copy in ipairs(res.Copies) do
                if copy.Id then
                    townAuction.ownedCopies[copy.Id] = copy.OwnedCount or 1
                end
            end
        end

        townAuction.updateAllCards()

        if townAuction.hasAnyAutoBidActive and townAuction.hasAnyAutoBidActive() then
            for _, slotName in ipairs(townAuction.slots) do
                if townAuction.slotAutoBidEnabled(slotName) then
                    task.spawn(function() townAuction.checkAndAutoBidSlot(slotName) end)
                end
            end
        end
    end

    function townAuction.fetchSnapshot(isManual)
        if townAuction.isFetching then return false end
        townAuction.isFetching = true
        local remote = townAuction.getRemote()
        if not remote then
            townAuction.isFetching = false
            if isManual then
                Window:Notify({ Title = "Error", Content = "CowTownAuctionRequest remote not found.", Duration = 4 })
            end
            return false
        end

        local success, result = pcall(function()
            return remote:InvokeServer({ Action = "Snapshot" })
        end)

        townAuction.isFetching = false

        if success and type(result) == "table" and result.Ok then
            townAuction.handleSnapshotResult(result)
            if isManual then
                Window:Notify({
                    Title = "Snapshot Updated",
                    Content = string.format("Balance: %s %s | Synced %d lots.", formatNumber(townAuction.balance), townAuction.currency, #townAuction.slots),
                    Duration = 3
                })
            end
            return true
        else
            if isManual then
                local err = (type(result) == "table" and (result.Error or result.Message)) or tostring(result)
                Window:Notify({ Title = "Fetch Failed", Content = tostring(err), Duration = 4 })
            end
            return false
        end
    end

    function townAuction.parseAmount(input)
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

    function townAuction.findTextBox(slotName)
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

        local searchPattern = "Bid Amount (" .. slotName .. ")"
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

    function townAuction.resolveCustomAmount(slotName)
        local val = townAuction.customBidAmounts[slotName]
        if val and val > 0 then return val end

        local flagName = "Input_TownBid_" .. slotName
        if Window and Window.Flags and Window.Flags[flagName] ~= nil then
            val = townAuction.parseAmount(Window.Flags[flagName])
            if val and val > 0 then
                townAuction.customBidAmounts[slotName] = val
                return val
            end
        end

        if Rayfield and Rayfield.Flags and Rayfield.Flags[flagName] ~= nil then
            val = townAuction.parseAmount(Rayfield.Flags[flagName])
            if val and val > 0 then
                townAuction.customBidAmounts[slotName] = val
                return val
            end
        end

        local tb = townAuction.findTextBox(slotName)
        if tb and tb.Text and tb.Text ~= "" then
            val = townAuction.parseAmount(tb.Text)
            if val and val > 0 then
                townAuction.customBidAmounts[slotName] = val
                return val
            end
        end

        return nil
    end

    -- Slot is a candidate: toggled per slot / all, or unowned mode (ownership checked in checkAndAutoBidSlot)
    function townAuction.slotAutoBidEnabled(slotName)
        return townAuction.autoBidAll or townAuction.autoBidActive[slotName] == true or townAuction.autoBidUnowned
    end

    function townAuction.hasAnyAutoBidActive()
        if townAuction.autoBidAll or townAuction.autoBidUnowned then return true end
        for _, active in pairs(townAuction.autoBidActive) do
            if active then return true end
        end
        return false
    end

    function townAuction.checkAndAutoBidSlot(slotName)
        local toggled = townAuction.autoBidAll or townAuction.autoBidActive[slotName] == true
        if not (toggled or townAuction.autoBidUnowned) then return end

        local remote = townAuction.getRemote()
        if not remote then return end

        local lot = townAuction.lotsBySlot[slotName]
            or (slotName == "BuyNow" and townAuction.lotsBySlot["BuyNow1"])
            or (slotName == "BuyNow1" and townAuction.lotsBySlot["BuyNow"])
        local fitout = townAuction.getFitoutModel()
        local model = fitout and (fitout:FindFirstChild(slotName)
            or (slotName == "BuyNow" and fitout:FindFirstChild("BuyNow1"))
            or (slotName == "BuyNow1" and fitout:FindFirstChild("BuyNow")))

        local isEmpty = (lot and lot.Empty == true)
            or (model and model:GetAttribute("TownAuctionEmpty") == true)
        if isEmpty then return end

        local itemId = (lot and lot.ItemId)
            or (model and (model:GetAttribute("TownAuctionItemID") or model:GetAttribute("ItemId")))
        if not itemId or itemId == "" or itemId == "N/A" then return end
        -- Unowned mode bids only when the game confirms the cosmetic isn't owned (unknown never bids)
        if not toggled and cosmetics.isOwned(itemId) ~= false then return end

        local round = (lot and lot.Round)
            or (model and (model:GetAttribute("TownAuctionRound") or model:GetAttribute("Round")))
        if not round or round == "" or round == "N/A" then return end

        local isBuyNow = string.find(slotName, "BuyNow") ~= nil
        local price = (lot and lot.Price)
            or (model and (model:GetAttribute("TownAuctionPrice") or model:GetAttribute("Price")))
        local minBid = (lot and lot.Minimum)
            or (model and (model:GetAttribute("TownAuctionMinimum") or model:GetAttribute("Minimum")))
            or (price or 1)

        local amount = isBuyNow and (price or minBid or 1) or (minBid or 1)
        if not amount or type(amount) ~= "number" or amount <= 0 then return end

        if townAuction.maxAutoBidLimit > 0 and amount > townAuction.maxAutoBidLimit then
            return
        end

        -- Check if we are already leading
        local leaderName = (lot and lot.Leader) or (model and model:GetAttribute("Leader"))
        local leaderId = (lot and lot.LeaderId) or (model and model:GetAttribute("LeaderId"))
        local myDisplayName = tostring(plr:GetAttribute("DisplayName") or plr.DisplayName or plr.Name)
        local myUsername = plr.Name
        local myUserId = plr.UserId

        if (leaderId and leaderId == myUserId)
            or (leaderName and (leaderName == myDisplayName or leaderName == myUsername or leaderName == plr.DisplayName)) then
            return
        end

        -- Throttle to avoid duplicate rapid requests
        local now = os.clock()
        if townAuction.isAutoBiddingSlot[slotName] then return end
        if townAuction.lastAutoBidTime[slotName] and (now - townAuction.lastAutoBidTime[slotName] < 1.5) then return end

        townAuction.isAutoBiddingSlot[slotName] = true
        townAuction.lastAutoBidTime[slotName] = now

        task.spawn(function()
            local targetSlot = slotName == "BuyNow1" and "BuyNow" or slotName
            local success, result = pcall(function()
                if isBuyNow then
                    return remote:InvokeServer({
                        Round = round,
                        Action = "Buy",
                        Slot = targetSlot
                    })
                else
                    return remote:InvokeServer({
                        Slot = targetSlot,
                        Round = round,
                        Action = "Bid",
                        Amount = amount
                    })
                end
            end)

            townAuction.isAutoBiddingSlot[slotName] = false

            if success then
                local isOk = (type(result) == "table" and result.Ok ~= false) or (result == true or result == nil)
                local code = type(result) == "table" and result.Code
                local translatedMsg = code and (townAuctionResultMessages[code] or code)

                if isOk then
                    local itemName = (lot and lot.Name)
                        or (model and (model:GetAttribute("TownAuctionName") or model:GetAttribute("TownAuctionItemID")))
                        or slotName
                    local statusLine = translatedMsg and ("\n" .. translatedMsg) or ""
                    Window:Notify({
                        Title = isBuyNow and "Auto Buy Placed!" or "Auto Outbid Placed!",
                        Content = string.format("%s (%s)\nAmount: 🪙 %s %s%s",
                            slotName,
                            tostring(itemName),
                            formatNumber(amount),
                            townAuction.currency,
                            isBuyNow and statusLine or ("\nOutbidding: " .. tostring(leaderName or "None"))),
                        Duration = 4
                    })
                    task.delay(0.5, function()
                        townAuction.fetchSnapshot(false)
                    end)
                end
            end
        end)
    end

    function townAuction.executeBid(slotName, customAmount, forcePrice)
        local remote = townAuction.getRemote()
        if not remote then
            Window:Notify({ Title = "Error", Content = "CowTownAuctionRequest remote not found.", Duration = 4 })
            return false
        end

        local lot = townAuction.lotsBySlot[slotName]
            or (slotName == "BuyNow" and townAuction.lotsBySlot["BuyNow1"])
            or (slotName == "BuyNow1" and townAuction.lotsBySlot["BuyNow"])
        local fitout = townAuction.getFitoutModel()
        local model = fitout and (fitout:FindFirstChild(slotName)
            or (slotName == "BuyNow" and fitout:FindFirstChild("BuyNow1"))
            or (slotName == "BuyNow1" and fitout:FindFirstChild("BuyNow")))

        local round = (lot and lot.Round)
            or (model and (model:GetAttribute("TownAuctionRound") or model:GetAttribute("Round")))

        local isBuyNow = string.find(slotName, "BuyNow") ~= nil
        local price = (lot and lot.Price)
            or (model and (model:GetAttribute("TownAuctionPrice") or model:GetAttribute("Price")))
        local minAmount = (lot and (lot.Minimum or lot.Price))
            or (model and (model:GetAttribute("TownAuctionMinimum") or model:GetAttribute("TownAuctionPrice") or model:GetAttribute("Minimum") or model:GetAttribute("Price")))
            or 1

        local amount
        if forcePrice or (isBuyNow and not customAmount) then
            amount = tonumber(price) or tonumber(minAmount) or 1
        elseif customAmount then
            amount = tonumber(customAmount) or 1
        else
            amount = tonumber(minAmount) or 1
        end

        if not round or round == "" or round == "N/A" then
            Window:Notify({ Title = "Error", Content = slotName .. " has no active round.", Duration = 4 })
            return false
        end

        local targetSlot = slotName == "BuyNow1" and "BuyNow" or slotName

        local success, result = pcall(function()
            if isBuyNow then
                return remote:InvokeServer({
                    Round = round,
                    Action = "Buy",
                    Slot = targetSlot
                })
            else
                return remote:InvokeServer({
                    Slot = targetSlot,
                    Round = round,
                    Action = "Bid",
                    Amount = amount
                })
            end
        end)

        if success then
            local isOk = (type(result) == "table" and result.Ok ~= false) or (result == true or result == nil)
            local itemName = (lot and lot.Name)
                or (model and (model:GetAttribute("TownAuctionName") or model:GetAttribute("TownAuctionItemID")))
                or slotName

            local code = type(result) == "table" and result.Code
            local translatedMsg = code and (townAuctionResultMessages[code] or code)

            if isOk then
                local actionTitle = isBuyNow and "Purchase Placed!" or "Bid Placed!"
                local statusLine = translatedMsg and ("\n" .. translatedMsg) or ""
                Window:Notify({
                    Title = actionTitle,
                    Content = string.format("%s (%s)\nAmount: 🪙 %s %s%s", slotName, tostring(itemName), formatNumber(amount), townAuction.currency, statusLine),
                    Duration = 4
                })
                task.delay(0.5, function()
                    townAuction.fetchSnapshot(false)
                end)
                return true
            else
                local errMsg = (type(result) == "table" and (translatedMsg or result.Error or result.Message or result.Reason)) or tostring(result)
                Window:Notify({
                    Title = isBuyNow and "Purchase Rejected" or "Bid Rejected",
                    Content = string.format("%s: %s", slotName, tostring(errMsg)),
                    Duration = 4
                })
                return false
            end
        else
            Window:Notify({
                Title = isBuyNow and "Purchase Failed" or "Bid Failed",
                Content = string.format("%s: %s", slotName, tostring(result)),
                Duration = 4
            })
            return false
        end
    end
end

function townAuction.teleportToStore()
    if caravan.active or autopilot.active then return end -- caravan raid / barn trip owns the character
    if root then
        stopCharacterVelocity()
        root.CFrame = CFrame.new(-1551, 706, 562)
        Window:Notify({ Title = "Teleported", Content = "Teleported to the Town Auction.", Duration = 3 })
    end
end

function townAuction.startAutoRefresh()
    townAuction.stopAutoRefresh()
    townAuction.autoRefresh = true
    townAuction.autoRefreshThread = task.spawn(function()
        while townAuction.autoRefresh do
            townAuction.fetchSnapshot(false)
            local waited = 0
            while townAuction.autoRefresh and waited < (townAuction.autoRefreshInterval or 5) do
                task.wait(1)
                waited = waited + 1
                townAuction.updateAllCards()
            end
        end
    end)
end

function townAuction.stopAutoRefresh()
    townAuction.autoRefresh = false
    townAuction.autoRefreshThread = nil
end

function townAuction.cleanup()
    townAuction.stopAutoRefresh()
    townAuction.autoBidLoopRunning = false
    townAuction.autoBidAll = false
    townAuction.autoBidUnowned = false
    for _, conn in ipairs(townAuction.connections) do
        if conn and conn.Disconnect then
            pcall(function() conn:Disconnect() end)
        end
    end
    for _, conn in ipairs(townAuction.autoBidConnections) do
        if conn and conn.Disconnect then
            pcall(function() conn:Disconnect() end)
        end
    end
    table.clear(townAuction.connections)
    table.clear(townAuction.autoBidConnections)
    table.clear(townAuction.cards)
    table.clear(townAuction.lotsBySlot)
    table.clear(townAuction.ownedCopies)
    cosmetics.profileStore = nil
    table.clear(townAuction.customBidAmounts)
    table.clear(townAuction.autoBidActive)
end

function townAuction.initWorkspaceListeners()
    local fitout = townAuction.getFitoutModel()
    if not fitout then return end
    for _, slotName in ipairs(townAuction.slots) do
        local model = fitout:FindFirstChild(slotName)
            or (slotName == "BuyNow" and fitout:FindFirstChild("BuyNow1"))
            or (slotName == "BuyNow1" and fitout:FindFirstChild("BuyNow"))
        if model then
            local conn = model.AttributeChanged:Connect(function()
                townAuction.updateCard(slotName)
                if townAuction.slotAutoBidEnabled(slotName) then
                    townAuction.checkAndAutoBidSlot(slotName)
                end
            end)
            table.insert(townAuction.connections, conn)
            table.insert(townAuction.autoBidConnections, conn)
        end
    end
end

function townAuction.setupSlotUI(tab, slotName)
    local initialTitle, initialBody = townAuction.getSlotDisplayInfo(slotName)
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
    townAuction.cards[slotName] = card

    tab:CreateInput({
        Name = "Bid Amount (" .. slotName .. ")",
        CurrentValue = "",
        PlaceholderText = "Enter custom amount (e.g. 50000 or 50k)",
        RemoveTextAfterFocusLost = false,
        Flag = "Input_TownBid_" .. slotName,
        Callback = function(Text)
            local num = townAuction.parseAmount(Text)
            if num and num > 0 then
                townAuction.customBidAmounts[slotName] = num
            else
                townAuction.customBidAmounts[slotName] = nil
            end
        end,
    })

    task.spawn(function()
        task.wait(0.2)
        local tb = townAuction.findTextBox(slotName)
        if tb then
            tb:GetPropertyChangedSignal("Text"):Connect(function()
                local num = townAuction.parseAmount(tb.Text)
                if num and num > 0 then
                    townAuction.customBidAmounts[slotName] = num
                end
            end)
        end
    end)

    local isBuyNow = string.find(slotName, "BuyNow") ~= nil
    local btnName = isBuyNow and "Buy Now" or "Min Bid"
    do
        local row = tab:CreateGroup()
        row:CreateButton({
            Name = btnName,
            Callback = function()
                townAuction.executeBid(slotName, nil, isBuyNow)
            end,
        })

        row:CreateButton({
            Name = "Custom Bid",
            Callback = function()
                local custom = townAuction.resolveCustomAmount(slotName)
                if not custom then
                    Window:Notify({ Title = "No Amount", Content = "Please enter an amount in the input above first.", Duration = 3 })
                    return
                end
                townAuction.executeBid(slotName, custom)
            end,
        })
    end
end

-- Option labels of the "Auto Outbid / Buy" dropdown, shared with the AFK resume path.
townAuction.AUTO_BID_FLAG = "Dropdown_TownAutoBid"
townAuction.AUTO_BID_ALL = "All Lots"
townAuction.AUTO_BID_UNOWNED = "Unowned Lots"
function townAuction.autoBidLabel(slotName)
    return string.find(slotName, "BuyNow") ~= nil and (slotName .. " (Buy Now)") or slotName
end

-- ==========================
-- UI SETUP: Town Auction Tab
-- ==========================
do
    local TownAuctionTab = tabs.Auction

    TownAuctionTab:CreateSection({ Name = "Town Store & Live Controls" })

    local initialInfoTitle = string.format("Town Auction Overview | 0 %s", townAuction.currency)
    local initialInfoBody = "Snapshot not loaded yet. Click 'Fetch Snapshot Now' below."
    if TownAuctionTab.CreateText then
        pcall(function()
            townAuction.infoCard = TownAuctionTab:CreateText({
                name = initialInfoTitle,
                text = initialInfoBody
            })
        end)
    end
    if not townAuction.infoCard and TownAuctionTab.CreateParagraph then
        pcall(function()
            townAuction.infoCard = TownAuctionTab:CreateParagraph({
                Title = initialInfoTitle,
                Content = initialInfoBody
            })
        end)
    end

    TownAuctionTab:CreateButton({
        Name = "Fetch Snapshot Now",
        Callback = function()
            townAuction.fetchSnapshot(true)
        end,
    })

    TownAuctionTab:CreateToggle({
        Name = "Auto-Refresh Snapshot (5s)",
        CurrentValue = false,
        Flag = "Toggle_TownAutoRefresh",
        Callback = function(Value)
            if Value then
                townAuction.startAutoRefresh()
            else
                townAuction.stopAutoRefresh()
            end
        end,
    })

    TownAuctionTab:CreateSection({ Name = "Auto Outbid & Auto Buy (When Not Leading)" })

    do
        local autoBidOptions = {
            { label = townAuction.AUTO_BID_ALL, default = false, fn = function(Value)
                townAuction.autoBidAll = Value
                if Value then
                    for _, slotName in ipairs(townAuction.slots) do
                        task.spawn(function() townAuction.checkAndAutoBidSlot(slotName) end)
                    end
                end
            end },
            { label = townAuction.AUTO_BID_UNOWNED, default = false, fn = function(Value)
                townAuction.autoBidUnowned = Value
                if Value then
                    for _, slotName in ipairs(townAuction.slots) do
                        task.spawn(function() townAuction.checkAndAutoBidSlot(slotName) end)
                    end
                end
            end },
        }
        for _, slotName in ipairs(townAuction.slots) do
            table.insert(autoBidOptions, { label = townAuction.autoBidLabel(slotName), default = false, fn = function(Value)
                townAuction.autoBidActive[slotName] = Value
                if Value then
                    task.spawn(function() townAuction.checkAndAutoBidSlot(slotName) end)
                end
            end })
        end
        ui.optionDropdown(TownAuctionTab, "Auto Outbid / Buy", townAuction.AUTO_BID_FLAG, autoBidOptions)
    end

    TownAuctionTab:CreateInput({
        Name = "Max Auto Bid Limit (0 = Unlimited)",
        CurrentValue = "",
        PlaceholderText = "Enter max MooBucks (e.g. 5000000 or 5m)",
        RemoveTextAfterFocusLost = false,
        Flag = "Input_TownMaxAutoBid",
        Callback = function(Text)
            local num = townAuction.parseAmount(Text) or 0
            townAuction.maxAutoBidLimit = num
            Window:Notify({
                Title = "Limit Updated",
                Content = num == 0 and "Max bid limit set to Unlimited." or ("Max bid limit set to: " .. formatNumber(num) .. " " .. townAuction.currency),
                Duration = 3
            })
        end,
    })

    TownAuctionTab:CreateSection({ Name = "Global Auction Lots" })
    townAuction.setupSlotUI(TownAuctionTab, "Global1")
    townAuction.setupSlotUI(TownAuctionTab, "Global2")

    TownAuctionTab:CreateSection({ Name = "Server Auction Lots" })
    townAuction.setupSlotUI(TownAuctionTab, "Server2")
    townAuction.setupSlotUI(TownAuctionTab, "Server3")

    TownAuctionTab:CreateSection({ Name = "Buy Now Store Lots" })
    townAuction.setupSlotUI(TownAuctionTab, "BuyNow")
    townAuction.setupSlotUI(TownAuctionTab, "BuyNow2")

    TownAuctionTab:CreateSection({ Name = "Player Consignment Lots" })
    townAuction.setupSlotUI(TownAuctionTab, "Player1")
    townAuction.setupSlotUI(TownAuctionTab, "Player2")
end

townAuction.initWorkspaceListeners()
townAuction.initOwnershipListener()

task.spawn(function()
    while townAuction.autoBidLoopRunning do
        task.wait(1)
        if townAuction.hasAnyAutoBidActive and townAuction.hasAnyAutoBidActive() then
            for _, slotName in ipairs(townAuction.slots) do
                if townAuction.slotAutoBidEnabled(slotName) then
                    townAuction.checkAndAutoBidSlot(slotName)
                end
            end
        end
    end
end)

task.spawn(function()
    task.wait(1.5)
    townAuction.fetchSnapshot(false)
end)

