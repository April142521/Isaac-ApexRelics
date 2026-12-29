-- #15 The Forgotten Q5 Relic: Marrow Resonance (魂骨共鸣)
-- Switching between The Forgotten and The Soul fires a bullet-clearing shockwave
-- (radius 160 / enemy damage 2.0x within 150) and stacks Resonance (+15% damage,
-- +0.35 flat TPS per stack, max 5, 180f decay). The inactive half fights
-- autonomously: dormant Skeleton auto-swings every 24f to deflect enemy shots
-- into airborne TearVariant.BONE shards and melee nearby foes; overhead Soul
-- fires 2 spectral homing tears on Bone Club swings.

local defaultUtils = require("scripts.core.utils")

local MarrowResonance = {
    Key = "forgotten",
}

local MAX_RESONANCE_STACKS = 5
local RESONANCE_DMG_PER_STACK = 0.15
local RESONANCE_TPS_PER_STACK = 0.35
local RESONANCE_DURATION = 180
local SWITCH_DEBOUNCE = 12
local SHOCKWAVE_BULLET_RADIUS = 160.0
local SHOCKWAVE_ENEMY_RADIUS = 150.0
local SHOCKWAVE_DMG_MULT = 2.0

local SKELETON_SWING_COOLDOWN = 24
local SKELETON_DETECT_RADIUS = 105.0
local SKELETON_BULLET_RADIUS = 90.0
local SKELETON_MELEE_RADIUS = 95.0
local SKELETON_MELEE_DMG_MULT = 1.8
local SKELETON_BONE_DMG_MULT = 0.85
local MAX_DEFLECTED_BONES = 2

local SOUL_VOLLEY_DEBOUNCE = 6
local SOUL_TEAR_DMG_MULT = 0.75

local modRef = nil
local CompatRef = nil
local RegistryRef = nil
local SaveManagerRef = nil
local UtilsRef = defaultUtils

local lastFormType = {}
local lastSwitchFrame = {}
local resonanceState = {}
local lastSkeletonSwingFrame = {}
local lastSoulAssistFrame = {}
local prevKnifeSwinging = {}
local prevKnifeFlying = {}
local inResonanceWave = false
local inAutoBone = false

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

local function isPuppetOrSubPlayer(player)
    if player == nil then
        return true
    end
    local okParent, parent = pcall(function()
        return player.Parent
    end)
    if okParent and parent ~= nil then
        return true
    end
    if type(player.IsSubPlayer) == "function" then
        local okSub, isSub = pcall(player.IsSubPlayer, player)
        if okSub and isSub == true then
            return true
        end
    end
    return false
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

local function hasMarrowResonance(player)
    if player == nil or isPuppetOrSubPlayer(player) or isCoopGhost(player) then
        return false, nil
    end
    return getUtils().HasRelic(player, MarrowResonance.Key, RegistryRef)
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

local function getPlayerType(player)
    if player == nil or type(player.GetPlayerType) ~= "function" then
        return nil
    end
    local ok, pt = pcall(player.GetPlayerType, player)
    if ok and type(pt) == "number" then
        return pt
    end
    return nil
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

local function findNearestEnemy(origin, foes)
    local best = nil
    local bestDist = math.huge
    for i = 1, #foes do
        local foe = foes[i]
        if foe.Position ~= nil and origin ~= nil then
            local d = foe.Position:Distance(origin)
            if d < bestDist then
                bestDist = d
                best = foe
            end
        end
    end
    return best, bestDist
end

local function hasHostileProjectileNear(center, radius)
    if center == nil or Isaac == nil or type(Isaac.GetRoomEntities) ~= "function" then
        return false
    end
    local okList, list = pcall(Isaac.GetRoomEntities)
    if not okList or type(list) ~= "table" then
        return false
    end
    local projType = (EntityType ~= nil and EntityType.ENTITY_PROJECTILE) or 9
    for i = 1, #list do
        local ent = list[i]
        if ent ~= nil and ent.Type == projType and (type(ent.Exists) ~= "function" or ent:Exists()) then
            if ent.Position ~= nil and ent.Position:Distance(center) <= radius then
                return true
            end
        end
    end
    return false
end

local function refreshDamageAndTears(player)
    if player == nil or CacheFlag == nil then
        return
    end
    if type(player.AddCacheFlags) == "function" and type(player.EvaluateItems) == "function" then
        player:AddCacheFlags(CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_FIREDELAY)
        player:EvaluateItems()
    end
end

local function triggerFormSwitchShockwave(player, slotKey, now)
    local utils = getUtils()
    local center = player.Position or Vector(320, 280)
    local baseDmg = math.max(1.0, isFinite(player.Damage) and player.Damage or 3.5)

    if not inResonanceWave then
        inResonanceWave = true
        pcall(function()
            utils.ClearEnemyProjectiles(center, SHOCKWAVE_BULLET_RADIUS)
            local foes = snapshotHostileEnemies()
            local srcRef = makeEntityRef(player)
            for i = 1, #foes do
                local foe = foes[i]
                if foe.Position ~= nil and foe.Position:Distance(center) <= SHOCKWAVE_ENEMY_RADIUS
                    and type(foe.TakeDamage) == "function" then
                    pcall(foe.TakeDamage, foe, baseDmg * SHOCKWAVE_DMG_MULT, 0, srcRef, 0)
                end
            end
        end)
        inResonanceWave = false
    end

    if SoundEffect ~= nil and SoundEffect.SOUND_BONE_SNAP ~= nil then
        utils.PlaySound(SoundEffect.SOUND_BONE_SNAP, 0.9, 1.0)
    end

    local state = resonanceState[slotKey] or { stacks = 0, expireFrame = 0 }
    state.stacks = math.min(MAX_RESONANCE_STACKS, (state.stacks or 0) + 1)
    state.expireFrame = now + RESONANCE_DURATION
    resonanceState[slotKey] = state
    refreshDamageAndTears(player)
end

local function findDormantSkeleton(player)
    if player ~= nil and type(player.GetSubPlayer) == "function" then
        local okSub, sub = pcall(player.GetSubPlayer, player)
        if okSub and sub ~= nil then
            return sub
        end
    end
    if Isaac ~= nil and type(Isaac.FindByType) == "function" and FamiliarVariant ~= nil and FamiliarVariant.FORGOTTEN_BODY ~= nil then
        local bodies = Isaac.FindByType(EntityType.ENTITY_FAMILIAR, FamiliarVariant.FORGOTTEN_BODY) or {}
        if #bodies > 0 then
            return bodies[1]
        end
    end
    return nil
end

local function runDormantSkeletonAssist(player, slotKey, now)
    if now < (lastSkeletonSwingFrame[slotKey] or -999) + SKELETON_SWING_COOLDOWN then
        return
    end
    local skel = findDormantSkeleton(player)
    if skel == nil or skel.Position == nil then
        return
    end
    local skelPos = skel.Position
    local foes = snapshotHostileEnemies()
    local nearest, nearestDist = findNearestEnemy(skelPos, foes)
    local threatNear = (nearest ~= nil and nearestDist <= SKELETON_DETECT_RADIUS)
        or hasHostileProjectileNear(skelPos, SKELETON_DETECT_RADIUS)
    if not threatNear then
        return
    end

    lastSkeletonSwingFrame[slotKey] = now
    local utils = getUtils()
    local baseDmg = math.max(1.0, isFinite(player.Damage) and player.Damage or 3.5)

    local cleared = utils.ClearEnemyProjectiles(skelPos, SKELETON_BULLET_RADIUS)
    local boneVariant = (TearVariant ~= nil and TearVariant.BONE) or 29
    local deflectCount = math.min(MAX_DEFLECTED_BONES, cleared)
    for i = 1, deflectCount do
        local dir = Vector(1, 0)
        if nearest ~= nil and nearest.Position ~= nil then
            local diff = nearest.Position - skelPos
            if diff:LengthSquared() > 0 then
                dir = diff:Normalized()
            end
        end
        if deflectCount > 1 and type(dir.Rotated) == "function" then
            dir = dir:Rotated(i == 1 and -8 or 8)
        end
        utils.SafeSpawnTear(player, boneVariant, skelPos, dir * 11.0, baseDmg * SKELETON_BONE_DMG_MULT, 1.0)
    end

    if not inAutoBone then
        inAutoBone = true
        pcall(function()
            local srcRef = makeEntityRef(player)
            for i = 1, #foes do
                local foe = foes[i]
                if utils.IsHostileEnemy(foe) and foe.Position ~= nil
                    and foe.Position:Distance(skelPos) <= SKELETON_MELEE_RADIUS
                    and type(foe.TakeDamage) == "function" then
                    pcall(foe.TakeDamage, foe, baseDmg * SKELETON_MELEE_DMG_MULT, 0, srcRef, 0)
                end
            end
        end)
        inAutoBone = false
    end

    if SoundEffect ~= nil and SoundEffect.SOUND_BONE_SNAP ~= nil then
        utils.PlaySound(SoundEffect.SOUND_BONE_SNAP, 0.75, 1.15)
    end
end

local function fireOverheadSoulVolley(player, slotKey, now)
    if now < (lastSoulAssistFrame[slotKey] or -999) + SOUL_VOLLEY_DEBOUNCE then
        return
    end
    local foes = snapshotHostileEnemies()
    local origin = (player.Position or Vector(320, 280)) + Vector(0, -18)
    local nearest = findNearestEnemy(origin, foes)
    local baseDir = Vector(1, 0)
    if nearest ~= nil and nearest.Position ~= nil then
        local diff = nearest.Position - origin
        if diff:LengthSquared() > 0 then
            baseDir = diff:Normalized()
        end
    elseif type(player.GetAimDirection) == "function" then
        local okAim, aim = pcall(player.GetAimDirection, player)
        if okAim and aim ~= nil and aim:LengthSquared() > 0 then
            baseDir = aim:Normalized()
        end
    end

    lastSoulAssistFrame[slotKey] = now
    local utils = getUtils()
    local baseDmg = math.max(1.0, isFinite(player.Damage) and player.Damage or 3.5)
    local angles = { -10, 10 }
    for i = 1, 2 do
        local dir = (type(baseDir.Rotated) == "function") and baseDir:Rotated(angles[i]) or baseDir
        local tear = utils.SafeSpawnTear(player, 0, origin, dir * 10.5, baseDmg * SOUL_TEAR_DMG_MULT, 0.95)
        if tear ~= nil then
            if TearFlags ~= nil then
                if TearFlags.TEAR_SPECTRAL ~= nil then
                    utils.AddTearFlag(tear, TearFlags.TEAR_SPECTRAL)
                end
                if TearFlags.TEAR_HOMING ~= nil then
                    utils.AddTearFlag(tear, TearFlags.TEAR_HOMING)
                end
            end
            if type(tear.GetData) == "function" then
                local okData, d = pcall(tear.GetData, tear)
                if okData and type(d) == "table" then
                    d.ApexSoulAssist = true
                end
            end
        end
    end
end

-- Pure testable helpers

function MarrowResonance.GetResonanceDamageMult(stacks)
    if not isFinite(stacks) or stacks <= 0 then
        return 1.0
    end
    return 1.0 + math.min(MAX_RESONANCE_STACKS, math.floor(stacks)) * RESONANCE_DMG_PER_STACK
end

function MarrowResonance.GetResonanceFlatTps(stacks)
    if not isFinite(stacks) or stacks <= 0 then
        return 0.0
    end
    return math.min(MAX_RESONANCE_STACKS, math.floor(stacks)) * RESONANCE_TPS_PER_STACK
end

-- Callbacks

local function onPostGameStarted()
    lastFormType = {}
    lastSwitchFrame = {}
    resonanceState = {}
    lastSkeletonSwingFrame = {}
    lastSoulAssistFrame = {}
    prevKnifeSwinging = {}
    prevKnifeFlying = {}
    inResonanceWave = false
    inAutoBone = false
end

local function onPostNewRoom()
    lastSkeletonSwingFrame = {}
    lastSoulAssistFrame = {}
    prevKnifeSwinging = {}
    prevKnifeFlying = {}
end

local function isBoneClubVariant(variant)
    local boneClub = (KnifeVariant ~= nil and KnifeVariant.BONE_CLUB) or 1
    local boneScythe = (KnifeVariant ~= nil and KnifeVariant.BONE_SCYTHE) or 2
    return variant == boneClub or variant == boneScythe
end

local function triggerSoulVolleyForClub(knife)
    if knife == nil then
        return
    end
    local owner = getUtils().ResolveOwnerPlayer(knife)
    if not hasMarrowResonance(owner) then
        return
    end
    local pt = getPlayerType(owner)
    if PlayerType ~= nil and pt ~= PlayerType.PLAYER_THEFORGOTTEN then
        return
    end
    fireOverheadSoulVolley(owner, getSlotKey(owner), getFrameCount())
end

local function onPostFireBoneClub(_, knife)
    triggerSoulVolleyForClub(knife)
end

local function onPostKnifeInit(_, knife)
    if knife == nil or not isBoneClubVariant(knife.Variant) then
        return
    end
    local hitboxSub = (KnifeSubType ~= nil and KnifeSubType.CLUB_HITBOX) or 4
    if knife.SubType == hitboxSub then
        triggerSoulVolleyForClub(knife)
    end
end

local function onPostKnifeUpdate(_, knife)
    if knife == nil or not isBoneClubVariant(knife.Variant) then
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
        triggerSoulVolleyForClub(knife)
    end
end

local function onPostPeffectUpdate(_, player)
    if not hasMarrowResonance(player) then
        return
    end
    local slotKey = getSlotKey(player)
    local now = getFrameCount()
    local curType = getPlayerType(player)
    local prevType = lastFormType[slotKey]

    local isForgotten = (PlayerType ~= nil and curType == PlayerType.PLAYER_THEFORGOTTEN)
    local isSoul = (PlayerType ~= nil and curType == PlayerType.PLAYER_THESOUL)
    local wasForgotten = (PlayerType ~= nil and prevType == PlayerType.PLAYER_THEFORGOTTEN)
    local wasSoul = (PlayerType ~= nil and prevType == PlayerType.PLAYER_THESOUL)

    if prevType ~= nil and ((wasForgotten and isSoul) or (wasSoul and isForgotten)) then
        if now >= (lastSwitchFrame[slotKey] or -999) + SWITCH_DEBOUNCE then
            lastSwitchFrame[slotKey] = now
            triggerFormSwitchShockwave(player, slotKey, now)
        end
    end
    if curType ~= nil then
        lastFormType[slotKey] = curType
    end

    -- Decay Resonance stacks when timer expires
    local state = resonanceState[slotKey]
    if state ~= nil and (state.stacks or 0) > 0 and now > (state.expireFrame or 0) then
        state.stacks = 0
        refreshDamageAndTears(player)
    end

    -- Inactive half autonomous co-combat (Forgotten swings/throws handled via MC_POST_KNIFE_UPDATE / MC_POST_KNIFE_INIT)
    if isSoul then
        runDormantSkeletonAssist(player, slotKey, now)
    end
end

local function onEvaluateCache(_, player, cacheFlag)
    if CacheFlag == nil or not hasMarrowResonance(player) then
        return
    end
    local state = resonanceState[getSlotKey(player)]
    local stacks = (state ~= nil and state.stacks) or 0
    if stacks <= 0 then
        return
    end
    if cacheFlag == CacheFlag.CACHE_DAMAGE then
        player.Damage = math.max(0, isFinite(player.Damage) and player.Damage or 3.5) * MarrowResonance.GetResonanceDamageMult(stacks)
    elseif cacheFlag == CacheFlag.CACHE_FIREDELAY then
        getUtils().AddFlatTears(player, MarrowResonance.GetResonanceFlatTps(stacks))
    end
end

local function unregisterCallbacks(mod)
    if not mod or type(mod.RemoveCallback) ~= "function" then
        return
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    mod:RemoveCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    if hasCallback("MC_POST_FIRE_BONE_CLUB") then
        mod:RemoveCallback(ModCallbacks.MC_POST_FIRE_BONE_CLUB, onPostFireBoneClub)
    end
    if hasCallback("MC_POST_KNIFE_INIT") then
        mod:RemoveCallback(ModCallbacks.MC_POST_KNIFE_INIT, onPostKnifeInit)
    end
    if hasCallback("MC_POST_KNIFE_UPDATE") then
        mod:RemoveCallback(ModCallbacks.MC_POST_KNIFE_UPDATE, onPostKnifeUpdate)
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    mod:RemoveCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
end

function MarrowResonance.Init(mod, ctx)
    if modRef ~= nil then
        unregisterCallbacks(modRef)
    end

    modRef = mod
    CompatRef = ctx and ctx.Compat or nil
    RegistryRef = ctx and ctx.Registry or nil
    SaveManagerRef = ctx and ctx.SaveManager or nil
    UtilsRef = (ctx and ctx.Utils) or defaultUtils

    lastFormType = {}
    lastSwitchFrame = {}
    resonanceState = {}
    lastSkeletonSwingFrame = {}
    lastSoulAssistFrame = {}
    prevKnifeSwinging = {}
    prevKnifeFlying = {}
    inResonanceWave = false
    inAutoBone = false

    if not modRef or type(modRef.AddCallback) ~= "function" then
        return
    end

    modRef:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    if hasCallback("MC_POST_FIRE_BONE_CLUB") then
        modRef:AddCallback(ModCallbacks.MC_POST_FIRE_BONE_CLUB, onPostFireBoneClub)
    end
    if hasCallback("MC_POST_KNIFE_INIT") then
        modRef:AddCallback(ModCallbacks.MC_POST_KNIFE_INIT, onPostKnifeInit)
    end
    if hasCallback("MC_POST_KNIFE_UPDATE") then
        modRef:AddCallback(ModCallbacks.MC_POST_KNIFE_UPDATE, onPostKnifeUpdate)
    end
    modRef:AddCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    modRef:AddCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
end

return MarrowResonance
