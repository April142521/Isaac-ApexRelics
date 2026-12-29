-- #19 Tainted Magdalene Q5 Relic: Ardour's Embrace (炽爱抱拥)
-- Hug melee damage scales massively with total red hearts (including decaying
-- temporary hearts) via native MC_ENTITY_TAKE_DMG return modification. Hug
-- impacts extend i-frames (>= 45f) and unleash a Heartbreak Shockwave whose
-- radius and damage grow with decaying red hearts, clearing enemy shots via
-- Remove() and blasting nearby foes without recursion. Decaying hearts also
-- boost MoveSpeed. Cumulative damage against Bosses or high-HP enemies shakes
-- loose temporary half red hearts (Timeout = 90).

local defaultUtils = require("scripts.core.utils")

local ArdoursEmbrace = {
    Key = "t_magdalene",
}

local HUG_MULT_PER_HEART = 0.25
local MAX_HUG_BONUS_MULT = 2.5
local BASE_HUG_REACH = 48.0
local REACH_PER_DECAYING_HALF = 8.0
local MAX_DECAYING_SCALING_HALVES = 10

local BASE_SHOCKWAVE_RADIUS = 75.0
local SHOCKWAVE_RADIUS_PER_DECAYING = 10.0
local SHOCKWAVE_BULLET_RATIO = 0.85
local SHOCKWAVE_COOLDOWN = 48
local EXTENDED_IFRAMES = 45
local CLOSE_MELEE_FALLBACK_RADIUS = 54.0

local SPEED_PER_DECAYING_HALF = 0.04
local MAX_DECAYING_SPEED_BONUS = 0.40
local MAX_MOVE_SPEED = 2.0

local HIGH_HP_MIN_THRESHOLD = 60.0
local BOSS_SHAKE_RATIO = 0.14
local BOSS_SHAKE_MIN = 35.0
local BOSS_SHAKE_MAX = 110.0
local HIGH_HP_SHAKE_RATIO = 0.45
local HEART_DROP_COOLDOWN = 18
local MAX_DROPS_PER_HIT = 2
local TEMP_HEART_TIMEOUT = 90

local modRef = nil
local CompatRef = nil
local RegistryRef = nil
local SaveManagerRef = nil
local UtilsRef = defaultUtils

local gameStarted = false
local inShockwave = false
local lastDecayingCount = {}
local lastShockwaveFrame = {}
local lastIframesFrame = {}
local preCollisionVulnerable = {}
local enemyDamageAccum = {}
local lastEnemyDropFrame = {}

local function isFinite(n)
    return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

local function getUtils()
    return UtilsRef or defaultUtils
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

local function hasArdour(player)
    if player == nil or isPuppetPlayer(player) or isCoopGhost(player) then
        return false, nil
    end
    return getUtils().HasRelic(player, ArdoursEmbrace.Key, RegistryRef)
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

local function makeEntityRef(entity)
    return getUtils().MakeEntityRef(entity)
end

local function getTotalRedHalfHearts(player)
    if player == nil or type(player.GetHearts) ~= "function" then
        return 0
    end
    local ok, hearts = pcall(player.GetHearts, player)
    if ok and isFinite(hearts) then
        return math.max(0, math.floor(hearts))
    end
    return 0
end

local function hasBirthright(player)
    if player == nil or CollectibleType == nil or CollectibleType.COLLECTIBLE_BIRTHRIGHT == nil then
        return false
    end
    if type(player.HasCollectible) ~= "function" then
        return false
    end
    local ok, has = pcall(player.HasCollectible, player, CollectibleType.COLLECTIBLE_BIRTHRIGHT)
    return ok and has == true
end

local function isNonMeleeFlag(damageFlags)
    if type(damageFlags) ~= "number" or DamageFlag == nil then
        return false
    end
    local mask = 0
    if DamageFlag.DAMAGE_LASER ~= nil then mask = mask | DamageFlag.DAMAGE_LASER end
    if DamageFlag.DAMAGE_EXPLOSION ~= nil then mask = mask | DamageFlag.DAMAGE_EXPLOSION end
    if DamageFlag.DAMAGE_FIRE ~= nil then mask = mask | DamageFlag.DAMAGE_FIRE end
    if DamageFlag.DAMAGE_POISON_BURN ~= nil then mask = mask | DamageFlag.DAMAGE_POISON_BURN end
    if DamageFlag.DAMAGE_ACID ~= nil then mask = mask | DamageFlag.DAMAGE_ACID end
    if DamageFlag.DAMAGE_FAKE ~= nil then mask = mask | DamageFlag.DAMAGE_FAKE end
    return (damageFlags & mask) ~= 0
end

local function isDirectPlayerEntity(entity)
    if entity == nil or type(entity.ToPlayer) ~= "function" then
        return nil
    end
    local ok, p = pcall(entity.ToPlayer, entity)
    if ok and p ~= nil then
        return p
    end
    return nil
end

local function snapshotHostileEnemies()
    local foes = {}
    if Isaac == nil or type(Isaac.GetRoomEntities) ~= "function" then
        return foes
    end
    local utils = getUtils()
    local okList, list = pcall(Isaac.GetRoomEntities)
    if not okList or type(list) ~= "table" then
        return foes
    end
    for i = 1, #list do
        local ent = list[i]
        if utils.IsHostileEnemy(ent) then
            foes[#foes + 1] = ent
        end
    end
    return foes
end

local function grantExtendedIframes(player)
    if player == nil or type(player.SetMinDamageCooldown) ~= "function" then
        return false
    end
    local now = getFrameCount()
    local slotKey = getSlotKey(player)
    if now < (lastIframesFrame[slotKey] or -999) + SHOCKWAVE_COOLDOWN then
        return false
    end
    lastIframesFrame[slotKey] = now
    pcall(player.SetMinDamageCooldown, player, EXTENDED_IFRAMES)
    return true
end

local function triggerHeartbreakShockwave(player, excludeEnemyKey)
    if inShockwave or player == nil then
        return false
    end
    local now = getFrameCount()
    local slotKey = getSlotKey(player)
    if now < (lastShockwaveFrame[slotKey] or -999) + SHOCKWAVE_COOLDOWN then
        return false
    end
    lastShockwaveFrame[slotKey] = now

    local utils = getUtils()
    local decaying = ArdoursEmbrace.GetDecayingHalfHearts(player)
    local radius = ArdoursEmbrace.GetShockwaveRadius(decaying)
    local center = player.Position or Vector(320, 280)
    local baseDmg = math.max(1.0, isFinite(player.Damage) and player.Damage or 3.5)
    local shockDmg = baseDmg * (1.2 + math.min(MAX_DECAYING_SCALING_HALVES, decaying) * 0.12)

    inShockwave = true
    pcall(function()
        utils.ClearEnemyProjectiles(center, radius * SHOCKWAVE_BULLET_RATIO)
        local foes = snapshotHostileEnemies()
        local srcRef = makeEntityRef(player)
        for i = 1, #foes do
            local foe = foes[i]
            local foeKey = utils.GetEntityKey(foe)
            if foeKey ~= excludeEnemyKey and foe.Position ~= nil
                and foe.Position:Distance(center) <= radius
                and type(foe.TakeDamage) == "function" then
                pcall(foe.TakeDamage, foe, shockDmg, 0, srcRef, 0)
            end
        end
        if Isaac ~= nil and type(Isaac.Spawn) == "function" and EffectVariant ~= nil and EffectVariant.BLOOD_EXPLOSION ~= nil then
            pcall(Isaac.Spawn, EntityType.ENTITY_EFFECT, EffectVariant.BLOOD_EXPLOSION, 0, center, Vector(0, 0), player)
        end
    end)
    inShockwave = false

    if SoundEffect ~= nil and SoundEffect.SOUND_MEAT_IMPACTS ~= nil then
        utils.PlaySound(SoundEffect.SOUND_MEAT_IMPACTS, 0.85, 1.05)
    end
    return true
end

local function spawnTempRedHeart(enemyPos, player, dropIdx)
    if Isaac == nil or type(Isaac.Spawn) ~= "function" or PickupVariant == nil then
        return nil
    end
    local heartSub = (HeartSubType ~= nil and HeartSubType.HEART_HALF) or 2
    local origin = enemyPos or (player and player.Position) or Vector(320, 280)
    local dir = Vector(1, 0)
    if player ~= nil and player.Position ~= nil and origin ~= nil then
        local diff = origin - player.Position
        if diff:LengthSquared() > 0.01 then
            dir = diff:Normalized()
        end
    end
    if type(dir.Rotated) == "function" then
        dir = dir:Rotated(dropIdx == 1 and 25 or -25)
    end
    local okSpawn, ent = pcall(Isaac.Spawn, EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_HEART, heartSub, origin, dir * 3.5, player)
    if not okSpawn or ent == nil then
        return nil
    end
    local pickup = (type(ent.ToPickup) == "function" and ent:ToPickup()) or ent
    pcall(function()
        pickup.Timeout = TEMP_HEART_TIMEOUT
    end)
    return pickup
end

local function processBossHeartShake(entity, amount, source, extraSource)
    if entity == nil or not isFinite(amount) or amount <= 0 then
        return
    end
    local utils = getUtils()
    if type(entity.ToNPC) ~= "function" then
        return
    end
    local okNpc, npc = pcall(entity.ToNPC, entity)
    if not okNpc or npc == nil then
        return
    end
    if EntityFlag ~= nil and EntityFlag.FLAG_FRIENDLY ~= nil
        and type(npc.HasEntityFlags) == "function" and npc:HasEntityFlags(EntityFlag.FLAG_FRIENDLY) then
        return
    end

    local attacker = nil
    if source ~= nil and source.Entity ~= nil then
        attacker = utils.ResolveOwnerPlayer(source.Entity)
    end
    if attacker == nil and extraSource ~= nil then
        local extraEnt = (type(extraSource) == "table" and extraSource.Entity) or extraSource
        attacker = utils.ResolveOwnerPlayer(extraEnt)
    end
    if not hasArdour(attacker) then
        return
    end

    local isBoss = (type(npc.IsBoss) == "function" and npc:IsBoss() == true)
    local maxHp = isFinite(npc.MaxHitPoints) and npc.MaxHitPoints or 0
    if not isBoss and maxHp < HIGH_HP_MIN_THRESHOLD then
        return
    end

    local threshold = isBoss
        and math.max(BOSS_SHAKE_MIN, math.min(BOSS_SHAKE_MAX, maxHp * BOSS_SHAKE_RATIO))
        or math.max(BOSS_SHAKE_MIN, maxHp * HIGH_HP_SHAKE_RATIO)

    local eKey = utils.GetEntityKey(npc)
    local accum = (enemyDamageAccum[eKey] or 0) + amount
    local now = getFrameCount()
    local drops = 0

    if accum >= threshold and now >= (lastEnemyDropFrame[eKey] or -999) + HEART_DROP_COOLDOWN then
        while accum >= threshold and drops < MAX_DROPS_PER_HIT do
            accum = accum - threshold
            drops = drops + 1
            spawnTempRedHeart(npc.Position, attacker, drops)
        end
        if drops > 0 then
            lastEnemyDropFrame[eKey] = now
            if SoundEffect ~= nil and SoundEffect.SOUND_HEARTIN ~= nil then
                utils.PlaySound(SoundEffect.SOUND_HEARTIN, 0.75, 1.1)
            end
        end
    end
    enemyDamageAccum[eKey] = accum
end

local function isPlayerAlreadyInvulnerable(player)
    if player == nil then
        return true
    end
    if type(player.IsInvincible) == "function" then
        local okInv, inv = pcall(player.IsInvincible, player)
        if okInv and inv == true then
            return true
        end
    end
    if type(player.GetDamageCooldown) == "function" then
        local okCd, cd = pcall(player.GetDamageCooldown, player)
        if okCd and isFinite(cd) and cd > 0 then
            return true
        end
    end
    return false
end

local function hasActivePlayerKnife(player)
    if player == nil or Isaac == nil or type(Isaac.FindByType) ~= "function" then
        return false
    end
    local utils = getUtils()
    local pKey = utils.GetEntityKey(player)
    local knifeType = (EntityType ~= nil and EntityType.ENTITY_KNIFE) or 8
    local knives = Isaac.FindByType(knifeType) or {}
    for i = 1, #knives do
        local k = knives[i]
        if k ~= nil and (type(k.Exists) ~= "function" or k:Exists()) then
            local owner = utils.ResolveOwnerPlayer(k)
            if owner ~= nil and utils.GetEntityKey(owner) == pKey then
                local swinging = (type(k.GetIsSwinging) == "function" and k:GetIsSwinging() == true)
                local flying = (type(k.IsFlying) == "function" and k:IsFlying() == true)
                if swinging or flying then
                    return true
                end
            end
        end
    end
    return false
end

local function resetRoomState()
    inShockwave = false
    lastShockwaveFrame = {}
    lastIframesFrame = {}
    preCollisionVulnerable = {}
    enemyDamageAccum = {}
    lastEnemyDropFrame = {}
end

-- Pure testable helpers

function ArdoursEmbrace.GetDecayingHalfHearts(player)
    local total = getTotalRedHalfHearts(player)
    local perm = hasBirthright(player) and 6 or 4
    return math.max(0, total - perm)
end

function ArdoursEmbrace.GetHugDamageMult(totalRedHalfHearts)
    if not isFinite(totalRedHalfHearts) or totalRedHalfHearts <= 0 then
        return 1.0
    end
    local bonus = math.min(MAX_HUG_BONUS_MULT, (totalRedHalfHearts / 2.0) * HUG_MULT_PER_HEART)
    return 1.0 + bonus
end

function ArdoursEmbrace.GetHugReach(decayingHalfHearts)
    local dec = isFinite(decayingHalfHearts) and math.max(0, math.min(MAX_DECAYING_SCALING_HALVES, math.floor(decayingHalfHearts))) or 0
    return BASE_HUG_REACH + dec * REACH_PER_DECAYING_HALF
end

function ArdoursEmbrace.GetShockwaveRadius(decayingHalfHearts)
    local dec = isFinite(decayingHalfHearts) and math.max(0, math.min(MAX_DECAYING_SCALING_HALVES, math.floor(decayingHalfHearts))) or 0
    return BASE_SHOCKWAVE_RADIUS + dec * SHOCKWAVE_RADIUS_PER_DECAYING
end

-- Callbacks

local function onPostGameStarted()
    gameStarted = true
    lastDecayingCount = {}
    resetRoomState()
end

local function onPreGameExit()
    gameStarted = false
    lastDecayingCount = {}
    resetRoomState()
end

local function onPostNewRoom()
    resetRoomState()
end

local function onPrePlayerCollision(_, player, collider)
    if inShockwave or not hasArdour(player) then
        return nil
    end
    local utils = getUtils()
    if not utils.IsHostileEnemy(collider) then
        return nil
    end
    -- NEVER grant i-frames in MC_PRE_PLAYER_COLLISION (would pre-empt vanilla contact/hug damage);
    -- record vulnerability + colliderKey so MC_POST_PLAYER_COLLISION still grants extended i-frames
    -- even if a boosted hug one-shots the enemy before MC_POST_PLAYER_COLLISION fires.
    preCollisionVulnerable[utils.GetEntityKey(player)] = {
        frame = getFrameCount(),
        colliderKey = utils.GetEntityKey(collider),
        vulnerable = not isPlayerAlreadyInvulnerable(player),
    }
    return nil
end

local function onPostPlayerCollision(_, player, collider)
    if inShockwave or collider == nil or not hasArdour(player) then
        return
    end
    local utils = getUtils()
    local pKey = utils.GetEntityKey(player)
    local cKey = utils.GetEntityKey(collider)
    local snap = preCollisionVulnerable[pKey]
    local matchedPreSnap = (snap ~= nil and snap.frame == getFrameCount() and snap.colliderKey == cKey)
    if matchedPreSnap then
        preCollisionVulnerable[pKey] = nil
    elseif not utils.IsHostileEnemy(collider) then
        return
    end
    local wasVulnerable = false
    if matchedPreSnap then
        wasVulnerable = (snap.vulnerable == true)
    else
        wasVulnerable = not isPlayerAlreadyInvulnerable(player)
    end
    if wasVulnerable then
        grantExtendedIframes(player)
        triggerHeartbreakShockwave(player, cKey)
    end
end

local function onEntityTakeDmg(_, entity, amount, damageFlags, source, _countdown, extraSource)
    if inShockwave or entity == nil or not isFinite(amount) or amount <= 0 then
        return nil
    end
    local utils = getUtils()
    if not utils.IsHostileEnemy(entity) then
        return nil
    end
    if source == nil or source.Entity == nil then
        return nil
    end

    local player = isDirectPlayerEntity(source.Entity)
    if player == nil or not hasArdour(player) then
        return nil
    end

    -- Reject non-melee extra sources (e.g. lasers/tears whose source.Entity is player)
    if extraSource ~= nil then
        local extraEnt = (type(extraSource) == "table" and extraSource.Entity) or extraSource
        if extraEnt ~= nil and isDirectPlayerEntity(extraEnt) == nil then
            return nil
        end
    end

    local isTempHeartHug = (DamageFlag ~= nil and DamageFlag.DAMAGE_SPAWN_TEMP_HEART ~= nil
        and type(damageFlags) == "number"
        and (damageFlags & DamageFlag.DAMAGE_SPAWN_TEMP_HEART) ~= 0)
    local isCloseMelee = false
    if not isTempHeartHug and not isNonMeleeFlag(damageFlags) and not hasActivePlayerKnife(player) then
        if player.Position ~= nil and entity.Position ~= nil
            and player.Position:Distance(entity.Position) <= CLOSE_MELEE_FALLBACK_RADIUS then
            isCloseMelee = true
        end
    end

    if not isTempHeartHug and not isCloseMelee then
        return nil
    end

    local mult = ArdoursEmbrace.GetHugDamageMult(getTotalRedHalfHearts(player))
    local scaled = amount * mult
    -- Never mutate player i-frames inside MC_ENTITY_TAKE_DMG when MC_POST_PLAYER_COLLISION is active;
    -- only grant fallback i-frames on non-REPENTOGON builds lacking MC_POST_PLAYER_COLLISION.
    triggerHeartbreakShockwave(player, utils.GetEntityKey(entity))
    if not hasCallback("MC_POST_PLAYER_COLLISION") and not isPlayerAlreadyInvulnerable(player) then
        grantExtendedIframes(player)
    end

    if not hasCallback("MC_POST_ENTITY_TAKE_DMG") then
        processBossHeartShake(entity, scaled, source, extraSource)
    end

    if mult > 1.0 then
        return { Damage = scaled }
    end
    return nil
end

local function onPostEntityTakeDmg(_, entity, amount, _damageFlags, source, _countdown, extraSource)
    processBossHeartShake(entity, amount, source, extraSource)
end

local function onPostNpcDeath(_, npc)
    if npc == nil then
        return
    end
    local eKey = getUtils().GetEntityKey(npc)
    enemyDamageAccum[eKey] = nil
    lastEnemyDropFrame[eKey] = nil
end

local function onPostPeffectUpdate(_, player)
    if not hasArdour(player) then
        return
    end
    local key = getUtils().GetEntityKey(player)
    local decaying = ArdoursEmbrace.GetDecayingHalfHearts(player)
    if lastDecayingCount[key] ~= decaying then
        lastDecayingCount[key] = decaying
        if CacheFlag ~= nil and CacheFlag.CACHE_SPEED ~= nil
            and type(player.AddCacheFlags) == "function" and type(player.EvaluateItems) == "function" then
            player:AddCacheFlags(CacheFlag.CACHE_SPEED)
            player:EvaluateItems()
        end
    end
end

local function onEvaluateCache(_, player, cacheFlag)
    if CacheFlag == nil or cacheFlag ~= CacheFlag.CACHE_SPEED then
        return
    end
    if not hasArdour(player) then
        return
    end
    local decaying = ArdoursEmbrace.GetDecayingHalfHearts(player)
    if decaying <= 0 then
        return
    end
    local bonus = math.min(MAX_DECAYING_SPEED_BONUS, decaying * SPEED_PER_DECAYING_HALF)
    local cur = isFinite(player.MoveSpeed) and player.MoveSpeed or 1.0
    player.MoveSpeed = math.max(cur, math.min(MAX_MOVE_SPEED, cur + bonus))
end

local function unregisterCallbacks(mod)
    if not mod or type(mod.RemoveCallback) ~= "function" then
        return
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    mod:RemoveCallback(ModCallbacks.MC_PRE_GAME_EXIT, onPreGameExit)
    mod:RemoveCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    mod:RemoveCallback(ModCallbacks.MC_PRE_PLAYER_COLLISION, onPrePlayerCollision)
    if hasCallback("MC_POST_PLAYER_COLLISION") then
        mod:RemoveCallback(ModCallbacks.MC_POST_PLAYER_COLLISION, onPostPlayerCollision)
    end
    mod:RemoveCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, onEntityTakeDmg)
    if hasCallback("MC_POST_ENTITY_TAKE_DMG") then
        mod:RemoveCallback(ModCallbacks.MC_POST_ENTITY_TAKE_DMG, onPostEntityTakeDmg)
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_NPC_DEATH, onPostNpcDeath)
    mod:RemoveCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    mod:RemoveCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
end

function ArdoursEmbrace.Init(mod, ctx)
    if modRef ~= nil then
        unregisterCallbacks(modRef)
    end

    modRef = mod
    CompatRef = ctx and ctx.Compat or nil
    RegistryRef = ctx and ctx.Registry or nil
    SaveManagerRef = ctx and ctx.SaveManager or nil
    UtilsRef = (ctx and ctx.Utils) or defaultUtils

    gameStarted = false
    lastDecayingCount = {}
    resetRoomState()

    if not modRef or type(modRef.AddCallback) ~= "function" then
        return
    end

    modRef:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    modRef:AddCallback(ModCallbacks.MC_PRE_GAME_EXIT, onPreGameExit)
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    modRef:AddCallback(ModCallbacks.MC_PRE_PLAYER_COLLISION, onPrePlayerCollision)
    if hasCallback("MC_POST_PLAYER_COLLISION") then
        modRef:AddCallback(ModCallbacks.MC_POST_PLAYER_COLLISION, onPostPlayerCollision)
    end
    modRef:AddCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, onEntityTakeDmg)
    if hasCallback("MC_POST_ENTITY_TAKE_DMG") then
        modRef:AddCallback(ModCallbacks.MC_POST_ENTITY_TAKE_DMG, onPostEntityTakeDmg)
    end
    modRef:AddCallback(ModCallbacks.MC_POST_NPC_DEATH, onPostNpcDeath)
    modRef:AddCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    modRef:AddCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
end

return ArdoursEmbrace
