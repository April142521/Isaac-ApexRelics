-- #7 Samson Q5 Relic: Pillars of Gaza (锁链断柱)
-- Taking real damage triggers a room-wide Pillar Shockwave that removes all
-- hostile projectiles, destroys nearby breakable obstacles (radius 260),
-- damages every hostile enemy for player.Damage * 2.5 + 15, stuns them for 75
-- frames (freeze for regular enemies, slowing + confusion for bosses), and
-- increments floor rage up to 6 (10 with Birthright). Effective rage
-- (max(rageStacks, Bloody Lust)) gives non-shard tears up to 85% chance to
-- split into 2 airborne TearVariant.STONE shards (0.50 * player.Damage, tagged
-- ApexStoneShard = true so they never re-split). Entering an uncleared combat
-- room at full rage stamps all hostile enemies as Armor-Broken (1.5x incoming
-- damage). Each new floor banks rageStacks * 0.35 into permanent base damage
-- and resets floor rage.

local defaultUtils = require("scripts.core.utils")

local PillarsOfGaza = {
    Key = "samson",
}

local DEFAULT_MAX_RAGE = 6
local BIRTHRIGHT_MAX_RAGE = 10

local SHOCKWAVE_CLEAR_PROJ_RADIUS = 9999.0
local SHOCKWAVE_GRID_RADIUS = 260.0
local SHOCKWAVE_DAMAGE_MULT = 2.5
local SHOCKWAVE_DAMAGE_FLAT = 15.0
local SHOCKWAVE_STUN_FRAMES = 75
local SHOCKWAVE_SLOW_VALUE = 0.5
local SHOCKWAVE_FLASH_FRAMES = 18

local STONE_SHARD_CHANCE_PER_RAGE = 0.14
local STONE_SHARD_CHANCE_CAP = 0.85
local STONE_SHARD_COUNT = 2
local STONE_SHARD_DAMAGE_MULT = 0.50
local STONE_SHARD_SCALE = 0.78
local STONE_SHARD_SPEED = 10.0
local STONE_SHARD_ANGLE_DEG = 35.0

local ARMOR_BREAK_BONUS_MULT = 0.5
local PERM_DMG_PER_RAGE_STACK = 0.35

local SHOCKWAVE_GLYPH = "(O)"

local BREAKABLE_GRID_NAMES = {
    "GRID_ROCK",
    "GRID_ROCKB",
    "GRID_ROCKT",
    "GRID_ROCK_ALT",
    "GRID_ROCK_ALT2",
    "GRID_ROCK_SS",
    "GRID_ROCK_GOLD",
    "GRID_ROCK_SPIKED",
    "GRID_POOP",
    "GRID_TNT",
}

local modRef = nil
local CompatRef = nil
local RegistryRef = nil
local SaveManagerRef = nil
local UtilsRef = defaultUtils

local armorBroken = {}
local shockwaveFlashes = {}
local lastSyncedPermDmg = {}
local fallbackRelicData = {}
local inShockwave = false
local inVulnBonus = false

local function isFinite(n)
    return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

local function logDebug(msg)
    if Isaac ~= nil and type(Isaac.DebugString) == "function" then
        pcall(Isaac.DebugString, "[ApexRelics:Samson] " .. tostring(msg))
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

local function hasPillars(player)
    if player == nil or isPuppetPlayer(player) or not isPlayerAlive(player) then
        return false, nil
    end
    return getUtils().HasRelic(player, PillarsOfGaza.Key, RegistryRef)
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
        local data = SaveManagerRef.GetRelicData(player, PillarsOfGaza.Key)
        if type(data) == "table" then
            return data
        end
    end
    return fallbackRelicData
end

local function getRageStacks(player)
    local data = getRelicData(player)
    local val = data.rageStacks
    if isFinite(val) and val > 0 then
        return math.floor(val)
    end
    return 0
end

local function getPermRageDmg(player)
    local data = getRelicData(player)
    local val = data.permRageDmg
    if isFinite(val) and val > 0 then
        return val
    end
    return 0
end

local function getBloodyLustEffectNum(player)
    if player == nil or CollectibleType == nil or CollectibleType.COLLECTIBLE_BLOODY_LUST == nil then
        return 0
    end
    if type(player.GetEffects) ~= "function" then
        return 0
    end
    local okEffects, effects = pcall(player.GetEffects, player)
    if not okEffects or effects == nil or type(effects.GetCollectibleEffectNum) ~= "function" then
        return 0
    end
    local okNum, num = pcall(effects.GetCollectibleEffectNum, effects, CollectibleType.COLLECTIBLE_BLOODY_LUST)
    if okNum and isFinite(num) and num > 0 then
        return math.floor(num)
    end
    return 0
end

local function getEffectiveRage(player)
    local maxRage = PillarsOfGaza.GetMaxRage(player)
    local rage = math.max(getRageStacks(player), getBloodyLustEffectNum(player))
    return math.min(maxRage, rage)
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
        local okHas, def = hasPillars(p)
        if okHas then
            holders[#holders + 1] = { player = p, def = def, slotKey = getSlotKey(p) }
        end
    end
    return holders
end

local function hasAnyHolder()
    return #getAllHolders() > 0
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
        rng:SetSeed(math.max(1, getFrameCount() + 7001), 35)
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

local function refreshDamageCache(player)
    if player == nil or CacheFlag == nil or CacheFlag.CACHE_DAMAGE == nil then
        return
    end
    if type(player.AddCacheFlags) == "function" and type(player.EvaluateItems) == "function" then
        player:AddCacheFlags(CacheFlag.CACHE_DAMAGE)
        player:EvaluateItems()
    end
end

local function getGridType(grid)
    if grid == nil then
        return nil
    end
    if type(grid.GetType) == "function" then
        local ok, gType = pcall(grid.GetType, grid)
        if ok and type(gType) == "number" then
            return gType
        end
    end
    local okDesc, descType = pcall(function()
        return grid.Desc and grid.Desc.Type
    end)
    if okDesc and type(descType) == "number" then
        return descType
    end
    return nil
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
    return nil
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

local function destroyNearbyBreakableGrids(center)
    local room = getRoom()
    if room == nil or center == nil then
        return
    end
    if type(room.GetGridSize) ~= "function"
        or type(room.GetGridEntity) ~= "function"
        or type(room.DestroyGrid) ~= "function" then
        return
    end

    local okSize, size = pcall(room.GetGridSize, room)
    if not okSize or not isFinite(size) or size <= 0 then
        return
    end

    for idx = 0, math.floor(size) - 1 do
        local okGet, grid = pcall(room.GetGridEntity, room, idx)
        if okGet and grid ~= nil then
            local gType = getGridType(grid)
            if PillarsOfGaza.IsBreakableGrid(gType) then
                local gPos = getGridWorldPos(room, grid, idx)
                if gPos ~= nil and type(gPos.Distance) == "function" then
                    local okDist, dist = pcall(gPos.Distance, gPos, center)
                    if okDist and isFinite(dist) and dist <= SHOCKWAVE_GRID_RADIUS then
                        pcall(room.DestroyGrid, room, idx, true)
                    end
                end
            end
        end
    end
end

local function applyShockwaveStun(npc, sourceRef)
    local isBoss = false
    if type(npc.IsBoss) == "function" then
        local okBoss, flag = pcall(npc.IsBoss, npc)
        if okBoss and flag == true then
            isBoss = true
        end
    end

    if isBoss then
        local slowColor = (Color ~= nil) and Color(0.75, 0.72, 0.65, 1.0, 0.12, 0.10, 0.06) or nil
        if type(npc.AddSlowing) == "function" then
            pcall(npc.AddSlowing, npc, sourceRef, SHOCKWAVE_STUN_FRAMES, SHOCKWAVE_SLOW_VALUE, slowColor)
        end
        if type(npc.AddConfusion) == "function" then
            pcall(npc.AddConfusion, npc, sourceRef, SHOCKWAVE_STUN_FRAMES, false)
        end
    else
        if type(npc.AddFreeze) == "function" then
            pcall(npc.AddFreeze, npc, sourceRef, SHOCKWAVE_STUN_FRAMES)
        end
    end
end

local function triggerPillarShockwave(player)
    local utils = getUtils()
    local center = cloneVec(player.Position)
    local shockDamage = getPlayerDamage(player) * SHOCKWAVE_DAMAGE_MULT + SHOCKWAVE_DAMAGE_FLAT
    local sourceRef = makeEntityRef(player)

    inShockwave = true
    local ok, err = pcall(function()
        utils.ClearEnemyProjectiles(center, SHOCKWAVE_CLEAR_PROJ_RADIUS)
        destroyNearbyBreakableGrids(center)

        local snapshot = snapshotRoomEntities()
        for i = 1, #snapshot do
            local ent = snapshot[i]
            if utils.IsHostileEnemy(ent) then
                applyShockwaveStun(ent, sourceRef)
                if shockDamage > 0 and type(ent.TakeDamage) == "function" then
                    pcall(ent.TakeDamage, ent, shockDamage, 0, sourceRef, 0)
                end
            end
        end
    end)
    inShockwave = false
    if not ok then
        logDebug("Pillar Shockwave error: " .. tostring(err))
    end

    local maxRage = PillarsOfGaza.GetMaxRage(player)
    local data = getRelicData(player)
    data.rageStacks = math.min(maxRage, getRageStacks(player) + 1)

    shockwaveFlashes[#shockwaveFlashes + 1] = {
        pos = center,
        expireFrame = getFrameCount() + SHOCKWAVE_FLASH_FRAMES,
    }

    if SoundEffect ~= nil and SoundEffect.SOUND_EXPLOSION_STRONG ~= nil then
        utils.PlaySound(SoundEffect.SOUND_EXPLOSION_STRONG, 0.85, 0.9)
    end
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

local function isStoneShard(entity)
    if entity == nil or type(entity.GetData) ~= "function" then
        return false
    end
    local okData, tData = pcall(entity.GetData, entity)
    return okData and type(tData) == "table" and tData.ApexStoneShard == true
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

local function spawnStoneShards(owner, originPos, sourceVel)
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

    local stoneVariant = (TearVariant ~= nil and TearVariant.STONE ~= nil) and TearVariant.STONE or 22
    local shardDamage = getPlayerDamage(owner) * STONE_SHARD_DAMAGE_MULT
    local angles = { STONE_SHARD_ANGLE_DEG, -STONE_SHARD_ANGLE_DEG }

    for i = 1, STONE_SHARD_COUNT do
        local dir = rotateVec(baseDir, angles[i] or 0)
        local vel = Vector(dir.X * STONE_SHARD_SPEED, dir.Y * STONE_SHARD_SPEED)
        local shard = utils.SafeSpawnTear(owner, stoneVariant, pos, vel, shardDamage, STONE_SHARD_SCALE)
        if shard ~= nil and type(shard.GetData) == "function" then
            local okData, tData = pcall(shard.GetData, shard)
            if okData and type(tData) == "table" then
                tData.ApexStoneShard = true
            end
        end
    end
end

local function tryStampRoomArmorBreak()
    local room = getRoom()
    if room == nil or type(room.IsClear) ~= "function" then
        return
    end
    local okClear, cleared = pcall(room.IsClear, room)
    if not okClear or cleared == true then
        return
    end

    local holders = getAllHolders()
    local hasFullRage = false
    for i = 1, #holders do
        local p = holders[i].player
        if getEffectiveRage(p) >= PillarsOfGaza.GetMaxRage(p) then
            hasFullRage = true
            break
        end
    end
    if not hasFullRage then
        return
    end

    local utils = getUtils()
    local snapshot = snapshotRoomEntities()
    for i = 1, #snapshot do
        local ent = snapshot[i]
        if utils.IsHostileEnemy(ent) then
            armorBroken[utils.GetEntityKey(ent)] = true
        end
    end
end

local function resetRoomState()
    armorBroken = {}
    shockwaveFlashes = {}
    inShockwave = false
    inVulnBonus = false
end

-- Pure testable helpers

function PillarsOfGaza.GetMaxRage(player)
    if player ~= nil
        and CollectibleType ~= nil
        and CollectibleType.COLLECTIBLE_BIRTHRIGHT ~= nil
        and type(player.HasCollectible) == "function" then
        local ok, has = pcall(player.HasCollectible, player, CollectibleType.COLLECTIBLE_BIRTHRIGHT)
        if ok and has == true then
            return BIRTHRIGHT_MAX_RAGE
        end
    end
    return DEFAULT_MAX_RAGE
end

function PillarsOfGaza.IsBreakableGrid(gridType)
    if type(gridType) ~= "number" or GridEntityType == nil then
        return false
    end
    for i = 1, #BREAKABLE_GRID_NAMES do
        local enumVal = GridEntityType[BREAKABLE_GRID_NAMES[i]]
        if type(enumVal) == "number" and gridType == enumVal then
            return true
        end
    end
    return false
end

-- Callbacks

local function onPostGameStarted(_, isContinued)
    inShockwave = false
    inVulnBonus = false
    lastSyncedPermDmg = {}
    if isContinued ~= true then
        fallbackRelicData = {}
    else
        -- Real Isaac fires MC_POST_NEW_ROOM before MC_POST_GAME_STARTED(true):
        -- preserve any armor-break stamps already set, and stamp now if the
        -- continued save restored full rage.
        tryStampRoomArmorBreak()
    end
end

local function onPreChangeRoom()
    resetRoomState()
end

local function onPostNewRoom()
    resetRoomState()
    tryStampRoomArmorBreak()
end

local function onPostNewLevel()
    local game = getGame()
    if not game or type(game.GetNumPlayers) ~= "function" or type(game.GetPlayer) ~= "function" then
        return
    end
    local count = game:GetNumPlayers()
    for i = 0, count - 1 do
        local p = game:GetPlayer(i)
        if hasPillars(p) then
            local data = getRelicData(p)
            local stacks = getRageStacks(p)
            if stacks > 0 then
                data.permRageDmg = getPermRageDmg(p) + stacks * PERM_DMG_PER_RAGE_STACK
            end
            data.rageStacks = 0
            lastSyncedPermDmg[getSlotKey(p)] = getPermRageDmg(p)
            refreshDamageCache(p)
        end
    end
end

local function onEntityTakeDmg(_, entity, amount, damageFlags, source, countdown)
    if inShockwave or inVulnBonus then
        return nil
    end
    if entity == nil then
        return nil
    end

    if type(entity.ToPlayer) == "function" then
        local okPlayer, player = pcall(entity.ToPlayer, entity)
        if okPlayer and player ~= nil then
            if hasPillars(player) and not isFakeDamage(damageFlags) and isFinite(amount) and amount > 0 then
                triggerPillarShockwave(player)
            end
            return nil
        end
    end

    local utils = getUtils()
    if not utils.IsHostileEnemy(entity) then
        return nil
    end

    -- Stone-shard split on player non-shard tear hits.
    if source ~= nil and source.Entity ~= nil and isPlayerTear(source.Entity) and not isStoneShard(source.Entity) then
        local owner = resolveTearOwner(source.Entity)
        local okHas, def = hasPillars(owner)
        if okHas then
            local effRage = getEffectiveRage(owner)
            if effRage > 0 then
                local chance = math.min(STONE_SHARD_CHANCE_CAP, effRage * STONE_SHARD_CHANCE_PER_RAGE)
                if nextFloat(getPlayerRng(owner, def)) < chance then
                    spawnStoneShards(owner, entity.Position, source.Entity.Velocity)
                end
            end
        end
    end

    -- Armor-Break +50% incoming vulnerability amplification (non-recursive).
    if armorBroken[utils.GetEntityKey(entity)] == true
        and hasAnyHolder()
        and isFinite(amount)
        and amount > 0
        and type(entity.TakeDamage) == "function" then
        inVulnBonus = true
        local ok, err = pcall(
            entity.TakeDamage,
            entity,
            amount * ARMOR_BREAK_BONUS_MULT,
            damageFlags or 0,
            source,
            countdown or 0
        )
        inVulnBonus = false
        if not ok then
            logDebug("Armor-Break bonus error: " .. tostring(err))
        end
    end

    return nil
end

local function onPostPeffectUpdate(_, player)
    local slotKey = getSlotKey(player)
    if not hasPillars(player) then
        lastSyncedPermDmg[slotKey] = nil
        return
    end
    local currentPerm = getPermRageDmg(player)
    if currentPerm ~= (lastSyncedPermDmg[slotKey] or 0) then
        lastSyncedPermDmg[slotKey] = currentPerm
        refreshDamageCache(player)
    end
end

local function onEvaluateCacheDamage(_, player, cacheFlag)
    if CacheFlag == nil or cacheFlag ~= CacheFlag.CACHE_DAMAGE then
        return
    end
    if not hasPillars(player) then
        return
    end
    local bonus = getPermRageDmg(player)
    if bonus > 0 then
        player.Damage = getPlayerDamage(player) + bonus
    end
end

local function onPostRender()
    if #shockwaveFlashes == 0 or Isaac == nil or type(Isaac.RenderText) ~= "function" then
        return
    end
    local room = getRoom()
    local utils = getUtils()
    if utils.IsWaterReflectPass(room) then
        return
    end

    local now = getFrameCount()
    local width = (type(Isaac.GetTextWidth) == "function") and Isaac.GetTextWidth(SHOCKWAVE_GLYPH) or (#SHOCKWAVE_GLYPH * 6)
    local zeroOffset = Vector(0, 0)

    for i = #shockwaveFlashes, 1, -1 do
        local flash = shockwaveFlashes[i]
        if now > flash.expireFrame then
            table.remove(shockwaveFlashes, i)
        else
            local screenPos = utils.GetScreenRenderPos(room, flash.pos, zeroOffset)
            if screenPos ~= nil then
                local alpha = math.max(0.15, (flash.expireFrame - now + 1) / (SHOCKWAVE_FLASH_FRAMES + 1))
                local x = screenPos.X - width * 0.5
                local y = screenPos.Y - 6
                Isaac.RenderText(SHOCKWAVE_GLYPH, x + 1, y + 1, 0.25, 0.12, 0.05, alpha * 0.7)
                Isaac.RenderText(SHOCKWAVE_GLYPH, x, y, 0.95, 0.80, 0.45, alpha)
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
    mod:RemoveCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    mod:RemoveCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCacheDamage)
    mod:RemoveCallback(ModCallbacks.MC_POST_RENDER, onPostRender)
end

function PillarsOfGaza.Init(mod, ctx)
    if modRef ~= nil then
        unregisterCallbacks(modRef)
    end

    modRef = mod
    CompatRef = ctx and ctx.Compat or nil
    RegistryRef = ctx and ctx.Registry or nil
    SaveManagerRef = ctx and ctx.SaveManager or nil
    UtilsRef = (ctx and ctx.Utils) or defaultUtils

    resetRoomState()
    lastSyncedPermDmg = {}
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
    modRef:AddCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, onEntityTakeDmg)
    modRef:AddCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    if CacheFlag ~= nil and CacheFlag.CACHE_DAMAGE ~= nil then
        modRef:AddCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCacheDamage, CacheFlag.CACHE_DAMAGE)
    end
    modRef:AddCallback(ModCallbacks.MC_POST_RENDER, onPostRender)
end

return PillarsOfGaza
