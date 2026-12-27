-- #2 Magdalene Q5 Relic: Chalice of Overflow (圣血溢杯)
-- Allows picking up ground and shop red hearts at full HP, converts all excess
-- red-heart healing into persistent Sacred Blood stacks (2 half-hearts = +1 stack),
-- scales damage and tear size via a smooth uncapped diminishing curve, emits
-- periodic projectile-clearing Crimson Rings in uncleared combat rooms, and
-- detonates a full-room Crimson Burst on healing active/card use.

local ChaliceOfOverflow = {
    Key = "magdalene",
}

local RING_INTERVAL_FRAMES = 90
local DAMAGE_PER_SOFT_STACK = 1.0
local TEAR_SCALE_PER_SOFT_STACK = 0.12
local MAX_TEAR_SCALE = 3.5

local BASE_RING_RADIUS = 85.0
local RING_RADIUS_PER_SOFT_STACK = 18.0
local MAX_RING_RADIUS = 240.0
local BASE_RING_DAMAGE = 6.0
local RING_DAMAGE_PER_SOFT_STACK = 6.0

local BASE_BURST_DAMAGE = 15.0
local BURST_DAMAGE_PER_SOFT_STACK = 12.0

local VAMPIRE_KILLS_PER_HEAL = 13

local modRef = nil
local RegistryRef = nil
local SaveManagerRef = nil
local CompatRef = nil

local redHeartValues = {}
local blendedHeartSubType = nil
local healingActiveItems = {}
local healingCards = {}
local charmVampireId = nil

local pendingItemHeals = {}
local pendingCardHeals = {}
local ringTickByPlayer = {}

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

local function softCurve(stacks)
    local s = sanitizeNonNegInt(stacks)
    if s <= 0 then
        return 0
    end
    return math.sqrt(s)
end

local function computeDamageBonus(stacks)
    return DAMAGE_PER_SOFT_STACK * softCurve(stacks)
end

local function computeTearScaleBonus(stacks)
    return TEAR_SCALE_PER_SOFT_STACK * softCurve(stacks)
end

local function computeRingRadius(stacks)
    return math.min(MAX_RING_RADIUS, BASE_RING_RADIUS + RING_RADIUS_PER_SOFT_STACK * softCurve(stacks))
end

local function computeRingDamage(stacks)
    return BASE_RING_DAMAGE + RING_DAMAGE_PER_SOFT_STACK * softCurve(stacks)
end

local function computeBurstDamage(stacks)
    return BASE_BURST_DAMAGE + BURST_DAMAGE_PER_SOFT_STACK * softCurve(stacks)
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
        pcall(sfx.Play, sfx, soundId, volume or 0.75, 0, false, pitch or 1.0)
    end
end

local function getChaliceItemId()
    if RegistryRef == nil then
        return -1
    end
    local def = RegistryRef.GetByKey(ChaliceOfOverflow.Key)
    if def and type(def.itemId) == "number" and def.itemId > 0 then
        return def.itemId
    end
    return -1
end

local function hasChalice(player)
    if not player or isPuppetPlayer(player) or type(player.HasCollectible) ~= "function" then
        return false
    end
    local itemId = getChaliceItemId()
    if itemId <= 0 then
        return false
    end
    local ok, has = pcall(player.HasCollectible, player, itemId)
    return ok and has == true
end

local function findChaliceHolders()
    local game = getGame()
    if not game or type(game.GetNumPlayers) ~= "function" or type(game.GetPlayer) ~= "function" then
        return {}
    end
    local holders = {}
    local numPlayers = game:GetNumPlayers()
    for i = 0, numPlayers - 1 do
        local p = game:GetPlayer(i)
        if p and hasChalice(p) and isPlayerAlive(p) then
            holders[#holders + 1] = p
        end
    end
    return holders
end

local function ensureRelicData(player)
    local data = SaveManagerRef.GetRelicData(player, ChaliceOfOverflow.Key)
    data.overflowHalfHearts = sanitizeNonNegInt(data.overflowHalfHearts)
    data.overflowStacks = sanitizeNonNegInt(data.overflowStacks)
    data.vampireKills = sanitizeNonNegInt(data.vampireKills)
    return data
end

local function refreshLookupTables()
    redHeartValues = {}
    blendedHeartSubType = nil
    healingActiveItems = {}
    healingCards = {}
    charmVampireId = nil

    if HeartSubType ~= nil then
        if HeartSubType.HEART_FULL ~= nil then
            redHeartValues[HeartSubType.HEART_FULL] = 2
        end
        if HeartSubType.HEART_HALF ~= nil then
            redHeartValues[HeartSubType.HEART_HALF] = 1
        end
        if HeartSubType.HEART_DOUBLEPACK ~= nil then
            redHeartValues[HeartSubType.HEART_DOUBLEPACK] = 4
        end
        if HeartSubType.HEART_SCARED ~= nil then
            redHeartValues[HeartSubType.HEART_SCARED] = 2
        end
        if HeartSubType.HEART_BLENDED ~= nil then
            blendedHeartSubType = HeartSubType.HEART_BLENDED
        end
    end

    if CollectibleType ~= nil then
        if CollectibleType.COLLECTIBLE_YUM_HEART ~= nil then
            healingActiveItems[CollectibleType.COLLECTIBLE_YUM_HEART] = function()
                return 2
            end
        end
        -- Note: COLLECTIBLE_THE_JAR (0-charge active) spawns heart pickups rather than directly healing;
        -- those dropped hearts convert via MC_PRE_PICKUP_COLLISION so we intentionally do not synthesize
        -- an unconditional nominal heal on empty Jar uses.
        if CollectibleType.COLLECTIBLE_CHARM_VAMPIRE ~= nil then
            charmVampireId = CollectibleType.COLLECTIBLE_CHARM_VAMPIRE
        end
    end

    if Card ~= nil then
        if Card.CARD_SUN ~= nil then
            healingCards[Card.CARD_SUN] = function(_preHearts, maxHearts)
                return maxHearts
            end
        end
    end
end

local function resetRuntimeState()
    pendingItemHeals = {}
    pendingCardHeals = {}
    ringTickByPlayer = {}
end

local function getPickupData(pickup)
    if not pickup or type(pickup.GetData) ~= "function" then
        return nil
    end
    local ok, data = pcall(function()
        return pickup:GetData()
    end)
    if ok and type(data) == "table" then
        return data
    end
    return nil
end

local function getEntityPosition(entity)
    if entity == nil then
        return nil
    end
    local ok, pos = pcall(function()
        return entity.Position
    end)
    if ok and pos ~= nil and type(pos.Distance) == "function" then
        return pos
    end
    return nil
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
    if not okNpc or not npc then
        return nil
    end
    if isFriendlyNpc(npc) then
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

local function damageNpc(npc, amount, sourceRef)
    if type(npc.TakeDamage) ~= "function" or not isFinite(amount) or amount <= 0 then
        return false
    end
    local ok = pcall(npc.TakeDamage, npc, amount, 0, sourceRef, 0)
    return ok == true
end

local function isFriendlyProjectile(ent)
    if not ent then
        return false
    end
    if EntityFlag ~= nil and EntityFlag.FLAG_FRIENDLY ~= nil and type(ent.HasEntityFlags) == "function" then
        local ok, friendly = pcall(ent.HasEntityFlags, ent, EntityFlag.FLAG_FRIENDLY)
        if ok and friendly == true then
            return true
        end
    end
    local proj = (type(ent.ToProjectile) == "function") and ent:ToProjectile() or ent
    if proj and ProjectileFlags ~= nil and ProjectileFlags.CANT_HIT_PLAYER ~= nil then
        if type(proj.HasProjectileFlags) == "function" then
            local ok, cantHit = pcall(proj.HasProjectileFlags, proj, ProjectileFlags.CANT_HIT_PLAYER)
            if ok and cantHit == true then
                return true
            end
        elseif type(proj.ProjectileFlags) == "number" then
            if (proj.ProjectileFlags & ProjectileFlags.CANT_HIT_PLAYER) ~= 0 then
                return true
            end
        end
    end
    return false
end

local function removeProjectile(proj)
    if type(proj.Remove) == "function" then
        pcall(proj.Remove, proj)
        return true
    end
    return false
end

local function refreshDamageCache(player)
    if CacheFlag ~= nil and CacheFlag.CACHE_DAMAGE ~= nil and type(player.AddCacheFlags) == "function" then
        player:AddCacheFlags(CacheFlag.CACHE_DAMAGE)
        if type(player.EvaluateItems) == "function" then
            player:EvaluateItems()
        end
    end
end

local function AddOverflowHalfHearts(player, amount)
    if player == nil or SaveManagerRef == nil then
        return { added = 0, gainedStacks = 0, overflowHalfHearts = 0, overflowStacks = 0 }
    end
    local data = ensureRelicData(player)
    local delta = sanitizeNonNegInt(amount)
    if delta <= 0 then
        return {
            added = 0,
            gainedStacks = 0,
            overflowHalfHearts = data.overflowHalfHearts,
            overflowStacks = data.overflowStacks,
        }
    end

    local totalHalf = data.overflowHalfHearts + delta
    local gainedStacks = math.floor(totalHalf / 2)
    data.overflowHalfHearts = totalHalf % 2
    if gainedStacks > 0 then
        data.overflowStacks = data.overflowStacks + gainedStacks
        refreshDamageCache(player)
    end

    return {
        added = delta,
        gainedStacks = gainedStacks,
        overflowHalfHearts = data.overflowHalfHearts,
        overflowStacks = data.overflowStacks,
    }
end

local function TriggerCrimsonRing(player)
    if player == nil or SaveManagerRef == nil then
        return { triggered = false, radius = 0, damage = 0, enemiesHit = 0, projectilesRemoved = 0 }
    end
    local data = ensureRelicData(player)
    local stacks = data.overflowStacks
    if stacks < 1 then
        return { triggered = false, radius = 0, damage = 0, enemiesHit = 0, projectilesRemoved = 0 }
    end
    local playerPos = getEntityPosition(player)
    if not playerPos then
        return { triggered = false, radius = 0, damage = 0, enemiesHit = 0, projectilesRemoved = 0 }
    end

    local radius = computeRingRadius(stacks)
    local damage = computeRingDamage(stacks)
    local entities = snapshotRoomEntities()
    local enemies = {}
    local projectiles = {}

    for _, ent in ipairs(entities) do
        if isEntityAlive(ent) then
            local pos = getEntityPosition(ent)
            if pos and pos:Distance(playerPos) <= radius then
                if EntityType ~= nil and ent.Type == EntityType.ENTITY_PROJECTILE then
                    if not isFriendlyProjectile(ent) then
                        projectiles[#projectiles + 1] = ent
                    end
                else
                    local npc = isVulnerableActiveEnemy(ent)
                    if npc then
                        enemies[#enemies + 1] = npc
                    end
                end
            end
        end
    end

    local sourceRef = makeEntityRef(player)
    local enemiesHit = 0
    for _, npc in ipairs(enemies) do
        if isEntityAlive(npc) and damageNpc(npc, damage, sourceRef) then
            enemiesHit = enemiesHit + 1
        end
    end

    local projectilesRemoved = 0
    for _, proj in ipairs(projectiles) do
        if isEntityAlive(proj) and removeProjectile(proj) then
            projectilesRemoved = projectilesRemoved + 1
        end
    end

    if SoundEffect ~= nil and SoundEffect.SOUND_HOLY ~= nil then
        playSfx(SoundEffect.SOUND_HOLY, 0.55, 1.15)
    end

    return {
        triggered = true,
        radius = radius,
        damage = damage,
        enemiesHit = enemiesHit,
        projectilesRemoved = projectilesRemoved,
    }
end

local function triggerCrimsonBurst(player)
    if player == nil or SaveManagerRef == nil then
        return { triggered = false, damage = 0, enemiesHit = 0 }
    end
    local data = ensureRelicData(player)
    local damage = computeBurstDamage(data.overflowStacks)
    local entities = snapshotRoomEntities()
    local enemies = {}

    for _, ent in ipairs(entities) do
        local npc = isVulnerableActiveEnemy(ent)
        if npc then
            enemies[#enemies + 1] = npc
        end
    end

    local sourceRef = makeEntityRef(player)
    local enemiesHit = 0
    for _, npc in ipairs(enemies) do
        if isEntityAlive(npc) and damageNpc(npc, damage, sourceRef) then
            enemiesHit = enemiesHit + 1
        end
    end

    if SoundEffect ~= nil and SoundEffect.SOUND_BLOOD_LASER ~= nil then
        playSfx(SoundEffect.SOUND_BLOOD_LASER, 0.7, 0.95)
    end

    return {
        triggered = true,
        damage = damage,
        enemiesHit = enemiesHit,
    }
end

local function resolveRedHeartAmount(player, subType)
    local amount = redHeartValues[subType]
    if amount ~= nil then
        return amount
    end
    if blendedHeartSubType ~= nil and subType == blendedHeartSubType then
        if type(player.CanPickSoulHearts) == "function" then
            local ok, canPickSoul = pcall(player.CanPickSoulHearts, player)
            if ok and canPickSoul == false then
                return 2
            end
        end
    end
    return nil
end

local function readHeartsPair(player)
    if not player or type(player.GetHearts) ~= "function" then
        return 0, 0
    end
    local okH, hearts = pcall(player.GetHearts, player)
    if not okH then
        return 0, 0
    end
    local effMax = 0
    if type(player.GetEffectiveMaxHearts) == "function" then
        local okE, val = pcall(player.GetEffectiveMaxHearts, player)
        if okE then
            effMax = sanitizeNonNegInt(val)
        end
    else
        local maxHearts = 0
        local boneHearts = 0
        if type(player.GetMaxHearts) == "function" then
            local okM, m = pcall(player.GetMaxHearts, player)
            if okM then
                maxHearts = sanitizeNonNegInt(m)
            end
        end
        if type(player.GetBoneHearts) == "function" then
            local okB, b = pcall(player.GetBoneHearts, player)
            if okB then
                boneHearts = sanitizeNonNegInt(b)
            end
        end
        effMax = maxHearts + boneHearts * 2
    end
    return sanitizeNonNegInt(hearts), effMax
end

local function isRedHealthFull(player)
    local hearts, effectiveMaxHearts = readHeartsPair(player)
    return effectiveMaxHearts > 0 and hearts >= effectiveMaxHearts
end

local function capturePreHeal(store, player, id)
    if not id or not hasChalice(player) then
        return
    end
    local pKey = getEntityKey(player)
    if not pKey then
        return
    end
    local preHearts, maxHearts = readHeartsPair(player)
    store[pKey .. ":" .. tostring(id)] = {
        frame = getFrameCount(),
        preHearts = preHearts,
        maxHearts = maxHearts,
    }
end

local function resolvePreHealAndApply(store, player, id, healFn)
    if not id or not healFn or not hasChalice(player) then
        return
    end
    local pKey = getEntityKey(player)
    local snapKey = pKey and (pKey .. ":" .. tostring(id)) or nil
    local snap = snapKey and store[snapKey] or nil
    if snapKey then
        store[snapKey] = nil
    end

    -- Only compute overflow from a matching same-frame pre-heal snapshot;
    -- reading current HP without one would see post-heal HP and fabricate overflow.
    if snap and snap.frame == getFrameCount() and snap.maxHearts > 0 then
        local nominalHeal = sanitizeNonNegInt(healFn(snap.preHearts, snap.maxHearts))
        local overflow = math.max(0, (snap.preHearts + nominalHeal) - snap.maxHearts)
        if overflow > 0 then
            AddOverflowHalfHearts(player, overflow)
        end
    end

    triggerCrimsonBurst(player)
end

local function onPrePickupCollision(_, pickup, collider)
    if not pickup or pickup.Variant ~= PickupVariant.PICKUP_HEART then
        return nil
    end
    local pData = getPickupData(pickup)
    if pData and pData.ApexMagConsumed == true then
        return false
    end
    if not isEntityAlive(pickup) then
        return nil
    end
    if not collider or type(collider.ToPlayer) ~= "function" then
        return nil
    end
    local okP, player = pcall(collider.ToPlayer, collider)
    if not okP or not player or not isPlayerAlive(player) or not hasChalice(player) then
        return nil
    end
    if (tonumber(pickup.Wait) or 0) > 0 then
        return nil
    end
    if not isRedHealthFull(player) then
        return nil
    end

    local amount = resolveRedHeartAmount(player, pickup.SubType)
    if amount == nil or amount <= 0 then
        return nil
    end

    local price = tonumber(pickup.Price) or 0
    if price < 0 then
        -- Skip devil-deal blood-priced hearts.
        return nil
    end
    if price > 0 then
        if type(player.GetNumCoins) ~= "function" or type(player.AddCoins) ~= "function" then
            return nil
        end
        if player:GetNumCoins() < price then
            return nil
        end
        player:AddCoins(-price)
    end

    if pData then
        pData.ApexMagConsumed = true
    end
    if type(pickup.Remove) == "function" then
        pickup:Remove()
    end

    AddOverflowHalfHearts(player, amount)
    if SoundEffect ~= nil and SoundEffect.SOUND_GOLD_HEART ~= nil then
        playSfx(SoundEffect.SOUND_GOLD_HEART, 0.7, 1.05)
    end
    return false
end

local function onPreUseItem(_, itemId, _rng, player)
    if healingActiveItems[itemId] ~= nil then
        capturePreHeal(pendingItemHeals, player, itemId)
    end
    return nil
end

local function onUseItem(_, itemId, _rng, player)
    local healFn = healingActiveItems[itemId]
    if healFn ~= nil then
        resolvePreHealAndApply(pendingItemHeals, player, itemId, healFn)
    end
    return nil
end

local function onPreUseCard(_, cardId, player)
    if healingCards[cardId] ~= nil then
        capturePreHeal(pendingCardHeals, player, cardId)
    end
    return nil
end

local function onUseCard(_, cardId, player)
    local healFn = healingCards[cardId]
    if healFn ~= nil then
        resolvePreHealAndApply(pendingCardHeals, player, cardId, healFn)
    end
    return nil
end

local function onPostNpcDeath(_, npc)
    if charmVampireId == nil or not npc or isFriendlyNpc(npc) then
        return
    end
    local isEnemy = false
    if type(npc.IsEnemy) == "function" then
        local ok, res = pcall(npc.IsEnemy, npc)
        isEnemy = ok and res == true
    elseif type(npc.Type) == "number" and npc.Type >= 10 and npc.Type < 1000 then
        isEnemy = true
    end
    if not isEnemy then
        return
    end

    for _, holder in ipairs(findChaliceHolders()) do
        if type(holder.HasCollectible) == "function" and holder:HasCollectible(charmVampireId) then
            local data = ensureRelicData(holder)
            data.vampireKills = data.vampireKills + 1
            if data.vampireKills >= VAMPIRE_KILLS_PER_HEAL then
                data.vampireKills = 0
                if isRedHealthFull(holder) then
                    AddOverflowHalfHearts(holder, 1)
                end
            end
        end
    end
end

local function onEvaluateCache(_, player, cacheFlag)
    if not hasChalice(player) or SaveManagerRef == nil then
        return
    end
    if cacheFlag == CacheFlag.CACHE_DAMAGE then
        local data = ensureRelicData(player)
        local bonus = computeDamageBonus(data.overflowStacks)
        if bonus > 0 and isFinite(bonus) then
            player.Damage = (player.Damage or 0) + bonus
        end
    end
end

local function onPostFireTear(_, tear)
    if not tear or SaveManagerRef == nil then
        return
    end
    local spawner = tear.SpawnerEntity or tear.Parent
    if not spawner or type(spawner.ToPlayer) ~= "function" then
        return
    end
    local okP, player = pcall(spawner.ToPlayer, spawner)
    if not okP or not player or not hasChalice(player) then
        return
    end
    local data = ensureRelicData(player)
    local bonus = computeTearScaleBonus(data.overflowStacks)
    if bonus > 0 and isFinite(bonus) then
        local currentScale = isFinite(tear.Scale) and tear.Scale or 1.0
        if currentScale < MAX_TEAR_SCALE then
            tear.Scale = math.min(MAX_TEAR_SCALE, currentScale + bonus)
        end
    end
end

local function onPostPeffectUpdate(_, player)
    if not player or not isPlayerAlive(player) or not hasChalice(player) or SaveManagerRef == nil then
        return
    end
    local pKey = getEntityKey(player)
    if not pKey then
        return
    end
    local game = getGame()
    local room = (game and type(game.GetRoom) == "function") and game:GetRoom() or nil
    if not room or (type(room.IsClear) == "function" and room:IsClear()) then
        ringTickByPlayer[pKey] = 0
        return
    end
    local data = ensureRelicData(player)
    if data.overflowStacks < 1 then
        ringTickByPlayer[pKey] = 0
        return
    end

    local ticks = (ringTickByPlayer[pKey] or 0) + 1
    if ticks >= RING_INTERVAL_FRAMES then
        ringTickByPlayer[pKey] = 0
        TriggerCrimsonRing(player)
    else
        ringTickByPlayer[pKey] = ticks
    end
end

local function onPostNewRoom()
    resetRuntimeState()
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
    mod:RemoveCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, onPrePickupCollision)
    mod:RemoveCallback(ModCallbacks.MC_PRE_USE_ITEM, onPreUseItem)
    mod:RemoveCallback(ModCallbacks.MC_USE_ITEM, onUseItem)
    if CompatRef ~= nil and CompatRef.HasCallback("MC_PRE_USE_CARD") then
        mod:RemoveCallback(ModCallbacks.MC_PRE_USE_CARD, onPreUseCard)
    end
    mod:RemoveCallback(ModCallbacks.MC_USE_CARD, onUseCard)
    mod:RemoveCallback(ModCallbacks.MC_POST_NPC_DEATH, onPostNpcDeath)
    mod:RemoveCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
    mod:RemoveCallback(ModCallbacks.MC_POST_FIRE_TEAR, onPostFireTear)
    mod:RemoveCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
end

function ChaliceOfOverflow.Init(mod, ctx)
    if modRef ~= nil then
        unregisterCallbacks(modRef)
    end

    modRef = mod
    CompatRef = ctx and ctx.Compat or nil
    RegistryRef = ctx and ctx.Registry or nil
    SaveManagerRef = ctx and ctx.SaveManager or nil

    refreshLookupTables()
    resetRuntimeState()

    if not modRef or type(modRef.AddCallback) ~= "function" then
        return
    end

    modRef:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    modRef:AddCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, onPrePickupCollision, PickupVariant.PICKUP_HEART)
    modRef:AddCallback(ModCallbacks.MC_PRE_USE_ITEM, onPreUseItem)
    modRef:AddCallback(ModCallbacks.MC_USE_ITEM, onUseItem)
    if CompatRef ~= nil and CompatRef.HasCallback("MC_PRE_USE_CARD") then
        modRef:AddCallback(ModCallbacks.MC_PRE_USE_CARD, onPreUseCard)
    end
    modRef:AddCallback(ModCallbacks.MC_USE_CARD, onUseCard)
    modRef:AddCallback(ModCallbacks.MC_POST_NPC_DEATH, onPostNpcDeath)
    modRef:AddCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
    modRef:AddCallback(ModCallbacks.MC_POST_FIRE_TEAR, onPostFireTear)
    modRef:AddCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
end

ChaliceOfOverflow._Internal = {
    AddOverflowHalfHearts = AddOverflowHalfHearts,
    TriggerCrimsonRing = TriggerCrimsonRing,
}

return ChaliceOfOverflow
