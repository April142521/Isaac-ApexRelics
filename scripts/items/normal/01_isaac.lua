-- #1 Isaac Q5 Relic: Genesis Die (创世之骰)
-- Active pedestal rerolls imprint permanent stats (cap 4/pedestal, Q3-Q4 = 2x),
-- escalate minimum quality floor per pedestal (safe pool-max fallback),
-- and refund +3 active charges on hitless Boss room clears.

local GenesisDie = {
    Key = "isaac",
}

local MAX_IMPRINTS_PER_PEDESTAL = 4
local MAX_QUALITY_FLOOR = 4
local BOSS_NOHIT_CHARGE_REFUND = 3
local MAX_SAMPLE_ATTEMPTS = 24
local DICE_TRIGGER_RADIUS = 52
local DICE_FLOOR_TRIGGER_RADIUS = 75
local DEFAULT_SLOT_RESTOCK_MACHINE = 10
local DEFAULT_EFFECT_DICE_FLOOR = 76
local DEFAULT_BREAKFAST_ID = 25
local MIN_MAX_FIRE_DELAY = -0.75

local STAT_KEYS = { "damage", "firedelay", "luck", "speed" }

local BASE_STAT_DELTAS = {
    damage = 0.35,
    firedelay = 0.25,
    luck = 0.5,
    speed = 0.05,
}

local modRef = nil
local CompatRef = nil
local RegistryRef = nil
local SaveManagerRef = nil
local PoolManagerRef = nil

local allowedRerollItems = {}
local excludedRerollItems = {}
local allowedRerollCards = {}
local statCacheFlags = {}

local rerollWindow = nil
local isReplacing = false
local roomDamagedBySlot = {}
local diceRoomConsumed = {}
local restockMachineState = {}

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

local function normalizeSeed(seed)
    local n = math.floor(tonumber(seed) or 1)
    if n < 0 then
        n = -n
    end
    n = n % 2147483647
    if n == 0 then
        n = 1
    end
    return n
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

local function getBreakfastId()
    if CollectibleType ~= nil and type(CollectibleType.COLLECTIBLE_BREAKFAST) == "number" then
        return CollectibleType.COLLECTIBLE_BREAKFAST
    end
    return DEFAULT_BREAKFAST_ID
end

local function getRestockMachineVariant()
    if SlotVariant ~= nil and type(SlotVariant.SHOP_RESTOCK_MACHINE) == "number" then
        return SlotVariant.SHOP_RESTOCK_MACHINE
    end
    return DEFAULT_SLOT_RESTOCK_MACHINE
end

local function getDiceFloorVariant()
    if EffectVariant ~= nil and type(EffectVariant.DICE_FLOOR) == "number" then
        return EffectVariant.DICE_FLOOR
    end
    return DEFAULT_EFFECT_DICE_FLOOR
end

local function getEntityTrackingKey(entity)
    if entity == nil then
        return nil
    end
    if type(GetPtrHash) == "function" then
        local ok, hash = pcall(GetPtrHash, entity)
        if ok and type(hash) == "number" and hash ~= 0 then
            return "h:" .. tostring(hash)
        end
    end
    local okSeed, seed = pcall(function()
        return entity.InitSeed
    end)
    if okSeed and type(seed) == "number" and seed ~= 0 then
        return "s:" .. tostring(seed)
    end
    local okIdx, idx = pcall(function()
        return entity.Index
    end)
    if okIdx and type(idx) == "number" then
        return "i:" .. tostring(idx)
    end
    return tostring(entity)
end

local function isOwnedByAnyPlayer(itemId)
    local game = getGame()
    if not game or type(game.GetNumPlayers) ~= "function" or type(game.GetPlayer) ~= "function" then
        return false
    end
    local numPlayers = game:GetNumPlayers()
    for i = 0, numPlayers - 1 do
        local p = game:GetPlayer(i)
        if p and not isPuppetPlayer(p) and type(p.HasCollectible) == "function" then
            local ok, has = pcall(p.HasCollectible, p, itemId)
            if ok and has == true then
                return true
            end
        end
    end
    return false
end

local function consumeFromItemPool(itemPool, itemId)
    if itemPool and type(itemPool.RemoveCollectible) == "function" and type(itemId) == "number" and itemId > 0 then
        pcall(itemPool.RemoveCollectible, itemPool, itemId)
    end
end

local function getGenesisItemId()
    if RegistryRef == nil then
        return -1
    end
    local def = RegistryRef.GetByKey(GenesisDie.Key)
    if def and type(def.itemId) == "number" and def.itemId > 0 then
        return def.itemId
    end
    return -1
end

local function hasGenesisDie(player)
    if not player or isPuppetPlayer(player) or type(player.HasCollectible) ~= "function" then
        return false
    end
    local itemId = getGenesisItemId()
    if itemId <= 0 then
        return false
    end
    local ok, has = pcall(player.HasCollectible, player, itemId)
    return ok and has == true
end

local function findGenesisDieHolders()
    local game = getGame()
    if not game or type(game.GetNumPlayers) ~= "function" or type(game.GetPlayer) ~= "function" then
        return {}
    end
    local holders = {}
    local numPlayers = game:GetNumPlayers()
    for i = 0, numPlayers - 1 do
        local player = game:GetPlayer(i)
        if player and hasGenesisDie(player) then
            holders[#holders + 1] = player
        end
    end
    return holders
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

local function isApexPedestal(pickup)
    if not pickup then
        return false
    end
    local data = getPickupData(pickup)
    if data and data.ApexIsQ5 == true then
        return true
    end
    return RegistryRef ~= nil and type(pickup.SubType) == "number" and RegistryRef.IsApexRelic(pickup.SubType)
end

local function getItemConfigEntry(itemId)
    if type(itemId) ~= "number" or itemId <= 0 then
        return nil
    end
    if Isaac == nil or type(Isaac.GetItemConfig) ~= "function" then
        return nil
    end
    local itemConfig = Isaac.GetItemConfig()
    if not itemConfig or type(itemConfig.GetCollectible) ~= "function" then
        return nil
    end
    return itemConfig:GetCollectible(itemId)
end

local function isQuestItem(itemId)
    local cfg = getItemConfigEntry(itemId)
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

local function getItemQuality(itemId)
    if CompatRef ~= nil and type(CompatRef.GetItemQuality) == "function" then
        return CompatRef.GetItemQuality(itemId)
    end
    local cfg = getItemConfigEntry(itemId)
    if cfg and cfg.Quality ~= nil then
        return tonumber(cfg.Quality) or 0
    end
    return 0
end

local function ensureRelicData(player)
    local data = SaveManagerRef.GetRelicData(player, GenesisDie.Key)
    if type(data.pedestals) ~= "table" then
        data.pedestals = {}
    end
    if type(data.stats) ~= "table" then
        data.stats = {
            damage = 0,
            firedelay = 0,
            luck = 0,
            speed = 0,
        }
    end
    if type(data.imprintTotal) ~= "number" then
        data.imprintTotal = 0
    end
    return data
end

local function refreshLookupTables()
    allowedRerollItems = {}
    excludedRerollItems = {}
    allowedRerollCards = {}
    statCacheFlags = {}

    if CollectibleType ~= nil then
        if CollectibleType.COLLECTIBLE_D6 ~= nil then
            allowedRerollItems[CollectibleType.COLLECTIBLE_D6] = true
        end
        if CollectibleType.COLLECTIBLE_ETERNAL_D6 ~= nil then
            allowedRerollItems[CollectibleType.COLLECTIBLE_ETERNAL_D6] = true
        end
        if CollectibleType.COLLECTIBLE_D4 ~= nil then
            excludedRerollItems[CollectibleType.COLLECTIBLE_D4] = true
        end
        if CollectibleType.COLLECTIBLE_D100 ~= nil then
            excludedRerollItems[CollectibleType.COLLECTIBLE_D100] = true
        end
        if CollectibleType.COLLECTIBLE_SPINDOWN_DICE ~= nil then
            excludedRerollItems[CollectibleType.COLLECTIBLE_SPINDOWN_DICE] = true
        end
    end

    if Card ~= nil then
        if Card.RUNE_PERTHRO ~= nil then
            allowedRerollCards[Card.RUNE_PERTHRO] = true
        end
        if Card.CARD_DICE_SHARD ~= nil then
            allowedRerollCards[Card.CARD_DICE_SHARD] = true
        end
    end

    if CacheFlag ~= nil then
        statCacheFlags.damage = CacheFlag.CACHE_DAMAGE
        statCacheFlags.firedelay = CacheFlag.CACHE_FIREDELAY
        statCacheFlags.luck = CacheFlag.CACHE_LUCK
        statCacheFlags.speed = CacheFlag.CACHE_SPEED
    end
end

local function resetRuntimeState()
    rerollWindow = nil
    isReplacing = false
    roomDamagedBySlot = {}
    diceRoomConsumed = {}
    restockMachineState = {}
end

local function expireStaleWindow()
    if rerollWindow ~= nil and rerollWindow.frame ~= getFrameCount() then
        rerollWindow = nil
    end
end

local function GetPedestalQualityFloor(player, initSeedOrPickup)
    if player == nil or initSeedOrPickup == nil or SaveManagerRef == nil then
        return 0
    end
    local seed = (type(initSeedOrPickup) == "table" or type(initSeedOrPickup) == "userdata")
        and initSeedOrPickup.InitSeed
        or initSeedOrPickup
    if seed == nil then
        return 0
    end
    local data = SaveManagerRef.GetRelicData(player, GenesisDie.Key)
    if type(data.pedestals) ~= "table" then
        return 0
    end
    local entry = data.pedestals[tostring(seed)]
    if type(entry) ~= "table" then
        return 0
    end
    local rerolls = tonumber(entry.rerolls) or 0
    if rerolls <= 0 then
        return 0
    end
    return math.min(MAX_QUALITY_FLOOR, math.floor(rerolls))
end

local function ApplyRerollImprint(player, pickup, oldItemId)
    if player == nil or pickup == nil or SaveManagerRef == nil then
        return { applied = false, stat = nil, delta = 0, quality = 0, multiplier = 0, imprintCount = 0, rerollCount = 0, qualityFloor = 0 }
    end
    local seed = pickup.InitSeed
    if seed == nil then
        return { applied = false, stat = nil, delta = 0, quality = 0, multiplier = 0, imprintCount = 0, rerollCount = 0, qualityFloor = 0 }
    end

    local sourceItemId = oldItemId ~= nil and oldItemId or pickup.SubType
    local data = ensureRelicData(player)
    local key = tostring(seed)
    local entry = data.pedestals[key]
    if type(entry) ~= "table" then
        entry = { rerolls = 0, imprints = 0 }
        data.pedestals[key] = entry
    end

    entry.rerolls = (tonumber(entry.rerolls) or 0) + 1
    entry.imprints = tonumber(entry.imprints) or 0
    local floor = math.min(MAX_QUALITY_FLOOR, entry.rerolls)
    local quality = getItemQuality(sourceItemId)

    if entry.imprints >= MAX_IMPRINTS_PER_PEDESTAL then
        return {
            applied = false,
            stat = nil,
            delta = 0,
            quality = quality,
            multiplier = 0,
            imprintCount = entry.imprints,
            rerollCount = entry.rerolls,
            qualityFloor = floor,
        }
    end

    local rng = RNG()
    rng:SetSeed(normalizeSeed((tonumber(seed) or 1) + entry.rerolls * 97), 35)
    local statKey = STAT_KEYS[rng:RandomInt(#STAT_KEYS) + 1]
    local multiplier = (quality >= 3) and 2 or 1
    local delta = BASE_STAT_DELTAS[statKey] * multiplier

    data.stats[statKey] = (tonumber(data.stats[statKey]) or 0) + delta
    entry.imprints = entry.imprints + 1
    data.imprintTotal = (tonumber(data.imprintTotal) or 0) + 1

    local cacheFlag = statCacheFlags[statKey]
    if cacheFlag ~= nil and type(player.AddCacheFlags) == "function" then
        player:AddCacheFlags(cacheFlag)
        if type(player.EvaluateItems) == "function" then
            player:EvaluateItems()
        end
    end

    return {
        applied = true,
        stat = statKey,
        delta = delta,
        quality = quality,
        multiplier = multiplier,
        imprintCount = entry.imprints,
        rerollCount = entry.rerolls,
        qualityFloor = floor,
    }
end

local function checkRestockMachineState(slot, currentFrame)
    if not slot or type(slot.GetSprite) ~= "function" then
        return false
    end
    local okSpr, spr = pcall(slot.GetSprite, slot)
    if not okSpr or not spr or type(spr.GetAnimation) ~= "function" then
        return false
    end
    local okAnim, anim = pcall(spr.GetAnimation, spr)
    if not okAnim then
        return false
    end
    local key = getEntityTrackingKey(slot)
    if key == nil then
        return false
    end
    local st = restockMachineState[key]
    if st == nil then
        st = { lastAnim = nil, triggerFrame = nil }
        restockMachineState[key] = st
    end

    if anim == "Prize" then
        local sprFrame = 0
        if type(spr.GetFrame) == "function" then
            local okFr, fr = pcall(spr.GetFrame, spr)
            if okFr and type(fr) == "number" then
                sprFrame = fr
            end
        end
        if st.lastAnim ~= "Prize" then
            st.lastAnim = "Prize"
            if sprFrame <= 1 then
                st.triggerFrame = currentFrame
                return true
            end
            st.triggerFrame = nil
            return false
        end
        return st.triggerFrame == currentFrame
    end

    st.lastAnim = anim
    st.triggerFrame = nil
    return false
end

local function hasActiveRestockMachine(observeOnly)
    if Isaac == nil or type(Isaac.FindByType) ~= "function" then
        return false
    end
    local slots = Isaac.FindByType(EntityType.ENTITY_SLOT, getRestockMachineVariant())
    if type(slots) ~= "table" then
        return false
    end
    local currentFrame = getFrameCount()
    local triggered = false
    for _, slot in ipairs(slots) do
        if checkRestockMachineState(slot, currentFrame) and not observeOnly then
            triggered = true
        end
    end
    return triggered
end

local function getDiceRoomKey(level, desc)
    local stage = (type(level.GetStage) == "function") and level:GetStage() or 0
    local stageType = (type(level.GetStageType) == "function") and level:GetStageType() or 0
    local dim = (type(level.GetDimension) == "function") and level:GetDimension() or 0
    local roomIdx = (desc and (desc.ListIndex or desc.SafeGridIndex))
        or ((type(level.GetCurrentRoomIndex) == "function") and level:GetCurrentRoomIndex() or 0)
    return tostring(stage) .. ":" .. tostring(stageType) .. ":" .. tostring(dim) .. ":" .. tostring(roomIdx)
end

local function isDiceFloorEffectSpent(eff)
    if not eff or type(eff.GetSprite) ~= "function" then
        return false
    end
    local okSpr, spr = pcall(eff.GetSprite, eff)
    if okSpr and spr and type(spr.GetAnimation) == "function" then
        local okAnim, anim = pcall(spr.GetAnimation, spr)
        if okAnim and (anim == "Used" or anim == "Empty" or anim == "Broken") then
            return true
        end
    end
    return false
end

local function isActiveDiceRoomTrigger()
    local game = getGame()
    if not game or type(game.GetRoom) ~= "function" or type(game.GetLevel) ~= "function" then
        return false
    end
    local room = game:GetRoom()
    if not room or type(room.GetType) ~= "function" or room:GetType() ~= RoomType.ROOM_DICE then
        return false
    end
    local level = game:GetLevel()
    if not level or type(level.GetCurrentRoomDesc) ~= "function" then
        return false
    end
    local desc = level:GetCurrentRoomDesc()
    local roomKey = getDiceRoomKey(level, desc)
    local currentFrame = getFrameCount()
    local consumedFrame = diceRoomConsumed[roomKey]
    if consumedFrame ~= nil and consumedFrame ~= currentFrame then
        return false
    end

    local holders = findGenesisDieHolders()
    if #holders == 0 then
        return false
    end

    local effects = nil
    if Isaac ~= nil and type(Isaac.FindByType) == "function" and EntityType ~= nil and EntityType.ENTITY_EFFECT ~= nil then
        effects = Isaac.FindByType(EntityType.ENTITY_EFFECT, getDiceFloorVariant())
    end

    if type(effects) == "table" and #effects > 0 then
        -- Real Dice Room floor effect uses 0-indexed SubType: 3 = 4-pip, 5 = 6-pip (0/1/2/4 = 1/2/3/5-pip).
        for _, eff in ipairs(effects) do
            if eff and not isDiceFloorEffectSpent(eff) and (eff.SubType == 3 or eff.SubType == 5) and eff.Position ~= nil then
                for _, holder in ipairs(holders) do
                    if holder.Position and type(holder.Position.Distance) == "function"
                        and holder.Position:Distance(eff.Position) <= DICE_FLOOR_TRIGGER_RADIUS then
                        diceRoomConsumed[roomKey] = currentFrame
                        return true
                    end
                end
            end
        end
        return false
    end

    -- Fallback for offline mocks where no DICE_FLOOR effect entity is spawned.
    local subtype = desc and desc.Data and desc.Data.Subtype
    if subtype ~= 4 and subtype ~= 6 then
        return false
    end
    local center = type(room.GetCenterPos) == "function" and room:GetCenterPos() or nil
    if not center then
        return false
    end
    for _, holder in ipairs(holders) do
        if holder.Position and type(holder.Position.Distance) == "function" and holder.Position:Distance(center) <= DICE_TRIGGER_RADIUS then
            diceRoomConsumed[roomKey] = currentFrame
            return true
        end
    end
    return false
end

local function getActiveRerollHolders()
    expireStaleWindow()
    if rerollWindow ~= nil then
        local player = rerollWindow.player
        if player and hasGenesisDie(player) then
            rerollWindow.morphed = true
            return { player }
        end
        return nil
    end

    if hasActiveRestockMachine(false) or isActiveDiceRoomTrigger() then
        local holders = findGenesisDieHolders()
        if #holders > 0 then
            return holders
        end
    end

    return nil
end

local function isEligibleReplacementId(itemId, oldItemId, breakfastId)
    if type(itemId) ~= "number" or itemId <= 0 then
        return false
    end
    if itemId == oldItemId or itemId == breakfastId then
        return false
    end
    if RegistryRef ~= nil and RegistryRef.IsApexRelic(itemId) then
        return false
    end
    if isQuestItem(itemId) then
        return false
    end
    local cfg = getItemConfigEntry(itemId)
    if cfg and ItemType ~= nil and cfg.Type == ItemType.ITEM_TRINKET then
        return false
    end
    return true
end

local function resolveRoomPool(player, itemPool, room)
    if player and CollectibleType ~= nil and CollectibleType.COLLECTIBLE_CHAOS ~= nil
        and type(player.HasCollectible) == "function" and player:HasCollectible(CollectibleType.COLLECTIBLE_CHAOS)
        and type(itemPool.GetLastPool) == "function" then
        local lastPool = itemPool:GetLastPool()
        if type(lastPool) == "number" and lastPool >= 0 then
            return lastPool
        end
    end
    if room and type(itemPool.GetPoolForRoom) == "function" then
        local spawnSeed = (type(room.GetSpawnSeed) == "function") and room:GetSpawnSeed() or 1
        local poolType = itemPool:GetPoolForRoom(room:GetType(), spawnSeed)
        if type(poolType) == "number" and poolType >= 0 then
            return poolType
        end
    end
    if ItemPoolType ~= nil and type(ItemPoolType.POOL_TREASURE) == "number" then
        return ItemPoolType.POOL_TREASURE
    end
    return 0
end

local function pickFloorReplacement(player, pickup, oldItemId, targetSubType, floor)
    if floor <= 0 then
        return nil
    end

    local breakfastId = getBreakfastId()
    local targetQuality = getItemQuality(targetSubType)
    if targetSubType ~= breakfastId and targetQuality >= floor then
        return nil
    end

    local game = getGame()
    if not game or type(game.GetItemPool) ~= "function" then
        return nil
    end
    local itemPool = game:GetItemPool()
    if not itemPool then
        return nil
    end
    local room = (type(game.GetRoom) == "function") and game:GetRoom() or nil
    local poolType = resolveRoomPool(player, itemPool, room)
    local rng = RNG()
    rng:SetSeed(normalizeSeed((tonumber(pickup.InitSeed) or 1) + floor * 31), 35)

    -- Path A: Exact remaining pool inspection (REPENTOGON GetCollectiblesFromPool).
    if type(itemPool.GetCollectiblesFromPool) == "function" then
        local okList, poolList = pcall(itemPool.GetCollectiblesFromPool, itemPool, poolType)
        if okList and type(poolList) == "table" and #poolList > 0 then
            local unownedEligible = {}
            local allEligible = {}
            local seen = {}
            for _, entry in ipairs(poolList) do
                local id = (type(entry) == "table") and (entry.itemID or entry.ItemID) or entry
                local weight = (type(entry) == "table") and entry.weight or 1.0
                local removeOn = (type(entry) == "table" and type(entry.removeOn) == "number") and entry.removeOn or 0
                local unlocked = (type(entry) == "table") and entry.isUnlocked
                if (weight == nil or (weight > 0 and weight > removeOn))
                    and unlocked ~= false and not seen[id]
                    and isEligibleReplacementId(id, oldItemId, breakfastId) then
                    seen[id] = true
                    local q = getItemQuality(id)
                    local rec = { id = id, quality = q }
                    allEligible[#allEligible + 1] = rec
                    if not isOwnedByAnyPlayer(id) then
                        unownedEligible[#unownedEligible + 1] = rec
                    end
                end
            end

            local eligible = (#unownedEligible > 0) and unownedEligible or allEligible
            local maxPoolQuality = -1
            for _, item in ipairs(eligible) do
                if item.quality > maxPoolQuality then
                    maxPoolQuality = item.quality
                end
            end

            if maxPoolQuality < 0 then
                return nil
            end
            if targetSubType ~= breakfastId and targetQuality >= maxPoolQuality then
                return nil
            end

            local effectiveFloor = math.min(floor, maxPoolQuality)
            local candidates = {}
            for _, item in ipairs(eligible) do
                if item.quality >= effectiveFloor then
                    candidates[#candidates + 1] = item.id
                end
            end

            if #candidates > 0 then
                local chosen = candidates[rng:RandomInt(#candidates) + 1]
                consumeFromItemPool(itemPool, chosen)
                return chosen
            end
            return nil
        end
    end

    -- Path B: Bounded non-decreasing sample fallback if GetCollectiblesFromPool is unavailable/empty.
    if type(itemPool.GetCollectible) ~= "function" then
        return nil
    end

    local bestId = nil
    local bestQuality = (targetSubType == breakfastId) and -1 or targetQuality
    for attempt = 1, MAX_SAMPLE_ATTEMPTS do
        local probeSeed = normalizeSeed(rng:Next() + attempt * 17)
        local candidate = itemPool:GetCollectible(poolType, false, probeSeed, targetSubType)
        if isEligibleReplacementId(candidate, oldItemId, breakfastId) and not isOwnedByAnyPlayer(candidate) then
            local q = getItemQuality(candidate)
            if q >= floor then
                consumeFromItemPool(itemPool, candidate)
                return candidate
            end
            if q > bestQuality then
                bestQuality = q
                bestId = candidate
            end
        end
    end

    if bestId ~= nil then
        consumeFromItemPool(itemPool, bestId)
    end
    return bestId
end

local function onPreUseItem(_, itemId, _rng, player)
    if excludedRerollItems[itemId] then
        rerollWindow = nil
        return nil
    end
    if allowedRerollItems[itemId] and hasGenesisDie(player) then
        rerollWindow = {
            frame = getFrameCount(),
            player = player,
            source = "pre_item",
            morphed = false,
        }
    end
    return nil
end

local function onUseItem(_, itemId)
    if allowedRerollItems[itemId] and rerollWindow ~= nil and rerollWindow.source == "pre_item" then
        rerollWindow = nil
    end
    return nil
end

local function onPreUseCard(_, cardId, player)
    if allowedRerollCards[cardId] and hasGenesisDie(player) then
        rerollWindow = {
            frame = getFrameCount(),
            player = player,
            source = "pre_card",
            morphed = false,
        }
    end
    return nil
end

local function onUseCard(_, cardId, player)
    if not allowedRerollCards[cardId] then
        return nil
    end
    local frame = getFrameCount()
    if rerollWindow ~= nil and rerollWindow.source == "pre_card" and rerollWindow.frame == frame then
        -- Always close the pre-card window cleanly on MC_USE_CARD, even if no pedestal morphed.
        rerollWindow = nil
        return nil
    end
    if CompatRef == nil or not CompatRef.HasCallback("MC_PRE_USE_CARD") then
        if hasGenesisDie(player) then
            rerollWindow = {
                frame = frame,
                player = player,
                source = "card",
                morphed = false,
            }
        end
    else
        rerollWindow = nil
    end
    return nil
end

local function onPrePickupMorph(_, pickup, eType, variant, subType, _keepPrice, _keepSeed, _ignoreModifiers)
    if isReplacing then
        return nil
    end
    if not pickup or pickup.Variant ~= PickupVariant.PICKUP_COLLECTIBLE then
        return nil
    end
    if eType ~= nil and eType ~= EntityType.ENTITY_PICKUP then
        return nil
    end
    local targetVariant = (variant ~= nil) and variant or pickup.Variant
    if targetVariant ~= PickupVariant.PICKUP_COLLECTIBLE then
        return nil
    end

    local oldId = pickup.SubType
    local newId = subType
    if type(oldId) ~= "number" or oldId <= 0 or type(newId) ~= "number" or newId <= 0 or oldId == newId then
        return nil
    end
    -- Always defer existing Apex pedestals to PoolManager (which blocks morphing them).
    if isApexPedestal(pickup) then
        return nil
    end

    -- Reject all morphs (including keepSeed=true passive cycles) outside an explicit single-frame active reroll source.
    local holders = getActiveRerollHolders()
    if not holders or #holders == 0 then
        return nil
    end

    local sanitizedId = newId
    local wasForeignApex = false
    if RegistryRef ~= nil and RegistryRef.IsApexRelic(newId) then
        wasForeignApex = true
        if PoolManagerRef ~= nil and type(PoolManagerRef.SanitizeMorph) == "function" then
            local redirected = PoolManagerRef.SanitizeMorph(pickup, newId)
            if type(redirected) == "number" and redirected > 0 then
                sanitizedId = redirected
            else
                sanitizedId = getBreakfastId()
            end
        else
            sanitizedId = getBreakfastId()
        end
    end

    local maxFloor = 0
    for _, holder in ipairs(holders) do
        local res = ApplyRerollImprint(holder, pickup, oldId)
        if res.qualityFloor > maxFloor then
            maxFloor = res.qualityFloor
        end
    end

    isReplacing = true
    local ok, replacement = pcall(pickFloorReplacement, holders[1], pickup, oldId, sanitizedId, maxFloor)
    isReplacing = false
    local finalSubType = nil
    if ok and type(replacement) == "number" and replacement > 0 then
        finalSubType = replacement
    elseif wasForeignApex then
        finalSubType = sanitizedId
    end

    if finalSubType ~= nil and finalSubType ~= newId then
        return {
            (eType ~= nil) and eType or pickup.Type,
            targetVariant,
            finalSubType,
        }
    end

    return nil
end

local function onEvaluateCache(_, player, cacheFlag)
    if not hasGenesisDie(player) or SaveManagerRef == nil then
        return
    end
    local data = SaveManagerRef.GetRelicData(player, GenesisDie.Key)
    local stats = data and data.stats
    if type(stats) ~= "table" then
        return
    end

    if cacheFlag == CacheFlag.CACHE_DAMAGE then
        local bonus = tonumber(stats.damage) or 0
        if bonus > 0 then
            player.Damage = (player.Damage or 0) + bonus
        end
    elseif cacheFlag == CacheFlag.CACHE_FIREDELAY then
        local bonusTps = tonumber(stats.firedelay) or 0
        if bonusTps > 0 then
            local incomingDelay = player.MaxFireDelay or 10
            local currentTps = 30.0 / math.max(0.01, incomingDelay + 1.0)
            local nextTps = currentTps + bonusTps
            local candidateDelay = math.max(MIN_MAX_FIRE_DELAY, (30.0 / nextTps) - 1.0)
            player.MaxFireDelay = math.min(incomingDelay, candidateDelay)
        end
    elseif cacheFlag == CacheFlag.CACHE_LUCK then
        local bonus = tonumber(stats.luck) or 0
        if bonus > 0 then
            player.Luck = (player.Luck or 0) + bonus
        end
    elseif cacheFlag == CacheFlag.CACHE_SPEED then
        local bonus = tonumber(stats.speed) or 0
        if bonus > 0 then
            player.MoveSpeed = math.min(2.0, (player.MoveSpeed or 1.0) + bonus)
        end
    end
end

local function onEntityTakeDmg(_, entity, amount, flags)
    if not entity or entity.Type ~= EntityType.ENTITY_PLAYER then
        return nil
    end
    if type(amount) ~= "number" or amount <= 0 then
        return nil
    end
    local fakeFlag = (DamageFlag ~= nil and type(DamageFlag.DAMAGE_FAKE) == "number") and DamageFlag.DAMAGE_FAKE or 0
    if fakeFlag ~= 0 and type(flags) == "number" and (flags & fakeFlag) ~= 0 then
        return nil
    end
    local player = (type(entity.ToPlayer) == "function") and entity:ToPlayer() or nil
    if not player or isPuppetPlayer(player) or SaveManagerRef == nil then
        return nil
    end
    local slotKey = SaveManagerRef.GetPlayerSlotKey(player)
    if slotKey then
        roomDamagedBySlot[slotKey] = true
    end
    return nil
end

local function refundPrimaryActiveCharge(player, amount)
    local slot = (ActiveSlot ~= nil and ActiveSlot.SLOT_PRIMARY ~= nil) and ActiveSlot.SLOT_PRIMARY or 0
    if type(player.GetActiveItem) ~= "function" then
        return
    end
    local activeId = player:GetActiveItem(slot)
    if type(activeId) ~= "number" or activeId <= 0 then
        return
    end
    local cfg = getItemConfigEntry(activeId)
    if cfg and ItemConfig ~= nil and type(cfg.ChargeType) == "number" then
        if (ItemConfig.CHARGE_TIMED ~= nil and cfg.ChargeType == ItemConfig.CHARGE_TIMED)
            or (ItemConfig.CHARGE_SPECIAL ~= nil and cfg.ChargeType == ItemConfig.CHARGE_SPECIAL) then
            return
        end
    end
    if type(player.AddActiveCharge) == "function" then
        player:AddActiveCharge(amount, slot, true, false, false)
    elseif type(player.GetActiveCharge) == "function" and type(player.SetActiveCharge) == "function" then
        local current = player:GetActiveCharge(slot) or 0
        local target = current + amount
        if cfg and type(cfg.MaxCharges) == "number" and cfg.MaxCharges > 0 then
            target = math.min(cfg.MaxCharges, target)
        end
        player:SetActiveCharge(target, slot)
    end
end

local function onPreSpawnCleanAward()
    local game = getGame()
    if not game or type(game.GetRoom) ~= "function" then
        return nil
    end
    local room = game:GetRoom()
    if not room or type(room.GetType) ~= "function" or room:GetType() ~= RoomType.ROOM_BOSS then
        return nil
    end
    for _, holder in ipairs(findGenesisDieHolders()) do
        local slotKey = SaveManagerRef.GetPlayerSlotKey(holder)
        if slotKey and not roomDamagedBySlot[slotKey] then
            refundPrimaryActiveCharge(holder, BOSS_NOHIT_CHARGE_REFUND)
        end
    end
    return nil
end

local function onPostNewRoom()
    rerollWindow = nil
    roomDamagedBySlot = {}
    restockMachineState = {}
    for roomKey, consumedFrame in pairs(diceRoomConsumed) do
        if consumedFrame ~= -1 then
            diceRoomConsumed[roomKey] = -1
        end
    end
end

local function onPostGameStarted()
    resetRuntimeState()
end

local function onPostUpdate()
    expireStaleWindow()
    hasActiveRestockMachine(true)
end

local function unregisterCallbacks(mod)
    if not mod or type(mod.RemoveCallback) ~= "function" then
        return
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    mod:RemoveCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    mod:RemoveCallback(ModCallbacks.MC_POST_UPDATE, onPostUpdate)
    mod:RemoveCallback(ModCallbacks.MC_PRE_USE_ITEM, onPreUseItem)
    mod:RemoveCallback(ModCallbacks.MC_USE_ITEM, onUseItem)
    if CompatRef ~= nil and CompatRef.HasCallback("MC_PRE_USE_CARD") then
        mod:RemoveCallback(ModCallbacks.MC_PRE_USE_CARD, onPreUseCard)
    end
    mod:RemoveCallback(ModCallbacks.MC_USE_CARD, onUseCard)
    mod:RemoveCallback(ModCallbacks.MC_PRE_PICKUP_MORPH, onPrePickupMorph)
    mod:RemoveCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
    mod:RemoveCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, onEntityTakeDmg)
    mod:RemoveCallback(ModCallbacks.MC_PRE_SPAWN_CLEAN_AWARD, onPreSpawnCleanAward)
end

function GenesisDie.Init(mod, ctx)
    if modRef ~= nil then
        unregisterCallbacks(modRef)
    end

    modRef = mod
    CompatRef = ctx and ctx.Compat or nil
    RegistryRef = ctx and ctx.Registry or nil
    SaveManagerRef = ctx and ctx.SaveManager or nil
    PoolManagerRef = ctx and ctx.PoolManager or nil

    refreshLookupTables()
    resetRuntimeState()

    if not modRef or type(modRef.AddCallback) ~= "function" then
        return
    end

    modRef:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    modRef:AddCallback(ModCallbacks.MC_POST_UPDATE, onPostUpdate)
    modRef:AddCallback(ModCallbacks.MC_PRE_USE_ITEM, onPreUseItem)
    modRef:AddCallback(ModCallbacks.MC_USE_ITEM, onUseItem)
    if CompatRef ~= nil and CompatRef.HasCallback("MC_PRE_USE_CARD") then
        modRef:AddCallback(ModCallbacks.MC_PRE_USE_CARD, onPreUseCard)
    end
    modRef:AddCallback(ModCallbacks.MC_USE_CARD, onUseCard)
    modRef:AddCallback(ModCallbacks.MC_PRE_PICKUP_MORPH, onPrePickupMorph)
    modRef:AddCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
    modRef:AddCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, onEntityTakeDmg, EntityType.ENTITY_PLAYER)
    modRef:AddCallback(ModCallbacks.MC_PRE_SPAWN_CLEAN_AWARD, onPreSpawnCleanAward)
end

GenesisDie._Internal = {
    ApplyRerollImprint = ApplyRerollImprint,
    GetPedestalQualityFloor = GetPedestalQualityFloor,
}

return GenesisDie
