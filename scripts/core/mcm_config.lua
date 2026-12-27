-- Mod Config Menu (MCM) settings synced directly with SaveManager.

local SaveManager = require("scripts.core.save_manager")

local MCMConfig = {}

local CATEGORY = "Apex Relics"

local PRESETS = { "low", "standard", "high" }
local PRESET_LABELS = {
    low = "Low (0.5x)",
    standard = "Standard (1x)",
    high = "High (1.75x)",
}
local PRESET_TO_INDEX = {
    low = 1,
    standard = 2,
    high = 3,
}

local function normalizePresetIndex(val)
    local n = math.floor(tonumber(val) or 2)
    if n < 1 then
        return #PRESETS
    elseif n > #PRESETS then
        return 1
    end
    return n
end

function MCMConfig.Init(_mod)
    if ModConfigMenu == nil or type(ModConfigMenu.AddSetting) ~= "function" then
        return
    end
    local optType = ModConfigMenu.OptionType
    if type(optType) ~= "table" then
        return
    end

    if type(ModConfigMenu.RemoveCategory) == "function" then
        ModConfigMenu.RemoveCategory(CATEGORY)
    end

    ModConfigMenu.AddSetting(CATEGORY, nil, {
        Type = optType.BOOLEAN,
        CurrentSetting = function()
            return SaveManager.GetConfig().pityAltarEnabled == true
        end,
        Display = function()
            local enabled = SaveManager.GetConfig().pityAltarEnabled == true
            return "Mom Pity Altar: " .. (enabled and "On" or "Off")
        end,
        OnChange = function(val)
            SaveManager.GetConfig().pityAltarEnabled = (val == true)
            SaveManager.Save()
        end,
        Info = {
            "Spawn a non-lethal Apex Altar after Mom if your relic was not found.",
        },
    })

    ModConfigMenu.AddSetting(CATEGORY, nil, {
        Type = optType.NUMBER,
        Minimum = 1,
        Maximum = #PRESETS,
        CurrentSetting = function()
            local preset = SaveManager.GetConfig().spawnRatePreset
            return PRESET_TO_INDEX[preset] or 2
        end,
        Display = function()
            local preset = SaveManager.GetConfig().spawnRatePreset or "standard"
            local label = PRESET_LABELS[preset] or PRESET_LABELS.standard
            return "Spawn Rate: " .. label
        end,
        OnChange = function(val)
            local idx = normalizePresetIndex(val)
            SaveManager.GetConfig().spawnRatePreset = PRESETS[idx]
            SaveManager.Save()
        end,
        Info = {
            "Adjust natural Q5 relic pedestal spawn probability (Low / Standard / High).",
        },
    })

    ModConfigMenu.AddSetting(CATEGORY, nil, {
        Type = optType.BOOLEAN,
        CurrentSetting = function()
            return SaveManager.GetConfig().giantbookEnabled == true
        end,
        Display = function()
            local enabled = SaveManager.GetConfig().giantbookEnabled == true
            return "Giantbook Awakening: " .. (enabled and "On" or "Off")
        end,
        OnChange = function(val)
            SaveManager.GetConfig().giantbookEnabled = (val == true)
            SaveManager.Save()
        end,
        Info = {
            "Play the full-screen Giantbook animation on first Q5 relic pickup.",
        },
    })
end

return MCMConfig
