-- #13 Keeper Q5 Relic: Midas Vault (贪婪金库)
-- Expands coin cap to 999 via innate COLLECTIBLE_DEEP_POCKETS (reconciled once
-- per session after Save & Continue without stacking). Every 10 coins held
-- boosts damage multiplier (+3%, max 3.0x) and flat TPS (+0.08, max +4.0).
-- Collecting coins at full coin-hearts loads Pure Gold Magazine (cap 60), turning
-- each triple-shot volley (1 ammo per frame) into piercing Midas coin rounds
-- (1.35x damage, rate-limited blue flies on hit, 2-4 coin burst on kill).

local defaultCompat = require("scripts.core.compat")
local defaultUtils = require("scripts.core.utils")

local MidasVault = {
    Key = "keeper",
}

local INNATE_GROUP_KEY = "apex_keeper"

local MAX_GOLD_MAG = 60
local DMG_PER_TEN_COINS = 0.03
local MAX_COIN_DMG_MULT = 3.0
local TPS_PER_TEN_COINS = 0.08
local MAX_COIN_FLAT_TPS = 4.0
local GOLD_ROUND_DMG_MULT = 1.35
local BLUE_FLY_COOLDOWN = 12
local GOLD_KILL_MARK_FRAMES = 30
local NICKEL_UPGRADE_CHANCE = 0.15

local modRef = nil
local CompatRef = defaultCompat
local RegistryRef = nil
local SaveManagerRef = nil
local UtilsRef = defaultUtils

local sessionDeepPocketsReconciled = {}
local appliedDeepPockets = {}
local lastCoinTier = {}
local volleyFrame = {}
local processedCoins = {}
local injuredCoinTouch = {}
local lastFlyFrame = {}
local goldMarkedKill = {}
local processedKills = {}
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

local function hasMidasVault(player)
    if player == nil or isPuppetPlayer(player) or isCoopGhost(player) then
        return false, nil
    end
    return getUtils().HasRelic(player, MidasVault.Key, RegistryRef)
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
        local loaded = SaveManagerRef.GetRelicData(player, MidasVault.Key)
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
    if not isFinite(data.goldMag) or data.goldMag < 0 then
        data.goldMag = 0
    else
        data.goldMag = math.min(MAX_GOLD_MAG, math.floor(data.goldMag))
    end
    if type(data.deepPocketsGranted) ~= "boolean" then
        data.deepPocketsGranted = false
    end
    return data
end

local function safeNumMethod(obj, methodName, defaultVal)
    if obj == nil or type(obj[methodName]) ~= "function" then
        return defaultVal
    end
    local ok, val = pcall(obj[methodName], obj)
    if ok and isFinite(val) then
        return val
    end
    return defaultVal
end

local function ensureDeepPockets(player)
    if not hasMidasVault(player) then
        return
    end
    local dpId = (CollectibleType ~= nil and CollectibleType.COLLECTIBLE_DEEP_POCKETS) or 416
    local entKey = getUtils().GetEntityKey(player)
    local rData = getOrInitRelicData(player)
    rData.deepPocketsGranted = true

    if sessionDeepPocketsReconciled[entKey] == true then
        return
    end
    sessionDeepPocketsReconciled[entKey] = true

    local compat = getCompat()
    local currentInnate = compat.GetInnateCollectibleCount(player, dpId, INNATE_GROUP_KEY)
    if currentInnate < 1 then
        compat.AddInnateCollectible(player, dpId, 1, INNATE_GROUP_KEY)
    end
    appliedDeepPockets[entKey] = true
end

local function isFullCoinHearts(player)
    if player == nil then
        return false
    end
    local effMax = safeNumMethod(player, "GetEffectiveMaxHearts", safeNumMethod(player, "GetMaxHearts", 0))
    if effMax <= 0 then
        return true
    end
    local hearts = safeNumMethod(player, "GetHearts", 0)
    return hearts >= effMax
end

local function isCollectibleGroundCoin(pickup)
    if pickup == nil or pickup.Variant ~= PickupVariant.PICKUP_COIN then
        return false
    end
    local okPrice, price = pcall(function() return pickup.Price end)
    if okPrice and isFinite(price) and price ~= 0 then
        return false
    end
    local okWait, waitVal = pcall(function() return pickup.Wait end)
    if okWait and isFinite(waitVal) and waitVal > 0 then
        return false
    end
    if CoinSubType ~= nil and CoinSubType.COIN_STICKYNICKEL ~= nil and pickup.SubType == CoinSubType.COIN_STICKYNICKEL then
        return false
    end
    return true
end

local function findHolderBySlotKey(slotKey)
    local game = getGame()
    if not game or type(game.GetNumPlayers) ~= "function" or type(game.GetPlayer) ~= "function" then
        return nil, nil
    end
    local count = game:GetNumPlayers()
    for i = 0, count - 1 do
        local p = game:GetPlayer(i)
        local hasRelic, def = hasMidasVault(p)
        if hasRelic and getSlotKey(p) == slotKey then
            return p, def
        end
    end
    return nil, nil
end

-- Pure testable helpers

function MidasVault.GetCoinDamageMult(coins)
    if not isFinite(coins) or coins <= 0 then
        return 1.0
    end
    local tiers = math.floor(coins / 10)
    return math.min(MAX_COIN_DMG_MULT, 1.0 + tiers * DMG_PER_TEN_COINS)
end

function MidasVault.GetCoinFlatTps(coins)
    if not isFinite(coins) or coins <= 0 then
        return 0.0
    end
    local tiers = math.floor(coins / 10)
    return math.min(MAX_COIN_FLAT_TPS, tiers * TPS_PER_TEN_COINS)
end

function MidasVault.GetAmmoForCoinSubType(subType)
    if type(subType) ~= "number" or subType <= 0 then
        return 0
    end
    if CoinSubType ~= nil then
        if subType == CoinSubType.COIN_PENNY then return 3 end
        if subType == CoinSubType.COIN_DOUBLEPACK then return 6 end
        if subType == CoinSubType.COIN_NICKEL then return 8 end
        if subType == CoinSubType.COIN_DIME then return 15 end
        if subType == CoinSubType.COIN_LUCKYPENNY then return 6 end
        if subType == CoinSubType.COIN_GOLDEN then return 10 end
        if subType == CoinSubType.COIN_STICKYNICKEL then return 8 end
    end
    return 3
end

-- Callbacks

local function onPostGameStarted(_, isContinued)
    sessionDeepPocketsReconciled = {}
    appliedDeepPockets = {}
    lastCoinTier = {}
    volleyFrame = {}
    processedCoins = {}
    injuredCoinTouch = {}
    lastFlyFrame = {}
    goldMarkedKill = {}
    processedKills = {}
    if isContinued ~= true then
        fallbackRelicData = {}
    end
end

local function onPostNewRoom()
    processedCoins = {}
    injuredCoinTouch = {}
    lastFlyFrame = {}
    goldMarkedKill = {}
    processedKills = {}
    volleyFrame = {}
end

local function onPostAddCollectible(_, collectibleId, _charge, _firstTime, _slot, _varData, player)
    if player == nil or isPuppetPlayer(player) then
        return
    end
    if RegistryRef == nil or type(RegistryRef.GetByKey) ~= "function" then
        return
    end
    local def = RegistryRef.GetByKey(MidasVault.Key)
    if def ~= nil and def.itemId == collectibleId then
        ensureDeepPockets(player)
    end
end

local function onPostPeffectUpdate(_, player)
    local entKey = getUtils().GetEntityKey(player)
    if not hasMidasVault(player) then
        -- Revoke innate Deep Pockets if player lost Midas Vault (e.g., Glowing Hourglass rewind).
        if appliedDeepPockets[entKey] == true then
            local dpId = (CollectibleType ~= nil and CollectibleType.COLLECTIBLE_DEEP_POCKETS) or 416
            getCompat().RemoveInnateCollectible(player, dpId, 1, INNATE_GROUP_KEY)
        end
        appliedDeepPockets[entKey] = nil
        sessionDeepPocketsReconciled[entKey] = nil
        lastCoinTier[entKey] = nil
        return
    end

    ensureDeepPockets(player)

    local coins = math.max(0, safeNumMethod(player, "GetNumCoins", 0))
    local tier = math.floor(coins / 10)
    if lastCoinTier[entKey] ~= tier then
        lastCoinTier[entKey] = tier
        if CacheFlag ~= nil and type(player.AddCacheFlags) == "function" and type(player.EvaluateItems) == "function" then
            player:AddCacheFlags(CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_FIREDELAY)
            player:EvaluateItems()
        end
    end
end

local function onEvaluateCache(_, player, cacheFlag)
    if CacheFlag == nil or not hasMidasVault(player) then
        return
    end
    local coins = math.max(0, safeNumMethod(player, "GetNumCoins", 0))
    if cacheFlag == CacheFlag.CACHE_DAMAGE then
        local mult = MidasVault.GetCoinDamageMult(coins)
        if mult > 1.0 then
            player.Damage = math.max(0, (isFinite(player.Damage) and player.Damage or 3.5)) * mult
        end
    elseif cacheFlag == CacheFlag.CACHE_FIREDELAY then
        local flatTps = MidasVault.GetCoinFlatTps(coins)
        if flatTps > 0 then
            getUtils().AddFlatTears(player, flatTps)
        end
    end
end

local function tryLoadGoldMagFromCoin(pickup, collider, isPost)
    if not isCollectibleGroundCoin(pickup) then
        return nil
    end
    local player = (collider ~= nil and type(collider.ToPlayer) == "function") and collider:ToPlayer() or nil
    if not hasMidasVault(player) then
        return nil
    end
    local coinKey = getUtils().GetEntityKey(pickup)
    if processedCoins[coinKey] then
        return nil
    end
    if isPost and injuredCoinTouch[coinKey] then
        return nil
    end
    if not isFullCoinHearts(player) then
        if not isPost then
            injuredCoinTouch[coinKey] = true
        end
        return nil
    end
    local ammo = MidasVault.GetAmmoForCoinSubType(pickup.SubType)
    if ammo > 0 then
        processedCoins[coinKey] = true
        local rData = getOrInitRelicData(player)
        rData.goldMag = math.min(MAX_GOLD_MAG, rData.goldMag + ammo)
    end
    return nil
end

local function onPreCoinCollision(_, pickup, collider)
    return tryLoadGoldMagFromCoin(pickup, collider, false)
end

local function onPostCoinCollision(_, pickup, collider)
    return tryLoadGoldMagFromCoin(pickup, collider, true)
end

local function onPostFireTear(_, tear)
    if tear == nil then
        return
    end
    local utils = getUtils()
    local owner = utils.ResolveOwnerPlayer(tear.SpawnerEntity)
    if not hasMidasVault(owner) then
        return
    end

    local entKey = utils.GetEntityKey(owner)
    local now = getFrameCount()
    local rData = getOrInitRelicData(owner)

    if volleyFrame[entKey] ~= now then
        if rData.goldMag <= 0 then
            return
        end
        rData.goldMag = rData.goldMag - 1
        volleyFrame[entKey] = now
    end

    local coinVariant = (TearVariant ~= nil and TearVariant.COIN) or 20
    if type(tear.ChangeVariant) == "function" then
        pcall(tear.ChangeVariant, tear, coinVariant)
    else
        tear.Variant = coinVariant
    end
    if Color ~= nil then
        pcall(function()
            tear.Color = Color(1.0, 0.88, 0.25, 1.0, 0.15, 0.1, 0)
        end)
    end
    if TearFlags ~= nil then
        if TearFlags.TEAR_PIERCING ~= nil then
            utils.AddTearFlag(tear, TearFlags.TEAR_PIERCING)
        end
        if TearFlags.TEAR_MIDAS ~= nil then
            utils.AddTearFlag(tear, TearFlags.TEAR_MIDAS)
        end
    end
    if isFinite(tear.CollisionDamage) then
        tear.CollisionDamage = tear.CollisionDamage * GOLD_ROUND_DMG_MULT
    end
    if type(tear.GetData) == "function" then
        local okData, tData = pcall(tear.GetData, tear)
        if okData and type(tData) == "table" then
            tData.ApexGoldRound = true
        end
    end
end

local function onEntityTakeDmg(_, entity, _amount, _flags, source)
    local utils = getUtils()
    if not utils.IsHostileEnemy(entity) or source == nil or source.Entity == nil then
        return nil
    end
    local srcEnt = source.Entity
    local isGoldRound = false
    if type(srcEnt.GetData) == "function" then
        local okData, tData = pcall(srcEnt.GetData, srcEnt)
        if okData and type(tData) == "table" and tData.ApexGoldRound == true then
            isGoldRound = true
        end
    end
    if not isGoldRound then
        return nil
    end
    local owner = utils.ResolveOwnerPlayer(srcEnt)
    if not hasMidasVault(owner) then
        return nil
    end

    local now = getFrameCount()
    local enemyKey = utils.GetEntityKey(entity)
    goldMarkedKill[enemyKey] = {
        expireFrame = now + GOLD_KILL_MARK_FRAMES,
        slotKey = getSlotKey(owner),
    }

    if now >= (lastFlyFrame[enemyKey] or -999) + BLUE_FLY_COOLDOWN then
        lastFlyFrame[enemyKey] = now
        if type(owner.AddBlueFlies) == "function" then
            pcall(owner.AddBlueFlies, owner, 1, entity.Position, nil)
        end
    end
    return nil
end

local function onPostNpcDeath(_, npc)
    if npc == nil then
        return
    end
    if EntityFlag ~= nil and EntityFlag.FLAG_FRIENDLY ~= nil and type(npc.HasEntityFlags) == "function" then
        local okFriendly, friendly = pcall(npc.HasEntityFlags, npc, EntityFlag.FLAG_FRIENDLY)
        if okFriendly and friendly == true then
            return
        end
    end
    local utils = getUtils()
    local enemyKey = utils.GetEntityKey(npc)
    if processedKills[enemyKey] then
        return
    end
    local mark = goldMarkedKill[enemyKey]
    goldMarkedKill[enemyKey] = nil
    if type(mark) ~= "table" then
        return
    end
    processedKills[enemyKey] = true

    local now = getFrameCount()
    if now > (mark.expireFrame or -1) then
        return
    end
    local owner, def = findHolderBySlotKey(mark.slotKey)
    if owner == nil or def == nil then
        return
    end

    local rng = (type(owner.GetCollectibleRNG) == "function") and owner:GetCollectibleRNG(def.itemId) or nil
    if rng == nil then
        rng = RNG()
        rng:SetSeed((npc.InitSeed or now + 1) & 0x7FFFFFFF, 35)
    end
    local burstCount = rng:RandomInt(3) + 2 -- 2..4 coins
    local pennySub = (CoinSubType ~= nil and CoinSubType.COIN_PENNY) or 1
    local nickelSub = (CoinSubType ~= nil and CoinSubType.COIN_NICKEL) or 2
    local baseAngle = rng:RandomFloat() * 360.0
    local pos = npc.Position or Vector(320, 280)

    for i = 1, burstCount do
        local sub = (rng:RandomFloat() < NICKEL_UPGRADE_CHANCE) and nickelSub or pennySub
        local angle = baseAngle + (360.0 / burstCount) * (i - 1)
        local vel = (Vector ~= nil and type(Vector.FromAngle) == "function")
            and (Vector.FromAngle(angle) * 3.5)
            or Vector(3.0, 0)
        Isaac.Spawn(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COIN, sub, pos, vel, owner)
    end

    if SoundEffect ~= nil and SoundEffect.SOUND_PENNYPICKUP ~= nil then
        utils.PlaySound(SoundEffect.SOUND_PENNYPICKUP, 0.85, 1.0)
    end
end

local function unregisterCallbacks(mod)
    if not mod or type(mod.RemoveCallback) ~= "function" then
        return
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    mod:RemoveCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    if hasCallback("MC_POST_ADD_COLLECTIBLE") then
        mod:RemoveCallback(ModCallbacks.MC_POST_ADD_COLLECTIBLE, onPostAddCollectible)
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    mod:RemoveCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
    mod:RemoveCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, onPreCoinCollision)
    if hasCallback("MC_POST_PICKUP_COLLISION") then
        mod:RemoveCallback(ModCallbacks.MC_POST_PICKUP_COLLISION, onPostCoinCollision)
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_FIRE_TEAR, onPostFireTear)
    if hasCallback("MC_POST_ENTITY_TAKE_DMG") then
        mod:RemoveCallback(ModCallbacks.MC_POST_ENTITY_TAKE_DMG, onEntityTakeDmg)
    else
        mod:RemoveCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, onEntityTakeDmg)
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_NPC_DEATH, onPostNpcDeath)
end

function MidasVault.Init(mod, ctx)
    if modRef ~= nil then
        unregisterCallbacks(modRef)
    end

    modRef = mod
    CompatRef = (ctx and ctx.Compat) or defaultCompat
    RegistryRef = ctx and ctx.Registry or nil
    SaveManagerRef = ctx and ctx.SaveManager or nil
    UtilsRef = (ctx and ctx.Utils) or defaultUtils

    sessionDeepPocketsReconciled = {}
    appliedDeepPockets = {}
    lastCoinTier = {}
    volleyFrame = {}
    processedCoins = {}
    injuredCoinTouch = {}
    lastFlyFrame = {}
    goldMarkedKill = {}
    processedKills = {}
    fallbackRelicData = {}

    if not modRef or type(modRef.AddCallback) ~= "function" then
        return
    end

    modRef:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    if hasCallback("MC_POST_ADD_COLLECTIBLE") then
        modRef:AddCallback(ModCallbacks.MC_POST_ADD_COLLECTIBLE, onPostAddCollectible)
    end
    modRef:AddCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    modRef:AddCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
    modRef:AddCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, onPreCoinCollision, PickupVariant.PICKUP_COIN)
    if hasCallback("MC_POST_PICKUP_COLLISION") then
        modRef:AddCallback(ModCallbacks.MC_POST_PICKUP_COLLISION, onPostCoinCollision, PickupVariant.PICKUP_COIN)
    end
    modRef:AddCallback(ModCallbacks.MC_POST_FIRE_TEAR, onPostFireTear)
    if hasCallback("MC_POST_ENTITY_TAKE_DMG") then
        modRef:AddCallback(ModCallbacks.MC_POST_ENTITY_TAKE_DMG, onEntityTakeDmg)
    else
        modRef:AddCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, onEntityTakeDmg)
    end
    modRef:AddCallback(ModCallbacks.MC_POST_NPC_DEATH, onPostNpcDeath)
end

return MidasVault
