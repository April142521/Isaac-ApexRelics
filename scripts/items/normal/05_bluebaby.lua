-- #5 Blue Baby (???) Q5 Relic: Crown of Asphyxia (窒息王冠)
-- Spawning or destroying any GRID_POOP emits a Spectral Asphyxia Zone that
-- damages and slows hostile enemies every 15 frames and summons 2 blue flies.
-- Every 3rd destroyed poop yields either a half soul heart or a persistent
-- orbiting Eternal Blue Fly Guardian (capped at 6) that removes nearby enemy
-- projectiles and deals contact damage on a 20-frame cooldown. Each full soul
-- heart grants piercing tears, scaling damage, empowered blue-fly hits, and
-- non-recursive airborne frost shards carrying TEAR_FREEZE | TEAR_PIERCING.

local defaultUtils = require("scripts.core.utils")

local CrownOfAsphyxia = {
    Key = "bluebaby",
}

local POOP_DESTROYED_STATE = 1000
local POOP_FLIES_COUNT = 2
local POOP_DESTROY_REWARD_STEP = 3

local ZONE_DURATION = 150
local ZONE_RADIUS = 78.0
local ZONE_TICK_INTERVAL = 15
local ZONE_DAMAGE_MULT = 0.45
local ZONE_SLOW_DURATION = 30
local ZONE_SLOW_VALUE = 0.5
local ZONE_CREEP_SCALE = 1.6

local SOUL_HEART_DROP_THRESHOLD = 16
local SOUL_HEART_DROP_CHANCE = 0.60

local MAX_ETERNAL_GUARDIANS = 6
local GUARDIAN_ORBIT_RADIUS = 42.0
local GUARDIAN_ORBIT_SPEED_DEG = 4.0
local GUARDIAN_BLOCK_RADIUS = 24.0
local GUARDIAN_CONTACT_RADIUS = 24.0
local GUARDIAN_DAMAGE_MULT = 2.5
local GUARDIAN_HIT_COOLDOWN = 20

local MAX_SOUL_SCALING_STACKS = 12
local SOUL_DAMAGE_STEP = 0.25
local TEAR_FROST_SPLIT_PER_SOUL = 0.08
local TEAR_FROST_SPLIT_MAX = 0.60
local FLY_BONUS_DMG_PER_SOUL = 0.12
local FLY_FROST_SPLIT_PER_SOUL = 0.06
local FLY_FROST_SPLIT_MAX = 0.50

local FROST_SHARD_COUNT = 2
local FROST_SHARD_DAMAGE_MULT = 0.55
local FROST_SHARD_SCALE = 0.72
local FROST_SHARD_SPEED = 10.0
local FROST_SHARD_ANGLE_DEG = 40.0

local ZONE_GLYPH = "[~]"
local GUARDIAN_GLYPH = "*"

local modRef = nil
local CompatRef = nil
local RegistryRef = nil
local SaveManagerRef = nil
local UtilsRef = defaultUtils

local roomBaselineReady = false
local poopStates = {}
local asphyxiaZones = {}
local guardianState = {}
local lastSoulCount = {}
local fallbackRelicData = {}

local inAsphyxiaDamage = false
local inGuardianDamage = false
local inFlyDamage = false

local function isFinite(n)
    return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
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

local function hasCrown(player)
    if player == nil or isPuppetPlayer(player) or not isPlayerAlive(player) then
        return false, nil
    end
    return getUtils().HasRelic(player, CrownOfAsphyxia.Key, RegistryRef)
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

local function getRelicData(player)
    if player ~= nil and SaveManagerRef ~= nil and type(SaveManagerRef.GetRelicData) == "function" then
        local data = SaveManagerRef.GetRelicData(player, CrownOfAsphyxia.Key)
        if type(data) == "table" then
            return data
        end
    end
    return fallbackRelicData
end

local function getPersistedPoopsDestroyed(player)
    local data = getRelicData(player)
    local val = data.poopsDestroyed
    if isFinite(val) and val > 0 then
        return math.floor(val)
    end
    return 0
end

local function getPersistedGuardianCount(player)
    local data = getRelicData(player)
    local val = data.eternalGuardians
    if isFinite(val) and val > 0 then
        return math.min(MAX_ETERNAL_GUARDIANS, math.floor(val))
    end
    return 0
end

local function getAllHolders()
    local holders = {}
    local game = getGame()
    if not game or type(game.GetNumPlayers) ~= "function" or type(game.GetPlayer) ~= "function" then
        return holders
    end
    local count = game:GetNumPlayers()
    for i = 0, count - 1 do
        local p = game:GetPlayer(i)
        local okHas, def = hasCrown(p)
        if okHas then
            holders[#holders + 1] = { player = p, def = def, slotKey = getSlotKey(p) }
        end
    end
    return holders
end

local function findHolderBySlotKey(slotKey)
    local game = getGame()
    if not game or type(game.GetNumPlayers) ~= "function" or type(game.GetPlayer) ~= "function" then
        return nil, nil
    end
    local count = game:GetNumPlayers()
    for i = 0, count - 1 do
        local p = game:GetPlayer(i)
        local okHas, def = hasCrown(p)
        if okHas and getSlotKey(p) == slotKey then
            return p, def
        end
    end
    return nil, nil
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
        rng:SetSeed(math.max(1, getFrameCount() + 5051), 35)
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

local function makeEntityRef(entity)
    if type(_G.EntityRef) == "function" and entity ~= nil then
        local ok, ref = pcall(_G.EntityRef, entity)
        if ok and ref ~= nil then
            return ref
        end
    end
    return { Entity = entity }
end

local function addTearFlag(target, flag)
    if target == nil or flag == nil then
        return
    end
    if type(target.AddTearFlags) == "function" then
        local ok = pcall(target.AddTearFlags, target, flag)
        if ok then
            return
        end
    end
    pcall(function()
        if target.TearFlags ~= nil then
            target.TearFlags = target.TearFlags | flag
        end
    end)
end

local function getPlayerSoulHeartsRaw(player)
    if player == nil or type(player.GetSoulHearts) ~= "function" then
        return 0
    end
    local ok, souls = pcall(player.GetSoulHearts, player)
    if ok and isFinite(souls) then
        return math.max(0, math.floor(souls))
    end
    return 0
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
        return Vector(320, 280)
    end
    return Vector(pos.X or 0, pos.Y or 0)
end

local function rotateVec(vec, angleDeg)
    if vec ~= nil and type(vec.Rotated) == "function" then
        local ok, rotated = pcall(vec.Rotated, vec, angleDeg)
        if ok and rotated ~= nil then
            return rotated
        end
    end
    local rad = math.rad(angleDeg)
    local c, s = math.cos(rad), math.sin(rad)
    local vx = (vec and vec.X) or 1
    local vy = (vec and vec.Y) or 0
    return Vector(vx * c - vy * s, vx * s + vy * c)
end

local function clearZoneEffects()
    for i = 1, #asphyxiaZones do
        local eff = asphyxiaZones[i].effect
        if eff ~= nil and isEntityAlive(eff) and type(eff.Remove) == "function" then
            pcall(eff.Remove, eff)
        end
    end
    asphyxiaZones = {}
end

local function resetRoomState(baselineReady)
    clearZoneEffects()
    poopStates = {}
    guardianState = {}
    roomBaselineReady = baselineReady == true
    inAsphyxiaDamage = false
    inGuardianDamage = false
    inFlyDamage = false
end

local function isPoopGrid(grid)
    if grid == nil or GridEntityType == nil or GridEntityType.GRID_POOP == nil then
        return false
    end
    local poopType = GridEntityType.GRID_POOP
    if type(grid.GetType) == "function" then
        local ok, gType = pcall(grid.GetType, grid)
        if ok and gType == poopType then
            return true
        end
    end
    local okDesc, descType = pcall(function()
        return grid.Desc and grid.Desc.Type
    end)
    return okDesc and descType == poopType
end

local function getGridState(grid)
    if grid == nil then
        return 0
    end
    local okState, st = pcall(function()
        return grid.State
    end)
    if okState and isFinite(st) then
        return st
    end
    if type(grid.GetSaveState) == "function" then
        local okSave, save = pcall(grid.GetSaveState, grid)
        if okSave and type(save) == "table" and isFinite(save.State) then
            return save.State
        end
    end
    return 0
end

local function getGridIndex(grid, fallbackIdx)
    if grid ~= nil and type(grid.GetGridIndex) == "function" then
        local ok, idx = pcall(grid.GetGridIndex, grid)
        if ok and isFinite(idx) and idx >= 0 then
            return math.floor(idx)
        end
    end
    if isFinite(fallbackIdx) and fallbackIdx >= 0 then
        return math.floor(fallbackIdx)
    end
    return -1
end

local function getGridWorldPos(room, grid, idx)
    if grid ~= nil then
        local okPos, pos = pcall(function()
            return grid.Position
        end)
        if okPos and pos ~= nil then
            return cloneVec(pos)
        end
    end
    if room ~= nil and type(room.GetGridPosition) == "function" and idx >= 0 then
        local okPos, pos = pcall(room.GetGridPosition, room, idx)
        if okPos and pos ~= nil then
            return cloneVec(pos)
        end
    end
    return Vector(320, 280)
end

local function snapshotBaselinePoops()
    local room = getRoom()
    if room == nil or type(room.GetGridSize) ~= "function" or type(room.GetGridEntity) ~= "function" then
        return
    end
    local okSize, size = pcall(room.GetGridSize, room)
    if not okSize or not isFinite(size) or size <= 0 then
        return
    end
    for idx = 0, math.floor(size) - 1 do
        local okGet, grid = pcall(room.GetGridEntity, room, idx)
        if okGet and isPoopGrid(grid) then
            poopStates[idx] = {
                spawned = true,
                destroyed = (getGridState(grid) >= POOP_DESTROYED_STATE),
            }
        end
    end
end

local function spawnHalfSoulHeart(basePos, owner)
    if Isaac == nil or type(Isaac.Spawn) ~= "function" or PickupVariant == nil or HeartSubType == nil then
        return nil
    end
    local room = getRoom()
    local spawnPos = basePos
    if room ~= nil and type(room.FindFreePickupSpawnPosition) == "function" then
        local okFree, freePos = pcall(room.FindFreePickupSpawnPosition, room, basePos, 0, true)
        if okFree and freePos ~= nil then
            spawnPos = freePos
        end
    end
    local pickupType = (EntityType ~= nil and EntityType.ENTITY_PICKUP ~= nil) and EntityType.ENTITY_PICKUP or 5
    local ok, ent = pcall(Isaac.Spawn, pickupType, PickupVariant.PICKUP_HEART, HeartSubType.HEART_HALF_SOUL, spawnPos, Vector(0, 0), owner)
    if ok then
        return ent
    end
    return nil
end

local function spawnAsphyxiaZone(owner, slotKey, worldPos)
    local pos = cloneVec(worldPos)
    local visualEffect = nil

    if Isaac ~= nil and type(Isaac.Spawn) == "function" and EffectVariant ~= nil
        and EffectVariant.PLAYER_CREEP_HOLYWATER_TRAIL ~= nil then
        local effectType = (EntityType ~= nil and EntityType.ENTITY_EFFECT ~= nil) and EntityType.ENTITY_EFFECT or 1000
        local okEff, ent = pcall(Isaac.Spawn, effectType, EffectVariant.PLAYER_CREEP_HOLYWATER_TRAIL, 0, pos, Vector(0, 0), owner)
        if okEff and ent ~= nil then
            visualEffect = ent
            pcall(function()
                ent.CollisionDamage = 0
                ent.Timeout = ZONE_DURATION
                ent.Scale = ZONE_CREEP_SCALE
                if Color ~= nil then
                    ent.Color = Color(0.55, 0.85, 1.0, 0.85, 0.0, 0.12, 0.30)
                end
                if type(ent.GetData) == "function" then
                    local data = ent:GetData()
                    if type(data) == "table" then
                        data.ApexAsphyxiaZone = true
                    end
                end
            end)
        end
    end

    asphyxiaZones[#asphyxiaZones + 1] = {
        pos = pos,
        radius = ZONE_RADIUS,
        remaining = ZONE_DURATION,
        tickTimer = ZONE_TICK_INTERVAL,
        ownerSlotKey = slotKey,
        fallbackDamage = getPlayerDamage(owner),
        effect = visualEffect,
    }
end

local function grantPoopDestroyedReward(holder, def, pos)
    local data = getRelicData(holder)
    local destroyed = getPersistedPoopsDestroyed(holder) + 1
    data.poopsDestroyed = destroyed

    if (destroyed % POOP_DESTROY_REWARD_STEP) ~= 0 then
        return
    end

    local guardians = getPersistedGuardianCount(holder)
    local soulHearts = getPlayerSoulHeartsRaw(holder)
    local rng = getPlayerRng(holder, def)

    if guardians >= MAX_ETERNAL_GUARDIANS
        or (soulHearts < SOUL_HEART_DROP_THRESHOLD and nextFloat(rng) < SOUL_HEART_DROP_CHANCE) then
        spawnHalfSoulHeart(pos, holder)
    else
        data.eternalGuardians = math.min(MAX_ETERNAL_GUARDIANS, guardians + 1)
    end
end

local function triggerPoopTransition(pos, isDestroy)
    local holders = getAllHolders()
    if #holders == 0 then
        return
    end
    for i = 1, #holders do
        local h = holders[i]
        spawnAsphyxiaZone(h.player, h.slotKey, pos)
        if type(h.player.AddBlueFlies) == "function" then
            pcall(h.player.AddBlueFlies, h.player, POOP_FLIES_COUNT, cloneVec(pos), nil)
        end
        if isDestroy then
            grantPoopDestroyedReward(h.player, h.def, pos)
        end
    end
end

local function inspectPoopGrid(grid, fallbackIdx)
    if not roomBaselineReady or not isPoopGrid(grid) then
        return
    end
    local idx = getGridIndex(grid, fallbackIdx)
    if idx < 0 then
        return
    end

    local entry = poopStates[idx]
    if entry == nil then
        entry = { spawned = false, destroyed = false }
        poopStates[idx] = entry
    end

    local room = getRoom()
    local stateVal = getGridState(grid)

    if not entry.spawned then
        entry.spawned = true
        triggerPoopTransition(getGridWorldPos(room, grid, idx), false)
    end

    if stateVal >= POOP_DESTROYED_STATE and not entry.destroyed then
        entry.destroyed = true
        triggerPoopTransition(getGridWorldPos(room, grid, idx), true)
    end
end

local function scanRoomPoops()
    local room = getRoom()
    if room == nil or type(room.GetGridSize) ~= "function" or type(room.GetGridEntity) ~= "function" then
        return
    end
    local okSize, size = pcall(room.GetGridSize, room)
    if not okSize or not isFinite(size) or size <= 0 then
        return
    end
    for idx = 0, math.floor(size) - 1 do
        local okGet, grid = pcall(room.GetGridEntity, room, idx)
        if okGet and isPoopGrid(grid) then
            inspectPoopGrid(grid, idx)
        end
    end
end

local function tickAsphyxiaZone(zone)
    if Isaac == nil or type(Isaac.GetRoomEntities) ~= "function" then
        return
    end
    local okList, list = pcall(Isaac.GetRoomEntities)
    if not okList or type(list) ~= "table" then
        return
    end

    local owner = findHolderBySlotKey(zone.ownerSlotKey)
    local baseDamage = owner ~= nil and getPlayerDamage(owner) or zone.fallbackDamage
    local tickDamage = baseDamage * ZONE_DAMAGE_MULT
    local utils = getUtils()
    local sourceRef = makeEntityRef(owner)
    local slowColor = (Color ~= nil) and Color(0.55, 0.80, 1.0, 1.0, 0.0, 0.10, 0.25) or nil

    local snapshot = {}
    for i = 1, #list do
        snapshot[i] = list[i]
    end

    inAsphyxiaDamage = true
    for i = 1, #snapshot do
        local ent = snapshot[i]
        if utils.IsHostileEnemy(ent) then
            local okPos, pos = pcall(function()
                return ent.Position
            end)
            if okPos and pos ~= nil and type(pos.Distance) == "function" then
                local okDist, dist = pcall(pos.Distance, pos, zone.pos)
                if okDist and isFinite(dist) and dist <= zone.radius then
                    if tickDamage > 0 and type(ent.TakeDamage) == "function" then
                        pcall(ent.TakeDamage, ent, tickDamage, 0, sourceRef, 0)
                    end
                    if type(ent.AddSlowing) == "function" then
                        pcall(ent.AddSlowing, ent, sourceRef, ZONE_SLOW_DURATION, ZONE_SLOW_VALUE, slowColor)
                    end
                end
            end
        end
    end
    inAsphyxiaDamage = false
end

local function updateAsphyxiaZones()
    for i = #asphyxiaZones, 1, -1 do
        local zone = asphyxiaZones[i]
        zone.remaining = zone.remaining - 1
        zone.tickTimer = zone.tickTimer - 1

        if zone.tickTimer <= 0 then
            zone.tickTimer = ZONE_TICK_INTERVAL
            tickAsphyxiaZone(zone)
        end

        if zone.remaining <= 0 then
            if zone.effect ~= nil and isEntityAlive(zone.effect) and type(zone.effect.Remove) == "function" then
                pcall(zone.effect.Remove, zone.effect)
            end
            table.remove(asphyxiaZones, i)
        end
    end
end

local function updateEternalGuardians(player, slotKey)
    local count = getPersistedGuardianCount(player)
    if count <= 0 then
        guardianState[slotKey] = nil
        return
    end

    local gState = guardianState[slotKey]
    if gState == nil then
        gState = {
            orbitAngle = 0,
            positions = {},
            hitCooldowns = {},
        }
        guardianState[slotKey] = gState
    end

    gState.orbitAngle = (gState.orbitAngle + GUARDIAN_ORBIT_SPEED_DEG) % 360
    gState.positions = {}

    local pPos = cloneVec(player.Position)
    local utils = getUtils()
    local now = getFrameCount()
    local dmg = getPlayerDamage(player) * GUARDIAN_DAMAGE_MULT
    local sourceRef = makeEntityRef(player)

    local roomSnapshot = nil
    if Isaac ~= nil and type(Isaac.GetRoomEntities) == "function" then
        local okList, list = pcall(Isaac.GetRoomEntities)
        if okList and type(list) == "table" then
            roomSnapshot = {}
            for k = 1, #list do
                roomSnapshot[k] = list[k]
            end
        end
    end

    for i = 1, count do
        local angleDeg = gState.orbitAngle + (i - 1) * (360.0 / count)
        local rad = math.rad(angleDeg)
        local gPos = Vector(
            pPos.X + math.cos(rad) * GUARDIAN_ORBIT_RADIUS,
            pPos.Y + math.sin(rad) * GUARDIAN_ORBIT_RADIUS
        )
        gState.positions[i] = gPos

        utils.ClearEnemyProjectiles(gPos, GUARDIAN_BLOCK_RADIUS)

        if roomSnapshot ~= nil and dmg > 0 then
            inGuardianDamage = true
            for k = 1, #roomSnapshot do
                local ent = roomSnapshot[k]
                if utils.IsHostileEnemy(ent) then
                    local okPos, ePos = pcall(function()
                        return ent.Position
                    end)
                    if okPos and ePos ~= nil and type(ePos.Distance) == "function" then
                        local okDist, dist = pcall(ePos.Distance, ePos, gPos)
                        if okDist and isFinite(dist) and dist <= GUARDIAN_CONTACT_RADIUS then
                            local cdKey = tostring(i) .. ":" .. utils.GetEntityKey(ent)
                            local readyAt = gState.hitCooldowns[cdKey] or 0
                            if now >= readyAt and type(ent.TakeDamage) == "function" then
                                gState.hitCooldowns[cdKey] = now + GUARDIAN_HIT_COOLDOWN
                                pcall(ent.TakeDamage, ent, dmg, 0, sourceRef, 0)
                            end
                        end
                    end
                end
            end
            inGuardianDamage = false
        end
    end
end

local function spawnFrostShards(owner, originPos, sourceVel)
    local utils = getUtils()
    local pos = cloneVec(originPos)
    local baseDir = Vector(1, 0)
    if sourceVel ~= nil then
        local okLen, len = pcall(function()
            return sourceVel:Length()
        end)
        if okLen and isFinite(len) and len > 0.1 then
            baseDir = Vector(sourceVel.X / len, sourceVel.Y / len)
        end
    end

    local tearVar = (TearVariant ~= nil and TearVariant.BLUE ~= nil) and TearVariant.BLUE or 0
    local shardDamage = getPlayerDamage(owner) * FROST_SHARD_DAMAGE_MULT
    local freezeFlag = TearFlags ~= nil and TearFlags.TEAR_FREEZE or nil
    local pierceFlag = TearFlags ~= nil and TearFlags.TEAR_PIERCING or nil

    local angles = { FROST_SHARD_ANGLE_DEG, -FROST_SHARD_ANGLE_DEG }
    for i = 1, FROST_SHARD_COUNT do
        local dir = rotateVec(baseDir, angles[i] or 0)
        local vel = Vector(dir.X * FROST_SHARD_SPEED, dir.Y * FROST_SHARD_SPEED)
        local shard = utils.SafeSpawnTear(owner, tearVar, pos, vel, shardDamage, FROST_SHARD_SCALE)
        if shard ~= nil then
            addTearFlag(shard, freezeFlag)
            addTearFlag(shard, pierceFlag)
            if Color ~= nil then
                pcall(function()
                    shard.Color = Color(0.55, 0.88, 1.0, 1.0, 0.10, 0.25, 0.35)
                end)
            end
            if type(shard.GetData) == "function" then
                local okData, tData = pcall(shard.GetData, shard)
                if okData and type(tData) == "table" then
                    tData.ApexFrostShard = true
                end
            end
        end
    end
end

local function resolvePlayerFromEntity(entity)
    if entity == nil then
        return nil
    end
    local owner = entity.Player or entity.SpawnerEntity or entity.Parent
    if owner ~= nil and type(owner.ToPlayer) == "function" then
        local ok, player = pcall(owner.ToPlayer, owner)
        if ok and player ~= nil then
            return player
        end
    end
    return nil
end

local function isFrostShard(entity)
    if entity == nil or type(entity.GetData) ~= "function" then
        return false
    end
    local okData, tData = pcall(entity.GetData, entity)
    return okData and type(tData) == "table" and tData.ApexFrostShard == true
end

local function isPlayerTear(entity)
    if entity == nil then
        return false
    end
    local tearType = (EntityType ~= nil and EntityType.ENTITY_TEAR ~= nil) and EntityType.ENTITY_TEAR or 2
    local okType, eType = pcall(function()
        return entity.Type
    end)
    if okType and eType == tearType then
        return true
    end
    if type(entity.ToTear) == "function" then
        local okCast, tear = pcall(entity.ToTear, entity)
        if okCast and tear ~= nil then
            return true
        end
    end
    return false
end

local function isBlueFly(entity)
    if entity == nil or FamiliarVariant == nil or FamiliarVariant.BLUE_FLY == nil then
        return false
    end
    local famType = (EntityType ~= nil and EntityType.ENTITY_FAMILIAR ~= nil) and EntityType.ENTITY_FAMILIAR or 3
    local okMatch, match = pcall(function()
        return entity.Type == famType and entity.Variant == FamiliarVariant.BLUE_FLY
    end)
    return okMatch and match == true
end

-- Pure testable helpers

function CrownOfAsphyxia.GetSoulHeartCount(player)
    return math.max(0, math.floor(getPlayerSoulHeartsRaw(player) / 2))
end

function CrownOfAsphyxia.GetFrostSplitChance(soulCount)
    if not isFinite(soulCount) or soulCount <= 0 then
        return 0.0
    end
    return math.min(TEAR_FROST_SPLIT_MAX, math.floor(soulCount) * TEAR_FROST_SPLIT_PER_SOUL)
end

-- Callbacks

local function onPostGameStarted(_, isContinued)
    local hadBaseline = roomBaselineReady
    resetRoomState(hadBaseline)
    if hadBaseline then
        snapshotBaselinePoops()
    end
    lastSoulCount = {}
    if isContinued ~= true then
        fallbackRelicData = {}
    end
end

local function onPreChangeRoom()
    resetRoomState(false)
end

local function onPostNewRoom()
    resetRoomState(true)
    snapshotBaselinePoops()
end

local function onPostGridEntitySpawn(_, grid)
    if not roomBaselineReady then
        return
    end
    inspectPoopGrid(grid)
end

local function onPostGridEntityPoopUpdate(_, poop)
    if not roomBaselineReady then
        return
    end
    inspectPoopGrid(poop)
end

local function onPostUpdate()
    if roomBaselineReady then
        scanRoomPoops()
    end
    if #asphyxiaZones > 0 then
        updateAsphyxiaZones()
    end
end

local function onPostPeffectUpdate(_, player)
    if not hasCrown(player) then
        return
    end
    local slotKey = getSlotKey(player)

    local soulCount = CrownOfAsphyxia.GetSoulHeartCount(player)
    if lastSoulCount[slotKey] ~= soulCount then
        lastSoulCount[slotKey] = soulCount
        if CacheFlag ~= nil and type(player.AddCacheFlags) == "function" and type(player.EvaluateItems) == "function" then
            local flags = 0
            if CacheFlag.CACHE_DAMAGE ~= nil then
                flags = flags | CacheFlag.CACHE_DAMAGE
            end
            if CacheFlag.CACHE_TEARFLAG ~= nil then
                flags = flags | CacheFlag.CACHE_TEARFLAG
            end
            if flags ~= 0 then
                player:AddCacheFlags(flags)
                player:EvaluateItems()
            end
        end
    end

    updateEternalGuardians(player, slotKey)
end

local function onEvaluateCacheDamage(_, player, cacheFlag)
    if CacheFlag == nil or cacheFlag ~= CacheFlag.CACHE_DAMAGE then
        return
    end
    if not hasCrown(player) then
        return
    end
    local soulCount = CrownOfAsphyxia.GetSoulHeartCount(player)
    if soulCount <= 0 then
        return
    end
    local stacks = math.min(MAX_SOUL_SCALING_STACKS, soulCount)
    player.Damage = getPlayerDamage(player) + SOUL_DAMAGE_STEP * stacks
end

local function onEvaluateCacheTearFlag(_, player, cacheFlag)
    if CacheFlag == nil or cacheFlag ~= CacheFlag.CACHE_TEARFLAG then
        return
    end
    if not hasCrown(player) then
        return
    end
    if CrownOfAsphyxia.GetSoulHeartCount(player) >= 1 and TearFlags ~= nil and TearFlags.TEAR_PIERCING ~= nil then
        addTearFlag(player, TearFlags.TEAR_PIERCING)
    end
end

local function onEntityTakeDmg(_, entity, amount, damageFlags, source, countdown)
    if inAsphyxiaDamage or inGuardianDamage or inFlyDamage then
        return nil
    end
    if source == nil or source.Entity == nil then
        return nil
    end
    if not getUtils().IsHostileEnemy(entity) then
        return nil
    end

    local srcEnt = source.Entity

    if isPlayerTear(srcEnt) then
        -- Frost shards spawned by Crown of Asphyxia MUST NEVER recursively re-split.
        if isFrostShard(srcEnt) then
            return nil
        end
        local owner = resolvePlayerFromEntity(srcEnt)
        local okHas, def = hasCrown(owner)
        if not okHas then
            return nil
        end
        local soulCount = CrownOfAsphyxia.GetSoulHeartCount(owner)
        if soulCount <= 0 then
            return nil
        end
        local chance = CrownOfAsphyxia.GetFrostSplitChance(soulCount)
        if nextFloat(getPlayerRng(owner, def)) < chance then
            spawnFrostShards(owner, entity.Position, srcEnt.Velocity)
        end
        return nil
    end

    if isBlueFly(srcEnt) then
        local owner = resolvePlayerFromEntity(srcEnt)
        local okHas, def = hasCrown(owner)
        if not okHas then
            return nil
        end
        local soulCount = CrownOfAsphyxia.GetSoulHeartCount(owner)
        if soulCount <= 0 then
            return nil
        end

        local burstChance = math.min(FLY_FROST_SPLIT_MAX, soulCount * FLY_FROST_SPLIT_PER_SOUL)
        if nextFloat(getPlayerRng(owner, def)) < burstChance then
            spawnFrostShards(owner, entity.Position, srcEnt.Velocity)
        end

        if isFinite(amount) and amount > 0 and type(entity.TakeDamage) == "function" then
            local stacks = math.min(MAX_SOUL_SCALING_STACKS, soulCount)
            local bonusMult = 1.0 + FLY_BONUS_DMG_PER_SOUL * stacks
            inFlyDamage = true
            local ok = pcall(entity.TakeDamage, entity, amount * bonusMult, damageFlags or 0, source, countdown or 0)
            inFlyDamage = false
            if ok then
                return false
            end
        end
        return nil
    end

    return nil
end

local function onPostRender()
    if Isaac == nil or type(Isaac.RenderText) ~= "function" then
        return
    end
    local room = getRoom()
    local utils = getUtils()
    if utils.IsWaterReflectPass(room) then
        return
    end

    local getWidth = type(Isaac.GetTextWidth) == "function" and Isaac.GetTextWidth or nil
    local zeroOffset = Vector(0, 0)

    if #asphyxiaZones > 0 then
        local zoneWidth = getWidth and getWidth(ZONE_GLYPH) or (#ZONE_GLYPH * 6)
        for i = 1, #asphyxiaZones do
            local zone = asphyxiaZones[i]
            local screenPos = utils.GetScreenRenderPos(room, zone.pos, zeroOffset)
            if screenPos ~= nil then
                local x = screenPos.X - zoneWidth * 0.5
                local y = screenPos.Y - 6
                Isaac.RenderText(ZONE_GLYPH, x + 1, y + 1, 0.15, 0.45, 0.78, 0.55)
                Isaac.RenderText(ZONE_GLYPH, x, y, 0.45, 0.85, 1.0, 0.85)
            end
        end
    end

    local gWidth = getWidth and getWidth(GUARDIAN_GLYPH) or (#GUARDIAN_GLYPH * 6)
    for _, gState in pairs(guardianState) do
        local positions = gState.positions
        if type(positions) == "table" then
            for i = 1, #positions do
                local screenPos = utils.GetScreenRenderPos(room, positions[i], zeroOffset)
                if screenPos ~= nil then
                    local x = screenPos.X - gWidth * 0.5
                    local y = screenPos.Y - 6
                    Isaac.RenderText(GUARDIAN_GLYPH, x + 1, y + 1, 0.25, 0.55, 0.95, 0.75)
                    Isaac.RenderText(GUARDIAN_GLYPH, x, y, 0.78, 0.95, 1.0, 0.98)
                end
            end
        end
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
    if hasCallback("MC_POST_GRID_ENTITY_SPAWN") then
        mod:RemoveCallback(ModCallbacks.MC_POST_GRID_ENTITY_SPAWN, onPostGridEntitySpawn)
    end
    if hasCallback("MC_POST_GRID_ENTITY_POOP_UPDATE") then
        mod:RemoveCallback(ModCallbacks.MC_POST_GRID_ENTITY_POOP_UPDATE, onPostGridEntityPoopUpdate)
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_UPDATE, onPostUpdate)
    mod:RemoveCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    mod:RemoveCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCacheDamage)
    mod:RemoveCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCacheTearFlag)
    mod:RemoveCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, onEntityTakeDmg)
    mod:RemoveCallback(ModCallbacks.MC_POST_RENDER, onPostRender)
end

function CrownOfAsphyxia.Init(mod, ctx)
    if modRef ~= nil then
        unregisterCallbacks(modRef)
    end

    modRef = mod
    CompatRef = ctx and ctx.Compat or nil
    RegistryRef = ctx and ctx.Registry or nil
    SaveManagerRef = ctx and ctx.SaveManager or nil
    UtilsRef = (ctx and ctx.Utils) or defaultUtils

    resetRoomState(false)
    lastSoulCount = {}
    fallbackRelicData = {}

    if not modRef or type(modRef.AddCallback) ~= "function" then
        return
    end

    modRef:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    if hasCallback("MC_PRE_CHANGE_ROOM") then
        modRef:AddCallback(ModCallbacks.MC_PRE_CHANGE_ROOM, onPreChangeRoom)
    end
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    if hasCallback("MC_POST_GRID_ENTITY_SPAWN") then
        local poopParam = (GridEntityType ~= nil and GridEntityType.GRID_POOP ~= nil) and GridEntityType.GRID_POOP or nil
        modRef:AddCallback(ModCallbacks.MC_POST_GRID_ENTITY_SPAWN, onPostGridEntitySpawn, poopParam)
    end
    if hasCallback("MC_POST_GRID_ENTITY_POOP_UPDATE") then
        modRef:AddCallback(ModCallbacks.MC_POST_GRID_ENTITY_POOP_UPDATE, onPostGridEntityPoopUpdate)
    end
    modRef:AddCallback(ModCallbacks.MC_POST_UPDATE, onPostUpdate)
    modRef:AddCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    if CacheFlag ~= nil and CacheFlag.CACHE_DAMAGE ~= nil then
        modRef:AddCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCacheDamage, CacheFlag.CACHE_DAMAGE)
    end
    if CacheFlag ~= nil and CacheFlag.CACHE_TEARFLAG ~= nil then
        modRef:AddCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCacheTearFlag, CacheFlag.CACHE_TEARFLAG)
    end
    modRef:AddCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, onEntityTakeDmg)
    modRef:AddCallback(ModCallbacks.MC_POST_RENDER, onPostRender)
end

return CrownOfAsphyxia
