-- ==========================
-- FILE SAVING SYSTEM
-- ==========================
local COWHUB_DIR = "cowhub"
local resolveCowHubPath
do
    local resolvedPaths = {}

    function resolveCowHubPath(fileName, subFolder)
        local cacheKey = (subFolder and (subFolder .. "/") or "") .. fileName
        if resolvedPaths[cacheKey] then
            return resolvedPaths[cacheKey]
        end

        local targetDir = COWHUB_DIR
        if makefolder then
            if isfolder then
                if not isfolder(COWHUB_DIR) then
                    pcall(makefolder, COWHUB_DIR)
                end
            else
                pcall(makefolder, COWHUB_DIR)
            end
        end

        if subFolder then
            targetDir = COWHUB_DIR .. "/" .. subFolder
            if makefolder then
                if isfolder then
                    if not isfolder(targetDir) then
                        pcall(makefolder, targetDir)
                    end
                else
                    pcall(makefolder, targetDir)
                end
            end
        end

        local hasFolder = false
        if isfolder then
            hasFolder = isfolder(targetDir)
        elseif makefolder then
            hasFolder = true
        end

        if not hasFolder then
            resolvedPaths[cacheKey] = fileName
            return fileName
        end

        local folderPath = targetDir .. "/" .. fileName

        -- Migrate legacy files into new directory if present
        local legacyPaths = { fileName }
        if subFolder then
            table.insert(legacyPaths, COWHUB_DIR .. "/" .. fileName)
        end

        for _, oldPath in ipairs(legacyPaths) do
            if isfile and isfile(oldPath) and (not isfile(folderPath)) then
                if readfile and writefile then
                    local ok, content = pcall(readfile, oldPath)
                    if ok and content then
                        pcall(writefile, folderPath, content)
                        local deleteFn = delfile or deletefile
                        if deleteFn then pcall(deleteFn, oldPath) end
                    end
                end
            end
        end

        resolvedPaths[cacheKey] = folderPath
        return folderPath
    end
end

-- A state file of this account only. `fresh`: don't start from the shared one of earlier versions
function hub.accountPath(fileName, fresh)
    local own = resolveCowHubPath((string.gsub(fileName, "%.json$", "_" .. game:GetService("Players").LocalPlayer.UserId .. ".json")))
    if not fresh then
        pcall(function()
            local shared = resolveCowHubPath(fileName)
            if not isfile(own) and isfile(shared) then writefile(own, readfile(shared)) end
        end)
    end
    return own
end

local saveWebhook, WEBHOOK_URL
do
    local configFileName = resolveCowHubPath("CowScannerWebhook.txt")

    local function loadWebhook()
        if isfile and readfile and isfile(configFileName) then
            local success, result = pcall(function() return readfile(configFileName) end)
            if success and result then return result end
        end
        return ""
    end

    function saveWebhook(url)
        if writefile then
            pcall(function() writefile(configFileName, url) end)
        end
    end

    WEBHOOK_URL = loadWebhook()
end

-- ==========================
-- PERSISTENT SETTINGS (CowHub_Settings.json)
-- ==========================
local speedToOption = {
    [0.4] = "Very Slow (0.4x)",
    [0.6] = "Slow (0.6x)",
    [1.0] = "Normal (1.0x)",
    [1.6] = "Fast (1.6x)",
}

local optionToSpeed = {
    ["Very Slow (0.4x)"] = 0.4,
    ["Slow (0.6x)"] = 0.6,
    ["Normal (1.0x)"] = 1.0,
    ["Fast (1.6x)"] = 1.6,
}

local settings = {
    fileName = hub.accountPath("CowHub_Settings.json"),
    data = {},
}

function settings.load()
    if not (isfile and readfile and isfile(settings.fileName)) then
        return
    end
    local success, content = pcall(function()
        return readfile(settings.fileName)
    end)
    if not success or not content or content == "" then
        return
    end
    local decodeSuccess, decoded = pcall(function()
        return HttpService:JSONDecode(content)
    end)
    if decodeSuccess and type(decoded) == "table" then
        settings.data = decoded

        if decoded.WalkingSpeed then
            local spd = tonumber(decoded.WalkingSpeed)
            if spd and speedToOption[spd] then
                farm.patternSpeed = spd
            end
        elseif decoded.WalkingSpeedOption then
            local spd = optionToSpeed[decoded.WalkingSpeedOption]
            if spd then
                farm.patternSpeed = spd
            end
        end

        if decoded.RetreatWalkSpeed then
            local rSpd = tonumber(decoded.RetreatWalkSpeed)
            if rSpd and rSpd >= 16 and rSpd <= 50 then
                dodge.walkSpeed = rSpd
            end
        end
    end
end

function settings.save()
    if not writefile then return end
    settings.data.WalkingSpeed = farm.patternSpeed
    settings.data.WalkingSpeedOption = speedToOption[farm.patternSpeed] or "Normal (1.0x)"
    settings.data.RetreatWalkSpeed = dodge.walkSpeed
    pcall(function()
        local encoded = HttpService:JSONEncode(settings.data)
        writefile(settings.fileName, encoded)
    end)
end

settings.load()

