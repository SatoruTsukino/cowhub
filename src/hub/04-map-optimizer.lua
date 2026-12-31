-- ==========================
-- MAP & ASSET OPTIMIZER (Anti-Lag, Potato Mode & Streaming Watcher)
-- ==========================
local mapOptimizer = {
    enabled = false,
    autoCleanStreamed = true,
    removeTextures = true,
    disableShadows = true,
    disableParticles = true,
    optimizeTerrain = true,
    descendantConnection = nil,
}

-- Runs on every streamed instance (DescendantAdded): pcall a named function so no closure is allocated per call
local function optimizeOne(inst)
        if inst:IsA("BasePart") then
            if mapOptimizer.disableShadows then
                inst.CastShadow = false
            end
            if mapOptimizer.removeTextures then
                inst.Material = Enum.Material.SmoothPlastic
                inst.Reflectance = 0
            end
        elseif inst:IsA("Decal") or inst:IsA("Texture") then
            if mapOptimizer.removeTextures then
                inst.Transparency = 1
            end
        elseif inst:IsA("ParticleEmitter") or inst:IsA("Trail") or inst:IsA("Smoke") or inst:IsA("Fire") or inst:IsA("Sparkles") or inst:IsA("Beam") then
            if mapOptimizer.disableParticles then
                inst.Enabled = false
            end
        elseif inst:IsA("PointLight") or inst:IsA("SpotLight") or inst:IsA("SurfaceLight") then
            if mapOptimizer.disableShadows then
                inst.Shadows = false
            end
        elseif inst:IsA("PostEffect") then
            if mapOptimizer.disableParticles then
                inst.Enabled = false
            end
        elseif inst:IsA("Highlight") then
            if inst.Name ~= "ManatiteHighlight" and inst.Name ~= "MithrilHighlight" then
                inst.Enabled = false
            end
        end
end

function mapOptimizer.optimizeInstance(inst)
    if inst then pcall(optimizeOne, inst) end
end

function mapOptimizer.applyLighting()
    pcall(function()
        Lighting.GlobalShadows = false
        Lighting.FogEnd = 9e9
        for _, child in ipairs(Lighting:GetChildren()) do
            if child:IsA("PostEffect") then
                child.Enabled = false
            end
        end
    end)
    pcall(function()
        if settings and settings().Rendering then
            settings().Rendering.QualityLevel = 1
        end
    end)
end

function mapOptimizer.applyTerrain()
    pcall(function()
        local terrain = workspace:FindFirstChildOfClass("Terrain") or workspace.Terrain
        if terrain then
            terrain.WaterWaveSize = 0
            terrain.WaterWaveSpeed = 0
            terrain.WaterReflectance = 0
            if sethiddenproperty then
                pcall(function() sethiddenproperty(terrain, "Decoration", false) end)
            end
        end
    end)
end

function mapOptimizer.applyToWorld()
    mapOptimizer.applyLighting()
    mapOptimizer.applyTerrain()

    task.spawn(function()
        local descendants = workspace:GetDescendants()
        local batch = 350
        for i, inst in ipairs(descendants) do
            if not mapOptimizer.enabled then break end
            mapOptimizer.optimizeInstance(inst)
            if i % batch == 0 then
                task.wait()
            end
        end
    end)
end

function mapOptimizer.startStreamHook()
    if not mapOptimizer.descendantConnection then
        mapOptimizer.descendantConnection = workspace.DescendantAdded:Connect(function(inst)
            if mapOptimizer.enabled and mapOptimizer.autoCleanStreamed then
                mapOptimizer.optimizeInstance(inst)
            end
        end)
        table.insert(scriptConnections, mapOptimizer.descendantConnection)
    end
end

function mapOptimizer.stopStreamHook()
    if mapOptimizer.descendantConnection then
        pcall(function() mapOptimizer.descendantConnection:Disconnect() end)
        mapOptimizer.descendantConnection = nil
    end
end

manatite = {
    auto = false,
    delay = 0.1,
    heightOffset = 2.5,
    order = "Nearest Available", -- "Nearest Available", "Alphabetical (A-Z)", "Largest Crystal Yield"
    model = nil,
    target = nil,
    payload = nil,
    lastChompTime = 0,
    lastTeleportTime = 0,
    lastSearchTime = 0,
    lastFolderSearch = 0,
    startTime = 0,
    blacklist = setmetatable({}, { __mode = "k" }),
    lastBlacklistCleanup = 0,
    payloadCache = {},
    showESP = false,
    visuals = {},
    espConn = nil,
    cachedFolder = nil,
    cachedModels = {},
    lastCacheTime = 0,
    yieldAttributes = {
        "CrystalYield",
        "crystalYield",
        "Crystal_Yield",
        "crystal_yield",
        "Crystal Yield",
        "Yield",
        "yield",
        "Crystals",
        "crystals",
        "CrystalAmount",
        "crystalAmount",
        "CrystalCount",
        "crystalCount",
        "RemainingYield",
        "remainingYield",
        "YieldRemaining",
        "yieldRemaining",
    },
}

-- Mithril Farm & ESP State Table
mithril = {
    auto = false,
    delay = 0.1,
    heightOffset = 2.5,
    order = "Nearest Available", -- "Nearest Available", "Alphabetical (A-Z)"
    model = nil,
    orePart = nil,
    payload = nil,
    lastChompTime = 0,
    lastTeleportTime = 0,
    lastSearchTime = 0,
    lastFolderSearch = 0,
    startTime = 0,
    blacklist = setmetatable({}, { __mode = "k" }),
    lastBlacklistCleanup = 0,
    payloadCache = {},
    showESP = false,
    visuals = {},
    espConn = nil,
    cachedFolder = nil,
    cachedModels = {},
    lastCacheTime = 0,
}

local function stopCharacterVelocity()
    pcall(function()
        if root and root:IsA("BasePart") then
            root.AssemblyLinearVelocity = Vector3.zero
            root.AssemblyAngularVelocity = Vector3.zero
        end
    end)
    for _, part in ipairs(charBaseParts) do
        if part and part.Parent and part:IsA("BasePart") then
            pcall(function()
                part.AssemblyLinearVelocity = Vector3.zero
                part.AssemblyAngularVelocity = Vector3.zero
            end)
        end
    end
end

local isRewardDismissButton
do
    local function isGuiObjectTrulyVisible(obj)
        if not obj or not obj:IsA("GuiObject") then return false end
        if not obj.Visible then return false end

        local absSize = nil
        local absPos = nil
        pcall(function()
            absSize = obj.AbsoluteSize
            absPos = obj.AbsolutePosition
        end)
        if not absSize or not absPos then return false end
        if absSize.X < 4 or absSize.Y < 4 then return false end

        local cam = workspace.CurrentCamera
        local vp = cam and cam.ViewportSize
        if vp then
            if (absPos.X + absSize.X) <= 0 or absPos.X >= vp.X
                or (absPos.Y + absSize.Y) <= 0 or absPos.Y >= vp.Y then
                return false
            end
        end

        local cur = obj.Parent
        while cur and cur:IsA("GuiObject") do
            if not cur.Visible then return false end
            if cur:IsA("CanvasGroup") and cur.GroupTransparency >= 0.95 then
                return false
            end
            cur = cur.Parent
        end

        if cur and (cur:IsA("ScreenGui") or cur:IsA("BillboardGui") or cur:IsA("SurfaceGui")) then
            if not cur.Enabled then return false end
        end

        return true
    end

    hub.guiVisible = isGuiObjectTrulyVisible

    function isRewardDismissButton(desc)
        if not desc or not desc:IsA("GuiButton") then return false end
        if not isGuiObjectTrulyVisible(desc) then return false end

        local name = desc.Name:lower()
        local text = (desc:IsA("TextButton") and desc.Text:lower()) or ""
        local attrLabel = desc:GetAttribute("AccessibilityLabel")
        local label = (typeof(attrLabel) == "string" and attrLabel:lower()) or ""

        -- Explicit Reject: Never click buttons that equip / wear items
        if name:find("wear") or name:find("equip")
            or text:find("wear") or text:find("equip") or text:find("try on") or text:find("put on")
            or label:find("wear") or label:find("equip") then
            return false
        end

        -- Match safe dismiss / close / accept buttons
        local isDismiss = false
        if name == "secondary" or name == "keepraiding" or name == "notnow"
            or name:find("close") or name:find("done") or name:find("claim") or name:find("accept")
            or name:find("okay") or name == "ok" or name:find("dismiss") or name:find("cancel") then
            isDismiss = true
        elseif name == "primary" then
            -- Primary button is ONLY safe if it does not wear items (e.g. "Done", "Open another", "Claim", "Accept", "OK", "Continue")
            if text == "done" or text:find("done") or text:find("claim") or text:find("accept") or text:find("okay") or text == "ok" or text:find("open another") or text:find("continue") then
                isDismiss = true
            elseif text == "" and (label:find("done") or label:find("claim") or label:find("close") or label:find("accept")) then
                isDismiss = true
            end
        elseif text == "done" or text:find("done") or text:find("close") or text:find("claim") or text:find("accept") or text:find("okay") or text == "ok" or text:find("not now") or text:find("keep raiding") or text:find("keep knocking") or text:find("thank you") or text:find("sweet") or text:find("treat") or text:find("great") then
            isDismiss = true
        elseif label:find("done") or label:find("close") or label:find("claim") or label:find("accept") or label:find("okay") or label:find("not now") or label:find("keep raiding") then
            isDismiss = true
        end

        return isDismiss
    end
end

local function activateGuiButton(desc, vi)
    if not desc then return false end
    local activated = false
    pcall(function()
        if firesignal then
            pcall(function() firesignal(desc.Activated) end)
            pcall(function() firesignal(desc.MouseButton1Click) end)
            activated = true
        end
        if getconnections then
            pcall(function()
                for _, c in ipairs(getconnections(desc.Activated)) do
                    if c.Function then pcall(c.Function); activated = true end
                end
                for _, c in ipairs(getconnections(desc.MouseButton1Click)) do
                    if c.Function then pcall(c.Function); activated = true end
                end
            end)
        end
        if vi and vi.SendMouseButtonEvent then
            pcall(function()
                local abs = desc.AbsolutePosition + (desc.AbsoluteSize * 0.5)
                vi:SendMouseButtonEvent(abs.X, abs.Y, 0, true, game, 1)
                task.wait(0.04)
                vi:SendMouseButtonEvent(abs.X, abs.Y, 0, false, game, 1)
                activated = true
            end)
        end
    end)
    return activated
end

-- Visual ESP State Tables
local penESP = {
    show = false,
    visualizer = nil,
}

local chestESP = {
    show = false,
    visuals = {},
    pending = {}, -- chests seen before their parts streamed in; retried on the 2s scan
    highlight = nil,
    billboard = nil,
    espConn = nil,
    childAddedConn = nil,
    childRemovedConn = nil,
    descendantAddedConn = nil,
    descendantRemovingConn = nil,
}

-- Node Pathfinding & Memoization

-- Chomp & Aura Cooldowns

-- Background Caching & Auto-Fishing Variables

-- Mob Attack Dodge Variables (Run Away & Surface Retreat)

-- Aerial Retreat Variables (Low-Health Emergency Retreat)

-- Scanner & File System Variables
local httpRequest = (request or http_request or (http and http.request) or (syn and syn.request))

-- FPS Variables


