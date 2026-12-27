-- #3 Cain Q5 Relic: Loaded Signet (千王指环)
-- Grants luck scaling and doubled luck-proc bonus rolls, turns negative pills,
-- negative-prone cards, slot payouts, chests, and nearby troll bombs into
-- positive jackpots, and empowers tears into Golden Signet coin tears carrying
-- every owned luck-proc flag simultaneously with capped enemy coin drops.

local defaultUtils = require("scripts.core.utils")

local LoadedSignet = {
    Key = "cain",
}

local MAX_GOLDEN_DROPS_PER_ENEMY = 2
local CHEST_TROLL_RADIUS = 120.0
local CHEST_WINDOW_FRAMES = 5
local GOLDEN_DAMAGE_MULT = 2.5
local GOLDEN_SCALE_MULT = 1.25
local GOLDEN_CHANCE_MIN = 0.10
local GOLDEN_CHANCE_MAX = 0.65
local GOLDEN_CHANCE_PER_LUCK = 0.04
local GOLDEN_DROP_MIN = 0.15
local GOLDEN_DROP_MAX = 0.45
local GOLDEN_DROP_PER_LUCK = 0.02

local NEGATIVE_PILL_NAMES = {
    { neg = "PILLEFFECT_HEALTH_DOWN", pos = "PILLEFFECT_HEALTH_UP" },
    { neg = "PILLEFFECT_RANGE_DOWN", pos = "PILLEFFECT_RANGE_UP" },
    { neg = "PILLEFFECT_SPEED_DOWN", pos = "PILLEFFECT_SPEED_UP" },
    { neg = "PILLEFFECT_TEARS_DOWN", pos = "PILLEFFECT_TEARS_UP" },
    { neg = "PILLEFFECT_LUCK_DOWN", pos = "PILLEFFECT_LUCK_UP" },
    { neg = "PILLEFFECT_BAD_TRIP", pos = "PILLEFFECT_FULL_HEALTH" },
    { neg = "PILLEFFECT_AMNESIA", pos = "PILLEFFECT_SEE_FOREVER" },
    { neg = "PILLEFFECT_PARALYSIS", pos = "PILLEFFECT_BALLS_OF_STEEL" },
    { neg = "PILLEFFECT_ADDICTED", pos = "PILLEFFECT_PERCS" },
    { neg = "PILLEFFECT_WIZARD", pos = "PILLEFFECT_POWER" },
    { neg = "PILLEFFECT_QUESTIONMARK", pos = "PILLEFFECT_48HOUR_ENERGY" },
    { neg = "PILLEFFECT_BAD_GAS", pos = "PILLEFFECT_PHEROMONES" },
}

local NEGATIVE_CARD_NAMES = {
    "CARD_TOWER",
    "CARD_HIGH_PRIESTESS",
    "CARD_REVERSE_WHEEL_OF_FORTUNE",
}

local BOOSTED_CARD_NAMES = {
    "CARD_WHEEL_OF_FORTUNE",
    "CARD_JUSTICE",
    "CARD_HERMIT",
    "CARD_TEMPERANCE",
    "CARD_JUDGEMENT",
    "CARD_QUEEN_OF_HEARTS",
    "CARD_CHAOS",
    "CARD_DICE_SHARD",
    "CARD_MAGICIAN",
    "CARD_FOOL",
    "CARD_SUN",
}

local CHEST_VARIANT_NAMES = {
    "PICKUP_CHEST",
    "PICKUP_LOCKEDCHEST",
    "PICKUP_REDCHEST",
    "PICKUP_SPIKEDCHEST",
    "PICKUP_MIMICCHEST",
    "PICKUP_OLDCHEST",
    "PICKUP_WOODENCHEST",
}

-- Base chance and per-luck slope are doubled when rolling bonus procs on normal tears.
local LUCK_PROC_ITEMS = {
    { itemKey = "COLLECTIBLE_TOUGH_LOVE", base = 0.10, perLuck = 0.05, damageMult = 2.0 },
    { itemKey = "COLLECTIBLE_SPIDER_BITE", flagKey = "TEAR_SLOW", base = 0.10, perLuck = 0.05 },
    { itemKey = "COLLECTIBLE_COMMON_COLD", flagKey = "TEAR_POISON", base = 0.10, perLuck = 0.04 },
    { itemKey = "COLLECTIBLE_MOMS_CONTACTS", flagKey = "TEAR_FREEZE", base = 0.10, perLuck = 0.05 },
    { itemKey = "COLLECTIBLE_FIRE_MIND", flagKey = "TEAR_BURN", base = 0.10, perLuck = 0.03 },
    { itemKey = "COLLECTIBLE_IRON_BAR", flagKey = "TEAR_CONFUSION", base = 0.10, perLuck = 0.03 },
    { itemKey = "COLLECTIBLE_MOMS_PERFUME", flagKey = "TEAR_FEAR", base = 0.15, perLuck = 0.04 },
    { itemKey = "COLLECTIBLE_MOMS_EYESHADOW", flagKey = "TEAR_CHARM", base = 0.10, perLuck = 0.03 },
    { itemKey = "COLLECTIBLE_DARK_MATTER", flagKey = "TEAR_FEAR", base = 0.10, perLuck = 0.04 },
    { itemKey = "COLLECTIBLE_EXPLOSIVO", flagKey = "TEAR_EXPLOSIVE", base = 0.08, perLuck = 0.025 },
    { itemKey = "COLLECTIBLE_HEAD_OF_THE_KEEPER", flagKey = "TEAR_GREED_COIN", base = 0.08, perLuck = 0.02 },
    { itemKey = "COLLECTIBLE_GHOST_PEPPER", flagKey = "TEAR_BURN", base = 0.08, perLuck = 0.04 },
    { itemKey = "COLLECTIBLE_HOLY_LIGHT", flagKey = "TEAR_LIGHT_FROM_HEAVEN", base = 0.10, perLuck = 0.05 },
    { itemKey = "COLLECTIBLE_APPLE", base = 0.067, perLuck = 0.04, damageMult = 1.5 },
    { itemKey = "COLLECTIBLE_OCULAR_RIFT", flagKey = "TEAR_RIFT", base = 0.05, perLuck = 0.025 },
    { itemKey = "COLLECTIBLE_KNOCKOUT_DROPS", flagKey = "TEAR_KNOCKBACK", fallbackFlagKey = "TEAR_CONFUSION", base = 0.10, perLuck = 0.05 },
}

local modRef = nil
local CompatRef = nil
local RegistryRef = nil
local SaveManagerRef = nil
local UtilsRef = defaultUtils

local negativeCardSet = {}
local boostedCardSet = {}
local chestVariantSet = {}

local slotAnimState = {}
local openedChests = {}
local deathSlots = {}
local chestOpenWindows = {}
local enemyGoldenDrops = {}

local inPillRewrite = false
local inCardRewrite = false
local inGoldenDrop = false

local function isFinite(n)
    return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

local function clamp(val, minVal, maxVal)
    if val < minVal then
        return minVal
    elseif val > maxVal then
        return maxVal
    end
    return val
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

local function getUtils()
    return UtilsRef or defaultUtils
end

local function hasCallback(name)
    if CompatRef ~= nil and type(CompatRef.HasCallback) == "function" then
        return CompatRef.HasCallback(name)
    end
    return type(name) == "string" and ModCallbacks ~= nil and ModCallbacks[name] ~= nil
end

local function resolveCollectibleId(key)
    if CollectibleType == nil or type(key) ~= "string" then
        return nil
    end
    local id = CollectibleType[key]
    if type(id) == "number" and id > 0 then
        return id
    end
    return nil
end

local function resolveTearFlag(flagKey, fallbackFlagKey)
    if TearFlags == nil then
        return nil
    end
    if type(flagKey) == "string" and TearFlags[flagKey] ~= nil then
        return TearFlags[flagKey]
    end
    if type(fallbackFlagKey) == "string" and TearFlags[fallbackFlagKey] ~= nil then
        return TearFlags[fallbackFlagKey]
    end
    return nil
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

local function hasSignet(player)
    if player == nil or isPuppetPlayer(player) or not isPlayerAlive(player) then
        return false, nil
    end
    return getUtils().HasRelic(player, LoadedSignet.Key, RegistryRef)
end

local function findPrimarySignetHolder()
    local game = getGame()
    if not game or type(game.GetNumPlayers) ~= "function" or type(game.GetPlayer) ~= "function" then
        return nil, nil
    end
    local count = game:GetNumPlayers()
    for i = 0, count - 1 do
        local p = game:GetPlayer(i)
        local okHas, def = hasSignet(p)
        if okHas then
            return p, def
        end
    end
    return nil, nil
end

local function getPlayerLuck(player)
    if player == nil then
        return 0
    end
    local ok, luck = pcall(function()
        return player.Luck
    end)
    if ok and isFinite(luck) then
        return luck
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
        rng:SetSeed(math.max(1, getFrameCount() + 1337), 35)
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

local function getGoldenDropChance(luck)
    local l = isFinite(luck) and math.max(0, luck) or 0
    return clamp(GOLDEN_DROP_MIN + l * GOLDEN_DROP_PER_LUCK, GOLDEN_DROP_MIN, GOLDEN_DROP_MAX)
end

local function getDoubledProcChance(entry, luck)
    local l = isFinite(luck) and math.max(0, luck) or 0
    return clamp(2.0 * (entry.base + l * entry.perLuck), 0.0, 1.0)
end

local function addTearFlag(tear, flag)
    if tear == nil or flag == nil then
        return
    end
    if type(tear.AddTearFlags) == "function" then
        local ok = pcall(tear.AddTearFlags, tear, flag)
        if ok then
            return
        end
    end
    pcall(function()
        if tear.TearFlags ~= nil then
            tear.TearFlags = tear.TearFlags | flag
        end
    end)
end

local function pickBonusCoinSubType(luck, rng)
    local l = isFinite(luck) and math.max(0, luck) or 0
    local roll = nextFloat(rng)
    if CoinSubType == nil then
        return 1
    end
    if l >= 6 and CoinSubType.COIN_GOLDEN ~= nil and roll < 0.12 then
        return CoinSubType.COIN_GOLDEN
    end
    if l >= 4 and CoinSubType.COIN_DIME ~= nil and roll < 0.30 then
        return CoinSubType.COIN_DIME
    end
    if l >= 2 and CoinSubType.COIN_LUCKYPENNY ~= nil and roll < 0.42 then
        return CoinSubType.COIN_LUCKYPENNY
    end
    if CoinSubType.COIN_NICKEL ~= nil and roll < clamp(0.15 + l * 0.04, 0.15, 0.60) then
        return CoinSubType.COIN_NICKEL
    end
    return CoinSubType.COIN_PENNY or 1
end

local function resolveSpawnPos(basePos, owner)
    local pos = basePos
    if pos == nil and owner ~= nil then
        pos = owner.Position
    end
    if pos == nil then
        pos = Vector(320, 280)
    end
    local game = getGame()
    local room = (game and type(game.GetRoom) == "function") and game:GetRoom() or nil
    if room ~= nil and type(room.FindFreePickupSpawnPosition) == "function" then
        local ok, freePos = pcall(room.FindFreePickupSpawnPosition, room, pos, 0, true)
        if ok and freePos ~= nil then
            return freePos
        end
    end
    return pos
end

local function spawnPickup(variant, subType, basePos, owner, rng, strict)
    if Isaac == nil or type(Isaac.Spawn) ~= "function" then
        return nil
    end
    local pickupType = (EntityType ~= nil and EntityType.ENTITY_PICKUP ~= nil) and EntityType.ENTITY_PICKUP or 5
    local spawnPos = resolveSpawnPos(basePos, owner)
    local angle = nextFloat(rng) * math.pi * 2
    local vel = Vector(math.cos(angle) * 2.2, math.sin(angle) * 2.2)
    local ok, ent = pcall(Isaac.Spawn, pickupType, variant, subType, spawnPos, vel, owner)
    if ok then
        return ent
    end
    if strict then
        error(ent)
    end
    return nil
end

local function spawnBonusPickup(basePos, owner, luck, rng, forceCoin)
    if PickupVariant == nil then
        return nil
    end
    if forceCoin then
        return spawnPickup(PickupVariant.PICKUP_COIN, pickBonusCoinSubType(luck, rng), basePos, owner, rng)
    end
    local roll = nextFloat(rng)
    if roll < 0.60 then
        return spawnPickup(PickupVariant.PICKUP_COIN, pickBonusCoinSubType(luck, rng), basePos, owner, rng)
    elseif roll < 0.78 then
        local sub = (KeySubType ~= nil and KeySubType.KEY_NORMAL) or 1
        return spawnPickup(PickupVariant.PICKUP_KEY, sub, basePos, owner, rng)
    elseif roll < 0.90 then
        local sub = (BombSubType ~= nil and BombSubType.BOMB_NORMAL) or 1
        return spawnPickup(PickupVariant.PICKUP_BOMB, sub, basePos, owner, rng)
    else
        local sub = (HeartSubType ~= nil and HeartSubType.HEART_FULL) or 1
        return spawnPickup(PickupVariant.PICKUP_HEART, sub, basePos, owner, rng)
    end
end

local function spawnJackpotLoot(basePos, owner, luck, rng, baseCount, allowExtra)
    local count = math.max(1, baseCount or 1)
    if allowExtra then
        local extraChance = clamp(math.max(0, luck) * 0.08, 0.0, 0.75)
        if nextFloat(rng) < extraChance then
            count = count + 1
        end
    end
    for _ = 1, count do
        spawnBonusPickup(basePos, owner, luck, rng, true)
    end
end

local function getEntityPosition(entity)
    if entity == nil then
        return nil
    end
    local ok, pos = pcall(function()
        return entity.Position
    end)
    if ok and pos ~= nil and type(pos.Distance) == "function" then
        return pos
    end
    return nil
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

local function getTrollBombCoinSubType(entity)
    if entity == nil or BombSubType == nil or CoinSubType == nil then
        return nil
    end
    local pickupType = EntityType ~= nil and EntityType.ENTITY_PICKUP or nil
    local bombDropType = EntityType ~= nil and EntityType.ENTITY_BOMBDROP or nil
    local bombPickupVar = PickupVariant ~= nil and PickupVariant.PICKUP_BOMB or nil

    if pickupType ~= nil and bombPickupVar ~= nil
        and entity.Type == pickupType and entity.Variant == bombPickupVar then
        if entity.SubType == BombSubType.BOMB_TROLL then
            return CoinSubType.COIN_PENNY
        elseif entity.SubType == BombSubType.BOMB_SUPERTROLL then
            return CoinSubType.COIN_NICKEL
        end
    elseif bombDropType ~= nil and entity.Type == bombDropType then
        local trollVar = (BombVariant ~= nil and BombVariant.BOMB_TROLL ~= nil)
            and BombVariant.BOMB_TROLL
            or BombSubType.BOMB_TROLL
        local superTrollVar = (BombVariant ~= nil and BombVariant.BOMB_SUPERTROLL ~= nil)
            and BombVariant.BOMB_SUPERTROLL
            or BombSubType.BOMB_SUPERTROLL
        if entity.Variant == trollVar then
            return CoinSubType.COIN_PENNY
        elseif entity.Variant == superTrollVar then
            return CoinSubType.COIN_NICKEL
        end
    end
    return nil
end

local function neutralizeTrollBomb(entity, owner, rng)
    if not isEntityAlive(entity) then
        return false
    end
    local coinSubType = getTrollBombCoinSubType(entity)
    if coinSubType == nil then
        return false
    end
    local pickupType = EntityType ~= nil and EntityType.ENTITY_PICKUP or 5
    local coinVar = PickupVariant ~= nil and PickupVariant.PICKUP_COIN or 20

    if entity.Type == pickupType and type(entity.Morph) == "function" then
        local ok, morphed = pcall(entity.Morph, entity, pickupType, coinVar, coinSubType, false, true, true)
        if ok and morphed ~= false then
            return true
        end
    end

    local pos = getEntityPosition(entity) or (owner and owner.Position)
    if type(entity.Remove) == "function" then
        pcall(entity.Remove, entity)
    end
    spawnPickup(coinVar, coinSubType, pos, owner, rng)
    return true
end

local function neutralizeNearbyTrollBombs(center, owner, rng)
    if center == nil or Isaac == nil or type(Isaac.GetRoomEntities) ~= "function" then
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
        if isEntityAlive(ent) then
            local pos = getEntityPosition(ent)
            if pos ~= nil and pos:Distance(center) <= CHEST_TROLL_RADIUS then
                neutralizeTrollBomb(ent, owner, rng)
            end
        end
    end
end

local function tryNeutralizeInOpenWindow(entity)
    if #chestOpenWindows == 0 or not isEntityAlive(entity) then
        return
    end
    local coinSubType = getTrollBombCoinSubType(entity)
    if coinSubType == nil then
        return
    end
    local pos = getEntityPosition(entity)
    if pos == nil then
        return
    end
    local now = getFrameCount()
    for i = #chestOpenWindows, 1, -1 do
        local win = chestOpenWindows[i]
        if now > win.expireFrame then
            table.remove(chestOpenWindows, i)
        elseif pos:Distance(win.center) <= CHEST_TROLL_RADIUS then
            local holder, def = findPrimarySignetHolder()
            if holder ~= nil then
                neutralizeTrollBomb(entity, holder, getPlayerRng(holder, def))
            end
            return
        end
    end
end

local function refreshLookupTables()
    negativeCardSet = {}
    boostedCardSet = {}
    chestVariantSet = {}

    if Card ~= nil then
        for _, name in ipairs(NEGATIVE_CARD_NAMES) do
            if Card[name] ~= nil then
                negativeCardSet[Card[name]] = true
            end
        end
        for _, name in ipairs(BOOSTED_CARD_NAMES) do
            if Card[name] ~= nil then
                boostedCardSet[Card[name]] = true
            end
        end
    end

    if PickupVariant ~= nil then
        for _, name in ipairs(CHEST_VARIANT_NAMES) do
            if PickupVariant[name] ~= nil then
                chestVariantSet[PickupVariant[name]] = true
            end
        end
    end
end

local function resetRoomState()
    slotAnimState = {}
    chestOpenWindows = {}
    enemyGoldenDrops = {}
    inPillRewrite = false
    inCardRewrite = false
    inGoldenDrop = false
end

local function clearFloorLatches()
    openedChests = {}
    deathSlots = {}
    if SaveManagerRef == nil or type(SaveManagerRef.GetRelicData) ~= "function" then
        return
    end
    local game = getGame()
    if not game or type(game.GetNumPlayers) ~= "function" or type(game.GetPlayer) ~= "function" then
        return
    end
    local count = game:GetNumPlayers()
    for i = 0, count - 1 do
        local p = game:GetPlayer(i)
        if p ~= nil then
            local data = SaveManagerRef.GetRelicData(p, LoadedSignet.Key)
            if type(data) == "table" then
                data.openedChests = {}
                data.deathSlots = {}
            end
        end
    end
end

local function getOpenedChestsMap(holder)
    if holder ~= nil and SaveManagerRef ~= nil and type(SaveManagerRef.GetRelicData) == "function" then
        local data = SaveManagerRef.GetRelicData(holder, LoadedSignet.Key)
        if type(data) == "table" then
            if type(data.openedChests) ~= "table" then
                data.openedChests = {}
            end
            return data.openedChests
        end
    end
    return openedChests
end

local function getDeathSlotsMap(holder)
    if holder ~= nil and SaveManagerRef ~= nil and type(SaveManagerRef.GetRelicData) == "function" then
        local data = SaveManagerRef.GetRelicData(holder, LoadedSignet.Key)
        if type(data) == "table" then
            if type(data.deathSlots) ~= "table" then
                data.deathSlots = {}
            end
            return data.deathSlots
        end
    end
    return deathSlots
end

local function getChestSeedKey(pickup)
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

local function resolvePlayerFromTear(tear)
    if tear == nil then
        return nil
    end
    local spawner = tear.SpawnerEntity or tear.Parent
    if spawner ~= nil and type(spawner.ToPlayer) == "function" then
        local ok, player = pcall(spawner.ToPlayer, spawner)
        if ok and player ~= nil then
            return player
        end
    end
    return nil
end

local function applyAllOwnedProcFlags(tear, player)
    if tear == nil or player == nil or type(player.HasCollectible) ~= "function" then
        return
    end
    for _, entry in ipairs(LUCK_PROC_ITEMS) do
        local itemId = resolveCollectibleId(entry.itemKey)
        local flag = resolveTearFlag(entry.flagKey, entry.fallbackFlagKey)
        if itemId ~= nil and flag ~= nil then
            local okHas, has = pcall(player.HasCollectible, player, itemId)
            if okHas and has == true then
                addTearFlag(tear, flag)
            end
        end
    end
end

-- Pure testable helpers

function LoadedSignet.GetGoldenChance(luck)
    local l = isFinite(luck) and math.max(0, luck) or 0
    return clamp(GOLDEN_CHANCE_MIN + l * GOLDEN_CHANCE_PER_LUCK, GOLDEN_CHANCE_MIN, GOLDEN_CHANCE_MAX)
end

function LoadedSignet.MapNegativePill(pillEffect)
    if PillEffect == nil or type(pillEffect) ~= "number" then
        return nil
    end
    for _, pair in ipairs(NEGATIVE_PILL_NAMES) do
        local negId = PillEffect[pair.neg]
        if negId ~= nil and pillEffect == negId then
            return PillEffect[pair.pos]
        end
    end
    return nil
end

function LoadedSignet.GetOwnedProcFlags(player)
    local base = (TearFlags ~= nil and TearFlags.TEAR_NORMAL ~= nil) and TearFlags.TEAR_NORMAL or 0
    if player == nil or type(player.HasCollectible) ~= "function" then
        return base
    end
    local flags = base
    for _, entry in ipairs(LUCK_PROC_ITEMS) do
        local itemId = resolveCollectibleId(entry.itemKey)
        local flag = resolveTearFlag(entry.flagKey, entry.fallbackFlagKey)
        if itemId ~= nil and flag ~= nil then
            local okHas, has = pcall(player.HasCollectible, player, itemId)
            if okHas and has == true then
                flags = flags | flag
            end
        end
    end
    return flags
end

-- Callbacks

local function onEvaluateCache(_, player, cacheFlag)
    if CacheFlag == nil or cacheFlag ~= CacheFlag.CACHE_LUCK then
        return
    end
    if not hasSignet(player) then
        return
    end
    local baseLuck = getPlayerLuck(player)
    local bonus = math.max(1, math.floor(math.max(0, baseLuck) * 0.5))
    player.Luck = baseLuck + bonus
end

local function onPostFireTear(_, tear)
    if tear == nil then
        return
    end
    local player = resolvePlayerFromTear(tear)
    local okHas, def = hasSignet(player)
    if not okHas then
        return
    end

    local luck = getPlayerLuck(player)
    local rng = getPlayerRng(player, def)

    if nextFloat(rng) < LoadedSignet.GetGoldenChance(luck) then
        local coinVar = (TearVariant ~= nil and TearVariant.COIN ~= nil) and TearVariant.COIN or nil
        if coinVar ~= nil then
            if type(tear.ChangeVariant) == "function" then
                local ok = pcall(tear.ChangeVariant, tear, coinVar)
                if not ok then
                    tear.Variant = coinVar
                end
            else
                tear.Variant = coinVar
            end
        end
        if Color ~= nil then
            tear.Color = Color(1.0, 0.85, 0.2, 1.0, 0.2, 0.12, 0.0)
        end
        local baseDmg = isFinite(tear.CollisionDamage) and tear.CollisionDamage or 3.5
        local baseScale = isFinite(tear.Scale) and tear.Scale or 1.0
        tear.CollisionDamage = baseDmg * GOLDEN_DAMAGE_MULT
        tear.Scale = baseScale * GOLDEN_SCALE_MULT
        applyAllOwnedProcFlags(tear, player)
        if type(tear.GetData) == "function" then
            local okData, tData = pcall(tear.GetData, tear)
            if okData and type(tData) == "table" then
                tData.ApexGoldenSignet = true
            end
        end
        return
    end

    -- Non-golden tear: roll doubled-probability bonus procs for each owned luck-proc item.
    local bestDamageMult = 1.0
    if type(player.HasCollectible) == "function" then
        for _, entry in ipairs(LUCK_PROC_ITEMS) do
            local itemId = resolveCollectibleId(entry.itemKey)
            if itemId ~= nil then
                local okOwn, owned = pcall(player.HasCollectible, player, itemId)
                if okOwn and owned == true then
                    if nextFloat(rng) < getDoubledProcChance(entry, luck) then
                        local flag = resolveTearFlag(entry.flagKey, entry.fallbackFlagKey)
                        if flag ~= nil then
                            addTearFlag(tear, flag)
                        end
                        if entry.damageMult ~= nil and entry.damageMult > bestDamageMult then
                            bestDamageMult = entry.damageMult
                        end
                    end
                end
            end
        end
    end
    if bestDamageMult > 1.0 then
        local baseDmg = isFinite(tear.CollisionDamage) and tear.CollisionDamage or 3.5
        tear.CollisionDamage = baseDmg * bestDamageMult
    end
end

local function onEntityTakeDmg(_, entity, _amount, _damageFlags, source, _countdown)
    if inGoldenDrop then
        return nil
    end
    if source == nil or source.Entity == nil then
        return nil
    end
    local utils = getUtils()
    if not utils.IsHostileEnemy(entity) then
        return nil
    end
    local srcEnt = source.Entity
    if type(srcEnt.GetData) ~= "function" then
        return nil
    end
    local okData, tData = pcall(srcEnt.GetData, srcEnt)
    if not okData or type(tData) ~= "table" or tData.ApexGoldenSignet ~= true then
        return nil
    end

    local owner = resolvePlayerFromTear(srcEnt)
    local okHas, def = hasSignet(owner)
    if not okHas then
        return nil
    end

    local enemyKey = utils.GetEntityKey(entity)
    local dropped = enemyGoldenDrops[enemyKey] or 0
    if dropped >= MAX_GOLDEN_DROPS_PER_ENEMY then
        return nil
    end

    local luck = getPlayerLuck(owner)
    local rng = getPlayerRng(owner, def)
    if nextFloat(rng) < getGoldenDropChance(luck) then
        enemyGoldenDrops[enemyKey] = dropped + 1
        inGoldenDrop = true
        local dropPos = getEntityPosition(entity) or owner.Position
        pcall(spawnBonusPickup, dropPos, owner, luck, rng, true)
        inGoldenDrop = false
    end
    return nil
end

local function hasUseFlag(flags, flag)
    return type(flags) == "number" and type(flag) == "number" and (flags & flag) == flag
end

local function isGoldenPill(pillColor)
    if type(pillColor) ~= "number" then
        return false
    end
    local goldColor = (PillColor ~= nil and PillColor.PILL_GOLD ~= nil) and PillColor.PILL_GOLD or 14
    return (pillColor % 2048) == goldColor
end

-- Official REPENTOGON signature: (pillEffect, pillColor, player, useFlags)
local function onPreUsePill(_, pillEffect, pillColor, player, useFlags)
    if inPillRewrite then
        return nil
    end
    if not hasSignet(player) then
        return nil
    end
    local positiveEffect = LoadedSignet.MapNegativePill(pillEffect)
    if positiveEffect == nil then
        return nil
    end
    if type(player.UsePill) ~= "function" then
        return nil
    end

    local flags = (type(useFlags) == "number") and useFlags or 0
    local owned = UseFlag ~= nil and hasUseFlag(flags, UseFlag.USE_OWNED)
    local mimic = UseFlag ~= nil and hasUseFlag(flags, UseFlag.USE_MIMIC)
    local strippedFlags = (UseFlag ~= nil and type(UseFlag.USE_OWNED) == "number") and (flags & (~UseFlag.USE_OWNED)) or flags
    local colorVal = pillColor or 0

    inPillRewrite = true
    local ok = pcall(player.UsePill, player, positiveEffect, colorVal, strippedFlags)
    inPillRewrite = false

    if not ok then
        return nil
    end

    local pillNull = (PillColor ~= nil and PillColor.PILL_NULL ~= nil) and PillColor.PILL_NULL or 0
    if owned and not mimic and not isGoldenPill(colorVal) and colorVal ~= pillNull
        and type(player.GetPill) == "function" and type(player.SetPill) == "function" then
        local okGet, heldPill = pcall(player.GetPill, player, 0)
        if okGet and heldPill == colorVal then
            pcall(player.SetPill, player, 0, pillNull)
        end
    end

    if SoundEffect ~= nil and SoundEffect.SOUND_THUMBSUP ~= nil then
        getUtils().PlaySound(SoundEffect.SOUND_THUMBSUP, 0.75, 1.05)
    end
    return true
end

local function onUsePill(_, pillEffect, player, _useFlags, _pillColor)
    local okHas, def = hasSignet(player)
    if not okHas then
        return
    end
    if LoadedSignet.MapNegativePill(pillEffect) ~= nil then
        return
    end
    local luck = getPlayerLuck(player)
    local rng = getPlayerRng(player, def)
    spawnJackpotLoot(player.Position, player, luck, rng, 1, true)
end

-- Official REPENTOGON signature: (card, player, useFlags)
local function onPreUseCard(_, card, player, useFlags)
    if inCardRewrite then
        return nil
    end
    local okHas, def = hasSignet(player)
    if not okHas then
        return nil
    end
    if not negativeCardSet[card] then
        return nil
    end

    inCardRewrite = true
    local luck = getPlayerLuck(player)
    local rng = getPlayerRng(player, def)
    local ok = pcall(function()
        if PickupVariant ~= nil then
            spawnPickup(PickupVariant.PICKUP_COIN, pickBonusCoinSubType(luck, rng), player.Position, player, rng, true)
            spawnPickup(PickupVariant.PICKUP_KEY, (KeySubType ~= nil and KeySubType.KEY_NORMAL) or 1, player.Position, player, rng, true)
            local chestVar = (luck >= 4 and PickupVariant.PICKUP_LOCKEDCHEST) or PickupVariant.PICKUP_CHEST
            if chestVar ~= nil then
                spawnPickup(chestVar, 1, player.Position, player, rng, true)
            end
        end
    end)
    inCardRewrite = false

    if not ok then
        return nil
    end

    local flags = (type(useFlags) == "number") and useFlags or 0
    local owned = UseFlag ~= nil and hasUseFlag(flags, UseFlag.USE_OWNED)
    local mimic = UseFlag ~= nil and hasUseFlag(flags, UseFlag.USE_MIMIC)
    local cardNull = (Card ~= nil and Card.CARD_NULL ~= nil) and Card.CARD_NULL or 0
    if owned and not mimic and card ~= cardNull
        and type(player.GetCard) == "function" and type(player.SetCard) == "function" then
        local okGet, heldCard = pcall(player.GetCard, player, 0)
        if okGet and heldCard == card then
            pcall(player.SetCard, player, 0, cardNull)
        end
    end

    if SoundEffect ~= nil and SoundEffect.SOUND_THUMBSUP ~= nil then
        getUtils().PlaySound(SoundEffect.SOUND_THUMBSUP, 0.75, 1.05)
    end
    return true
end

local function onUseCard(_, card, player, _useFlags)
    if not boostedCardSet[card] then
        return
    end
    local okHas, def = hasSignet(player)
    if not okHas then
        return
    end
    local luck = getPlayerLuck(player)
    local rng = getPlayerRng(player, def)
    spawnJackpotLoot(player.Position, player, luck, rng, 1, true)
end

local function onPostSlotUpdate(_, slot)
    if not isEntityAlive(slot) then
        return
    end
    local holder, def = findPrimarySignetHolder()
    if holder == nil then
        return
    end
    if type(slot.GetSprite) ~= "function" then
        return
    end
    local okSpr, spr = pcall(slot.GetSprite, slot)
    if not okSpr or spr == nil or type(spr.GetAnimation) ~= "function" then
        return
    end
    local okAnim, anim = pcall(spr.GetAnimation, spr)
    if not okAnim or type(anim) ~= "string" then
        return
    end

    local slotKey = getUtils().GetEntityKey(slot)
    local prevAnim = slotAnimState[slotKey]
    slotAnimState[slotKey] = anim

    if (anim == "Prize" or anim == "Death") and prevAnim ~= anim then
        if anim == "Death" then
            local deathKey = getChestSeedKey(slot)
            local deathMap = getDeathSlotsMap(holder)
            if deathMap[deathKey] then
                return
            end
            deathMap[deathKey] = true
        end
        local luck = getPlayerLuck(holder)
        local rng = getPlayerRng(holder, def)
        local baseCount = (anim == "Death") and 2 or 1
        spawnJackpotLoot(getEntityPosition(slot) or holder.Position, holder, luck, rng, baseCount, true)
    end
end

local function onPostPickupUpdate(_, pickup)
    if not isEntityAlive(pickup) then
        return
    end
    if not chestVariantSet[pickup.Variant] then
        return
    end
    if pickup.SubType ~= 0 then
        return
    end
    local holder, def = findPrimarySignetHolder()
    if holder == nil then
        return
    end

    local chestKey = getChestSeedKey(pickup)
    local chestMap = getOpenedChestsMap(holder)
    if chestMap[chestKey] then
        return
    end
    chestMap[chestKey] = true

    local luck = getPlayerLuck(holder)
    local rng = getPlayerRng(holder, def)
    local center = getEntityPosition(pickup) or holder.Position
    spawnJackpotLoot(center, holder, luck, rng, 1, true)
    neutralizeNearbyTrollBombs(center, holder, rng)
    chestOpenWindows[#chestOpenWindows + 1] = {
        center = center,
        expireFrame = getFrameCount() + CHEST_WINDOW_FRAMES,
    }
end

local function onPostPickupInit(_, pickup)
    tryNeutralizeInOpenWindow(pickup)
end

local function onPostBombInit(_, bomb)
    tryNeutralizeInOpenWindow(bomb)
end

local function onPostNewRoom()
    resetRoomState()
end

local function onPostNewLevel()
    resetRoomState()
    clearFloorLatches()
end

local function onPostGameStarted(_, isContinued)
    resetRoomState()
    if isContinued ~= true then
        clearFloorLatches()
    end
end

local function unregisterCallbacks(mod)
    if not mod or type(mod.RemoveCallback) ~= "function" then
        return
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    mod:RemoveCallback(ModCallbacks.MC_POST_NEW_LEVEL, onPostNewLevel)
    mod:RemoveCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    mod:RemoveCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
    mod:RemoveCallback(ModCallbacks.MC_POST_FIRE_TEAR, onPostFireTear)
    mod:RemoveCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, onEntityTakeDmg)
    if hasCallback("MC_PRE_USE_PILL") then
        mod:RemoveCallback(ModCallbacks.MC_PRE_USE_PILL, onPreUsePill)
    end
    mod:RemoveCallback(ModCallbacks.MC_USE_PILL, onUsePill)
    if hasCallback("MC_PRE_USE_CARD") then
        mod:RemoveCallback(ModCallbacks.MC_PRE_USE_CARD, onPreUseCard)
    end
    mod:RemoveCallback(ModCallbacks.MC_USE_CARD, onUseCard)
    if hasCallback("MC_POST_SLOT_UPDATE") then
        mod:RemoveCallback(ModCallbacks.MC_POST_SLOT_UPDATE, onPostSlotUpdate)
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_PICKUP_UPDATE, onPostPickupUpdate)
    mod:RemoveCallback(ModCallbacks.MC_POST_PICKUP_INIT, onPostPickupInit)
    mod:RemoveCallback(ModCallbacks.MC_POST_BOMB_INIT, onPostBombInit)
end

function LoadedSignet.Init(mod, ctx)
    if modRef ~= nil then
        unregisterCallbacks(modRef)
    end

    modRef = mod
    CompatRef = ctx and ctx.Compat or nil
    RegistryRef = ctx and ctx.Registry or nil
    SaveManagerRef = ctx and ctx.SaveManager or nil
    UtilsRef = (ctx and ctx.Utils) or defaultUtils

    refreshLookupTables()
    resetRoomState()
    openedChests = {}
    deathSlots = {}

    if not modRef or type(modRef.AddCallback) ~= "function" then
        return
    end

    modRef:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_LEVEL, onPostNewLevel)
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    if CacheFlag ~= nil and CacheFlag.CACHE_LUCK ~= nil then
        modRef:AddCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache, CacheFlag.CACHE_LUCK)
    end
    modRef:AddCallback(ModCallbacks.MC_POST_FIRE_TEAR, onPostFireTear)
    modRef:AddCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, onEntityTakeDmg)
    if hasCallback("MC_PRE_USE_PILL") then
        modRef:AddCallback(ModCallbacks.MC_PRE_USE_PILL, onPreUsePill)
    end
    modRef:AddCallback(ModCallbacks.MC_USE_PILL, onUsePill)
    if hasCallback("MC_PRE_USE_CARD") then
        modRef:AddCallback(ModCallbacks.MC_PRE_USE_CARD, onPreUseCard)
    end
    modRef:AddCallback(ModCallbacks.MC_USE_CARD, onUseCard)
    if hasCallback("MC_POST_SLOT_UPDATE") then
        modRef:AddCallback(ModCallbacks.MC_POST_SLOT_UPDATE, onPostSlotUpdate)
    end
    modRef:AddCallback(ModCallbacks.MC_POST_PICKUP_UPDATE, onPostPickupUpdate)
    modRef:AddCallback(ModCallbacks.MC_POST_PICKUP_INIT, onPostPickupInit)
    modRef:AddCallback(ModCallbacks.MC_POST_BOMB_INIT, onPostBombInit)
end

return LoadedSignet
