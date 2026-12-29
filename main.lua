-- Apex Relics mod entrypoint: REPENTOGON guard, ordered core init, and dynamic item bootstrap.

local VERSION = "1.0.0"
local ALTAR_PAY_SFX = "ApexAltarPaySfx"

-- Append one module path per relic here (e.g., "scripts.items.normal.01_isaac").
local ITEM_MODULES = {
    "scripts.items.normal.01_isaac",
    "scripts.items.normal.02_magdalene",
    "scripts.items.normal.03_cain",
    "scripts.items.normal.04_judas",
    "scripts.items.normal.05_bluebaby",
    "scripts.items.normal.06_eve",
    "scripts.items.normal.07_samson",
    "scripts.items.normal.08_azazel",
    "scripts.items.normal.09_lazarus",
    "scripts.items.normal.10_eden",
    "scripts.items.normal.11_lost",
    "scripts.items.normal.12_lilith",
    "scripts.items.normal.13_keeper",
    "scripts.items.normal.14_apollyon",
    "scripts.items.normal.15_forgotten",
    "scripts.items.normal.16_bethany",
    "scripts.items.normal.17_jacob_esau",
    "scripts.items.tainted.18_t_isaac",
    "scripts.items.tainted.19_t_magdalene",
    "scripts.items.tainted.20_t_cain",
    "scripts.items.tainted.21_t_judas",
    "scripts.items.tainted.22_t_bluebaby",
    "scripts.items.tainted.23_t_eve",
    "scripts.items.tainted.24_t_samson",
    "scripts.items.tainted.25_t_azazel",
    "scripts.items.tainted.26_t_lazarus",
    "scripts.items.tainted.27_t_eden",
    "scripts.items.tainted.28_t_lost",
    "scripts.items.tainted.29_t_lilith",
    "scripts.items.tainted.30_t_keeper",
    "scripts.items.tainted.31_t_apollyon",
    "scripts.items.tainted.32_t_forgotten",
    "scripts.items.tainted.33_t_bethany",
    "scripts.items.tainted.34_t_jacob",
}

local MISSING_REPENTOGON_LINES = {
    "Apex Relics requires REPENTOGON",
    "(1.0.12e for Repentance 1.7.9b,",
    "or REPENTOGON Launcher for Repentance+).",
}

local function logDebug(message)
    if Isaac ~= nil and type(Isaac.DebugString) == "function" then
        Isaac.DebugString("[ApexRelics] " .. tostring(message))
    end
end

local function playSoundByName(soundName)
    if Isaac == nil or type(Isaac.GetSoundIdByName) ~= "function" or SFXManager == nil then
        return
    end
    local soundId = Isaac.GetSoundIdByName(soundName)
    if type(soundId) == "number" and soundId > 0 then
        local okSfx, sfx = pcall(SFXManager)
        if okSfx and sfx and type(sfx.Play) == "function" then
            pcall(sfx.Play, sfx, soundId, 1.0, 0, false, 1.0)
        end
    end
end

local function renderMissingRepentogonWarning()
    if Isaac == nil or type(Isaac.RenderText) ~= "function" then
        return
    end
    local screenW = (type(Isaac.GetScreenWidth) == "function") and Isaac.GetScreenWidth() or 480
    local screenH = (type(Isaac.GetScreenHeight) == "function") and Isaac.GetScreenHeight() or 270
    local startY = math.max(24, math.floor(screenH * 0.42))
    for i, line in ipairs(MISSING_REPENTOGON_LINES) do
        local textW = (type(Isaac.GetTextWidth) == "function") and Isaac.GetTextWidth(line) or (#line * 6)
        local x = math.max(8, math.floor((screenW - textW) * 0.5))
        local y = startY + (i - 1) * 14
        Isaac.RenderText(line, x, y, 1, 0.35, 0.35, 1)
    end
end

local mod = RegisterMod("Apex Relics", 1)
local Compat = require("scripts.core.compat")

if not Compat.IsRepentogonLoaded() then
    logDebug(table.concat(MISSING_REPENTOGON_LINES, " "))
    ApexRelics = {
        Mod = mod,
        Version = VERSION,
        RepentogonLoaded = false,
        Ctx = nil,
        RegisterRelicModule = function()
            return false
        end,
    }
    if mod and type(mod.AddCallback) == "function" and ModCallbacks ~= nil and ModCallbacks.MC_POST_RENDER ~= nil then
        mod:AddCallback(ModCallbacks.MC_POST_RENDER, renderMissingRepentogonWarning)
    end
    return ApexRelics
end

local Registry = require("scripts.core.registry")
local SaveManager = require("scripts.core.save_manager")
local BaseStats = require("scripts.core.base_stats")
local Q5Vfx = require("scripts.core.q5_vfx")
local PoolManager = require("scripts.core.pool_manager")
local AltarManager = require("scripts.core.altar_manager")
local EIDIntegration = require("scripts.core.eid_integration")
local MCMConfig = require("scripts.core.mcm_config")
local Utils = require("scripts.core.utils")

local ctx = {
    Compat = Compat,
    Registry = Registry,
    SaveManager = SaveManager,
    BaseStats = BaseStats,
    Q5Vfx = Q5Vfx,
    PoolManager = PoolManager,
    Utils = Utils,
}

local registeredModules = {}

local function registerRelicModule(modDef)
    if type(modDef) ~= "table" or type(modDef.Key) ~= "string" or modDef.Key == "" or type(modDef.Init) ~= "function" then
        return false
    end
    if registeredModules[modDef.Key] ~= nil then
        return false
    end
    local ok, err = pcall(modDef.Init, mod, ctx)
    if not ok then
        logDebug("Failed to initialize relic module '" .. modDef.Key .. "': " .. tostring(err))
        return false
    end
    registeredModules[modDef.Key] = modDef
    return true
end

ApexRelics = {
    Mod = mod,
    Version = VERSION,
    RepentogonLoaded = true,
    Ctx = ctx,
    RegisterRelicModule = registerRelicModule,
}

local function onRelicCollected(player, relicDef)
    Q5Vfx.TriggerAwakening(player, relicDef)
end

local function onAltarRelicCollected(player, relicDef)
    playSoundByName(ALTAR_PAY_SFX)
    onRelicCollected(player, relicDef)
end

-- Ordered core initialization
Registry.ResolveItemIds()
SaveManager.Init(mod)
BaseStats.Init(mod, ctx)
Q5Vfx.Init(mod)
PoolManager.Init(mod, { onRelicCollected = onRelicCollected })
AltarManager.Init(mod, { onRelicCollected = onAltarRelicCollected })
EIDIntegration.Init(mod)
MCMConfig.Init(mod)

-- Dynamic item module bootstrap
for _, modulePath in ipairs(ITEM_MODULES) do
    local ok, modDef = pcall(require, modulePath)
    if not ok then
        logDebug("Failed to load relic module '" .. tostring(modulePath) .. "': " .. tostring(modDef))
    elseif type(modDef) == "table" then
        ApexRelics.RegisterRelicModule(modDef)
    else
        logDebug("Relic module '" .. tostring(modulePath) .. "' did not return a table definition")
    end
end

return ApexRelics
