-- ==========================
-- LIVE AUCTION HOUSE DISPLAY
-- ==========================
function auction.getLocalDisplayName()
    return tostring(plr:GetAttribute("DisplayName") or plr.DisplayName or plr.Name)
end

-- One lot read the way SkinAuctionController:_lots does; nil when missing or empty
function auction.readLot(lotName)
    local lot = skinAuction:FindFirstChild(lotName)
    if not lot then return nil, "missing" end
    local skinId = lot:GetAttribute("SkinId")
    if type(skinId) ~= "string" or skinId == "" or skinId == "None" then return nil, "empty" end

    local def
    local config = cosmetics.getConfig()
    if config then
        local ok, d = pcall(config.Get, skinId)
        def = ok and d or nil
    end
    local bid = tonumber(lot:GetAttribute("Bid")) or 0
    local leaderId = lot:GetAttribute("LeaderId")
    local leaderName = lot:GetAttribute("LeaderName")
    local leading
    if leaderId ~= nil then
        leading = bid > 0 and leaderId == plr.UserId
    else
        leading = leaderName ~= nil and (leaderName == auction.getLocalDisplayName() or leaderName == plr.Name)
    end
    return {
        SkinId = skinId,
        SkinName = lot:GetAttribute("SkinName") or (def and def.DisplayName) or skinId,
        Rarity = (def and def.Rarity) or "Common",
        Bid = bid,
        MinimumBid = lot:GetAttribute("MinimumBid") or lot:GetAttribute("StartingBid"),
        Round = lot:GetAttribute("Round"),
        EndsAt = lot:GetAttribute("EndsAt"),
        LeaderName = (leaderName ~= "" and leaderName ~= "None") and leaderName or nil,
        Leading = leading,
        Owned = cosmetics.isOwned(skinId),
    }
end

function auction.checkLots()
    if not httpRequest or WEBHOOK_URL == "" then return end

    for _, lotName in ipairs(auction.lotNames) do
        local lot = skinAuction:FindFirstChild(lotName)

        if lot then
            local currentSkinId = lot:GetAttribute("SkinId")
            local endsAt = lot:GetAttribute("EndsAt")

            local currentSignature = tostring(currentSkinId) .. "_" .. tostring(endsAt)

            if currentSkinId and currentSkinId ~= "" and currentSignature ~= auction.previousSignatures[lotName] then
                auction.previousSignatures[lotName] = currentSignature

                local skinName = lot:GetAttribute("SkinName") or "Unknown Skin"
                local lotInfo = auction.readLot(lotName)
                local rarity = (lotInfo and lotInfo.Rarity) or "Default"
                local scope = lot:GetAttribute("Scope") or "N/A"
                local bid = lot:GetAttribute("Bid")
                local minBid = lot:GetAttribute("MinimumBid")

                local embedColor = fps.rarityColors[rarity] or fps.rarityColors["Default"]

                local endsAtDisplay = "N/A"
                if endsAt then
                    endsAtDisplay = "<t:" .. tostring(endsAt) .. ":t> (<t:" .. tostring(endsAt) .. ":R>)"
                end

                local embed = {
                    ["title"] = "Skin : " .. tostring(skinName),
                    ["color"] = embedColor,
                    ["fields"] = {
                        {["name"] = "Skin", ["value"] = "`" .. tostring(currentSkinId) .. "`", ["inline"] = true},
                        {["name"] = "✨ Rarity", ["value"] = "**" .. tostring(rarity) .. "**", ["inline"] = true},
                        {["name"] = "Scope", ["value"] = tostring(scope), ["inline"] = true},
                        {["name"] = "Current Bid", ["value"] = "🪙 " .. formatNumber(bid), ["inline"] = true},
                        {["name"] = "Minimum Bid", ["value"] = "🪙 " .. formatNumber(minBid), ["inline"] = true},
                        {["name"] = "⏳ Ends At", ["value"] = endsAtDisplay, ["inline"] = true}
                    },
                    ["footer"] = {["text"] = "Auction Scanner • " .. os.date("%X")}
                }

                local payload = { ["embeds"] = {embed} }

                if rarity == "Super Rare" or rarity == "Mythic" or rarity == "Unique" then
                    payload["content"] = "@everyone 🚨 **High-tier skin detected in auction!**"
                end

                httpRequest({
                    Url = WEBHOOK_URL,
                    Method = "POST",
                    Headers = {["Content-Type"] = "application/json"},
                    Body = HttpService:JSONEncode(payload)
                })

                task.wait(0.5)
            end
        end
    end
end

function auction.debouncedCheckLots()
    if auction.isChecking then return end
    auction.isChecking = true
    task.spawn(function()
        auction.checkLots()
        auction.isChecking = false
    end)
end

-- ==========================
-- PERIODIC MEMORY SANITATION & GC ASSISTANCE
-- ==========================
function cache.sanitizeMemory(now)
    if now - cache.lastSanitationTime > 15 then
        cache.lastSanitationTime = now

        for node, _ in pairs(cache.nodeIDs) do
            if not node or not node.Parent then
                cache.nodeIDs[node] = nil
            end
        end

        for part, _ in pairs(cache.solidObstacle) do
            if not part or not part.Parent then
                cache.solidObstacle[part] = nil
            end
        end

        for spot, _ in pairs(cache.fishingSpotPos) do
            if not spot or not spot.Parent then
                cache.fishingSpotPos[spot] = nil
            end
        end

        for ripple, _ in pairs(cache.activeRipples) do
            if not ripple or not ripple.Parent then
                cache.activeRipples[ripple] = nil
                cache.ripplePos[ripple] = nil
            end
        end

        for mob, _ in pairs(cache.mobAttackOriginPart) do
            if not mob or not mob.Parent then
                cache.mobAttackOriginPart[mob] = nil
                cache.mobHumanoid[mob] = nil
                cache.mobWarning[mob] = nil
                cache.mobWarningCheckTime[mob] = nil
                cache.spiderIdentifier[mob] = nil
            end
        end

        if spiderLogger and spiderLogger.currentUnknownMob then
            if not spiderLogger.currentUnknownMob.Parent or (now - spiderLogger.currentUnknownTime > 8) then
                spiderLogger.currentUnknownMob = nil
                spiderLogger.currentUnknownTime = 0
            end
        end

        cache.cleanupNodeBlacklist(now)
        if manatite and manatite.cleanupBlacklist then
            manatite.cleanupBlacklist(now)
        end
        if mithril and mithril.cleanupBlacklist then
            mithril.cleanupBlacklist(now)
        end
    end
end

