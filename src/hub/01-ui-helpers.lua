-- ==========================
-- OPTION DROPDOWNS (one multi-select dropdown in place of a cluster of on/off toggles)
-- ==========================
-- Each option is { label, default, fn }: fn is the old toggle's callback. The dropdown remembers
-- which options are on, and on every change calls fn(true|false) only for options whose state
-- flipped, so each behaves exactly like the toggle it replaced. Defaults apply without calling fn,
-- as a toggle's CurrentValue did.
local ui = { optionDropdowns = {} }

function ui.optionDropdown(tab, name, flag, options)
    local state, labels, initial = {}, {}, {}
    for _, opt in ipairs(options) do
        state[opt.label] = opt.default == true
        table.insert(labels, opt.label)
        if opt.default == true then table.insert(initial, opt.label) end
    end
    local entry = { options = options, state = state }
    entry.handle = tab:CreateDropdown({
        Name = name,
        Options = labels,
        CurrentOption = initial,
        MultipleOptions = true,
        Flag = flag,
        Callback = function(selected)
            if type(selected) ~= "table" then selected = { selected } end
            local on = {}
            for _, label in ipairs(selected) do on[label] = true end
            for _, opt in ipairs(options) do
                local want = on[opt.label] == true
                if state[opt.label] ~= want then
                    state[opt.label] = want
                    opt.fn(want)
                end
            end
        end,
    })
    ui.optionDropdowns[flag] = entry
    return entry.handle
end

-- Turn one option of an option dropdown on or off, firing its callback (used by AFK resume).
function ui.setOption(flag, label, value)
    local entry = ui.optionDropdowns[flag]
    if not entry then return end
    local selected = {}
    for _, opt in ipairs(entry.options) do
        local on = entry.state[opt.label]
        if opt.label == label then on = value == true end
        if on then table.insert(selected, opt.label) end
    end
    pcall(function() entry.handle:Set(selected) end)
    -- Set normally fires the callback above; if it did not, apply the change here.
    value = value == true
    if entry.state[label] ~= nil and entry.state[label] ~= value then
        entry.state[label] = value
        for _, opt in ipairs(entry.options) do
            if opt.label == label then opt.fn(value) end
        end
    end
end

local function safeNotify(opts)
    if not Window or not opts then return end
    pcall(function()
        if Window.Notify then
            Window:Notify(opts)
        end
    end)
end

