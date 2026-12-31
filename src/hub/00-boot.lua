-- Cow Hub [5b831c2] | Rayfield Gen2 Autofarm, Manatite Farm, Raycast Grass Chomper, Auto-Fishing & Alive-Only Priority Mob Aura, Field Raid Autofarm & Anvil Shift
-- Optimized for high framerates, zero-allocation math, memory safety, and executor stability.

if not game:IsLoaded() then
    game.Loaded:Wait()
end

-- 0. Prevent Hub Duplication on Rejoin
if _G.CowHubLoaded then
    -- The rafting autopilot keeps its own connections. Without this, the old copy keeps steering after a re-run,
    -- with no UI left to switch it off.
    if _G.CowHubRaftingCleanup then
        pcall(_G.CowHubRaftingCleanup)
        _G.CowHubRaftingCleanup = nil
    end
    -- Old copy may be holding the graze key (Natural mode) and buffering debug log lines
    if _G.CowHubChompCleanup then
        pcall(_G.CowHubChompCleanup)
        _G.CowHubChompCleanup = nil
    end
    pcall(function()
        -- gen2 library has no Destroy; the old window tears itself down via Unload
        if _G.CowHubWindow and _G.CowHubWindow.Unload then
            _G.CowHubWindow:Unload()
        elseif _G.CowHubRayfield and _G.CowHubRayfield.Destroy then
            _G.CowHubRayfield:Destroy()
        end
    end)
    if _G.CowHubConnections then
        for _, conn in ipairs(_G.CowHubConnections) do
            pcall(function() conn:Disconnect() end)
        end
    end
    -- Old Dailies hands its farms/voyage back before every tracked loop and connection dies
    if _G.CowHubDailies and _G.CowHubDailies.stop then pcall(_G.CowHubDailies.stop) end
    if _G.CowHubKillAll then
        pcall(_G.CowHubKillAll)
        _G.CowHubKillAll = nil
    end
    if _G.CowHubHeartbeat then
        pcall(function() _G.CowHubHeartbeat:Disconnect() end)
        _G.CowHubHeartbeat = nil
    end
    _G.CowHubDailiesToken = nil
    _G.CowHubBakeToken = nil
    _G.CowHubSmithToken = nil
    if _G.CowHubDailies then _G.CowHubDailies.enabled = false end
    if _G.CowHubBake then _G.CowHubBake.enabled = false end
    if _G.CowHubFieldRaid and _G.CowHubFieldRaid.smith then _G.CowHubFieldRaid.smith.enabled = false end
    _G.CowHubConnections = nil
    _G.CowHubRayfield = nil
    _G.CowHubWindow = nil
    task.wait(0.3)
end
_G.CowHubLoaded = true

-- 1. The Server-Hop Queue Hook
do
    local queueOnTeleport = queue_on_teleport or (syn and syn.queue_on_teleport) or (fluxus and fluxus.queue_on_teleport)
    if queueOnTeleport then
        pcall(function()
            queueOnTeleport([[
                task.wait(3)
                loadstring(game:HttpGet('https://raw.githubusercontent.com/SatoruTsukino/cowhub/refs/heads/main/luascripts/preview.lua'))()
            ]])
        end)
    end
end

-- 2. Build the Hub
local Rayfield = loadstring(game:HttpGet('https://sirius.menu/gen2'))()
_G.CowHubRayfield = Rayfield

-- Settings are kept per account: two accounts on one computer share the executor's folder. An account's first start
-- copies the old shared file, which stays as it is (cowhub.lua still uses it).
local accountConfig = "CowHubConfig_" .. game:GetService("Players").LocalPlayer.UserId
pcall(function()
    local folder = "Rayfield/Configurations/CowHub/"
    if not isfile(folder .. accountConfig .. ".rfld") and isfile(folder .. "CowHubConfig.rfld") then
        writefile(folder .. accountConfig .. ".rfld", readfile(folder .. "CowHubConfig.rfld"))
    end
end)

-- Seed merged controls' new flags from the old ones before Rayfield loads the config: only adds missing keys
do
    local path = "Rayfield/Configurations/CowHub/" .. accountConfig .. ".rfld"
    pcall(function()
        if not (isfile and readfile and writefile and isfile(path)) then return end
        local http = game:GetService("HttpService")
        local cfg = http:JSONDecode(readfile(path))
        if type(cfg) ~= "table" then return end
        local changed = false
        local function seed(flag, value)
            if cfg[flag] == nil and value ~= nil then cfg[flag], changed = value, true end
        end
        local function list(v) return type(v) == "table" and v or nil end
        -- Ore farm: Manatite and Mithril never run together
        local mith = cfg.Toggle_MithrilFarm == true and cfg.Toggle_ManatiteFarm ~= true
        local pre = mith and "Mithril" or "Manatite"
        if cfg.Toggle_ManatiteFarm ~= nil or cfg.Toggle_MithrilFarm ~= nil then
            seed("Toggle_OreFarm", cfg.Toggle_ManatiteFarm == true or cfg.Toggle_MithrilFarm == true)
            seed("Dropdown_OreType", { mith and "Mithril (Crystal Geode)" or "Manatite (Sea Maze)" })
        end
        local a, b = list(cfg.Dropdown_ManatiteOptions), list(cfg.Dropdown_MithrilOptions)
        if a or b then
            local union, seen = {}, {}
            for _, l in ipairs(a or {}) do if not seen[l] then seen[l] = true; table.insert(union, l) end end
            for _, l in ipairs(b or {}) do if not seen[l] then seen[l] = true; table.insert(union, l) end end
            if not a then table.insert(union, "Safe Crystal Retreat") end -- its default was on
            seed("Dropdown_OreOptions", union)
        end
        seed("Dropdown_OreOrder", list(cfg["Dropdown_" .. pre .. "Order"]))
        seed("Slider_OreDelay", cfg["Slider_" .. pre .. "Delay"])
        seed("Slider_OreHeight", cfg["Slider_" .. pre .. "Height"])
        -- Rafting: Natural Mode joined the safety options
        local safety = list(cfg.Dropdown_RaftSafetyOptions)
        if safety or cfg.Toggle_Rafting_NaturalMode ~= nil then
            local v = table.clone(safety or { "Auto-Recover", "Auto-Boost", "Auto-Evade", "Auto-Repair Beams" })
            if cfg.Toggle_Rafting_NaturalMode == true then table.insert(v, "Natural Mode (no teleports)") end
            seed("Dropdown_RaftSafety", v)
        end
        -- Debug logs
        if cfg.Toggle_ChompDebugLog ~= nil or cfg.Toggle_CaravanDebugLog ~= nil then
            local v = {}
            if cfg.Toggle_ChompDebugLog == true then table.insert(v, "Chomp Log") end
            if cfg.Toggle_CaravanDebugLog == true then table.insert(v, "Caravan Log") end
            seed("Dropdown_DebugLogs", v)
        end
        -- Toggle + slider pairs became one slider (0 = off)
        if cfg.Toggle_FPSCap ~= nil then
            seed("Slider_FPSCapOrOff", cfg.Toggle_FPSCap == true and (tonumber(cfg.Slider_FPSCap) or 60) or 0)
        end
        if cfg.Toggle_AFK_Rejoin ~= nil or cfg.Slider_AFK_Interval ~= nil then
            seed("Slider_AFKRejoin", cfg.Toggle_AFK_Rejoin == false and 0 or (tonumber(cfg.Slider_AFK_Interval) or 6))
        end
        -- Newer than the saved file: on until the user switches it off (came up off on an account that had never set it)
        seed("Toggle_AutopilotCrates", true)
        if changed then writefile(path, http:JSONEncode(cfg)) end
    end)
end

local Window = Rayfield:CreateWindow({
    Name = "Cow Hub [5b831c2]",
    Subtitle = "by Gemini & I",
    showIconOnly = true,
    theme = "frost",
    configuration = {
        autoSave = true,
        autoLoad = true,
        fileName = accountConfig,
        customFolder = "CowHub",
    },
    KeySystem = false
})
_G.CowHubWindow = Window

-- Tab bar order is creation order: make them all up front; each UI block below fills its own
local tabs = {}
for _, name in ipairs({ "Autopilot", "Farm", "Auction", "Rafting", "Raids", "Dailies", "Settings" }) do
    tabs[name] = Window:CreateTab({ Name = name, Icon = 4483362458 })
end

