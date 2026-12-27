-- #9 Lazarus Q5 Relic: Shroud of Rebirth (裹尸布契约)
-- Records a per-player pre-death stat/container snapshot every peffect update.
-- On revival (MC_POST_PLAYER_REVIVE or PLAYER_LAZARUS -> PLAYER_LAZARUS2
-- fallback, deduped per slot and frame), restores 1 sacrificed red heart
-- container (capped to +2 MaxHearts / +2 Hearts), triggers a Purifying Death
-- Ring (clears enemy projectiles and deals player.Damage * 3.5 + 25 within
-- radius 220 with SOUND_SUPERHOLY, guarded against recursion), and permanently
-- absorbs the dominant stat from the pre-death snapshot into persisted
-- rebirthBonuses. Also grants a once-per-floor Undying Shroud Shield that
-- cancels non-fake, un-mantled lethal damage in MC_PRE_PLAYER_TAKE_DMG with
-- 90f i-frames, survival HP (+2 red if effective max > 0 else +2 soul),
-- Purifying Death Ring, and permanent stat absorption.

local defaultUtils = require("scripts.core.utils")

local ShroudOfRebirth = {
    Key = "lazarus",
}

local DEATH_RING_RADIUS = 220.0
local DEATH_RING_DAMAGE_MULT = 3.5
local DEATH_RING_DAMAGE_FLAT = 25.0
local SHROUD_IFRAMES = 90
local MAX_MOVE_SPEED = 2.0
local RANGE_UNITS_PER_TILE = 40.0
local DEFAULT_MAX_FIRE_DELAY = 10.0

local STAT_ORDER = { "damage", "tps", "speed", "range", "luck" }
local STAT_BASELINES = {
    damage = 3.5,
    tps = 2.73,
    speed = 1.0,
    range = 6.5,
    luck = 2.0,
}

local BONUS_DAMAGE_MULT_PER_STACK = 0.15
local BONUS_TPS_PER_STACK = 0.75
local BONUS_SPEED_PER_STACK = 0.20
local BONUS_RANGE_TILES_PER_STACK = 1.5
local BONUS_LUCK_PER_STACK = 2.0

local ZERO_BONUS_SIG = "0,0,0,0,0"

local modRef = nil
local CompatRef = nil
local RegistryRef = nil
local SaveManagerRef = nil
local UtilsRef = defaultUtils

local lastSnapshots = {}
local lastPlayerTypes = {}
local lastReviveFrame = {}
local lastSyncedBonusSig = {}
local awaitingLazarus2Swap = {}
local fallbackRelicData = {}
local inDeathRing = false

local function isFinite(n)
    return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

local function logDebug(msg)
    if Isaac ~= nil and type(Isaac.DebugString) == "function" then
        pcall(Isaac.DebugString, "[ApexRelics:Lazarus] " .. tostring(msg))
    end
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

local function safeNumField(obj, fieldName, defaultVal)
    if obj == nil then
        return defaultVal
    end
    local ok, val = pcall(function()
        return obj[fieldName]
    end)
    if ok and isFinite(val) then
        return val
    end
    return defaultVal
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

local function isPlayerAlive(player)
    if player == nil or isCoopGhost(player) then
        return false
    end
    if type(player.IsDead) == "function" then
        local ok, dead = pcall(player.IsDead, player)
        if ok and dead == true then
            return false
        end
    end
    return true
end

local function hasShroud(player, allowDead)
    if player == nil or isPuppetPlayer(player) or isCoopGhost(player) then
        return false, nil
    end
    if not allowDead and not isPlayerAlive(player) then
        return false, nil
    end
    return getUtils().HasRelic(player, ShroudOfRebirth.Key, RegistryRef)
end

local function getEntityKey(player)
    return getUtils().GetEntityKey(player)
end

local function getSlotKey(player)
    if player ~= nil and SaveManagerRef ~= nil and type(SaveManagerRef.GetPlayerSlotKey) == "function" then
        local key = SaveManagerRef.GetPlayerSlotKey(player)
        if type(key) == "string" and key ~= "" then
            return key
        end
    end
    return "h:" .. tostring(getUtils().GetPtrHash(player))
end

local function getOrInitRelicData(player)
    local data = nil
    if player ~= nil and SaveManagerRef ~= nil and type(SaveManagerRef.GetRelicData) == "function" then
        local loaded = SaveManagerRef.GetRelicData(player, ShroudOfRebirth.Key)
        if type(loaded) == "table" then
            data = loaded
        end
    end
    if data == nil then
        local slotKey = getSlotKey(player)
        if type(fallbackRelicData[slotKey]) ~= "table" then
            fallbackRelicData[slotKey] = {}
        end
        data = fallbackRelicData[slotKey]
    end

    if type(data.shroudShieldReady) ~= "boolean" then
        data.shroudShieldReady = true
    end
    if type(data.rebirthBonuses) ~= "table" then
        data.rebirthBonuses = {
            damage = 0,
            tps = 0,
            speed = 0,
            range = 0,
            luck = 0,
        }
    else
        for i = 1, #STAT_ORDER do
            local key = STAT_ORDER[i]
            local raw = data.rebirthBonuses[key]
            if not isFinite(raw) or raw < 0 then
                data.rebirthBonuses[key] = 0
            else
                data.rebirthBonuses[key] = math.floor(raw)
            end
        end
    end

    return data
end

local function getBonusSignature(bonuses)
    if type(bonuses) ~= "table" then
        return ZERO_BONUS_SIG
    end
    return string.format(
        "%d,%d,%d,%d,%d",
        math.floor(bonuses.damage or 0),
        math.floor(bonuses.tps or 0),
        math.floor(bonuses.speed or 0),
        math.floor(bonuses.range or 0),
        math.floor(bonuses.luck or 0)
    )
end

local function getPlayerType(player)
    if player == nil or type(player.GetPlayerType) ~= "function" then
        return nil
    end
    local ok, pType = pcall(player.GetPlayerType, player)
    if ok and type(pType) == "number" then
        return pType
    end
    return nil
end

local function hasHolyMantle(player)
    if player == nil or type(player.GetEffects) ~= "function" then
        return false
    end
    if CollectibleType == nil or CollectibleType.COLLECTIBLE_HOLY_MANTLE == nil then
        return false
    end
    local okEff, effects = pcall(player.GetEffects, player)
    if not okEff or effects == nil then
        return false
    end
    if type(effects.GetCollectibleEffectNum) == "function" then
        local okNum, num = pcall(effects.GetCollectibleEffectNum, effects, CollectibleType.COLLECTIBLE_HOLY_MANTLE)
        if okNum and isFinite(num) then
            return num > 0
        end
    end
    if type(effects.HasCollectibleEffect) == "function" then
        local okHas, has = pcall(effects.HasCollectibleEffect, effects, CollectibleType.COLLECTIBLE_HOLY_MANTLE)
        if okHas and has == true then
            return true
        end
    end
    return false
end

local function isFakeDamage(flags)
    return type(flags) == "number"
        and DamageFlag ~= nil
        and DamageFlag.DAMAGE_FAKE ~= nil
        and (flags & DamageFlag.DAMAGE_FAKE) ~= 0
end

local function getEffectiveMaxHearts(player)
    if player ~= nil and type(player.GetEffectiveMaxHearts) == "function" then
        local ok, val = pcall(player.GetEffectiveMaxHearts, player)
        if ok and isFinite(val) then
            return val
        end
    end
    return safeNumMethod(player, "GetMaxHearts", 0)
end

local function makeEntityRef(entity)
    if type(_G.EntityRef) == "function" and entity ~= nil then
        local ok, ref = pcall(_G.EntityRef, entity)
        if ok and ref ~= nil then
            return ref
        end
    end
    return { Entity = entity }
end

local function cloneVec(pos)
    if pos == nil then
        return Vector(0, 0)
    end
    return Vector(pos.X or 0, pos.Y or 0)
end

local function snapshotRoomEntities()
    local snapshot = {}
    if Isaac == nil or type(Isaac.GetRoomEntities) ~= "function" then
        return snapshot
    end
    local okList, list = pcall(Isaac.GetRoomEntities)
    if okList and type(list) == "table" then
        for i = 1, #list do
            snapshot[i] = list[i]
        end
    end
    return snapshot
end

local function captureSnapshot(player)
    local maxFireDelay = safeNumField(player, "MaxFireDelay", DEFAULT_MAX_FIRE_DELAY)
    local tps = 30.0 / math.max(0.01, maxFireDelay + 1.0)
    local tearRange = safeNumField(player, "TearRange", 260.0)
    return {
        maxHearts = safeNumMethod(player, "GetMaxHearts", 0),
        damage = math.max(0, safeNumField(player, "Damage", 3.5)),
        tps = tps,
        speed = safeNumField(player, "MoveSpeed", 1.0),
        range = tearRange / RANGE_UNITS_PER_TILE,
        luck = safeNumField(player, "Luck", 0.0),
    }
end

local function refreshAllCaches(player)
    if player == nil or CacheFlag == nil or CacheFlag.CACHE_ALL == nil then
        return
    end
    if type(player.AddCacheFlags) == "function" and type(player.EvaluateItems) == "function" then
        player:AddCacheFlags(CacheFlag.CACHE_ALL)
        player:EvaluateItems()
    end
end

local function purifyingDeathRing(player)
    if inDeathRing then
        return false
    end
    local utils = getUtils()
    local center = cloneVec(player.Position)
    local ringDamage = math.max(0, safeNumField(player, "Damage", 3.5)) * DEATH_RING_DAMAGE_MULT + DEATH_RING_DAMAGE_FLAT
    local sourceRef = makeEntityRef(player)

    inDeathRing = true
    local ok, err = pcall(function()
        utils.ClearEnemyProjectiles(center, DEATH_RING_RADIUS)
        local snapshot = snapshotRoomEntities()
        for i = 1, #snapshot do
            local ent = snapshot[i]
            if utils.IsHostileEnemy(ent) and type(ent.TakeDamage) == "function" then
                local okPos, pos = pcall(function()
                    return ent.Position
                end)
                if okPos and pos ~= nil and type(pos.Distance) == "function" then
                    local okDist, dist = pcall(pos.Distance, pos, center)
                    if okDist and isFinite(dist) and dist <= DEATH_RING_RADIUS then
                        pcall(ent.TakeDamage, ent, ringDamage, 0, sourceRef, 0)
                    end
                end
            end
        end
    end)
    inDeathRing = false
    if not ok then
        logDebug("Purifying Death Ring error: " .. tostring(err))
    end

    if SoundEffect ~= nil and SoundEffect.SOUND_SUPERHOLY ~= nil then
        utils.PlaySound(SoundEffect.SOUND_SUPERHOLY, 0.9, 1.0)
    end
    return true
end

local function absorbHighestStat(player, snapshot)
    local data = getOrInitRelicData(player)
    local stat = ShroudOfRebirth.PickHighestStat(snapshot)
    data.rebirthBonuses[stat] = (data.rebirthBonuses[stat] or 0) + 1
    lastSyncedBonusSig[getEntityKey(player)] = getBonusSignature(data.rebirthBonuses)
    refreshAllCaches(player)
    return stat
end

local function handleRevival(player, fromCallback)
    local entKey = getEntityKey(player)
    local now = getFrameCount()
    if lastReviveFrame[entKey] == now then
        return false
    end
    lastReviveFrame[entKey] = now

    local preSnapshot = lastSnapshots[entKey] or captureSnapshot(player)
    local currentType = getPlayerType(player)
    if fromCallback == true and PlayerType ~= nil and currentType == PlayerType.PLAYER_LAZARUS then
        awaitingLazarus2Swap[entKey] = true
    elseif PlayerType ~= nil and currentType == PlayerType.PLAYER_LAZARUS2 then
        awaitingLazarus2Swap[entKey] = nil
    end
    if currentType ~= nil then
        lastPlayerTypes[entKey] = currentType
    end

    -- Restore 1 sacrificed red heart container (strictly capped to +2 MaxHearts / +2 Hearts).
    local currentMaxHearts = safeNumMethod(player, "GetMaxHearts", 0)
    if currentMaxHearts < (preSnapshot.maxHearts or 0) then
        if type(player.AddMaxHearts) == "function" then
            pcall(player.AddMaxHearts, player, 2, true)
        end
        if type(player.AddHearts) == "function" then
            pcall(player.AddHearts, player, 2)
        end
    end

    purifyingDeathRing(player)
    absorbHighestStat(player, preSnapshot)
    lastSnapshots[entKey] = captureSnapshot(player)
    return true
end

-- Pure testable helpers

function ShroudOfRebirth.PickHighestStat(snapshot)
    if type(snapshot) ~= "table" then
        return "damage"
    end
    local bestStat = "damage"
    local bestRatio = -math.huge
    for i = 1, #STAT_ORDER do
        local key = STAT_ORDER[i]
        local val = snapshot[key]
        local base = STAT_BASELINES[key]
        if isFinite(val) and base > 0 then
            local ratio = val / base
            if ratio > bestRatio then
                bestRatio = ratio
                bestStat = key
            end
        end
    end
    return bestStat
end

function ShroudOfRebirth.GetEffectiveTotalHp(player)
    if player == nil then
        return 0
    end
    local hearts = math.max(0, safeNumMethod(player, "GetHearts", 0))
    local soulHearts = math.max(0, safeNumMethod(player, "GetSoulHearts", 0))
    local boneHearts = math.max(0, safeNumMethod(player, "GetBoneHearts", 0))
    return hearts + soulHearts + boneHearts
end

-- Callbacks

local function onPostGameStarted(_, isContinued)
    inDeathRing = false
    lastReviveFrame = {}
    lastSyncedBonusSig = {}
    lastSnapshots = {}
    lastPlayerTypes = {}
    awaitingLazarus2Swap = {}
    if isContinued ~= true then
        fallbackRelicData = {}
    end
end

local function onPostNewLevel()
    local game = getGame()
    if not game or type(game.GetNumPlayers) ~= "function" or type(game.GetPlayer) ~= "function" then
        return
    end
    local count = game:GetNumPlayers()
    for i = 0, count - 1 do
        local p = game:GetPlayer(i)
        if hasShroud(p, false) then
            local data = getOrInitRelicData(p)
            data.shroudShieldReady = true
        end
    end
end

local function onPostAddCollectible(_, collectibleId, _charge, _firstTime, _slot, _varData, player)
    if player == nil or isPuppetPlayer(player) then
        return
    end
    if RegistryRef == nil or type(RegistryRef.GetByKey) ~= "function" then
        return
    end
    local def = RegistryRef.GetByKey(ShroudOfRebirth.Key)
    if def ~= nil and def.itemId == collectibleId then
        getOrInitRelicData(player)
    end
end

local function onPrePlayerTakeDmg(_, player, amount, damageFlags, _source, _countdown)
    if inDeathRing or not hasShroud(player, false) then
        return nil
    end
    if not isFinite(amount) or amount <= 0 or isFakeDamage(damageFlags) then
        return nil
    end
    if type(player.IsInvincible) == "function" then
        local okInv, inv = pcall(player.IsInvincible, player)
        if okInv and inv == true then
            return nil
        end
    end
    if type(player.GetDamageCooldown) == "function" then
        local okCd, cd = pcall(player.GetDamageCooldown, player)
        if okCd and isFinite(cd) and cd > 0 then
            return nil
        end
    end
    if hasHolyMantle(player) then
        return nil
    end
    if amount < ShroudOfRebirth.GetEffectiveTotalHp(player) then
        return nil
    end

    local data = getOrInitRelicData(player)
    if data.shroudShieldReady ~= true then
        return nil
    end

    local entKey = getEntityKey(player)
    local snapshot = lastSnapshots[entKey] or captureSnapshot(player)

    data.shroudShieldReady = false
    if type(player.SetMinDamageCooldown) == "function" then
        pcall(player.SetMinDamageCooldown, player, SHROUD_IFRAMES)
    end
    if getEffectiveMaxHearts(player) > 0 then
        if type(player.AddHearts) == "function" then
            pcall(player.AddHearts, player, 2)
        end
    elseif type(player.AddSoulHearts) == "function" then
        pcall(player.AddSoulHearts, player, 2)
    end

    purifyingDeathRing(player)
    absorbHighestStat(player, snapshot)
    lastSnapshots[entKey] = captureSnapshot(player)
    return false
end

local function onPostPlayerRevive(_, player)
    if inDeathRing or not hasShroud(player, true) then
        return
    end
    handleRevival(player, true)
end

local function onPostPeffectUpdate(_, player)
    local entKey = getEntityKey(player)
    if not hasShroud(player, true) then
        lastSnapshots[entKey] = nil
        lastPlayerTypes[entKey] = nil
        lastSyncedBonusSig[entKey] = nil
        awaitingLazarus2Swap[entKey] = nil
        return
    end
    -- Preserve pre-death snapshot/type state while the dying animation plays before revive completes.
    if not isPlayerAlive(player) then
        return
    end

    local data = getOrInitRelicData(player)
    local currentType = getPlayerType(player)
    local prevType = lastPlayerTypes[entKey]

    -- Fallback revival detection for PLAYER_LAZARUS -> PLAYER_LAZARUS2 if MC_POST_PLAYER_REVIVE was skipped.
    if PlayerType ~= nil
        and prevType == PlayerType.PLAYER_LAZARUS
        and currentType == PlayerType.PLAYER_LAZARUS2 then
        if awaitingLazarus2Swap[entKey] then
            awaitingLazarus2Swap[entKey] = nil
            lastPlayerTypes[entKey] = currentType
            lastSnapshots[entKey] = captureSnapshot(player)
        else
            handleRevival(player, false)
        end
    else
        -- Keep persisted rebirthBonuses synced after Save & Continue or Glowing Hourglass rollback.
        local currentSig = getBonusSignature(data.rebirthBonuses)
        local prevSig = lastSyncedBonusSig[entKey] or ZERO_BONUS_SIG
        if currentSig ~= prevSig then
            lastSyncedBonusSig[entKey] = currentSig
            refreshAllCaches(player)
        end
        if currentType ~= nil then
            lastPlayerTypes[entKey] = currentType
        end
        lastSnapshots[entKey] = captureSnapshot(player)
    end
end

local function onEvaluateCache(_, player, cacheFlag)
    if CacheFlag == nil or not hasShroud(player, true) then
        return
    end
    local data = getOrInitRelicData(player)
    local bonuses = data.rebirthBonuses
    if type(bonuses) ~= "table" then
        return
    end

    if cacheFlag == CacheFlag.CACHE_DAMAGE and (bonuses.damage or 0) > 0 then
        player.Damage = math.max(0, safeNumField(player, "Damage", 3.5)) * (1.0 + BONUS_DAMAGE_MULT_PER_STACK * bonuses.damage)
    elseif cacheFlag == CacheFlag.CACHE_FIREDELAY and (bonuses.tps or 0) > 0 then
        getUtils().AddFlatTears(player, BONUS_TPS_PER_STACK * bonuses.tps)
    elseif cacheFlag == CacheFlag.CACHE_SPEED and (bonuses.speed or 0) > 0 then
        local curSpeed = safeNumField(player, "MoveSpeed", 1.0)
        player.MoveSpeed = math.min(MAX_MOVE_SPEED, curSpeed + BONUS_SPEED_PER_STACK * bonuses.speed)
    elseif cacheFlag == CacheFlag.CACHE_RANGE and (bonuses.range or 0) > 0 then
        local curRange = safeNumField(player, "TearRange", 260.0)
        player.TearRange = curRange + (BONUS_RANGE_TILES_PER_STACK * RANGE_UNITS_PER_TILE) * bonuses.range
    elseif cacheFlag == CacheFlag.CACHE_LUCK and (bonuses.luck or 0) > 0 then
        local curLuck = safeNumField(player, "Luck", 0.0)
        player.Luck = curLuck + BONUS_LUCK_PER_STACK * bonuses.luck
    end
end

local function unregisterCallbacks(mod)
    if not mod or type(mod.RemoveCallback) ~= "function" then
        return
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    mod:RemoveCallback(ModCallbacks.MC_POST_NEW_LEVEL, onPostNewLevel)
    if hasCallback("MC_POST_ADD_COLLECTIBLE") then
        mod:RemoveCallback(ModCallbacks.MC_POST_ADD_COLLECTIBLE, onPostAddCollectible)
    end
    if hasCallback("MC_PRE_PLAYER_TAKE_DMG") then
        mod:RemoveCallback(ModCallbacks.MC_PRE_PLAYER_TAKE_DMG, onPrePlayerTakeDmg)
    end
    if hasCallback("MC_POST_PLAYER_REVIVE") then
        mod:RemoveCallback(ModCallbacks.MC_POST_PLAYER_REVIVE, onPostPlayerRevive)
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    mod:RemoveCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
end

function ShroudOfRebirth.Init(mod, ctx)
    if modRef ~= nil then
        unregisterCallbacks(modRef)
    end

    modRef = mod
    CompatRef = ctx and ctx.Compat or nil
    RegistryRef = ctx and ctx.Registry or nil
    SaveManagerRef = ctx and ctx.SaveManager or nil
    UtilsRef = (ctx and ctx.Utils) or defaultUtils

    lastSnapshots = {}
    lastPlayerTypes = {}
    lastReviveFrame = {}
    lastSyncedBonusSig = {}
    awaitingLazarus2Swap = {}
    fallbackRelicData = {}
    inDeathRing = false

    if not modRef or type(modRef.AddCallback) ~= "function" then
        return
    end

    modRef:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_LEVEL, onPostNewLevel)
    if hasCallback("MC_POST_ADD_COLLECTIBLE") then
        modRef:AddCallback(ModCallbacks.MC_POST_ADD_COLLECTIBLE, onPostAddCollectible)
    end
    if hasCallback("MC_PRE_PLAYER_TAKE_DMG") then
        modRef:AddCallback(ModCallbacks.MC_PRE_PLAYER_TAKE_DMG, onPrePlayerTakeDmg)
    end
    if hasCallback("MC_POST_PLAYER_REVIVE") then
        modRef:AddCallback(ModCallbacks.MC_POST_PLAYER_REVIVE, onPostPlayerRevive)
    end
    modRef:AddCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    modRef:AddCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
end

return ShroudOfRebirth