-- #23 Tainted Eve Q5 Relic: Crimson Brood (猩红母巢)
-- Blood Clots (FamiliarVariant.BLOOD_BABY = 238) gain Coagulation Armor over
-- survival time (+1 tier per 60f, max 5): +5 MaxHP/HP per tier, 12%*tier DR
-- (up to 60%) via native MC_ENTITY_TAKE_DMG return, and Tier 2+ projectile
-- blocking on MC_PRE_FAMILIAR_COLLISION via proj:Remove().
-- Sumptorium (COLLECTIBLE_SUMPTORIUM = 713) recall snapshots owned clots to
-- trigger 8s (240f) Crimson Overdrive (damage/TPS surge + giant splitting
-- blood tears bursting 3 homing airborne splits with ApexCrimsonSplit anti-loop)
-- and banks persisted pendingRoyalGuards so re-summoned clots upgrade into
-- 1.65x-scale, 2.5x-HP, 2.0x-multiplier homing Royal Blood Guards.

local defaultUtils = require("scripts.core.utils")

local CrimsonBrood = {
    Key = "t_eve",
}

local ARMOR_INTERVAL_FRAMES = 60
local MAX_ARMOR_TIER = 5
local HP_PER_ARMOR_TIER = 5.0
local DR_PER_ARMOR_TIER = 0.12
local WARD_MIN_TIER = 2
local WARD_BASE_COOLDOWN = 45
local WARD_COOLDOWN_PER_TIER = 6
local WARD_MIN_COOLDOWN = 15

local OVERDRIVE_DURATION = 240
local OVERDRIVE_MAX_POWER = 10
local OVERDRIVE_DMG_PER_CLOT = 0.10
local OVERDRIVE_TPS_PER_CLOT = 0.25
local OVERDRIVE_SPLIT_COUNT = 3
local OVERDRIVE_SPLIT_DMG_MULT = 0.55

local ROYAL_MIN_QUOTA = 2
local ROYAL_MAX_QUOTA = 6
local ROYAL_MAX_SAVED = 12
local ROYAL_HP_MULT = 2.5
local ROYAL_FAMILIAR_MULT = 2.0
local ROYAL_TEAR_DMG_MULT = 1.75
local ROYAL_TEAR_SCALE_MULT = 1.35

local RECENT_PEAK_WINDOW = 5

local modRef = nil
local CompatRef = nil
local RegistryRef = nil
local SaveManagerRef = nil
local UtilsRef = defaultUtils

local gameStarted = false
local roomTransitioning = false
local continueRestorePending = false
local clotMeta = {}
local overdriveState = {}
local recentClotPeak = {}
local boostedRoyalTears = {}
local continueRestoredSlots = {}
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

local function hasBrood(player)
    if player == nil or isPuppetPlayer(player) or isCoopGhost(player) then
        return false, nil
    end
    return getUtils().HasRelic(player, CrimsonBrood.Key, RegistryRef)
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
        local loaded = SaveManagerRef.GetRelicData(player, CrimsonBrood.Key)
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
    if not isFinite(data.pendingRoyalGuards) or data.pendingRoyalGuards < 0 then
        data.pendingRoyalGuards = 0
    else
        data.pendingRoyalGuards = math.min(ROYAL_MAX_QUOTA, math.floor(data.pendingRoyalGuards))
    end
    if not isFinite(data.savedRoyalCount) or data.savedRoyalCount < 0 then
        data.savedRoyalCount = 0
    else
        data.savedRoyalCount = math.min(ROYAL_MAX_SAVED, math.floor(data.savedRoyalCount))
    end
    return data
end

local function sameEntity(a, b)
    if a == nil or b == nil then
        return false
    end
    if a == b then
        return true
    end
    return getUtils().GetEntityKey(a) == getUtils().GetEntityKey(b)
end

local function isBloodClot(entity)
    if type(entity) ~= "table" and type(entity) ~= "userdata" then
        return false
    end
    local famType = (EntityType ~= nil and EntityType.ENTITY_FAMILIAR) or 3
    local bloodBaby = (FamiliarVariant ~= nil and FamiliarVariant.BLOOD_BABY) or 238
    return entity.Type == famType and entity.Variant == bloodBaby
end

local function getOwnedClots(player)
    local out = {}
    if player == nil or Isaac == nil or type(Isaac.FindByType) ~= "function" then
        return out
    end
    local utils = getUtils()
    local famType = (EntityType ~= nil and EntityType.ENTITY_FAMILIAR) or 3
    local bloodBaby = (FamiliarVariant ~= nil and FamiliarVariant.BLOOD_BABY) or 238
    local list = Isaac.FindByType(famType, bloodBaby) or {}
    for i = 1, #list do
        local fam = list[i]
        if fam ~= nil and (type(fam.Exists) ~= "function" or fam:Exists()) then
            local owner = utils.ResolveOwnerPlayer(fam)
            if owner ~= nil and sameEntity(owner, player) then
                out[#out + 1] = fam
            end
        end
    end
    return out
end

local function refreshOverdriveCache(player)
    if player == nil or CacheFlag == nil then
        return
    end
    if type(player.AddCacheFlags) == "function" and type(player.EvaluateItems) == "function" then
        player:AddCacheFlags(CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_FIREDELAY)
        player:EvaluateItems()
    end
end

local function applyRoyalGuardStats(clot, meta)
    meta.royal = true
    if type(clot.GetData) == "function" then
        local okD, d = pcall(clot.GetData, clot)
        if okD and type(d) == "table" then
            d.ApexRoyalGuard = true
        end
    end
    pcall(function()
        clot.SpriteScale = Vector(1.65, 1.65)
        clot.SizeMulti = Vector(1.5, 1.5)
        clot.Color = Color(1.0, 0.72, 0.25, 1.0, 0.18, 0.02, 0.02)
        local baseMax = isFinite(clot.MaxHitPoints) and clot.MaxHitPoints or 15.0
        clot.MaxHitPoints = baseMax * ROYAL_HP_MULT
        clot.HitPoints = clot.MaxHitPoints
    end)
    if type(clot.InvalidateCachedMultiplier) == "function" then
        pcall(clot.InvalidateCachedMultiplier, clot)
    end
end

local function ensureClotRegistered(clot, allowQuotaConsume)
    if not isBloodClot(clot) then
        return nil, nil
    end
    local utils = getUtils()
    local owner = utils.ResolveOwnerPlayer(clot)
    if not hasBrood(owner) then
        return nil, nil
    end
    local cKey = utils.GetEntityKey(clot)
    local slotKey = getSlotKey(owner)
    local meta = clotMeta[cKey]
    if meta == nil then
        meta = {
            spawnFrame = getFrameCount(),
            tier = 0,
            wardReadyFrame = 0,
            royal = false,
            ownerSlot = slotKey,
            owner = owner,
        }
        clotMeta[cKey] = meta
    else
        meta.owner = owner
        meta.ownerSlot = slotKey
    end

    if allowQuotaConsume and gameStarted
        and not (continueRestorePending and not continueRestoredSlots[slotKey])
        and not meta.royal then
        local rData = getOrInitRelicData(owner)
        if (rData.pendingRoyalGuards or 0) > 0 then
            rData.pendingRoyalGuards = rData.pendingRoyalGuards - 1
            rData.savedRoyalCount = math.min(ROYAL_MAX_SAVED, (rData.savedRoyalCount or 0) + 1)
            applyRoyalGuardStats(clot, meta)
        end
    end
    return meta, owner
end

local function restoreRoyalGuardsAfterContinue(player)
    local slotKey = getSlotKey(player)
    if continueRestoredSlots[slotKey] then
        return
    end
    continueRestoredSlots[slotKey] = true
    local rData = getOrInitRelicData(player)
    local target = rData.savedRoyalCount or 0
    if target <= 0 then
        return
    end
    local clots = getOwnedClots(player)
    local promoted = 0
    for i = 1, #clots do
        local c = clots[i]
        local meta = ensureClotRegistered(c, false)
        if meta ~= nil then
            if meta.royal then
                promoted = promoted + 1
            elseif promoted < target then
                applyRoyalGuardStats(c, meta)
                promoted = promoted + 1
            end
        end
    end
end

local function isHostileProjectile(ent)
    if ent == nil then
        return false
    end
    local projType = (EntityType ~= nil and EntityType.ENTITY_PROJECTILE) or 9
    if ent.Type ~= projType then
        return false
    end
    if EntityFlag ~= nil and EntityFlag.FLAG_FRIENDLY ~= nil
        and type(ent.HasEntityFlags) == "function" and ent:HasEntityFlags(EntityFlag.FLAG_FRIENDLY) then
        return false
    end
    if ProjectileFlags ~= nil and ProjectileFlags.CANT_HIT_PLAYER ~= nil
        and type(ent.HasProjectileFlags) == "function" and ent:HasProjectileFlags(ProjectileFlags.CANT_HIT_PLAYER) then
        return false
    end
    return true
end

-- Pure testable helpers

function CrimsonBrood.GetClotArmorTier(clot)
    if clot == nil then
        return 0
    end
    local meta = clotMeta[getUtils().GetEntityKey(clot)]
    return (meta ~= nil and meta.tier) or 0
end

function CrimsonBrood.IsRoyalGuard(clot)
    if clot == nil then
        return false
    end
    local meta = clotMeta[getUtils().GetEntityKey(clot)]
    if meta ~= nil and meta.royal == true then
        return true
    end
    if type(clot.GetData) == "function" then
        local okD, d = pcall(clot.GetData, clot)
        if okD and type(d) == "table" and d.ApexRoyalGuard == true then
            return true
        end
    end
    return false
end

-- Callbacks

local function onPostGameStarted(_, isContinued)
    gameStarted = true
    roomTransitioning = false
    clotMeta = {}
    overdriveState = {}
    recentClotPeak = {}
    boostedRoyalTears = {}
    continueRestoredSlots = {}
    if isContinued == true then
        continueRestorePending = true
    else
        continueRestorePending = false
        fallbackRelicData = {}
    end
end

local function onPreGameExit()
    gameStarted = false
    roomTransitioning = true
    continueRestorePending = false
    clotMeta = {}
    overdriveState = {}
    recentClotPeak = {}
    boostedRoyalTears = {}
    continueRestoredSlots = {}
end

local function onPreChangeRoom()
    roomTransitioning = true
    boostedRoyalTears = {}
end

local function onPostNewRoom()
    roomTransitioning = false
    boostedRoyalTears = {}
end

local function onFamiliarInit(_, familiar)
    ensureClotRegistered(familiar, true)
end

local function onFamiliarUpdate(_, familiar)
    -- Only register & grow armor on update (never consume pendingRoyalGuards on surviving Continue clots).
    local meta = ensureClotRegistered(familiar, false)
    if meta == nil then
        return
    end
    local now = getFrameCount()
    local elapsed = math.max(0, now - (meta.spawnFrame or now))
    local targetTier = math.min(MAX_ARMOR_TIER, math.floor(elapsed / ARMOR_INTERVAL_FRAMES))
    if targetTier > (meta.tier or 0) then
        local deltaTiers = targetTier - (meta.tier or 0)
        meta.tier = targetTier
        local hpGain = deltaTiers * HP_PER_ARMOR_TIER
        pcall(function()
            familiar.MaxHitPoints = (isFinite(familiar.MaxHitPoints) and familiar.MaxHitPoints or 15.0) + hpGain
            familiar.HitPoints = (isFinite(familiar.HitPoints) and familiar.HitPoints or familiar.MaxHitPoints) + hpGain
        end)
    end
end

local function onPreFamiliarCollision(_, familiar, collider)
    if not isBloodClot(familiar) or not isHostileProjectile(collider) then
        return nil
    end
    local meta = clotMeta[getUtils().GetEntityKey(familiar)]
    if meta == nil or (meta.tier or 0) < WARD_MIN_TIER then
        return nil
    end
    local now = getFrameCount()
    if now < (meta.wardReadyFrame or 0) then
        return nil
    end
    local cd = math.max(WARD_MIN_COOLDOWN, WARD_BASE_COOLDOWN - meta.tier * WARD_COOLDOWN_PER_TIER)
    meta.wardReadyFrame = now + cd
    if type(collider.Remove) == "function" then
        pcall(collider.Remove, collider)
    end
    -- Real Isaac/REPENTOGON: returning true ignores collision cleanly without physical knockback.
    return true
end

local function onEntityTakeDmg(_, entity, amount)
    if not isBloodClot(entity) or not isFinite(amount) or amount <= 0 then
        return nil
    end
    local meta = clotMeta[getUtils().GetEntityKey(entity)]
    if meta == nil or (meta.tier or 0) <= 0 then
        return nil
    end
    local dr = math.min(0.60, meta.tier * DR_PER_ARMOR_TIER)
    return { Damage = math.max(0.2, amount * (1.0 - dr)) }
end

local function onPostEntityRemove(_, entity)
    if not isBloodClot(entity) then
        return
    end
    local cKey = getUtils().GetEntityKey(entity)
    local meta = clotMeta[cKey]
    clotMeta[cKey] = nil
    if meta ~= nil and meta.royal and not meta.recalled and not roomTransitioning and gameStarted and meta.owner ~= nil then
        local rData = getOrInitRelicData(meta.owner)
        if (rData.savedRoyalCount or 0) > 0 then
            rData.savedRoyalCount = math.max(0, rData.savedRoyalCount - 1)
        end
    end
end

local function onEvaluateFamiliarMultiplier(_, arg1, arg2, _arg3)
    -- Guard REPENTOGON 1.0.12e main_ex.lua:1433 RunAdditiveFirstArgCallback bug where arg1 may be a number.
    if type(arg1) == "number" then
        return nil
    end
    local familiar = arg1
    local mult = arg2
    if not isBloodClot(familiar) then
        return nil
    end
    if CrimsonBrood.IsRoyalGuard(familiar) then
        return (isFinite(mult) and mult or 1.0) * ROYAL_FAMILIAR_MULT
    end
    return nil
end

local function onFamiliarFireProjectile(_, tear)
    if tear == nil then
        return
    end
    local sourceFam = tear.SpawnerEntity or tear.Parent
    if sourceFam == nil or not CrimsonBrood.IsRoyalGuard(sourceFam) then
        return
    end
    local utils = getUtils()
    local tKey = utils.GetEntityKey(tear)
    if boostedRoyalTears[tKey] then
        return
    end
    boostedRoyalTears[tKey] = true
    if TearFlags ~= nil and TearFlags.TEAR_HOMING ~= nil then
        utils.AddTearFlag(tear, TearFlags.TEAR_HOMING)
    end
    if isFinite(tear.CollisionDamage) then
        tear.CollisionDamage = tear.CollisionDamage * ROYAL_TEAR_DMG_MULT
    end
    if isFinite(tear.Scale) then
        tear.Scale = tear.Scale * ROYAL_TEAR_SCALE_MULT
    end
end

local function onUseSumptorium(_, itemId, _rng, player)
    local sumptoriumId = (CollectibleType ~= nil and CollectibleType.COLLECTIBLE_SUMPTORIUM) or 713
    if itemId ~= sumptoriumId or not hasBrood(player) then
        return nil
    end

    local now = getFrameCount()
    local slotKey = getSlotKey(player)
    local ownedClots = getOwnedClots(player)
    local liveCount = #ownedClots
    local peak = recentClotPeak[slotKey]
    local recentCount = (peak ~= nil and now <= (peak.frame or -999) + RECENT_PEAK_WINDOW) and (peak.count or 0) or 0
    local recalled = math.max(liveCount, recentCount)
    if recalled <= 0 then
        return nil
    end

    -- Mark currently recalled clots so async MC_POST_ENTITY_REMOVE never decrements newly summoned savedRoyalCount.
    local utils = getUtils()
    for i = 1, #ownedClots do
        local m = clotMeta[utils.GetEntityKey(ownedClots[i])]
        if m ~= nil then
            m.recalled = true
            m.royal = false
        end
    end

    recentClotPeak[slotKey] = { count = 0, frame = now }
    local power = math.min(OVERDRIVE_MAX_POWER, recalled)
    overdriveState[slotKey] = {
        power = power,
        expireFrame = now + OVERDRIVE_DURATION,
    }

    local rData = getOrInitRelicData(player)
    local quota = math.min(ROYAL_MAX_QUOTA, math.max(ROYAL_MIN_QUOTA, math.ceil(recalled * 0.6)))
    rData.pendingRoyalGuards = math.min(ROYAL_MAX_QUOTA, math.max(rData.pendingRoyalGuards or 0, quota))
    rData.savedRoyalCount = 0

    refreshOverdriveCache(player)
    if SoundEffect ~= nil and SoundEffect.SOUND_BLOODSHOOT ~= nil then
        getUtils().PlaySound(SoundEffect.SOUND_BLOODSHOOT, 0.85, 0.9)
    end
    return nil
end

local function onPostFireTear(_, tear)
    if tear == nil then
        return
    end
    if type(tear.GetData) == "function" then
        local okD, d = pcall(tear.GetData, tear)
        if okD and type(d) == "table" and d.ApexCrimsonSplit == true then
            return
        end
    end

    local utils = getUtils()
    local owner = utils.ResolveOwnerPlayer(tear.SpawnerEntity)
    if not hasBrood(owner) then
        return
    end
    -- Only upgrade direct player tears (avoid mutating familiar tears here)
    if tear.SpawnerEntity ~= nil and type(tear.SpawnerEntity.ToFamiliar) == "function" then
        local okFam, fam = pcall(tear.SpawnerEntity.ToFamiliar, tear.SpawnerEntity)
        if okFam and fam ~= nil then
            return
        end
    end

    local od = overdriveState[getSlotKey(owner)]
    if od == nil or getFrameCount() > (od.expireFrame or -1) or (od.power or 0) <= 0 then
        return
    end

    local power = od.power
    if TearVariant ~= nil and TearVariant.BLOOD ~= nil then
        tear.Variant = TearVariant.BLOOD
    end
    if TearFlags ~= nil and TearFlags.TEAR_SPLIT ~= nil then
        utils.AddTearFlag(tear, TearFlags.TEAR_SPLIT)
    end
    if isFinite(tear.Scale) then
        tear.Scale = tear.Scale * (1.35 + power * 0.04)
    end
    if isFinite(tear.CollisionDamage) then
        tear.CollisionDamage = tear.CollisionDamage * (1.25 + power * 0.05)
    end
    if type(tear.GetData) == "function" then
        local okD, d = pcall(tear.GetData, tear)
        if okD and type(d) == "table" then
            d.ApexOverdriveTear = true
        end
    end
end

local function onPostTearDeath(_, tear)
    if roomTransitioning or tear == nil or type(tear.GetData) ~= "function" then
        return
    end
    local okD, d = pcall(tear.GetData, tear)
    if not okD or type(d) ~= "table" or d.ApexOverdriveTear ~= true or d.ApexCrimsonSplit == true then
        return
    end
    d.ApexOverdriveTear = false

    local utils = getUtils()
    local owner = utils.ResolveOwnerPlayer(tear.SpawnerEntity)
    if not hasBrood(owner) then
        return
    end

    local origin = tear.Position or owner.Position or Vector(320, 280)
    local splitDmg = math.max(1.0, (isFinite(tear.CollisionDamage) and tear.CollisionDamage or 3.5) * OVERDRIVE_SPLIT_DMG_MULT)
    local bloodVar = (TearVariant ~= nil and TearVariant.BLOOD) or 1
    local stepDeg = 360.0 / OVERDRIVE_SPLIT_COUNT
    for i = 0, OVERDRIVE_SPLIT_COUNT - 1 do
        local dir = Vector.FromAngle(i * stepDeg)
        local child = utils.SafeSpawnTear(owner, bloodVar, origin, dir * 8.5, splitDmg, 0.85)
        if child ~= nil then
            if TearFlags ~= nil and TearFlags.TEAR_HOMING ~= nil then
                utils.AddTearFlag(child, TearFlags.TEAR_HOMING)
            end
            if type(child.GetData) == "function" then
                local okCD, cd = pcall(child.GetData, child)
                if okCD and type(cd) == "table" then
                    cd.ApexCrimsonSplit = true
                end
            end
        end
    end
end

local function onPostPeffectUpdate(_, player)
    if not hasBrood(player) then
        return
    end
    local now = getFrameCount()
    local slotKey = getSlotKey(player)

    if continueRestorePending and not continueRestoredSlots[slotKey] then
        restoreRoyalGuardsAfterContinue(player)
    end

    -- Track short 5f peak of owned clots for Sumptorium recall resilience
    local liveCount = #getOwnedClots(player)
    local peak = recentClotPeak[slotKey]
    if peak == nil or now > (peak.frame or -999) + RECENT_PEAK_WINDOW or liveCount >= (peak.count or 0) then
        recentClotPeak[slotKey] = { count = liveCount, frame = now }
    end

    -- Expire Crimson Overdrive cleanly
    local od = overdriveState[slotKey]
    if od ~= nil and now > (od.expireFrame or -1) then
        overdriveState[slotKey] = nil
        refreshOverdriveCache(player)
    end
end

local function onEvaluateCache(_, player, cacheFlag)
    if CacheFlag == nil or not hasBrood(player) then
        return
    end
    local od = overdriveState[getSlotKey(player)]
    if od == nil or getFrameCount() > (od.expireFrame or -1) or (od.power or 0) <= 0 then
        return
    end
    local power = od.power
    if cacheFlag == CacheFlag.CACHE_DAMAGE then
        player.Damage = math.max(0, isFinite(player.Damage) and player.Damage or 3.5) * (1.0 + power * OVERDRIVE_DMG_PER_CLOT)
    elseif cacheFlag == CacheFlag.CACHE_FIREDELAY then
        getUtils().AddFlatTears(player, power * OVERDRIVE_TPS_PER_CLOT)
    end
end

local function unregisterCallbacks(mod)
    if not mod or type(mod.RemoveCallback) ~= "function" then
        return
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    mod:RemoveCallback(ModCallbacks.MC_PRE_GAME_EXIT, onPreGameExit)
    if hasCallback("MC_PRE_CHANGE_ROOM") then
        mod:RemoveCallback(ModCallbacks.MC_PRE_CHANGE_ROOM, onPreChangeRoom)
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    mod:RemoveCallback(ModCallbacks.MC_FAMILIAR_INIT, onFamiliarInit)
    mod:RemoveCallback(ModCallbacks.MC_FAMILIAR_UPDATE, onFamiliarUpdate)
    mod:RemoveCallback(ModCallbacks.MC_PRE_FAMILIAR_COLLISION, onPreFamiliarCollision)
    mod:RemoveCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, onEntityTakeDmg)
    mod:RemoveCallback(ModCallbacks.MC_POST_ENTITY_REMOVE, onPostEntityRemove)
    if hasCallback("MC_EVALUATE_FAMILIAR_MULTIPLIER") then
        mod:RemoveCallback(ModCallbacks.MC_EVALUATE_FAMILIAR_MULTIPLIER, onEvaluateFamiliarMultiplier)
    end
    if hasCallback("MC_POST_FAMILIAR_FIRE_PROJECTILE") then
        mod:RemoveCallback(ModCallbacks.MC_POST_FAMILIAR_FIRE_PROJECTILE, onFamiliarFireProjectile)
    end
    mod:RemoveCallback(ModCallbacks.MC_USE_ITEM, onUseSumptorium)
    mod:RemoveCallback(ModCallbacks.MC_POST_FIRE_TEAR, onPostFireTear)
    if hasCallback("MC_POST_TEAR_DEATH") then
        mod:RemoveCallback(ModCallbacks.MC_POST_TEAR_DEATH, onPostTearDeath)
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    mod:RemoveCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
end

function CrimsonBrood.Init(mod, ctx)
    if modRef ~= nil then
        unregisterCallbacks(modRef)
    end

    modRef = mod
    CompatRef = ctx and ctx.Compat or nil
    RegistryRef = ctx and ctx.Registry or nil
    SaveManagerRef = ctx and ctx.SaveManager or nil
    UtilsRef = (ctx and ctx.Utils) or defaultUtils

    gameStarted = false
    roomTransitioning = false
    continueRestorePending = false
    clotMeta = {}
    overdriveState = {}
    recentClotPeak = {}
    boostedRoyalTears = {}
    continueRestoredSlots = {}
    fallbackRelicData = {}

    if not modRef or type(modRef.AddCallback) ~= "function" then
        return
    end

    local bloodBaby = (FamiliarVariant ~= nil and FamiliarVariant.BLOOD_BABY) or 238
    local sumptoriumId = (CollectibleType ~= nil and CollectibleType.COLLECTIBLE_SUMPTORIUM) or 713

    modRef:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    modRef:AddCallback(ModCallbacks.MC_PRE_GAME_EXIT, onPreGameExit)
    if hasCallback("MC_PRE_CHANGE_ROOM") then
        modRef:AddCallback(ModCallbacks.MC_PRE_CHANGE_ROOM, onPreChangeRoom)
    end
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    modRef:AddCallback(ModCallbacks.MC_FAMILIAR_INIT, onFamiliarInit, bloodBaby)
    modRef:AddCallback(ModCallbacks.MC_FAMILIAR_UPDATE, onFamiliarUpdate, bloodBaby)
    modRef:AddCallback(ModCallbacks.MC_PRE_FAMILIAR_COLLISION, onPreFamiliarCollision, bloodBaby)
    modRef:AddCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, onEntityTakeDmg, EntityType.ENTITY_FAMILIAR)
    modRef:AddCallback(ModCallbacks.MC_POST_ENTITY_REMOVE, onPostEntityRemove, EntityType.ENTITY_FAMILIAR)
    if hasCallback("MC_EVALUATE_FAMILIAR_MULTIPLIER") then
        -- Register EARLY so on REPENTOGON 1.0.12e (main_ex.lua:1433) this runs before DEFAULT callbacks overwrite arg1.
        if type(modRef.AddPriorityCallback) == "function" and CallbackPriority ~= nil and CallbackPriority.EARLY ~= nil then
            modRef:AddPriorityCallback(ModCallbacks.MC_EVALUATE_FAMILIAR_MULTIPLIER, CallbackPriority.EARLY, onEvaluateFamiliarMultiplier, bloodBaby)
        else
            modRef:AddCallback(ModCallbacks.MC_EVALUATE_FAMILIAR_MULTIPLIER, onEvaluateFamiliarMultiplier, bloodBaby)
        end
    end
    if hasCallback("MC_POST_FAMILIAR_FIRE_PROJECTILE") then
        modRef:AddCallback(ModCallbacks.MC_POST_FAMILIAR_FIRE_PROJECTILE, onFamiliarFireProjectile, bloodBaby)
    end
    modRef:AddCallback(ModCallbacks.MC_USE_ITEM, onUseSumptorium, sumptoriumId)
    modRef:AddCallback(ModCallbacks.MC_POST_FIRE_TEAR, onPostFireTear)
    if hasCallback("MC_POST_TEAR_DEATH") then
        modRef:AddCallback(ModCallbacks.MC_POST_TEAR_DEATH, onPostTearDeath)
    end
    modRef:AddCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    modRef:AddCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
end

return CrimsonBrood
