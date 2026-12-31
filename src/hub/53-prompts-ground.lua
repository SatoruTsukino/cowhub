-- PROMPT DISMISS BEGIN (scripts/test_autopilot.py runs this block with stubs)
-- Windows the game opens by itself: quest offers, feedback, update notes, invites. Only their "no" button is
-- pressed, never one that accepts, buys, joins or sends something.
hub.PROMPT_WORDS = { ["no thanks"] = true, ["not now"] = true, ["maybe later"] = true, ["later"] = true, ["got it"] = true, ["dismiss"] = true }
hub.PROMPT_CLOSE = { -- windows whose "no" button says something else
    CowStartupUpdates = "Close", CowOldPartyBugReport = "CloseReport", CowEpochBlueInvite = "NotNow",
    CowPrimordialSeal = "Dismiss", CowFeedbackPrompt = "DismissFeedback", NorthRiverFieldRaids = "Close",
}
-- One window for the raid summary, the sign-up, the blacksmith and herd invitations: only the summary closes by itself
hub.PROMPT_TITLE = { NorthRiverFieldRaids = "Back from the fields" }
-- The human check is the player's to answer; the others are opened on purpose, by the player or the hub
hub.PROMPT_KEEP = { "botcheck", "npcdialogue", "menulayer", "votekick", "joinup", "profilesetup", "tutorial", "raftyard",
    "communitycode", "crafting", "rayfield", "cowhub", "hud", "shop", "plot", "construction", "auction", "loading" }
hub.promptTries = setmetatable({}, { __mode = "k" })

function hub.promptTitle(gui)
    local label = gui:FindFirstChild("Title", true)
    return label and label:IsA("TextLabel") and label.Text or nil
end

function hub.promptButton(gui)
    if not gui:IsA("ScreenGui") or not gui.Enabled then return nil end
    local name = string.lower(gui.Name)
    for _, keep in ipairs(hub.PROMPT_KEEP) do
        if string.find(name, keep, 1, true) then return nil end
    end
    local close, title = hub.PROMPT_CLOSE[gui.Name], hub.PROMPT_TITLE[gui.Name]
    if title and hub.promptTitle(gui) ~= title then return nil end
    for _, d in ipairs(gui:GetDescendants()) do
        if d:IsA("GuiButton") then
            local text = d:IsA("TextButton") and string.match(string.lower(d.Text), "^%s*(.-)%s*$") or ""
            if (d.Name == close or hub.PROMPT_WORDS[text]) and hub.guiVisible(d) then return d end
        end
    end
    return nil
end

-- Three tries per button: one that stays up belongs to something else
function hub.dismissPrompts()
    local pg = plr:FindFirstChildOfClass("PlayerGui")
    if fieldraid.autoDismiss == false or farm.botCheckActive or not pg then return end
    for _, gui in ipairs(pg:GetChildren()) do
        local button = hub.promptButton(gui)
        if button and (hub.promptTries[button] or 0) < 3 then
            hub.promptTries[button] = (hub.promptTries[button] or 0) + 1
            hub.pressButton(button)
        end
    end
end
-- PROMPT DISMISS END

-- GROUND RECOVERY BEGIN (scripts/test_autopilot.py runs this block with stubs)
-- A cow whose feet are under the floor can't walk: MoveTo and jumps do nothing (measured 2026-12-29 in a field raid,
-- hooves 2.4 studs under the ground, over 3 minutes). Standing normally the hooves are level with it.
hub.ground = {
    SINK = 1,          -- studs the hooves may be under the floor
    HOLD = 1.5,        -- seconds stuck on the same spot before it is moved
    DRAG = 3,          -- seconds under the floor while still sliding along
    TRIES = 4, REST = 60, -- still buried after this many moves: leave it alone for a minute
    FALL = 40,         -- studs under the last good spot, falling, with nothing below
    NEAR = 150,        -- the last good spot is only used this close by
    tries = 0, restUntil = 0, count = 0,
    heldAt = -math.huge, -- last teleport by a farm
}

function hub.floorRay(from, length)
    local params = RaycastParams.new()
    params.FilterDescendantsInstances = { resolveCharacter() }
    params.RespectCanCollide = true
    params.IgnoreWater = true
    local r = caravan.root()
    if r then params.CollisionGroup = r.CollisionGroup end -- only what can hold the cow
    return workspace:Raycast(from, Vector3.new(0, -length, 0), params)
end

function hub.insideSolid(r)
    local params = OverlapParams.new()
    params.FilterDescendantsInstances = { resolveCharacter() }
    params.RespectCanCollide = true
    if #workspace:GetPartsInPart(r, params) > 0 then return true end
    local cell = Vector3.new(2, 2, 2)
    local ok, materials, fill = pcall(function()
        return workspace.Terrain:ReadVoxels(Region3.new(r.Position - cell, r.Position + cell):ExpandToGrid(4), 4)
    end)
    if not ok then return false end
    local m = materials[1][1][1]
    return m ~= Enum.Material.Air and m ~= Enum.Material.Water and fill[1][1][1] > 0.5
end

-- "buried", studs under the floor | "wedged" (inside something, no floor under it) | "falling" (out of the map) | nil
function hub.groundTrouble(r, feet)
    local floor = hub.floorRay(r.Position, 500)
    local sink = floor and floor.Position.Y - feet or -math.huge
    if sink > hub.ground.SINK then return "buried", sink end
    local good = hub.ground.good
    if not floor and good and r.AssemblyLinearVelocity.Y < -50 and r.Position.Y < good.Position.Y - hub.ground.FALL then return "falling" end
    if sink < -1.5 and math.abs(r.AssemblyLinearVelocity.Y) < 5 and hub.insideSolid(r) then return "wedged" end
    return nil, sink
end

-- Where to put the cow: straight up onto the floor it is under, else back to where it last stood normally
function hub.groundSpot(r, feet, kind, sink)
    local g = hub.ground
    if g.tries <= 2 and kind == "buried" then return r.CFrame + Vector3.new(0, sink + 1, 0) end
    if g.tries <= 2 and kind == "wedged" then
        for up = 4, 24, 4 do
            local top = hub.floorRay(r.Position + Vector3.new(0, up, 0), up + 4)
            if top and top.Position.Y > feet + 1 then return r.CFrame + Vector3.new(0, top.Position.Y - feet + 1, 0) end
        end
    end
    -- Ashore on a voyage the last good spot may be a deck that has moved on
    if g.good and not rafting.onTeam() and (g.good.Position - r.Position).Magnitude < g.NEAR then
        return g.good + Vector3.new(0, 1, 0)
    end
    return nil
end

function hub.recoverGround(now)
    local g = hub.ground
    local c, r, h = resolveCharacter(), caravan.root(), caravan.humanoid()
    local hoof = c and c:FindFirstChild("HoofCollider", true)
    if not r or not h or not hoof or r.Anchored or h.Sit or h.PlatformStand or caravan.blocked()
        or c:GetAttribute("CowSitting") == true or plr:GetAttribute("CowRebirthing") == true
        or dodge.isUnderground or aerial.active
        or now - g.heldAt < 1 then -- a farm holds it there: the miner keeps its hooves inside the ore
        g.since = nil
        return
    end
    local feet = hoof.Position.Y - hoof.Size.Y / 2
    local kind, sink = hub.groundTrouble(r, feet)
    if not kind then
        g.since = nil
        if math.abs(sink) < 0.5 then
            if not rafting.onTeam() then g.good = r.CFrame end
            -- Standing for a while, not just dropping back in
            g.fineAt = g.fineAt or now
            if now - g.fineAt > 3 then g.tries = 0 end
        end
        return
    end
    g.fineAt = nil
    if now < g.restUntil then return end
    if not g.since or g.kind ~= kind then
        g.kind, g.since, g.stillAt, g.pos = kind, now, now, r.Position
        return
    end
    if (r.Position - g.pos).Magnitude > 1 then g.stillAt, g.pos = now, r.Position end
    if not (now - g.stillAt >= g.HOLD or kind == "buried" and now - g.since >= g.DRAG or kind == "falling" and now - g.since >= 0.4) then return end
    g.since = nil
    g.tries += 1
    if g.tries > g.TRIES then
        g.tries, g.restUntil = 0, now + g.REST
        return
    end
    local spot = hub.groundSpot(r, feet, kind, sink)
    if not spot then return end
    g.count += 1
    g.last = string.format("%s%s at %s, try %d", kind, sink and string.format(" %.1f studs", sink) or "", tostring(r.Position), g.tries)
    caravan.teleport(spot)
    g.heldAt = -math.huge
end
-- GROUND RECOVERY END

hub.spawn(function()
    while true do
        task.wait(0.25)
        pcall(hub.recoverGround, os.clock())
    end
end)

function hub.pressButton(button)
    if firesignal then
        pcall(firesignal, button.Activated)
    else
        activateGuiButton(button)
    end
end

hub.spawn(function()
    while true do
        task.wait(1)
        pcall(hub.dismissPrompts)
    end
end)

do
    local ProximityPromptService = game:GetService("ProximityPromptService")
    if ProximityPromptService then
        pcall(function()
            hub.track(ProximityPromptService.PromptTriggered:Connect(function(prompt, playerWhoTriggered)
                if playerWhoTriggered == (plr or Players.LocalPlayer) and prompt then
                    local promptName = ""
                    local pName = ""
                    local grandParentName = ""
                    pcall(function()
                        promptName = prompt.Name:lower()
                        if prompt.Parent then
                            pName = prompt.Parent.Name:lower()
                            if prompt.Parent.Parent then
                                grandParentName = prompt.Parent.Parent.Name:lower()
                            end
                        end
                    end)
                    -- Field Raid harvest chests close via the game's CloseChest flow; a dismiss Escape there opens the Roblox menu
                    if promptName == "openharvestchest" then return end
                    if promptName:find("chest") or pName:find("chest") or grandParentName:find("chest") or pName == "localteamchest" or grandParentName == "localteamchest" then
                        rafting.pollRewardGuiUntilDismissed(8.0)
                    end
                end
            end))
        end)
    end
end

task.spawn(function()
    local pg = nil
    pcall(function()
        pg = (plr or Players.LocalPlayer):WaitForChild("PlayerGui", 5)
    end)
    if pg then
        hub.track(pg.ChildAdded:Connect(function(child)
            local childName = nil
            pcall(function() childName = child.Name end)
            if not childName then return end

            if rafting.autoDismissRewardGui and (childName == "RewardBoxReveal" or childName:find("Reveal") or childName:find("Reward")) then
                task.wait(0.2)
                rafting.dismissChestRewardGui()
            end
        end))
    end
end)

