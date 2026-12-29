-- Zero-pollution pool isolation, real-pedestal ascension, Spindown guard,
-- Local Co-op ownership locks, dual-form mirroring, Flip guard, and Death Certificate injection.

local Registry = require("scripts.core.registry")
local SaveManager = require("scripts.core.save_manager")

local PoolManager = {}

local PRESET_MULTIPLIERS = {
    low = 0.5,
    standard = 1.0,
    high = 1.75,
}

local BASE_POOL_CHANCES = nil

local modRef = nil
local hooksRef = nil

local recentPoolBySeed = {}
local lastValidPool = nil
local lastValidPoolFrame = nil
local ignoredItemDepth = 0
local ignoredItemFrame = -1
local isMirroring = false
local isAscending = false
local suppressAscension = false

local flipDepth = 0
local flipFrame = -1
local flipQ5Snapshot = nil
local removedHashes = {}

local dcInjectedSlots = {}

local function ensureBasePoolChances()
    if BASE_POOL_CHANCES ~= nil or ItemPoolType == nil then
        return BASE_POOL_CHANCES
    end
    local map = {}
    local function setIfPresent(poolName, chance)
        local val = ItemPoolType[poolName]
        if type(val) == "number" then
            map[val] = chance
        end
    end
    -- Rare pools (8% standard)
    setIfPresent("POOL_SECRET", 0.08)
    setIfPresent("POOL_PLANETARIUM", 0.08)
    setIfPresent("POOL_ULTRA_SECRET", 0.08)
    -- High-tier pools (5% standard)
    setIfPresent("POOL_ANGEL", 0.05)
    setIfPresent("POOL_DEVIL", 0.05)
    setIfPresent("POOL_CURSE", 0.05)
    setIfPresent("POOL_LIBRARY", 0.05)
    -- Frequent pools (3% standard)
    setIfPresent("POOL_TREASURE", 0.03)
    setIfPresent("POOL_SHOP", 0.03)
    BASE_POOL_CHANCES = map
    return map
end

local function resetRuntimeCaches()
    recentPoolBySeed = {}
    lastValidPool = nil
    lastValidPoolFrame = nil
    ignoredItemDepth = 0
    ignoredItemFrame = -1
    isMirroring = false
    isAscending = false
    suppressAscension = false
    flipDepth = 0
    flipFrame = -1
    flipQ5Snapshot = nil
    removedHashes = {}
    dcInjectedSlots = {}
end

local function getGame()
    if Game ~= nil and (type(Game) == "function" or type(Game) == "table") then
        return Game()
    end
    return nil
end

local function getFrameCount()
    local game = getGame()
    if game and type(game.GetFrameCount) == "function" then
        return game:GetFrameCount()
    end
    if Isaac ~= nil and type(Isaac.GetFrameCount) == "function" then
        return Isaac.GetFrameCount()
    end
    return 0
end

local function isGreedMode()
    local game = getGame()
    return game ~= nil and type(game.IsGreedMode) == "function" and game:IsGreedMode() == true
end

local function getDeathCertDimension()
    if Dimension ~= nil and type(Dimension.DEATH_CERTIFICATE) == "number" then
        return Dimension.DEATH_CERTIFICATE
    end
    return 2
end

local function getDimension()
    local game = getGame()
    if not game or type(game.GetLevel) ~= "function" then
        return 0
    end
    local level = game:GetLevel()
    if not level or type(level.GetDimension) ~= "function" then
        return 0
    end
    return level:GetDimension()
end

local function isPuppetPlayer(player)
    if player == nil then
        return true
    end
    local ok, parent = pcall(function()
        return player.Parent
    end)
    return ok and parent ~= nil
end

local function getPickupData(pickup)
    if not pickup or type(pickup.GetData) ~= "function" then
        return nil
    end
    local ok, data = pcall(function()
        return pickup:GetData()
    end)
    if ok and type(data) == "table" then
        return data
    end
    return nil
end

local function isQuestItem(itemId)
    if type(itemId) ~= "number" or itemId <= 0 then
        return false
    end
    if Isaac == nil or type(Isaac.GetItemConfig) ~= "function" then
        return false
    end
    local itemConfig = Isaac.GetItemConfig()
    if not itemConfig or type(itemConfig.GetCollectible) ~= "function" then
        return false
    end
    local cfg = itemConfig:GetCollectible(itemId)
    if not cfg then
        return false
    end
    local questMask = (ItemConfig ~= nil and type(ItemConfig.TAG_QUEST) == "number") and ItemConfig.TAG_QUEST or (1 << 15)
    if type(cfg.HasTags) == "function" then
        local ok, res = pcall(cfg.HasTags, cfg, questMask)
        if ok then
            return res == true
        end
    end
    if type(cfg.Tags) == "number" then
        return (cfg.Tags & questMask) == questMask
    end
    return false
end

local function isApexPedestal(pickup)
    if not pickup or pickup.Variant ~= PickupVariant.PICKUP_COLLECTIBLE then
        return false
    end
    if type(pickup.SubType) ~= "number" or pickup.SubType <= 0 then
        return false
    end
    local data = getPickupData(pickup)
    if data and data.ApexIsQ5 == true then
        return true
    end
    return Registry.IsApexRelic(pickup.SubType)
end

local function poolInList(pools, poolType)
    if type(pools) ~= "table" or type(poolType) ~= "number" then
        return false
    end
    for _, p in ipairs(pools) do
        if p == poolType then
            return true
        end
    end
    return false
end

local function getEntityKey(entity)
    if entity == nil then
        return nil
    end
    if type(GetPtrHash) == "function" then
        local ok, hash = pcall(GetPtrHash, entity)
        if ok and hash ~= nil then
            return "h:" .. tostring(hash)
        end
    end
    local okIdx, idx = pcall(function()
        return entity.Index
    end)
    if okIdx and type(idx) == "number" then
        return "i:" .. tostring(idx)
    end
    return tostring(entity)
end

local function isEntityAlive(entity)
    if entity == nil then
        return false
    end
    local key = getEntityKey(entity)
    if key ~= nil and removedHashes[key] then
        return false
    end
    if type(entity.Exists) == "function" then
        local ok, exists = pcall(entity.Exists, entity)
        if ok then
            return exists == true
        end
    end
    return true
end

local function safeRemoveEntity(entity)
    if not entity then
        return
    end
    local key = getEntityKey(entity)
    if key ~= nil then
        removedHashes[key] = true
    end
    if type(entity.Remove) == "function" then
        entity:Remove()
    end
end

local function isEligiblePedestal(pickup)
    if not pickup or pickup.Variant ~= PickupVariant.PICKUP_COLLECTIBLE then
        return false
    end
    if type(pickup.SubType) ~= "number" or pickup.SubType <= 0 then
        return false
    end
    if pickup.Touched == true then
        return false
    end
    if Registry.IsApexRelic(pickup.SubType) or isQuestItem(pickup.SubType) then
        return false
    end
    local existingData = getPickupData(pickup)
    if existingData and (existingData.ApexOwnerSlotKey ~= nil or existingData.ApexIsQ5 == true or existingData.ApexDeathCertificate == true) then
        return false
    end
    return true
end

local function isIgnoredActiveContext()
    local frame = getFrameCount()
    if ignoredItemDepth > 0 then
        if ignoredItemFrame ~= frame then
            ignoredItemDepth = 0
            ignoredItemFrame = -1
            return false
        end
        return true
    end
    if ignoredItemFrame == frame then
        return true
    end
    return false
end

local function isFlipActive()
    local frame = getFrameCount()
    if flipDepth > 0 then
        if flipFrame ~= frame then
            flipDepth = 0
            flipFrame = -1
            flipQ5Snapshot = nil
            return false
        end
        return true
    end
    if flipFrame == frame then
        return true
    end
    return false
end

local function findNextNonRelicId(startId)
    local candidate = startId - 1
    while candidate > 0 and Registry.IsApexRelic(candidate) do
        candidate = candidate - 1
    end
    if candidate > 0 then
        return candidate
    end

    local maxSearch = startId + 128
    candidate = startId + 1
    while candidate <= maxSearch and Registry.IsApexRelic(candidate) do
        candidate = candidate + 1
    end
    if candidate <= maxSearch then
        return candidate
    end

    if CollectibleType ~= nil and type(CollectibleType.COLLECTIBLE_BREAKFAST) == "number" then
        return CollectibleType.COLLECTIBLE_BREAKFAST
    end
    return 25
end

local function rehydratePedestalOwner(pickup)
    if not pickup or pickup.Variant ~= PickupVariant.PICKUP_COLLECTIBLE then
        return getPickupData(pickup)
    end
    local data = getPickupData(pickup)
    if not data or pickup.InitSeed == nil then
        return data
    end
    local runState = SaveManager.GetRunState()
    if type(runState) ~= "table" then
        return data
    end
    local seedKey = tostring(pickup.InitSeed)
    if data.ApexIsAltar ~= true and data.ApexAltarPaid ~= true and type(runState.unpaidAltars) == "table" then
        local altarEntry = runState.unpaidAltars[seedKey]
        if type(altarEntry) == "table" and pickup.SubType == altarEntry.itemId then
            data.ApexIsAltar = true
            data.ApexIsQ5 = true
            data.ApexOwnerSlotKey = altarEntry.slotKey
            data.ApexOwnerRelicKey = altarEntry.relicKey
            data.ApexRelicId = altarEntry.itemId
            data.ApexAltarPaid = false
            return data
        end
    end
    if type(runState.naturalPedestals) == "table" then
        local natEntry = runState.naturalPedestals[seedKey]
        if type(natEntry) == "table" then
            if pickup.SubType == natEntry.itemId then
                if data.ApexOwnerSlotKey == nil then
                    data.ApexOwnerSlotKey = natEntry.slotKey
                end
                if data.ApexOwnerRelicKey == nil then
                    data.ApexOwnerRelicKey = natEntry.relicKey
                end
                if data.ApexRelicId == nil then
                    data.ApexRelicId = natEntry.itemId
                end
                data.ApexIsQ5 = true
            elseif type(pickup.SubType) == "number" and pickup.SubType <= 0 then
                runState.naturalPedestals[seedKey] = nil
            end
        end
    end
    return data
end

local function tagPedestal(pickup, slotKey, relicDef, isDeathCert)
    local data = getPickupData(pickup)
    if not data then
        return
    end
    data.ApexOwnerSlotKey = slotKey
    data.ApexOwnerRelicKey = relicDef.key
    data.ApexRelicId = relicDef.itemId
    data.ApexIsQ5 = true
    if isDeathCert then
        data.ApexDeathCertificate = true
    end
    if pickup.InitSeed ~= nil then
        local runState = SaveManager.GetRunState()
        if type(runState) == "table" then
            if type(runState.naturalPedestals) ~= "table" then
                runState.naturalPedestals = {}
            end
            runState.naturalPedestals[tostring(pickup.InitSeed)] = {
                slotKey = slotKey,
                relicKey = relicDef.key,
                itemId = relicDef.itemId,
            }
        end
    end
end

local function distSquared(a, b)
    if not a or not b then
        return math.huge
    end
    local dx = (a.X or 0) - (b.X or 0)
    local dy = (a.Y or 0) - (b.Y or 0)
    return dx * dx + dy * dy
end

local function getCollectiblePedestals()
    if Isaac == nil or type(Isaac.FindByType) ~= "function" then
        return {}
    end
    return Isaac.FindByType(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE) or {}
end

local function captureQ5Snapshot()
    local origSet = {}
    local records = {}
    local q5Count = 0
    local nonQ5Count = 0
    for _, p in ipairs(getCollectiblePedestals()) do
        if isEntityAlive(p) and type(p.SubType) == "number" and p.SubType > 0 then
            if isApexPedestal(p) then
                local key = getEntityKey(p)
                if key ~= nil then
                    origSet[key] = true
                end
                records[#records + 1] = {
                    key = key,
                    pos = p.Position,
                    subType = p.SubType,
                }
                q5Count = q5Count + 1
            else
                nonQ5Count = nonQ5Count + 1
            end
        end
    end
    return {
        origSet = origSet,
        records = records,
        q5Count = q5Count,
        nonQ5Count = nonQ5Count,
    }
end

local function matchesSnapshotGhost(pickup, snapshot)
    local key = getEntityKey(pickup)
    if not snapshot or (key ~= nil and snapshot.origSet[key]) then
        return false
    end
    if Registry.IsApexRelic(pickup.SubType) then
        return true
    end
    for _, rec in ipairs(snapshot.records) do
        if distSquared(pickup.Position, rec.pos) <= 16 then
            return true
        end
    end
    return false
end

local function removeDuplicateQ5Pedestals(snapshot)
    local pedestals = getCollectiblePedestals()
    if snapshot then
        for _, p in ipairs(pedestals) do
            if isEntityAlive(p) and matchesSnapshotGhost(p, snapshot) then
                safeRemoveEntity(p)
            end
        end
        return
    end

    -- Fallback deduplication when MC_USE_ITEM(FLIP) fires without MC_PRE_USE_ITEM
    local keptByItem = {}
    for _, p in ipairs(pedestals) do
        if isEntityAlive(p) and type(p.SubType) == "number" and p.SubType > 0 then
            if Registry.IsApexRelic(p.SubType) then
                local key = getEntityKey(p)
                local existing = keptByItem[p.SubType]
                if existing and existing.key ~= key then
                    local existingData = getPickupData(existing.entity)
                    local currData = getPickupData(p)
                    local keepCurrent = (existingData == nil or existingData.ApexIsQ5 ~= true)
                        and (currData ~= nil and currData.ApexIsQ5 == true)
                    if keepCurrent then
                        safeRemoveEntity(existing.entity)
                        keptByItem[p.SubType] = { entity = p, key = key }
                    else
                        safeRemoveEntity(p)
                    end
                elseif not existing then
                    keptByItem[p.SubType] = { entity = p, key = key }
                end
            end
        end
    end

    -- Also catch non-relic ghost pedestals overlapping a kept Q5 pedestal position
    for _, p in ipairs(pedestals) do
        if isEntityAlive(p) and not Registry.IsApexRelic(p.SubType) then
            local pKey = getEntityKey(p)
            for _, kept in pairs(keptByItem) do
                if pKey ~= kept.key and isEntityAlive(kept.entity) and distSquared(p.Position, kept.entity.Position) <= 16 then
                    safeRemoveEntity(p)
                    break
                end
            end
        end
    end
end

local function isIgnoredActiveItem(itemId)
    if CollectibleType == nil or type(itemId) ~= "number" then
        return false
    end
    return (CollectibleType.COLLECTIBLE_LEMEGETON ~= nil and itemId == CollectibleType.COLLECTIBLE_LEMEGETON)
        or (CollectibleType.COLLECTIBLE_METRONOME ~= nil and itemId == CollectibleType.COLLECTIBLE_METRONOME)
end

local function onPreUseItem(_, itemId)
    if isIgnoredActiveItem(itemId) then
        local frame = getFrameCount()
        if ignoredItemFrame ~= frame then
            ignoredItemDepth = 0
            ignoredItemFrame = frame
        end
        ignoredItemDepth = ignoredItemDepth + 1
        lastValidPool = nil
        lastValidPoolFrame = nil
        return nil
    end
    if CollectibleType ~= nil and itemId == CollectibleType.COLLECTIBLE_FLIP then
        local snapshot = captureQ5Snapshot()
        if snapshot.q5Count > 0 then
            flipQ5Snapshot = snapshot
            flipFrame = getFrameCount()
            flipDepth = flipDepth + 1
        else
            flipQ5Snapshot = nil
            flipDepth = 0
            flipFrame = -1
        end
        -- Never return true here: cancelling Flip drains charges and blocks T. Lazarus form switching.
        return nil
    end
    return nil
end

local function onUseItem(_, itemId)
    if isIgnoredActiveItem(itemId) then
        local frame = getFrameCount()
        if ignoredItemFrame == frame and ignoredItemDepth > 0 then
            ignoredItemDepth = ignoredItemDepth - 1
            if ignoredItemDepth == 0 then
                ignoredItemFrame = -1
            end
        else
            ignoredItemDepth = 0
            ignoredItemFrame = frame
        end
        lastValidPool = nil
        lastValidPoolFrame = nil
        return nil
    end
    if CollectibleType ~= nil and itemId == CollectibleType.COLLECTIBLE_FLIP then
        local frame = getFrameCount()
        local hadDepth = (flipFrame == frame and flipDepth > 0)
        if hadDepth then
            flipDepth = flipDepth - 1
        else
            flipDepth = 0
            flipFrame = frame
        end
        removeDuplicateQ5Pedestals(flipQ5Snapshot)
        if flipDepth == 0 and hadDepth then
            flipQ5Snapshot = nil
            flipFrame = -1
        end
    end
    return nil
end

local function pruneStalePools(currentFrame)
    for seed, entry in pairs(recentPoolBySeed) do
        if type(entry) ~= "table" or type(entry.frame) ~= "number" or (currentFrame - entry.frame) > 1 then
            recentPoolBySeed[seed] = nil
        end
    end
    if lastValidPoolFrame ~= nil and (currentFrame - lastValidPoolFrame) > 1 then
        lastValidPool = nil
        lastValidPoolFrame = nil
    end
end

local function onPostGetCollectible(_, selectedCollectible, poolType, decrease, seed)
    if Registry.IsApexRelic(selectedCollectible) then
        return PoolManager.SanitizeMorph(nil, selectedCollectible)
    end
    local frame = getFrameCount()
    pruneStalePools(frame)
    -- NEVER consume SaveManager.MarkRelicSpawned here; only cache non-probe decrease=true pool context.
    if decrease == true and not isIgnoredActiveContext() and type(poolType) == "number" and poolType >= 0 then
        if type(seed) == "number" then
            recentPoolBySeed[seed] = {
                poolType = poolType,
                frame = frame,
            }
        end
        lastValidPool = poolType
        lastValidPoolFrame = frame
    else
        -- Probe or ignored active draws must clear unanchored fallback pool context.
        lastValidPool = nil
        lastValidPoolFrame = nil
    end
    return nil
end

local function consumeCachedPoolForPickup(pickup)
    local frame = getFrameCount()
    pruneStalePools(frame)
    local seed = pickup.InitSeed
    if type(seed) == "number" and recentPoolBySeed[seed] ~= nil then
        local entry = recentPoolBySeed[seed]
        recentPoolBySeed[seed] = nil
        if lastValidPool == entry.poolType and lastValidPoolFrame == entry.frame then
            lastValidPool = nil
            lastValidPoolFrame = nil
        end
        return entry.poolType
    end
    if lastValidPool ~= nil and lastValidPoolFrame == frame and not isIgnoredActiveContext() then
        local pool = lastValidPool
        lastValidPool = nil
        lastValidPoolFrame = nil
        return pool
    end
    return nil
end

local function onPostPickupInit(_, pickup)
    if suppressAscension or not pickup or pickup.Variant ~= PickupVariant.PICKUP_COLLECTIBLE then
        return
    end
    if isFlipActive() then
        if flipQ5Snapshot then
            if matchesSnapshotGhost(pickup, flipQ5Snapshot) then
                safeRemoveEntity(pickup)
                return
            end
        elseif Registry.IsApexRelic(pickup.SubType) then
            removeDuplicateQ5Pedestals(nil)
            if not isEntityAlive(pickup) then
                return
            end
        end
    end
    rehydratePedestalOwner(pickup)
    if isGreedMode() or getDimension() == getDeathCertDimension() then
        return
    end
    -- Check pedestal eligibility BEFORE consuming cached pool context so empty/touched/quest pedestals don't steal pools.
    if not isEligiblePedestal(pickup) then
        return
    end
    local cachedPool = consumeCachedPoolForPickup(pickup)
    if cachedPool == nil then
        return
    end
    PoolManager.TryAscendPickup(pickup, cachedPool)
end

local function onPrePickupMorph(_, pickup, eType, variant, subType, _keepPrice, _keepSeed, _ignoreModifiers)
    -- Only bypass sanitization for PoolManager's own guarded ascension morph, never arbitrary ignoreModifiers=true calls.
    if isAscending then
        return nil
    end
    rehydratePedestalOwner(pickup)
    if isApexPedestal(pickup) and subType ~= pickup.SubType then
        return false
    end
    local targetVariant = variant ~= nil and variant or (pickup and pickup.Variant or nil)
    if targetVariant ~= PickupVariant.PICKUP_COLLECTIBLE then
        return nil
    end
    local redirected = PoolManager.SanitizeMorph(pickup, subType)
    if redirected ~= nil then
        return {
            eType ~= nil and eType or (pickup and pickup.Type or EntityType.ENTITY_PICKUP),
            targetVariant,
            redirected,
        }
    end
    return nil
end

local function onPrePickupCollision(_, pickup, collider)
    if not pickup or pickup.Variant ~= PickupVariant.PICKUP_COLLECTIBLE then
        return nil
    end
    local data = rehydratePedestalOwner(pickup)
    local hasOwnerTag = (data ~= nil and (data.ApexOwnerSlotKey ~= nil or data.ApexOwnerRelicKey ~= nil))
    if not hasOwnerTag and not Registry.IsApexRelic(pickup.SubType) then
        return nil
    end
    local player = nil
    if collider ~= nil and type(collider.ToPlayer) == "function" then
        player = collider:ToPlayer()
    end
    if player == nil then
        return nil
    end
    if not PoolManager.IsAllowedOwner(pickup, player) then
        return false
    end
    return nil
end

local function getTaintedLazarusOtherForm(player)
    if type(player.GetFlippedForm) == "function" then
        local ok, flipped = pcall(player.GetFlippedForm, player)
        if ok and flipped ~= nil and flipped ~= player then
            return flipped
        end
    end
    if type(player.GetOtherTwin) == "function" then
        local ok, twin = pcall(player.GetOtherTwin, player)
        if ok and twin ~= nil and twin ~= player then
            local twinDef = Registry.GetByPlayer(twin)
            if twinDef and twinDef.key == "t_lazarus" then
                return twin
            end
        end
    end
    return nil
end

local function mirrorTaintedLazarusRelic(player, collectibleType)
    local otherForm = getTaintedLazarusOtherForm(player)
    if not otherForm then
        return
    end
    local alreadyHas = false
    if type(otherForm.HasCollectible) == "function" then
        local ok, res = pcall(otherForm.HasCollectible, otherForm, collectibleType)
        alreadyHas = ok and res == true
    end
    if alreadyHas or type(otherForm.AddCollectible) ~= "function" then
        return
    end
    isMirroring = true
    local ok, err = pcall(otherForm.AddCollectible, otherForm, collectibleType, 0, false)
    isMirroring = false
    if not ok and Isaac ~= nil and type(Isaac.DebugString) == "function" then
        Isaac.DebugString("[ApexRelics] PoolManager mirror failed: " .. tostring(err))
    end
end

local function clearCollectedNaturalPedestals(slotKey, itemId)
    local runState = SaveManager.GetRunState()
    if type(runState) ~= "table" or type(runState.naturalPedestals) ~= "table" then
        return
    end
    for seedKey, entry in pairs(runState.naturalPedestals) do
        if type(entry) == "table" and entry.slotKey == slotKey and entry.itemId == itemId then
            runState.naturalPedestals[seedKey] = nil
        end
    end
end

local function onPostAddCollectible(_, collectibleType, _charge, firstTime, _slot, _varData, player)
    if isMirroring then
        return
    end
    if isPuppetPlayer(player) then
        return
    end
    local relicDef = Registry.GetByItemId(collectibleType)
    if not relicDef then
        return
    end
    local playerKey = (type(player.GetPlayerType) == "function")
        and Registry.GetLogicalKey(player:GetPlayerType())
        or nil
    if playerKey ~= relicDef.key then
        return
    end

    local slotKey = SaveManager.GetPlayerSlotKey(player)
    local alreadyCollected = SaveManager.HasRelicCollected(slotKey)

    if relicDef.key == "t_lazarus" then
        mirrorTaintedLazarusRelic(player, collectibleType)
    end

    SaveManager.MarkRelicCollected(slotKey)
    clearCollectedNaturalPedestals(slotKey, collectibleType)

    if not alreadyCollected and firstTime ~= false and hooksRef and type(hooksRef.onRelicCollected) == "function" then
        hooksRef.onRelicCollected(player, relicDef)
    end
end

local function onPostGameStarted()
    resetRuntimeCaches()
end

local function onPostNewLevel()
    recentPoolBySeed = {}
    lastValidPool = nil
    lastValidPoolFrame = nil
    dcInjectedSlots = {}
end

local function onPostNewRoom()
    recentPoolBySeed = {}
    lastValidPool = nil
    lastValidPoolFrame = nil
    ignoredItemDepth = 0
    ignoredItemFrame = -1
    flipDepth = 0
    flipFrame = -1
    flipQ5Snapshot = nil
    removedHashes = {}
    if getDimension() == getDeathCertDimension() then
        PoolManager.TryInjectDeathCertificate()
    else
        dcInjectedSlots = {}
    end
end

local function unregisterCallbacks(mod)
    if not mod or type(mod.RemoveCallback) ~= "function" then
        return
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    mod:RemoveCallback(ModCallbacks.MC_POST_NEW_LEVEL, onPostNewLevel)
    mod:RemoveCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    mod:RemoveCallback(ModCallbacks.MC_POST_GET_COLLECTIBLE, onPostGetCollectible)
    mod:RemoveCallback(ModCallbacks.MC_POST_PICKUP_INIT, onPostPickupInit)
    mod:RemoveCallback(ModCallbacks.MC_PRE_PICKUP_MORPH, onPrePickupMorph)
    mod:RemoveCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, onPrePickupCollision)
    mod:RemoveCallback(ModCallbacks.MC_POST_ADD_COLLECTIBLE, onPostAddCollectible)
    mod:RemoveCallback(ModCallbacks.MC_PRE_USE_ITEM, onPreUseItem)
    mod:RemoveCallback(ModCallbacks.MC_USE_ITEM, onUseItem)
end

function PoolManager.WithSuppressedAscension(fn)
    if type(fn) ~= "function" then
        return
    end
    local prev = suppressAscension
    suppressAscension = true
    local ok, err = pcall(fn)
    suppressAscension = prev
    if not ok then
        error(err)
    end
end

function PoolManager.Init(mod, hooks)
    if modRef ~= nil then
        unregisterCallbacks(modRef)
    end

    modRef = mod
    hooksRef = type(hooks) == "table" and hooks or nil
    BASE_POOL_CHANCES = nil
    ensureBasePoolChances()
    resetRuntimeCaches()

    if not modRef or type(modRef.AddCallback) ~= "function" then
        return
    end

    modRef:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_LEVEL, onPostNewLevel)
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    modRef:AddCallback(ModCallbacks.MC_POST_GET_COLLECTIBLE, onPostGetCollectible)
    modRef:AddCallback(ModCallbacks.MC_POST_PICKUP_INIT, onPostPickupInit, PickupVariant.PICKUP_COLLECTIBLE)
    if type(modRef.AddPriorityCallback) == "function" then
        local latePriority = (CallbackPriority ~= nil and type(CallbackPriority.LATE) == "number")
            and CallbackPriority.LATE
            or 100
        modRef:AddPriorityCallback(ModCallbacks.MC_PRE_PICKUP_MORPH, latePriority, onPrePickupMorph)
    else
        modRef:AddCallback(ModCallbacks.MC_PRE_PICKUP_MORPH, onPrePickupMorph)
    end
    modRef:AddCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, onPrePickupCollision, PickupVariant.PICKUP_COLLECTIBLE)
    modRef:AddCallback(ModCallbacks.MC_POST_ADD_COLLECTIBLE, onPostAddCollectible)

    if CollectibleType ~= nil then
        if CollectibleType.COLLECTIBLE_LEMEGETON ~= nil then
            modRef:AddCallback(ModCallbacks.MC_PRE_USE_ITEM, onPreUseItem, CollectibleType.COLLECTIBLE_LEMEGETON)
            modRef:AddCallback(ModCallbacks.MC_USE_ITEM, onUseItem, CollectibleType.COLLECTIBLE_LEMEGETON)
        end
        if CollectibleType.COLLECTIBLE_METRONOME ~= nil then
            modRef:AddCallback(ModCallbacks.MC_PRE_USE_ITEM, onPreUseItem, CollectibleType.COLLECTIBLE_METRONOME)
            modRef:AddCallback(ModCallbacks.MC_USE_ITEM, onUseItem, CollectibleType.COLLECTIBLE_METRONOME)
        end
        if CollectibleType.COLLECTIBLE_FLIP ~= nil then
            modRef:AddCallback(ModCallbacks.MC_PRE_USE_ITEM, onPreUseItem, CollectibleType.COLLECTIBLE_FLIP)
            modRef:AddCallback(ModCallbacks.MC_USE_ITEM, onUseItem, CollectibleType.COLLECTIBLE_FLIP)
        end
    end
end

function PoolManager.GetPoolChance(poolType, preset)
    if type(poolType) ~= "number" or poolType < 0 then
        return 0
    end
    local baseMap = ensureBasePoolChances()
    local base = baseMap and baseMap[poolType] or nil
    if not base then
        return 0
    end
    local mult = PRESET_MULTIPLIERS[preset]
    if mult == nil then
        mult = PRESET_MULTIPLIERS.standard
    end
    return base * mult
end

function PoolManager.TryAscendPickup(pickup, poolType)
    if isGreedMode() or getDimension() == getDeathCertDimension() then
        return false
    end
    if not isEligiblePedestal(pickup) then
        return false
    end

    local preset = SaveManager.GetConfig().spawnRatePreset
    local chance = PoolManager.GetPoolChance(poolType, preset)
    if chance <= 0 then
        return false
    end

    local game = getGame()
    if not game or type(game.GetNumPlayers) ~= "function" or type(game.GetPlayer) ~= "function" then
        return false
    end

    local candidates = {}
    local seenSlots = {}
    local numPlayers = game:GetNumPlayers()
    for i = 0, numPlayers - 1 do
        local player = game:GetPlayer(i)
        if player and not isPuppetPlayer(player) then
            local relicDef = Registry.GetByPlayer(player)
            if relicDef and relicDef.itemId > 0 and poolInList(relicDef.pools, poolType) then
                local slotKey = SaveManager.GetPlayerSlotKey(player)
                if slotKey and not seenSlots[slotKey] then
                    seenSlots[slotKey] = true
                    if not SaveManager.HasRelicSpawned(slotKey) and not SaveManager.HasRelicCollected(slotKey) then
                        candidates[#candidates + 1] = {
                            player = player,
                            slotKey = slotKey,
                            relicDef = relicDef,
                        }
                    end
                end
            end
        end
    end

    if #candidates == 0 then
        return false
    end

    local rng = RNG()
    local seed = (type(pickup.InitSeed) == "number" and pickup.InitSeed > 0) and pickup.InitSeed or 1
    rng:SetSeed(seed, 35)

    for _, cand in ipairs(candidates) do
        if rng:RandomFloat() < chance then
            local morphed = true
            if type(pickup.Morph) == "function" then
                isAscending = true
                local ok, res = pcall(pickup.Morph, pickup, EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE, cand.relicDef.itemId, true, true, true)
                isAscending = false
                if not ok then
                    if Isaac ~= nil and type(Isaac.DebugString) == "function" then
                        Isaac.DebugString("[ApexRelics] PoolManager ascend morph failed: " .. tostring(res))
                    end
                    return false
                end
                morphed = res
            else
                pickup.SubType = cand.relicDef.itemId
            end
            if morphed == false then
                return false
            end
            tagPedestal(pickup, cand.slotKey, cand.relicDef, false)
            SaveManager.MarkRelicSpawned(cand.slotKey)
            return true
        end
    end

    return false
end

function PoolManager.SanitizeMorph(_pickup, targetSubType)
    if type(targetSubType) ~= "number" or not Registry.IsApexRelic(targetSubType) then
        return nil
    end
    return findNextNonRelicId(targetSubType)
end

function PoolManager.IsAllowedOwner(pickup, player)
    if not pickup or not player then
        return false
    end
    if isPuppetPlayer(player) then
        return false
    end
    local data = rehydratePedestalOwner(pickup)
    if data and data.ApexOwnerSlotKey ~= nil then
        return SaveManager.GetPlayerSlotKey(player) == data.ApexOwnerSlotKey
    end
    if data and data.ApexOwnerRelicKey ~= nil then
        return Registry.GetLogicalKey(player:GetPlayerType()) == data.ApexOwnerRelicKey
    end
    if Registry.IsApexRelic(pickup.SubType) then
        local relicDef = Registry.GetByItemId(pickup.SubType)
        local playerKey = Registry.GetLogicalKey(player:GetPlayerType())
        return relicDef ~= nil and playerKey == relicDef.key
    end
    return true
end

function PoolManager.TryInjectDeathCertificate()
    if isGreedMode() or getDimension() ~= getDeathCertDimension() then
        return 0
    end
    local game = getGame()
    if not game or type(game.GetNumPlayers) ~= "function" or type(game.GetPlayer) ~= "function" then
        return 0
    end

    local eligible = {}
    local seenSlots = {}
    local numPlayers = game:GetNumPlayers()
    for i = 0, numPlayers - 1 do
        local player = game:GetPlayer(i)
        if player and not isPuppetPlayer(player) then
            local relicDef = Registry.GetByPlayer(player)
            if relicDef and relicDef.itemId > 0 then
                local slotKey = SaveManager.GetPlayerSlotKey(player)
                if slotKey and not seenSlots[slotKey] and not dcInjectedSlots[slotKey] then
                    seenSlots[slotKey] = true
                    if not SaveManager.HasRelicCollected(slotKey) then
                        eligible[#eligible + 1] = {
                            slotKey = slotKey,
                            relicDef = relicDef,
                        }
                    end
                end
            end
        end
    end

    if #eligible == 0 then
        return 0
    end

    local room = type(game.GetRoom) == "function" and game:GetRoom() or nil
    local center = (room and type(room.GetCenterPos) == "function") and room:GetCenterPos() or Vector(320, 280)
    local spawned = 0

    for i, entry in ipairs(eligible) do
        local offsetX = (i - (#eligible + 1) / 2) * 56
        local desiredPos = Vector(center.X + offsetX, center.Y - 40)
        local spawnPos = (room and type(room.FindFreePickupSpawnPosition) == "function")
            and room:FindFreePickupSpawnPosition(desiredPos, 0, true)
            or desiredPos
        local pickup = Isaac.Spawn(
            EntityType.ENTITY_PICKUP,
            PickupVariant.PICKUP_COLLECTIBLE,
            entry.relicDef.itemId,
            spawnPos,
            Vector(0, 0),
            nil
        )
        dcInjectedSlots[entry.slotKey] = true
        if pickup then
            tagPedestal(pickup, entry.slotKey, entry.relicDef, true)
        end
        spawned = spawned + 1
    end

    return spawned
end

return PoolManager
