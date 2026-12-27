-- #8 Azazel Q5 Relic: Wings of Gehenna (炼狱折翼)
-- While firing Brimstone, the holder gains +0.35 demonic dash speed (with a
-- subtle velocity burst on beam start) and a close-range bullet-burning aura
-- (deletes hostile projectiles within radius 85 and burns hostile enemies
-- within radius 75). Non-chain Brimstone hits stamp Infernal Marks (300f)
-- rendered above marked foes. Releasing Brimstone (15f cooldown) snapshots and
-- clears all marks first, then detonates each live marked enemy with 4 cardinal
-- cross-room Brimstone beams (tagged ApexGehennaChain = true so they never
-- re-mark or re-detonate), 1.5x core blast damage, and radius-70 bullet clear.

local defaultUtils = require("scripts.core.utils")

local WingsOfGehenna = {
    Key = "azazel",
}

local DASH_SPEED_BONUS = 0.35
local MAX_MOVE_SPEED = 2.0
local DASH_BURST_SPEED = 4.5
local BULLET_BURN_RADIUS = 85.0
local ENEMY_BURN_RADIUS = 75.0
local ENEMY_BURN_DURATION = 60
local ENEMY_BURN_DAMAGE_MULT = 0.5

local MARK_DURATION_FRAMES = 300
local DETONATE_COOLDOWN_FRAMES = 15
local CHAIN_BEAM_TIMEOUT = 12
local CHAIN_BEAM_DAMAGE_MULT = 1.15
local CORE_BLAST_DAMAGE_MULT = 1.5
local DETONATE_CLEAR_PROJ_RADIUS = 70.0
local CARDINAL_ANGLES = { 0, 90, 180, 270 }

local CHAIN_LASER_FLAG = "ApexGehennaChain"
local EMBER_RUNE_TEXT = "+"
local EMBER_RUNE_OFFSET_Y = 38

local BRIMSTONE_VARIANT_NAMES = {
    "THICK_RED",
    "THIN_RED",
    "GIANT_RED",
    "THICKER_RED",
    "BRIM_TECH",
    "THICKER_BRIM_TECH",
    "GIANT_BRIM_TECH",
}

local modRef = nil
local CompatRef = nil
local RegistryRef = nil
local SaveManagerRef = nil
local UtilsRef = defaultUtils

local markedEnemies = {}
local playerStates = {}
local inDetonation = false

local function isFinite(n)
    return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

local function logDebug(msg)
    if Isaac ~= nil and type(Isaac.DebugString) == "function" then
        pcall(Isaac.DebugString, "[ApexRelics:Azazel] " .. tostring(msg))
    end
end

local function getGame()
    if Game ~= nil and (type(Game) == "function" or type(Game) == "table") then
        return Game()
    end
    return nil
end

local function getRoom()
    local game = getGame()
    if game and type(game.GetRoom) == "function" then
        return game:GetRoom()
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
    if type(player.Exists) == "function" then
        local okExists, exists = pcall(player.Exists, player)
        if okExists and exists == false then
            return false
        end
    end
    if type(player.IsDead) == "function" then
        local okDead, dead = pcall(player.IsDead, player)
        if okDead and dead == true then
            return false
        end
    end
    if type(player.IsCoopGhost) == "function" then
        local okGhost, ghost = pcall(player.IsCoopGhost, player)
        if okGhost and ghost == true then
            return false
        end
    end
    return true
end

local function hasWings(player)
    if player == nil or isPuppetPlayer(player) or not isPlayerAlive(player) then
        return false, nil
    end
    return getUtils().HasRelic(player, WingsOfGehenna.Key, RegistryRef)
end

local function getPlayerDamage(player)
    if player == nil then
        return 3.5
    end
    local ok, dmg = pcall(function()
        return player.Damage
    end)
    if ok and isFinite(dmg) then
        return math.max(0, dmg)
    end
    return 3.5
end

local function cloneVec(pos)
    if pos == nil then
        return Vector(0, 0)
    end
    return Vector(pos.X or 0, pos.Y or 0)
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

local function isChainLaser(entity)
    if entity == nil or type(entity.GetData) ~= "function" then
        return false
    end
    local ok, data = pcall(entity.GetData, entity)
    return ok and type(data) == "table" and data[CHAIN_LASER_FLAG] == true
end

local function isBrimstoneVariant(variant)
    if type(variant) ~= "number" or LaserVariant == nil then
        return false
    end
    for i = 1, #BRIMSTONE_VARIANT_NAMES do
        local enumVal = LaserVariant[BRIMSTONE_VARIANT_NAMES[i]]
        if type(enumVal) == "number" and variant == enumVal then
            return true
        end
    end
    return false
end

local function isLaserEntity(entity)
    if entity == nil then
        return false
    end
    local laserType = (EntityType ~= nil and EntityType.ENTITY_LASER ~= nil) and EntityType.ENTITY_LASER or 7
    local okType, eType = pcall(function()
        return entity.Type
    end)
    if okType and eType == laserType then
        return true
    end
    if type(entity.ToLaser) == "function" then
        local okCast, laser = pcall(entity.ToLaser, entity)
        if okCast and laser ~= nil then
            return true
        end
    end
    return false
end

local function isLaserActive(laser)
    if laser == nil then
        return false
    end
    if type(laser.Exists) == "function" then
        local okExists, exists = pcall(laser.Exists, laser)
        if not okExists or exists ~= true then
            return false
        end
    end
    if type(laser.IsDead) == "function" then
        local okDead, dead = pcall(laser.IsDead, laser)
        if okDead and dead == true then
            return false
        end
    end
    if type(laser.IsActive) == "function" then
        local okActive, active = pcall(laser.IsActive, laser)
        if okActive and active == false then
            return false
        end
    end
    local okTimeout, timeout = pcall(function()
        return laser.Timeout
    end)
    if (not okTimeout or type(timeout) ~= "number") and type(laser.GetTimeout) == "function" then
        okTimeout, timeout = pcall(laser.GetTimeout, laser)
    end
    if okTimeout and type(timeout) == "number" then
        return timeout > 0 or timeout == -1
    end
    return true
end

local function asPlayer(entity)
    if entity == nil or type(entity.ToPlayer) ~= "function" then
        return nil
    end
    local ok, player = pcall(entity.ToPlayer, entity)
    if ok and player ~= nil then
        return player
    end
    return nil
end

local function resolveLaserOwner(laser)
    if laser == nil then
        return nil
    end
    local okParent, parent = pcall(function()
        return laser.Parent
    end)
    if okParent then
        local owner = asPlayer(parent)
        if owner ~= nil then
            return owner
        end
    end
    local okSpawner, spawner = pcall(function()
        return laser.SpawnerEntity
    end)
    if okSpawner then
        return asPlayer(spawner)
    end
    return nil
end

local function sameEntity(a, b)
    if a == nil or b == nil then
        return false
    end
    local utils = getUtils()
    local hashA = utils.GetPtrHash(a)
    local hashB = utils.GetPtrHash(b)
    if hashA ~= 0 or hashB ~= 0 then
        return hashA == hashB
    end
    return a == b
end

local function getPlayerState(player)
    local key = getUtils().GetEntityKey(player)
    return playerStates[key], key
end

local function getOrCreatePlayerState(player)
    local state, key = getPlayerState(player)
    if state == nil then
        state = {
            player = player,
            isFiring = false,
            lastDetonateFrame = nil,
        }
        playerStates[key] = state
    else
        state.player = player
    end
    return state
end

local function refreshSpeedCache(player)
    if player == nil or CacheFlag == nil or CacheFlag.CACHE_SPEED == nil then
        return
    end
    if type(player.Exists) == "function" then
        local okExists, exists = pcall(player.Exists, player)
        if okExists and exists == false then
            return
        end
    end
    if type(player.AddCacheFlags) == "function" and type(player.EvaluateItems) == "function" then
        player:AddCacheFlags(CacheFlag.CACHE_SPEED)
        player:EvaluateItems()
    end
end

local function getMovementDirection(player)
    if player == nil then
        return nil
    end
    if type(player.GetMovementVector) == "function" then
        local okVec, mv = pcall(player.GetMovementVector, player)
        if okVec and mv ~= nil and type(mv.Length) == "function" then
            local okLen, len = pcall(mv.Length, mv)
            if okLen and isFinite(len) and len > 0.01 then
                return Vector(mv.X / len, mv.Y / len)
            end
        end
    end
    local okVel, vel = pcall(function()
        return player.Velocity
    end)
    if okVel and vel ~= nil and type(vel.Length) == "function" then
        local okLen, len = pcall(vel.Length, vel)
        if okLen and isFinite(len) and len > 0.01 then
            return Vector(vel.X / len, vel.Y / len)
        end
    end
    return nil
end

local function applyDashBurst(player)
    local dir = getMovementDirection(player)
    if dir == nil then
        return
    end
    local okVel, vel = pcall(function()
        return player.Velocity
    end)
    local vx = (okVel and vel ~= nil and isFinite(vel.X)) and vel.X or 0
    local vy = (okVel and vel ~= nil and isFinite(vel.Y)) and vel.Y or 0
    player.Velocity = Vector(vx + dir.X * DASH_BURST_SPEED, vy + dir.Y * DASH_BURST_SPEED)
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

local function applyBurningAura(player)
    local utils = getUtils()
    local center = cloneVec(player.Position)
    utils.ClearEnemyProjectiles(center, BULLET_BURN_RADIUS)

    local burnDamage = math.max(1.0, getPlayerDamage(player) * ENEMY_BURN_DAMAGE_MULT)
    local sourceRef = makeEntityRef(player)
    local snapshot = snapshotRoomEntities()

    for i = 1, #snapshot do
        local ent = snapshot[i]
        if utils.IsHostileEnemy(ent) and type(ent.AddBurn) == "function" then
            local okPos, pos = pcall(function()
                return ent.Position
            end)
            if okPos and pos ~= nil and type(pos.Distance) == "function" then
                local okDist, dist = pcall(pos.Distance, pos, center)
                if okDist and isFinite(dist) and dist <= ENEMY_BURN_RADIUS then
                    pcall(ent.AddBurn, ent, sourceRef, ENEMY_BURN_DURATION, burnDamage)
                end
            end
        end
    end
end

local function setFiring(player, state, firing)
    local nextState = (firing == true)
    if state.isFiring == nextState then
        return false
    end
    state.isFiring = nextState
    if nextState then
        applyDashBurst(player)
    end
    refreshSpeedCache(player)
    return true
end

local function hasActivePlayerBrimstone(player)
    local snapshot = snapshotRoomEntities()
    for i = 1, #snapshot do
        local ent = snapshot[i]
        if isLaserEntity(ent) and not isChainLaser(ent) and isBrimstoneVariant(ent.Variant) and isLaserActive(ent) then
            local owner = resolveLaserOwner(ent)
            if owner ~= nil and sameEntity(owner, player) then
                return true
            end
        end
    end
    return false
end

local function pruneAndCollectMarked(now)
    local utils = getUtils()
    local targets = {}
    for key, entry in pairs(markedEnemies) do
        local npc = entry.entity
        if npc == nil or now > entry.expiresFrame or not utils.IsHostileEnemy(npc) then
            markedEnemies[key] = nil
        else
            targets[#targets + 1] = {
                entity = npc,
                pos = cloneVec(npc.Position),
            }
        end
    end
    return targets
end

local function markEnemy(npc)
    local utils = getUtils()
    if not utils.IsHostileEnemy(npc) then
        return false
    end
    local key = utils.GetEntityKey(npc)
    markedEnemies[key] = {
        entity = npc,
        expiresFrame = getFrameCount() + MARK_DURATION_FRAMES,
    }
    return true
end

local function detonateMarkedEnemies(player, state)
    local now = getFrameCount()
    local targets = pruneAndCollectMarked(now)
    -- Snapshot and clear marks BEFORE spawning beams or dealing blast damage.
    markedEnemies = {}
    if #targets == 0 then
        return false
    end

    state.lastDetonateFrame = now

    local utils = getUtils()
    local baseDmg = getPlayerDamage(player)
    local beamDmg = baseDmg * CHAIN_BEAM_DAMAGE_MULT
    local coreDmg = baseDmg * CORE_BLAST_DAMAGE_MULT
    local thickRed = (LaserVariant ~= nil and LaserVariant.THICK_RED ~= nil) and LaserVariant.THICK_RED or 1
    local laserFlag = (DamageFlag ~= nil and DamageFlag.DAMAGE_LASER ~= nil) and DamageFlag.DAMAGE_LASER or 0
    local zeroVec = (Vector ~= nil and Vector.Zero ~= nil) and Vector.Zero or Vector(0, 0)
    local sourceRef = makeEntityRef(player)

    inDetonation = true
    local ok, err = pcall(function()
        for i = 1, #targets do
            local target = targets[i]
            local pos = target.pos
            if EntityLaser ~= nil and type(EntityLaser.ShootAngle) == "function" then
                for j = 1, #CARDINAL_ANGLES do
                    local okBeam, beam = pcall(
                        EntityLaser.ShootAngle,
                        thickRed,
                        pos,
                        CARDINAL_ANGLES[j],
                        CHAIN_BEAM_TIMEOUT,
                        zeroVec,
                        player
                    )
                    if okBeam and beam ~= nil then
                        pcall(function()
                            beam.DisableFollowParent = true
                            beam.Position = cloneVec(pos)
                            beam.ParentOffset = zeroVec
                        end)
                        if type(beam.GetData) == "function" then
                            local okData, data = pcall(beam.GetData, beam)
                            if okData and type(data) == "table" then
                                data[CHAIN_LASER_FLAG] = true
                            end
                        end
                        beam.CollisionDamage = beamDmg
                    end
                end
            end

            if coreDmg > 0 and utils.IsHostileEnemy(target.entity) and type(target.entity.TakeDamage) == "function" then
                pcall(target.entity.TakeDamage, target.entity, coreDmg, laserFlag, sourceRef, 0)
            end

            utils.ClearEnemyProjectiles(pos, DETONATE_CLEAR_PROJ_RADIUS)
        end
    end)
    inDetonation = false
    if not ok then
        logDebug("Chain detonation error: " .. tostring(err))
    end

    if SoundEffect ~= nil and SoundEffect.SOUND_BLOOD_LASER ~= nil then
        utils.PlaySound(SoundEffect.SOUND_BLOOD_LASER, 0.7, 1.15)
    end
    return true
end

local function resetRoomState()
    local previousStates = playerStates
    markedEnemies = {}
    playerStates = {}
    inDetonation = false
    for _, state in pairs(previousStates) do
        if state.isFiring and state.player ~= nil then
            state.isFiring = false
            refreshSpeedCache(state.player)
        end
    end
end

-- Pure / inspectable helper

function WingsOfGehenna.GetMarkedCount()
    return #pruneAndCollectMarked(getFrameCount())
end

-- Callbacks

local function onPostGameStarted(_, isContinued)
    inDetonation = false
    if isContinued ~= true then
        resetRoomState()
    end
end

local function onPreChangeRoom()
    resetRoomState()
end

local function onPostNewRoom()
    resetRoomState()
end

local function onPostFireBrimstone(_, laser)
    if inDetonation or laser == nil or isChainLaser(laser) then
        return
    end
    if not isBrimstoneVariant(laser.Variant) then
        return
    end
    local owner = resolveLaserOwner(laser)
    if not hasWings(owner) then
        return
    end
    local state = getOrCreatePlayerState(owner)
    setFiring(owner, state, true)
    applyBurningAura(owner)
end

local function onPostLaserCollision(_, laser, collider)
    if inDetonation or laser == nil or collider == nil or isChainLaser(laser) then
        return
    end
    if not isBrimstoneVariant(laser.Variant) then
        return
    end
    local owner = resolveLaserOwner(laser)
    if not hasWings(owner) then
        return
    end
    markEnemy(collider)
end

local function onEntityTakeDmg(_, entity, _amount, damageFlags, source, _countdown, extraSource)
    if inDetonation or entity == nil then
        return nil
    end
    if DamageFlag == nil or DamageFlag.DAMAGE_LASER == nil then
        return nil
    end
    if type(damageFlags) ~= "number" or (damageFlags & DamageFlag.DAMAGE_LASER) == 0 then
        return nil
    end
    if source == nil or source.Entity == nil or isChainLaser(source.Entity) then
        return nil
    end

    local extraEnt = nil
    if extraSource ~= nil then
        local okRef, refEnt = pcall(function()
            return extraSource.Entity
        end)
        if okRef and refEnt ~= nil then
            extraEnt = refEnt
        else
            extraEnt = extraSource
        end
        if isChainLaser(extraEnt) then
            return nil
        end
    end

    local owner = nil
    if isLaserEntity(source.Entity) then
        if not isBrimstoneVariant(source.Entity.Variant) then
            return nil
        end
        owner = resolveLaserOwner(source.Entity)
    else
        owner = asPlayer(source.Entity)
        if owner == nil then
            return nil
        end
        if extraEnt ~= nil and isLaserEntity(extraEnt) then
            if not isBrimstoneVariant(extraEnt.Variant) then
                return nil
            end
            local extraOwner = resolveLaserOwner(extraEnt)
            if extraOwner == nil or not sameEntity(extraOwner, owner) then
                return nil
            end
        elseif not hasActivePlayerBrimstone(owner) then
            return nil
        end
    end
    if not hasWings(owner) then
        return nil
    end

    markEnemy(entity)
    return nil
end

local function onPostPeffectUpdate(_, player)
    local existingState, key = getPlayerState(player)
    if not hasWings(player) then
        if existingState ~= nil then
            local wasFiring = existingState.isFiring
            playerStates[key] = nil
            if wasFiring then
                refreshSpeedCache(player)
            end
        end
        return
    end

    local state = existingState or getOrCreatePlayerState(player)
    local activeNow = hasActivePlayerBrimstone(player)
    if activeNow then
        setFiring(player, state, true)
        applyBurningAura(player)
    elseif state.isFiring then
        setFiring(player, state, false)
        local now = getFrameCount()
        if state.lastDetonateFrame == nil or (now - state.lastDetonateFrame) >= DETONATE_COOLDOWN_FRAMES then
            detonateMarkedEnemies(player, state)
        end
    end
end

local function onPostNpcDeath(_, npc)
    if npc == nil then
        return
    end
    markedEnemies[getUtils().GetEntityKey(npc)] = nil
end

local function onPostNpcRender(_, npc, renderOffset)
    if npc == nil or next(markedEnemies) == nil then
        return
    end
    if Isaac == nil or type(Isaac.RenderText) ~= "function" then
        return
    end
    local room = getRoom()
    local utils = getUtils()
    if utils.IsWaterReflectPass(room) then
        return
    end

    local key = utils.GetEntityKey(npc)
    local entry = markedEnemies[key]
    if entry == nil then
        return
    end
    if getFrameCount() > entry.expiresFrame or not utils.IsHostileEnemy(npc) then
        markedEnemies[key] = nil
        return
    end

    local screenPos = utils.GetScreenRenderPos(room, npc.Position, renderOffset)
    if screenPos == nil then
        return
    end
    local width = (type(Isaac.GetTextWidth) == "function") and Isaac.GetTextWidth(EMBER_RUNE_TEXT) or (#EMBER_RUNE_TEXT * 6)
    local x = screenPos.X - width * 0.5
    local y = screenPos.Y - EMBER_RUNE_OFFSET_Y
    Isaac.RenderText(EMBER_RUNE_TEXT, x + 1, y + 1, 0.45, 0.08, 0.04, 0.85)
    Isaac.RenderText(EMBER_RUNE_TEXT, x, y, 1.0, 0.45, 0.12, 0.95)
end

local function onEvaluateCacheSpeed(_, player, cacheFlag)
    if CacheFlag == nil or cacheFlag ~= CacheFlag.CACHE_SPEED then
        return
    end
    if not hasWings(player) then
        return
    end
    local state = getPlayerState(player)
    if state ~= nil and state.isFiring then
        local currentSpeed = isFinite(player.MoveSpeed) and player.MoveSpeed or 1.0
        player.MoveSpeed = math.min(MAX_MOVE_SPEED, currentSpeed + DASH_SPEED_BONUS)
    end
end

local function unregisterCallbacks(mod)
    if not mod or type(mod.RemoveCallback) ~= "function" then
        return
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    if hasCallback("MC_PRE_CHANGE_ROOM") then
        mod:RemoveCallback(ModCallbacks.MC_PRE_CHANGE_ROOM, onPreChangeRoom)
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    if hasCallback("MC_POST_FIRE_BRIMSTONE") then
        mod:RemoveCallback(ModCallbacks.MC_POST_FIRE_BRIMSTONE, onPostFireBrimstone)
    end
    if hasCallback("MC_POST_LASER_COLLISION") then
        mod:RemoveCallback(ModCallbacks.MC_POST_LASER_COLLISION, onPostLaserCollision)
    end
    mod:RemoveCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, onEntityTakeDmg)
    mod:RemoveCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    mod:RemoveCallback(ModCallbacks.MC_POST_NPC_DEATH, onPostNpcDeath)
    mod:RemoveCallback(ModCallbacks.MC_POST_NPC_RENDER, onPostNpcRender)
    mod:RemoveCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCacheSpeed)
end

function WingsOfGehenna.Init(mod, ctx)
    if modRef ~= nil then
        unregisterCallbacks(modRef)
    end

    modRef = mod
    CompatRef = ctx and ctx.Compat or nil
    RegistryRef = ctx and ctx.Registry or nil
    SaveManagerRef = ctx and ctx.SaveManager or nil
    UtilsRef = (ctx and ctx.Utils) or defaultUtils

    markedEnemies = {}
    playerStates = {}
    inDetonation = false

    if not modRef or type(modRef.AddCallback) ~= "function" then
        return
    end

    modRef:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    if hasCallback("MC_PRE_CHANGE_ROOM") then
        modRef:AddCallback(ModCallbacks.MC_PRE_CHANGE_ROOM, onPreChangeRoom)
    end
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    if hasCallback("MC_POST_FIRE_BRIMSTONE") then
        modRef:AddCallback(ModCallbacks.MC_POST_FIRE_BRIMSTONE, onPostFireBrimstone)
    end
    if hasCallback("MC_POST_LASER_COLLISION") then
        modRef:AddCallback(ModCallbacks.MC_POST_LASER_COLLISION, onPostLaserCollision)
    end
    modRef:AddCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, onEntityTakeDmg)
    modRef:AddCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    modRef:AddCallback(ModCallbacks.MC_POST_NPC_DEATH, onPostNpcDeath)
    modRef:AddCallback(ModCallbacks.MC_POST_NPC_RENDER, onPostNpcRender)
    if CacheFlag ~= nil and CacheFlag.CACHE_SPEED ~= nil then
        modRef:AddCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCacheSpeed, CacheFlag.CACHE_SPEED)
    end
end

return WingsOfGehenna
