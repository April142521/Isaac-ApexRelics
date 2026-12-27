-- #4 Judas Q5 Relic: Thirty Pieces (三十银币)
-- Marks 1-3 hostile combat room enemies as Traitors that drop cursed silver
-- coins and grant temporary + permanent Regicide damage on death. Offers
-- dual-track Devil Room and Black Market pricing (15 / 30 coins when affordable,
-- immediately reverting to original heart prices when coins fall short), and
-- converts each betrayal deal into permanent crit scaling and Devil chance.
-- Shares all persisted progress seamlessly with Black Judas.

local defaultUtils = require("scripts.core.utils")

local ThirtyPieces = {
    Key = "judas",
}

local COIN_PRICE_ONE_HEART = 15
local COIN_PRICE_TWO_HEART = 30
local PERM_REGICIDE_DMG_STEP = 0.12
local FLOOR_REGICIDE_MULT_STEP = 0.08
local TRAITOR_PENNY_COUNT = 2
local TRAITOR_NICKEL_COUNT = 1

local BASE_CRIT_CHANCE = 0.10
local CRIT_CHANCE_PER_DEAL = 0.08
local MAX_CRIT_CHANCE = 0.60
local BASE_CRIT_MULT = 1.50
local CRIT_MULT_PER_DEAL = 0.15
local MAX_CRIT_MULT = 3.0

local DEVIL_BONUS_PER_DEAL = 0.12
local MAX_DEVIL_BONUS = 0.60

local TRAITOR_EMBLEM_TEXT = "[X]"
local TRAITOR_EMBLEM_OFFSET_Y = 30

local ONE_HEART_PRICE_NAMES = {
    "PRICE_ONE_HEART",
    "PRICE_ONE_SOUL_HEART",
}

local TWO_HEART_PRICE_NAMES = {
    "PRICE_TWO_HEARTS",
    "PRICE_THREE_SOULHEARTS",
    "PRICE_ONE_HEART_AND_TWO_SOULHEARTS",
    "PRICE_TWO_SOUL_HEARTS",
    "PRICE_ONE_HEART_AND_ONE_SOUL_HEART",
}

local modRef = nil
local CompatRef = nil
local RegistryRef = nil
local SaveManagerRef = nil
local UtilsRef = defaultUtils

local markedTraitors = {}
local killedTraitors = {}
local fallbackRelicData = {}

local function isFinite(n)
    return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

local function getGame()
    if Game ~= nil and (type(Game) == "function" or type(Game) == "table") then
        return Game()
    end
    return nil
end

local function getRoom()
    local game = getGame()
    if game and type(game.GetRoom) == "function" then
        return game:GetRoom()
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

local function getUtils()
    return UtilsRef or defaultUtils
end

local function hasCallback(name)
    if CompatRef ~= nil and type(CompatRef.HasCallback) == "function" then
        return CompatRef.HasCallback(name)
    end
    return type(name) == "string" and ModCallbacks ~= nil and ModCallbacks[name] ~= nil
end

local function isEntityAlive(entity)
    if entity == nil then
        return false
    end
    if type(entity.Exists) == "function" then
        local ok, exists = pcall(entity.Exists, entity)
        if not ok or exists ~= true then
            return false
        end
    end
    return true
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

local function isPlayerAlive(player)
    if player == nil then
        return false
    end
    if type(player.IsDead) == "function" then
        local ok, dead = pcall(player.IsDead, player)
        if ok and dead == true then
            return false
        end
    end
    if type(player.IsCoopGhost) == "function" then
        local ok, ghost = pcall(player.IsCoopGhost, player)
        if ok and ghost == true then
            return false
        end
    end
    return true
end

local function hasThirtyPieces(player)
    if player == nil or isPuppetPlayer(player) or not isPlayerAlive(player) then
        return false, nil
    end
    return getUtils().HasRelic(player, ThirtyPieces.Key, RegistryRef)
end

local function getAllHolders()
    local holders = {}
    local game = getGame()
    if not game or type(game.GetNumPlayers) ~= "function" or type(game.GetPlayer) ~= "function" then
        return holders
    end
    local count = game:GetNumPlayers()
    for i = 0, count - 1 do
        local p = game:GetPlayer(i)
        local okHas, def = hasThirtyPieces(p)
        if okHas then
            holders[#holders + 1] = { player = p, def = def }
        end
    end
    return holders
end

local function findPrimaryHolder()
    local game = getGame()
    if not game or type(game.GetNumPlayers) ~= "function" or type(game.GetPlayer) ~= "function" then
        return nil, nil
    end
    local count = game:GetNumPlayers()
    for i = 0, count - 1 do
        local p = game:GetPlayer(i)
        local okHas, def = hasThirtyPieces(p)
        if okHas then
            return p, def
        end
    end
    return nil, nil
end

local function getRelicData(player)
    if player ~= nil and SaveManagerRef ~= nil and type(SaveManagerRef.GetRelicData) == "function" then
        local data = SaveManagerRef.GetRelicData(player, ThirtyPieces.Key)
        if type(data) == "table" then
            return data
        end
    end
    return fallbackRelicData
end

local function getOrigPricesMap(player)
    local data = getRelicData(player)
    if type(data.origPrices) ~= "table" then
        data.origPrices = {}
    end
    return data.origPrices
end

local function getOverriddenAutoUpdateMap(player)
    local data = getRelicData(player)
    if type(data.overriddenAutoUpdate) ~= "table" then
        data.overriddenAutoUpdate = {}
    end
    return data.overriddenAutoUpdate
end

local function getPlayerCoins(player)
    if player == nil or type(player.GetNumCoins) ~= "function" then
        return 0
    end
    local ok, coins = pcall(player.GetNumCoins, player)
    if ok and isFinite(coins) then
        return math.max(0, math.floor(coins))
    end
    return 0
end

local function getPlayerRng(player, def)
    if player ~= nil then
        if def ~= nil and type(def.itemId) == "number" and def.itemId > 0 and type(player.GetCollectibleRNG) == "function" then
            local ok, rng = pcall(player.GetCollectibleRNG, player, def.itemId)
            if ok and rng ~= nil and type(rng.RandomFloat) == "function" then
                return rng
            end
        end
        if type(player.GetDropRNG) == "function" then
            local ok, rng = pcall(player.GetDropRNG, player)
            if ok and rng ~= nil and type(rng.RandomFloat) == "function" then
                return rng
            end
        end
    end
    if RNG ~= nil then
        local rng = RNG()
        rng:SetSeed(math.max(1, getFrameCount() + 3037), 35)
        return rng
    end
    return nil
end

local function nextFloat(rng)
    if rng ~= nil and type(rng.RandomFloat) == "function" then
        local ok, val = pcall(rng.RandomFloat, rng)
        if ok and isFinite(val) then
            return val
        end
    end
    return 0.5
end

local function nextInt(rng, max)
    if max <= 0 then
        return 0
    end
    if rng ~= nil and type(rng.RandomInt) == "function" then
        local ok, val = pcall(rng.RandomInt, rng, max)
        if ok and isFinite(val) then
            return math.floor(val) % max
        end
    end
    return 0
end

local function isDealRoom(room)
    if room == nil or RoomType == nil or type(room.GetType) ~= "function" then
        return false
    end
    local ok, roomType = pcall(room.GetType, room)
    if not ok then
        return false
    end
    return roomType == RoomType.ROOM_DEVIL or roomType == RoomType.ROOM_BLACK_MARKET
end

local function getPickupSeedKey(pickup)
    if pickup ~= nil then
        local okSeed, initSeed = pcall(function()
            return pickup.InitSeed
        end)
        if okSeed and type(initSeed) == "number" and initSeed ~= 0 then
            return tostring(initSeed)
        end
    end
    return getUtils().GetEntityKey(pickup)
end

local function resolveAttackerPlayer(source)
    if source == nil or source.Entity == nil then
        return nil
    end
    local srcEnt = source.Entity
    if type(srcEnt.ToPlayer) == "function" then
        local ok, p = pcall(srcEnt.ToPlayer, srcEnt)
        if ok and p ~= nil then
            return p
        end
    end
    local spawner = srcEnt.SpawnerEntity or srcEnt.Parent
    if spawner ~= nil and type(spawner.ToPlayer) == "function" then
        local ok, p = pcall(spawner.ToPlayer, spawner)
        if ok and p ~= nil then
            return p
        end
    end
    return nil
end

local function refreshPlayerDamage(player)
    if player == nil or CacheFlag == nil or CacheFlag.CACHE_DAMAGE == nil then
        return
    end
    if type(player.AddCacheFlags) == "function" and type(player.EvaluateItems) == "function" then
        player:AddCacheFlags(CacheFlag.CACHE_DAMAGE)
        player:EvaluateItems()
    end
end

local function resetRoomState()
    markedTraitors = {}
    killedTraitors = {}
end

local function clearFloorState()
    fallbackRelicData.floorRegicideStacks = 0
    fallbackRelicData.origPrices = {}
    fallbackRelicData.overriddenAutoUpdate = {}

    local game = getGame()
    if not game or type(game.GetNumPlayers) ~= "function" or type(game.GetPlayer) ~= "function" then
        return
    end
    local count = game:GetNumPlayers()
    for i = 0, count - 1 do
        local p = game:GetPlayer(i)
        if p ~= nil then
            local data = getRelicData(p)
            data.floorRegicideStacks = 0
            data.origPrices = {}
            data.overriddenAutoUpdate = {}
            if hasThirtyPieces(p) then
                refreshPlayerDamage(p)
            end
        end
    end
end

local function spawnSilverCoins(basePos, owner, isBoss, rng)
    if Isaac == nil or type(Isaac.Spawn) ~= "function" or PickupVariant == nil or CoinSubType == nil then
        return
    end
    local pickupType = (EntityType ~= nil and EntityType.ENTITY_PICKUP ~= nil) and EntityType.ENTITY_PICKUP or 5
    local subType = isBoss and CoinSubType.COIN_NICKEL or CoinSubType.COIN_PENNY
    local count = isBoss and TRAITOR_NICKEL_COUNT or TRAITOR_PENNY_COUNT
    local room = getRoom()
    local pos = basePos or (owner and owner.Position) or Vector(320, 280)

    for _ = 1, count do
        local spawnPos = pos
        if room ~= nil and type(room.FindFreePickupSpawnPosition) == "function" then
            local ok, freePos = pcall(room.FindFreePickupSpawnPosition, room, pos, 0, true)
            if ok and freePos ~= nil then
                spawnPos = freePos
            end
        end
        local angle = nextFloat(rng) * math.pi * 2
        local vel = Vector(math.cos(angle) * 2.0, math.sin(angle) * 2.0)
        pcall(Isaac.Spawn, pickupType, PickupVariant.PICKUP_COIN, subType, spawnPos, vel, owner)
    end
end

local function markRoomTraitors(room, holder, def)
    if room == nil or holder == nil or type(room.IsClear) ~= "function" then
        return
    end
    local okClear, isClear = pcall(room.IsClear, room)
    if not okClear or isClear == true then
        return
    end
    if Isaac == nil or type(Isaac.GetRoomEntities) ~= "function" then
        return
    end
    local okList, list = pcall(Isaac.GetRoomEntities)
    if not okList or type(list) ~= "table" then
        return
    end

    local utils = getUtils()
    local candidates = {}
    for i = 1, #list do
        local ent = list[i]
        if utils.IsHostileEnemy(ent) then
            candidates[#candidates + 1] = ent
        end
    end

    local total = #candidates
    if total == 0 then
        return
    end

    local targetCount
    if total <= 2 then
        targetCount = 1
    elseif total <= 5 then
        targetCount = 2
    else
        targetCount = 3
    end

    local rng = getPlayerRng(holder, def)
    for i = 1, targetCount do
        local pickIdx = i + nextInt(rng, total - i + 1)
        candidates[i], candidates[pickIdx] = candidates[pickIdx], candidates[i]
        local key = utils.GetEntityKey(candidates[i])
        markedTraitors[key] = true
    end
end

local function syncDealPedestal(pickup, holder, room)
    if not isEntityAlive(pickup) or not isDealRoom(room) or PickupVariant == nil then
        return
    end
    if pickup.Variant ~= PickupVariant.PICKUP_COLLECTIBLE or pickup.SubType == 0 then
        return
    end
    if PickupPrice ~= nil and pickup.Price == PickupPrice.PRICE_FREE then
        return
    end
    if pickup.Price == 0 then
        return
    end

    local seedKey = getPickupSeedKey(pickup)
    local origPrices = getOrigPricesMap(holder)
    local origPrice = origPrices[seedKey]

    if origPrice == nil then
        if ThirtyPieces.GetCoinPriceForHeartPrice(pickup.Price) == nil then
            return
        end
        origPrice = pickup.Price
        origPrices[seedKey] = origPrice
    end

    local coinPrice = ThirtyPieces.GetCoinPriceForHeartPrice(origPrice)
    if coinPrice == nil then
        return
    end

    local overridden = getOverriddenAutoUpdateMap(holder)
    if getPlayerCoins(holder) >= coinPrice then
        if pickup.Price ~= coinPrice then
            pickup.Price = coinPrice
        end
        if pickup.AutoUpdatePrice == true then
            overridden[seedKey] = true
            pickup.AutoUpdatePrice = false
        end
    else
        if pickup.Price ~= origPrice then
            pickup.Price = origPrice
        end
        if overridden[seedKey] then
            overridden[seedKey] = nil
            pickup.AutoUpdatePrice = true
        end
    end
end

local function syncRoomDealPedestals(holder, excludedPickup)
    local room = getRoom()
    if holder == nil or not isDealRoom(room) or Isaac == nil or type(Isaac.GetRoomEntities) ~= "function" then
        return
    end
    local okList, list = pcall(Isaac.GetRoomEntities)
    if not okList or type(list) ~= "table" then
        return
    end
    local snapshot = {}
    for i = 1, #list do
        snapshot[i] = list[i]
    end
    for i = 1, #snapshot do
        local ent = snapshot[i]
        if ent ~= excludedPickup then
            syncDealPedestal(ent, holder, room)
        end
    end
end

-- Pure testable helpers

function ThirtyPieces.GetCoinPriceForHeartPrice(origPrice)
    if type(origPrice) ~= "number" or PickupPrice == nil then
        return nil
    end
    for _, name in ipairs(ONE_HEART_PRICE_NAMES) do
        local val = PickupPrice[name]
        if val ~= nil and origPrice == val then
            return COIN_PRICE_ONE_HEART
        end
    end
    for _, name in ipairs(TWO_HEART_PRICE_NAMES) do
        local val = PickupPrice[name]
        if val ~= nil and origPrice == val then
            return COIN_PRICE_TWO_HEART
        end
    end
    return nil
end

function ThirtyPieces.GetCritStats(betrayalDeals)
    local deals = (isFinite(betrayalDeals) and betrayalDeals > 0) and math.floor(betrayalDeals) or 0
    local chance = math.min(MAX_CRIT_CHANCE, BASE_CRIT_CHANCE + deals * CRIT_CHANCE_PER_DEAL)
    local multiplier = math.min(MAX_CRIT_MULT, BASE_CRIT_MULT + deals * CRIT_MULT_PER_DEAL)
    return chance, multiplier
end

-- Callbacks

local function onEvaluateCache(_, player, cacheFlag)
    if CacheFlag == nil or cacheFlag ~= CacheFlag.CACHE_DAMAGE then
        return
    end
    if not hasThirtyPieces(player) then
        return
    end
    local data = getRelicData(player)
    local permDmg = isFinite(data.permRegicideDmg) and math.max(0, data.permRegicideDmg) or 0
    local floorStacks = isFinite(data.floorRegicideStacks) and math.max(0, math.floor(data.floorRegicideStacks)) or 0
    if permDmg == 0 and floorStacks == 0 then
        return
    end
    local baseDmg = isFinite(player.Damage) and player.Damage or 3.5
    player.Damage = (baseDmg + permDmg) * (1.0 + floorStacks * FLOOR_REGICIDE_MULT_STEP)
end

local function onPostNewRoom()
    resetRoomState()
    local holder, def = findPrimaryHolder()
    if holder == nil then
        return
    end
    local room = getRoom()
    markRoomTraitors(room, holder, def)
    if isDealRoom(room) then
        syncRoomDealPedestals(holder)
    end
end

local function onPostNewLevel()
    resetRoomState()
    clearFloorState()
end

local function onPostGameStarted(_, isContinued)
    resetRoomState()
    if isContinued ~= true then
        fallbackRelicData = {}
    end
end

local function onPostNpcRender(_, npc, renderOffset)
    if npc == nil or not isEntityAlive(npc) then
        return
    end
    if type(npc.IsDead) == "function" then
        local okDead, dead = pcall(npc.IsDead, npc)
        if okDead and dead == true then
            return
        end
    end
    local utils = getUtils()
    local key = utils.GetEntityKey(npc)
    if not markedTraitors[key] or killedTraitors[key] then
        return
    end
    local room = getRoom()
    if utils.IsWaterReflectPass(room) then
        return
    end
    if Isaac == nil or type(Isaac.RenderText) ~= "function" then
        return
    end
    local screenPos = utils.GetScreenRenderPos(room, npc.Position, renderOffset)
    if screenPos == nil then
        return
    end
    local width = (type(Isaac.GetTextWidth) == "function") and Isaac.GetTextWidth(TRAITOR_EMBLEM_TEXT) or (#TRAITOR_EMBLEM_TEXT * 6)
    local x = screenPos.X - width * 0.5
    local y = screenPos.Y - TRAITOR_EMBLEM_OFFSET_Y
    -- Subtle silver drop edge + crimson core mark
    Isaac.RenderText(TRAITOR_EMBLEM_TEXT, x + 1, y + 1, 0.82, 0.84, 0.90, 0.85)
    Isaac.RenderText(TRAITOR_EMBLEM_TEXT, x, y, 0.90, 0.20, 0.26, 0.95)
end

local function onPostNpcDeath(_, npc)
    if npc == nil then
        return
    end
    local key = getUtils().GetEntityKey(npc)
    if not markedTraitors[key] or killedTraitors[key] then
        return
    end
    killedTraitors[key] = true

    local holders = getAllHolders()
    if #holders == 0 then
        return
    end

    local isBoss = false
    if type(npc.IsBoss) == "function" then
        local okBoss, boss = pcall(npc.IsBoss, npc)
        isBoss = okBoss and boss == true
    end

    local primary = holders[1]
    spawnSilverCoins(npc.Position, primary.player, isBoss, getPlayerRng(primary.player, primary.def))

    for i = 1, #holders do
        local p = holders[i].player
        local data = getRelicData(p)
        local curFloor = isFinite(data.floorRegicideStacks) and math.max(0, math.floor(data.floorRegicideStacks)) or 0
        local curPerm = isFinite(data.permRegicideDmg) and math.max(0, data.permRegicideDmg) or 0
        data.floorRegicideStacks = curFloor + 1
        data.permRegicideDmg = curPerm + PERM_REGICIDE_DMG_STEP
        refreshPlayerDamage(p)
    end

    if SoundEffect ~= nil and SoundEffect.SOUND_PENNYPICKUP ~= nil then
        getUtils().PlaySound(SoundEffect.SOUND_PENNYPICKUP, 0.8, 0.9)
    end
end

local function snapshotDealPedestalFromPriceQuery(variant, subType, shopItemId, price, holder)
    if Isaac == nil or type(Isaac.GetRoomEntities) ~= "function" then
        return false
    end
    local okList, list = pcall(Isaac.GetRoomEntities)
    if not okList or type(list) ~= "table" then
        return false
    end
    local hasShopItemId = (type(shopItemId) == "number" and shopItemId >= 0)
    local origPrices = getOrigPricesMap(holder)

    local function matchesEntity(ent, requireShopId)
        if not isEntityAlive(ent) then
            return false
        end
        if ent.Variant ~= variant or ent.SubType ~= subType or ent.SubType == 0 then
            return false
        end
        if PickupPrice ~= nil and ent.Price == PickupPrice.PRICE_FREE then
            return false
        end
        if requireShopId and ent.ShopItemId ~= shopItemId then
            return false
        end
        return true
    end

    local function tryMatchPass(requireShopId, preferUnsnapshotted)
        for i = 1, #list do
            local ent = list[i]
            if matchesEntity(ent, requireShopId) then
                local seedKey = getPickupSeedKey(ent)
                local existing = origPrices[seedKey]
                if preferUnsnapshotted then
                    if existing == nil and (ent.Price == price or ent.Price == 0) then
                        origPrices[seedKey] = price
                        return true
                    end
                else
                    if existing == price then
                        return true
                    end
                end
            end
        end
        return false
    end

    if hasShopItemId then
        if tryMatchPass(true, true) or tryMatchPass(true, false) then
            return true
        end
        return false
    end

    return tryMatchPass(false, true) or tryMatchPass(false, false)
end

local function onGetShopItemPrice(_, variant, subType, shopItemId, price)
    if PickupVariant == nil or variant ~= PickupVariant.PICKUP_COLLECTIBLE then
        return nil
    end
    if not isDealRoom(getRoom()) then
        return nil
    end
    local coinPrice = ThirtyPieces.GetCoinPriceForHeartPrice(price)
    if coinPrice == nil then
        return nil
    end
    local holder = findPrimaryHolder()
    if holder == nil then
        return nil
    end
    -- Never rewrite price before origPrices[seedKey] holds the true negative heart price;
    -- if no matching live pedestal exists yet, return nil so vanilla sets it for MC_POST_PICKUP_INIT.
    if not snapshotDealPedestalFromPriceQuery(variant, subType, shopItemId, price, holder) then
        return nil
    end
    if getPlayerCoins(holder) >= coinPrice then
        return coinPrice
    end
    return nil
end

local function onPostPickupInit(_, pickup)
    local room = getRoom()
    if not isDealRoom(room) then
        return
    end
    local holder = findPrimaryHolder()
    if holder == nil then
        return
    end
    syncDealPedestal(pickup, holder, room)
end

local function onPostPickupUpdate(_, pickup)
    local room = getRoom()
    if not isDealRoom(room) then
        return
    end
    local holder = findPrimaryHolder()
    if holder == nil then
        return
    end
    syncDealPedestal(pickup, holder, room)
end

local function onPostPeffectUpdate(_, player)
    if not hasThirtyPieces(player) then
        return
    end
    if not isDealRoom(getRoom()) then
        return
    end
    syncRoomDealPedestals(player)
end

local function onPostPickupShopPurchase(_, pickup, player, moneySpent)
    if not isDealRoom(getRoom()) then
        return
    end
    if not hasThirtyPieces(player) then
        return
    end
    if PickupVariant == nil or pickup == nil or pickup.Variant ~= PickupVariant.PICKUP_COLLECTIBLE then
        return
    end
    if moneySpent == 0 or (PickupPrice ~= nil and moneySpent == PickupPrice.PRICE_FREE) then
        return
    end

    local data = getRelicData(player)
    local deals = isFinite(data.betrayalDeals) and math.max(0, math.floor(data.betrayalDeals)) or 0
    data.betrayalDeals = deals + 1

    local seedKey = getPickupSeedKey(pickup)
    if type(data.origPrices) == "table" then
        data.origPrices[seedKey] = nil
    end
    if type(data.overriddenAutoUpdate) == "table" then
        data.overriddenAutoUpdate[seedKey] = nil
    end

    syncRoomDealPedestals(player, pickup)
end

local function onEntityTakeDmg(_, entity, amount, _damageFlags, source, _countdown)
    if not isFinite(amount) or amount <= 0 then
        return nil
    end
    if not getUtils().IsHostileEnemy(entity) then
        return nil
    end
    local player = resolveAttackerPlayer(source)
    local okHas, def = hasThirtyPieces(player)
    if not okHas then
        return nil
    end

    local data = getRelicData(player)
    local critChance, critMult = ThirtyPieces.GetCritStats(data.betrayalDeals)
    if nextFloat(getPlayerRng(player, def)) >= critChance then
        return nil
    end

    return { Damage = amount * critMult }
end

local function onPostDevilCalculate(_, chance)
    local holders = getAllHolders()
    if #holders == 0 then
        return nil
    end
    local maxDeals = 0
    for i = 1, #holders do
        local data = getRelicData(holders[i].player)
        local deals = isFinite(data.betrayalDeals) and math.max(0, math.floor(data.betrayalDeals)) or 0
        if deals > maxDeals then
            maxDeals = deals
        end
    end
    if maxDeals <= 0 then
        return nil
    end
    local baseChance = isFinite(chance) and chance or 0
    local bonus = math.min(MAX_DEVIL_BONUS, maxDeals * DEVIL_BONUS_PER_DEAL)
    return math.min(1.0, baseChance + bonus)
end

local function unregisterCallbacks(mod)
    if not mod or type(mod.RemoveCallback) ~= "function" then
        return
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    mod:RemoveCallback(ModCallbacks.MC_POST_NEW_LEVEL, onPostNewLevel)
    mod:RemoveCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    mod:RemoveCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
    mod:RemoveCallback(ModCallbacks.MC_POST_NPC_RENDER, onPostNpcRender)
    mod:RemoveCallback(ModCallbacks.MC_POST_NPC_DEATH, onPostNpcDeath)
    mod:RemoveCallback(ModCallbacks.MC_POST_PICKUP_INIT, onPostPickupInit)
    mod:RemoveCallback(ModCallbacks.MC_POST_PICKUP_UPDATE, onPostPickupUpdate)
    mod:RemoveCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    mod:RemoveCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, onEntityTakeDmg)
    if hasCallback("MC_GET_SHOP_ITEM_PRICE") then
        mod:RemoveCallback(ModCallbacks.MC_GET_SHOP_ITEM_PRICE, onGetShopItemPrice)
    end
    if hasCallback("MC_POST_PICKUP_SHOP_PURCHASE") then
        mod:RemoveCallback(ModCallbacks.MC_POST_PICKUP_SHOP_PURCHASE, onPostPickupShopPurchase)
    end
    if hasCallback("MC_POST_DEVIL_CALCULATE") then
        mod:RemoveCallback(ModCallbacks.MC_POST_DEVIL_CALCULATE, onPostDevilCalculate)
    end
end

function ThirtyPieces.Init(mod, ctx)
    if modRef ~= nil then
        unregisterCallbacks(modRef)
    end

    modRef = mod
    CompatRef = ctx and ctx.Compat or nil
    RegistryRef = ctx and ctx.Registry or nil
    SaveManagerRef = ctx and ctx.SaveManager or nil
    UtilsRef = (ctx and ctx.Utils) or defaultUtils

    resetRoomState()
    fallbackRelicData = {}

    if not modRef or type(modRef.AddCallback) ~= "function" then
        return
    end

    modRef:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_LEVEL, onPostNewLevel)
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    if CacheFlag ~= nil and CacheFlag.CACHE_DAMAGE ~= nil then
        modRef:AddCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache, CacheFlag.CACHE_DAMAGE)
    end
    modRef:AddCallback(ModCallbacks.MC_POST_NPC_RENDER, onPostNpcRender)
    modRef:AddCallback(ModCallbacks.MC_POST_NPC_DEATH, onPostNpcDeath)
    if PickupVariant ~= nil and PickupVariant.PICKUP_COLLECTIBLE ~= nil then
        modRef:AddCallback(ModCallbacks.MC_POST_PICKUP_INIT, onPostPickupInit, PickupVariant.PICKUP_COLLECTIBLE)
    end
    modRef:AddCallback(ModCallbacks.MC_POST_PICKUP_UPDATE, onPostPickupUpdate)
    modRef:AddCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    modRef:AddCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, onEntityTakeDmg)
    if hasCallback("MC_GET_SHOP_ITEM_PRICE") then
        modRef:AddCallback(ModCallbacks.MC_GET_SHOP_ITEM_PRICE, onGetShopItemPrice)
    end
    if hasCallback("MC_POST_PICKUP_SHOP_PURCHASE") then
        modRef:AddCallback(ModCallbacks.MC_POST_PICKUP_SHOP_PURCHASE, onPostPickupShopPurchase)
    end
    if hasCallback("MC_POST_DEVIL_CALCULATE") then
        modRef:AddCallback(ModCallbacks.MC_POST_DEVIL_CALCULATE, onPostDevilCalculate)
    end
end

return ThirtyPieces
