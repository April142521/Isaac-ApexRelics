-- #6 Eve Q5 Relic: Core of the Forbidden (禁果之核)
-- Voluntary half-red-heart expenditure spawns floor-persistent Crimson Ravens
-- (capped at 12, reset on MC_POST_NEW_LEVEL) that autonomously hunt hostile
-- enemies for 0.60 * player.Damage every 18 frames and boost flat fire rate by
-- +0.25 TPS each. At 5+ active ravens, Eve gains TEAR_PIERCING and fired tears
-- transform into enlarged crimson Blood Scythes (TearVariant.SCHYTHE, 1.2x
-- scale, 1.25x damage). Every 12 deduped hostile kills refunds 1 half red heart
-- (healing when below GetEffectiveMaxHearts(), else dropping HEART_HALF).

local defaultUtils = require("scripts.core.utils")

local CoreOfTheForbidden = {
    Key = "eve",
}

local MAX_RAVENS = 12
local TPS_PER_RAVEN = 0.25
local RAVEN_DAMAGE_MULT = 0.60
local RAVEN_ATTACK_COOLDOWN = 18
local RAVEN_MOVE_SPEED = 9.0
local RAVEN_ATTACK_RANGE = 28.0
local RAVEN_ORBIT_RADIUS = 36.0
local RAVEN_ORBIT_RING_STEP = 8.0
local RAVEN_ORBIT_SPEED_DEG = 3.5
local RAVEN_ORBIT_LERP = 0.18

local SCYTHE_THRESHOLD = 5
local SCYTHE_SCALE_MULT = 1.2
local SCYTHE_DAMAGE_MULT = 1.25

local KILLS_PER_HEART_REFUND = 12

local ADD_HEALTH_RED_FALLBACK = 1
local ADD_HEALTH_MAX_FALLBACK = 2

local NON_ENEMY_NPC_TYPE_FALLBACKS = {
    { name = "ENTITY_SHOPKEEPER", id = 17 },
    { name = "ENTITY_FIREPLACE", id = 33 },
    { name = "ENTITY_STONEHEAD", id = 42 },
    { name = "ENTITY_GRIMACE", id = 42 },
    { name = "ENTITY_POKY", id = 44 },
    { name = "ENTITY_CONSTANT_STONE_SHOOTER", id = 202 },
    { name = "ENTITY_BRIMSTONE_HEAD", id = 203 },
    { name = "ENTITY_GAPING_MAW", id = 235 },
    { name = "ENTITY_BROKEN_GAPING_MAW", id = 236 },
    { name = "ENTITY_STONEY", id = 302 },
}

local RAVEN_GLYPH = "v"

local modRef = nil
local CompatRef = nil
local RegistryRef = nil
local SaveManagerRef = nil
local UtilsRef = defaultUtils

local ravenStates = {}
local countedDeaths = {}
local frameSpendState = {}
local lastNonVoluntaryDmgFrame = {}
local lastSyncedRavens = {}
local fallbackRelicData = {}
local inRavenDamage = false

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

local function getRoomType()
    local room = getRoom()
    if room ~= nil and type(room.GetType) == "function" then
        local ok, rType = pcall(room.GetType, room)
        if ok and type(rType) == "number" then
            return rType
        end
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

local function hasCore(player)
    if player == nil or isPuppetPlayer(player) or not isPlayerAlive(player) then
        return false, nil
    end
    return getUtils().HasRelic(player, CoreOfTheForbidden.Key, RegistryRef)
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
        local data = SaveManagerRef.GetRelicData(player, CoreOfTheForbidden.Key)
        if type(data) == "table" then
            return data
        end
    end
    return fallbackRelicData
end

local function getFloorRavens(player)
    local data = getRelicData(player)
    local val = data.floorRavens
    if isFinite(val) and val > 0 then
        return math.min(MAX_RAVENS, math.floor(val))
    end
    return 0
end

local function getKillCounter(player)
    local data = getRelicData(player)
    local val = data.killCounter
    if isFinite(val) and val > 0 then
        return math.floor(val)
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
        local okHas, def = hasCore(p)
        if okHas then
            holders[#holders + 1] = { player = p, def = def, slotKey = getSlotKey(p) }
        end
    end
    return holders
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

local function makeEntityRef(entity)
    if type(_G.EntityRef) == "function" and entity ~= nil then
        local ok, ref = pcall(_G.EntityRef, entity)
        if ok and ref ~= nil then
            return ref
        end
    end
    return { Entity = entity }
end

local function hasEntityFlag(entity, flag)
    if entity == nil or type(flag) ~= "number" then
        return false
    end
    if type(entity.HasEntityFlags) == "function" then
        local ok, has = pcall(entity.HasEntityFlags, entity, flag)
        if ok and (has == true or has == false) then
            return has
        end
    end
    local okField, mask = pcall(function()
        return entity.EntityFlags
    end)
    return okField and type(mask) == "number" and (mask & flag) == flag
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

local function refreshPlayerCaches(player)
    if player == nil or CacheFlag == nil then
        return
    end
    if type(player.AddCacheFlags) ~= "function" or type(player.EvaluateItems) ~= "function" then
        return
    end
    local flags = 0
    if CacheFlag.CACHE_FIREDELAY ~= nil then
        flags = flags | CacheFlag.CACHE_FIREDELAY
    end
    if CacheFlag.CACHE_TEARFLAG ~= nil then
        flags = flags | CacheFlag.CACHE_TEARFLAG
    end
    if flags ~= 0 then
        player:AddCacheFlags(flags)
        player:EvaluateItems()
    end
end

local function resetTransientRoomState()
    ravenStates = {}
    countedDeaths = {}
    frameSpendState = {}
    lastNonVoluntaryDmgFrame = {}
    inRavenDamage = false
end

local function isFakeDamage(flags)
    return type(flags) == "number"
        and DamageFlag ~= nil
        and DamageFlag.DAMAGE_FAKE ~= nil
        and (flags & DamageFlag.DAMAGE_FAKE) ~= 0
end

local function classifyAddHealthLoss(addHealthType, roomType)
    if addHealthType == nil then
        return "addHearts"
    end
    if type(addHealthType) ~= "number" then
        return nil
    end
    local redBit = (AddHealthType ~= nil and type(AddHealthType.RED) == "number")
        and AddHealthType.RED
        or ADD_HEALTH_RED_FALLBACK
    local maxBit = (AddHealthType ~= nil and type(AddHealthType.MAX) == "number")
        and AddHealthType.MAX
        or ADD_HEALTH_MAX_FALLBACK

    if (addHealthType & redBit) ~= 0 then
        return "addHearts"
    end
    if (addHealthType & maxBit) ~= 0
        and RoomType ~= nil
        and RoomType.ROOM_DEVIL ~= nil
        and roomType == RoomType.ROOM_DEVIL then
        return "maxHearts"
    end
    return nil
end

local function recordVoluntarySpend(player, channel, halfHearts, frame)
    if player == nil or not isFinite(halfHearts) or halfHearts <= 0 then
        return
    end
    local slotKey = getSlotKey(player)
    local st = frameSpendState[slotKey]
    if st == nil or st.frame ~= frame then
        st = {
            frame = frame,
            dmg = 0,
            addHearts = 0,
            maxHearts = 0,
            awarded = 0,
        }
        frameSpendState[slotKey] = st
    end

    st[channel] = (st[channel] or 0) + halfHearts
    -- Track each channel independently so same-frame TakeDamage + AddHearts (or
    -- Devil Deal MAX + RED) never double-count while distinct spends still add up.
    local total = math.max(st.dmg, st.addHearts, st.maxHearts)
    local delta = total - st.awarded
    if delta <= 0 then
        return
    end
    st.awarded = total

    local data = getRelicData(player)
    local current = getFloorRavens(player)
    local nextCount = math.min(MAX_RAVENS, current + delta)
    data.floorRavens = nextCount
    if nextCount ~= current then
        lastSyncedRavens[slotKey] = nextCount
        refreshPlayerCaches(player)
    end
end

local function syncRavensForHolder(player, slotKey)
    local targetCount = getFloorRavens(player)
    if targetCount <= 0 then
        ravenStates[slotKey] = nil
        return nil
    end

    local rState = ravenStates[slotKey]
    if rState == nil then
        rState = {
            orbitAngle = 0,
            ravens = {},
        }
        ravenStates[slotKey] = rState
    end

    local list = rState.ravens
    local pPos = cloneVec(player.Position)

    while #list < targetCount do
        local idx = #list + 1
        local angleRad = math.rad((idx - 1) * (360.0 / targetCount))
        local radius = (targetCount > 6)
            and (RAVEN_ORBIT_RADIUS + ((idx - 1) % 2) * RAVEN_ORBIT_RING_STEP)
            or RAVEN_ORBIT_RADIUS
        list[idx] = {
            pos = Vector(pPos.X + math.cos(angleRad) * radius, pPos.Y + math.sin(angleRad) * radius),
            readyAt = 0,
        }
    end
    while #list > targetCount do
        table.remove(list)
    end

    return rState
end

local function findNearestHostileEnemy(origin, roomSnapshot)
    local utils = getUtils()
    local best = nil
    local bestDistSq = math.huge
    for i = 1, #roomSnapshot do
        local ent = roomSnapshot[i]
        if utils.IsHostileEnemy(ent) then
            local okPos, pos = pcall(function()
                return ent.Position
            end)
            if okPos and pos ~= nil then
                local dx = (pos.X or 0) - origin.X
                local dy = (pos.Y or 0) - origin.Y
                local dSq = dx * dx + dy * dy
                if dSq < bestDistSq then
                    bestDistSq = dSq
                    best = ent
                end
            end
        end
    end
    if best == nil then
        return nil, math.huge
    end
    return best, math.sqrt(bestDistSq)
end

local function updateRavens(player, slotKey)
    local rState = syncRavensForHolder(player, slotKey)
    if rState == nil then
        return
    end

    local roomSnapshot = {}
    if Isaac ~= nil and type(Isaac.GetRoomEntities) == "function" then
        local okList, list = pcall(Isaac.GetRoomEntities)
        if okList and type(list) == "table" then
            for i = 1, #list do
                roomSnapshot[i] = list[i]
            end
        end
    end

    rState.orbitAngle = (rState.orbitAngle + RAVEN_ORBIT_SPEED_DEG) % 360
    local pPos = cloneVec(player.Position)
    local now = getFrameCount()
    local ravenDmg = getPlayerDamage(player) * RAVEN_DAMAGE_MULT
    local sourceRef = makeEntityRef(player)
    local count = #rState.ravens

    for i = 1, count do
        local raven = rState.ravens[i]
        local target, dist = findNearestHostileEnemy(raven.pos, roomSnapshot)

        if target ~= nil then
            local tPos = cloneVec(target.Position)
            if dist > RAVEN_ATTACK_RANGE then
                local step = math.min(RAVEN_MOVE_SPEED, dist)
                local nx = (tPos.X - raven.pos.X) / dist
                local ny = (tPos.Y - raven.pos.Y) / dist
                raven.pos = Vector(raven.pos.X + nx * step, raven.pos.Y + ny * step)
                local ndx = tPos.X - raven.pos.X
                local ndy = tPos.Y - raven.pos.Y
                dist = math.sqrt(ndx * ndx + ndy * ndy)
            else
                raven.pos = Vector(
                    raven.pos.X + (tPos.X - raven.pos.X) * 0.35,
                    raven.pos.Y + (tPos.Y - raven.pos.Y) * 0.35
                )
            end

            if dist <= RAVEN_ATTACK_RANGE and now >= raven.readyAt and ravenDmg > 0 and type(target.TakeDamage) == "function" then
                raven.readyAt = now + RAVEN_ATTACK_COOLDOWN
                inRavenDamage = true
                pcall(target.TakeDamage, target, ravenDmg, 0, sourceRef, 0)
                inRavenDamage = false
            end
        else
            local angleRad = math.rad(rState.orbitAngle + (i - 1) * (360.0 / count))
            local radius = (count > 6)
                and (RAVEN_ORBIT_RADIUS + ((i - 1) % 2) * RAVEN_ORBIT_RING_STEP)
                or RAVEN_ORBIT_RADIUS
            local orbitX = pPos.X + math.cos(angleRad) * radius
            local orbitY = pPos.Y + math.sin(angleRad) * radius
            raven.pos = Vector(
                raven.pos.X + (orbitX - raven.pos.X) * RAVEN_ORBIT_LERP,
                raven.pos.Y + (orbitY - raven.pos.Y) * RAVEN_ORBIT_LERP
            )
        end
    end
end

local function isNonEnemyNpcType(entityType)
    if type(entityType) ~= "number" or entityType < 10 then
        return true
    end
    for i = 1, #NON_ENEMY_NPC_TYPE_FALLBACKS do
        local entry = NON_ENEMY_NPC_TYPE_FALLBACKS[i]
        local enumVal = (EntityType ~= nil and type(EntityType[entry.name]) == "number")
            and EntityType[entry.name]
            or entry.id
        if entityType == enumVal then
            return true
        end
    end
    return false
end

local function isHostileDeadNpc(npc)
    if npc == nil or type(npc.ToNPC) ~= "function" then
        return false
    end
    local okNpc, casted = pcall(npc.ToNPC, npc)
    if not okNpc or casted == nil then
        return false
    end
    local okType, eType = pcall(function()
        return casted.Type
    end)
    if not okType or isNonEnemyNpcType(eType) then
        return false
    end
    if EntityFlag ~= nil and EntityFlag.FLAG_FRIENDLY ~= nil and hasEntityFlag(casted, EntityFlag.FLAG_FRIENDLY) then
        return false
    end
    return true
end

local function refundHalfRedHeart(player)
    local hearts = 0
    if type(player.GetHearts) == "function" then
        local ok, val = pcall(player.GetHearts, player)
        if ok and isFinite(val) then
            hearts = val
        end
    end

    local effectiveMax = 0
    if type(player.GetEffectiveMaxHearts) == "function" then
        local ok, val = pcall(player.GetEffectiveMaxHearts, player)
        if ok and isFinite(val) then
            effectiveMax = val
        end
    elseif type(player.GetMaxHearts) == "function" then
        local ok, val = pcall(player.GetMaxHearts, player)
        if ok and isFinite(val) then
            effectiveMax = val
        end
    end

    if hearts < effectiveMax and type(player.AddHearts) == "function" then
        pcall(player.AddHearts, player, 1)
        return
    end

    if Isaac == nil or type(Isaac.Spawn) ~= "function" or PickupVariant == nil or HeartSubType == nil then
        return
    end
    local room = getRoom()
    local spawnPos = cloneVec(player.Position)
    if room ~= nil and type(room.FindFreePickupSpawnPosition) == "function" then
        local okFree, freePos = pcall(room.FindFreePickupSpawnPosition, room, spawnPos, 0, true)
        if okFree and freePos ~= nil then
            spawnPos = freePos
        end
    end
    local pickupType = (EntityType ~= nil and EntityType.ENTITY_PICKUP ~= nil) and EntityType.ENTITY_PICKUP or 5
    pcall(Isaac.Spawn, pickupType, PickupVariant.PICKUP_HEART, HeartSubType.HEART_HALF, spawnPos, Vector(0, 0), player)
end

local function resolveTearOwner(tear)
    if tear == nil then
        return nil
    end
    local spawner = tear.SpawnerEntity or tear.Parent
    if spawner ~= nil and type(spawner.ToPlayer) == "function" then
        local ok, player = pcall(spawner.ToPlayer, spawner)
        if ok and player ~= nil then
            return player
        end
    end
    return nil
end

-- Pure testable helpers

function CoreOfTheForbidden.IsVoluntaryRedHeartSpend(flags, roomType)
    if type(flags) ~= "number" or flags <= 0 or DamageFlag == nil then
        return false
    end
    if isFakeDamage(flags) then
        return false
    end
    if DamageFlag.DAMAGE_RED_HEARTS ~= nil and (flags & DamageFlag.DAMAGE_RED_HEARTS) ~= 0 then
        return true
    end
    if DamageFlag.DAMAGE_IV_BAG ~= nil and (flags & DamageFlag.DAMAGE_IV_BAG) ~= 0 then
        return true
    end
    if DamageFlag.DAMAGE_DEVIL ~= nil and (flags & DamageFlag.DAMAGE_DEVIL) ~= 0 then
        return true
    end
    if DamageFlag.DAMAGE_CURSED_DOOR ~= nil and (flags & DamageFlag.DAMAGE_CURSED_DOOR) ~= 0 then
        return true
    end
    if DamageFlag.DAMAGE_SPIKES ~= nil
        and (flags & DamageFlag.DAMAGE_SPIKES) ~= 0
        and RoomType ~= nil
        and RoomType.ROOM_SACRIFICE ~= nil
        and roomType == RoomType.ROOM_SACRIFICE then
        return true
    end
    return false
end

-- Callbacks

local function onPostGameStarted(_, isContinued)
    resetTransientRoomState()
    lastSyncedRavens = {}
    if isContinued ~= true then
        fallbackRelicData = {}
    end
end

local function onPreChangeRoom()
    resetTransientRoomState()
end

local function onPostNewRoom()
    resetTransientRoomState()
end

local function onPostNewLevel()
    resetTransientRoomState()
    lastSyncedRavens = {}
    fallbackRelicData.floorRavens = 0

    local game = getGame()
    if not game or type(game.GetNumPlayers) ~= "function" or type(game.GetPlayer) ~= "function" then
        return
    end
    local count = game:GetNumPlayers()
    for i = 0, count - 1 do
        local p = game:GetPlayer(i)
        if p ~= nil then
            local data = getRelicData(p)
            data.floorRavens = 0
            if hasCore(p) then
                lastSyncedRavens[getSlotKey(p)] = 0
                refreshPlayerCaches(p)
            end
        end
    end
end

local function onEntityTakeDmg(_, entity, amount, damageFlags)
    if inRavenDamage then
        return nil
    end
    if entity == nil or type(entity.ToPlayer) ~= "function" then
        return nil
    end
    local okPlayer, player = pcall(entity.ToPlayer, entity)
    if not okPlayer or player == nil or not hasCore(player) then
        return nil
    end
    if not isFinite(amount) or amount <= 0 then
        return nil
    end

    local frame = getFrameCount()
    if CoreOfTheForbidden.IsVoluntaryRedHeartSpend(damageFlags, getRoomType()) then
        local hasExplicitRedSpend = DamageFlag ~= nil and (
            (DamageFlag.DAMAGE_RED_HEARTS ~= nil and (damageFlags & DamageFlag.DAMAGE_RED_HEARTS) ~= 0)
            or (DamageFlag.DAMAGE_IV_BAG ~= nil and (damageFlags & DamageFlag.DAMAGE_IV_BAG) ~= 0)
            or (DamageFlag.DAMAGE_DEVIL ~= nil and (damageFlags & DamageFlag.DAMAGE_DEVIL) ~= 0)
        )
        local shouldCount = true
        if not hasExplicitRedSpend then
            local soulHearts = 0
            if type(player.GetSoulHearts) == "function" then
                local okSoul, val = pcall(player.GetSoulHearts, player)
                if okSoul and isFinite(val) then
                    soulHearts = val
                end
            end
            if soulHearts > 0 then
                shouldCount = false
            end
        end
        if shouldCount then
            recordVoluntarySpend(player, "dmg", math.floor(amount), frame)
        elseif not isFakeDamage(damageFlags) then
            lastNonVoluntaryDmgFrame[getSlotKey(player)] = frame
        end
    elseif not isFakeDamage(damageFlags) then
        lastNonVoluntaryDmgFrame[getSlotKey(player)] = frame
    end
    return nil
end

local function onPostPlayerAddHearts(_, player, amount, addHealthType)
    if not isFinite(amount) or amount >= 0 then
        return
    end
    if not hasCore(player) then
        return
    end

    local channel = classifyAddHealthLoss(addHealthType, getRoomType())
    if channel == nil then
        return
    end

    local frame = getFrameCount()
    local slotKey = getSlotKey(player)
    if lastNonVoluntaryDmgFrame[slotKey] == frame then
        return
    end

    local halfHearts = math.floor(-amount)
    if halfHearts > 0 then
        recordVoluntarySpend(player, channel, halfHearts, frame)
    end
end

local function onPostPeffectUpdate(_, player)
    local slotKey = getSlotKey(player)
    if not hasCore(player) then
        ravenStates[slotKey] = nil
        frameSpendState[slotKey] = nil
        lastNonVoluntaryDmgFrame[slotKey] = nil
        lastSyncedRavens[slotKey] = nil
        return
    end
    local currentRavens = getFloorRavens(player)
    if lastSyncedRavens[slotKey] ~= currentRavens then
        lastSyncedRavens[slotKey] = currentRavens
        refreshPlayerCaches(player)
    end
    updateRavens(player, slotKey)
end

local function onEvaluateCacheFireDelay(_, player, cacheFlag)
    if CacheFlag == nil or cacheFlag ~= CacheFlag.CACHE_FIREDELAY then
        return
    end
    if not hasCore(player) then
        return
    end
    local ravens = getFloorRavens(player)
    if ravens > 0 then
        getUtils().AddFlatTears(player, TPS_PER_RAVEN * ravens)
    end
end

local function onEvaluateCacheTearFlag(_, player, cacheFlag)
    if CacheFlag == nil or cacheFlag ~= CacheFlag.CACHE_TEARFLAG then
        return
    end
    if not hasCore(player) then
        return
    end
    if getFloorRavens(player) >= SCYTHE_THRESHOLD and TearFlags ~= nil and TearFlags.TEAR_PIERCING ~= nil then
        addTearFlag(player, TearFlags.TEAR_PIERCING)
    end
end

local function onPostFireTear(_, tear)
    if tear == nil then
        return
    end
    local owner = resolveTearOwner(tear)
    if not hasCore(owner) then
        return
    end
    if getFloorRavens(owner) < SCYTHE_THRESHOLD then
        return
    end

    if type(tear.GetData) == "function" then
        local okData, tData = pcall(tear.GetData, tear)
        if okData and type(tData) == "table" then
            if tData.ApexBloodScythe == true then
                return
            end
            tData.ApexBloodScythe = true
        end
    end

    if TearVariant ~= nil and TearVariant.SCHYTHE ~= nil then
        if type(tear.ChangeVariant) == "function" then
            pcall(tear.ChangeVariant, tear, TearVariant.SCHYTHE)
        else
            tear.Variant = TearVariant.SCHYTHE
        end
    end

    if TearFlags ~= nil and TearFlags.TEAR_PIERCING ~= nil then
        addTearFlag(tear, TearFlags.TEAR_PIERCING)
    end

    local curScale = isFinite(tear.Scale) and tear.Scale or 1.0
    tear.Scale = curScale * SCYTHE_SCALE_MULT

    local curDmg = isFinite(tear.CollisionDamage) and tear.CollisionDamage or getPlayerDamage(owner)
    tear.CollisionDamage = curDmg * SCYTHE_DAMAGE_MULT

    if Color ~= nil then
        pcall(function()
            tear.Color = Color(1.0, 0.18, 0.22, 1.0, 0.28, 0.0, 0.04)
        end)
    end
end

local function onPostNpcDeath(_, npc)
    if not isHostileDeadNpc(npc) then
        return
    end
    local key = getUtils().GetEntityKey(npc)
    if countedDeaths[key] then
        return
    end
    countedDeaths[key] = true

    local holders = getAllHolders()
    if #holders == 0 then
        return
    end

    for i = 1, #holders do
        local p = holders[i].player
        local data = getRelicData(p)
        local kills = getKillCounter(p) + 1
        while kills >= KILLS_PER_HEART_REFUND do
            kills = kills - KILLS_PER_HEART_REFUND
            refundHalfRedHeart(p)
        end
        data.killCounter = kills
    end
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

    local width = (type(Isaac.GetTextWidth) == "function") and Isaac.GetTextWidth(RAVEN_GLYPH) or (#RAVEN_GLYPH * 6)
    local zeroOffset = Vector(0, 0)

    for _, rState in pairs(ravenStates) do
        local list = rState.ravens
        if type(list) == "table" then
            for i = 1, #list do
                local screenPos = utils.GetScreenRenderPos(room, list[i].pos, zeroOffset)
                if screenPos ~= nil then
                    local x = screenPos.X - width * 0.5
                    local y = screenPos.Y - 6
                    Isaac.RenderText(RAVEN_GLYPH, x + 1, y + 1, 0.35, 0.02, 0.06, 0.80)
                    Isaac.RenderText(RAVEN_GLYPH, x, y, 0.95, 0.16, 0.24, 0.98)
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
    mod:RemoveCallback(ModCallbacks.MC_POST_NEW_LEVEL, onPostNewLevel)
    mod:RemoveCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, onEntityTakeDmg)
    if hasCallback("MC_POST_PLAYER_ADD_HEARTS") then
        mod:RemoveCallback(ModCallbacks.MC_POST_PLAYER_ADD_HEARTS, onPostPlayerAddHearts)
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    mod:RemoveCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCacheFireDelay)
    mod:RemoveCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCacheTearFlag)
    mod:RemoveCallback(ModCallbacks.MC_POST_FIRE_TEAR, onPostFireTear)
    mod:RemoveCallback(ModCallbacks.MC_POST_NPC_DEATH, onPostNpcDeath)
    mod:RemoveCallback(ModCallbacks.MC_POST_RENDER, onPostRender)
end

function CoreOfTheForbidden.Init(mod, ctx)
    if modRef ~= nil then
        unregisterCallbacks(modRef)
    end

    modRef = mod
    CompatRef = ctx and ctx.Compat or nil
    RegistryRef = ctx and ctx.Registry or nil
    SaveManagerRef = ctx and ctx.SaveManager or nil
    UtilsRef = (ctx and ctx.Utils) or defaultUtils

    resetTransientRoomState()
    lastSyncedRavens = {}
    fallbackRelicData = {}

    if not modRef or type(modRef.AddCallback) ~= "function" then
        return
    end

    modRef:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    if hasCallback("MC_PRE_CHANGE_ROOM") then
        modRef:AddCallback(ModCallbacks.MC_PRE_CHANGE_ROOM, onPreChangeRoom)
    end
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_LEVEL, onPostNewLevel)
    if EntityType ~= nil and EntityType.ENTITY_PLAYER ~= nil then
        modRef:AddCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, onEntityTakeDmg, EntityType.ENTITY_PLAYER)
    else
        modRef:AddCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, onEntityTakeDmg)
    end
    if hasCallback("MC_POST_PLAYER_ADD_HEARTS") then
        modRef:AddCallback(ModCallbacks.MC_POST_PLAYER_ADD_HEARTS, onPostPlayerAddHearts)
    end
    modRef:AddCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    if CacheFlag ~= nil and CacheFlag.CACHE_FIREDELAY ~= nil then
        modRef:AddCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCacheFireDelay, CacheFlag.CACHE_FIREDELAY)
    end
    if CacheFlag ~= nil and CacheFlag.CACHE_TEARFLAG ~= nil then
        modRef:AddCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCacheTearFlag, CacheFlag.CACHE_TEARFLAG)
    end
    modRef:AddCallback(ModCallbacks.MC_POST_FIRE_TEAR, onPostFireTear)
    modRef:AddCallback(ModCallbacks.MC_POST_NPC_DEATH, onPostNpcDeath)
    modRef:AddCallback(ModCallbacks.MC_POST_RENDER, onPostRender)
end

return CoreOfTheForbidden
