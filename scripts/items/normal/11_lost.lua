-- #11 The Lost Q5 Relic: Lantern of the Beyond (往生灯笼)
-- Spectral tears escalate in damage, size, homing, and spawn spectral shard sub-tears
-- each time they pass over solid obstacles/pits or pierce an enemy (capped per tear).
-- Entering an uncleared room with Holy Mantle intact arms an opening spectral shockwave
-- on the first fired tear. Breaking Holy Mantle triggers 4s (120-frame) Nether Fury
-- (2x damage, 2x fire rate clamped at -0.75, boosted speed clamped at 2.0); killing 3
-- enemies during fury reforges 1 Holy Mantle shield with i-frames (max 1 per room).

local LanternOfTheBeyond = {
    Key = "lost",
}

local MAX_ESCALATIONS_PER_TEAR = 4
local ESCALATION_DAMAGE_MULT = 1.25
local ESCALATION_SCALE_BONUS = 0.2
local MAX_TEAR_SCALE = 3.0
local SHARDS_PER_ESCALATION = 2
local SHARD_SPREAD_DEGREES = { -30, 30 }
local SHARD_DAMAGE_MULT = 0.4
local SHARD_MIN_SPEED = 6.0
local SHARD_SPEED_MULT = 0.85

local OPENING_WAVE_RANGE = 240.0
local OPENING_WAVE_COS_THRESHOLD = 0.45
local OPENING_WAVE_CLOSE_RADIUS = 20.0
local OPENING_WAVE_MIN_DAMAGE = 12.0
local OPENING_WAVE_DAMAGE_MULT = 2.5

local FURY_DURATION_FRAMES = 120
local FURY_REFORGE_KILLS = 3
local REFORGE_IFRAMES = 30
local MIN_MAX_FIRE_DELAY = -0.75
local MAX_MOVE_SPEED = 2.0

local NON_ENEMY_NPC_TYPES = {
    [17] = true, -- ENTITY_SHOPKEEPER
    [33] = true, -- ENTITY_FIREPLACE
}

local modRef = nil
local CompatRef = nil
local RegistryRef = nil

local solidRockTypes = {}
local pitType = nil
local poopType = nil
local lockType = nil
local tntType = nil
local ignoredGridTypes = {}

local roomStateByPlayer = {}
local tearStateByKey = {}
local countedDeadKeys = {}

local function getGame()
    if Game ~= nil and (type(Game) == "function" or type(Game) == "table") then
        return Game()
    end
    return nil
end

local function isFinite(num)
    return type(num) == "number" and num == num and num ~= math.huge and num ~= -math.huge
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

local function getEntityKey(entity)
    if entity == nil then
        return nil
    end
    if type(GetPtrHash) == "function" then
        local ok, hash = pcall(GetPtrHash, entity)
        if ok and type(hash) == "number" and hash ~= 0 then
            return "h:" .. tostring(hash)
        end
    end
    local okSeed, seed = pcall(function()
        return entity.InitSeed
    end)
    if okSeed and type(seed) == "number" and seed ~= 0 then
        return "s:" .. tostring(seed)
    end
    local okIdx, idx = pcall(function()
        return entity.Index
    end)
    if okIdx and type(idx) == "number" then
        return "i:" .. tostring(idx)
    end
    return nil
end

local function getEnemyIdentityKey(entity)
    if entity == nil then
        return nil
    end
    local hash = nil
    if type(GetPtrHash) == "function" then
        local ok, h = pcall(GetPtrHash, entity)
        if ok and type(h) == "number" and h ~= 0 then
            hash = h
        end
    end
    local seed = nil
    local okSeed, s = pcall(function()
        return entity.InitSeed
    end)
    if okSeed and type(s) == "number" and s ~= 0 then
        seed = s
    end
    if hash ~= nil and seed ~= nil then
        return "h:" .. tostring(hash) .. ":s:" .. tostring(seed)
    elseif hash ~= nil then
        return "h:" .. tostring(hash)
    elseif seed ~= nil then
        return "s:" .. tostring(seed)
    end
    local okIdx, idx = pcall(function()
        return entity.Index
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

local function makeEntityRef(entity)
    if entity == nil or EntityRef == nil then
        return nil
    end
    local ok, ref = pcall(EntityRef, entity)
    if ok then
        return ref
    end
    return nil
end

local function playSfx(soundId, volume, pitch)
    if type(soundId) ~= "number" or soundId <= 0 or SFXManager == nil then
        return
    end
    local okSfx, sfx = pcall(SFXManager)
    if okSfx and sfx and type(sfx.Play) == "function" then
        pcall(sfx.Play, sfx, soundId, volume or 0.75, 0, false, pitch or 1.0)
    end
end

local function getLanternItemId()
    if RegistryRef == nil then
        return -1
    end
    local def = RegistryRef.GetByKey(LanternOfTheBeyond.Key)
    if def and type(def.itemId) == "number" and def.itemId > 0 then
        return def.itemId
    end
    return -1
end

local function hasLantern(player)
    if not player or isPuppetPlayer(player) or type(player.HasCollectible) ~= "function" then
        return false
    end
    local itemId = getLanternItemId()
    if itemId <= 0 then
        return false
    end
    local ok, has = pcall(player.HasCollectible, player, itemId)
    return ok and has == true
end

local function findLanternHolders()
    local game = getGame()
    if not game or type(game.GetNumPlayers) ~= "function" or type(game.GetPlayer) ~= "function" then
        return {}
    end
    local holders = {}
    local numPlayers = game:GetNumPlayers()
    for i = 0, numPlayers - 1 do
        local p = game:GetPlayer(i)
        if p and hasLantern(p) and isPlayerAlive(p) then
            holders[#holders + 1] = p
        end
    end
    return holders
end

local function resolveTearOwner(tear)
    if not tear then
        return nil
    end
    local spawner = tear.SpawnerEntity or tear.Parent
    if not spawner or type(spawner.ToPlayer) ~= "function" then
        return nil
    end
    local ok, player = pcall(spawner.ToPlayer, spawner)
    if ok and player and hasLantern(player) then
        return player
    end
    return nil
end

local function getMantleCount(player)
    if not player or type(player.GetEffects) ~= "function" then
        return 0
    end
    if CollectibleType == nil or CollectibleType.COLLECTIBLE_HOLY_MANTLE == nil then
        return 0
    end
    local okEff, effects = pcall(player.GetEffects, player)
    if not okEff or not effects then
        return 0
    end
    if type(effects.GetCollectibleEffectNum) == "function" then
        local okNum, num = pcall(effects.GetCollectibleEffectNum, effects, CollectibleType.COLLECTIBLE_HOLY_MANTLE)
        if okNum and type(num) == "number" and num > 0 then
            return num
        end
        return 0
    end
    if type(effects.HasCollectibleEffect) == "function" then
        local okHas, has = pcall(effects.HasCollectibleEffect, effects, CollectibleType.COLLECTIBLE_HOLY_MANTLE)
        if okHas and has == true then
            return 1
        end
    end
    return 0
end

local function isRoomClear()
    local game = getGame()
    local room = (game and type(game.GetRoom) == "function") and game:GetRoom() or nil
    if room and type(room.IsClear) == "function" then
        local ok, clear = pcall(room.IsClear, room)
        if ok then
            return clear == true
        end
    end
    return false
end

local function isFriendlyNpc(npc)
    if EntityFlag ~= nil and EntityFlag.FLAG_FRIENDLY ~= nil and type(npc.HasEntityFlags) == "function" then
        local ok, friendly = pcall(npc.HasEntityFlags, npc, EntityFlag.FLAG_FRIENDLY)
        if ok and friendly == true then
            return true
        end
    end
    return false
end

local function isVulnerableActiveEnemy(entity)
    if not isEntityAlive(entity) or type(entity.ToNPC) ~= "function" then
        return nil
    end
    local okNpc, npc = pcall(entity.ToNPC, entity)
    if not okNpc or not npc or isFriendlyNpc(npc) then
        return nil
    end
    if type(npc.IsActiveEnemy) == "function" then
        local okActive, active = pcall(npc.IsActiveEnemy, npc, false)
        if not okActive or active ~= true then
            return nil
        end
    end
    if type(npc.IsVulnerableEnemy) == "function" then
        local okVuln, vuln = pcall(npc.IsVulnerableEnemy, npc)
        if not okVuln or vuln ~= true then
            return nil
        end
    end
    return npc
end

local function isEnemyForKillCount(entity)
    if not entity or type(entity.ToNPC) ~= "function" then
        return nil
    end
    local okNpc, npc = pcall(entity.ToNPC, entity)
    if not okNpc or not npc or isFriendlyNpc(npc) then
        return nil
    end
    if type(npc.IsEnemy) == "function" then
        local okEnemy, isEnemy = pcall(npc.IsEnemy, npc)
        if okEnemy then
            return isEnemy == true and npc or nil
        end
    end
    local eType = npc.Type
    if type(eType) == "number" and eType >= 10 and eType < 1000 and not NON_ENEMY_NPC_TYPES[eType] then
        return npc
    end
    return nil
end

local function snapshotRoomEntities()
    if Isaac == nil or type(Isaac.GetRoomEntities) ~= "function" then
        return {}
    end
    local ok, list = pcall(Isaac.GetRoomEntities)
    if not ok or type(list) ~= "table" then
        return {}
    end
    local copy = {}
    for i = 1, #list do
        copy[i] = list[i]
    end
    return copy
end

local function refreshLookupTables()
    solidRockTypes = {}
    pitType = nil
    poopType = nil
    lockType = nil
    tntType = nil
    ignoredGridTypes = {}

    if GridEntityType == nil then
        return
    end

    local rockNames = {
        "GRID_ROCK",
        "GRID_ROCKB",
        "GRID_ROCKT",
        "GRID_ROCK_BOMB",
        "GRID_ROCK_ALT",
        "GRID_STATUE",
        "GRID_ROCK_SS",
        "GRID_PILLAR",
        "GRID_ROCK_SPIKED",
        "GRID_ROCK_ALT2",
        "GRID_ROCK_GOLD",
    }
    for _, name in ipairs(rockNames) do
        if type(GridEntityType[name]) == "number" then
            solidRockTypes[GridEntityType[name]] = true
        end
    end

    pitType = GridEntityType.GRID_PIT
    poopType = GridEntityType.GRID_POOP
    lockType = GridEntityType.GRID_LOCK
    tntType = GridEntityType.GRID_TNT

    local ignoreNames = {
        "GRID_NULL",
        "GRID_DECORATION",
        "GRID_WALL",
        "GRID_DOOR",
        "GRID_TRAPDOOR",
        "GRID_STAIRS",
        "GRID_GRAVITY",
        "GRID_PRESSURE_PLATE",
        "GRID_SPIKES",
        "GRID_SPIKES_ONOFF",
        "GRID_SPIDERWEB",
        "GRID_TELEPORTER",
    }
    for _, name in ipairs(ignoreNames) do
        if type(GridEntityType[name]) == "number" then
            ignoredGridTypes[GridEntityType[name]] = true
        end
    end
end

local function getGridStateValue(grid)
    local okState, stateVal = pcall(function()
        return grid.State
    end)
    if okState and type(stateVal) == "number" then
        return stateVal
    end
    if type(grid.GetSaveState) == "function" then
        local okSave, save = pcall(grid.GetSaveState, grid)
        if okSave and save and type(save.State) == "number" then
            return save.State
        end
    end
    return 0
end

local function isObstacleGrid(grid)
    if not grid or type(grid.GetType) ~= "function" then
        return false
    end
    local okType, gridType = pcall(grid.GetType, grid)
    if not okType or type(gridType) ~= "number" then
        return false
    end
    if ignoredGridTypes[gridType] then
        return false
    end
    local stateVal = getGridStateValue(grid)
    local col = nil
    if GridCollisionClass ~= nil then
        local okCol, c = pcall(function()
            return grid.CollisionClass
        end)
        if okCol and type(c) == "number" then
            col = c
        end
    end
    if pitType ~= nil and gridType == pitType then
        if col ~= nil and col == GridCollisionClass.COLLISION_NONE then
            return false
        end
        if stateVal ~= nil and stateVal ~= 0 then
            return false
        end
        return true
    end
    if poopType ~= nil and gridType == poopType then
        return stateVal < 1000
    end
    if lockType ~= nil and gridType == lockType then
        return stateVal ~= 1
    end
    if tntType ~= nil and gridType == tntType then
        return stateVal < 4
    end
    if solidRockTypes[gridType] then
        return stateVal ~= 2
    end
    if col ~= nil and GridCollisionClass ~= nil then
        if col == GridCollisionClass.COLLISION_PIT then
            return stateVal == 0
        end
        if col == GridCollisionClass.COLLISION_SOLID then
            return stateVal ~= 2
        end
    end
    return false
end

local function refreshFuryCaches(player)
    if not player or CacheFlag == nil or type(player.AddCacheFlags) ~= "function" then
        return
    end
    local flags = CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_FIREDELAY | CacheFlag.CACHE_SPEED
    player:AddCacheFlags(flags)
    if type(player.EvaluateItems) == "function" then
        player:EvaluateItems()
    end
end

local function ensurePlayerState(player)
    local pKey = getEntityKey(player)
    if not pKey then
        return nil
    end
    local st = roomStateByPlayer[pKey]
    if st == nil then
        local mantle = getMantleCount(player)
        st = {
            player = player,
            lastMantleCount = mantle,
            mantleSeenInitialized = true,
            openingWaveArmed = false,
            openingWaveConsumed = false,
            furyFrames = 0,
            furyKills = 0,
            reforgedThisRoom = false,
        }
        roomStateByPlayer[pKey] = st
    else
        st.player = player
    end
    return st
end

local function resetAllState()
    roomStateByPlayer = {}
    tearStateByKey = {}
    countedDeadKeys = {}
end

local function spawnSpectralShards(tear, spawner)
    if Isaac == nil or type(Isaac.Spawn) ~= "function" or EntityType == nil or EntityType.ENTITY_TEAR == nil then
        return 0
    end
    if not tear or not tear.Position then
        return 0
    end

    local vel = tear.Velocity
    local dir = Vector(1, 0)
    local velLen = 10.0
    if vel and type(vel.Length) == "function" then
        local len = vel:Length()
        if isFinite(len) and len > 0.01 then
            velLen = len
            dir = vel:Normalized()
        end
    end
    local shardSpeed = math.max(SHARD_MIN_SPEED, velLen * SHARD_SPEED_MULT)
    local shardDamage = math.max(1.0, (isFinite(tear.CollisionDamage) and tear.CollisionDamage or 3.5) * SHARD_DAMAGE_MULT)
    local curScale = isFinite(tear.Scale) and tear.Scale or 1.0
    local shardScale = math.max(0.45, math.min(0.85, curScale * 0.6))

    local spawned = 0
    for i = 1, SHARDS_PER_ESCALATION do
        local angle = SHARD_SPREAD_DEGREES[i] or ((i % 2 == 0) and 30 or -30)
        local shardVel = (type(dir.Rotated) == "function") and (dir:Rotated(angle) * shardSpeed) or (dir * shardSpeed)
        local okSpawn, ent = pcall(Isaac.Spawn, EntityType.ENTITY_TEAR, 0, 0, tear.Position, shardVel, spawner)
        if okSpawn and ent then
            local shard = (type(ent.ToTear) == "function") and ent:ToTear() or ent
            local sData = getEntityData(shard)
            if sData then
                sData.ApexLostShard = true
            end
            shard.CollisionDamage = shardDamage
            shard.Scale = shardScale
            shard.Height = (tear.Height and tear.Height < -10) and tear.Height or -23.75
            shard.FallingSpeed = math.min(0, tear.FallingSpeed or 0)
            if type(shard.AddTearFlags) == "function" and TearFlags ~= nil then
                if TearFlags.TEAR_SPECTRAL ~= nil then
                    shard:AddTearFlags(TearFlags.TEAR_SPECTRAL)
                end
                if TearFlags.TEAR_HOMING ~= nil then
                    shard:AddTearFlags(TearFlags.TEAR_HOMING)
                end
            end
            spawned = spawned + 1
        end
    end
    return spawned
end

local function OnTearPassThrough(tear, targetOrGrid, kind)
    if not isEntityAlive(tear) then
        return { escalated = false, reason = "dead_tear", escalations = 0, shardsSpawned = 0 }
    end
    local tData = getEntityData(tear)
    if tData and tData.ApexLostShard == true then
        return { escalated = false, reason = "shard", escalations = 0, shardsSpawned = 0 }
    end
    local owner = resolveTearOwner(tear)
    if not owner then
        return { escalated = false, reason = "no_owner", escalations = 0, shardsSpawned = 0 }
    end
    local tKey = getEntityKey(tear)
    if not tKey then
        return { escalated = false, reason = "no_key", escalations = 0, shardsSpawned = 0 }
    end

    local st = tearStateByKey[tKey]
    if st == nil then
        st = {
            escalations = 0,
            visitedGrids = {},
            visitedEnemies = {},
        }
        tearStateByKey[tKey] = st
    end

    local resolvedKind = kind
    if resolvedKind == nil and targetOrGrid ~= nil then
        if type(targetOrGrid) == "number" then
            resolvedKind = "grid"
        elseif type(targetOrGrid) == "table" or type(targetOrGrid) == "userdata" then
            resolvedKind = "enemy"
        end
    end

    local enemyKey = nil
    if resolvedKind == "grid" and type(targetOrGrid) == "number" then
        if st.visitedGrids[targetOrGrid] then
            return { escalated = false, reason = "duplicate_grid", escalations = st.escalations, shardsSpawned = 0 }
        end
    elseif resolvedKind == "enemy" and targetOrGrid ~= nil then
        enemyKey = getEnemyIdentityKey(targetOrGrid)
        if enemyKey and st.visitedEnemies[enemyKey] then
            return { escalated = false, reason = "duplicate_enemy", escalations = st.escalations, shardsSpawned = 0 }
        end
    end

    if st.escalations >= MAX_ESCALATIONS_PER_TEAR then
        return { escalated = false, reason = "capped", escalations = st.escalations, shardsSpawned = 0 }
    end

    if resolvedKind == "grid" and type(targetOrGrid) == "number" then
        st.visitedGrids[targetOrGrid] = true
    elseif resolvedKind == "enemy" and enemyKey then
        st.visitedEnemies[enemyKey] = true
    end
    st.escalations = st.escalations + 1

    local curDamage = isFinite(tear.CollisionDamage) and tear.CollisionDamage or 3.5
    tear.CollisionDamage = math.max(0.1, curDamage * ESCALATION_DAMAGE_MULT)

    local curScale = isFinite(tear.Scale) and tear.Scale or 1.0
    if curScale < MAX_TEAR_SCALE then
        tear.Scale = math.min(MAX_TEAR_SCALE, curScale + ESCALATION_SCALE_BONUS)
    end

    if type(tear.AddTearFlags) == "function" and TearFlags ~= nil then
        if TearFlags.TEAR_SPECTRAL ~= nil then
            tear:AddTearFlags(TearFlags.TEAR_SPECTRAL)
        end
        if TearFlags.TEAR_HOMING ~= nil then
            tear:AddTearFlags(TearFlags.TEAR_HOMING)
        end
    end

    local shardsSpawned = spawnSpectralShards(tear, owner)
    return {
        escalated = true,
        escalations = st.escalations,
        shardsSpawned = shardsSpawned,
        damage = tear.CollisionDamage,
        scale = tear.Scale,
    }
end

local function OnMantleBreak(player)
    if not player or not hasLantern(player) then
        return false
    end
    local st = ensurePlayerState(player)
    if not st then
        return false
    end
    st.lastMantleCount = 0
    st.mantleSeenInitialized = true
    st.openingWaveArmed = false
    st.furyFrames = FURY_DURATION_FRAMES
    st.furyKills = 0
    refreshFuryCaches(player)
    return true
end

local function releaseOpeningWave(player, tear)
    local pPos = player and player.Position or nil
    if not pPos or type(pPos.Distance) ~= "function" then
        return 0
    end
    local dir = Vector(1, 0)
    if tear and tear.Velocity and type(tear.Velocity.Length) == "function" and tear.Velocity:Length() > 0.01 then
        dir = tear.Velocity:Normalized()
    end
    local baseDmg = isFinite(player.Damage) and player.Damage or 3.5
    local waveDamage = math.max(OPENING_WAVE_MIN_DAMAGE, baseDmg * OPENING_WAVE_DAMAGE_MULT)
    local sourceRef = makeEntityRef(player)
    local hitCount = 0

    for _, ent in ipairs(snapshotRoomEntities()) do
        local npc = isVulnerableActiveEnemy(ent)
        if npc and npc.Position then
            local delta = npc.Position - pPos
            local dist = delta:Length()
            if dist <= OPENING_WAVE_RANGE then
                local inCone = (dist <= OPENING_WAVE_CLOSE_RADIUS)
                    or (type(dir.Dot) == "function" and dir:Dot(delta:Normalized()) >= OPENING_WAVE_COS_THRESHOLD)
                if inCone and type(npc.TakeDamage) == "function" then
                    if pcall(npc.TakeDamage, npc, waveDamage, 0, sourceRef, 0) then
                        hitCount = hitCount + 1
                    end
                end
            end
        end
    end

    if SoundEffect ~= nil and SoundEffect.SOUND_HOLY ~= nil then
        playSfx(SoundEffect.SOUND_HOLY, 0.7, 1.25)
    end
    return hitCount
end

local function onPostTearUpdate(_, tear)
    if not isEntityAlive(tear) then
        return
    end
    local tData = getEntityData(tear)
    if tData and tData.ApexLostShard == true then
        return
    end
    if not resolveTearOwner(tear) then
        return
    end
    if TearFlags ~= nil and TearFlags.TEAR_SPECTRAL ~= nil and type(tear.HasTearFlags) == "function" then
        local okFlag, isSpectral = pcall(tear.HasTearFlags, tear, TearFlags.TEAR_SPECTRAL)
        if not okFlag or isSpectral ~= true then
            return
        end
    end
    local game = getGame()
    local room = (game and type(game.GetRoom) == "function") and game:GetRoom() or nil
    if not room or type(room.GetGridEntityFromPos) ~= "function" then
        return
    end
    local grid = room:GetGridEntityFromPos(tear.Position)
    if not grid or not isObstacleGrid(grid) then
        return
    end
    local gridIdx = nil
    if type(grid.GetGridIndex) == "function" then
        local okIdx, idx = pcall(grid.GetGridIndex, grid)
        if okIdx and type(idx) == "number" then
            gridIdx = idx
        end
    elseif type(room.GetGridIndex) == "function" then
        local okIdx, idx = pcall(room.GetGridIndex, room, tear.Position)
        if okIdx and type(idx) == "number" then
            gridIdx = idx
        end
    end
    OnTearPassThrough(tear, gridIdx, "grid")
end

local function onPreTearCollision(_, tear, collider)
    if not isEntityAlive(tear) then
        return nil
    end
    local tData = getEntityData(tear)
    if tData and tData.ApexLostShard == true then
        return nil
    end
    if not resolveTearOwner(tear) then
        return nil
    end
    local enemy = isVulnerableActiveEnemy(collider)
    if not enemy then
        return nil
    end
    OnTearPassThrough(tear, enemy, "enemy")
    return nil
end

local function onPostEntityRemove(_, entity)
    if not entity then
        return
    end
    local tKey = getEntityKey(entity)
    if tKey then
        tearStateByKey[tKey] = nil
    end
end

local function onPostFireTear(_, tear)
    if not tear then
        return
    end
    local tData = getEntityData(tear)
    if tData and tData.ApexLostShard == true then
        return
    end
    local player = resolveTearOwner(tear)
    if not player then
        return
    end
    if type(tear.AddTearFlags) == "function" and TearFlags ~= nil and TearFlags.TEAR_SPECTRAL ~= nil then
        tear:AddTearFlags(TearFlags.TEAR_SPECTRAL)
    end
    local st = ensurePlayerState(player)
    if not st or not st.openingWaveArmed then
        return
    end
    if getMantleCount(player) > 0 then
        st.openingWaveArmed = false
        st.openingWaveConsumed = true
        releaseOpeningWave(player, tear)
    else
        st.openingWaveArmed = false
    end
end

local function onPostPeffectUpdate(_, player)
    if not player or not isPlayerAlive(player) or not hasLantern(player) then
        return
    end
    local st = ensurePlayerState(player)
    if not st then
        return
    end

    local currentMantle = getMantleCount(player)
    if not st.mantleSeenInitialized then
        st.lastMantleCount = currentMantle
        st.mantleSeenInitialized = true
        return
    end

    if st.lastMantleCount > 0 and currentMantle == 0 then
        OnMantleBreak(player)
        return
    end
    st.lastMantleCount = currentMantle

    if st.furyFrames > 0 then
        st.furyFrames = st.furyFrames - 1
        if st.furyFrames == 0 then
            st.furyKills = 0
            refreshFuryCaches(player)
        end
    end
end

local function reforgeHolyMantle(player, st)
    st.reforgedThisRoom = true
    if CollectibleType ~= nil and CollectibleType.COLLECTIBLE_HOLY_MANTLE ~= nil and type(player.GetEffects) == "function" then
        local okEff, effects = pcall(player.GetEffects, player)
        if okEff and effects and type(effects.AddCollectibleEffect) == "function" then
            pcall(effects.AddCollectibleEffect, effects, CollectibleType.COLLECTIBLE_HOLY_MANTLE, true, 1)
        end
    end
    st.lastMantleCount = getMantleCount(player)
    if type(player.SetMinDamageCooldown) == "function" then
        pcall(player.SetMinDamageCooldown, player, REFORGE_IFRAMES)
    end
    if SoundEffect ~= nil and SoundEffect.SOUND_HOLY_MANTLE ~= nil then
        playSfx(SoundEffect.SOUND_HOLY_MANTLE, 0.8, 1.0)
    end
end

local function handleEnemyDeath(entity)
    local npc = isEnemyForKillCount(entity)
    if not npc then
        return
    end
    local eKey = getEnemyIdentityKey(npc)
    if eKey and countedDeadKeys[eKey] then
        return
    end
    if eKey then
        countedDeadKeys[eKey] = true
    end

    for _, holder in ipairs(findLanternHolders()) do
        local st = ensurePlayerState(holder)
        if st and st.furyFrames > 0 then
            st.furyKills = st.furyKills + 1
            if st.furyKills >= FURY_REFORGE_KILLS and not st.reforgedThisRoom then
                reforgeHolyMantle(holder, st)
            end
        end
    end
end

local function onPostEntityKill(_, entity)
    handleEnemyDeath(entity)
end

local function onPostNpcDeath(_, npc)
    handleEnemyDeath(npc)
end

local function onEvaluateCache(_, player, cacheFlag)
    if not hasLantern(player) then
        return
    end
    if CacheFlag ~= nil and cacheFlag == CacheFlag.CACHE_TEARFLAG then
        if TearFlags ~= nil and TearFlags.TEAR_SPECTRAL ~= nil and player.TearFlags ~= nil then
            player.TearFlags = player.TearFlags | TearFlags.TEAR_SPECTRAL
        end
        return
    end

    local st = ensurePlayerState(player)
    if not st or st.furyFrames <= 0 or CacheFlag == nil then
        return
    end

    if cacheFlag == CacheFlag.CACHE_DAMAGE then
        local incoming = isFinite(player.Damage) and player.Damage or 0
        if incoming > 0 then
            player.Damage = incoming * 2.0
        end
    elseif cacheFlag == CacheFlag.CACHE_FIREDELAY then
        local incomingDelay = isFinite(player.MaxFireDelay) and player.MaxFireDelay or 10
        local currentTps = 30.0 / math.max(0.01, incomingDelay + 1.0)
        local targetTps = currentTps * 2.0
        local candidateDelay = math.max(MIN_MAX_FIRE_DELAY, (30.0 / targetTps) - 1.0)
        player.MaxFireDelay = math.min(incomingDelay, candidateDelay)
    elseif cacheFlag == CacheFlag.CACHE_SPEED then
        local incomingSpeed = isFinite(player.MoveSpeed) and player.MoveSpeed or 1.0
        if incomingSpeed > 0 and incomingSpeed < MAX_MOVE_SPEED then
            player.MoveSpeed = math.min(MAX_MOVE_SPEED, incomingSpeed * 2.0)
        end
    end
end

local function onPostNewRoom()
    local hadFuryPlayers = {}
    for _, st in pairs(roomStateByPlayer) do
        if st and st.furyFrames > 0 and st.player then
            hadFuryPlayers[#hadFuryPlayers + 1] = st.player
        end
    end

    resetAllState()

    for _, player in ipairs(hadFuryPlayers) do
        if isPlayerAlive(player) and hasLantern(player) then
            refreshFuryCaches(player)
        end
    end

    local cleared = isRoomClear()
    for _, holder in ipairs(findLanternHolders()) do
        local mantle = getMantleCount(holder)
        local st = ensurePlayerState(holder)
        if st then
            st.lastMantleCount = mantle
            st.mantleSeenInitialized = true
            st.openingWaveArmed = (not cleared and mantle > 0)
            st.openingWaveConsumed = false
            st.furyFrames = 0
            st.furyKills = 0
            st.reforgedThisRoom = false
        end
    end
end

local function onPostPlayerNewRoomTempEffects(_, player)
    if not player or not hasLantern(player) then
        return
    end
    local st = ensurePlayerState(player)
    if not st then
        return
    end
    local mantle = getMantleCount(player)
    st.lastMantleCount = mantle
    st.mantleSeenInitialized = true
    if not st.openingWaveConsumed and not isRoomClear() and mantle > 0 then
        st.openingWaveArmed = true
    end
end

local function onPostGameStarted()
    resetAllState()
end

local function unregisterCallbacks(mod)
    if not mod or type(mod.RemoveCallback) ~= "function" then
        return
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    mod:RemoveCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    if CompatRef ~= nil and CompatRef.HasCallback("MC_POST_PLAYER_NEW_ROOM_TEMP_EFFECTS") then
        mod:RemoveCallback(ModCallbacks.MC_POST_PLAYER_NEW_ROOM_TEMP_EFFECTS, onPostPlayerNewRoomTempEffects)
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    mod:RemoveCallback(ModCallbacks.MC_POST_FIRE_TEAR, onPostFireTear)
    mod:RemoveCallback(ModCallbacks.MC_POST_TEAR_UPDATE, onPostTearUpdate)
    mod:RemoveCallback(ModCallbacks.MC_PRE_TEAR_COLLISION, onPreTearCollision)
    mod:RemoveCallback(ModCallbacks.MC_POST_ENTITY_REMOVE, onPostEntityRemove)
    mod:RemoveCallback(ModCallbacks.MC_POST_ENTITY_KILL, onPostEntityKill)
    mod:RemoveCallback(ModCallbacks.MC_POST_NPC_DEATH, onPostNpcDeath)
    mod:RemoveCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
end

function LanternOfTheBeyond.Init(mod, ctx)
    if modRef ~= nil then
        unregisterCallbacks(modRef)
    end

    modRef = mod
    CompatRef = ctx and ctx.Compat or nil
    RegistryRef = ctx and ctx.Registry or nil

    refreshLookupTables()
    resetAllState()

    if not modRef or type(modRef.AddCallback) ~= "function" then
        return
    end

    modRef:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    if CompatRef ~= nil and CompatRef.HasCallback("MC_POST_PLAYER_NEW_ROOM_TEMP_EFFECTS") then
        modRef:AddCallback(ModCallbacks.MC_POST_PLAYER_NEW_ROOM_TEMP_EFFECTS, onPostPlayerNewRoomTempEffects)
    end
    modRef:AddCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    modRef:AddCallback(ModCallbacks.MC_POST_FIRE_TEAR, onPostFireTear)
    modRef:AddCallback(ModCallbacks.MC_POST_TEAR_UPDATE, onPostTearUpdate)
    modRef:AddCallback(ModCallbacks.MC_PRE_TEAR_COLLISION, onPreTearCollision)
    modRef:AddCallback(ModCallbacks.MC_POST_ENTITY_REMOVE, onPostEntityRemove, EntityType.ENTITY_TEAR)
    modRef:AddCallback(ModCallbacks.MC_POST_ENTITY_KILL, onPostEntityKill)
    modRef:AddCallback(ModCallbacks.MC_POST_NPC_DEATH, onPostNpcDeath)
    modRef:AddCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
end

LanternOfTheBeyond._Internal = {
    OnTearPassThrough = OnTearPassThrough,
    OnMantleBreak = OnMantleBreak,
}

return LanternOfTheBeyond
