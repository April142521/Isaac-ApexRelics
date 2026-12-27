-- #28 Tainted Lost Q5 Relic: Shattered Sanctity (破碎圣光)
-- Clearing a combat room without taking damage or shattering Holy Card shield
-- stacks Sanctity (+1 normal combat room, +3 Boss room) for high damage
-- multiplier and subtle TPS fire-rate scaling, and increments a consecutive
-- no-hit room streak. Every 5 consecutive no-hit rooms spawns Card.CARD_HOLY
-- on the floor at the player's position without overwriting any held card.
-- Shattering the Holy Card shield resets the streak, marks the current room hit,
-- halves Sanctity stacks, deletes all enemy projectiles, deals scaling true
-- damage (DAMAGE_IGNORE_ARMOR) to all active vulnerable enemies under a
-- re-entrancy guard, and grants 90 frames (3 seconds) of invincibility.

local ShatteredSanctity = {
    Key = "t_lost",
}

local NORMAL_STACK_GAIN = 1
local BOSS_STACK_GAIN = 3
local NO_HIT_STREAK_FOR_HOLY_CARD = 5
local SHATTER_IFRAMES = 90

local DAMAGE_MULT_PER_STACK = 0.08
local TPS_PER_STACK = 0.15
local MIN_MAX_FIRE_DELAY = -0.75

local BASE_NOVA_DAMAGE = 60.0
local PER_STACK_NOVA_DAMAGE = 40.0

local modRef = nil
local CompatRef = nil
local RegistryRef = nil
local SaveManagerRef = nil

local runtimeByPlayer = {}
local isExecutingNova = false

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

local function isFinite(num)
    return type(num) == "number" and num == num and num ~= math.huge and num ~= -math.huge
end

local function sanitizeNonNegInt(num)
    if not isFinite(num) or num <= 0 then
        return 0
    end
    return math.floor(num)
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
        pcall(sfx.Play, sfx, soundId, volume or 0.8, 0, false, pitch or 1.0)
    end
end

local function getRelicItemId()
    if RegistryRef == nil then
        return -1
    end
    local def = RegistryRef.GetByKey(ShatteredSanctity.Key)
    if def and type(def.itemId) == "number" and def.itemId > 0 then
        return def.itemId
    end
    return -1
end

local function hasRelic(player)
    if not player or isPuppetPlayer(player) or type(player.HasCollectible) ~= "function" then
        return false
    end
    local itemId = getRelicItemId()
    if itemId <= 0 then
        return false
    end
    local ok, has = pcall(player.HasCollectible, player, itemId)
    return ok and has == true
end

local function findRelicHolders()
    local game = getGame()
    if not game or type(game.GetNumPlayers) ~= "function" or type(game.GetPlayer) ~= "function" then
        return {}
    end
    local holders = {}
    local numPlayers = game:GetNumPlayers()
    for i = 0, numPlayers - 1 do
        local p = game:GetPlayer(i)
        if p and hasRelic(p) and isPlayerAlive(p) then
            holders[#holders + 1] = p
        end
    end
    return holders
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

local function ensureRelicData(player)
    local data = SaveManagerRef.GetRelicData(player, ShatteredSanctity.Key)
    data.sanctityStacks = sanitizeNonNegInt(data.sanctityStacks)
    data.noHitStreak = sanitizeNonNegInt(data.noHitStreak)
    return data
end

local function ensureRuntimeState(player)
    local pKey = getEntityKey(player)
    if not pKey then
        return nil
    end
    local rt = runtimeByPlayer[pKey]
    if rt == nil then
        rt = {
            tookHitOrShatter = false,
            lastShatterFrame = -1,
            lastMantleCount = getMantleCount(player),
            mantleInitialized = false,
        }
        runtimeByPlayer[pKey] = rt
    end
    return rt
end

local function resetRuntimeState()
    runtimeByPlayer = {}
    isExecutingNova = false
end

local function isFakeDamage(flags)
    local fakeFlag = (DamageFlag ~= nil and type(DamageFlag.DAMAGE_FAKE) == "number") and DamageFlag.DAMAGE_FAKE or 0
    return fakeFlag ~= 0 and type(flags) == "number" and (flags & fakeFlag) ~= 0
end

local function isBlockedByInvincibility(player, flags)
    if not player or type(player.HasInvincibility) ~= "function" then
        return false
    end
    local okInv, inv = pcall(player.HasInvincibility, player)
    if not okInv or inv ~= true then
        return false
    end
    local invFlag = (DamageFlag ~= nil and type(DamageFlag.DAMAGE_INVINCIBLE) == "number")
        and DamageFlag.DAMAGE_INVINCIBLE
        or 0
    if invFlag ~= 0 and type(flags) == "number" and (flags & invFlag) ~= 0 then
        return false
    end
    return true
end

local function isFriendlyEntity(entity)
    if EntityFlag ~= nil and EntityFlag.FLAG_FRIENDLY ~= nil and type(entity.HasEntityFlags) == "function" then
        local ok, friendly = pcall(entity.HasEntityFlags, entity, EntityFlag.FLAG_FRIENDLY)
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
    if not okNpc or not npc or isFriendlyEntity(npc) then
        return nil
    end
    if type(npc.IsActiveEnemy) == "function" then
        local okActive, active = pcall(npc.IsActiveEnemy, npc, false)
        if okActive and active ~= true then
            return nil
        end
    end
    if type(npc.IsVulnerableEnemy) == "function" then
        local okVuln, vuln = pcall(npc.IsVulnerableEnemy, npc)
        if okVuln and vuln ~= true then
            return nil
        end
    end
    return npc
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

local function removeProjectile(proj)
    if isFriendlyEntity(proj) then
        return false
    end
    if type(proj.Die) == "function" then
        pcall(proj.Die, proj)
        return true
    elseif type(proj.Remove) == "function" then
        pcall(proj.Remove, proj)
        return true
    end
    return false
end

local function refreshStatCaches(player)
    if not player or CacheFlag == nil or type(player.AddCacheFlags) ~= "function" then
        return
    end
    local flags = CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_FIREDELAY
    player:AddCacheFlags(flags)
    if type(player.EvaluateItems) == "function" then
        player:EvaluateItems()
    end
end

local function spawnFloorHolyCard(player)
    if Isaac == nil or type(Isaac.Spawn) ~= "function" then
        return nil
    end
    if EntityType == nil or PickupVariant == nil or Card == nil then
        return nil
    end
    if EntityType.ENTITY_PICKUP == nil or PickupVariant.PICKUP_TAROTCARD == nil or Card.CARD_HOLY == nil then
        return nil
    end

    local pos = player.Position or Vector(320, 280)
    local game = getGame()
    local room = (game and type(game.GetRoom) == "function") and game:GetRoom() or nil
    if room and type(room.FindFreePickupSpawnPosition) == "function" then
        local okPos, freePos = pcall(room.FindFreePickupSpawnPosition, room, pos, 0, true)
        if okPos and freePos ~= nil then
            pos = freePos
        end
    end

    -- Spawn directly on the floor; never touch the player's held card/pill slot.
    local okSpawn, pickup = pcall(
        Isaac.Spawn,
        EntityType.ENTITY_PICKUP,
        PickupVariant.PICKUP_TAROTCARD,
        Card.CARD_HOLY,
        pos,
        Vector(0, 0),
        player
    )
    if okSpawn then
        return pickup
    end
    return nil
end

local function OnRoomClear(player, roomType)
    if not player or isPuppetPlayer(player) or not hasRelic(player) or SaveManagerRef == nil then
        return { stacked = false, reason = "invalid_player", gained = 0, droppedHolyCard = false }
    end

    local rt = ensureRuntimeState(player)
    if rt and rt.tookHitOrShatter then
        local data = ensureRelicData(player)
        return {
            stacked = false,
            reason = "damaged",
            gained = 0,
            sanctityStacks = data.sanctityStacks,
            noHitStreak = data.noHitStreak,
            droppedHolyCard = false,
        }
    end

    local resolvedRoomType = roomType
    if type(resolvedRoomType) ~= "number" then
        local game = getGame()
        local room = (game and type(game.GetRoom) == "function") and game:GetRoom() or nil
        if room and type(room.GetType) == "function" then
            resolvedRoomType = room:GetType()
        end
    end

    local isBoss = (RoomType ~= nil and RoomType.ROOM_BOSS ~= nil and resolvedRoomType == RoomType.ROOM_BOSS)
    local gain = isBoss and BOSS_STACK_GAIN or NORMAL_STACK_GAIN

    local data = ensureRelicData(player)
    data.sanctityStacks = data.sanctityStacks + gain
    data.noHitStreak = data.noHitStreak + 1

    local droppedHolyCard = false
    local spawnedCard = nil
    if data.noHitStreak >= NO_HIT_STREAK_FOR_HOLY_CARD then
        data.noHitStreak = 0
        spawnedCard = spawnFloorHolyCard(player)
        droppedHolyCard = true
    end

    refreshStatCaches(player)

    return {
        stacked = true,
        gained = gain,
        sanctityStacks = data.sanctityStacks,
        noHitStreak = data.noHitStreak,
        droppedHolyCard = droppedHolyCard,
        spawnedCard = spawnedCard,
    }
end

local function OnHolyShieldShatter(player)
    if isExecutingNova then
        return { triggered = false, reason = "reentrant" }
    end
    if not player or isPuppetPlayer(player) or not hasRelic(player) or SaveManagerRef == nil then
        return { triggered = false, reason = "invalid_player" }
    end

    isExecutingNova = true
    local ok, result = pcall(function()
        local rt = ensureRuntimeState(player)
        if rt then
            rt.tookHitOrShatter = true
            rt.lastShatterFrame = getFrameCount()
            rt.lastMantleCount = 0
            rt.mantleInitialized = true
        end

        local data = ensureRelicData(player)
        local previousStacks = data.sanctityStacks
        local remainingStacks = math.floor(previousStacks / 2)
        local consumedStacks = previousStacks - remainingStacks

        data.sanctityStacks = remainingStacks
        data.noHitStreak = 0

        local novaDamage = BASE_NOVA_DAMAGE + consumedStacks * PER_STACK_NOVA_DAMAGE
        local ignoreArmorFlag = (DamageFlag ~= nil and type(DamageFlag.DAMAGE_IGNORE_ARMOR) == "number")
            and DamageFlag.DAMAGE_IGNORE_ARMOR
            or 0
        local sourceRef = makeEntityRef(player)

        local entities = snapshotRoomEntities()
        local projectilesRemoved = 0
        local enemiesDamaged = 0

        for _, ent in ipairs(entities) do
            if isEntityAlive(ent) then
                if EntityType ~= nil and ent.Type == EntityType.ENTITY_PROJECTILE then
                    if removeProjectile(ent) then
                        projectilesRemoved = projectilesRemoved + 1
                    end
                else
                    local npc = isVulnerableActiveEnemy(ent)
                    if npc and type(npc.TakeDamage) == "function" then
                        local okDmg = pcall(npc.TakeDamage, npc, novaDamage, ignoreArmorFlag, sourceRef, 0)
                        if okDmg then
                            enemiesDamaged = enemiesDamaged + 1
                        end
                    end
                end
            end
        end

        if type(player.SetMinDamageCooldown) == "function" then
            pcall(player.SetMinDamageCooldown, player, SHATTER_IFRAMES)
        end

        refreshStatCaches(player)

        if SoundEffect ~= nil and SoundEffect.SOUND_SUPERHOLY ~= nil then
            playSfx(SoundEffect.SOUND_SUPERHOLY, 0.9, 0.95)
        end

        return {
            triggered = true,
            previousStacks = previousStacks,
            remainingStacks = remainingStacks,
            consumedStacks = consumedStacks,
            novaDamage = novaDamage,
            projectilesRemoved = projectilesRemoved,
            enemiesDamaged = enemiesDamaged,
            invincibilityFrames = SHATTER_IFRAMES,
        }
    end)
    isExecutingNova = false

    if not ok then
        return { triggered = false, reason = "error", error = tostring(result) }
    end
    return result
end

local function triggerShatterOncePerFrame(player)
    local rt = ensureRuntimeState(player)
    if not rt then
        return nil
    end
    local frame = getFrameCount()
    if rt.lastShatterFrame == frame then
        return nil
    end
    return OnHolyShieldShatter(player)
end

local function onPrePlayerTakeDmg(_, player, amount, flags)
    if isExecutingNova or not player or not hasRelic(player) then
        return nil
    end
    if not isFinite(amount) or amount <= 0 or isFakeDamage(flags) then
        return nil
    end
    if isBlockedByInvincibility(player, flags) then
        return nil
    end
    local rt = ensureRuntimeState(player)
    if rt then
        rt.tookHitOrShatter = true
    end
    if getMantleCount(player) == 1 then
        triggerShatterOncePerFrame(player)
    end
    return nil
end

local function onEntityTakeDmg(_, entity, amount, flags)
    if isExecutingNova or not entity then
        return nil
    end
    if not isFinite(amount) or amount <= 0 or isFakeDamage(flags) then
        return nil
    end
    local player = (type(entity.ToPlayer) == "function") and entity:ToPlayer() or nil
    if not player or not hasRelic(player) then
        return nil
    end
    if isBlockedByInvincibility(player, flags) then
        return nil
    end
    local rt = ensureRuntimeState(player)
    if rt then
        rt.tookHitOrShatter = true
    end
    local currentMantle = getMantleCount(player)
    if (rt and rt.mantleInitialized and rt.lastMantleCount > 0 and currentMantle == 0)
        or currentMantle == 1 then
        triggerShatterOncePerFrame(player)
    end
    return nil
end

local function onPostPeffectUpdate(_, player)
    if isExecutingNova or not player or not isPlayerAlive(player) or not hasRelic(player) then
        return
    end
    local rt = ensureRuntimeState(player)
    if not rt then
        return
    end
    local currentMantle = getMantleCount(player)
    if not rt.mantleInitialized then
        rt.lastMantleCount = currentMantle
        rt.mantleInitialized = true
        return
    end
    if rt.lastMantleCount > 0 and currentMantle == 0 then
        triggerShatterOncePerFrame(player)
        return
    end
    rt.lastMantleCount = currentMantle
end

local function onPreSpawnCleanAward()
    local game = getGame()
    local room = (game and type(game.GetRoom) == "function") and game:GetRoom() or nil
    local roomType = (room and type(room.GetType) == "function") and room:GetType() or nil
    for _, holder in ipairs(findRelicHolders()) do
        OnRoomClear(holder, roomType)
    end
    return nil
end

local function onEvaluateCache(_, player, cacheFlag)
    if not hasRelic(player) or SaveManagerRef == nil or CacheFlag == nil then
        return
    end
    local data = ensureRelicData(player)
    local stacks = data.sanctityStacks
    if stacks <= 0 then
        return
    end

    if cacheFlag == CacheFlag.CACHE_DAMAGE then
        local incoming = isFinite(player.Damage) and player.Damage or 0
        if incoming > 0 then
            player.Damage = incoming * (1.0 + stacks * DAMAGE_MULT_PER_STACK)
        end
    elseif cacheFlag == CacheFlag.CACHE_FIREDELAY then
        local incomingDelay = isFinite(player.MaxFireDelay) and player.MaxFireDelay or 10
        local currentTps = 30.0 / math.max(0.01, incomingDelay + 1.0)
        local targetTps = currentTps + stacks * TPS_PER_STACK
        local candidateDelay = math.max(MIN_MAX_FIRE_DELAY, (30.0 / targetTps) - 1.0)
        player.MaxFireDelay = math.min(incomingDelay, candidateDelay)
    end
end

local function onPostNewRoom()
    runtimeByPlayer = {}
    isExecutingNova = false
    for _, holder in ipairs(findRelicHolders()) do
        local rt = ensureRuntimeState(holder)
        if rt then
            rt.tookHitOrShatter = false
            rt.lastShatterFrame = -1
            rt.lastMantleCount = getMantleCount(holder)
            rt.mantleInitialized = true
        end
    end
end

local function onPostPlayerNewRoomTempEffects(_, player)
    if not player or not hasRelic(player) then
        return
    end
    local rt = ensureRuntimeState(player)
    if rt then
        rt.lastMantleCount = getMantleCount(player)
        rt.mantleInitialized = true
    end
end

local function onPostGameStarted()
    resetRuntimeState()
end

local function unregisterCallbacks(mod)
    if not mod or type(mod.RemoveCallback) ~= "function" then
        return
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    mod:RemoveCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    if CompatRef == nil or CompatRef.HasCallback("MC_POST_PLAYER_NEW_ROOM_TEMP_EFFECTS") then
        mod:RemoveCallback(ModCallbacks.MC_POST_PLAYER_NEW_ROOM_TEMP_EFFECTS, onPostPlayerNewRoomTempEffects)
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    if CompatRef == nil or CompatRef.HasCallback("MC_PRE_PLAYER_TAKE_DMG") then
        mod:RemoveCallback(ModCallbacks.MC_PRE_PLAYER_TAKE_DMG, onPrePlayerTakeDmg)
    end
    mod:RemoveCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, onEntityTakeDmg)
    mod:RemoveCallback(ModCallbacks.MC_PRE_SPAWN_CLEAN_AWARD, onPreSpawnCleanAward)
    mod:RemoveCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
end

function ShatteredSanctity.Init(mod, ctx)
    if modRef ~= nil then
        unregisterCallbacks(modRef)
    end

    modRef = mod
    CompatRef = ctx and ctx.Compat or nil
    RegistryRef = ctx and ctx.Registry or nil
    SaveManagerRef = ctx and ctx.SaveManager or nil

    resetRuntimeState()

    if not modRef or type(modRef.AddCallback) ~= "function" then
        return
    end

    modRef:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    if CompatRef == nil or CompatRef.HasCallback("MC_POST_PLAYER_NEW_ROOM_TEMP_EFFECTS") then
        modRef:AddCallback(ModCallbacks.MC_POST_PLAYER_NEW_ROOM_TEMP_EFFECTS, onPostPlayerNewRoomTempEffects)
    end
    modRef:AddCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    if CompatRef == nil or CompatRef.HasCallback("MC_PRE_PLAYER_TAKE_DMG") then
        modRef:AddCallback(ModCallbacks.MC_PRE_PLAYER_TAKE_DMG, onPrePlayerTakeDmg)
    end
    modRef:AddCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, onEntityTakeDmg, EntityType.ENTITY_PLAYER)
    modRef:AddCallback(ModCallbacks.MC_PRE_SPAWN_CLEAN_AWARD, onPreSpawnCleanAward)
    modRef:AddCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
end

ShatteredSanctity._Internal = {
    OnRoomClear = OnRoomClear,
    OnHolyShieldShatter = OnHolyShieldShatter,
}

return ShatteredSanctity
