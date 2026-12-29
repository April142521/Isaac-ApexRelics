-- #34 Tainted Jacob Q5 Relic: Chains of Reckoning (断罪铁索)
-- Released Dark Esau (ENTITY_DARK_ESAU = 866) leaves a player-owned non-self-
-- damaging hellfire trail (EffectVariant.RED_CANDLE_FLAME = 52) for 5s (150f),
-- deals 2.0x charge damage to hostile enemies via native { Damage = ... }, and
-- drops magnetic Soul Shards (max 8/room) that add +25% Anima Sola charge and
-- +1 persisted Reckoning stack (+0.35 dmg, cap 20).
-- While Dark Esau is chained, Jacob gains +0.30 MoveSpeed (clamped <= 2.0).
-- Once per floor (persisted across Continue, refreshed on MC_POST_NEW_LEVEL),
-- Chain Parry intercepts BOTH MC_PRE_PLAYER_COLLISION and MC_PRE_NPC_COLLISION
-- returning true to prevent PLAYER_JACOB2_B transformation, rebounding and
-- freezing/chaining Dark Esau for 3s (90f) with deferred grace i-frames.

local defaultUtils = require("scripts.core.utils")

local ChainsOfReckoning = {
    Key = "t_jacob",
}

local MAX_RECKONING_STACKS = 20
local DMG_PER_RECKONING = 0.35
local CHAINED_SPEED_BONUS = 0.30
local MAX_MOVE_SPEED = 2.0

local EMPOWERED_DURATION = 150
local HELLFIRE_INTERVAL = 5
local HELLFIRE_MIN_SPEED = 4.0
local HELLFIRE_TIMEOUT = 45
local HELLFIRE_DMG_MULT = 0.80
local ESAU_CHARGE_DMG_MULT = 2.0

local MAX_SHARDS_PER_ROOM = 8
local SHARD_DROP_COOLDOWN = 20
local SHARD_MAGNET_RADIUS = 110.0
local SHARD_COLLECT_RADIUS = 42.0
local SHARD_MAGNET_SPEED = 6.5
local SHARD_CHARGE_RATIO = 0.25

local PARRY_DURATION_FRAMES = 90
local PARRY_REBOUND_SPEED = 14.0
local PARRY_BULLET_CLEAR_RADIUS = 110.0
local PARRY_DEFERRED_IFRAMES = 30
local ANIMA_CHAIN_ATTACH_RADIUS = 48.0

local modRef = nil
local CompatRef = nil
local RegistryRef = nil
local SaveManagerRef = nil
local UtilsRef = defaultUtils

local gameStarted = false
local wasChainedByEsau = {}
local esauEmpoweredUntil = {}
local lastFlameFrameByEsau = {}
local parryBindUntilByEsau = {}
local parryReboundUntilByEsau = {}
local parryReboundDirByEsau = {}
local parryPinPosByEsau = {}
local parryGraceUntilByPair = {}
local pendingParryIframes = {}
local chainedSpeedBySlot = {}
local lastSyncedDmgStacks = {}
local roomShards = {}
local roomShardSpawnedCount = 0
local lastShardDropFrame = -999
local fallbackRelicData = {}
local shardSprite = nil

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

local function hasChains(player)
    if player == nil or isPuppetPlayer(player) or isCoopGhost(player) then
        return false, nil
    end
    return getUtils().HasRelic(player, ChainsOfReckoning.Key, RegistryRef)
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

local function getCurrentFloorKey()
    local game = getGame()
    local level = (game and type(game.GetLevel) == "function") and game:GetLevel() or nil
    local stage = (level and type(level.GetStage) == "function") and level:GetStage() or 1
    local stageType = (level and type(level.GetStageType) == "function") and level:GetStageType() or 0
    return tostring(stage) .. ":" .. tostring(stageType)
end

local function getOrInitRelicData(player)
    local data = nil
    if player ~= nil and SaveManagerRef ~= nil and type(SaveManagerRef.GetRelicData) == "function" then
        local loaded = SaveManagerRef.GetRelicData(player, ChainsOfReckoning.Key)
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
    if not isFinite(data.reckoningStacks) or data.reckoningStacks < 0 then
        data.reckoningStacks = 0
    else
        data.reckoningStacks = math.min(MAX_RECKONING_STACKS, math.floor(data.reckoningStacks))
    end
    if type(data.parryUsedFloor) ~= "string" then
        data.parryUsedFloor = ""
    end
    return data
end

local function getDarkEsauType()
    return (EntityType ~= nil and EntityType.ENTITY_DARK_ESAU) or 866
end

local function getAnimaChainVariant()
    return (EffectVariant ~= nil and EffectVariant.ANIMA_CHAIN) or 193
end

local function getAnimaSolaId()
    return (CollectibleType ~= nil and CollectibleType.COLLECTIBLE_ANIMA_SOLA) or 722
end

local function findAnyHolder()
    local game = getGame()
    if not game or type(game.GetNumPlayers) ~= "function" or type(game.GetPlayer) ~= "function" then
        return nil
    end
    local count = game:GetNumPlayers()
    for i = 0, count - 1 do
        local p = game:GetPlayer(i)
        if hasChains(p) then
            return p
        end
    end
    return nil
end

local function isDarkEsauAlive(ent)
    if ent == nil or ent.Type ~= getDarkEsauType() then
        return false
    end
    if type(ent.Exists) == "function" and not ent:Exists() then
        return false
    end
    if type(ent.IsDead) == "function" and ent:IsDead() then
        return false
    end
    return true
end

local function isSameEntity(a, b)
    if a == nil or b == nil then
        return false
    end
    if a == b then
        return true
    end
    return getUtils().GetPtrHash(a) == getUtils().GetPtrHash(b)
end

local function isDarkEsauChained(esau, now)
    if not isDarkEsauAlive(esau) then
        return false
    end
    local eKey = getUtils().GetEntityKey(esau)
    if type(parryBindUntilByEsau[eKey]) == "number" and now <= parryBindUntilByEsau[eKey] then
        return true
    end
    if Isaac ~= nil and type(Isaac.FindByType) == "function" then
        local chains = Isaac.FindByType(EntityType.ENTITY_EFFECT, getAnimaChainVariant()) or {}
        for i = 1, #chains do
            local ch = chains[i]
            if ch ~= nil and (type(ch.Exists) ~= "function" or ch:Exists()) then
                if isSameEntity(ch.Target, esau) or isSameEntity(ch.Parent, esau) then
                    return true
                end
                if ch.Position ~= nil and esau.Position ~= nil and ch.Position:Distance(esau.Position) <= ANIMA_CHAIN_ATTACH_RADIUS then
                    return true
                end
            end
        end
    end
    return false
end

local function isAnyDarkEsauChained(now)
    if Isaac == nil or type(Isaac.FindByType) ~= "function" then
        return false
    end
    local esaus = Isaac.FindByType(getDarkEsauType()) or {}
    for i = 1, #esaus do
        if isDarkEsauChained(esaus[i], now) then
            return true
        end
    end
    return false
end

local function resolveAnimaSolaSlot(player)
    if player == nil or type(player.GetActiveItem) ~= "function" then
        return nil
    end
    local animaId = getAnimaSolaId()
    local slots = {
        (ActiveSlot ~= nil and ActiveSlot.SLOT_POCKET) or 2,
        (ActiveSlot ~= nil and ActiveSlot.SLOT_PRIMARY) or 0,
        (ActiveSlot ~= nil and ActiveSlot.SLOT_SECONDARY) or 1,
        (ActiveSlot ~= nil and ActiveSlot.SLOT_POCKET2) or 3,
    }
    for i = 1, #slots do
        local s = slots[i]
        local ok, id = pcall(player.GetActiveItem, player, s)
        if ok and id == animaId then
            return s
        end
    end
    return nil
end

local function refundAnimaSolaCooldown(player)
    local slot = resolveAnimaSolaSlot(player)
    if slot == nil then
        return
    end
    local maxCharge = 180
    if type(player.GetActiveMaxCharge) == "function" then
        local okMax, val = pcall(player.GetActiveMaxCharge, player, slot)
        if okMax and isFinite(val) and val > 0 then
            maxCharge = val
        end
    end
    if type(player.GetActiveCharge) == "function" and type(player.SetActiveCharge) == "function" then
        local cur = player:GetActiveCharge(slot) or 0
        local gain = math.max(1, math.floor(maxCharge * SHARD_CHARGE_RATIO + 0.5))
        local nextVal = math.min(maxCharge, cur + gain)
        if nextVal > cur then
            pcall(player.SetActiveCharge, player, nextVal, slot)
        end
    end
end

local function syncDamageStacks(player, sk, stacks)
    if lastSyncedDmgStacks[sk] == stacks then
        return
    end
    lastSyncedDmgStacks[sk] = stacks
    if player ~= nil and type(player.AddCacheFlags) == "function" and type(player.EvaluateItems) == "function" then
        player:AddCacheFlags(CacheFlag.CACHE_DAMAGE)
        player:EvaluateItems()
    end
end

local function syncChainedSpeed(player, sk, active)
    local prev = (chainedSpeedBySlot[sk] == true)
    if prev == active then
        return
    end
    chainedSpeedBySlot[sk] = active
    if player ~= nil and type(player.AddCacheFlags) == "function" and type(player.EvaluateItems) == "function" then
        player:AddCacheFlags(CacheFlag.CACHE_SPEED)
        player:EvaluateItems()
    end
end

local function spawnSoulShard(pos, now)
    if pos == nil or roomShardSpawnedCount >= MAX_SHARDS_PER_ROOM then
        return
    end
    roomShardSpawnedCount = roomShardSpawnedCount + 1
    roomShards[#roomShards + 1] = {
        pos = Vector(pos.X, pos.Y),
        createdFrame = now,
    }
end

local function tryChainParry(player, esau)
    if player == nil or not isDarkEsauAlive(esau) then
        return nil
    end
    if not hasChains(player) then
        return nil
    end
    -- Only protect living T. Jacob (PLAYER_JACOB_B); never waste parry on already-Lost PLAYER_JACOB2_B.
    local pt = (type(player.GetPlayerType) == "function") and player:GetPlayerType() or nil
    if PlayerType ~= nil and pt ~= PlayerType.PLAYER_JACOB_B then
        return nil
    end

    local utils = getUtils()
    local now = getFrameCount()
    local sk = getSlotKey(player)
    local eKey = utils.GetEntityKey(esau)
    local pairKey = sk .. ":" .. eKey

    -- Active 3s rebound grace window keeps blocking Esau cleanly on both collision sides.
    if type(parryGraceUntilByPair[pairKey]) == "number" and now <= parryGraceUntilByPair[pairKey] then
        return true
    end

    local rData = getOrInitRelicData(player)
    local floorKey = getCurrentFloorKey()
    if rData.parryUsedFloor == floorKey then
        return nil
    end

    -- Trigger once-per-floor Chain Parry (NEVER mutate player i-frames synchronously inside collision callback).
    rData.parryUsedFloor = floorKey
    parryGraceUntilByPair[pairKey] = now + PARRY_DURATION_FRAMES
    parryBindUntilByEsau[eKey] = now + PARRY_DURATION_FRAMES
    parryReboundUntilByEsau[eKey] = now + 8
    parryPinPosByEsau[eKey] = nil
    pendingParryIframes[sk] = true

    local pPos = player.Position or Vector(320, 280)
    local ePos = esau.Position or Vector(340, 280)
    local away = (ePos - pPos)
    if away:LengthSquared() < 0.01 then
        away = Vector(1, 0)
    else
        away = away:Normalized()
    end
    parryReboundDirByEsau[eKey] = away
    esau.Velocity = away * PARRY_REBOUND_SPEED

    if Isaac ~= nil and type(Isaac.Spawn) == "function" then
        local okCh, rawCh = pcall(Isaac.Spawn, EntityType.ENTITY_EFFECT, getAnimaChainVariant(), 0, ePos, Vector(0, 0), player)
        if okCh and rawCh ~= nil then
            local ch = (type(rawCh.ToEffect) == "function" and rawCh:ToEffect()) or rawCh
            ch.Target = esau
            ch.CollisionDamage = 0
            pcall(function()
                if type(ch.SetTimeout) == "function" then
                    ch:SetTimeout(PARRY_DURATION_FRAMES)
                else
                    ch.Timeout = PARRY_DURATION_FRAMES
                end
            end)
        end
    end

    utils.ClearEnemyProjectiles(pPos, PARRY_BULLET_CLEAR_RADIUS)
    if SoundEffect ~= nil then
        if SoundEffect.SOUND_ANIMA_TRAP ~= nil then
            utils.PlaySound(SoundEffect.SOUND_ANIMA_TRAP, 0.9, 1.0)
        end
        if SoundEffect.SOUND_HOLY_MANTLE ~= nil then
            utils.PlaySound(SoundEffect.SOUND_HOLY_MANTLE, 0.7, 1.15)
        end
    end

    return true
end

local function resetRoomState()
    wasChainedByEsau = {}
    esauEmpoweredUntil = {}
    lastFlameFrameByEsau = {}
    parryBindUntilByEsau = {}
    parryReboundUntilByEsau = {}
    parryReboundDirByEsau = {}
    parryPinPosByEsau = {}
    parryGraceUntilByPair = {}
    roomShards = {}
    roomShardSpawnedCount = 0
    lastShardDropFrame = -999
end

local function resetRuntimeState()
    resetRoomState()
    pendingParryIframes = {}
    chainedSpeedBySlot = {}
    lastSyncedDmgStacks = {}
end

local function onUseAnimaSola(_, _itemId, _rng, player)
    if not hasChains(player) then
        return nil
    end
    local now = getFrameCount()
    if Isaac ~= nil and type(Isaac.FindByType) == "function" then
        local esaus = Isaac.FindByType(getDarkEsauType()) or {}
        for i = 1, #esaus do
            local esau = esaus[i]
            if isDarkEsauChained(esau, now) then
                local eKey = getUtils().GetEntityKey(esau)
                esauEmpoweredUntil[eKey] = now + EMPOWERED_DURATION
                parryBindUntilByEsau[eKey] = nil
                if SoundEffect ~= nil and SoundEffect.SOUND_ANIMA_BREAK ~= nil then
                    getUtils().PlaySound(SoundEffect.SOUND_ANIMA_BREAK, 0.75, 1.05)
                end
            end
        end
    end
    return nil
end

local function onNpcUpdateDarkEsau(_, npc)
    if not isDarkEsauAlive(npc) then
        return
    end
    local holder = findAnyHolder()
    if holder == nil then
        return
    end
    local utils = getUtils()
    local now = getFrameCount()
    local eKey = utils.GetEntityKey(npc)

    -- Actively enforce 3s Chain Parry rebound + hold despite Dark Esau's FLAG_NO_STATUS_EFFECTS immunity.
    if type(parryBindUntilByEsau[eKey]) == "number" and now <= parryBindUntilByEsau[eKey] then
        local rebUntil = parryReboundUntilByEsau[eKey] or 0
        if now <= rebUntil then
            local dir = parryReboundDirByEsau[eKey] or Vector(1, 0)
            npc.Velocity = dir * 10.0
        else
            if parryPinPosByEsau[eKey] == nil and npc.Position ~= nil then
                parryPinPosByEsau[eKey] = Vector(npc.Position.X, npc.Position.Y)
            end
            npc.Velocity = Vector(0, 0)
            if parryPinPosByEsau[eKey] ~= nil then
                npc.Position = Vector(parryPinPosByEsau[eKey].X, parryPinPosByEsau[eKey].Y)
            end
        end
    elseif parryPinPosByEsau[eKey] ~= nil then
        parryPinPosByEsau[eKey] = nil
        parryReboundUntilByEsau[eKey] = nil
        parryReboundDirByEsau[eKey] = nil
    end

    local chainedNow = isDarkEsauChained(npc, now)
    if wasChainedByEsau[eKey] == true and not chainedNow then
        esauEmpoweredUntil[eKey] = now + EMPOWERED_DURATION
    end
    wasChainedByEsau[eKey] = chainedNow

    -- Spawn player-owned non-self-damaging RED_CANDLE_FLAME trail while released & charging
    if type(esauEmpoweredUntil[eKey]) == "number" and now <= esauEmpoweredUntil[eKey] then
        local speed = (npc.Velocity ~= nil) and npc.Velocity:Length() or 0
        if speed >= HELLFIRE_MIN_SPEED then
            local prevFlame = lastFlameFrameByEsau[eKey] or -999
            if (now - prevFlame) >= HELLFIRE_INTERVAL then
                lastFlameFrameByEsau[eKey] = now
                if Isaac ~= nil and type(Isaac.Spawn) == "function" and npc.Position ~= nil then
                    local flameVar = (EffectVariant ~= nil and EffectVariant.RED_CANDLE_FLAME) or 52
                    local okF, rawFlame = pcall(Isaac.Spawn, EntityType.ENTITY_EFFECT, flameVar, 0, npc.Position, Vector(0, 0), holder)
                    if okF and rawFlame ~= nil then
                        local flame = (type(rawFlame.ToEffect) == "function" and rawFlame:ToEffect()) or rawFlame
                        flame.SpawnerEntity = holder
                        flame.CollisionDamage = math.max(2.0, (isFinite(holder.Damage) and holder.Damage or 3.5) * HELLFIRE_DMG_MULT)
                        pcall(function()
                            if type(flame.SetTimeout) == "function" then
                                flame:SetTimeout(HELLFIRE_TIMEOUT)
                            else
                                flame.Timeout = HELLFIRE_TIMEOUT
                            end
                        end)
                    end
                end
            end
        end
    end
end

local function onEntityTakeDmg(_, entity, amount, _flags, source)
    if entity == nil or source == nil or source.Entity == nil then
        return nil
    end
    if source.Entity.Type ~= getDarkEsauType() then
        return nil
    end
    if entity.Type == EntityType.ENTITY_PLAYER or entity.Type == getDarkEsauType() then
        return nil
    end
    if not getUtils().IsHostileEnemy(entity) then
        return nil
    end
    local holder = findAnyHolder()
    if holder == nil then
        return nil
    end

    local now = getFrameCount()
    local eKey = getUtils().GetEntityKey(source.Entity)
    -- Gate 2.0x charge damage & Soul Shard drops to Dark Esau released from Anima Sola (Spec §5.2).
    if type(esauEmpoweredUntil[eKey]) ~= "number" or now > esauEmpoweredUntil[eKey] then
        return nil
    end

    local boosted = (isFinite(amount) and amount or 0) * ESAU_CHARGE_DMG_MULT
    local isKill = isFinite(entity.HitPoints) and boosted >= entity.HitPoints
    if isKill or (now - lastShardDropFrame) >= SHARD_DROP_COOLDOWN then
        lastShardDropFrame = now
        spawnSoulShard(entity.Position, now)
    end
    return { Damage = boosted }
end

local function onPrePlayerCollision(_, player, collider)
    if player == nil or collider == nil or collider.Type ~= getDarkEsauType() then
        return nil
    end
    return tryChainParry(player, collider)
end

local function onPreNpcCollision(_, npc, collider)
    if npc == nil or collider == nil or npc.Type ~= getDarkEsauType() then
        return nil
    end
    if collider.Type ~= EntityType.ENTITY_PLAYER or type(collider.ToPlayer) ~= "function" then
        return nil
    end
    local player = collider:ToPlayer()
    return tryChainParry(player, npc)
end

local function onEvaluateCache(_, player, cacheFlag)
    if not hasChains(player) then
        return
    end
    local sk = getSlotKey(player)
    if cacheFlag == CacheFlag.CACHE_SPEED and chainedSpeedBySlot[sk] == true then
        local cur = isFinite(player.MoveSpeed) and player.MoveSpeed or 1.0
        player.MoveSpeed = math.max(cur, math.min(MAX_MOVE_SPEED, cur + CHAINED_SPEED_BONUS))
    elseif cacheFlag == CacheFlag.CACHE_DAMAGE then
        local rData = getOrInitRelicData(player)
        local stacks = rData.reckoningStacks or 0
        if stacks > 0 then
            player.Damage = (isFinite(player.Damage) and player.Damage or 3.5) + stacks * DMG_PER_RECKONING
        end
    end
end

local function onPostPeffectUpdate(_, player)
    if not hasChains(player) then
        return
    end
    local sk = getSlotKey(player)
    local now = getFrameCount()

    -- Deferred Chain Parry brief grace cooldown (applied outside collision callbacks)
    if pendingParryIframes[sk] == true then
        pendingParryIframes[sk] = nil
        if type(player.SetMinDamageCooldown) == "function" then
            pcall(player.SetMinDamageCooldown, player, PARRY_DEFERRED_IFRAMES)
        end
    end

    -- Sync chained speed boost strictly on state transitions
    local chainedNow = isAnyDarkEsauChained(now)
    syncChainedSpeed(player, sk, chainedNow)

    -- Collect / pull Soul Shards
    local rData = getOrInitRelicData(player)
    if player.Position ~= nil and #roomShards > 0 then
        for i = #roomShards, 1, -1 do
            local sh = roomShards[i]
            local dist = sh.pos:Distance(player.Position)
            if dist <= SHARD_COLLECT_RADIUS then
                table.remove(roomShards, i)
                refundAnimaSolaCooldown(player)
                if rData.reckoningStacks < MAX_RECKONING_STACKS then
                    rData.reckoningStacks = rData.reckoningStacks + 1
                end
                if SoundEffect ~= nil and SoundEffect.SOUND_SOUL_PICKUP ~= nil then
                    getUtils().PlaySound(SoundEffect.SOUND_SOUL_PICKUP, 0.7, 1.2)
                elseif SoundEffect ~= nil and SoundEffect.SOUND_HEARTIN ~= nil then
                    getUtils().PlaySound(SoundEffect.SOUND_HEARTIN, 0.65, 1.35)
                end
            elseif dist <= SHARD_MAGNET_RADIUS and dist > 1.0 then
                local dir = (player.Position - sh.pos):Normalized()
                sh.pos = sh.pos + dir * math.min(SHARD_MAGNET_SPEED, dist)
            end
        end
    end

    -- Sync Reckoning damage stacks (handles pickup, Continue, and Hourglass rollback)
    syncDamageStacks(player, sk, rData.reckoningStacks or 0)
end

local function getShardSprite()
    if shardSprite ~= nil then
        return shardSprite
    end
    if Sprite == nil then
        return nil
    end
    local ok, spr = pcall(function()
        local s = Sprite()
        s:Load("gfx/effects/apex_q5_aura.anm2", true)
        s:Play("Idle", true)
        s.Scale = Vector(0.28, 0.28)
        if Color ~= nil then
            s.Color = Color(1.0, 0.35, 0.2, 0.92, 0.25, 0.05, 0.05)
        end
        return s
    end)
    if ok then
        shardSprite = spr
    end
    return shardSprite
end

local function onPostRender()
    if #roomShards == 0 then
        return
    end
    local game = getGame()
    if not game or type(game.GetRoom) ~= "function" then
        return
    end
    local room = game:GetRoom()
    local utils = getUtils()
    if utils.IsWaterReflectPass(room) then
        return
    end
    local spr = getShardSprite()
    if spr == nil then
        return
    end
    if type(spr.SetFrame) == "function" then
        spr:SetFrame("Idle", getFrameCount() % 12)
    end
    for i = 1, #roomShards do
        local screenPos = utils.GetScreenRenderPos(room, roomShards[i].pos, nil)
        if screenPos ~= nil then
            spr:Render(screenPos)
        end
    end
end

local function onPostNewRoom()
    resetRoomState()
end

local function clearParryUsedForAllHolders()
    local game = getGame()
    if not game or type(game.GetNumPlayers) ~= "function" or type(game.GetPlayer) ~= "function" then
        return
    end
    local count = game:GetNumPlayers()
    for i = 0, count - 1 do
        local p = game:GetPlayer(i)
        if hasChains(p) then
            getOrInitRelicData(p).parryUsedFloor = ""
        end
    end
end

local function onPostNewLevel()
    resetRoomState()
    parryGraceUntilByPair = {}
    -- Guard against Continue startup order (MC_POST_NEW_LEVEL fires BEFORE SaveManager loads on MC_POST_GAME_STARTED).
    if gameStarted then
        clearParryUsedForAllHolders()
    end
end

local function onUseRKey()
    clearParryUsedForAllHolders()
    return nil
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
    if CollectibleType ~= nil and CollectibleType.COLLECTIBLE_ANIMA_SOLA ~= nil then
        mod:RemoveCallback(ModCallbacks.MC_USE_ITEM, onUseAnimaSola)
    end
    if CollectibleType ~= nil and CollectibleType.COLLECTIBLE_R_KEY ~= nil then
        mod:RemoveCallback(ModCallbacks.MC_USE_ITEM, onUseRKey)
    end
    mod:RemoveCallback(ModCallbacks.MC_NPC_UPDATE, onNpcUpdateDarkEsau)
    mod:RemoveCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, onEntityTakeDmg)
    mod:RemoveCallback(ModCallbacks.MC_PRE_PLAYER_COLLISION, onPrePlayerCollision)
    mod:RemoveCallback(ModCallbacks.MC_PRE_NPC_COLLISION, onPreNpcCollision)
    mod:RemoveCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
    mod:RemoveCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    mod:RemoveCallback(ModCallbacks.MC_POST_RENDER, onPostRender)
    mod:RemoveCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    mod:RemoveCallback(ModCallbacks.MC_POST_NEW_LEVEL, onPostNewLevel)
    mod:RemoveCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    mod:RemoveCallback(ModCallbacks.MC_PRE_GAME_EXIT, onPreGameExit)
end

function ChainsOfReckoning.Init(mod, ctx)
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
    shardSprite = nil
    resetRuntimeState()

    if not modRef or type(modRef.AddCallback) ~= "function" then
        return
    end

    if CollectibleType ~= nil and CollectibleType.COLLECTIBLE_ANIMA_SOLA ~= nil then
        modRef:AddCallback(ModCallbacks.MC_USE_ITEM, onUseAnimaSola, CollectibleType.COLLECTIBLE_ANIMA_SOLA)
    end
    if CollectibleType ~= nil and CollectibleType.COLLECTIBLE_R_KEY ~= nil then
        modRef:AddCallback(ModCallbacks.MC_USE_ITEM, onUseRKey, CollectibleType.COLLECTIBLE_R_KEY)
    end
    modRef:AddCallback(ModCallbacks.MC_NPC_UPDATE, onNpcUpdateDarkEsau, getDarkEsauType())
    modRef:AddCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, onEntityTakeDmg)
    modRef:AddCallback(ModCallbacks.MC_PRE_PLAYER_COLLISION, onPrePlayerCollision)
    modRef:AddCallback(ModCallbacks.MC_PRE_NPC_COLLISION, onPreNpcCollision, getDarkEsauType())
    modRef:AddCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
    modRef:AddCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    modRef:AddCallback(ModCallbacks.MC_POST_RENDER, onPostRender)
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_LEVEL, onPostNewLevel)
    modRef:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    modRef:AddCallback(ModCallbacks.MC_PRE_GAME_EXIT, onPreGameExit)
end

return ChainsOfReckoning
