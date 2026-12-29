-- #29 Tainted Lilith Q5 Relic: Umbilical Scourge (脐带鞭挞)
-- Consecutive Gello (FamiliarVariant.UMBILICAL_BABY = 240) physical whip strikes
-- stack Whip Rhythm (max 10, 180f decay): scaling whip damage (+10%/stack via
-- native { Damage = ... }), extending launch reach and CACHE_RANGE, and emitting
-- bullet-clearing blood arcs. Every 5th whip hit evolves into a Twin-Whip Cross
-- Slash dealing 2.5x AoE crit damage (110px) with room-clamped gentle enemy pull
-- (130px) and twin visual CLEAVER_SLASH effects (CollisionDamage = 0).

local defaultUtils = require("scripts.core.utils")

local UmbilicalScourge = {
    Key = "t_lilith",
}

local MAX_RHYTHM_STACKS = 10
local RHYTHM_DECAY_FRAMES = 180
local WHIP_DMG_PER_STACK = 0.10
local RANGE_TILES_PER_STACK = 0.35
local RANGE_UNITS_PER_TILE = 40.0
local STRIKE_DEBOUNCE_FRAMES = 6
local ENEMY_STRIKE_DEBOUNCE_FRAMES = 10
local BASE_BULLET_CLEAR_RADIUS = 52.0
local BULLET_CLEAR_PER_STACK = 4.0

local TWIN_WHIP_EVERY = 5
local TWIN_WHIP_CRIT_MULT = 2.5
local TWIN_WHIP_AOE_RADIUS = 110.0
local TWIN_WHIP_PULL_RADIUS = 130.0
local TWIN_WHIP_PULL_NORMAL = 18.0
local TWIN_WHIP_PULL_BOSS = 6.0
local ROOM_PULL_MARGIN = 24.0

local LAUNCH_BOOST_PER_STACK = 0.06
local LAUNCH_SPEED_CAP = 22.0
local LAUNCH_BOOST_COOLDOWN = 10

local modRef = nil
local CompatRef = nil
local RegistryRef = nil
local SaveManagerRef = nil
local UtilsRef = defaultUtils

local gameStarted = false
local rhythmBySlot = {}
local lastSyncedStacks = {}
local lastStrikeFrame = {}
local lastEnemyHitFrame = {}
local fifthCritFrameByEnemy = {}
local syntheticFifthFrameByEnemy = {}
local activeWhipUntilByGello = {}
local lastLaunchBoostFrame = {}
local inWhipSlash = false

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

local function hasUmbilicalScourge(player)
    if player == nil or isPuppetPlayer(player) or isCoopGhost(player) then
        return false, nil
    end
    return getUtils().HasRelic(player, UmbilicalScourge.Key, RegistryRef)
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

local function getGelloVariant()
    return (FamiliarVariant ~= nil and FamiliarVariant.UMBILICAL_BABY) or 240
end

local function isOwnedGello(entity)
    if entity == nil then
        return nil
    end
    local okType, eType = pcall(function()
        return entity.Type
    end)
    if not okType or eType ~= EntityType.ENTITY_FAMILIAR then
        return nil
    end
    local okVar, eVar = pcall(function()
        return entity.Variant
    end)
    if not okVar or eVar ~= getGelloVariant() then
        return nil
    end
    local owner = getUtils().ResolveOwnerPlayer(entity)
    if not hasUmbilicalScourge(owner) then
        return nil
    end
    return owner
end

local function getOrInitRhythm(sk)
    local st = rhythmBySlot[sk]
    if type(st) ~= "table" then
        st = {
            stacks = 0,
            hitCounter = 0,
            expireFrame = -1,
        }
        rhythmBySlot[sk] = st
    end
    return st
end

local function syncRangeCache(player, sk, stacks)
    if lastSyncedStacks[sk] == stacks then
        return
    end
    lastSyncedStacks[sk] = stacks
    if player ~= nil and type(player.AddCacheFlags) == "function" and type(player.EvaluateItems) == "function" then
        player:AddCacheFlags(CacheFlag.CACHE_RANGE)
        player:EvaluateItems()
    end
end

local function clampToRoomInterior(pos)
    local game = getGame()
    local room = (game and type(game.GetRoom) == "function") and game:GetRoom() or nil
    if room == nil or type(room.GetTopLeftPos) ~= "function" or type(room.GetBottomRightPos) ~= "function" then
        return pos
    end
    local tl = room:GetTopLeftPos()
    local br = room:GetBottomRightPos()
    if tl == nil or br == nil then
        return pos
    end
    local minX = (tl.X or 60) + ROOM_PULL_MARGIN
    local minY = (tl.Y or 140) + ROOM_PULL_MARGIN
    local maxX = (br.X or 580) - ROOM_PULL_MARGIN
    local maxY = (br.Y or 420) - ROOM_PULL_MARGIN
    if minX > maxX then
        minX, maxX = tl.X or 60, br.X or 580
    end
    if minY > maxY then
        minY, maxY = tl.Y or 140, br.Y or 420
    end
    return Vector(
        math.max(minX, math.min(maxX, pos.X)),
        math.max(minY, math.min(maxY, pos.Y))
    )
end

local function isGelloActivelyWhipping(gello, now)
    if gello == nil then
        return false
    end
    local speed = (gello.Velocity ~= nil) and gello.Velocity:Length() or 0
    if speed > 4.0 then
        return true
    end
    local gKey = getUtils().GetEntityKey(gello)
    local untilFrame = activeWhipUntilByGello[gKey]
    return type(untilFrame) == "number" and now <= untilFrame
end

local function hasActiveWhipNearTarget(owner, targetPos, now)
    if owner == nil or targetPos == nil or Isaac == nil or type(Isaac.FindByType) ~= "function" then
        return false
    end
    local utils = getUtils()
    local ownerKey = utils.GetEntityKey(owner)
    local gellos = Isaac.FindByType(EntityType.ENTITY_FAMILIAR, getGelloVariant()) or {}
    for i = 1, #gellos do
        local g = gellos[i]
        if g ~= nil and (type(g.Exists) ~= "function" or g:Exists()) then
            local gOwner = utils.ResolveOwnerPlayer(g)
            if gOwner ~= nil and utils.GetEntityKey(gOwner) == ownerKey then
                if isGelloActivelyWhipping(g, now) and g.Position ~= nil and g.Position:Distance(targetPos) <= 95.0 then
                    return true
                end
            end
        end
    end
    return false
end

local function isSafePullDestination(room, foe, pos)
    if room == nil or pos == nil then
        return true
    end
    local isFlying = (type(foe.IsFlying) == "function" and foe:IsFlying() == true)
    if type(room.GetGridCollisionAtPos) == "function" then
        local okCol, col = pcall(room.GetGridCollisionAtPos, room, pos)
        if okCol and type(col) == "number" and GridCollisionClass ~= nil then
            if isFlying then
                return col ~= GridCollisionClass.COLLISION_WALL
            end
            return col == GridCollisionClass.COLLISION_NONE
        end
    elseif type(room.GetGridEntityFromPos) == "function" then
        local okG, grid = pcall(room.GetGridEntityFromPos, room, pos)
        if okG and grid ~= nil then
            local col = grid.CollisionClass or 0
            if isFlying then
                return GridCollisionClass == nil or col ~= GridCollisionClass.COLLISION_WALL
            end
            return GridCollisionClass == nil or col == GridCollisionClass.COLLISION_NONE
        end
    end
    return true
end

local function spawnSlashVisual(pos, owner, isTwin)
    if Isaac == nil or type(Isaac.Spawn) ~= "function" or EffectVariant == nil then
        return
    end
    if isTwin then
        local slashVar = EffectVariant.CLEAVER_SLASH or EffectVariant.BLOOD_EXPLOSION or 176
        local angles = { -45, 45 }
        for i = 1, 2 do
            local ok, rawEff = pcall(Isaac.Spawn, EntityType.ENTITY_EFFECT, slashVar, 0, pos, Vector(0, 0), owner)
            if ok and rawEff ~= nil then
                local eff = (type(rawEff.ToEffect) == "function" and rawEff:ToEffect()) or rawEff
                eff.CollisionDamage = 0
                if type(eff.GetSprite) == "function" then
                    local spr = eff:GetSprite()
                    if spr ~= nil then
                        spr.Rotation = angles[i]
                    end
                end
                if Color ~= nil then
                    eff.Color = Color(1.0, 0.2, 0.35, 0.95, 0.25, 0.0, 0.05)
                end
            end
        end
    else
        local var = EffectVariant.BLOOD_EXPLOSION or 2
        local ok, rawEff = pcall(Isaac.Spawn, EntityType.ENTITY_EFFECT, var, 0, pos, Vector(0, 0), owner)
        if ok and rawEff ~= nil then
            local eff = (type(rawEff.ToEffect) == "function" and rawEff:ToEffect()) or rawEff
            eff.CollisionDamage = 0
            eff.SpriteScale = Vector(0.7, 0.7)
            pcall(function()
                eff.Scale = 0.7
            end)
        end
    end
end

local function triggerTwinWhipCrossSlash(owner, primaryTarget, impactPos, baseDmg)
    if inWhipSlash or owner == nil or impactPos == nil then
        return
    end
    local utils = getUtils()
    inWhipSlash = true

    utils.ClearEnemyProjectiles(impactPos, TWIN_WHIP_AOE_RADIUS)
    spawnSlashVisual(impactPos, owner, true)
    if SoundEffect ~= nil and SoundEffect.SOUND_WHIP_HIT ~= nil then
        utils.PlaySound(SoundEffect.SOUND_WHIP_HIT, 1.0, 1.0)
    end

    if Isaac ~= nil and type(Isaac.GetRoomEntities) == "function" then
        local okList, list = pcall(Isaac.GetRoomEntities)
        if okList and type(list) == "table" then
            local foes = {}
            for i = 1, #list do
                if utils.IsHostileEnemy(list[i]) then
                    foes[#foes + 1] = list[i]
                end
            end
            local primaryKey = primaryTarget and utils.GetEntityKey(primaryTarget) or nil
            local critDmg = math.max(1.0, baseDmg) * TWIN_WHIP_CRIT_MULT
            local ownerRef = utils.MakeEntityRef(owner)
            local game = getGame()
            local room = (game and type(game.GetRoom) == "function") and game:GetRoom() or nil

            for i = 1, #foes do
                local foe = foes[i]
                if foe.Position ~= nil then
                    local fKey = utils.GetEntityKey(foe)
                    local dist = foe.Position:Distance(impactPos)
                    if dist <= TWIN_WHIP_AOE_RADIUS and fKey ~= primaryKey and type(foe.TakeDamage) == "function" then
                        pcall(foe.TakeDamage, foe, critDmg, 0, ownerRef, 0)
                    end
                    if dist <= TWIN_WHIP_PULL_RADIUS and dist > 6.0 and fKey ~= primaryKey then
                        local isBoss = (type(foe.IsBoss) == "function" and foe:IsBoss() == true)
                        local pull = math.min(dist - 4.0, isBoss and TWIN_WHIP_PULL_BOSS or TWIN_WHIP_PULL_NORMAL)
                        local dir = (impactPos - foe.Position):Normalized()
                        local nextPos = clampToRoomInterior(foe.Position + dir * pull)
                        if isSafePullDestination(room, foe, nextPos) then
                            foe.Position = nextPos
                        else
                            local halfPos = clampToRoomInterior(foe.Position + dir * (pull * 0.5))
                            if isSafePullDestination(room, foe, halfPos) then
                                foe.Position = halfPos
                            end
                        end
                    end
                end
            end
        end
    end

    inWhipSlash = false
end

local function processWhipStrike(owner, target, rawDamage, fromTakeDmg)
    local utils = getUtils()
    local now = getFrameCount()
    local sk = getSlotKey(owner)
    local enemyKey = sk .. ":" .. utils.GetEntityKey(target)

    -- Deduplicate same-frame MC_ENTITY_TAKE_DMG + MC_POST_FAMILIAR_COLLISION
    local prevEnemyFrame = lastEnemyHitFrame[enemyKey] or -999
    if (now - prevEnemyFrame) < ENEMY_STRIKE_DEBOUNCE_FRAMES then
        if not fromTakeDmg then
            return nil
        end
        -- Cancel the redundant vanilla melee hit when collision-first 5th hit already dealt synthetic 2.5x crit.
        local prevSynth = syntheticFifthFrameByEnemy[enemyKey]
        if prevSynth ~= nil and (now - prevSynth) <= 1 then
            syntheticFifthFrameByEnemy[enemyKey] = nil
            return false
        end
        if fifthCritFrameByEnemy[enemyKey] == now then
            return nil
        end
        local stExisting = getOrInitRhythm(sk)
        if stExisting.stacks > 0 then
            return { Damage = rawDamage * (1.0 + stExisting.stacks * WHIP_DMG_PER_STACK) }
        end
        return nil
    end

    local prevSlotFrame = lastStrikeFrame[sk] or -999
    if (now - prevSlotFrame) < STRIKE_DEBOUNCE_FRAMES then
        if not fromTakeDmg then
            return nil
        end
        local prevSynth = syntheticFifthFrameByEnemy[enemyKey]
        if prevSynth ~= nil and (now - prevSynth) <= 1 then
            syntheticFifthFrameByEnemy[enemyKey] = nil
            return false
        end
        if fifthCritFrameByEnemy[enemyKey] == now then
            return nil
        end
        local stExisting = getOrInitRhythm(sk)
        if stExisting.stacks > 0 then
            return { Damage = rawDamage * (1.0 + stExisting.stacks * WHIP_DMG_PER_STACK) }
        end
        return nil
    end

    lastEnemyHitFrame[enemyKey] = now
    lastStrikeFrame[sk] = now

    local st = getOrInitRhythm(sk)
    st.stacks = math.min(MAX_RHYTHM_STACKS, st.stacks + 1)
    st.hitCounter = st.hitCounter + 1
    st.expireFrame = now + RHYTHM_DECAY_FRAMES
    syncRangeCache(owner, sk, st.stacks)

    local impactPos = (target ~= nil and target.Position) or owner.Position or Vector(320, 280)
    local baseDmg = isFinite(rawDamage) and rawDamage > 0 and rawDamage or math.max(3.5, owner.Damage or 3.5)

    if (st.hitCounter % TWIN_WHIP_EVERY) == 0 then
        fifthCritFrameByEnemy[enemyKey] = now
        triggerTwinWhipCrossSlash(owner, target, impactPos, baseDmg)
        if fromTakeDmg then
            return { Damage = baseDmg * TWIN_WHIP_CRIT_MULT }
        else
            syntheticFifthFrameByEnemy[enemyKey] = now
            inWhipSlash = true
            if type(target.TakeDamage) == "function" then
                pcall(target.TakeDamage, target, baseDmg * TWIN_WHIP_CRIT_MULT, 0, utils.MakeEntityRef(owner), 0)
            end
            inWhipSlash = false
            return nil
        end
    end

    utils.ClearEnemyProjectiles(impactPos, BASE_BULLET_CLEAR_RADIUS + st.stacks * BULLET_CLEAR_PER_STACK)
    spawnSlashVisual(impactPos, owner, false)
    if SoundEffect ~= nil and SoundEffect.SOUND_WHIP ~= nil then
        utils.PlaySound(SoundEffect.SOUND_WHIP, 0.7, 1.0 + st.stacks * 0.03)
    end

    if fromTakeDmg then
        return { Damage = baseDmg * (1.0 + st.stacks * WHIP_DMG_PER_STACK) }
    end
    return nil
end

function UmbilicalScourge.GetWhipRhythm(player)
    if player == nil then
        return 0
    end
    local sk = getSlotKey(player)
    local st = rhythmBySlot[sk]
    return (type(st) == "table" and st.stacks) or 0
end

local function resetRuntimeState()
    rhythmBySlot = {}
    lastSyncedStacks = {}
    lastStrikeFrame = {}
    lastEnemyHitFrame = {}
    fifthCritFrameByEnemy = {}
    syntheticFifthFrameByEnemy = {}
    activeWhipUntilByGello = {}
    lastLaunchBoostFrame = {}
    inWhipSlash = false
end

local function onEntityTakeDmg(_, entity, amount, flags, source, _countdown, extraSource)
    if inWhipSlash or entity == nil or source == nil or source.Entity == nil then
        return nil
    end
    if not getUtils().IsHostileEnemy(entity) then
        return nil
    end
    -- 1. Repentance+ exact attribution: Entity_Familiar::ai_umbilical_baby passes ExtraSource = Gello.
    local owner = nil
    if (type(extraSource) == "table" or type(extraSource) == "userdata") and extraSource.Entity ~= nil then
        owner = isOwnedGello(extraSource.Entity)
    end
    -- 2. Direct Gello source (synthetic / modded calls).
    if owner == nil then
        owner = isOwnedGello(source.Entity)
    end
    -- 3. 1.0.12e parity (where ExtraSource is dropped): ai_umbilical_baby sets Source.Entity = EntityPlayer
    -- with non-laser/explosion/fire/poison/acid melee flags while an owned Gello is actively whipping near target.
    if owner == nil and source.Entity.Type == EntityType.ENTITY_PLAYER and type(source.Entity.ToPlayer) == "function" then
        local pl = source.Entity:ToPlayer()
        if hasUmbilicalScourge(pl) then
            local nonWhipFlags = 0
            if DamageFlag ~= nil then
                nonWhipFlags = (DamageFlag.DAMAGE_LASER or 0)
                    | (DamageFlag.DAMAGE_EXPLOSION or 0)
                    | (DamageFlag.DAMAGE_FIRE or 0)
                    | (DamageFlag.DAMAGE_POISON_BURN or 0)
                    | (DamageFlag.DAMAGE_ACID or 0)
            end
            if ((flags or 0) & nonWhipFlags) == 0 and hasActiveWhipNearTarget(pl, entity.Position, getFrameCount()) then
                owner = pl
            end
        end
    end
    if owner == nil then
        return nil
    end
    return processWhipStrike(owner, entity, amount, true)
end

local function onPostFamiliarCollision(_, familiar, collider)
    if inWhipSlash or familiar == nil or collider == nil then
        return
    end
    local owner = isOwnedGello(familiar)
    if owner == nil then
        return
    end
    if not getUtils().IsHostileEnemy(collider) then
        return
    end
    -- Idle / hovering Gello deals zero vanilla whip damage and must NOT stack Whip Rhythm or deal synthetic hits.
    if not isGelloActivelyWhipping(familiar, getFrameCount()) then
        return
    end
    local baseDmg = math.max(3.5, (isFinite(owner.Damage) and owner.Damage or 3.5) * 2.0)
    processWhipStrike(owner, collider, baseDmg, false)
end

local function onFamiliarUpdate(_, familiar)
    if familiar == nil or familiar.Variant ~= getGelloVariant() then
        return
    end
    local owner = isOwnedGello(familiar)
    if owner == nil then
        return
    end
    if familiar.Velocity == nil or familiar.Position == nil or owner.Position == nil then
        return
    end
    local now = getFrameCount()
    local gKey = getUtils().GetEntityKey(familiar)
    local speed = familiar.Velocity:Length()
    if speed > 4.0 then
        activeWhipUntilByGello[gKey] = now + 6
    end
    local sk = getSlotKey(owner)
    local st = rhythmBySlot[sk]
    if st == nil or st.stacks <= 0 or speed <= 5.0 then
        return
    end
    local outward = (familiar.Position - owner.Position):Dot(familiar.Velocity)
    if outward <= 0 then
        return
    end
    local prevBoost = lastLaunchBoostFrame[gKey] or -999
    if (now - prevBoost) < LAUNCH_BOOST_COOLDOWN then
        return
    end
    lastLaunchBoostFrame[gKey] = now
    local targetSpeed = math.min(LAUNCH_SPEED_CAP, speed * (1.0 + st.stacks * LAUNCH_BOOST_PER_STACK))
    familiar.Velocity = familiar.Velocity:Resized(targetSpeed)
end

local function onEvaluateCache(_, player, cacheFlag)
    if cacheFlag ~= CacheFlag.CACHE_RANGE or not hasUmbilicalScourge(player) then
        return
    end
    local sk = getSlotKey(player)
    local st = rhythmBySlot[sk]
    local stacks = (type(st) == "table" and st.stacks) or 0
    if stacks > 0 then
        local cur = isFinite(player.TearRange) and player.TearRange or 260.0
        player.TearRange = cur + stacks * RANGE_TILES_PER_STACK * RANGE_UNITS_PER_TILE
    end
end

local function onPostPeffectUpdate(_, player)
    if not hasUmbilicalScourge(player) then
        return
    end
    local sk = getSlotKey(player)
    local st = rhythmBySlot[sk]
    if st ~= nil and st.stacks > 0 then
        local now = getFrameCount()
        if now > st.expireFrame then
            st.stacks = 0
            st.hitCounter = 0
            syncRangeCache(player, sk, 0)
        end
    end
end

local function onPostNewRoom()
    lastStrikeFrame = {}
    lastEnemyHitFrame = {}
    fifthCritFrameByEnemy = {}
    syntheticFifthFrameByEnemy = {}
    activeWhipUntilByGello = {}
    lastLaunchBoostFrame = {}
    inWhipSlash = false
end

local function onPostGameStarted()
    gameStarted = true
    resetRuntimeState()
end

local function onPreGameExit()
    gameStarted = false
    resetRuntimeState()
end

local function unregisterCallbacks(mod)
    if not mod or type(mod.RemoveCallback) ~= "function" then
        return
    end
    mod:RemoveCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, onEntityTakeDmg)
    mod:RemoveCallback(ModCallbacks.MC_FAMILIAR_UPDATE, onFamiliarUpdate)
    mod:RemoveCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
    mod:RemoveCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    mod:RemoveCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    mod:RemoveCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    mod:RemoveCallback(ModCallbacks.MC_PRE_GAME_EXIT, onPreGameExit)
    if hasCallback("MC_POST_FAMILIAR_COLLISION") then
        mod:RemoveCallback(ModCallbacks.MC_POST_FAMILIAR_COLLISION, onPostFamiliarCollision)
    end
end

function UmbilicalScourge.Init(mod, ctx)
    if modRef ~= nil then
        unregisterCallbacks(modRef)
    end

    modRef = mod
    CompatRef = (ctx and ctx.Compat) or nil
    RegistryRef = (ctx and ctx.Registry) or nil
    SaveManagerRef = (ctx and ctx.SaveManager) or nil
    UtilsRef = (ctx and ctx.Utils) or defaultUtils

    gameStarted = false
    resetRuntimeState()

    if not modRef or type(modRef.AddCallback) ~= "function" then
        return
    end

    modRef:AddCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, onEntityTakeDmg)
    modRef:AddCallback(ModCallbacks.MC_FAMILIAR_UPDATE, onFamiliarUpdate, getGelloVariant())
    if hasCallback("MC_POST_FAMILIAR_COLLISION") then
        modRef:AddCallback(ModCallbacks.MC_POST_FAMILIAR_COLLISION, onPostFamiliarCollision, getGelloVariant())
    end
    modRef:AddCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
    modRef:AddCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    modRef:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    modRef:AddCallback(ModCallbacks.MC_PRE_GAME_EXIT, onPreGameExit)
end

return UmbilicalScourge
