-- #33 Tainted Bethany Q5 Relic: Seal of Solomon (所罗门封印)
-- On every new room (and on init), all owned Lemegeton item wisps
-- (FamiliarVariant.ITEM_WISP = 237) heal to full MaxHitPoints and gain a 1-hit
-- Shimmer Ward blocking direct damage (MC_ENTITY_TAKE_DMG -> false) and enemy
-- projectiles (MC_PRE_FAMILIAR_COLLISION -> proj:Remove(), return true).
-- Every 3 genuinely combat-shattered item wisps (strictly guarded against room
-- transitions and game exits) fuse into 1 immortal persisted Solomon Core Star
-- (cap 8): granting +0.45 damage, +0.20 flat TPS, +0.5 luck per star and firing
-- periodic 60f Starlight Lasers. Using Lemegeton triggers a coordinated volley
-- from all live item wisps (homing starlight tears) and all Core Stars (1.6x
-- Starlight Laser bursts).

local defaultUtils = require("scripts.core.utils")

local SealOfSolomon = {
    Key = "t_bethany",
}

local MAX_CORE_STARS = 8
local SHATTERS_PER_STAR = 3
local WARD_GRACE_FRAMES = 15

local DMG_PER_STAR = 0.45
local TPS_PER_STAR = 0.20
local LUCK_PER_STAR = 0.50

local STAR_ORBIT_RADIUS = 68.0
local STAR_ANGULAR_SPEED = 0.045
local STAR_LASER_INTERVAL = 60
local STAR_LASER_DMG_MULT = 1.15
local VOLLEY_WISP_DMG_MULT = 1.10
local VOLLEY_STAR_DMG_MULT = 1.60

local modRef = nil
local CompatRef = nil
local RegistryRef = nil
local SaveManagerRef = nil
local UtilsRef = defaultUtils

local gameStarted = false
local roomTransitioning = false
local transitionClearFrame = -1
local wispWardByKey = {}
local wispGraceUntilByKey = {}
local shatteredWispKeys = {}
local lastStarLaserFrame = {}
local lastSyncedStarCount = {}
local inStarlightLaser = false
local fallbackRelicData = {}
local starSprite = nil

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

local function hasSeal(player)
    if player == nil or isPuppetPlayer(player) or isCoopGhost(player) then
        return false, nil
    end
    return getUtils().HasRelic(player, SealOfSolomon.Key, RegistryRef)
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
        local loaded = SaveManagerRef.GetRelicData(player, SealOfSolomon.Key)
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
    if not isFinite(data.brokenWispCounter) or data.brokenWispCounter < 0 then
        data.brokenWispCounter = 0
    else
        data.brokenWispCounter = math.floor(data.brokenWispCounter)
    end
    if not isFinite(data.coreStarCount) or data.coreStarCount < 0 then
        data.coreStarCount = 0
    else
        data.coreStarCount = math.min(MAX_CORE_STARS, math.floor(data.coreStarCount))
    end
    return data
end

local function getItemWispVariant()
    return (FamiliarVariant ~= nil and FamiliarVariant.ITEM_WISP) or 237
end

local function isSameEntity(a, b)
    if a == nil or b == nil then
        return false
    end
    if a == b then
        return true
    end
    return getUtils().GetEntityKey(a) == getUtils().GetEntityKey(b)
end

local function syncStarStats(player, sk, starCount)
    if lastSyncedStarCount[sk] == starCount then
        return
    end
    lastSyncedStarCount[sk] = starCount
    if player ~= nil and type(player.AddCacheFlags) == "function" and type(player.EvaluateItems) == "function" then
        player:AddCacheFlags(CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_FIREDELAY | CacheFlag.CACHE_LUCK)
        player:EvaluateItems()
    end
end

local function grantWispWard(wisp, healFull)
    if wisp == nil then
        return
    end
    if healFull and isFinite(wisp.MaxHitPoints) and wisp.MaxHitPoints > 0 then
        wisp.HitPoints = wisp.MaxHitPoints
    end
    local wKey = getUtils().GetEntityKey(wisp)
    wispWardByKey[wKey] = true
end

local function refreshAllHolderItemWisps(healFull)
    if Isaac == nil or type(Isaac.FindByType) ~= "function" then
        return
    end
    local utils = getUtils()
    local wisps = Isaac.FindByType(EntityType.ENTITY_FAMILIAR, getItemWispVariant()) or {}
    for i = 1, #wisps do
        local w = wisps[i]
        if w ~= nil and (type(w.Exists) ~= "function" or w:Exists()) then
            local owner = utils.ResolveOwnerPlayer(w)
            if hasSeal(owner) then
                grantWispWard(w, healFull)
            end
        end
    end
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
        if utils.IsHostileEnemy(list[i]) then
            foes[#foes + 1] = list[i]
        end
    end
    return foes
end

local function findNearestEnemy(origin, foes)
    local utils = getUtils()
    local best = nil
    local bestDist = math.huge
    for i = 1, #foes do
        local foe = foes[i]
        -- Re-verify liveness so later Core Stars never fire at an enemy killed by an earlier star's laser.
        if foe ~= nil and utils.IsHostileEnemy(foe) and foe.Position ~= nil and origin ~= nil then
            local d = foe.Position:Distance(origin)
            if d < bestDist then
                bestDist = d
                best = foe
            end
        end
    end
    return best, bestDist
end

local function computeCoreStarPositions(player, count, frame)
    local out = {}
    if player == nil or count <= 0 then
        return out
    end
    local basePos = player.Position or Vector(320, 280)
    local baseAngle = (frame or 0) * STAR_ANGULAR_SPEED
    local step = (2.0 * math.pi) / count
    for i = 1, count do
        local a = baseAngle + (i - 1) * step
        out[i] = Vector(basePos.X + math.cos(a) * STAR_ORBIT_RADIUS, basePos.Y + math.sin(a) * STAR_ORBIT_RADIUS)
    end
    return out
end

local function fireStarlightLaser(owner, origin, target, dmgMult)
    if inStarlightLaser or owner == nil or origin == nil or target == nil or target.Position == nil then
        return
    end
    local utils = getUtils()
    local baseDmg = math.max(1.0, isFinite(owner.Damage) and owner.Damage or 3.5)
    local diff = target.Position - origin
    local angle = (diff:LengthSquared() > 1) and math.deg(math.atan(diff.Y, diff.X)) or 0
    local dist = origin:Distance(target.Position)

    inStarlightLaser = true
    if EntityLaser ~= nil and type(EntityLaser.ShootAngle) == "function" then
        local beamVar = (LaserVariant ~= nil and LaserVariant.LIGHT_BEAM) or 5
        local okBeam, beam = pcall(EntityLaser.ShootAngle, beamVar, origin, angle, 10, Vector(0, 0), owner)
        if okBeam and beam ~= nil then
            beam.DisableFollowParent = true
            beam.CollisionDamage = 0
            if type(beam.SetMaxDistance) == "function" then
                pcall(beam.SetMaxDistance, beam, math.max(24, dist))
            end
            if Color ~= nil then
                beam.Color = Color(1.0, 0.9, 0.55, 1.0, 0.25, 0.15, 0.35)
            end
            if type(beam.RecalculateSamplesNextUpdate) == "function" then
                pcall(beam.RecalculateSamplesNextUpdate, beam)
            end
        end
    end
    if type(target.TakeDamage) == "function" then
        pcall(target.TakeDamage, target, baseDmg * dmgMult, DamageFlag.DAMAGE_LASER or 0, utils.MakeEntityRef(owner), 0)
    end
    inStarlightLaser = false
end

local function consumeWispWard(wisp, now)
    local utils = getUtils()
    local wKey = utils.GetEntityKey(wisp)
    wispWardByKey[wKey] = false
    wispGraceUntilByKey[wKey] = now + WARD_GRACE_FRAMES
    if SoundEffect ~= nil and SoundEffect.SOUND_HOLY_MANTLE ~= nil then
        utils.PlaySound(SoundEffect.SOUND_HOLY_MANTLE, 0.5, 1.25)
    end
    if Isaac ~= nil and type(Isaac.Spawn) == "function" and EffectVariant ~= nil and wisp.Position ~= nil then
        local okEff, rawEff = pcall(Isaac.Spawn, EntityType.ENTITY_EFFECT, EffectVariant.POOF01 or 15, 0, wisp.Position, Vector(0, 0), wisp)
        if okEff and rawEff ~= nil then
            local eff = (type(rawEff.ToEffect) == "function" and rawEff:ToEffect()) or rawEff
            eff.CollisionDamage = 0
            eff.SpriteScale = Vector(0.65, 0.65)
            pcall(function()
                eff.Scale = 0.65
            end)
        end
    end
end

local function handleItemWispShatter(entity, fromKill)
    if entity == nil or entity.Type ~= EntityType.ENTITY_FAMILIAR or entity.Variant ~= getItemWispVariant() then
        return
    end
    local now = getFrameCount()
    if roomTransitioning or (transitionClearFrame >= 0 and now <= transitionClearFrame) then
        return
    end

    if not fromKill then
        local lethal = (isFinite(entity.HitPoints) and entity.HitPoints <= 0)
        if not lethal and type(entity.IsDead) == "function" then
            local okDead, dead = pcall(entity.IsDead, entity)
            lethal = okDead and dead == true
        end
        if not lethal then
            return
        end
    end

    local utils = getUtils()
    local wKey = utils.GetEntityKey(entity)
    if shatteredWispKeys[wKey] then
        return
    end

    local owner = utils.ResolveOwnerPlayer(entity)
    if not hasSeal(owner) then
        return
    end

    shatteredWispKeys[wKey] = true
    wispWardByKey[wKey] = nil
    wispGraceUntilByKey[wKey] = nil

    local rData = getOrInitRelicData(owner)
    rData.brokenWispCounter = rData.brokenWispCounter + 1
    while rData.brokenWispCounter >= SHATTERS_PER_STAR do
        rData.brokenWispCounter = rData.brokenWispCounter - SHATTERS_PER_STAR
        if rData.coreStarCount < MAX_CORE_STARS then
            rData.coreStarCount = rData.coreStarCount + 1
            syncStarStats(owner, getSlotKey(owner), rData.coreStarCount)
            if SoundEffect ~= nil and SoundEffect.SOUND_SUPERHOLY ~= nil then
                utils.PlaySound(SoundEffect.SOUND_SUPERHOLY, 0.85, 1.15)
            end
        end
    end
end

function SealOfSolomon.HasShimmerWard(wisp)
    if wisp == nil then
        return false
    end
    return wispWardByKey[getUtils().GetEntityKey(wisp)] == true
end

local function resetRuntimeState()
    roomTransitioning = false
    transitionClearFrame = -1
    wispWardByKey = {}
    wispGraceUntilByKey = {}
    shatteredWispKeys = {}
    lastStarLaserFrame = {}
    lastSyncedStarCount = {}
    inStarlightLaser = false
end

local function onPostAddCollectible(_, collectibleId, _charge, _firstTime, _slot, _varData, player)
    if player == nil or isPuppetPlayer(player) then
        return
    end
    local reg = RegistryRef
    local def = (reg ~= nil and type(reg.GetByKey) == "function") and reg.GetByKey(SealOfSolomon.Key) or nil
    if def ~= nil and def.itemId == collectibleId then
        refreshAllHolderItemWisps(true)
    end
end

local function onFamiliarInit(_, familiar)
    if familiar == nil or familiar.Variant ~= getItemWispVariant() then
        return
    end
    local owner = getUtils().ResolveOwnerPlayer(familiar)
    if hasSeal(owner) then
        grantWispWard(familiar, false)
    end
end

local function onEntityTakeDmgFamiliar(_, entity, amount)
    if entity == nil or entity.Type ~= EntityType.ENTITY_FAMILIAR or entity.Variant ~= getItemWispVariant() then
        return nil
    end
    if not isFinite(amount) or amount <= 0 then
        return nil
    end
    local owner = getUtils().ResolveOwnerPlayer(entity)
    if not hasSeal(owner) then
        return nil
    end
    local now = getFrameCount()
    local wKey = getUtils().GetEntityKey(entity)
    if wispWardByKey[wKey] == true then
        consumeWispWard(entity, now)
        return false
    end
    if type(wispGraceUntilByKey[wKey]) == "number" and now <= wispGraceUntilByKey[wKey] then
        return false
    end
    return nil
end

local function onPreFamiliarCollision(_, familiar, collider)
    if familiar == nil or collider == nil or familiar.Variant ~= getItemWispVariant() then
        return nil
    end
    if collider.Type ~= EntityType.ENTITY_PROJECTILE then
        return nil
    end
    local owner = getUtils().ResolveOwnerPlayer(familiar)
    if not hasSeal(owner) then
        return nil
    end
    local proj = (type(collider.ToProjectile) == "function" and collider:ToProjectile()) or collider
    if EntityFlag ~= nil and EntityFlag.FLAG_FRIENDLY ~= nil and type(proj.HasEntityFlags) == "function" then
        local okF, f = pcall(proj.HasEntityFlags, proj, EntityFlag.FLAG_FRIENDLY)
        if okF and f == true then
            return nil
        end
    end
    if ProjectileFlags ~= nil and ProjectileFlags.CANT_HIT_PLAYER ~= nil and type(proj.HasProjectileFlags) == "function" then
        local okC, c = pcall(proj.HasProjectileFlags, proj, ProjectileFlags.CANT_HIT_PLAYER)
        if okC and c == true then
            return nil
        end
    end

    local now = getFrameCount()
    local wKey = getUtils().GetEntityKey(familiar)
    local hasWard = (wispWardByKey[wKey] == true)
    local inGrace = (type(wispGraceUntilByKey[wKey]) == "number" and now <= wispGraceUntilByKey[wKey])
    if not hasWard and not inGrace then
        return nil
    end
    if hasWard then
        consumeWispWard(familiar, now)
    end
    if type(proj.Remove) == "function" then
        pcall(proj.Remove, proj)
    end
    -- Real REPENTOGON MC_PRE_FAMILIAR_COLLISION: return true to cleanly ignore collision.
    return true
end

local function onPostEntityKillFamiliar(_, entity)
    handleItemWispShatter(entity, true)
end

local function onPostEntityRemoveFamiliar(_, entity)
    handleItemWispShatter(entity, false)
end

local function onUseLemegeton(_, _itemId, _rng, player)
    if not hasSeal(player) then
        return nil
    end
    local utils = getUtils()
    local foes = snapshotHostileEnemies()
    local baseDmg = math.max(1.0, isFinite(player.Damage) and player.Damage or 3.5)
    local aim = (type(player.GetAimDirection) == "function" and player:GetAimDirection()) or Vector(1, 0)
    if aim:LengthSquared() < 0.01 then
        aim = Vector(1, 0)
    end

    -- All live owned item wisps fire homing starlight tears
    if Isaac ~= nil and type(Isaac.FindByType) == "function" then
        local wisps = Isaac.FindByType(EntityType.ENTITY_FAMILIAR, getItemWispVariant()) or {}
        for i = 1, #wisps do
            local w = wisps[i]
            if w ~= nil and (type(w.Exists) ~= "function" or w:Exists()) and isSameEntity(utils.ResolveOwnerPlayer(w), player) then
                local origin = w.Position or player.Position or Vector(320, 280)
                local target = findNearestEnemy(origin, foes)
                local dir = (target ~= nil and target.Position ~= nil) and (target.Position - origin):Normalized() or aim:Normalized()
                if dir:LengthSquared() < 0.01 then
                    dir = Vector(1, 0)
                end
                local tear = utils.SafeSpawnTear(player, 0, origin, dir * 11.0, baseDmg * VOLLEY_WISP_DMG_MULT, 1.0)
                if tear ~= nil then
                    if TearFlags ~= nil and TearFlags.TEAR_HOMING ~= nil then
                        utils.AddTearFlag(tear, TearFlags.TEAR_HOMING)
                    end
                    if Color ~= nil then
                        tear.Color = Color(1.0, 0.88, 0.45, 1.0, 0.2, 0.1, 0.3)
                    end
                end
            end
        end
    end

    -- All immortal Core Stars fire enhanced 1.6x Starlight Laser bursts
    local rData = getOrInitRelicData(player)
    if rData.coreStarCount > 0 and #foes > 0 then
        local positions = computeCoreStarPositions(player, rData.coreStarCount, getFrameCount())
        for i = 1, #positions do
            local target = findNearestEnemy(positions[i], foes)
            if target ~= nil then
                fireStarlightLaser(player, positions[i], target, VOLLEY_STAR_DMG_MULT)
            end
        end
    end
    if SoundEffect ~= nil and SoundEffect.SOUND_HOLY ~= nil then
        utils.PlaySound(SoundEffect.SOUND_HOLY, 0.8, 1.15)
    end
    return nil
end

local function onEvaluateCache(_, player, cacheFlag)
    if not hasSeal(player) then
        return
    end
    local rData = getOrInitRelicData(player)
    local stars = rData.coreStarCount or 0
    if stars <= 0 then
        return
    end
    if cacheFlag == CacheFlag.CACHE_DAMAGE then
        player.Damage = (isFinite(player.Damage) and player.Damage or 3.5) + stars * DMG_PER_STAR
    elseif cacheFlag == CacheFlag.CACHE_FIREDELAY then
        getUtils().AddFlatTears(player, stars * TPS_PER_STAR)
    elseif cacheFlag == CacheFlag.CACHE_LUCK then
        player.Luck = (isFinite(player.Luck) and player.Luck or 0.0) + stars * LUCK_PER_STAR
    end
end

local function onPostPeffectUpdate(_, player)
    if not hasSeal(player) then
        return
    end
    local sk = getSlotKey(player)
    local rData = getOrInitRelicData(player)
    local stars = rData.coreStarCount or 0
    syncStarStats(player, sk, stars)

    if stars <= 0 then
        return
    end
    local now = getFrameCount()
    local prev = lastStarLaserFrame[sk] or -999
    if (now - prev) < STAR_LASER_INTERVAL then
        return
    end
    local foes = snapshotHostileEnemies()
    if #foes == 0 then
        return
    end
    lastStarLaserFrame[sk] = now
    local positions = computeCoreStarPositions(player, stars, now)
    for i = 1, #positions do
        local target = findNearestEnemy(positions[i], foes)
        if target ~= nil then
            fireStarlightLaser(player, positions[i], target, STAR_LASER_DMG_MULT)
        end
    end
end

local function getStarSprite()
    if starSprite ~= nil then
        return starSprite
    end
    if Sprite == nil then
        return nil
    end
    local ok, spr = pcall(function()
        local s = Sprite()
        s:Load("gfx/effects/apex_q5_aura.anm2", true)
        s:Play("Idle", true)
        s.Scale = Vector(0.32, 0.32)
        if Color ~= nil then
            s.Color = Color(1.0, 0.88, 0.45, 0.92, 0.25, 0.1, 0.35)
        end
        return s
    end)
    if ok then
        starSprite = spr
    end
    return starSprite
end

local function onPostRender()
    local game = getGame()
    if not game or type(game.GetRoom) ~= "function" then
        return
    end
    local room = game:GetRoom()
    local utils = getUtils()
    if utils.IsWaterReflectPass(room) then
        return
    end
    local spr = getStarSprite()
    if spr == nil or type(game.GetNumPlayers) ~= "function" or type(game.GetPlayer) ~= "function" then
        return
    end
    local now = getFrameCount()
    if type(spr.SetFrame) == "function" then
        spr:SetFrame("Idle", now % 12)
    end
    local numP = game:GetNumPlayers()
    for i = 0, numP - 1 do
        local p = game:GetPlayer(i)
        if hasSeal(p) then
            local rData = getOrInitRelicData(p)
            local stars = rData.coreStarCount or 0
            if stars > 0 then
                local positions = computeCoreStarPositions(p, stars, now)
                for j = 1, #positions do
                    local screenPos = utils.GetScreenRenderPos(room, positions[j], nil)
                    if screenPos ~= nil then
                        spr:Render(screenPos)
                    end
                end
            end
        end
    end
end

local function onPreRoomTransition()
    roomTransitioning = true
end

local function onPostNewRoom()
    roomTransitioning = false
    transitionClearFrame = getFrameCount() + 1
    shatteredWispKeys = {}
    wispGraceUntilByKey = {}
    inStarlightLaser = false
    refreshAllHolderItemWisps(true)
end

local function onPostNewLevel()
    roomTransitioning = false
    transitionClearFrame = getFrameCount() + 1
end

local function onPostGameStarted()
    gameStarted = true
    resetRuntimeState()
    refreshAllHolderItemWisps(false)
end

local function onPreGameExit()
    gameStarted = false
    roomTransitioning = true
    lastSyncedStarCount = {}
    lastStarLaserFrame = {}
end

local function unregisterCallbacks(mod)
    if not mod or type(mod.RemoveCallback) ~= "function" then
        return
    end
    mod:RemoveCallback(ModCallbacks.MC_FAMILIAR_INIT, onFamiliarInit)
    if hasCallback("MC_POST_ADD_COLLECTIBLE") then
        mod:RemoveCallback(ModCallbacks.MC_POST_ADD_COLLECTIBLE, onPostAddCollectible)
    end
    mod:RemoveCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, onEntityTakeDmgFamiliar)
    mod:RemoveCallback(ModCallbacks.MC_PRE_FAMILIAR_COLLISION, onPreFamiliarCollision)
    mod:RemoveCallback(ModCallbacks.MC_POST_ENTITY_KILL, onPostEntityKillFamiliar)
    mod:RemoveCallback(ModCallbacks.MC_POST_ENTITY_REMOVE, onPostEntityRemoveFamiliar)
    if CollectibleType ~= nil and CollectibleType.COLLECTIBLE_LEMEGETON ~= nil then
        mod:RemoveCallback(ModCallbacks.MC_USE_ITEM, onUseLemegeton)
    end
    mod:RemoveCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
    mod:RemoveCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    mod:RemoveCallback(ModCallbacks.MC_POST_RENDER, onPostRender)
    if hasCallback("MC_PRE_CHANGE_ROOM") then
        mod:RemoveCallback(ModCallbacks.MC_PRE_CHANGE_ROOM, onPreRoomTransition)
    end
    if hasCallback("MC_PRE_ROOM_EXIT") then
        mod:RemoveCallback(ModCallbacks.MC_PRE_ROOM_EXIT, onPreRoomTransition)
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    mod:RemoveCallback(ModCallbacks.MC_POST_NEW_LEVEL, onPostNewLevel)
    mod:RemoveCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    mod:RemoveCallback(ModCallbacks.MC_PRE_GAME_EXIT, onPreGameExit)
end

function SealOfSolomon.Init(mod, ctx)
    if modRef ~= nil then
        unregisterCallbacks(modRef)
    end

    modRef = mod
    CompatRef = (ctx and ctx.Compat) or nil
    RegistryRef = (ctx and ctx.Registry) or nil
    SaveManagerRef = (ctx and ctx.SaveManager) or nil
    UtilsRef = (ctx and ctx.Utils) or defaultUtils

    gameStarted = false
    fallbackRelicData = {}
    starSprite = nil
    resetRuntimeState()

    if not modRef or type(modRef.AddCallback) ~= "function" then
        return
    end

    modRef:AddCallback(ModCallbacks.MC_FAMILIAR_INIT, onFamiliarInit, getItemWispVariant())
    if hasCallback("MC_POST_ADD_COLLECTIBLE") then
        modRef:AddCallback(ModCallbacks.MC_POST_ADD_COLLECTIBLE, onPostAddCollectible)
    end
    modRef:AddCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, onEntityTakeDmgFamiliar, EntityType.ENTITY_FAMILIAR)
    modRef:AddCallback(ModCallbacks.MC_PRE_FAMILIAR_COLLISION, onPreFamiliarCollision, getItemWispVariant())
    modRef:AddCallback(ModCallbacks.MC_POST_ENTITY_KILL, onPostEntityKillFamiliar, EntityType.ENTITY_FAMILIAR)
    modRef:AddCallback(ModCallbacks.MC_POST_ENTITY_REMOVE, onPostEntityRemoveFamiliar, EntityType.ENTITY_FAMILIAR)
    if CollectibleType ~= nil and CollectibleType.COLLECTIBLE_LEMEGETON ~= nil then
        modRef:AddCallback(ModCallbacks.MC_USE_ITEM, onUseLemegeton, CollectibleType.COLLECTIBLE_LEMEGETON)
    end
    modRef:AddCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
    modRef:AddCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    modRef:AddCallback(ModCallbacks.MC_POST_RENDER, onPostRender)
    if hasCallback("MC_PRE_CHANGE_ROOM") then
        modRef:AddCallback(ModCallbacks.MC_PRE_CHANGE_ROOM, onPreRoomTransition)
    end
    if hasCallback("MC_PRE_ROOM_EXIT") then
        modRef:AddCallback(ModCallbacks.MC_PRE_ROOM_EXIT, onPreRoomTransition)
    end
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_LEVEL, onPostNewLevel)
    modRef:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    modRef:AddCallback(ModCallbacks.MC_PRE_GAME_EXIT, onPreGameExit)
end

return SealOfSolomon
