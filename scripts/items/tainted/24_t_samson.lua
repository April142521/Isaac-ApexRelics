-- #24 Tainted Samson Q5 Relic: Berserker's Jawbone (狂战士之骸)
-- Detects Berserk via COLLECTIBLE_BERSERK (704) / NullItemID.ID_BERSERK_SAMSON (103)
-- and Donkey Jawbone (KnifeVariant.DONKEY_JAWBONE / BERSERK_CLUB = 3) swings/throws
-- via MC_POST_KNIFE_UPDATE + MC_POST_KNIFE_INIT edge detection. Every 3rd Berserk
-- strike unleashes a 600px room-piercing Crimson Wave (clears shots within 52px via
-- Remove(), deals 2.8x + FLAG_BLEED_OUT + radius-65 0.9x bleed burst). Entering
-- Berserk grants 1 Poise Shield (ignores DAMAGE_FAKE / IsInvincible / i-frames).
-- Outside Berserk, every 2nd tear launches a piercing airborne BONE shard. Exiting
-- Berserk permanently banks kill bonuses into SaveManager and lowers next threshold.

local defaultUtils = require("scripts.core.utils")

local BerserkersJawbone = {
    Key = "t_samson",
}

local STRIKE_DEBOUNCE = 8
local WAVE_STRIKE_INTERVAL = 3
local WAVE_LENGTH = 600.0
local WAVE_HIT_WIDTH = 46.0
local WAVE_BULLET_WIDTH = 52.0
local WAVE_DMG_MULT = 2.8
local BLEED_BURST_RADIUS = 65.0
local BLEED_BURST_DMG_MULT = 0.9

local POISE_IFRAMES = 45
local POISE_BULLET_RADIUS = 80.0

local SHARD_INTERVAL = 2
local SHARD_DMG_MULT = 0.55

local PERM_DMG_PER_KILL = 0.18
local MAX_PERM_DMG = 18.0
local PERM_TPS_PER_KILL = 0.06
local MAX_PERM_TPS = 3.5
local MAX_RAGE_STACKS = 10
local BASE_BERSERK_THRESHOLD = 110.0
local THRESHOLD_REDUCE_PER_STACK = 8.0
local MIN_BERSERK_THRESHOLD = 25.0

local modRef = nil
local CompatRef = nil
local RegistryRef = nil
local SaveManagerRef = nil
local UtilsRef = defaultUtils

local gameStarted = false
local continueInitPending = false
local continueInitDone = {}
local inJawboneWave = false
local inAutoBerserk = false
local wasBerserkMap = {}
local poiseShield = {}
local berserkKills = {}
local berserkStrikeCount = {}
local lastStrikeFrame = {}
local nonBerserkTearCount = {}
local nonBerserkDmgAccum = {}
local prevKnifeSwinging = {}
local prevKnifeFlying = {}
local countedKillKeys = {}
local lastSyncedSig = {}
local fallbackRelicData = {}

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

local function hasJawbone(player)
    if player == nil or isPuppetPlayer(player) or isCoopGhost(player) then
        return false, nil
    end
    return getUtils().HasRelic(player, BerserkersJawbone.Key, RegistryRef)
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
        local loaded = SaveManagerRef.GetRelicData(player, BerserkersJawbone.Key)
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
    if not isFinite(data.permDamage) or data.permDamage < 0 then
        data.permDamage = 0.0
    else
        data.permDamage = math.min(MAX_PERM_DMG, data.permDamage)
    end
    if not isFinite(data.permTps) or data.permTps < 0 then
        data.permTps = 0.0
    else
        data.permTps = math.min(MAX_PERM_TPS, data.permTps)
    end
    if not isFinite(data.rageAccelerateStacks) or data.rageAccelerateStacks < 0 then
        data.rageAccelerateStacks = 0
    else
        data.rageAccelerateStacks = math.min(MAX_RAGE_STACKS, math.floor(data.rageAccelerateStacks))
    end
    return data
end

local function isBerserkActive(player)
    if player == nil or type(player.GetEffects) ~= "function" then
        return false
    end
    local okEff, effects = pcall(player.GetEffects, player)
    if not okEff or effects == nil then
        return false
    end
    if CollectibleType ~= nil and CollectibleType.COLLECTIBLE_BERSERK ~= nil
        and type(effects.HasCollectibleEffect) == "function" then
        local okCol, hasCol = pcall(effects.HasCollectibleEffect, effects, CollectibleType.COLLECTIBLE_BERSERK)
        if okCol and hasCol == true then
            return true
        end
    end
    if NullItemID ~= nil and NullItemID.ID_BERSERK_SAMSON ~= nil
        and type(effects.HasNullEffect) == "function" then
        local okNull, hasNull = pcall(effects.HasNullEffect, effects, NullItemID.ID_BERSERK_SAMSON)
        if okNull and hasNull == true then
            return true
        end
    end
    return false
end

local function isJawboneVariant(variant)
    local jawbone = (KnifeVariant ~= nil and (KnifeVariant.DONKEY_JAWBONE or KnifeVariant.BERSERK_CLUB)) or 3
    return variant == jawbone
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

local function isFakeDamage(flags)
    return type(flags) == "number"
        and DamageFlag ~= nil
        and DamageFlag.DAMAGE_FAKE ~= nil
        and (flags & DamageFlag.DAMAGE_FAKE) ~= 0
end

local function refreshPermCache(player)
    if player == nil or CacheFlag == nil then
        return
    end
    if type(player.AddCacheFlags) == "function" and type(player.EvaluateItems) == "function" then
        player:AddCacheFlags(CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_FIREDELAY)
        player:EvaluateItems()
    end
end

local function resolveWaveDirection(player, knife)
    if knife ~= nil and knife.Velocity ~= nil and knife.Velocity:LengthSquared() > 0.25 then
        return knife.Velocity:Normalized()
    end
    if player ~= nil and type(player.GetAimDirection) == "function" then
        local okAim, aim = pcall(player.GetAimDirection, player)
        if okAim and aim ~= nil and aim:LengthSquared() > 0.01 then
            return aim:Normalized()
        end
    end
    if knife ~= nil and isFinite(knife.Rotation) and Vector ~= nil and type(Vector.FromAngle) == "function" then
        return Vector.FromAngle(knife.Rotation)
    end
    return Vector(1, 0)
end

local function clearProjectilesAlongRay(origin, rayEnd, halfWidth)
    if Isaac == nil or type(Isaac.GetRoomEntities) ~= "function" then
        return 0
    end
    local okList, list = pcall(Isaac.GetRoomEntities)
    if not okList or type(list) ~= "table" then
        return 0
    end
    local snapshot = {}
    for i = 1, #list do
        snapshot[i] = list[i]
    end
    local utils = getUtils()
    local projType = (EntityType ~= nil and EntityType.ENTITY_PROJECTILE) or 9
    local friendlyFlag = EntityFlag ~= nil and EntityFlag.FLAG_FRIENDLY or nil
    local cantHitFlag = ProjectileFlags ~= nil and ProjectileFlags.CANT_HIT_PLAYER or nil
    local removed = 0

    for i = 1, #snapshot do
        local ent = snapshot[i]
        if ent ~= nil and ent.Type == projType and (type(ent.Exists) ~= "function" or ent:Exists()) then
            local skip = false
            if friendlyFlag ~= nil and type(ent.HasEntityFlags) == "function" and ent:HasEntityFlags(friendlyFlag) then
                skip = true
            elseif cantHitFlag ~= nil and type(ent.HasProjectileFlags) == "function" and ent:HasProjectileFlags(cantHitFlag) then
                skip = true
            end
            if not skip and ent.Position ~= nil then
                local dist = utils.PointToSegmentDistance(ent.Position, origin, rayEnd)
                if dist <= halfWidth and type(ent.Remove) == "function" then
                    if pcall(ent.Remove, ent) then
                        removed = removed + 1
                    end
                end
            end
        end
    end
    return removed
end

local function unleashCrimsonWave(player, knife)
    if inJawboneWave or player == nil then
        return
    end
    local utils = getUtils()
    local origin = player.Position or Vector(320, 280)
    local dir = resolveWaveDirection(player, knife)
    local rayEnd = Vector(origin.X + dir.X * WAVE_LENGTH, origin.Y + dir.Y * WAVE_LENGTH)
    local baseDmg = math.max(1.0, isFinite(player.Damage) and player.Damage or 3.5)
    local waveDmg = baseDmg * WAVE_DMG_MULT
    local splashDmg = baseDmg * BLEED_BURST_DMG_MULT
    local srcRef = makeEntityRef(player)

    inJawboneWave = true
    pcall(function()
        clearProjectilesAlongRay(origin, rayEnd, WAVE_BULLET_WIDTH)

        local foes = {}
        if Isaac ~= nil and type(Isaac.GetRoomEntities) == "function" then
            local okList, list = pcall(Isaac.GetRoomEntities)
            if okList and type(list) == "table" then
                for i = 1, #list do
                    if utils.IsHostileEnemy(list[i]) then
                        foes[#foes + 1] = list[i]
                    end
                end
            end
        end

        local struckKeys = {}
        local struckPositions = {}
        for i = 1, #foes do
            local foe = foes[i]
            if foe.Position ~= nil and utils.PointToSegmentDistance(foe.Position, origin, rayEnd) <= WAVE_HIT_WIDTH then
                local fKey = utils.GetEntityKey(foe)
                struckKeys[fKey] = true
                struckPositions[#struckPositions + 1] = Vector(foe.Position.X, foe.Position.Y)
                if EntityFlag ~= nil and EntityFlag.FLAG_BLEED_OUT ~= nil and type(foe.AddEntityFlags) == "function" then
                    pcall(foe.AddEntityFlags, foe, EntityFlag.FLAG_BLEED_OUT)
                end
                if type(foe.TakeDamage) == "function" then
                    pcall(foe.TakeDamage, foe, waveDmg, 0, srcRef, 0)
                end
                if Isaac ~= nil and type(Isaac.Spawn) == "function" and EffectVariant ~= nil and EffectVariant.BLOOD_EXPLOSION ~= nil then
                    pcall(Isaac.Spawn, EntityType.ENTITY_EFFECT, EffectVariant.BLOOD_EXPLOSION, 0, foe.Position, Vector(0, 0), player)
                end
            end
        end

        -- Bleed burst splash around each struck enemy (each bystander hit at most once)
        local splashedKeys = {}
        for s = 1, #struckPositions do
            local center = struckPositions[s]
            for i = 1, #foes do
                local foe = foes[i]
                local fKey = utils.GetEntityKey(foe)
                if not struckKeys[fKey] and not splashedKeys[fKey] and utils.IsHostileEnemy(foe)
                    and foe.Position ~= nil and foe.Position:Distance(center) <= BLEED_BURST_RADIUS
                    and type(foe.TakeDamage) == "function" then
                    splashedKeys[fKey] = true
                    pcall(foe.TakeDamage, foe, splashDmg, 0, srcRef, 0)
                end
            end
        end

        -- Visual airborne room-piercing sword beam (CollisionDamage = 0 so ray deals exact 2.8x total damage)
        local beamVar = (TearVariant ~= nil and (TearVariant.SWORD_BEAM or TearVariant.BLOOD)) or 1
        local visual = utils.SafeSpawnTear(player, beamVar, origin, dir * 16.0, 0.0, 1.6)
        if visual ~= nil then
            if TearFlags ~= nil then
                if TearFlags.TEAR_PIERCING ~= nil then utils.AddTearFlag(visual, TearFlags.TEAR_PIERCING) end
                if TearFlags.TEAR_SPECTRAL ~= nil then utils.AddTearFlag(visual, TearFlags.TEAR_SPECTRAL) end
                if TearFlags.TEAR_BACKSTAB ~= nil then utils.AddTearFlag(visual, TearFlags.TEAR_BACKSTAB) end
            end
            if type(visual.GetData) == "function" then
                local okD, d = pcall(visual.GetData, visual)
                if okD and type(d) == "table" then
                    d.ApexJawboneWave = true
                end
            end
        end
    end)
    inJawboneWave = false

    if SoundEffect ~= nil and SoundEffect.SOUND_SWORD_SPIN ~= nil then
        utils.PlaySound(SoundEffect.SOUND_SWORD_SPIN, 0.9, 0.85)
    end
end

local function registerBerserkStrike(knife)
    if knife == nil then
        return
    end
    local owner = getUtils().ResolveOwnerPlayer(knife)
    if not hasJawbone(owner) or not isBerserkActive(owner) then
        return
    end
    local slotKey = getSlotKey(owner)
    local now = getFrameCount()
    if now < (lastStrikeFrame[slotKey] or -999) + STRIKE_DEBOUNCE then
        return
    end
    lastStrikeFrame[slotKey] = now
    local count = (berserkStrikeCount[slotKey] or 0) + 1
    berserkStrikeCount[slotKey] = count
    if count % WAVE_STRIKE_INTERVAL == 0 then
        unleashCrimsonWave(owner, knife)
    end
end

-- Pure testable helpers

function BerserkersJawbone.HasPoiseShield(player)
    if player == nil then
        return false
    end
    return poiseShield[getSlotKey(player)] == true
end

function BerserkersJawbone.GetNextBerserkThreshold(rageStacks)
    local stacks = (isFinite(rageStacks) and rageStacks > 0) and math.min(MAX_RAGE_STACKS, math.floor(rageStacks)) or 0
    return math.max(MIN_BERSERK_THRESHOLD, BASE_BERSERK_THRESHOLD - stacks * THRESHOLD_REDUCE_PER_STACK)
end

-- Callbacks

local function onPostGameStarted(_, isContinued)
    gameStarted = true
    continueInitPending = (isContinued == true)
    continueInitDone = {}
    inJawboneWave = false
    inAutoBerserk = false
    wasBerserkMap = {}
    poiseShield = {}
    berserkKills = {}
    berserkStrikeCount = {}
    lastStrikeFrame = {}
    nonBerserkTearCount = {}
    nonBerserkDmgAccum = {}
    prevKnifeSwinging = {}
    prevKnifeFlying = {}
    countedKillKeys = {}
    lastSyncedSig = {}
    if isContinued ~= true then
        fallbackRelicData = {}
    end
end

local function onPreGameExit()
    gameStarted = false
    continueInitPending = false
    continueInitDone = {}
    inJawboneWave = false
    inAutoBerserk = false
    wasBerserkMap = {}
    poiseShield = {}
    berserkKills = {}
    berserkStrikeCount = {}
    lastStrikeFrame = {}
    prevKnifeSwinging = {}
    prevKnifeFlying = {}
    countedKillKeys = {}
    lastSyncedSig = {}
end

local function onPostNewRoom()
    prevKnifeSwinging = {}
    prevKnifeFlying = {}
    countedKillKeys = {}
end

local function onPostKnifeInit(_, knife)
    if knife == nil or not isJawboneVariant(knife.Variant) then
        return
    end
    local hitboxSub = (KnifeSubType ~= nil and KnifeSubType.CLUB_HITBOX) or 4
    local projSub = (KnifeSubType ~= nil and KnifeSubType.PROJECTILE) or 1
    if knife.SubType == hitboxSub or knife.SubType == projSub then
        registerBerserkStrike(knife)
    end
end

local function onPostKnifeUpdate(_, knife)
    if knife == nil or not isJawboneVariant(knife.Variant) then
        return
    end
    local kKey = getUtils().GetEntityKey(knife)
    local swinging = false
    if type(knife.GetIsSwinging) == "function" then
        local okSw, sw = pcall(knife.GetIsSwinging, knife)
        swinging = okSw and sw == true
    end
    local flying = false
    if type(knife.IsFlying) == "function" then
        local okFl, fl = pcall(knife.IsFlying, knife)
        flying = okFl and fl == true
    end

    local wasSwinging = prevKnifeSwinging[kKey] == true
    local wasFlying = prevKnifeFlying[kKey] == true
    prevKnifeSwinging[kKey] = swinging
    prevKnifeFlying[kKey] = flying

    if (swinging and not wasSwinging) or (flying and not wasFlying) then
        registerBerserkStrike(knife)
    end
end

local function onPrePlayerTakeDmg(_, player, amount, flags)
    if not hasJawbone(player) then
        return nil
    end
    if not isFinite(amount) or amount <= 0 or isFakeDamage(flags) then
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

    local slotKey = getSlotKey(player)
    if poiseShield[slotKey] == true and isBerserkActive(player) then
        poiseShield[slotKey] = false
        if type(player.SetMinDamageCooldown) == "function" then
            pcall(player.SetMinDamageCooldown, player, POISE_IFRAMES)
        end
        getUtils().ClearEnemyProjectiles(player.Position or Vector(320, 280), POISE_BULLET_RADIUS)
        if SoundEffect ~= nil and SoundEffect.SOUND_BONE_SNAP ~= nil then
            getUtils().PlaySound(SoundEffect.SOUND_BONE_SNAP, 0.9, 1.05)
        end
        return false
    end
    return nil
end

local function onPostFireTear(_, tear)
    if tear == nil then
        return
    end
    if type(tear.GetData) == "function" then
        local okD, d = pcall(tear.GetData, tear)
        if okD and type(d) == "table" and (d.ApexJawboneShard == true or d.ApexJawboneWave == true) then
            return
        end
    end
    local utils = getUtils()
    local owner = utils.ResolveOwnerPlayer(tear.SpawnerEntity)
    if not hasJawbone(owner) or isBerserkActive(owner) then
        return
    end

    local slotKey = getSlotKey(owner)
    local cnt = (nonBerserkTearCount[slotKey] or 0) + 1
    nonBerserkTearCount[slotKey] = cnt
    if cnt % SHARD_INTERVAL ~= 0 then
        return
    end

    local vel = tear.Velocity or Vector(10, 0)
    local dirVel = (type(vel.Rotated) == "function") and vel:Rotated((cnt % 4 == 0) and 7 or -7) or vel
    local boneVar = (TearVariant ~= nil and TearVariant.BONE) or 29
    local dmg = math.max(1.0, (isFinite(tear.CollisionDamage) and tear.CollisionDamage or 3.5) * SHARD_DMG_MULT)
    local shard = utils.SafeSpawnTear(owner, boneVar, tear.Position or owner.Position, dirVel * 1.1, dmg, 0.85)
    if shard ~= nil then
        if TearFlags ~= nil and TearFlags.TEAR_PIERCING ~= nil then
            utils.AddTearFlag(shard, TearFlags.TEAR_PIERCING)
        end
        if type(shard.GetData) == "function" then
            local okSD, sd = pcall(shard.GetData, shard)
            if okSD and type(sd) == "table" then
                sd.ApexJawboneShard = true
            end
        end
    end
end

local function onPostNpcDeath(_, npc)
    if npc == nil then
        return
    end
    local utils = getUtils()
    local nKey = utils.GetEntityKey(npc)
    if countedKillKeys[nKey] then
        return
    end
    if EntityFlag ~= nil and EntityFlag.FLAG_FRIENDLY ~= nil
        and type(npc.HasEntityFlags) == "function" and npc:HasEntityFlags(EntityFlag.FLAG_FRIENDLY) then
        return
    end

    local game = getGame()
    if not game or type(game.GetNumPlayers) ~= "function" or type(game.GetPlayer) ~= "function" then
        return
    end
    local num = game:GetNumPlayers()
    for i = 0, num - 1 do
        local p = game:GetPlayer(i)
        if hasJawbone(p) and isBerserkActive(p) then
            countedKillKeys[nKey] = true
            local sk = getSlotKey(p)
            berserkKills[sk] = (berserkKills[sk] or 0) + 1
            return
        end
    end
end

local function onPostEntityTakeDmg(_, entity, amount, _flags, source, _countdown, extraSource)
    if inAutoBerserk or entity == nil or not isFinite(amount) or amount <= 0 then
        return
    end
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

    local utils = getUtils()
    local attacker = (source ~= nil and source.Entity ~= nil) and utils.ResolveOwnerPlayer(source.Entity) or nil
    if attacker == nil and extraSource ~= nil then
        local extraEnt = (type(extraSource) == "table" and extraSource.Entity) or extraSource
        attacker = utils.ResolveOwnerPlayer(extraEnt)
    end
    if not hasJawbone(attacker) or isBerserkActive(attacker) then
        return
    end

    local rData = getOrInitRelicData(attacker)
    local stacks = rData.rageAccelerateStacks or 0
    if stacks <= 0 then
        return
    end

    local slotKey = getSlotKey(attacker)
    local accum = (nonBerserkDmgAccum[slotKey] or 0) + amount
    local threshold = BerserkersJawbone.GetNextBerserkThreshold(stacks)
    if accum >= threshold then
        nonBerserkDmgAccum[slotKey] = 0
        if CollectibleType ~= nil and CollectibleType.COLLECTIBLE_BERSERK ~= nil
            and type(attacker.UseActiveItem) == "function" then
            local useFlags = 0
            if UseFlag ~= nil then
                if UseFlag.USE_NOANIM ~= nil then useFlags = useFlags | UseFlag.USE_NOANIM end
                if UseFlag.USE_NOCOSTUME ~= nil then useFlags = useFlags | UseFlag.USE_NOCOSTUME end
                if UseFlag.USE_NOANNOUNCER ~= nil then useFlags = useFlags | UseFlag.USE_NOANNOUNCER end
            end
            inAutoBerserk = true
            -- Real Isaac API (resources/scripts/main.lua:916): pass -1 for synthetic uses not from an active slot.
            pcall(attacker.UseActiveItem, attacker, CollectibleType.COLLECTIBLE_BERSERK, useFlags, -1)
            inAutoBerserk = false
        end
    else
        nonBerserkDmgAccum[slotKey] = accum
    end
end

local function onPostPeffectUpdate(_, player)
    if not hasJawbone(player) then
        return
    end
    local slotKey = getSlotKey(player)
    local nowBerserk = isBerserkActive(player)
    -- On Save & Continue mid-Berserk, baseline wasBerserkMap without granting a free fresh Poise Shield.
    if continueInitPending and not continueInitDone[slotKey] then
        continueInitDone[slotKey] = true
        wasBerserkMap[slotKey] = nowBerserk
    end
    local wasBerserk = wasBerserkMap[slotKey] == true

    if nowBerserk and not wasBerserk then
        poiseShield[slotKey] = true
        berserkKills[slotKey] = 0
        berserkStrikeCount[slotKey] = 0
        nonBerserkDmgAccum[slotKey] = 0
    elseif not nowBerserk and wasBerserk then
        poiseShield[slotKey] = false
        local kills = berserkKills[slotKey] or 0
        berserkKills[slotKey] = 0
        if kills > 0 then
            local rData = getOrInitRelicData(player)
            rData.permDamage = math.min(MAX_PERM_DMG, (rData.permDamage or 0) + kills * PERM_DMG_PER_KILL)
            rData.permTps = math.min(MAX_PERM_TPS, (rData.permTps or 0) + kills * PERM_TPS_PER_KILL)
            rData.rageAccelerateStacks = math.min(MAX_RAGE_STACKS, (rData.rageAccelerateStacks or 0) + math.min(2, kills))
            refreshPermCache(player)
        end
    end
    wasBerserkMap[slotKey] = nowBerserk

    -- Reconcile persisted permanent stats after Save & Continue without 60-FPS cache thrash
    if SaveManagerRef ~= nil and type(SaveManagerRef.GetRunState) == "function" then
        local rs = SaveManagerRef.GetRunState()
        local pState = rs and rs.players and rs.players[slotKey]
        local rawR = pState and pState.relicData and pState.relicData[BerserkersJawbone.Key]
        if type(rawR) == "table" then
            local sig = string.format("%.3f:%.3f", rawR.permDamage or 0, rawR.permTps or 0)
            if lastSyncedSig[slotKey] ~= sig then
                lastSyncedSig[slotKey] = sig
                if (rawR.permDamage or 0) > 0 or (rawR.permTps or 0) > 0 then
                    refreshPermCache(player)
                end
            end
        end
    end
end

local function onEvaluateCache(_, player, cacheFlag)
    if CacheFlag == nil or not hasJawbone(player) then
        return
    end
    local slotKey = getSlotKey(player)
    local permDamage = 0
    local permTps = 0
    if SaveManagerRef ~= nil and type(SaveManagerRef.GetRunState) == "function" then
        local rs = SaveManagerRef.GetRunState()
        local pState = rs and rs.players and rs.players[slotKey]
        local rawR = pState and pState.relicData and pState.relicData[BerserkersJawbone.Key]
        if type(rawR) == "table" then
            permDamage = isFinite(rawR.permDamage) and rawR.permDamage or 0
            permTps = isFinite(rawR.permTps) and rawR.permTps or 0
        end
    elseif fallbackRelicData[slotKey] ~= nil then
        permDamage = fallbackRelicData[slotKey].permDamage or 0
        permTps = fallbackRelicData[slotKey].permTps or 0
    end

    if cacheFlag == CacheFlag.CACHE_DAMAGE and permDamage > 0 then
        player.Damage = (isFinite(player.Damage) and player.Damage or 3.5) + permDamage
    elseif cacheFlag == CacheFlag.CACHE_FIREDELAY and permTps > 0 then
        getUtils().AddFlatTears(player, permTps)
    end
end

local function unregisterCallbacks(mod)
    if not mod or type(mod.RemoveCallback) ~= "function" then
        return
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    mod:RemoveCallback(ModCallbacks.MC_PRE_GAME_EXIT, onPreGameExit)
    mod:RemoveCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    if hasCallback("MC_POST_KNIFE_INIT") then
        mod:RemoveCallback(ModCallbacks.MC_POST_KNIFE_INIT, onPostKnifeInit)
    end
    if hasCallback("MC_POST_KNIFE_UPDATE") then
        mod:RemoveCallback(ModCallbacks.MC_POST_KNIFE_UPDATE, onPostKnifeUpdate)
    end
    if hasCallback("MC_PRE_PLAYER_TAKE_DMG") then
        mod:RemoveCallback(ModCallbacks.MC_PRE_PLAYER_TAKE_DMG, onPrePlayerTakeDmg)
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_FIRE_TEAR, onPostFireTear)
    mod:RemoveCallback(ModCallbacks.MC_POST_NPC_DEATH, onPostNpcDeath)
    if hasCallback("MC_POST_ENTITY_TAKE_DMG") then
        mod:RemoveCallback(ModCallbacks.MC_POST_ENTITY_TAKE_DMG, onPostEntityTakeDmg)
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    mod:RemoveCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
end

function BerserkersJawbone.Init(mod, ctx)
    if modRef ~= nil then
        unregisterCallbacks(modRef)
    end

    modRef = mod
    CompatRef = ctx and ctx.Compat or nil
    RegistryRef = ctx and ctx.Registry or nil
    SaveManagerRef = ctx and ctx.SaveManager or nil
    UtilsRef = (ctx and ctx.Utils) or defaultUtils

    gameStarted = false
    continueInitPending = false
    continueInitDone = {}
    inJawboneWave = false
    inAutoBerserk = false
    wasBerserkMap = {}
    poiseShield = {}
    berserkKills = {}
    berserkStrikeCount = {}
    lastStrikeFrame = {}
    nonBerserkTearCount = {}
    nonBerserkDmgAccum = {}
    prevKnifeSwinging = {}
    prevKnifeFlying = {}
    countedKillKeys = {}
    lastSyncedSig = {}
    fallbackRelicData = {}

    if not modRef or type(modRef.AddCallback) ~= "function" then
        return
    end

    modRef:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    modRef:AddCallback(ModCallbacks.MC_PRE_GAME_EXIT, onPreGameExit)
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    if hasCallback("MC_POST_KNIFE_INIT") then
        modRef:AddCallback(ModCallbacks.MC_POST_KNIFE_INIT, onPostKnifeInit)
    end
    if hasCallback("MC_POST_KNIFE_UPDATE") then
        modRef:AddCallback(ModCallbacks.MC_POST_KNIFE_UPDATE, onPostKnifeUpdate)
    end
    if hasCallback("MC_PRE_PLAYER_TAKE_DMG") then
        modRef:AddCallback(ModCallbacks.MC_PRE_PLAYER_TAKE_DMG, onPrePlayerTakeDmg)
    end
    modRef:AddCallback(ModCallbacks.MC_POST_FIRE_TEAR, onPostFireTear)
    modRef:AddCallback(ModCallbacks.MC_POST_NPC_DEATH, onPostNpcDeath)
    if hasCallback("MC_POST_ENTITY_TAKE_DMG") then
        modRef:AddCallback(ModCallbacks.MC_POST_ENTITY_TAKE_DMG, onPostEntityTakeDmg)
    end
    modRef:AddCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    modRef:AddCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
end

return BerserkersJawbone
