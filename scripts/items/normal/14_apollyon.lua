-- #14 Apollyon Q5 Relic: Singularity Core (奇点核心)
-- Intercepts Void absorptions via MC_PRE_PICKUP_VOIDED (ignoring isBlackRune).
-- Voided passives refine all eligible stats scaled by item quality (skipping
-- speed when MoveSpeed >= 1.85 so zero budget is wasted). Every 2 voided items
-- grants a permanent orbiting Mini Black Hole Satellite (max 6) that pulls
-- foes, crushes enemy bullets via Remove(), deals contact damage, and emits
-- periodic safe miniature pulses from absorbed actives without ever raw-casting
-- destructive actives.

local defaultUtils = require("scripts.core.utils")

local SingularityCore = {
    Key = "apollyon",
}

local MAX_SATELLITES = 6
local MAX_ABSORBED_ACTIVES = 8
local SPEED_SKIP_THRESHOLD = 1.85
local MAX_MOVE_SPEED = 2.0
local RANGE_UNITS_PER_TILE = 40.0

local ORBIT_RADIUS = 62.0
local ORBIT_ANGULAR_SPEED = 0.055
local PULL_RADIUS = 115.0
local PULL_FORCE_NORMAL = 0.65
local PULL_FORCE_BOSS = 0.15
local BULLET_CRUSH_RADIUS = 36.0
local CONTACT_RADIUS = 26.0
local CONTACT_COOLDOWN = 15
local CONTACT_DMG_MULT = 1.4
local PULSE_INTERVAL = 180
local NOVA_RADIUS = 125.0
local NOVA_BULLET_RADIUS = 95.0
local NOVA_DMG_MULT = 1.6

local QUALITY_BUDGETS = {
    [0] = 1.0,
    [1] = 1.5,
    [2] = 2.0,
    [3] = 3.0,
    [4] = 4.0,
}

local REFINED_STAT_KEYS = { "damage", "tps", "range", "shotspeed", "luck", "speed" }

local modRef = nil
local CompatRef = nil
local RegistryRef = nil
local SaveManagerRef = nil
local UtilsRef = defaultUtils

local activeVoidSlotKey = nil
local activeVoidFrame = -999
local processedVoided = {}
local lastContactFrame = {}
local lastPulseFrame = {}
local lastSyncedRefinedSig = {}
local inSingularityDmg = false
local fallbackRelicData = {}
local satSprite = nil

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

local function hasSingularityCore(player)
    if player == nil or isPuppetPlayer(player) or isCoopGhost(player) then
        return false, nil
    end
    return getUtils().HasRelic(player, SingularityCore.Key, RegistryRef)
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

local function getOrInitRelicData(player)
    local data = nil
    if player ~= nil and SaveManagerRef ~= nil and type(SaveManagerRef.GetRelicData) == "function" then
        local loaded = SaveManagerRef.GetRelicData(player, SingularityCore.Key)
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
    if not isFinite(data.voidCount) or data.voidCount < 0 then
        data.voidCount = 0
    else
        data.voidCount = math.floor(data.voidCount)
    end
    if type(data.refinedStats) ~= "table" then
        data.refinedStats = { damage = 0, tps = 0, range = 0, shotspeed = 0, luck = 0, speed = 0 }
    else
        for i = 1, #REFINED_STAT_KEYS do
            local k = REFINED_STAT_KEYS[i]
            if not isFinite(data.refinedStats[k]) or data.refinedStats[k] < 0 then
                data.refinedStats[k] = 0
            end
        end
    end
    if type(data.absorbedActives) ~= "table" then
        data.absorbedActives = {}
    end
    if not isFinite(data.pulseIndex) or data.pulseIndex < 1 then
        data.pulseIndex = 1
    end
    return data
end

local function getRefinedSig(rs)
    if type(rs) ~= "table" then
        return "0,0,0,0,0,0"
    end
    return string.format(
        "%.3f,%.3f,%.3f,%.3f,%.3f,%.3f",
        rs.damage or 0,
        rs.tps or 0,
        rs.range or 0,
        rs.shotspeed or 0,
        rs.luck or 0,
        rs.speed or 0
    )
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

local function buildUnsafeSet()
    local set = {}
    local names = {
        { "COLLECTIBLE_PLAN_C", 475 },
        { "COLLECTIBLE_R_KEY", 636 },
        { "COLLECTIBLE_GENESIS", 622 },
        { "COLLECTIBLE_GLOWING_HOUR_GLASS", 422 },
        { "COLLECTIBLE_DAMOCLES", 577 },
        { "COLLECTIBLE_VOID", 477 },
        { "COLLECTIBLE_ABYSS", 706 },
        { "COLLECTIBLE_D4", 284 },
        { "COLLECTIBLE_D100", 283 },
        { "COLLECTIBLE_CLICKER", 482 },
        { "COLLECTIBLE_METRONOME", 488 },
        { "COLLECTIBLE_DEATH_CERTIFICATE", 628 },
    }
    for _, entry in ipairs(names) do
        local id = (CollectibleType ~= nil and type(CollectibleType[entry[1]]) == "number")
            and CollectibleType[entry[1]]
            or entry[2]
        set[id] = true
    end
    return set
end

local function buildCuratedSafeSet()
    local set = {}
    local names = {
        { "COLLECTIBLE_BOOK_OF_BELIAL", 34 },
        { "COLLECTIBLE_TAMMYS_HEAD", 38 },
        { "COLLECTIBLE_SHOOP_DA_WHOOP", 49 },
        { "COLLECTIBLE_CRACK_THE_SKY", 160 },
        { "COLLECTIBLE_BLACK_HOLE", 512 },
    }
    for _, entry in ipairs(names) do
        local id = (CollectibleType ~= nil and type(CollectibleType[entry[1]]) == "number")
            and CollectibleType[entry[1]]
            or entry[2]
        set[id] = true
    end
    return set
end

-- Pure testable helpers

function SingularityCore.GetQualityRefinementBudget(quality)
    if not isFinite(quality) then
        return 1.0
    end
    local q = math.max(0, math.min(4, math.floor(quality)))
    return QUALITY_BUDGETS[q] or 1.0
end

function SingularityCore.IsSafeMiniPulseActive(itemId)
    if type(itemId) ~= "number" or itemId <= 0 then
        return false
    end
    local unsafe = buildUnsafeSet()
    if unsafe[itemId] then
        return false
    end
    local curated = buildCuratedSafeSet()
    return curated[itemId] == true
end

function SingularityCore.GetSatelliteCount(voidCount)
    if not isFinite(voidCount) or voidCount < 2 then
        return 0
    end
    return math.min(MAX_SATELLITES, math.floor(voidCount / 2))
end

local function computeSatellitePositions(player, satCount, frame)
    local out = {}
    if player == nil or satCount <= 0 then
        return out
    end
    local basePos = player.Position or Vector(320, 280)
    local baseAngle = (frame or 0) * ORBIT_ANGULAR_SPEED
    local step = (2.0 * math.pi) / satCount
    for i = 1, satCount do
        local a = baseAngle + (i - 1) * step
        out[i] = Vector(basePos.X + math.cos(a) * ORBIT_RADIUS, basePos.Y + math.sin(a) * ORBIT_RADIUS)
    end
    return out
end

local function snapshotHostileEnemies()
    local foes = {}
    if Isaac == nil or type(Isaac.GetRoomEntities) ~= "function" then
        return foes
    end
    local utils = getUtils()
    local okList, list = pcall(Isaac.GetRoomEntities)
    if not okList or type(list) ~= "table" then
        return foes
    end
    for i = 1, #list do
        local ent = list[i]
        if utils.IsHostileEnemy(ent) then
            foes[#foes + 1] = ent
        end
    end
    return foes
end

local function findNearestEnemy(origin, foes)
    local best = nil
    local bestDist = math.huge
    for i = 1, #foes do
        local foe = foes[i]
        if foe.Position ~= nil and origin ~= nil then
            local d = foe.Position:Distance(origin)
            if d < bestDist then
                bestDist = d
                best = foe
            end
        end
    end
    return best, bestDist
end

local function dealSingularityDamage(enemy, amount, player)
    if inSingularityDmg or enemy == nil or type(enemy.TakeDamage) ~= "function" or not isFinite(amount) or amount <= 0 then
        return
    end
    inSingularityDmg = true
    pcall(enemy.TakeDamage, enemy, amount, 0, makeEntityRef(player), 0)
    inSingularityDmg = false
end

local function fireMiniPulse(player, satPos, activeId, foes)
    local utils = getUtils()
    local baseDmg = math.max(1.0, isFinite(player.Damage) and player.Damage or 3.5)
    local nearest = findNearestEnemy(satPos, foes)
    local belialId = (CollectibleType ~= nil and CollectibleType.COLLECTIBLE_BOOK_OF_BELIAL) or 34
    local tammysId = (CollectibleType ~= nil and CollectibleType.COLLECTIBLE_TAMMYS_HEAD) or 38
    local shoopId = (CollectibleType ~= nil and CollectibleType.COLLECTIBLE_SHOOP_DA_WHOOP) or 49
    local crackId = (CollectibleType ~= nil and CollectibleType.COLLECTIBLE_CRACK_THE_SKY) or 160

    if SingularityCore.IsSafeMiniPulseActive(activeId) then
        if activeId == belialId and EntityLaser ~= nil and type(EntityLaser.ShootAngle) == "function" then
            local variant = (LaserVariant ~= nil and LaserVariant.THIN_RED) or 2
            for k = 0, 3 do
                local okBeam, beam = pcall(EntityLaser.ShootAngle, variant, satPos, k * 90, 10, Vector(0, 0), player)
                if okBeam and beam ~= nil then
                    beam.DisableFollowParent = true
                    beam.CollisionDamage = baseDmg * 1.2
                end
            end
            return
        elseif activeId == tammysId then
            for k = 0, 5 do
                local angle = k * 60
                local dir = (Vector ~= nil and type(Vector.FromAngle) == "function")
                    and Vector.FromAngle(angle)
                    or Vector(math.cos(math.rad(angle)), math.sin(math.rad(angle)))
                utils.SafeSpawnTear(player, 0, satPos, dir * 10.0, baseDmg * 0.9, 0.9)
            end
            return
        elseif activeId == shoopId and nearest ~= nil and EntityLaser ~= nil and type(EntityLaser.ShootAngle) == "function" then
            local diff = nearest.Position - satPos
            local angle = math.deg(math.atan(diff.Y, diff.X))
            local variant = (LaserVariant ~= nil and LaserVariant.THIN_RED) or 2
            local okBeam, beam = pcall(EntityLaser.ShootAngle, variant, satPos, angle, 12, Vector(0, 0), player)
            if okBeam and beam ~= nil then
                beam.DisableFollowParent = true
                beam.CollisionDamage = baseDmg * 1.5
            end
            return
        elseif activeId == crackId and nearest ~= nil then
            -- Use purely visual zero-damage LIGHT_BEAM + single controlled damage (avoid CRACK_THE_SKY vanilla double-stack).
            if EntityLaser ~= nil and type(EntityLaser.ShootAngle) == "function" then
                local diff = nearest.Position - satPos
                local angle = math.deg(math.atan(diff.Y, diff.X))
                local beamVar = (LaserVariant ~= nil and LaserVariant.LIGHT_BEAM) or 5
                local okBeam, beam = pcall(EntityLaser.ShootAngle, beamVar, satPos, angle, 10, Vector(0, 0), player)
                if okBeam and beam ~= nil then
                    beam.DisableFollowParent = true
                    beam.CollisionDamage = 0
                end
            end
            dealSingularityDamage(nearest, baseDmg * 2.0, player)
            return
        end
    end

    -- Safe miniature Gravity Nova fallback (used for all uncurated / destructive actives; NEVER calls UseActiveItem).
    utils.ClearEnemyProjectiles(satPos, NOVA_BULLET_RADIUS)
    local hitAny = false
    for i = 1, #foes do
        local foe = foes[i]
        if foe.Position ~= nil and foe.Position:Distance(satPos) <= NOVA_RADIUS then
            dealSingularityDamage(foe, baseDmg * NOVA_DMG_MULT, player)
            hitAny = true
        end
    end
    if not hitAny and nearest ~= nil then
        dealSingularityDamage(nearest, baseDmg * NOVA_DMG_MULT, player)
    end
    if nearest ~= nil then
        local dir = (nearest.Position - satPos):Normalized()
        if dir:LengthSquared() == 0 then
            dir = Vector(1, 0)
        end
        local shard = utils.SafeSpawnTear(player, 0, satPos, dir * 11.0, baseDmg * 1.2, 1.0)
        if shard ~= nil and TearFlags ~= nil and TearFlags.TEAR_RIFT ~= nil then
            utils.AddTearFlag(shard, TearFlags.TEAR_RIFT)
        end
    end
    if SoundEffect ~= nil and SoundEffect.SOUND_BLACK_POOF ~= nil then
        utils.PlaySound(SoundEffect.SOUND_BLACK_POOF, 0.75, 1.1)
    end
end

local function findVoidCaster(now)
    local game = getGame()
    if not game or type(game.GetNumPlayers) ~= "function" or type(game.GetPlayer) ~= "function" then
        return nil
    end
    local count = game:GetNumPlayers()
    if activeVoidSlotKey ~= nil and math.abs(now - activeVoidFrame) <= 1 then
        for i = 0, count - 1 do
            local p = game:GetPlayer(i)
            if p ~= nil and getSlotKey(p) == activeVoidSlotKey then
                if hasSingularityCore(p) then
                    return p
                end
                return nil
            end
        end
        return nil
    end
    for i = 0, count - 1 do
        local p = game:GetPlayer(i)
        if hasSingularityCore(p) then
            return p
        end
    end
    return nil
end

local function refreshAllCaches(player)
    if player == nil or CacheFlag == nil or CacheFlag.CACHE_ALL == nil then
        return
    end
    if type(player.AddCacheFlags) == "function" and type(player.EvaluateItems) == "function" then
        player:AddCacheFlags(CacheFlag.CACHE_ALL)
        player:EvaluateItems()
    end
end

local function recordAbsorbedActive(rData, itemId)
    for i = 1, #rData.absorbedActives do
        if rData.absorbedActives[i] == itemId then
            return
        end
    end
    if #rData.absorbedActives >= MAX_ABSORBED_ACTIVES then
        table.remove(rData.absorbedActives, 1)
    end
    rData.absorbedActives[#rData.absorbedActives + 1] = itemId
end

local function allocatePassiveRefinement(player, rData, quality)
    local budget = SingularityCore.GetQualityRefinementBudget(quality)
    local curSpeed = isFinite(player.MoveSpeed) and player.MoveSpeed or 1.0
    local eligible = { "damage", "tps", "range", "shotspeed", "luck" }
    if curSpeed < SPEED_SKIP_THRESHOLD then
        eligible[#eligible + 1] = "speed"
    end

    local share = budget / #eligible
    local rs = rData.refinedStats
    for i = 1, #eligible do
        local stat = eligible[i]
        if stat == "damage" then
            rs.damage = rs.damage + 0.45 * share
        elseif stat == "tps" then
            rs.tps = rs.tps + 0.25 * share
        elseif stat == "range" then
            rs.range = rs.range + 0.60 * share
        elseif stat == "shotspeed" then
            rs.shotspeed = rs.shotspeed + 0.08 * share
        elseif stat == "luck" then
            rs.luck = rs.luck + 0.50 * share
        elseif stat == "speed" then
            rs.speed = rs.speed + 0.07 * share
        end
    end
    lastSyncedRefinedSig[getUtils().GetEntityKey(player)] = getRefinedSig(rs)
    refreshAllCaches(player)
end

-- Callbacks

local function onPostGameStarted(_, isContinued)
    activeVoidSlotKey = nil
    activeVoidFrame = -999
    processedVoided = {}
    lastContactFrame = {}
    lastPulseFrame = {}
    lastSyncedRefinedSig = {}
    inSingularityDmg = false
    if isContinued ~= true then
        fallbackRelicData = {}
    end
end

local function onPostNewRoom()
    processedVoided = {}
    lastContactFrame = {}
end

local function onPreUseVoid(_, _itemId, _rng, player)
    if player ~= nil and not isPuppetPlayer(player) then
        activeVoidSlotKey = getSlotKey(player)
        activeVoidFrame = getFrameCount()
    end
    return nil
end

local function onPrePickupVoided(_, pickup, isBlackRune)
    if isBlackRune == true or pickup == nil then
        return nil
    end
    if pickup.Variant ~= PickupVariant.PICKUP_COLLECTIBLE then
        return nil
    end
    if type(pickup.SubType) ~= "number" or pickup.SubType <= 0 then
        return nil
    end

    local utils = getUtils()
    local pKey = utils.GetEntityKey(pickup)
    if processedVoided[pKey] then
        return nil
    end

    local now = getFrameCount()
    local caster = findVoidCaster(now)
    if caster == nil then
        return nil
    end
    processedVoided[pKey] = true

    local rData = getOrInitRelicData(caster)
    rData.voidCount = rData.voidCount + 1

    local cfg = nil
    if Isaac ~= nil and type(Isaac.GetItemConfig) == "function" then
        local itemCfg = Isaac.GetItemConfig()
        if itemCfg and type(itemCfg.GetCollectible) == "function" then
            cfg = itemCfg:GetCollectible(pickup.SubType)
        end
    end
    local activeType = (ItemType ~= nil and ItemType.ITEM_ACTIVE) or 3
    if cfg ~= nil and cfg.Type == activeType then
        recordAbsorbedActive(rData, pickup.SubType)
    else
        local quality = (cfg ~= nil and tonumber(cfg.Quality)) or 0
        allocatePassiveRefinement(caster, rData, quality)
    end
    return nil
end

local function onPostPeffectUpdate(_, player)
    local utils = getUtils()
    local entKey = utils.GetEntityKey(player)
    if not hasSingularityCore(player) then
        lastSyncedRefinedSig[entKey] = nil
        lastPulseFrame[entKey] = nil
        return
    end

    local rData = getOrInitRelicData(player)
    local sig = getRefinedSig(rData.refinedStats)
    if (lastSyncedRefinedSig[entKey] or "0,0,0,0,0,0") ~= sig then
        lastSyncedRefinedSig[entKey] = sig
        refreshAllCaches(player)
    end

    local satCount = SingularityCore.GetSatelliteCount(rData.voidCount)
    if satCount <= 0 then
        return
    end

    local now = getFrameCount()
    local positions = computeSatellitePositions(player, satCount, now)
    local foes = snapshotHostileEnemies()
    local baseDmg = math.max(1.0, isFinite(player.Damage) and player.Damage or 3.5)

    for s = 1, satCount do
        local satPos = positions[s]
        utils.ClearEnemyProjectiles(satPos, BULLET_CRUSH_RADIUS)

        for i = 1, #foes do
            local foe = foes[i]
            if utils.IsHostileEnemy(foe) and foe.Position ~= nil then
                local dist = foe.Position:Distance(satPos)
                if dist <= PULL_RADIUS and dist > 1.0 then
                    local dir = (satPos - foe.Position):Normalized()
                    local isBoss = (type(foe.IsBoss) == "function" and foe:IsBoss() == true)
                    local pull = isBoss and PULL_FORCE_BOSS or PULL_FORCE_NORMAL
                    if foe.Velocity ~= nil then
                        foe.Velocity = foe.Velocity + dir * pull
                    end
                end
                if dist <= CONTACT_RADIUS then
                    local fKey = utils.GetEntityKey(foe)
                    if now >= (lastContactFrame[fKey] or -999) + CONTACT_COOLDOWN then
                        lastContactFrame[fKey] = now
                        dealSingularityDamage(foe, baseDmg * CONTACT_DMG_MULT, player)
                    end
                end
            end
        end
    end

    -- Periodic miniature absorbed-active pulse every 180 frames during combat
    if #foes > 0 and #rData.absorbedActives > 0 then
        local lastP = lastPulseFrame[entKey] or 0
        if now >= lastP + PULSE_INTERVAL then
            lastPulseFrame[entKey] = now
            local idx = ((rData.pulseIndex - 1) % #rData.absorbedActives) + 1
            local activeId = rData.absorbedActives[idx]
            rData.pulseIndex = (idx % #rData.absorbedActives) + 1
            fireMiniPulse(player, positions[1], activeId, foes)
        end
    end
end

local function onEvaluateCache(_, player, cacheFlag)
    if CacheFlag == nil or not hasSingularityCore(player) then
        return
    end
    local rData = getOrInitRelicData(player)
    local rs = rData.refinedStats
    if type(rs) ~= "table" then
        return
    end
    if cacheFlag == CacheFlag.CACHE_DAMAGE and (rs.damage or 0) > 0 then
        player.Damage = (isFinite(player.Damage) and player.Damage or 3.5) + rs.damage
    elseif cacheFlag == CacheFlag.CACHE_FIREDELAY and (rs.tps or 0) > 0 then
        getUtils().AddFlatTears(player, rs.tps)
    elseif cacheFlag == CacheFlag.CACHE_RANGE and (rs.range or 0) > 0 then
        player.TearRange = (isFinite(player.TearRange) and player.TearRange or 260.0) + rs.range * RANGE_UNITS_PER_TILE
    elseif cacheFlag == CacheFlag.CACHE_SHOTSPEED and (rs.shotspeed or 0) > 0 then
        player.ShotSpeed = (isFinite(player.ShotSpeed) and player.ShotSpeed or 1.0) + rs.shotspeed
    elseif cacheFlag == CacheFlag.CACHE_LUCK and (rs.luck or 0) > 0 then
        player.Luck = (isFinite(player.Luck) and player.Luck or 0.0) + rs.luck
    elseif cacheFlag == CacheFlag.CACHE_SPEED and (rs.speed or 0) > 0 then
        local cur = isFinite(player.MoveSpeed) and player.MoveSpeed or 1.0
        player.MoveSpeed = math.max(cur, math.min(MAX_MOVE_SPEED, cur + rs.speed))
    end
end

local function ensureSatSprite()
    if satSprite ~= nil then
        return satSprite
    end
    if Sprite == nil then
        return nil
    end
    local ok, spr = pcall(function()
        local s = Sprite()
        s:Load("gfx/effects/apex_q5_aura.anm2", true)
        s:Play("Idle", true)
        s.Scale = Vector(0.45, 0.45)
        s.Color = Color(0.55, 0.2, 0.95, 0.85, 0.05, 0, 0.12)
        return s
    end)
    if ok then
        satSprite = spr
    end
    return satSprite
end

local function onPostRender()
    local game = getGame()
    if not game or type(game.GetRoom) ~= "function" or type(game.GetNumPlayers) ~= "function" or type(game.GetPlayer) ~= "function" then
        return
    end
    local room = game:GetRoom()
    local utils = getUtils()
    if utils.IsWaterReflectPass(room) then
        return
    end
    local spr = ensureSatSprite()
    if spr == nil then
        return
    end

    local now = getFrameCount()
    local count = game:GetNumPlayers()
    for i = 0, count - 1 do
        local p = game:GetPlayer(i)
        if hasSingularityCore(p) then
            local rData = getOrInitRelicData(p)
            local satCount = SingularityCore.GetSatelliteCount(rData.voidCount)
            if satCount > 0 then
                local positions = computeSatellitePositions(p, satCount, now)
                spr:SetFrame("Idle", now % 12)
                for s = 1, satCount do
                    local screenPos = utils.GetScreenRenderPos(room, positions[s], Vector(0, 0))
                    if screenPos ~= nil then
                        pcall(spr.Render, spr, screenPos)
                    end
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
    mod:RemoveCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    mod:RemoveCallback(ModCallbacks.MC_PRE_USE_ITEM, onPreUseVoid)
    if hasCallback("MC_PRE_PICKUP_VOIDED") then
        mod:RemoveCallback(ModCallbacks.MC_PRE_PICKUP_VOIDED, onPrePickupVoided)
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    mod:RemoveCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
    mod:RemoveCallback(ModCallbacks.MC_POST_RENDER, onPostRender)
end

function SingularityCore.Init(mod, ctx)
    if modRef ~= nil then
        unregisterCallbacks(modRef)
    end

    modRef = mod
    CompatRef = ctx and ctx.Compat or nil
    RegistryRef = ctx and ctx.Registry or nil
    SaveManagerRef = ctx and ctx.SaveManager or nil
    UtilsRef = (ctx and ctx.Utils) or defaultUtils

    activeVoidSlotKey = nil
    activeVoidFrame = -999
    processedVoided = {}
    lastContactFrame = {}
    lastPulseFrame = {}
    lastSyncedRefinedSig = {}
    inSingularityDmg = false
    fallbackRelicData = {}
    satSprite = nil

    if not modRef or type(modRef.AddCallback) ~= "function" then
        return
    end

    modRef:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    if CollectibleType ~= nil and CollectibleType.COLLECTIBLE_VOID ~= nil then
        modRef:AddCallback(ModCallbacks.MC_PRE_USE_ITEM, onPreUseVoid, CollectibleType.COLLECTIBLE_VOID)
    end
    if hasCallback("MC_PRE_PICKUP_VOIDED") then
        modRef:AddCallback(ModCallbacks.MC_PRE_PICKUP_VOIDED, onPrePickupVoided)
    end
    modRef:AddCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    modRef:AddCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
    modRef:AddCallback(ModCallbacks.MC_POST_RENDER, onPostRender)
end

return SingularityCore
