-- AUTOPILOT LOCK BEGIN (scripts/test_autopilot.py runs this block with stubs)
-- One farm has the cow at a time. Each claims it before its first move and releases it after its last one.
-- Claiming never yields, so two farms can't both succeed. Without Autopilot there is no lock.

-- Who really has the cow, from live state: also right after a reload, when nobody has claimed anything
function autopilot.holder()
    if autopilot.active then return "rebirth" end
    if caravan.active then return "caravan" end
    if fieldraid.inRaid() or plr:GetAttribute("CowFieldRaidRewardRoom") ~= nil then return "raid" end
    if dailies.paused or dailies.raftOwned or dailies.fishOwned then return "dailies" end
    if rafting.voyage or rafting.goingHome or rafting.isSailing or rafting.onTeam() then return "rafting" end
    if bake.running then return "bakehouse" end
    if fieldraid.smith.returnCF then return "smith" end
    if autopilot.mine.running then return "resources" end
    if autopilot.gear.running then return "gear" end
    -- Requested but not visible yet: a raid start that was just sent, a caravan about to be taken over
    return autopilot.owner
end

function autopilot.claim(who)
    if not autopilot.enabled then return true end
    local holder = autopilot.holder()
    if holder ~= nil and holder ~= who then return false end
    autopilot.owner = who
    return true
end

function autopilot.release(who)
    if autopilot.owner == who then autopilot.owner = nil end
end

-- Safety net, once per scheduler step: a farm that was switched off or crashed can't keep its claim
autopilot.OWNER_ALIVE = {
    rebirth = function() return autopilot.active end,
    caravan = function() return caravan.active end,
    raid = function()
        return fieldraid.inRaid() or plr:GetAttribute("CowFieldRaidRewardRoom") ~= nil or fieldraid.auto
            or os.clock() - (fieldraid.lastStartTry or 0) < fieldraid.START_WAIT
    end,
    dailies = function() return dailies.paused ~= nil or dailies.raftOwned or dailies.fishOwned end,
    smith = function() return fieldraid.smith.enabled end,
    resources = function() return autopilot.mine.running end,
    gear = function() return autopilot.gear.running end,
    rafting = function() return rafting.voyage ~= nil end,
}
function autopilot.checkOwner()
    local alive = autopilot.OWNER_ALIVE[autopilot.owner]
    if alive and not alive() then autopilot.owner = nil end
end

-- Something that goes before the next raid or the daily queue is ready to run
function autopilot.nextUp()
    if autopilot.gear.due then return autopilot.gear.due end
    if caravan.enabled and caravan.live then return "caravan" end
    if autopilot.rebirthReady then return "rebirth" end
    if fieldraid.smithDue() then return "Blacksmith shift" end
    if autopilot.dailiesDue then return autopilot.DAILIES end
    if autopilot.mine.due then return "resource farming" end
    return nil
end
-- AUTOPILOT LOCK END

-- AUTOPILOT SETTINGS BEGIN (scripts/test_autopilot.py runs this block with stubs)
-- The settings Autopilot runs with: { flag, want } for toggles, plus a label for one entry of a multi dropdown
function autopilot.wanted()
    local list = {}
    local function set(flag, want, label) table.insert(list, { flag = flag, want = want, label = label }) end
    set("Toggle_AutoDismissRewards", true)
    local filler, rush = autopilot.fillerNow(), autopilot.rush == true
    if filler ~= "Keep Current" then
        local raid = filler == "Field Raid"
        set("Toggle_Fish", false)
        set("Toggle_OreFarm", false)
        set("Toggle_Rafting_AutoLoop", false)
        set("Toggle_Rafting_Enabled", false)
        set("Toggle_AutoBake", false)
        set("Toggle_Farm", filler == "Grazing" or filler == autopilot.CLEARING) -- its home radius would fight the walk to the raid camp
        set("Toggle_FieldRaidAuto", raid)
        set("Toggle_Chomp", true)
        set("Toggle_MobAura", true)
        if filler == autopilot.CLEARING then set("Toggle_AutoDodge", true) end -- fjord spiders and blue snakes
    end
    if autopilot.caravans then
        set("Toggle_CaravanAutofarm", not rush)
    end
    if autopilot.smith then
        set("Toggle_SmithShift", not rush)
        set("Dropdown_LuckyCrates", true, "Blacksmith Crate")
    end
    if autopilot.lanterns then -- lanterns drop from the two quest boxes
        set("Dropdown_LuckyCrates", true, "Sly Moon Box")
        set("Dropdown_LuckyCrates", true, "Fisherman Box")
    end
    if not autopilot.crates then
        set("Toggle_LuckyCrates", false)
    elseif autopilot.smith or autopilot.lanterns then
        set("Toggle_LuckyCrates", true)
    end
    if autopilot.dailies then
        for _, opt in ipairs(ui.optionDropdowns.Dropdown_DailiesQueue.options) do
            set("Dropdown_DailiesQueue", true, opt.label)
        end
        set("Toggle_Dailies", not rush)
    end
    return list
end

autopilot.READ = {
    Toggle_AutoDismissRewards = function() return fieldraid.autoDismiss == true end,
    Toggle_AutoBake = function() return bake.enabled == true end,
    Toggle_AutoDodge = function() return dodge.auto == true end,
    Toggle_LuckyCrates = function() return luckyCrates.enabled == true end,
    Toggle_Dailies = function() return dailies.enabled == true end,
}
for _, p in ipairs(dailies.PAUSABLE) do autopilot.READ[p.flag] = p.on end

function autopilot.readSetting(e)
    if e.label then return ui.optionDropdowns[e.flag].state[e.label] == true end
    return autopilot.READ[e.flag]()
end

function autopilot.writeSetting(e, value)
    if e.label then ui.setOption(e.flag, e.label, value) else dailies.setFlag(e.flag, value) end
end

function autopilot.settingKey(e) return e.flag .. (e.label and ("|" .. e.label) or "") end

-- Kept on disk: after a rejoin the hub loads Autopilot's settings, so the user's own are only in this file
function autopilot.loadSettings()
    if autopilot.saved then return end
    autopilot.saved = {}
    local path = hub.accountPath(autopilot.SETTINGS_FILE)
    local ok, data = pcall(function() return isfile(path) and HttpService:JSONDecode(readfile(path)) end)
    if not ok or type(data) ~= "table" then return end
    for key, e in pairs(data) do
        if type(e) == "table" and type(e.flag) == "string" and type(e.value) == "boolean"
            and (e.label == nil and autopilot.READ[e.flag]
                or e.label and ui.optionDropdowns[e.flag] and ui.optionDropdowns[e.flag].state[e.label] ~= nil) then
            autopilot.saved[key] = e
        end
    end
end

function autopilot.storeSettings()
    if writefile then
        pcall(writefile, hub.accountPath(autopilot.SETTINGS_FILE), HttpService:JSONEncode(autopilot.saved or {}))
    end
end

-- Puts one of the user's settings back. Farms the daily queue holds paused are changed in its resume list instead.
function autopilot.restoreSetting(e)
    if dailies.paused and not e.label then
        for _, p in ipairs(dailies.PAUSABLE) do
            if p.flag == e.flag then
                local at = table.find(dailies.paused, e.flag)
                if e.value and not at then table.insert(dailies.paused, e.flag)
                elseif at and not e.value then table.remove(dailies.paused, at) end
                dailies.savePaused()
                return
            end
        end
    end
    if autopilot.readSetting(e) ~= e.value then autopilot.writeSetting(e, e.value) end
end

-- Remembers the user's settings, then keeps the hub on Autopilot's
function autopilot.applySettings()
    if dailies.paused or bake.running or rafting.voyage or rafting.goingHome then return end -- they put back what they changed
    if rafting.isSailing or rafting.onTeam() then
        -- Let the voyage end, but don't start another
        if autopilot.filler ~= "Keep Current" and rafting.autoLoop then
            autopilot.loadSettings()
            autopilot.saved.Toggle_Rafting_AutoLoop = autopilot.saved.Toggle_Rafting_AutoLoop
                or { flag = "Toggle_Rafting_AutoLoop", value = true }
            autopilot.storeSettings()
            dailies.setFlag("Toggle_Rafting_AutoLoop", false)
        end
        return
    end
    autopilot.loadSettings()
    local list, managed, changed = autopilot.wanted(), {}, false
    for _, e in ipairs(list) do
        local key = autopilot.settingKey(e)
        managed[key] = true
        if not autopilot.saved[key] then
            autopilot.saved[key], changed = { flag = e.flag, label = e.label, value = autopilot.readSetting(e) }, true
        end
    end
    -- An Autopilot option was switched off: that part goes back to how the user had it
    for key, e in pairs(autopilot.saved) do
        if not managed[key] then
            autopilot.restoreSetting(e)
            autopilot.saved[key], autopilot.applied[key], changed = nil, nil, true
        end
    end
    if changed then autopilot.storeSettings() end -- before touching anything
    for _, e in ipairs(list) do
        local key = autopilot.settingKey(e)
        if autopilot.readSetting(e) ~= e.want then
            autopilot.writeSetting(e, e.want)
            if autopilot.applied[key] == 1 then
                autopilot.applied[key] = 2 -- say it once per setting
                safeNotify({ Title = "Autopilot", Content = "Autopilot controls " .. (e.label or string.gsub(e.flag, "^%a+_", ""))
                    .. ". Turn Autopilot off to change it.", Duration = 5 })
            end
        end
        autopilot.applied[key] = autopilot.applied[key] or 1
    end
end

function autopilot.restoreSettings()
    autopilot.loadSettings()
    local dailiesEntry = autopilot.saved.Toggle_Dailies
    for key, e in pairs(autopilot.saved) do
        if key ~= "Toggle_Dailies" then autopilot.restoreSetting(e) end
    end
    if dailiesEntry then autopilot.restoreSetting(dailiesEntry) end -- last: stopping it resumes what it paused
    autopilot.saved, autopilot.applied = {}, {}
    autopilot.storeSettings()
    autopilot.saved = nil
end

-- AUTOPILOT SETTINGS END

