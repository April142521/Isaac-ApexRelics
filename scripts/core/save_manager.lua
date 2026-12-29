-- Persistent save state, Glowing Hourglass rollback, and R Key lifecycle.

local Compat = require("scripts.core.compat")
local Registry = require("scripts.core.registry")

local SaveManager = {}

local SCHEMA_VERSION = 1

local VALID_SPAWN_PRESETS = {
    low = true,
    standard = true,
    high = true,
}

local modRef = nil
local config = nil
local runState = nil
local hourglassSnapshots = {}
local explicitHourglassSave = {}

local function defaultConfig()
    return {
        pityAltarEnabled = true,
        spawnRatePreset = "standard",
        giantbookEnabled = true,
    }
end

local function defaultPlayerState()
    return {
        spawned = false,
        collected = false,
        relicData = {},
    }
end

local function defaultRunState()
    return {
        altarSpawned = false,
        players = {},
        unpaidAltars = {},
        naturalPedestals = {},
        edenChoices = {},
    }
end

local function deepCopy(value, seen)
    if type(value) ~= "table" then
        return value
    end
    seen = seen or {}
    if seen[value] then
        return seen[value]
    end
    local copy = {}
    seen[value] = copy
    for k, v in pairs(value) do
        copy[deepCopy(k, seen)] = deepCopy(v, seen)
    end
    return copy
end

local function sanitizeConfig(raw)
    local clean = defaultConfig()
    if type(raw) ~= "table" then
        return clean
    end
    if type(raw.pityAltarEnabled) == "boolean" then
        clean.pityAltarEnabled = raw.pityAltarEnabled
    end
    if type(raw.spawnRatePreset) == "string" and VALID_SPAWN_PRESETS[raw.spawnRatePreset] then
        clean.spawnRatePreset = raw.spawnRatePreset
    end
    if type(raw.giantbookEnabled) == "boolean" then
        clean.giantbookEnabled = raw.giantbookEnabled
    end
    return clean
end

local function sanitizePedestalMap(rawMap)
    local out = {}
    if type(rawMap) ~= "table" then
        return out
    end
    for seedKey, entry in pairs(rawMap) do
        if type(seedKey) == "string" and seedKey ~= "" and type(entry) == "table" then
            if type(entry.slotKey) == "string" and entry.slotKey ~= ""
                and type(entry.relicKey) == "string" and entry.relicKey ~= ""
                and type(entry.itemId) == "number" and entry.itemId > 0 then
                out[seedKey] = {
                    slotKey = entry.slotKey,
                    relicKey = entry.relicKey,
                    itemId = math.floor(entry.itemId),
                }
            end
        end
    end
    return out
end

local function sanitizeEdenChoices(rawMap)
    local out = {}
    if type(rawMap) ~= "table" then
        return out
    end
    for seedKey, entry in pairs(rawMap) do
        if type(seedKey) == "string" and seedKey ~= "" and type(entry) == "table" then
            if type(entry.slotKey) == "string" and entry.slotKey ~= ""
                and type(entry.choice) == "string" and entry.choice ~= ""
                and type(entry.groupId) == "string" and entry.groupId ~= ""
                and type(entry.itemId) == "number" and entry.itemId > 0 then
                out[seedKey] = {
                    slotKey = entry.slotKey,
                    choice = entry.choice,
                    itemId = math.floor(entry.itemId),
                    groupId = entry.groupId,
                    floorKey = type(entry.floorKey) == "string" and entry.floorKey or "",
                    label = type(entry.label) == "string" and entry.label or "",
                }
            end
        end
    end
    return out
end

local function sanitizeRunState(raw)
    local clean = defaultRunState()
    if type(raw) ~= "table" then
        return clean
    end
    clean.altarSpawned = (raw.altarSpawned == true)
    if type(raw.players) == "table" then
        for slotKey, pData in pairs(raw.players) do
            if type(slotKey) == "string" and slotKey ~= "" and type(pData) == "table" then
                clean.players[slotKey] = {
                    spawned = (pData.spawned == true),
                    collected = (pData.collected == true),
                    relicData = type(pData.relicData) == "table" and deepCopy(pData.relicData) or {},
                }
            end
        end
    end
    clean.unpaidAltars = sanitizePedestalMap(raw.unpaidAltars)
    clean.naturalPedestals = sanitizePedestalMap(raw.naturalPedestals)
    clean.edenChoices = sanitizeEdenChoices(raw.edenChoices)
    return clean
end

local function decodeEnvelope(rawStr)
    if type(rawStr) ~= "string" or rawStr == "" then
        return defaultConfig(), defaultRunState()
    end
    local decoded = Compat.DecodeJSON(rawStr)
    if type(decoded) ~= "table" or decoded.schema ~= SCHEMA_VERSION then
        return defaultConfig(), defaultRunState()
    end
    return sanitizeConfig(decoded.config), sanitizeRunState(decoded.run)
end

local function readSavedState()
    if not modRef then
        return defaultConfig(), defaultRunState()
    end
    local okHas, hasData = pcall(function()
        return type(modRef.HasData) == "function" and modRef:HasData()
    end)
    if not okHas or not hasData then
        return defaultConfig(), defaultRunState()
    end
    local okLoad, raw = pcall(function()
        return type(modRef.LoadData) == "function" and modRef:LoadData() or ""
    end)
    if not okLoad then
        return defaultConfig(), defaultRunState()
    end
    return decodeEnvelope(raw)
end

local function writeEnvelope(cfgToSave, runToSave)
    if not modRef or type(modRef.SaveData) ~= "function" then
        return
    end
    local envelope = {
        schema = SCHEMA_VERSION,
        config = cfgToSave,
        run = runToSave,
    }
    local okEnc, encoded = pcall(Compat.EncodeJSON, envelope)
    if not okEnc or type(encoded) ~= "string" then
        if Isaac ~= nil and type(Isaac.DebugString) == "function" then
            Isaac.DebugString("[ApexRelics] SaveManager failed to encode save data: " .. tostring(encoded))
        end
        return
    end
    pcall(function()
        modRef:SaveData(encoded)
    end)
end

local function ensureState()
    if config == nil then
        config = defaultConfig()
    end
    if runState == nil then
        runState = defaultRunState()
    end
    if type(runState.players) ~= "table" then
        runState.players = {}
    end
    if type(runState.unpaidAltars) ~= "table" then
        runState.unpaidAltars = {}
    end
    if type(runState.naturalPedestals) ~= "table" then
        runState.naturalPedestals = {}
    end
    if type(runState.edenChoices) ~= "table" then
        runState.edenChoices = {}
    end
end

local function ensurePlayerSlot(slotKey)
    ensureState()
    local existing = runState.players[slotKey]
    if type(existing) ~= "table" then
        existing = defaultPlayerState()
        runState.players[slotKey] = existing
    end
    return existing
end

local function getRawControllerIndex(player)
    if type(player) ~= "table" and type(player) ~= "userdata" then
        return nil
    end
    local okField, fieldVal = pcall(function()
        return player.ControllerIndex
    end)
    if okField and type(fieldVal) == "number" then
        return fieldVal
    end
    local okFn, methodVal = pcall(function()
        if type(player.GetControllerIndex) == "function" then
            return player:GetControllerIndex()
        end
        return nil
    end)
    if okFn and type(methodVal) == "number" then
        return methodVal
    end
    return nil
end

local function getSafeLogicalKey(player)
    local okType, playerType = pcall(function()
        if type(player.GetPlayerType) == "function" then
            return player:GetPlayerType()
        end
        return nil
    end)
    if not okType or type(playerType) ~= "number" then
        return nil
    end
    return Registry.GetLogicalKey(playerType)
end

local function getRelatedEntity(player, methodName)
    local ok, other = pcall(function()
        if type(player[methodName]) == "function" then
            return player[methodName](player)
        end
        return nil
    end)
    if ok and other ~= nil and other ~= player then
        return other
    end
    return nil
end

local function normalizeHourglassSlot(slot)
    if type(slot) == "number" then
        return slot
    end
    return 0
end

local function onPostGameStarted(_, isContinued)
    ensureState()
    hourglassSnapshots = {}
    explicitHourglassSave = {}
    if isContinued == true then
        local loadedConfig, loadedRun = readSavedState()
        config = loadedConfig
        runState = loadedRun
    else
        runState = defaultRunState()
    end
end

local function onPreGameExit(_, shouldSave)
    ensureState()
    if shouldSave == false then
        writeEnvelope(config, defaultRunState())
    else
        writeEnvelope(config, runState)
    end
end

local function onPostNewRoom(_)
    ensureState()
    if not explicitHourglassSave[0] then
        hourglassSnapshots[0] = deepCopy(runState)
    end
end

local function onGlowingHourglassSave(_, slot)
    ensureState()
    local slotId = normalizeHourglassSlot(slot)
    explicitHourglassSave[slotId] = true
    hourglassSnapshots[slotId] = deepCopy(runState)
end

local function onGlowingHourglassLoad(_, slot)
    ensureState()
    local slotId = normalizeHourglassSlot(slot)
    local snapshot = hourglassSnapshots[slotId]
    if type(snapshot) == "table" then
        runState = deepCopy(snapshot)
    end
end

local function onUseRKey(_)
    ensureState()
    runState.altarSpawned = false
    runState.unpaidAltars = {}
    runState.naturalPedestals = {}
    runState.edenChoices = {}
    for _, pState in pairs(runState.players) do
        if type(pState) == "table" then
            if pState.collected then
                pState.spawned = true
            else
                pState.spawned = false
            end
        end
    end
    hourglassSnapshots = {}
    explicitHourglassSave = {}
end

local function unregisterCallbacks(mod)
    if not mod or type(mod.RemoveCallback) ~= "function" then
        return
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    mod:RemoveCallback(ModCallbacks.MC_PRE_GAME_EXIT, onPreGameExit)
    mod:RemoveCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    if Compat.HasCallback("MC_POST_GLOWING_HOURGLASS_SAVE") then
        mod:RemoveCallback(ModCallbacks.MC_POST_GLOWING_HOURGLASS_SAVE, onGlowingHourglassSave)
    end
    if Compat.HasCallback("MC_POST_GLOWING_HOURGLASS_LOAD") then
        mod:RemoveCallback(ModCallbacks.MC_POST_GLOWING_HOURGLASS_LOAD, onGlowingHourglassLoad)
    end
    if CollectibleType ~= nil and CollectibleType.COLLECTIBLE_R_KEY ~= nil then
        mod:RemoveCallback(ModCallbacks.MC_USE_ITEM, onUseRKey)
    end
end

function SaveManager.Init(mod)
    if modRef ~= nil then
        unregisterCallbacks(modRef)
    end

    modRef = mod
    local loadedConfig = readSavedState()
    config = loadedConfig
    runState = defaultRunState()
    hourglassSnapshots = {}
    explicitHourglassSave = {}

    if not modRef or type(modRef.AddCallback) ~= "function" then
        return
    end

    modRef:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    modRef:AddCallback(ModCallbacks.MC_PRE_GAME_EXIT, onPreGameExit)
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    if Compat.HasCallback("MC_POST_GLOWING_HOURGLASS_SAVE") then
        modRef:AddCallback(ModCallbacks.MC_POST_GLOWING_HOURGLASS_SAVE, onGlowingHourglassSave)
    end
    if Compat.HasCallback("MC_POST_GLOWING_HOURGLASS_LOAD") then
        modRef:AddCallback(ModCallbacks.MC_POST_GLOWING_HOURGLASS_LOAD, onGlowingHourglassLoad)
    end
    if CollectibleType ~= nil and CollectibleType.COLLECTIBLE_R_KEY ~= nil then
        modRef:AddCallback(ModCallbacks.MC_USE_ITEM, onUseRKey, CollectibleType.COLLECTIBLE_R_KEY)
    end
end

function SaveManager.GetConfig()
    ensureState()
    return config
end

function SaveManager.GetRunState()
    ensureState()
    return runState
end

function SaveManager.GetPlayerSlotKey(player)
    if player == nil then
        return nil
    end

    local selfKey = getSafeLogicalKey(player)
    local minCtrl = getRawControllerIndex(player)

    local relatedMethods = { "GetMainTwin", "GetOtherTwin", "GetSubPlayer" }
    for _, methodName in ipairs(relatedMethods) do
        local other = getRelatedEntity(player, methodName)
        if other then
            local otherKey = getSafeLogicalKey(other)
            if otherKey == nil or selfKey == nil or otherKey == selfKey then
                local otherCtrl = getRawControllerIndex(other)
                if otherCtrl ~= nil and (minCtrl == nil or otherCtrl < minCtrl) then
                    minCtrl = otherCtrl
                end
            end
        end
    end

    if minCtrl ~= nil then
        return "p" .. tostring(minCtrl)
    end

    local okSeed, initSeed = pcall(function()
        return player.InitSeed
    end)
    if okSeed and type(initSeed) == "number" then
        return "s" .. tostring(initSeed)
    end

    if selfKey ~= nil then
        return "k:" .. selfKey
    end

    return "p0"
end

function SaveManager.GetPlayerState(player)
    local slotKey = SaveManager.GetPlayerSlotKey(player)
    if slotKey == nil then
        return defaultPlayerState()
    end
    return ensurePlayerSlot(slotKey)
end

function SaveManager.GetRelicData(player, relicKey)
    if player == nil or type(relicKey) ~= "string" or relicKey == "" then
        return {}
    end
    local pState = SaveManager.GetPlayerState(player)
    if type(pState.relicData) ~= "table" then
        pState.relicData = {}
    end
    if type(pState.relicData[relicKey]) ~= "table" then
        pState.relicData[relicKey] = {}
    end
    return pState.relicData[relicKey]
end

function SaveManager.MarkRelicSpawned(slotKey)
    if type(slotKey) ~= "string" or slotKey == "" then
        return
    end
    local pState = ensurePlayerSlot(slotKey)
    pState.spawned = true
end

function SaveManager.HasRelicSpawned(slotKey)
    ensureState()
    if type(slotKey) ~= "string" or slotKey == "" then
        return false
    end
    local pState = runState.players[slotKey]
    return type(pState) == "table" and pState.spawned == true
end

function SaveManager.MarkRelicCollected(slotKey)
    if type(slotKey) ~= "string" or slotKey == "" then
        return
    end
    local pState = ensurePlayerSlot(slotKey)
    pState.collected = true
    pState.spawned = true
end

function SaveManager.HasRelicCollected(slotKey)
    ensureState()
    if type(slotKey) ~= "string" or slotKey == "" then
        return false
    end
    local pState = runState.players[slotKey]
    return type(pState) == "table" and pState.collected == true
end

function SaveManager.MarkAltarSpawned()
    ensureState()
    runState.altarSpawned = true
end

function SaveManager.HasAltarSpawned()
    ensureState()
    return runState.altarSpawned == true
end

function SaveManager.Save()
    ensureState()
    writeEnvelope(config, runState)
end

return SaveManager
