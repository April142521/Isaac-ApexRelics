-- #30 Tainted Keeper Q5 Relic: Sovereign Black Card (血汗黑卡)
-- Every paid shop purchase (MC_POST_PICKUP_SHOP_PURCHASE with moneySpent > 0)
-- permanently grants +5% damage and +0.2 flat tears (persisted, cap 100), and
-- rolls a 35% cashback (50/50 half-price or full free refund).
-- Entering a non-Greed Shop spawns 1 extra Q3-Q4 high-tier pedestal once per
-- shop (persisted in SaveManager, AutoUpdatePrice = false, ShopItemId = -1).
-- Timed enemy-dropped pennies (Timeout > 0) roll a 35% upgrade into Nickel /
-- Lucky Penny / Dime while preserving Timeout. Collecting 5 timed enemy coins
-- activates 5s (150f) Golden Rain Barrage: upgrading fired tears into piercing
-- golden coin shots and adding +2 flanking golden coin tears per volley frame
-- (6-shot total) identically on 1.0.12e and Repentance+.

local defaultCompat = require("scripts.core.compat")
local defaultUtils = require("scripts.core.utils")

local SovereignBlackCard = {
    Key = "t_keeper",
}

local MAX_PURCHASE_STACKS = 100
local DMG_PCT_PER_PURCHASE = 0.05
local TPS_PER_PURCHASE = 0.2
local CASHBACK_CHANCE = 0.35
local EXTRA_SHOP_PRICE = 15

local TIMED_COIN_UPGRADE_CHANCE = 0.35
local TIMED_COIN_STREAK_TARGET = 5
local TIMED_COIN_WINDOW_FRAMES = 300
local GOLDEN_BARRAGE_DURATION = 150
local BARRAGE_FLANK_ANGLE = 18.0

local SHOP_FALLBACK_POOLS = {
    "POOL_SHOP",
    "POOL_TREASURE",
    "POOL_ANGEL",
    "POOL_SECRET",
}

local modRef = nil
local CompatRef = defaultCompat
local RegistryRef = nil
local SaveManagerRef = nil
local PoolManagerRef = nil
local UtilsRef = defaultUtils

local gameStarted = false
local lastSyncedPurchases = {}
local upgradedCoinSeeds = {}
local collectedTimedCoins = {}
local timedStreakBySlot = {}
local goldenBarrageUntil = {}
local lastVolleyFrame = {}
local inGoldenBarrage = false
local fallbackRelicData = {}

local function isFinite(n)
    return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

local function getUtils()
    return UtilsRef or defaultUtils
end

local function getCompat()
    return CompatRef or defaultCompat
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

local function hasCallback(name)
    if CompatRef ~= nil and type(CompatRef.HasCallback) == "function" then
        return CompatRef.HasCallback(name)
    end
    return type(name) == "string" and ModCallbacks ~= nil and ModCallbacks[name] ~= nil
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

local function isCoopGhost(player)
    if player ~= nil and type(player.IsCoopGhost) == "function" then
        local ok, ghost = pcall(player.IsCoopGhost, player)
        if ok and ghost == true then
            return true
        end
    end
    return false
end

local function hasBlackCard(player)
    if player == nil or isPuppetPlayer(player) or isCoopGhost(player) then
        return false, nil
    end
    return getUtils().HasRelic(player, SovereignBlackCard.Key, RegistryRef)
end

local function getSlotKey(player)
    if player ~= nil and SaveManagerRef ~= nil and type(SaveManagerRef.GetPlayerSlotKey) == "function" then
        local k = SaveManagerRef.GetPlayerSlotKey(player)
        if type(k) == "string" and k ~= "" then
            return k
        end
    end
    return "h:" .. tostring(getUtils().GetPtrHash(player))
end

local function getOrInitRelicData(player)
    local data = nil
    if player ~= nil and SaveManagerRef ~= nil and type(SaveManagerRef.GetRelicData) == "function" then
        local loaded = SaveManagerRef.GetRelicData(player, SovereignBlackCard.Key)
        if type(loaded) == "table" then
            data = loaded
        end
    end
    if data == nil then
        local sk = getSlotKey(player)
        if type(fallbackRelicData[sk]) ~= "table" then
            fallbackRelicData[sk] = {}
        end
        data = fallbackRelicData[sk]
    end
    if not isFinite(data.purchaseCount) or data.purchaseCount < 0 then
        data.purchaseCount = 0
    else
        data.purchaseCount = math.min(MAX_PURCHASE_STACKS, math.floor(data.purchaseCount))
    end
    if type(data.visitedShops) ~= "table" then
        data.visitedShops = {}
    end
    return data
end

local function getCurrentShopKey()
    local game = getGame()
    local level = (game and type(game.GetLevel) == "function") and game:GetLevel() or nil
    local stage = (level and type(level.GetStage) == "function") and level:GetStage() or 1
    local stageType = (level and type(level.GetStageType) == "function") and level:GetStageType() or 0
    local roomIdx = (level and type(level.GetCurrentRoomIndex) == "function") and level:GetCurrentRoomIndex() or 0
    return tostring(stage) .. ":" .. tostring(stageType) .. ":" .. tostring(roomIdx)
end

local function findAnyHolder()
    local game = getGame()
    if not game or type(game.GetNumPlayers) ~= "function" or type(game.GetPlayer) ~= "function" then
        return nil, nil
    end
    local count = game:GetNumPlayers()
    for i = 0, count - 1 do
        local p = game:GetPlayer(i)
        local has, def = hasBlackCard(p)
        if has then
            return p, def
        end
    end
    return nil, nil
end

local function hasConfigTag(cfg, mask)
    if cfg == nil or type(mask) ~= "number" or mask == 0 then
        return false
    end
    if type(cfg.HasTags) == "function" then
        local ok, res = pcall(cfg.HasTags, cfg, mask)
        if ok then
            return res == true
        end
    end
    if type(cfg.Tags) == "number" then
        return (cfg.Tags & mask) == mask
    end
    return false
end

local function isEligibleHighTierShopItem(player, itemId)
    if type(itemId) ~= "number" or itemId <= 0 then
        return false
    end
    local breakfastId = (CollectibleType ~= nil and CollectibleType.COLLECTIBLE_BREAKFAST) or 25
    if itemId == breakfastId then
        return false
    end
    if RegistryRef ~= nil and type(RegistryRef.IsApexRelic) == "function" and RegistryRef.IsApexRelic(itemId) then
        return false
    end
    if Isaac == nil or type(Isaac.GetItemConfig) ~= "function" then
        return false
    end
    local cfg = Isaac.GetItemConfig():GetCollectible(itemId)
    if cfg == nil then
        return false
    end
    if (tonumber(cfg.Quality) or 0) < 3 then
        return false
    end
    local okHidden, hidden = pcall(function() return cfg.Hidden end)
    if okHidden and hidden == true then
        return false
    end
    if type(cfg.IsAvailable) == "function" then
        local okAvail, avail = pcall(cfg.IsAvailable, cfg)
        if okAvail and avail ~= true then
            return false
        end
    end
    local questMask = (ItemConfig ~= nil and type(ItemConfig.TAG_QUEST) == "number")
        and ItemConfig.TAG_QUEST
        or (1 << 15)
    if hasConfigTag(cfg, questMask) then
        return false
    end
    if player ~= nil and type(player.GetCollectibleNum) == "function" then
        local okNum, num = pcall(player.GetCollectibleNum, player, itemId, true, false)
        if okNum and isFinite(num) and num > 0 then
            return false
        end
    end
    return true
end

local function pickHighTierShopItem(player, seed)
    local game = getGame()
    local itemPool = (game and type(game.GetItemPool) == "function") and game:GetItemPool() or nil
    local candidates = {}
    local seen = {}

    if itemPool ~= nil and type(itemPool.GetCollectiblesFromPool) == "function" and ItemPoolType ~= nil then
        for i = 1, #SHOP_FALLBACK_POOLS do
            local pVal = ItemPoolType[SHOP_FALLBACK_POOLS[i]]
            if type(pVal) == "number" then
                local okList, list = pcall(itemPool.GetCollectiblesFromPool, itemPool, pVal)
                if okList and type(list) == "table" then
                    for j = 1, #list do
                        local entry = list[j]
                        local availableInPool = true
                        local id = entry
                        if type(entry) == "table" then
                            id = entry.itemID or entry.ItemID
                            if (type(entry.weight) == "number" and entry.weight <= 0) or entry.isUnlocked == false then
                                availableInPool = false
                            end
                        end
                        if availableInPool and type(id) == "number" and not seen[id] and isEligibleHighTierShopItem(player, id) then
                            seen[id] = true
                            candidates[#candidates + 1] = id
                        end
                    end
                end
            end
            if #candidates > 0 then
                break
            end
        end
    end

    if #candidates == 0 and Isaac ~= nil and type(Isaac.GetItemConfig) == "function" then
        local itemConfig = Isaac.GetItemConfig()
        local maxId = (CollectibleType ~= nil and type(CollectibleType.NUM_COLLECTIBLES) == "number")
            and (CollectibleType.NUM_COLLECTIBLES - 1)
            or 732
        for id = 1, maxId do
            if isEligibleHighTierShopItem(player, id) then
                candidates[#candidates + 1] = id
            end
        end
    end

    if #candidates == 0 then
        return (CollectibleType ~= nil and CollectibleType.COLLECTIBLE_SACRED_HEART) or 182
    end
    local rng = RNG()
    local safeSeed = (isFinite(seed) and seed > 0) and math.floor(seed) or 1
    rng:SetSeed(safeSeed, 35)
    local chosen = candidates[rng:RandomInt(#candidates) + 1]
    if itemPool ~= nil and type(itemPool.RemoveCollectible) == "function" then
        pcall(itemPool.RemoveCollectible, itemPool, chosen)
    end
    return chosen
end

local function spawnExtraShopPedestal(holder)
    local game = getGame()
    local room = (game and type(game.GetRoom) == "function") and game:GetRoom() or nil
    if room == nil or Isaac == nil or type(Isaac.Spawn) ~= "function" then
        return
    end
    local center = (type(room.GetCenterPos) == "function" and room:GetCenterPos()) or Vector(320, 280)
    local anchor = Vector(center.X + 80, center.Y - 40)
    local spawnPos = (type(room.FindFreePickupSpawnPosition) == "function")
        and room:FindFreePickupSpawnPosition(anchor, 0, true)
        or anchor
    local seed = (type(room.GetDecorationSeed) == "function" and room:GetDecorationSeed()) or (getFrameCount() + 77)
    local itemId = pickHighTierShopItem(holder, seed)

    local function doSpawn()
        local ok, ent = pcall(Isaac.Spawn, EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE, itemId, spawnPos, Vector(0, 0), nil)
        if ok and ent ~= nil then
            local pk = (type(ent.ToPickup) == "function" and ent:ToPickup()) or ent
            pk.Price = EXTRA_SHOP_PRICE
            pk.AutoUpdatePrice = false
            pk.ShopItemId = -1
            if type(pk.GetData) == "function" then
                local d = pk:GetData()
                if type(d) == "table" then
                    d.ApexKeeperExtraSlot = true
                end
            end
        end
    end

    if PoolManagerRef ~= nil and type(PoolManagerRef.WithSuppressedAscension) == "function" then
        PoolManagerRef.WithSuppressedAscension(doSpawn)
    else
        doSpawn()
    end
end

local function tryUpgradeTimedCoin(pickup)
    if pickup == nil or pickup.Variant ~= PickupVariant.PICKUP_COIN then
        return
    end
    if not isFinite(pickup.Timeout) or pickup.Timeout <= 0 then
        return
    end
    if isFinite(pickup.Price) and pickup.Price ~= 0 then
        return
    end
    local seedKey = tostring(pickup.InitSeed or getUtils().GetEntityKey(pickup))
    if upgradedCoinSeeds[seedKey] then
        return
    end
    local holder, def = findAnyHolder()
    if holder == nil or def == nil then
        return
    end
    upgradedCoinSeeds[seedKey] = true

    local pennySub = (CoinSubType ~= nil and CoinSubType.COIN_PENNY) or 1
    local doubleSub = (CoinSubType ~= nil and CoinSubType.COIN_DOUBLEPACK) or 4
    if pickup.SubType ~= pennySub and pickup.SubType ~= doubleSub then
        return
    end

    local rng = RNG()
    local seed = (isFinite(pickup.InitSeed) and pickup.InitSeed > 0) and math.floor(pickup.InitSeed) or (getFrameCount() + 19)
    rng:SetSeed(seed, 35)
    if rng:RandomFloat() >= TIMED_COIN_UPGRADE_CHANCE then
        return
    end

    local roll = rng:RandomFloat()
    local targetSub = (CoinSubType ~= nil and CoinSubType.COIN_NICKEL) or 2
    if roll >= 0.85 then
        targetSub = (CoinSubType ~= nil and CoinSubType.COIN_DIME) or 3
    elseif roll >= 0.55 then
        targetSub = (CoinSubType ~= nil and CoinSubType.COIN_LUCKYPENNY) or 5
    end

    local savedTimeout = pickup.Timeout
    if type(pickup.Morph) == "function" then
        pcall(pickup.Morph, pickup, EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COIN, targetSub, true, true, true)
    else
        pickup.SubType = targetSub
    end
    pickup.Timeout = savedTimeout
end

local function syncPurchaseCache(player, sk, count)
    if lastSyncedPurchases[sk] == count then
        return
    end
    lastSyncedPurchases[sk] = count
    if player ~= nil and type(player.AddCacheFlags) == "function" and type(player.EvaluateItems) == "function" then
        player:AddCacheFlags(CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_FIREDELAY)
        player:EvaluateItems()
    end
end

function SovereignBlackCard.GetTimedCoinStreak(player)
    if player == nil then
        return 0
    end
    local st = timedStreakBySlot[getSlotKey(player)]
    return (type(st) == "table" and st.count) or 0
end

function SovereignBlackCard.IsGoldenBarrageActive(player)
    if player == nil then
        return false
    end
    local untilFrame = goldenBarrageUntil[getSlotKey(player)]
    return type(untilFrame) == "number" and getFrameCount() <= untilFrame
end

local function resetRuntimeState()
    lastSyncedPurchases = {}
    upgradedCoinSeeds = {}
    collectedTimedCoins = {}
    timedStreakBySlot = {}
    goldenBarrageUntil = {}
    lastVolleyFrame = {}
    inGoldenBarrage = false
end

local function onShopPurchase(_, _pickup, player, moneySpent)
    if player == nil or not isFinite(moneySpent) or moneySpent <= 0 then
        return
    end
    local has, def = hasBlackCard(player)
    if not has or def == nil then
        return
    end

    local sk = getSlotKey(player)
    local rData = getOrInitRelicData(player)
    rData.purchaseCount = math.min(MAX_PURCHASE_STACKS, rData.purchaseCount + 1)
    syncPurchaseCache(player, sk, rData.purchaseCount)

    local rng = (type(player.GetCollectibleRNG) == "function") and player:GetCollectibleRNG(def.itemId) or RNG()
    if rng:RandomFloat() < CASHBACK_CHANCE then
        local refund = (rng:RandomFloat() < 0.5)
            and math.floor(moneySpent)
            or math.ceil(moneySpent * 0.5)
        if refund > 0 and type(player.AddCoins) == "function" then
            pcall(player.AddCoins, player, refund)
            if SoundEffect ~= nil and SoundEffect.SOUND_CASH_REGISTER ~= nil then
                getUtils().PlaySound(SoundEffect.SOUND_CASH_REGISTER, 0.85, 1.1)
            end
        end
    end
end

local function onPostNewRoom()
    upgradedCoinSeeds = {}
    collectedTimedCoins = {}
    lastVolleyFrame = {}

    -- Guard against Continue startup order (MC_POST_NEW_ROOM fires BEFORE SaveManager loads on MC_POST_GAME_STARTED).
    if not gameStarted or isGreedMode() then
        return
    end
    local game = getGame()
    local room = (game and type(game.GetRoom) == "function") and game:GetRoom() or nil
    if room == nil or type(room.GetType) ~= "function" or room:GetType() ~= RoomType.ROOM_SHOP then
        return
    end
    local holder = findAnyHolder()
    if holder == nil then
        return
    end
    local rData = getOrInitRelicData(holder)
    local shopKey = getCurrentShopKey()
    if rData.visitedShops[shopKey] == true then
        return
    end
    rData.visitedShops[shopKey] = true
    spawnExtraShopPedestal(holder)
end

local function clearVisitedShopsForAllHolders()
    local game = getGame()
    if not game or type(game.GetNumPlayers) ~= "function" or type(game.GetPlayer) ~= "function" then
        return
    end
    local count = game:GetNumPlayers()
    for i = 0, count - 1 do
        local p = game:GetPlayer(i)
        if hasBlackCard(p) then
            local rData = getOrInitRelicData(p)
            rData.visitedShops = {}
        end
    end
end

local function onPostNewLevel()
    if not gameStarted then
        return
    end
    clearVisitedShopsForAllHolders()
end

local function onUseRKey()
    clearVisitedShopsForAllHolders()
    return nil
end

local function onPostPickupInit(_, pickup)
    tryUpgradeTimedCoin(pickup)
end

local function onPostPickupUpdate(_, pickup)
    tryUpgradeTimedCoin(pickup)
end

local function onPrePickupCollision(_, pickup, collider)
    if pickup == nil or pickup.Variant ~= PickupVariant.PICKUP_COIN then
        return nil
    end
    if not isFinite(pickup.Timeout) or pickup.Timeout <= 0 then
        return nil
    end
    if isFinite(pickup.Price) and pickup.Price ~= 0 then
        return nil
    end
    if isFinite(pickup.Wait) and pickup.Wait > 0 then
        return nil
    end
    if type(pickup.IsDead) == "function" and pickup:IsDead() then
        return nil
    end
    if collider == nil or type(collider.ToPlayer) ~= "function" then
        return nil
    end
    local player = collider:ToPlayer()
    if not hasBlackCard(player) then
        return nil
    end

    local utils = getUtils()
    local coinKey = utils.GetEntityKey(pickup)
    if collectedTimedCoins[coinKey] then
        return nil
    end
    collectedTimedCoins[coinKey] = true

    local now = getFrameCount()
    local sk = getSlotKey(player)
    local st = timedStreakBySlot[sk]
    if type(st) ~= "table" or (now - (st.lastFrame or -999)) > TIMED_COIN_WINDOW_FRAMES then
        st = { count = 0, lastFrame = now }
        timedStreakBySlot[sk] = st
    end
    st.count = st.count + 1
    st.lastFrame = now

    if st.count >= TIMED_COIN_STREAK_TARGET then
        st.count = 0
        goldenBarrageUntil[sk] = now + GOLDEN_BARRAGE_DURATION
        if SoundEffect ~= nil and SoundEffect.SOUND_GOLD_HEART ~= nil then
            utils.PlaySound(SoundEffect.SOUND_GOLD_HEART, 0.9, 1.15)
        end
    end
    return nil
end

local function styleGoldenTear(tear, boostStats)
    local utils = getUtils()
    if TearVariant ~= nil and TearVariant.COIN ~= nil then
        tear.Variant = TearVariant.COIN
    end
    if TearFlags ~= nil then
        if TearFlags.TEAR_PIERCING ~= nil then
            utils.AddTearFlag(tear, TearFlags.TEAR_PIERCING)
        end
        if TearFlags.TEAR_GREED_COIN ~= nil then
            utils.AddTearFlag(tear, TearFlags.TEAR_GREED_COIN)
        end
    end
    if boostStats then
        if isFinite(tear.CollisionDamage) then
            tear.CollisionDamage = tear.CollisionDamage * 1.15
        end
        if isFinite(tear.Scale) then
            tear.Scale = tear.Scale * 1.15
        end
    end
    if Color ~= nil then
        tear.Color = Color(1.0, 0.88, 0.25, 1.0, 0.15, 0.1, 0.0)
    end
end

local function onPostFireTear(_, tear)
    if inGoldenBarrage or tear == nil then
        return
    end
    if type(tear.GetData) == "function" then
        local td = tear:GetData()
        if type(td) == "table" and td.ApexGoldenBarrageExtra == true then
            return
        end
    end
    local utils = getUtils()
    local owner = utils.ResolveOwnerPlayer(tear)
    if not hasBlackCard(owner) then
        return
    end
    local now = getFrameCount()
    local sk = getSlotKey(owner)
    if type(goldenBarrageUntil[sk]) ~= "number" or now > goldenBarrageUntil[sk] then
        return
    end

    styleGoldenTear(tear, true)

    -- Spawn +2 flanking golden coin tears once per volley frame (turns 4-shot into 6-shot across 1.0.12e & Rep+).
    if lastVolleyFrame[sk] == now then
        return
    end
    lastVolleyFrame[sk] = now

    local rawVel = tear.Velocity or Vector(10, 0)
    local speed = rawVel:Length()
    if speed < 0.01 then
        speed = 10.0
    end
    -- Anchor flanking tears symmetrically around aim direction so 4-shot fan stays balanced.
    local aimDir = (type(owner.GetAimDirection) == "function" and owner:GetAimDirection()) or nil
    local baseVel
    if aimDir ~= nil and aimDir:LengthSquared() > 0.01 then
        baseVel = aimDir:Normalized() * speed
    elseif rawVel:LengthSquared() > 0.01 then
        baseVel = rawVel
    else
        baseVel = Vector(10, 0)
    end
    local spawnPos = tear.Position or owner.Position or Vector(320, 280)
    local dmg = isFinite(tear.CollisionDamage) and tear.CollisionDamage or (owner.Damage or 3.5)
    local scale = isFinite(tear.Scale) and tear.Scale or 1.0
    local coinVar = (TearVariant ~= nil and TearVariant.COIN) or 20
    local inheritedFlags = tear.TearFlags
    local inheritedAccel = tear.FallingAcceleration

    inGoldenBarrage = true
    local angles = { -BARRAGE_FLANK_ANGLE, BARRAGE_FLANK_ANGLE }
    for i = 1, 2 do
        local rotVel = (type(baseVel.Rotated) == "function") and baseVel:Rotated(angles[i]) or baseVel
        local extra = utils.SafeSpawnTear(owner, coinVar, spawnPos, rotVel, dmg, scale)
        if extra ~= nil then
            if type(extra.GetData) == "function" then
                local ed = extra:GetData()
                if type(ed) == "table" then
                    ed.ApexGoldenBarrageExtra = true
                end
            end
            if inheritedFlags ~= nil then
                utils.AddTearFlag(extra, inheritedFlags)
            end
            if isFinite(inheritedAccel) then
                extra.FallingAcceleration = inheritedAccel
            end
            styleGoldenTear(extra, false)
        end
    end
    inGoldenBarrage = false
end

local function onEvaluateCache(_, player, cacheFlag)
    if not hasBlackCard(player) then
        return
    end
    local rData = getOrInitRelicData(player)
    local count = rData.purchaseCount or 0
    if count <= 0 then
        return
    end
    if cacheFlag == CacheFlag.CACHE_DAMAGE then
        local cur = isFinite(player.Damage) and player.Damage or 3.5
        player.Damage = cur * (1.0 + count * DMG_PCT_PER_PURCHASE)
    elseif cacheFlag == CacheFlag.CACHE_FIREDELAY then
        getUtils().AddFlatTears(player, count * TPS_PER_PURCHASE)
    end
end

local function onPostPeffectUpdate(_, player)
    if not hasBlackCard(player) then
        return
    end
    local sk = getSlotKey(player)
    local rData = getOrInitRelicData(player)
    syncPurchaseCache(player, sk, rData.purchaseCount or 0)
end

local function onPostGameStarted()
    gameStarted = true
    resetRuntimeState()
end

local function onPreGameExit()
    gameStarted = false
    resetRuntimeState()
end

local function unregisterCallbacks(mod)
    if not mod or type(mod.RemoveCallback) ~= "function" then
        return
    end
    if hasCallback("MC_POST_PICKUP_SHOP_PURCHASE") then
        mod:RemoveCallback(ModCallbacks.MC_POST_PICKUP_SHOP_PURCHASE, onShopPurchase)
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    mod:RemoveCallback(ModCallbacks.MC_POST_NEW_LEVEL, onPostNewLevel)
    if CollectibleType ~= nil and CollectibleType.COLLECTIBLE_R_KEY ~= nil then
        mod:RemoveCallback(ModCallbacks.MC_USE_ITEM, onUseRKey)
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_PICKUP_INIT, onPostPickupInit)
    mod:RemoveCallback(ModCallbacks.MC_POST_PICKUP_UPDATE, onPostPickupUpdate)
    mod:RemoveCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, onPrePickupCollision)
    mod:RemoveCallback(ModCallbacks.MC_POST_FIRE_TEAR, onPostFireTear)
    mod:RemoveCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
    mod:RemoveCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    mod:RemoveCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    mod:RemoveCallback(ModCallbacks.MC_PRE_GAME_EXIT, onPreGameExit)
end

function SovereignBlackCard.Init(mod, ctx)
    if modRef ~= nil then
        unregisterCallbacks(modRef)
    end

    modRef = mod
    CompatRef = (ctx and ctx.Compat) or defaultCompat
    RegistryRef = (ctx and ctx.Registry) or nil
    SaveManagerRef = (ctx and ctx.SaveManager) or nil
    PoolManagerRef = (ctx and ctx.PoolManager) or nil
    UtilsRef = (ctx and ctx.Utils) or defaultUtils

    gameStarted = false
    fallbackRelicData = {}
    resetRuntimeState()

    if not modRef or type(modRef.AddCallback) ~= "function" then
        return
    end

    if hasCallback("MC_POST_PICKUP_SHOP_PURCHASE") then
        modRef:AddCallback(ModCallbacks.MC_POST_PICKUP_SHOP_PURCHASE, onShopPurchase)
    end
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_LEVEL, onPostNewLevel)
    if CollectibleType ~= nil and CollectibleType.COLLECTIBLE_R_KEY ~= nil then
        modRef:AddCallback(ModCallbacks.MC_USE_ITEM, onUseRKey, CollectibleType.COLLECTIBLE_R_KEY)
    end
    modRef:AddCallback(ModCallbacks.MC_POST_PICKUP_INIT, onPostPickupInit, PickupVariant.PICKUP_COIN)
    modRef:AddCallback(ModCallbacks.MC_POST_PICKUP_UPDATE, onPostPickupUpdate, PickupVariant.PICKUP_COIN)
    modRef:AddCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, onPrePickupCollision, PickupVariant.PICKUP_COIN)
    modRef:AddCallback(ModCallbacks.MC_POST_FIRE_TEAR, onPostFireTear)
    modRef:AddCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
    modRef:AddCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    modRef:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    modRef:AddCallback(ModCallbacks.MC_PRE_GAME_EXIT, onPreGameExit)
end

return SovereignBlackCard
