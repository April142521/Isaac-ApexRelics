-- #20 Tainted Cain Q5 Relic: Philosopher's Crucible (贤者炼金炉)
-- Dual-profile compatible (1.0.12e <-> Repentance+):
-- 1) Ground Sweep Transmutation: swinging Bag of Crafting over unpriced low-tier
--    ground pickups rolls a one-shot on-floor upgrade (marks ApexTransmuted on
--    both hit and miss so a single pickup can never be endlessly re-rolled).
-- 2) Lossless Overclock Alchemy: crafting a collectible with rare materials
--    preserves the exact crafted item intact, grants permanent scaled stats
--    (damage / TPS fire-delay / luck), and at high rare weight spawns bonus
--    high-tier pickup(s) at a free position near the player.

local PhilosophersCrucible = {
    Key = "t_cain",
}

local SWEEP_RADIUS = 85.0
local ABSORB_NEAR_RADIUS = 95.0
local ABSORB_WINDOW_FRAMES = 16
local BAG_CAPACITY = 8
local CRAFT_WINDOW_GRACE_FRAMES = 3
local FULL_BAG_TRANSITION_GRACE_FRAMES = 3

local TRANSMUTE_CHANCE = 0.35
local LUCKY_PENNY_SPLIT = 0.35

local HIGH_WEIGHT_THRESHOLD = 4
local SECOND_DROP_WEIGHT_THRESHOLD = 8
local BONUS_DROP_BASE_CHANCE = 0.70
local BONUS_DROP_CHANCE_PER_WEIGHT = 0.10
local SECOND_DROP_CHANCE = 0.50

local DAMAGE_PER_WEIGHT = 0.25
local FIREDELAY_PER_WEIGHT = 0.15
local LUCK_PER_WEIGHT = 0.35
local MIN_MAX_FIRE_DELAY = -0.75

local modRef = nil
local CompatRef = nil
local RegistryRef = nil
local SaveManagerRef = nil
local registeredPostAddToBag = false

local transmuteTable = {}
local bocRareWeights = {}
local bonusPickupPool = {}
local bocIds = {}

local bagBufferByPlayer = {}
local pendingCraftByPlayer = {}
local lastBagSwingFrameByPlayer = {}
local lastFullBagByPlayer = {}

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

local function isFinite(num)
    return type(num) == "number" and num == num and num ~= math.huge and num ~= -math.huge
end

local function sanitizeNonNegNumber(num)
    if not isFinite(num) or num <= 0 then
        return 0
    end
    return num
end

local function sanitizeNonNegInt(num)
    if not isFinite(num) or num <= 0 then
        return 0
    end
    return math.floor(num)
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

local function isEntityAlive(entity)
    if entity == nil then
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

local function getPlayerKey(player)
    if player == nil then
        return nil
    end
    if type(GetPtrHash) == "function" then
        local ok, hash = pcall(GetPtrHash, player)
        if ok and type(hash) == "number" and hash ~= 0 then
            return "h:" .. tostring(hash)
        end
    end
    local okSeed, seed = pcall(function()
        return player.InitSeed
    end)
    if okSeed and type(seed) == "number" and seed ~= 0 then
        return "s:" .. tostring(seed)
    end
    local okIdx, idx = pcall(function()
        return player.Index
    end)
    if okIdx and type(idx) == "number" then
        return "i:" .. tostring(idx)
    end
    return nil
end

local function getEntityData(entity)
    if not entity or type(entity.GetData) ~= "function" then
        return nil
    end
    local ok, data = pcall(entity.GetData, entity)
    if ok and type(data) == "table" then
        return data
    end
    return nil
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

local function playSfx(soundId, volume, pitch)
    if type(soundId) ~= "number" or soundId <= 0 or SFXManager == nil then
        return
    end
    local okSfx, sfx = pcall(SFXManager)
    if okSfx and sfx and type(sfx.Play) == "function" then
        pcall(sfx.Play, sfx, soundId, volume or 0.7, 0, false, pitch or 1.0)
    end
end

local function getRelicItemId()
    if RegistryRef == nil then
        return -1
    end
    local def = RegistryRef.GetByKey(PhilosophersCrucible.Key)
    if def and type(def.itemId) == "number" and def.itemId > 0 then
        return def.itemId
    end
    return -1
end

local function getBagItemId()
    if CollectibleType ~= nil and type(CollectibleType.COLLECTIBLE_BAG_OF_CRAFTING) == "number" then
        return CollectibleType.COLLECTIBLE_BAG_OF_CRAFTING
    end
    return 710
end

local function hasCrucible(player)
    if not player or isPuppetPlayer(player) or type(player.HasCollectible) ~= "function" then
        return false
    end
    local itemId = getRelicItemId()
    if itemId <= 0 then
        return false
    end
    local ok, has = pcall(player.HasCollectible, player, itemId)
    return ok and has == true
end

local function hasPostAddToBagCallback()
    return CompatRef ~= nil and CompatRef.HasCallback("MC_POST_ADD_TO_BAG_OF_CRAFTING")
end

local function resolveBocId(enumName, fallbackValue)
    if BagOfCraftingPickup ~= nil and type(BagOfCraftingPickup[enumName]) == "number" then
        return BagOfCraftingPickup[enumName]
    end
    return fallbackValue
end

local function refreshLookupTables()
    bocIds = {
        NONE = resolveBocId("BOC_NONE", 0),
        RED_HEART = resolveBocId("BOC_RED_HEART", 1),
        SOUL_HEART = resolveBocId("BOC_SOUL_HEART", 2),
        BLACK_HEART = resolveBocId("BOC_BLACK_HEART", 3),
        ETERNAL_HEART = resolveBocId("BOC_ETERNAL_HEART", 4),
        GOLD_HEART = resolveBocId("BOC_GOLD_HEART", 5),
        BONE_HEART = resolveBocId("BOC_BONE_HEART", 6),
        ROTTEN_HEART = resolveBocId("BOC_ROTTEN_HEART", 7),
        PENNY = resolveBocId("BOC_PENNY", 8),
        NICKEL = resolveBocId("BOC_NICKEL", 9),
        DIME = resolveBocId("BOC_DIME", 10),
        LUCKY_PENNY = resolveBocId("BOC_LUCKY_PENNY", 11),
        KEY = resolveBocId("BOC_KEY", 12),
        GOLD_KEY = resolveBocId("BOC_GOLD_KEY", 13),
        CHARGED_KEY = resolveBocId("BOC_CHARGED_KEY", 14),
        BOMB = resolveBocId("BOC_BOMB", 15),
        GOLD_BOMB = resolveBocId("BOC_GOLD_BOMB", 16),
        GIGA_BOMB = resolveBocId("BOC_GIGA_BOMB", 17),
        MINI_BATTERY = resolveBocId("BOC_MINI_BATTERY", 18),
        BATTERY = resolveBocId("BOC_BATTERY", 19),
        MEGA_BATTERY = resolveBocId("BOC_MEGA_BATTERY", 20),
        CARD = resolveBocId("BOC_CARD", 21),
        PILL = resolveBocId("BOC_PILL", 22),
        RUNE = resolveBocId("BOC_RUNE", 23),
        DICE_SHARD = resolveBocId("BOC_DICE_SHARD", 24),
        CRACKED_KEY = resolveBocId("BOC_CRACKED_KEY", 25),
        GOLD_PENNY = resolveBocId("BOC_GOLD_PENNY", 26),
        GOLD_PILL = resolveBocId("BOC_GOLD_PILL", 27),
        GOLD_BATTERY = resolveBocId("BOC_GOLD_BATTERY", 28),
        POOP = resolveBocId("BOC_POOP", 29),
    }

    bocRareWeights = {
        [bocIds.SOUL_HEART] = 1,
        [bocIds.BLACK_HEART] = 2,
        [bocIds.ETERNAL_HEART] = 2,
        [bocIds.GOLD_HEART] = 2,
        [bocIds.BONE_HEART] = 2,
        [bocIds.NICKEL] = 1,
        [bocIds.DIME] = 2,
        [bocIds.LUCKY_PENNY] = 2,
        [bocIds.GOLD_KEY] = 2,
        [bocIds.CHARGED_KEY] = 1,
        [bocIds.GOLD_BOMB] = 2,
        [bocIds.GIGA_BOMB] = 3,
        [bocIds.MEGA_BATTERY] = 2,
        [bocIds.RUNE] = 2,
        [bocIds.DICE_SHARD] = 1,
        [bocIds.CRACKED_KEY] = 1,
        [bocIds.GOLD_PENNY] = 2,
        [bocIds.GOLD_PILL] = 2,
        [bocIds.GOLD_BATTERY] = 3,
    }

    transmuteTable = {}
    bonusPickupPool = {}
    if PickupVariant == nil then
        return
    end

    if PickupVariant.PICKUP_HEART ~= nil and HeartSubType ~= nil then
        local heartRules = {}
        if HeartSubType.HEART_FULL ~= nil and HeartSubType.HEART_SOUL ~= nil then
            heartRules[HeartSubType.HEART_FULL] = function()
                return HeartSubType.HEART_SOUL
            end
        end
        if HeartSubType.HEART_HALF ~= nil and HeartSubType.HEART_SOUL ~= nil then
            heartRules[HeartSubType.HEART_HALF] = function()
                return HeartSubType.HEART_SOUL
            end
        end
        transmuteTable[PickupVariant.PICKUP_HEART] = heartRules

        if HeartSubType.HEART_SOUL ~= nil then
            bonusPickupPool[#bonusPickupPool + 1] = { variant = PickupVariant.PICKUP_HEART, subType = HeartSubType.HEART_SOUL }
        end
        if HeartSubType.HEART_BLACK ~= nil then
            bonusPickupPool[#bonusPickupPool + 1] = { variant = PickupVariant.PICKUP_HEART, subType = HeartSubType.HEART_BLACK }
        end
        if HeartSubType.HEART_ETERNAL ~= nil then
            bonusPickupPool[#bonusPickupPool + 1] = { variant = PickupVariant.PICKUP_HEART, subType = HeartSubType.HEART_ETERNAL }
        end
    end

    if PickupVariant.PICKUP_COIN ~= nil and CoinSubType ~= nil then
        local coinRules = {}
        if CoinSubType.COIN_PENNY ~= nil and CoinSubType.COIN_NICKEL ~= nil then
            coinRules[CoinSubType.COIN_PENNY] = function(rng)
                if CoinSubType.COIN_LUCKYPENNY ~= nil and rng:RandomFloat() < LUCKY_PENNY_SPLIT then
                    return CoinSubType.COIN_LUCKYPENNY
                end
                return CoinSubType.COIN_NICKEL
            end
        end
        transmuteTable[PickupVariant.PICKUP_COIN] = coinRules

        if CoinSubType.COIN_NICKEL ~= nil then
            bonusPickupPool[#bonusPickupPool + 1] = { variant = PickupVariant.PICKUP_COIN, subType = CoinSubType.COIN_NICKEL }
        end
        if CoinSubType.COIN_DIME ~= nil then
            bonusPickupPool[#bonusPickupPool + 1] = { variant = PickupVariant.PICKUP_COIN, subType = CoinSubType.COIN_DIME }
        end
        if CoinSubType.COIN_LUCKYPENNY ~= nil then
            bonusPickupPool[#bonusPickupPool + 1] = { variant = PickupVariant.PICKUP_COIN, subType = CoinSubType.COIN_LUCKYPENNY }
        end
    end

    if PickupVariant.PICKUP_KEY ~= nil then
        local normalKey = (KeySubType and KeySubType.KEY_NORMAL) or 1
        local goldenKey = (KeySubType and KeySubType.KEY_GOLDEN) or 2
        transmuteTable[PickupVariant.PICKUP_KEY] = {
            [normalKey] = function()
                return goldenKey
            end,
        }
        bonusPickupPool[#bonusPickupPool + 1] = { variant = PickupVariant.PICKUP_KEY, subType = goldenKey }
    end

    if PickupVariant.PICKUP_BOMB ~= nil then
        local normalBomb = (BombSubType and BombSubType.BOMB_NORMAL) or 1
        local goldenBomb = (BombSubType and BombSubType.BOMB_GOLDEN) or 4
        transmuteTable[PickupVariant.PICKUP_BOMB] = {
            [normalBomb] = function()
                return goldenBomb
            end,
        }
        bonusPickupPool[#bonusPickupPool + 1] = { variant = PickupVariant.PICKUP_BOMB, subType = goldenBomb }
    end
end

local function makeFallbackRng(seedHint)
    if RNG == nil then
        return nil
    end
    local r = RNG()
    local seed = (type(seedHint) == "number" and seedHint > 0) and seedHint or (getFrameCount() + 1337)
    r:SetSeed(seed, 35)
    return r
end

local function ensureRng(player, rng, seedHint)
    if rng ~= nil and type(rng.RandomFloat) == "function" and type(rng.RandomInt) == "function" then
        return rng
    end
    if player ~= nil then
        if type(player.GetCollectibleRNG) == "function" then
            local ok, r = pcall(player.GetCollectibleRNG, player, getBagItemId())
            if ok and r ~= nil and type(r.RandomFloat) == "function" then
                return r
            end
        end
        if type(player.GetDropRNG) == "function" then
            local ok, r = pcall(player.GetDropRNG, player)
            if ok and r ~= nil and type(r.RandomFloat) == "function" then
                return r
            end
        end
    end
    return makeFallbackRng(seedHint)
end

local function ensureRelicData(player)
    local data = SaveManagerRef.GetRelicData(player, PhilosophersCrucible.Key)
    if type(data.stats) ~= "table" then
        data.stats = {
            damage = 0,
            firedelay = 0,
            luck = 0,
        }
    else
        data.stats.damage = sanitizeNonNegNumber(data.stats.damage)
        data.stats.firedelay = sanitizeNonNegNumber(data.stats.firedelay)
        data.stats.luck = sanitizeNonNegNumber(data.stats.luck)
    end
    data.overclockCount = sanitizeNonNegInt(data.overclockCount)
    data.totalRareWeight = sanitizeNonNegNumber(data.totalRareWeight)
    return data
end

local function refreshOverclockCaches(player)
    if not player or CacheFlag == nil or type(player.AddCacheFlags) ~= "function" then
        return
    end
    local flags = CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_FIREDELAY | CacheFlag.CACHE_LUCK
    player:AddCacheFlags(flags)
    if type(player.EvaluateItems) == "function" then
        player:EvaluateItems()
    end
end

local function getItemConfigEntry(itemId)
    if type(itemId) ~= "number" or itemId <= 0 or not isFinite(itemId) then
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

local function isQuestConfig(cfg)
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

local function isEligibleCraftedItem(itemId)
    if type(itemId) ~= "number" or not isFinite(itemId) or itemId <= 0 or itemId ~= math.floor(itemId) then
        return false
    end
    if RegistryRef ~= nil and RegistryRef.IsApexRelic(itemId) then
        return false
    end
    local cfg = getItemConfigEntry(itemId)
    -- Vanilla collectibles may lack ItemConfig stubs in offline mocks; only reject confirmed quest items.
    if cfg ~= nil and isQuestConfig(cfg) then
        return false
    end
    return true
end

local function pickupToBocId(pickup)
    if not pickup or PickupVariant == nil then
        return bocIds.NONE
    end
    local variant = pickup.Variant
    local sub = pickup.SubType or 0

    if variant == PickupVariant.PICKUP_HEART then
        if HeartSubType ~= nil then
            if sub == HeartSubType.HEART_SOUL or sub == HeartSubType.HEART_HALF_SOUL or sub == HeartSubType.HEART_BLENDED then
                return bocIds.SOUL_HEART
            elseif sub == HeartSubType.HEART_BLACK then
                return bocIds.BLACK_HEART
            elseif sub == HeartSubType.HEART_ETERNAL then
                return bocIds.ETERNAL_HEART
            elseif sub == HeartSubType.HEART_GOLDEN then
                return bocIds.GOLD_HEART
            elseif sub == HeartSubType.HEART_BONE then
                return bocIds.BONE_HEART
            elseif sub == HeartSubType.HEART_ROTTEN then
                return bocIds.ROTTEN_HEART
            end
        end
        return bocIds.RED_HEART
    elseif variant == PickupVariant.PICKUP_COIN then
        if CoinSubType ~= nil then
            if sub == CoinSubType.COIN_NICKEL or sub == CoinSubType.COIN_STICKYNICKEL then
                return bocIds.NICKEL
            elseif sub == CoinSubType.COIN_DIME then
                return bocIds.DIME
            elseif sub == CoinSubType.COIN_LUCKYPENNY then
                return bocIds.LUCKY_PENNY
            elseif sub == CoinSubType.COIN_GOLDEN then
                return bocIds.GOLD_PENNY
            end
        end
        return bocIds.PENNY
    elseif variant == PickupVariant.PICKUP_KEY then
        local goldenKey = (KeySubType and KeySubType.KEY_GOLDEN) or 2
        local chargedKey = (KeySubType and KeySubType.KEY_CHARGED) or 4
        if sub == goldenKey then
            return bocIds.GOLD_KEY
        elseif sub == chargedKey then
            return bocIds.CHARGED_KEY
        end
        return bocIds.KEY
    elseif variant == PickupVariant.PICKUP_BOMB then
        local goldenBomb = (BombSubType and BombSubType.BOMB_GOLDEN) or 4
        local gigaBomb = (BombSubType and BombSubType.BOMB_GIGA) or 7
        if sub == goldenBomb then
            return bocIds.GOLD_BOMB
        elseif sub == gigaBomb then
            return bocIds.GIGA_BOMB
        end
        return bocIds.BOMB
    elseif variant == PickupVariant.PICKUP_LIL_BATTERY then
        local microBat = (BatterySubType and BatterySubType.BATTERY_MICRO) or 2
        local megaBat = (BatterySubType and BatterySubType.BATTERY_MEGA) or 3
        local goldenBat = (BatterySubType and BatterySubType.BATTERY_GOLDEN) or 4
        if sub == microBat then
            return bocIds.MINI_BATTERY
        elseif sub == megaBat then
            return bocIds.MEGA_BATTERY
        elseif sub == goldenBat then
            return bocIds.GOLD_BATTERY
        end
        return bocIds.BATTERY
    elseif variant == PickupVariant.PICKUP_TAROTCARD then
        local diceShard = (Card and Card.CARD_DICE_SHARD) or 49
        if (sub >= 32 and sub <= 41) or (sub >= 81 and sub <= 97) then
            return bocIds.RUNE
        elseif sub == diceShard then
            return bocIds.DICE_SHARD
        elseif sub == 78 then
            return bocIds.CRACKED_KEY
        end
        return bocIds.CARD
    elseif variant == PickupVariant.PICKUP_PILL then
        local giantFlag = (PillColor ~= nil and type(PillColor.PILL_GIANT_FLAG) == "number") and PillColor.PILL_GIANT_FLAG or 2048
        local goldColor = (PillColor ~= nil and type(PillColor.PILL_GOLD) == "number") and PillColor.PILL_GOLD or 14
        -- Strip PILL_GIANT_FLAG (2048) via modulo so Horse Pills stay 32-bit safe under fengari.
        if type(sub) == "number" and sub >= 0 and (sub % giantFlag) == goldColor then
            return bocIds.GOLD_PILL
        end
        return bocIds.PILL
    elseif variant == PickupVariant.PICKUP_POOP then
        return bocIds.POOP
    end
    return bocIds.NONE
end

local function pushBocToBuffer(pKey, bocId)
    if not pKey or type(bocId) ~= "number" or bocId <= 0 then
        return
    end
    local buf = bagBufferByPlayer[pKey]
    if not buf then
        buf = {}
        bagBufferByPlayer[pKey] = buf
    end
    while #buf >= BAG_CAPACITY do
        table.remove(buf, 1)
    end
    buf[#buf + 1] = bocId
end

local function sumRareWeights(list)
    if type(list) ~= "table" then
        return 0, 0
    end
    local total = 0
    local count = 0
    for _, bocId in ipairs(list) do
        if type(bocId) == "number" and bocId > 0 then
            count = count + 1
            total = total + (bocRareWeights[bocId] or 0)
        end
    end
    return total, count
end

local function getBagOutput(player)
    if not player or type(player.GetBagOfCraftingOutput) ~= "function" then
        return 0
    end
    local ok, output = pcall(player.GetBagOfCraftingOutput, player)
    if ok and type(output) == "number" and output > 0 then
        return math.floor(output)
    end
    return 0
end

local function readBagContentRareWeight(player)
    if not player or type(player.GetBagOfCraftingContent) ~= "function" then
        return 0, 0
    end
    local ok, content = pcall(player.GetBagOfCraftingContent, player)
    if not ok or type(content) ~= "table" then
        return 0, 0
    end
    return sumRareWeights(content)
end

local function resolveCurrentBagState(player, pKey)
    -- Always prefer real GetBagOfCraftingContent() when non-empty on BOTH 1.0.12e and Rep+
    -- so pre-existing bag contents (before relic pickup or after Save & Continue) are never shadowed.
    local contentWeight, contentCount = readBagContentRareWeight(player)
    if contentCount > 0 then
        return contentWeight, contentCount
    end
    return sumRareWeights(pKey and bagBufferByPlayer[pKey] or nil)
end

local function TryTransmuteGroundPickup(pickup, rng)
    if not pickup or not isEntityAlive(pickup) then
        return false
    end
    if EntityType ~= nil and pickup.Type ~= nil and pickup.Type ~= EntityType.ENTITY_PICKUP then
        return false
    end
    if PickupVariant ~= nil and pickup.Variant == PickupVariant.PICKUP_COLLECTIBLE then
        return false
    end
    local price = tonumber(pickup.Price) or 0
    if price ~= 0 then
        return false
    end
    local data = getEntityData(pickup)
    if not data or data.ApexTransmuted == true then
        return false
    end

    local variantRules = transmuteTable[pickup.Variant]
    local targetResolver = variantRules and variantRules[pickup.SubType] or nil
    if type(targetResolver) ~= "function" then
        return false
    end

    local effectiveRng = ensureRng(nil, rng, pickup.InitSeed)
    if not effectiveRng then
        return false
    end

    -- Mark evaluated before checking roll outcome so missed rolls can never be re-rolled endlessly.
    data.ApexTransmuted = true

    if effectiveRng:RandomFloat() >= TRANSMUTE_CHANCE then
        return false
    end

    local targetSubType = targetResolver(effectiveRng)
    if type(targetSubType) ~= "number" or targetSubType == pickup.SubType then
        return false
    end

    if type(pickup.Morph) ~= "function" then
        return false
    end
    local entityType = (EntityType and EntityType.ENTITY_PICKUP) or pickup.Type
    local okCall, morphResult = pcall(pickup.Morph, pickup, entityType, pickup.Variant, targetSubType, false, true, false)
    if not okCall or morphResult == false then
        return false
    end

    if SoundEffect ~= nil and SoundEffect.SOUND_GOLD_HEART ~= nil then
        playSfx(SoundEffect.SOUND_GOLD_HEART, 0.5, 1.15)
    end
    return true
end

local function spawnBonusPickup(player, effectiveRng, offsetIndex)
    if #bonusPickupPool == 0 or Isaac == nil or type(Isaac.Spawn) ~= "function" or EntityType == nil then
        return false
    end
    local playerPos = getEntityPosition(player)
    if not playerPos then
        return false
    end

    local choice = bonusPickupPool[effectiveRng:RandomInt(#bonusPickupPool) + 1]
    if not choice then
        return false
    end

    local desiredOffset = Vector(30 * (offsetIndex == 1 and 1 or -1), 0)
    local desiredPos = playerPos + desiredOffset
    local spawnPos = desiredPos

    local game = getGame()
    local room = (game and type(game.GetRoom) == "function") and game:GetRoom() or nil
    if room and type(room.FindFreePickupSpawnPosition) == "function" then
        local okPos, freePos = pcall(room.FindFreePickupSpawnPosition, room, desiredPos, 0, true)
        if okPos and freePos ~= nil then
            spawnPos = freePos
        end
    end

    local zeroVel = Vector(0, 0)
    local okSpawn, spawned = pcall(Isaac.Spawn, EntityType.ENTITY_PICKUP, choice.variant, choice.subType, spawnPos, zeroVel, player)
    if not okSpawn or not spawned then
        return false
    end
    local sData = getEntityData(spawned)
    if sData then
        sData.ApexCrucibleBonus = true
        sData.ApexTransmuted = true
    end
    return true
end

local function EvaluateOverclockCraft(player, craftedItemId, rareWeight, rng)
    local weight = sanitizeNonNegNumber(rareWeight)
    if player == nil or isPuppetPlayer(player) or SaveManagerRef == nil then
        return {
            applied = false,
            craftedItemId = craftedItemId,
            rareWeight = 0,
            bonusDropped = false,
            bonusCount = 0,
        }
    end
    if not isEligibleCraftedItem(craftedItemId) or weight <= 0 then
        return {
            applied = false,
            craftedItemId = craftedItemId,
            rareWeight = weight,
            bonusDropped = false,
            bonusCount = 0,
        }
    end

    local data = ensureRelicData(player)
    local dmgGain = DAMAGE_PER_WEIGHT * weight
    local fdGain = FIREDELAY_PER_WEIGHT * weight
    local luckGain = LUCK_PER_WEIGHT * weight

    data.stats.damage = data.stats.damage + dmgGain
    data.stats.firedelay = data.stats.firedelay + fdGain
    data.stats.luck = data.stats.luck + luckGain
    data.overclockCount = data.overclockCount + 1
    data.totalRareWeight = data.totalRareWeight + weight

    refreshOverclockCaches(player)

    local bonusCount = 0
    if weight >= HIGH_WEIGHT_THRESHOLD then
        local effectiveRng = ensureRng(player, rng, craftedItemId)
        if effectiveRng then
            local dropChance = math.min(1.0, BONUS_DROP_BASE_CHANCE + (weight - HIGH_WEIGHT_THRESHOLD) * BONUS_DROP_CHANCE_PER_WEIGHT)
            if effectiveRng:RandomFloat() < dropChance then
                if spawnBonusPickup(player, effectiveRng, 1) then
                    bonusCount = bonusCount + 1
                end
            end
            if weight >= SECOND_DROP_WEIGHT_THRESHOLD and effectiveRng:RandomFloat() < SECOND_DROP_CHANCE then
                if spawnBonusPickup(player, effectiveRng, 2) then
                    bonusCount = bonusCount + 1
                end
            end
        end
    end

    if bonusCount > 0 and SoundEffect ~= nil and SoundEffect.SOUND_SUPERHOLY ~= nil then
        playSfx(SoundEffect.SOUND_SUPERHOLY, 0.6, 1.05)
    end

    -- Invariant: craftedItemId is NEVER removed, morphed, or replaced.
    return {
        applied = true,
        craftedItemId = craftedItemId,
        rareWeight = weight,
        bonusDropped = bonusCount > 0,
        bonusCount = bonusCount,
        statsAdded = {
            damage = dmgGain,
            firedelay = fdGain,
            luck = luckGain,
        },
    }
end

local function scanAndTransmuteNearby(player, rng)
    local playerPos = getEntityPosition(player)
    if not playerPos or Isaac == nil then
        return
    end
    local candidates = nil
    if type(Isaac.FindInRadius) == "function" then
        local ok, list = pcall(Isaac.FindInRadius, playerPos, SWEEP_RADIUS)
        if ok and type(list) == "table" then
            candidates = list
        end
    end
    if candidates == nil and type(Isaac.GetRoomEntities) == "function" then
        local ok, list = pcall(Isaac.GetRoomEntities)
        if ok and type(list) == "table" then
            candidates = list
        end
    end
    if not candidates then
        return
    end
    for _, ent in ipairs(candidates) do
        if EntityType == nil or ent.Type == EntityType.ENTITY_PICKUP then
            local entPos = getEntityPosition(ent)
            if entPos and entPos:Distance(playerPos) <= SWEEP_RADIUS then
                TryTransmuteGroundPickup(ent, rng)
            end
        end
    end
end

local function onPostAddToBagOfCrafting(_, player, pickup)
    if not player or not isPlayerAlive(player) or not hasCrucible(player) or not pickup then
        return
    end
    local pKey = getPlayerKey(player)
    if not pKey then
        return
    end
    local bocId = pickupToBocId(pickup)
    if bocId > 0 then
        pushBocToBuffer(pKey, bocId)
    end
end

local function onPostEntityRemove(_, entity)
    if not entity or (EntityType ~= nil and entity.Type ~= EntityType.ENTITY_PICKUP) then
        return
    end
    if PickupVariant ~= nil and entity.Variant == PickupVariant.PICKUP_COLLECTIBLE then
        return
    end
    if (tonumber(entity.Price) or 0) ~= 0 then
        return
    end
    local bocId = pickupToBocId(entity)
    if bocId <= 0 then
        return
    end
    local entPos = getEntityPosition(entity)
    if not entPos then
        return
    end
    local game = getGame()
    if not game or type(game.GetNumPlayers) ~= "function" or type(game.GetPlayer) ~= "function" then
        return
    end

    local currentFrame = getFrameCount()
    local bestKey = nil
    local bestDist = math.huge
    local numPlayers = game:GetNumPlayers()
    for i = 0, numPlayers - 1 do
        local player = game:GetPlayer(i)
        if player and isPlayerAlive(player) and hasCrucible(player) then
            local pKey = getPlayerKey(player)
            local swingFrame = pKey and lastBagSwingFrameByPlayer[pKey] or nil
            if swingFrame ~= nil and currentFrame >= swingFrame and (currentFrame - swingFrame) <= ABSORB_WINDOW_FRAMES then
                local pPos = getEntityPosition(player)
                if pPos then
                    local dist = entPos:Distance(pPos)
                    if dist <= ABSORB_NEAR_RADIUS and dist < bestDist then
                        bestDist = dist
                        bestKey = pKey
                    end
                end
            end
        end
    end
    if bestKey then
        pushBocToBuffer(bestKey, bocId)
    end
end

local function onPreUseBagOfCrafting(_, _itemId, rng, player)
    if not player or not isPlayerAlive(player) or not hasCrucible(player) then
        return nil
    end
    local pKey = getPlayerKey(player)
    if not pKey then
        return nil
    end
    local currentFrame = getFrameCount()
    lastBagSwingFrameByPlayer[pKey] = currentFrame
    local rareWeight, slotCount = resolveCurrentBagState(player, pKey)
    if slotCount >= BAG_CAPACITY then
        pendingCraftByPlayer[pKey] = {
            frame = currentFrame,
            rareWeight = rareWeight,
            rng = rng,
        }
    else
        pendingCraftByPlayer[pKey] = nil
    end
    return nil
end

local function onUseBagOfCrafting(_, _itemId, rng, player)
    if not player or not isPlayerAlive(player) or not hasCrucible(player) then
        return nil
    end
    local pKey = getPlayerKey(player)
    if pKey then
        lastBagSwingFrameByPlayer[pKey] = getFrameCount()
    end
    scanAndTransmuteNearby(player, rng)
    return nil
end

local function onPostPeffectUpdate(_, player)
    if not player or not isPlayerAlive(player) or not hasCrucible(player) then
        return
    end
    local pKey = getPlayerKey(player)
    if not pKey then
        return
    end
    local currentFrame = getFrameCount()
    local contentWeight, contentCount = readBagContentRareWeight(player)
    if contentCount >= BAG_CAPACITY then
        lastFullBagByPlayer[pKey] = {
            rareWeight = contentWeight,
            output = getBagOutput(player),
            frame = currentFrame,
        }
    elseif contentCount > 0 then
        lastFullBagByPlayer[pKey] = nil
    else
        local snap = lastFullBagByPlayer[pKey]
        if snap ~= nil and (currentFrame < snap.frame or (currentFrame - snap.frame) > FULL_BAG_TRANSITION_GRACE_FRAMES) then
            lastFullBagByPlayer[pKey] = nil
        end
    end
end

local function onPostAddCollectible(_, itemId, _charge, _firstTime, _slot, _varData, player)
    if not player or not isPlayerAlive(player) or not hasCrucible(player) then
        return
    end
    local pKey = getPlayerKey(player)
    if not pKey then
        return
    end
    if not isEligibleCraftedItem(itemId) then
        return
    end

    local currentFrame = getFrameCount()
    local pending = pendingCraftByPlayer[pKey]
    if pending ~= nil then
        if currentFrame < pending.frame or (currentFrame - pending.frame) > CRAFT_WINDOW_GRACE_FRAMES then
            pendingCraftByPlayer[pKey] = nil
        else
            if currentFrame > pending.frame then
                -- On delayed frames (1..CRAFT_WINDOW_GRACE_FRAMES), ignore pickups if native bag content is still full.
                local _, contentCount = readBagContentRareWeight(player)
                if contentCount >= BAG_CAPACITY then
                    return
                end
            end
            pendingCraftByPlayer[pKey] = nil
            lastFullBagByPlayer[pKey] = nil
            bagBufferByPlayer[pKey] = nil
            EvaluateOverclockCraft(player, itemId, pending.rareWeight, pending.rng)
            return
        end
    end

    -- Real hold-to-craft completion: Bag of Crafting transitions 8 -> 0 without firing a same-frame MC_PRE_USE_ITEM.
    local fullSnap = lastFullBagByPlayer[pKey]
    if fullSnap == nil then
        return
    end
    if currentFrame < fullSnap.frame or (currentFrame - fullSnap.frame) > FULL_BAG_TRANSITION_GRACE_FRAMES then
        lastFullBagByPlayer[pKey] = nil
        return
    end
    local _, contentCount = readBagContentRareWeight(player)
    if contentCount ~= 0 then
        return
    end
    if fullSnap.output > 0 and itemId ~= fullSnap.output then
        return
    end

    lastFullBagByPlayer[pKey] = nil
    pendingCraftByPlayer[pKey] = nil
    bagBufferByPlayer[pKey] = nil
    EvaluateOverclockCraft(player, itemId, fullSnap.rareWeight, nil)
end

local function onEvaluateCache(_, player, cacheFlag)
    if not hasCrucible(player) or SaveManagerRef == nil then
        return
    end
    local data = ensureRelicData(player)
    local stats = data.stats

    if cacheFlag == CacheFlag.CACHE_DAMAGE then
        if stats.damage > 0 then
            player.Damage = (player.Damage or 0) + stats.damage
        end
    elseif cacheFlag == CacheFlag.CACHE_FIREDELAY then
        local bonusTps = stats.firedelay
        if bonusTps > 0 then
            local incomingDelay = player.MaxFireDelay or 10
            local currentTps = 30.0 / math.max(0.01, incomingDelay + 1.0)
            local nextTps = currentTps + bonusTps
            local candidateDelay = math.max(MIN_MAX_FIRE_DELAY, (30.0 / nextTps) - 1.0)
            player.MaxFireDelay = math.min(incomingDelay, candidateDelay)
        end
    elseif cacheFlag == CacheFlag.CACHE_LUCK then
        if stats.luck > 0 then
            player.Luck = (player.Luck or 0) + stats.luck
        end
    end
end

local function onPostNewRoom()
    pendingCraftByPlayer = {}
    lastBagSwingFrameByPlayer = {}
    lastFullBagByPlayer = {}
end

local function onPostGameStarted()
    bagBufferByPlayer = {}
    pendingCraftByPlayer = {}
    lastBagSwingFrameByPlayer = {}
    lastFullBagByPlayer = {}
end

local function unregisterCallbacks(mod)
    if not mod or type(mod.RemoveCallback) ~= "function" then
        return
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    mod:RemoveCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    mod:RemoveCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    mod:RemoveCallback(ModCallbacks.MC_PRE_USE_ITEM, onPreUseBagOfCrafting)
    mod:RemoveCallback(ModCallbacks.MC_USE_ITEM, onUseBagOfCrafting)
    if CompatRef == nil or CompatRef.HasCallback("MC_POST_ADD_COLLECTIBLE") then
        mod:RemoveCallback(ModCallbacks.MC_POST_ADD_COLLECTIBLE, onPostAddCollectible)
    end
    mod:RemoveCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
    if registeredPostAddToBag then
        mod:RemoveCallback(ModCallbacks.MC_POST_ADD_TO_BAG_OF_CRAFTING, onPostAddToBagOfCrafting)
    else
        mod:RemoveCallback(ModCallbacks.MC_POST_ENTITY_REMOVE, onPostEntityRemove)
    end
    registeredPostAddToBag = false
end

function PhilosophersCrucible.Init(mod, ctx)
    if modRef ~= nil then
        unregisterCallbacks(modRef)
    end

    modRef = mod
    CompatRef = ctx and ctx.Compat or nil
    RegistryRef = ctx and ctx.Registry or nil
    SaveManagerRef = ctx and ctx.SaveManager or nil

    refreshLookupTables()
    bagBufferByPlayer = {}
    pendingCraftByPlayer = {}
    lastBagSwingFrameByPlayer = {}
    lastFullBagByPlayer = {}

    if not modRef or type(modRef.AddCallback) ~= "function" then
        return
    end

    local bagId = getBagItemId()
    modRef:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    modRef:AddCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    modRef:AddCallback(ModCallbacks.MC_PRE_USE_ITEM, onPreUseBagOfCrafting, bagId)
    modRef:AddCallback(ModCallbacks.MC_USE_ITEM, onUseBagOfCrafting, bagId)
    if CompatRef == nil or CompatRef.HasCallback("MC_POST_ADD_COLLECTIBLE") then
        modRef:AddCallback(ModCallbacks.MC_POST_ADD_COLLECTIBLE, onPostAddCollectible)
    end
    modRef:AddCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)

    if hasPostAddToBagCallback() then
        registeredPostAddToBag = true
        modRef:AddCallback(ModCallbacks.MC_POST_ADD_TO_BAG_OF_CRAFTING, onPostAddToBagOfCrafting)
    else
        registeredPostAddToBag = false
        modRef:AddCallback(ModCallbacks.MC_POST_ENTITY_REMOVE, onPostEntityRemove, EntityType.ENTITY_PICKUP)
    end
end

PhilosophersCrucible._Internal = {
    TryTransmuteGroundPickup = TryTransmuteGroundPickup,
    EvaluateOverclockCraft = EvaluateOverclockCraft,
}

return PhilosophersCrucible
