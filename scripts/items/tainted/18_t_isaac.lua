-- #18 Tainted Isaac Q5 Relic: Echoing Chest (回响之匣)
-- Soulbound quest passive that never consumes T. Isaac's 8/12 passive slots.
-- Evicting a non-quest, non-active, non-Apex passive permanently imprints
-- quality-scaled damage, fire-delay (TPS), and luck bonuses (strictly once per
-- item ID per run via JSON-safe string keys in imprintedIds).
-- Evicting Q3 or Q4 items additionally grants +1 permanent Echo Core orbital
-- that periodically fires homing spectral tears in uncleared combat rooms
-- (capped at 8 simultaneous orbiting emitters; extra cores scale tear damage).

local EchoingChest = {
    Key = "t_isaac",
}

local MIN_MAX_FIRE_DELAY = -0.75
local MAX_VISIBLE_ECHO_CORES = 8
local ORBIT_RADIUS = 38.0
local ORBIT_SPEED_RAD_PER_FRAME = 0.06
local TWO_PI = math.pi * 2

local ECHO_CORE_FIRE_INTERVAL = 45
local ECHO_CORE_TEAR_SPEED = 11.0
local ECHO_CORE_BASE_DAMAGE_MULT = 0.65
local ECHO_CORE_MIN_DAMAGE = 3.0
local ECHO_CORE_TEAR_SCALE = 0.85
local ECHO_CORE_SPRITE_ANM2 = "gfx/effects/apex_q5_aura.anm2"
local RENDER_WATER_REFLECT_FALLBACK = 5

local QUALITY_BONUSES = {
    [0] = { damage = 0.25, firedelay = 0.15, luck = 0.25, echoCore = 0 },
    [1] = { damage = 0.40, firedelay = 0.25, luck = 0.50, echoCore = 0 },
    [2] = { damage = 0.60, firedelay = 0.40, luck = 0.75, echoCore = 0 },
    [3] = { damage = 0.90, firedelay = 0.60, luck = 1.00, echoCore = 1 },
    [4] = { damage = 1.30, firedelay = 0.85, luck = 1.50, echoCore = 1 },
}

local modRef = nil
local CompatRef = nil
local RegistryRef = nil
local SaveManagerRef = nil

local coreTickByPlayer = {}
local orbitAngleByPlayer = {}
local echoCoreSprite = nil
local echoCoreSpriteFailed = false
local lastSpriteUpdateFrame = -1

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

local function sanitizeNonNegNumber(num)
    if not isFinite(num) or num <= 0 then
        return 0
    end
    return num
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

local function getRelicItemId()
    if RegistryRef == nil then
        return -1
    end
    local def = RegistryRef.GetByKey(EchoingChest.Key)
    if def and type(def.itemId) == "number" and def.itemId > 0 then
        return def.itemId
    end
    return -1
end

local function hasEchoingChest(player)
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

local function getItemConfigEntry(itemId)
    if type(itemId) ~= "number" or itemId <= 0 or not isFinite(itemId) then
        return nil
    end
    if Isaac == nil or type(Isaac.GetItemConfig) ~= "function" then
        return nil
    end
    local itemConfig = Isaac.GetItemConfig()
    if not itemConfig or type(itemConfig.GetCollectible) ~= "function" then
        return nil
    end
    return itemConfig:GetCollectible(itemId)
end

local function isQuestConfig(cfg)
    if not cfg then
        return false
    end
    local questMask = (ItemConfig ~= nil and type(ItemConfig.TAG_QUEST) == "number") and ItemConfig.TAG_QUEST or (1 << 15)
    if type(cfg.HasTags) == "function" then
        local ok, res = pcall(cfg.HasTags, cfg, questMask)
        if ok then
            return res == true
        end
    end
    if type(cfg.Tags) == "number" then
        return (cfg.Tags & questMask) == questMask
    end
    return false
end

local function getClampedQuality(itemId, cfg)
    local raw = nil
    if CompatRef ~= nil and type(CompatRef.GetItemQuality) == "function" then
        raw = CompatRef.GetItemQuality(itemId)
    elseif cfg and cfg.Quality ~= nil then
        raw = tonumber(cfg.Quality)
    end
    local q = math.floor(tonumber(raw) or 0)
    if q < 0 then
        return 0
    elseif q > 4 then
        return 4
    end
    return q
end

local function ensureRelicData(player)
    local data = SaveManagerRef.GetRelicData(player, EchoingChest.Key)
    if type(data.imprintedIds) ~= "table" then
        data.imprintedIds = {}
    end
    if type(data.stats) ~= "table" then
        data.stats = {
            damage = 0,
            firedelay = 0,
            luck = 0,
        }
    else
        data.stats.damage = sanitizeNonNegNumber(data.stats.damage)
        data.stats.firedelay = sanitizeNonNegNumber(data.stats.firedelay)
        data.stats.luck = sanitizeNonNegNumber(data.stats.luck)
    end
    data.echoCores = sanitizeNonNegInt(data.echoCores)
    data.imprintCount = sanitizeNonNegInt(data.imprintCount)
    return data
end

local function refreshImprintCaches(player)
    if not player or CacheFlag == nil or type(player.AddCacheFlags) ~= "function" then
        return
    end
    local flags = CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_FIREDELAY | CacheFlag.CACHE_LUCK
    player:AddCacheFlags(flags)
    if type(player.EvaluateItems) == "function" then
        player:EvaluateItems()
    end
end

local function isEligibleEvictedItem(itemId)
    if type(itemId) ~= "number" or not isFinite(itemId) or itemId <= 0 or itemId ~= math.floor(itemId) then
        return false, nil
    end
    if RegistryRef ~= nil and RegistryRef.IsApexRelic(itemId) then
        return false, nil
    end
    local cfg = getItemConfigEntry(itemId)
    if cfg == nil then
        return false, nil
    end
    if isQuestConfig(cfg) then
        return false, nil
    end
    if cfg and ItemType ~= nil then
        if cfg.Type == ItemType.ITEM_ACTIVE or cfg.Type == ItemType.ITEM_TRINKET then
            return false, nil
        end
    end
    return true, cfg
end

local function ProcessEvictedItem(player, itemId)
    if player == nil or isPuppetPlayer(player) or SaveManagerRef == nil then
        return false
    end
    local eligible, cfg = isEligibleEvictedItem(itemId)
    if not eligible then
        return false
    end

    local data = ensureRelicData(player)
    -- Strict string key guarantees JSON Save & Continue round-trips preserve deduplication.
    local idKey = tostring(itemId)
    if data.imprintedIds[idKey] == true then
        return false
    end

    local quality = getClampedQuality(itemId, cfg)
    local bonus = QUALITY_BONUSES[quality] or QUALITY_BONUSES[0]

    data.imprintedIds[idKey] = true
    data.stats.damage = data.stats.damage + bonus.damage
    data.stats.firedelay = data.stats.firedelay + bonus.firedelay
    data.stats.luck = data.stats.luck + bonus.luck
    if bonus.echoCore > 0 then
        data.echoCores = data.echoCores + bonus.echoCore
    end
    data.imprintCount = data.imprintCount + 1

    refreshImprintCaches(player)
    return true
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

local function findNearestEnemy(originPos)
    if Isaac == nil or type(Isaac.GetRoomEntities) ~= "function" then
        return nil
    end
    local okList, list = pcall(Isaac.GetRoomEntities)
    if not okList or type(list) ~= "table" then
        return nil
    end
    local bestEnemy = nil
    local bestDistSq = math.huge
    for _, ent in ipairs(list) do
        local npc = isVulnerableActiveEnemy(ent)
        if npc then
            local pos = getEntityPosition(npc)
            if pos then
                local distSq
                if type(pos.DistanceSquared) == "function" then
                    distSq = pos:DistanceSquared(originPos)
                else
                    local d = pos:Distance(originPos)
                    distSq = d * d
                end
                if distSq < bestDistSq then
                    bestDistSq = distSq
                    bestEnemy = npc
                end
            end
        end
    end
    return bestEnemy
end

local function getOrbitalOffset(index, count, baseAngle)
    local angle = baseAngle + ((index - 1) * (TWO_PI / count))
    return Vector(math.cos(angle) * ORBIT_RADIUS, math.sin(angle) * ORBIT_RADIUS)
end

local function fireEchoCoreVolley(player, playerPos, target, echoCores, baseAngle)
    if Isaac == nil or type(Isaac.Spawn) ~= "function" or EntityType == nil or EntityType.ENTITY_TEAR == nil then
        return 0
    end
    local targetPos = getEntityPosition(target)
    if not targetPos then
        return 0
    end

    local visibleCount = math.min(echoCores, MAX_VISIBLE_ECHO_CORES)
    local extraCores = math.max(0, echoCores - visibleCount)
    local baseDamage = math.max(ECHO_CORE_MIN_DAMAGE, (isFinite(player.Damage) and player.Damage or 3.5) * ECHO_CORE_BASE_DAMAGE_MULT)
    local tearDamage = baseDamage * (1.0 + (extraCores / visibleCount))

    local fired = 0
    for i = 1, visibleCount do
        local spawnPos = playerPos + getOrbitalOffset(i, visibleCount, baseAngle)
        local toTarget = targetPos - spawnPos
        local dir = Vector(1, 0)
        if type(toTarget.Length) == "function" and toTarget:Length() > 0.01 then
            dir = toTarget:Normalized()
        end
        local vel = dir * ECHO_CORE_TEAR_SPEED
        local okSpawn, ent = pcall(Isaac.Spawn, EntityType.ENTITY_TEAR, 0, 0, spawnPos, vel, player)
        if okSpawn and ent then
            local tear = (type(ent.ToTear) == "function") and ent:ToTear() or ent
            tear.CollisionDamage = tearDamage
            tear.Scale = ECHO_CORE_TEAR_SCALE
            tear.Height = -23.75
            tear.FallingSpeed = -2.0
            if type(tear.AddTearFlags) == "function" and TearFlags ~= nil then
                if TearFlags.TEAR_HOMING ~= nil then
                    tear:AddTearFlags(TearFlags.TEAR_HOMING)
                end
                if TearFlags.TEAR_SPECTRAL ~= nil then
                    tear:AddTearFlags(TearFlags.TEAR_SPECTRAL)
                end
            end
            local tData = getEntityData(tear)
            if tData then
                tData.ApexEchoCoreTear = true
            end
            fired = fired + 1
        end
    end
    return fired
end

local function getEchoCoreSprite()
    if echoCoreSprite ~= nil then
        return echoCoreSprite
    end
    if echoCoreSpriteFailed or Sprite == nil then
        return nil
    end
    local ok, spr = pcall(function()
        local instance = Sprite()
        instance:Load(ECHO_CORE_SPRITE_ANM2, true)
        instance:Play("Particle", true)
        instance.Scale = Vector(0.85, 0.85)
        if Color ~= nil then
            instance.Color = Color(0.75, 0.95, 1.0, 0.9, 0, 0, 0)
        end
        return instance
    end)
    if ok and spr then
        echoCoreSprite = spr
    else
        echoCoreSpriteFailed = true
    end
    return echoCoreSprite
end

local function resetRuntimeState()
    coreTickByPlayer = {}
    orbitAngleByPlayer = {}
    lastSpriteUpdateFrame = -1
end

local function onPostTriggerCollectibleRemoved(_, player, itemId, _removeFromPlayerForm, isWisp)
    if isWisp == true then
        return
    end
    if not hasEchoingChest(player) then
        return
    end
    ProcessEvictedItem(player, itemId)
end

local function onEvaluateCache(_, player, cacheFlag)
    if not hasEchoingChest(player) or SaveManagerRef == nil then
        return
    end
    local data = ensureRelicData(player)
    local stats = data.stats

    if cacheFlag == CacheFlag.CACHE_DAMAGE then
        if stats.damage > 0 then
            player.Damage = (player.Damage or 0) + stats.damage
        end
    elseif cacheFlag == CacheFlag.CACHE_FIREDELAY then
        local bonusTps = stats.firedelay
        if bonusTps > 0 then
            local incomingDelay = player.MaxFireDelay or 10
            local currentTps = 30.0 / math.max(0.01, incomingDelay + 1.0)
            local nextTps = currentTps + bonusTps
            local candidateDelay = math.max(MIN_MAX_FIRE_DELAY, (30.0 / nextTps) - 1.0)
            player.MaxFireDelay = math.min(incomingDelay, candidateDelay)
        end
    elseif cacheFlag == CacheFlag.CACHE_LUCK then
        if stats.luck > 0 then
            player.Luck = (player.Luck or 0) + stats.luck
        end
    end
end

local function onPostPeffectUpdate(_, player)
    if not player or not isPlayerAlive(player) or not hasEchoingChest(player) or SaveManagerRef == nil then
        return
    end
    local pKey = getEntityKey(player)
    if not pKey then
        return
    end
    local data = ensureRelicData(player)
    if data.echoCores < 1 then
        coreTickByPlayer[pKey] = 0
        return
    end

    local nextAngle = ((orbitAngleByPlayer[pKey] or 0) + ORBIT_SPEED_RAD_PER_FRAME) % TWO_PI
    orbitAngleByPlayer[pKey] = nextAngle

    local currentFrame = getFrameCount()
    if lastSpriteUpdateFrame ~= currentFrame then
        lastSpriteUpdateFrame = currentFrame
        local spr = getEchoCoreSprite()
        if spr and type(spr.Update) == "function" then
            pcall(spr.Update, spr)
        end
    end

    local game = getGame()
    local room = (game and type(game.GetRoom) == "function") and game:GetRoom() or nil
    if not room or (type(room.IsClear) == "function" and room:IsClear()) then
        coreTickByPlayer[pKey] = 0
        return
    end

    local ticks = (coreTickByPlayer[pKey] or 0) + 1
    if ticks < ECHO_CORE_FIRE_INTERVAL then
        coreTickByPlayer[pKey] = ticks
        return
    end

    local playerPos = getEntityPosition(player)
    local target = playerPos and findNearestEnemy(playerPos) or nil
    if target then
        coreTickByPlayer[pKey] = 0
        fireEchoCoreVolley(player, playerPos, target, data.echoCores, nextAngle)
    else
        coreTickByPlayer[pKey] = ECHO_CORE_FIRE_INTERVAL
    end
end

local function isWaterReflectPass(room)
    if not room or type(room.GetRenderMode) ~= "function" then
        return false
    end
    local ok, mode = pcall(room.GetRenderMode, room)
    if not ok or type(mode) ~= "number" then
        return false
    end
    local reflectMode = (RenderMode ~= nil and type(RenderMode.RENDER_WATER_REFLECT) == "number")
        and RenderMode.RENDER_WATER_REFLECT
        or RENDER_WATER_REFLECT_FALLBACK
    return mode == reflectMode
end

local function computeScreenPos(worldPos, renderOffset, room)
    if Isaac == nil or type(Isaac.WorldToScreen) ~= "function" or not worldPos then
        return nil
    end
    local screenPos = Isaac.WorldToScreen(worldPos)
    if not screenPos then
        return nil
    end
    local x = screenPos.X
    local y = screenPos.Y
    if renderOffset ~= nil and (type(renderOffset) == "table" or type(renderOffset) == "userdata") then
        local okOff, ox, oy = pcall(function()
            return renderOffset.X, renderOffset.Y
        end)
        if okOff and type(ox) == "number" and type(oy) == "number" then
            x = x + ox
            y = y + oy
        end
    end
    if room and type(room.GetRenderScrollOffset) == "function" then
        local okScroll, scroll = pcall(room.GetRenderScrollOffset, room)
        if okScroll and scroll ~= nil then
            local okXY, sx, sy = pcall(function()
                return scroll.X, scroll.Y
            end)
            if okXY and type(sx) == "number" and type(sy) == "number" then
                x = x - sx
                y = y - sy
            end
        end
    end
    return Vector(x, y)
end

local function onPostPlayerRender(_, player, renderOffset)
    if not player or not isPlayerAlive(player) or not hasEchoingChest(player) or SaveManagerRef == nil then
        return
    end
    if Isaac == nil or type(Isaac.WorldToScreen) ~= "function" then
        return
    end
    local game = getGame()
    local room = (game and type(game.GetRoom) == "function") and game:GetRoom() or nil
    if isWaterReflectPass(room) then
        return
    end
    local data = ensureRelicData(player)
    if data.echoCores < 1 then
        return
    end
    local spr = getEchoCoreSprite()
    if not spr or type(spr.Render) ~= "function" then
        return
    end
    local playerPos = getEntityPosition(player)
    if not playerPos then
        return
    end
    local pKey = getEntityKey(player)
    local baseAngle = (pKey and orbitAngleByPlayer[pKey]) or 0
    local visibleCount = math.min(data.echoCores, MAX_VISIBLE_ECHO_CORES)
    for i = 1, visibleCount do
        local worldPos = playerPos + getOrbitalOffset(i, visibleCount, baseAngle)
        local screenPos = computeScreenPos(worldPos, renderOffset, room)
        if screenPos then
            pcall(spr.Render, spr, screenPos)
        end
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
    if CompatRef == nil or CompatRef.HasCallback("MC_POST_TRIGGER_COLLECTIBLE_REMOVED") then
        mod:RemoveCallback(ModCallbacks.MC_POST_TRIGGER_COLLECTIBLE_REMOVED, onPostTriggerCollectibleRemoved)
    end
    mod:RemoveCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
    mod:RemoveCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    mod:RemoveCallback(ModCallbacks.MC_POST_PLAYER_RENDER, onPostPlayerRender)
end

function EchoingChest.Init(mod, ctx)
    if modRef ~= nil then
        unregisterCallbacks(modRef)
    end

    modRef = mod
    CompatRef = ctx and ctx.Compat or nil
    RegistryRef = ctx and ctx.Registry or nil
    SaveManagerRef = ctx and ctx.SaveManager or nil

    echoCoreSprite = nil
    echoCoreSpriteFailed = false
    resetRuntimeState()

    if not modRef or type(modRef.AddCallback) ~= "function" then
        return
    end

    modRef:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    if CompatRef == nil or CompatRef.HasCallback("MC_POST_TRIGGER_COLLECTIBLE_REMOVED") then
        modRef:AddCallback(ModCallbacks.MC_POST_TRIGGER_COLLECTIBLE_REMOVED, onPostTriggerCollectibleRemoved)
    end
    modRef:AddCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
    modRef:AddCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    modRef:AddCallback(ModCallbacks.MC_POST_PLAYER_RENDER, onPostPlayerRender)
end

EchoingChest._Internal = {
    ProcessEvictedItem = ProcessEvictedItem,
}

return EchoingChest
