-- #31 Tainted Apollyon Q5 Relic: Plague of the Abyss (末日蝗灾)
-- Intercepts Abyss pedestal consumption (MC_PRE_PICKUP_VOIDED_ABYSS) to spawn
-- 1 (Q0-Q1), 2 (Q2-Q3), or 3 (Q4) total FamiliarVariant.ABYSS_LOCUST (231)
-- locusts, always assigning a persisted Calamity Mutation ("bomb", "arc",
-- "frost", "split", or "laser") keyed by tostring(InitSeed) in SaveManager.
-- Every 6 locust-attributed kills hatches 1 floor-persistent temporary Worker
-- Locust (cap 12/floor, reconciled on Continue, purged on MC_POST_NEW_LEVEL).

local defaultCompat = require("scripts.core.compat")
local defaultUtils = require("scripts.core.utils")

local PlagueOfTheAbyss = {
    Key = "t_apollyon",
}

local MUTATION_TYPES = { "bomb", "arc", "frost", "split", "laser" }
local MUTATION_COLORS = {
    bomb = { 1.0, 0.45, 0.15, 1.0, 0.2, 0.05, 0.0 },
    arc = { 0.45, 0.85, 1.0, 1.0, 0.0, 0.15, 0.25 },
    frost = { 0.6, 0.92, 1.0, 1.0, 0.05, 0.2, 0.25 },
    split = { 0.65, 1.0, 0.45, 1.0, 0.05, 0.2, 0.0 },
    laser = { 0.9, 0.35, 1.0, 1.0, 0.2, 0.0, 0.25 },
}

local MUTATION_COOLDOWN_FRAMES = 25
local BOMB_AOE_RADIUS = 85.0
local BOMB_BULLET_CLEAR_RADIUS = 60.0
local BOMB_DMG_MULT = 1.4
local ARC_RANGE = 150.0
local ARC_MAX_TARGETS = 2
local ARC_DMG_MULT = 0.9
local FROST_FREEZE_FRAMES = 60
local FROST_SLOW_FRAMES = 120
local FROST_DMG_MULT = 0.7
local SPLIT_TEAR_COUNT = 3
local SPLIT_DMG_MULT = 0.65
local LASER_DMG_MULT = 1.25

local KILLS_PER_WORKER = 6
local MAX_FLOOR_WORKERS = 12
local KILL_ATTRIBUTION_WINDOW = 15

local modRef = nil
local CompatRef = defaultCompat
local RegistryRef = nil
local SaveManagerRef = nil
local UtilsRef = defaultUtils

local gameStarted = false
local activeAbyssSlotKey = nil
local activeAbyssPlayer = nil
local activeAbyssFrame = -999
local processedAbyssPickups = {}
local pendingMutationsBySlot = {}
local lastProcFrameByLocust = {}
local lastLocustHitByEnemy = {}
local countedKills = {}
local sessionWorkersReconciled = {}
local spawningWorkerLocust = false
local capturingAddLocust = false
local capturedAddLocust = nil
local inLocustMutation = false
local fallbackRelicData = {}

local function isFinite(n)
    return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

local function getUtils()
    return UtilsRef or defaultUtils
end

local function getCompat()
    return CompatRef or defaultCompat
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

local function hasPlague(player)
    if player == nil or isPuppetPlayer(player) or isCoopGhost(player) then
        return false, nil
    end
    return getUtils().HasRelic(player, PlagueOfTheAbyss.Key, RegistryRef)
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
        local loaded = SaveManagerRef.GetRelicData(player, PlagueOfTheAbyss.Key)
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
    if type(data.mutations) ~= "table" then
        data.mutations = {}
    end
    if not isFinite(data.locustKillCounter) or data.locustKillCounter < 0 then
        data.locustKillCounter = 0
    else
        data.locustKillCounter = math.floor(data.locustKillCounter)
    end
    if not isFinite(data.floorWorkerCount) or data.floorWorkerCount < 0 then
        data.floorWorkerCount = 0
    else
        data.floorWorkerCount = math.min(MAX_FLOOR_WORKERS, math.floor(data.floorWorkerCount))
    end
    if type(data.workerSeeds) ~= "table" then
        data.workerSeeds = {}
    end
    if not isFinite(data.permSubZeroCount) or data.permSubZeroCount < 0 then
        data.permSubZeroCount = 0
    else
        data.permSubZeroCount = math.floor(data.permSubZeroCount)
    end
    return data
end

local function getLocustVariant()
    return (FamiliarVariant ~= nil and FamiliarVariant.ABYSS_LOCUST) or 231
end

local function isSameEntity(a, b)
    if a == nil or b == nil then
        return false
    end
    if a == b then
        return true
    end
    return getUtils().GetEntityKey(a) == getUtils().GetEntityKey(b)
end

local function getEntityData(ent)
    if ent == nil or type(ent.GetData) ~= "function" then
        return nil
    end
    local ok, d = pcall(ent.GetData, ent)
    if ok and type(d) == "table" then
        return d
    end
    return nil
end

local function isValidMutation(m)
    return m == "bomb" or m == "arc" or m == "frost" or m == "split" or m == "laser"
end

local function applyMutationVisual(locust, mutation)
    if locust == nil or not isValidMutation(mutation) then
        return
    end
    local col = MUTATION_COLORS[mutation]
    if col ~= nil and Color ~= nil then
        locust.Color = Color(col[1], col[2], col[3], col[4], col[5], col[6], col[7])
    end
end

function PlagueOfTheAbyss.AssignLocustMutation(owner, locust, mutation)
    if owner == nil or locust == nil or not isValidMutation(mutation) then
        return false
    end
    if not hasPlague(owner) then
        return false
    end
    local d = getEntityData(locust)
    if d ~= nil then
        d.ApexLocustMutation = mutation
    end
    local rData = getOrInitRelicData(owner)
    if locust.InitSeed ~= nil then
        rData.mutations[tostring(locust.InitSeed)] = mutation
    end
    applyMutationVisual(locust, mutation)
    return true
end

function PlagueOfTheAbyss.GetLocustMutation(locust)
    if locust == nil then
        return nil
    end
    local d = getEntityData(locust)
    if d ~= nil and isValidMutation(d.ApexLocustMutation) then
        return d.ApexLocustMutation
    end
    local owner = getUtils().ResolveOwnerPlayer(locust)
    if not hasPlague(owner) then
        return nil
    end
    if locust.InitSeed ~= nil then
        local rData = getOrInitRelicData(owner)
        local persisted = rData.mutations[tostring(locust.InitSeed)]
        if isValidMutation(persisted) then
            if d ~= nil then
                d.ApexLocustMutation = persisted
            end
            applyMutationVisual(locust, persisted)
            return persisted
        end
    end
    return nil
end

local function getTotalLocustsForQuality(quality)
    local q = isFinite(quality) and math.floor(quality) or 0
    if q >= 4 then
        return 3
    elseif q >= 2 then
        return 2
    end
    return 1
end

local function rollMutation(seed)
    local rng = RNG()
    local safeSeed = (isFinite(seed) and seed > 0) and math.floor(seed) or 1
    rng:SetSeed(safeSeed, 35)
    return MUTATION_TYPES[rng:RandomInt(#MUTATION_TYPES) + 1]
end

local function resolveAbyssCaster()
    local now = getFrameCount()
    if activeAbyssPlayer ~= nil and (now - activeAbyssFrame) <= 2 then
        -- Strict co-op attribution: if a known non-holder cast Abyss this frame, NEVER hijack for another player!
        if hasPlague(activeAbyssPlayer) then
            return activeAbyssPlayer
        end
        return nil
    end
    local game = getGame()
    if not game or type(game.GetNumPlayers) ~= "function" or type(game.GetPlayer) ~= "function" then
        return nil
    end
    local count = game:GetNumPlayers()
    for i = 0, count - 1 do
        local p = game:GetPlayer(i)
        if hasPlague(p) then
            return p
        end
    end
    return nil
end

local function isOwnedAbyssLocust(entity)
    if entity == nil then
        return nil
    end
    local okType, eType = pcall(function() return entity.Type end)
    if not okType or eType ~= EntityType.ENTITY_FAMILIAR then
        return nil
    end
    local okVar, eVar = pcall(function() return entity.Variant end)
    if not okVar or eVar ~= getLocustVariant() then
        return nil
    end
    local owner = getUtils().ResolveOwnerPlayer(entity)
    if not hasPlague(owner) then
        return nil
    end
    return owner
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
        if utils.IsHostileEnemy(list[i]) then
            foes[#foes + 1] = list[i]
        end
    end
    return foes
end

local function markLocustAttribution(enemy, owner, now)
    if enemy == nil or owner == nil then
        return
    end
    local eKey = getUtils().GetEntityKey(enemy)
    lastLocustHitByEnemy[eKey] = {
        slotKey = getSlotKey(owner),
        owner = owner,
        frame = now,
    }
end

local function dealMutationDamage(enemy, amount, owner, now)
    if enemy == nil or owner == nil or type(enemy.TakeDamage) ~= "function" or not isFinite(amount) or amount <= 0 then
        return
    end
    markLocustAttribution(enemy, owner, now)
    pcall(enemy.TakeDamage, enemy, amount, 0, getUtils().MakeEntityRef(owner), 0)
end

local function triggerCalamityMutation(owner, locust, target, mutation)
    if inLocustMutation or owner == nil or locust == nil or target == nil or not isValidMutation(mutation) then
        return
    end
    local utils = getUtils()
    local now = getFrameCount()
    local locKey = utils.GetEntityKey(locust)
    local prev = lastProcFrameByLocust[locKey] or -999
    if (now - prev) < MUTATION_COOLDOWN_FRAMES then
        return
    end
    lastProcFrameByLocust[locKey] = now

    local pos = target.Position or locust.Position or owner.Position or Vector(320, 280)
    local baseDmg = math.max(1.0, isFinite(owner.Damage) and owner.Damage or 3.5)
    local targetKey = utils.GetEntityKey(target)

    inLocustMutation = true
    if mutation == "bomb" then
        -- Non-self-damaging crimson AoE blast + bullet clear (NEVER Isaac.Explode)
        utils.ClearEnemyProjectiles(pos, BOMB_BULLET_CLEAR_RADIUS)
        local foes = snapshotHostileEnemies()
        for i = 1, #foes do
            local foe = foes[i]
            if foe.Position ~= nil and foe.Position:Distance(pos) <= BOMB_AOE_RADIUS then
                dealMutationDamage(foe, baseDmg * BOMB_DMG_MULT, owner, now)
            end
        end
        if Isaac ~= nil and type(Isaac.Spawn) == "function" and EffectVariant ~= nil then
            local okEff, eff = pcall(Isaac.Spawn, EntityType.ENTITY_EFFECT, EffectVariant.BLOOD_EXPLOSION or 2, 0, pos, Vector(0, 0), owner)
            if okEff and eff ~= nil then
                eff.CollisionDamage = 0
            end
        end
        if SoundEffect ~= nil and SoundEffect.SOUND_EXPLOSION_STRONG ~= nil then
            utils.PlaySound(SoundEffect.SOUND_EXPLOSION_STRONG, 0.55, 1.2)
        end
    elseif mutation == "arc" then
        local foes = snapshotHostileEnemies()
        local arcCandidates = {}
        for i = 1, #foes do
            local foe = foes[i]
            if utils.GetEntityKey(foe) ~= targetKey and foe.Position ~= nil then
                local d = foe.Position:Distance(pos)
                if d <= ARC_RANGE then
                    arcCandidates[#arcCandidates + 1] = { foe = foe, dist = d }
                end
            end
        end
        table.sort(arcCandidates, function(a, b)
            return a.dist < b.dist
        end)
        local elecVar = (LaserVariant ~= nil and LaserVariant.ELECTRIC) or 10
        local maxHits = math.min(ARC_MAX_TARGETS, #arcCandidates)
        for i = 1, maxHits do
            local foe = arcCandidates[i].foe
            local d = arcCandidates[i].dist
            if EntityLaser ~= nil and type(EntityLaser.ShootAngle) == "function" then
                local diff = foe.Position - pos
                local angle = math.deg(math.atan(diff.Y, diff.X))
                local okBeam, beam = pcall(EntityLaser.ShootAngle, elecVar, pos, angle, 8, Vector(0, 0), owner)
                if okBeam and beam ~= nil then
                    beam.DisableFollowParent = true
                    beam.CollisionDamage = 0
                    if type(beam.SetMaxDistance) == "function" then
                        pcall(beam.SetMaxDistance, beam, math.max(16, d))
                    end
                    if type(beam.RecalculateSamplesNextUpdate) == "function" then
                        pcall(beam.RecalculateSamplesNextUpdate, beam)
                    end
                end
            end
            dealMutationDamage(foe, baseDmg * ARC_DMG_MULT, owner, now)
        end
    elseif mutation == "frost" then
        local ownerRef = utils.MakeEntityRef(owner)
        if type(target.AddFreeze) == "function" then
            pcall(target.AddFreeze, target, ownerRef, FROST_FREEZE_FRAMES)
        end
        if type(target.AddSlowing) == "function" then
            local iceCol = (Color ~= nil) and Color(0.6, 0.9, 1.0, 1.0) or nil
            pcall(target.AddSlowing, target, ownerRef, FROST_SLOW_FRAMES, 0.55, iceCol)
        end
        if EntityFlag ~= nil and EntityFlag.FLAG_ICE ~= nil and type(target.AddEntityFlags) == "function" then
            pcall(target.AddEntityFlags, target, EntityFlag.FLAG_ICE)
        end
        dealMutationDamage(target, baseDmg * FROST_DMG_MULT, owner, now)
    elseif mutation == "split" then
        local baseAngle = (now * 23) % 360
        for k = 0, SPLIT_TEAR_COUNT - 1 do
            local deg = baseAngle + k * (360 / SPLIT_TEAR_COUNT)
            local dir = (Vector ~= nil and type(Vector.FromAngle) == "function")
                and Vector.FromAngle(deg)
                or Vector(math.cos(math.rad(deg)), math.sin(math.rad(deg)))
            local tear = utils.SafeSpawnTear(owner, 0, pos, dir * 9.5, baseDmg * SPLIT_DMG_MULT, 0.85)
            if tear ~= nil then
                if TearFlags ~= nil and TearFlags.TEAR_HOMING ~= nil then
                    utils.AddTearFlag(tear, TearFlags.TEAR_HOMING)
                end
                local td = getEntityData(tear)
                if td ~= nil then
                    td.ApexLocustSplit = true
                end
            end
        end
    elseif mutation == "laser" then
        local origin = locust.Position or owner.Position or pos
        local diff = pos - origin
        local dist = origin:Distance(pos)
        local angle = (diff:LengthSquared() > 1) and math.deg(math.atan(diff.Y, diff.X)) or 0
        if EntityLaser ~= nil and type(EntityLaser.ShootAngle) == "function" then
            local beamVar = (LaserVariant ~= nil and LaserVariant.THIN_RED) or 2
            local okBeam, beam = pcall(EntityLaser.ShootAngle, beamVar, origin, angle, 10, Vector(0, 0), owner)
            if okBeam and beam ~= nil then
                beam.DisableFollowParent = true
                beam.CollisionDamage = 0
                if type(beam.SetMaxDistance) == "function" then
                    pcall(beam.SetMaxDistance, beam, math.max(16, dist))
                end
                if TearFlags ~= nil and TearFlags.TEAR_HOMING ~= nil and type(beam.AddTearFlags) == "function" then
                    pcall(beam.AddTearFlags, beam, TearFlags.TEAR_HOMING)
                end
                if Color ~= nil then
                    beam.Color = Color(0.9, 0.35, 1.0, 1.0, 0.2, 0.0, 0.25)
                end
                if type(beam.RecalculateSamplesNextUpdate) == "function" then
                    pcall(beam.RecalculateSamplesNextUpdate, beam)
                end
            end
        end
        dealMutationDamage(target, baseDmg * LASER_DMG_MULT, owner, now)
    end
    inLocustMutation = false
end

local function createAbyssLocust(owner, subType, pos)
    if owner == nil then
        return nil
    end
    local spawnPos = pos or owner.Position or Vector(320, 280)
    if type(owner.AddLocust) == "function" then
        capturingAddLocust = true
        capturedAddLocust = nil
        local okAdd, loc = pcall(owner.AddLocust, owner, subType or 0, spawnPos)
        local captured = capturedAddLocust
        capturingAddLocust = false
        capturedAddLocust = nil
        if okAdd then
            -- Real REPENTOGON EntityPlayer:AddLocust returns void (nil) on both 1.0.12e and Rep+;
            -- never fall through to Isaac.Spawn when AddLocust succeeded or it would double-spawn.
            if loc ~= nil then
                return (type(loc.ToFamiliar) == "function" and loc:ToFamiliar()) or loc
            end
            return captured
        end
    end
    if Isaac ~= nil and type(Isaac.Spawn) == "function" then
        local okSpawn, ent = pcall(Isaac.Spawn, EntityType.ENTITY_FAMILIAR, getLocustVariant(), subType or 0, spawnPos, Vector(0, 0), owner)
        if okSpawn and ent ~= nil then
            local fam = (type(ent.ToFamiliar) == "function" and ent:ToFamiliar()) or ent
            fam.Player = owner
            fam.SpawnerEntity = owner
            return fam
        end
    end
    return nil
end

local function spawnWorkerLocust(owner, pos)
    if owner == nil then
        return nil
    end
    spawningWorkerLocust = true
    local fam = createAbyssLocust(owner, 0, pos)
    spawningWorkerLocust = false
    if fam == nil then
        return nil
    end
    if Vector ~= nil then
        fam.SpriteScale = Vector(0.85, 0.85)
    end
    local d = getEntityData(fam)
    if d ~= nil then
        d.ApexWorkerLocust = true
    end
    local rData = getOrInitRelicData(owner)
    if fam.InitSeed ~= nil then
        rData.workerSeeds[tostring(fam.InitSeed)] = true
    end
    return fam
end

local function countPermanentSubZeroLocusts(owner, rData)
    if owner == nil or Isaac == nil or type(Isaac.FindByType) ~= "function" then
        return 0
    end
    local list = Isaac.FindByType(EntityType.ENTITY_FAMILIAR, getLocustVariant()) or {}
    local count = 0
    for i = 1, #list do
        local loc = list[i]
        if loc ~= nil and (type(loc.Exists) ~= "function" or loc:Exists()) then
            if isSameEntity(getUtils().ResolveOwnerPlayer(loc), owner) and (loc.SubType or 0) == 0 then
                local d = getEntityData(loc)
                local seedKey = (loc.InitSeed ~= nil) and tostring(loc.InitSeed) or nil
                local isWorker = (d ~= nil and d.ApexWorkerLocust == true)
                    or (seedKey ~= nil and rData.workerSeeds[seedKey] == true)
                if not isWorker then
                    count = count + 1
                end
            end
        end
    end
    return count
end

local function reconcileLiveWorkersAndPrune(owner)
    if owner == nil or Isaac == nil or type(Isaac.FindByType) ~= "function" then
        return 0
    end
    local rData = getOrInitRelicData(owner)
    local desired = math.min(MAX_FLOOR_WORKERS, rData.floorWorkerCount or 0)
    local list = Isaac.FindByType(EntityType.ENTITY_FAMILIAR, getLocustVariant()) or {}
    local taggedWorkers = 0
    local adoptableSubZero = {}
    local aliveSeeds = {}

    for i = 1, #list do
        local loc = list[i]
        if loc ~= nil and (type(loc.Exists) ~= "function" or loc:Exists()) then
            if isSameEntity(getUtils().ResolveOwnerPlayer(loc), owner) then
                local seedKey = (loc.InitSeed ~= nil) and tostring(loc.InitSeed) or nil
                if seedKey ~= nil then
                    aliveSeeds[seedKey] = true
                end
                local d = getEntityData(loc)
                local isTagged = (d ~= nil and d.ApexWorkerLocust == true)
                    or (seedKey ~= nil and rData.workerSeeds[seedKey] == true)
                if isTagged then
                    if d ~= nil then
                        d.ApexWorkerLocust = true
                    end
                    taggedWorkers = taggedWorkers + 1
                elseif (loc.SubType or 0) == 0 and (d == nil or d.ApexLocustMutation == nil) then
                    adoptableSubZero[#adoptableSubZero + 1] = loc
                end
            end
        end
    end

    -- After Save & Continue, reconstructed familiars may have brand-new InitSeeds and empty GetData:
    -- preserve permanent SubType == 0 locusts (e.g. T. Apollyon's starting locust) and adopt ONLY excess ones.
    local newWorkerSeeds = {}
    for i = 1, #list do
        local loc = list[i]
        if loc ~= nil and (type(loc.Exists) ~= "function" or loc:Exists()) then
            if isSameEntity(getUtils().ResolveOwnerPlayer(loc), owner) then
                local d = getEntityData(loc)
                if d ~= nil and d.ApexWorkerLocust == true and loc.InitSeed ~= nil then
                    newWorkerSeeds[tostring(loc.InitSeed)] = true
                end
            end
        end
    end
    local excessAdoptable = math.max(0, #adoptableSubZero - (rData.permSubZeroCount or 0))
    local adoptStart = #adoptableSubZero - excessAdoptable + 1
    local idx = adoptStart
    while taggedWorkers < desired and idx <= #adoptableSubZero do
        local loc = adoptableSubZero[idx]
        idx = idx + 1
        local d = getEntityData(loc)
        if d ~= nil then
            d.ApexWorkerLocust = true
        end
        if Vector ~= nil then
            loc.SpriteScale = Vector(0.85, 0.85)
        end
        if loc.InitSeed ~= nil then
            newWorkerSeeds[tostring(loc.InitSeed)] = true
        end
        taggedWorkers = taggedWorkers + 1
    end
    rData.workerSeeds = newWorkerSeeds

    -- Prune dead locust seeds from rData.mutations to keep save payload bounded.
    for sk in pairs(rData.mutations) do
        if not aliveSeeds[sk] then
            rData.mutations[sk] = nil
        end
    end
    return taggedWorkers
end

local function purgeAllFloorWorkers()
    local game = getGame()
    if game and type(game.GetNumPlayers) == "function" and type(game.GetPlayer) == "function" then
        local numP = game:GetNumPlayers()
        for i = 0, numP - 1 do
            local p = game:GetPlayer(i)
            if hasPlague(p) then
                local rData = getOrInitRelicData(p)
                local list = (Isaac ~= nil and type(Isaac.FindByType) == "function")
                    and (Isaac.FindByType(EntityType.ENTITY_FAMILIAR, getLocustVariant()) or {})
                    or {}
                for j = 1, #list do
                    local loc = list[j]
                    if loc ~= nil and (type(loc.Exists) ~= "function" or loc:Exists()) then
                        if isSameEntity(getUtils().ResolveOwnerPlayer(loc), p) then
                            local d = getEntityData(loc)
                            local seedKey = (loc.InitSeed ~= nil) and tostring(loc.InitSeed) or nil
                            if (d ~= nil and d.ApexWorkerLocust == true) or (seedKey ~= nil and rData.workerSeeds[seedKey] == true) then
                                if type(loc.Remove) == "function" then
                                    pcall(loc.Remove, loc)
                                end
                            end
                        end
                    end
                end
                rData.floorWorkerCount = 0
                rData.workerSeeds = {}
            end
        end
    end
end

local function resetRuntimeState()
    activeAbyssSlotKey = nil
    activeAbyssPlayer = nil
    activeAbyssFrame = -999
    processedAbyssPickups = {}
    pendingMutationsBySlot = {}
    lastProcFrameByLocust = {}
    lastLocustHitByEnemy = {}
    countedKills = {}
    sessionWorkersReconciled = {}
    spawningWorkerLocust = false
    capturingAddLocust = false
    capturedAddLocust = nil
    inLocustMutation = false
end

local function onPreUseAbyss(_, _itemId, _rng, player)
    if player == nil then
        return nil
    end
    -- Record caster even for non-holders so co-op Abyss casts never hijack another player's Plague.
    activeAbyssPlayer = player
    activeAbyssSlotKey = getSlotKey(player)
    activeAbyssFrame = getFrameCount()
    return nil
end

local function onUseAbyss(_, _itemId, _rng, player)
    if player == nil then
        return nil
    end
    activeAbyssPlayer = player
    activeAbyssSlotKey = getSlotKey(player)
    activeAbyssFrame = getFrameCount()
    return nil
end

local function onPrePickupVoidedAbyss(_, pickup)
    if pickup == nil or pickup.Variant ~= PickupVariant.PICKUP_COLLECTIBLE then
        return nil
    end
    if type(pickup.SubType) ~= "number" or pickup.SubType <= 0 then
        return nil
    end
    local caster = resolveAbyssCaster()
    if caster == nil then
        return nil
    end
    local utils = getUtils()
    local pkKey = utils.GetEntityKey(pickup)
    if processedAbyssPickups[pkKey] then
        return nil
    end
    processedAbyssPickups[pkKey] = true

    local sk = getSlotKey(caster)
    local quality = getCompat().GetItemQuality(pickup.SubType)
    local total = getTotalLocustsForQuality(quality)
    local extra = math.max(0, total - 1)
    local baseSeed = (isFinite(pickup.InitSeed) and pickup.InitSeed > 0) and math.floor(pickup.InitSeed) or (getFrameCount() + 101)

    local queue = pendingMutationsBySlot[sk]
    if type(queue) ~= "table" then
        queue = {}
        pendingMutationsBySlot[sk] = queue
    end
    for i = 1, total do
        queue[#queue + 1] = rollMutation(baseSeed + i * 37)
    end

    local spawnPos = pickup.Position or caster.Position or Vector(320, 280)
    for i = 1, extra do
        local offset = Vector((i % 2 == 0 and 12 or -12), (i * 8) - 8)
        local fam = createAbyssLocust(caster, pickup.SubType, spawnPos + offset)
        if fam ~= nil and PlagueOfTheAbyss.GetLocustMutation(fam) == nil and #queue > 0 then
            local m = table.remove(queue, 1)
            PlagueOfTheAbyss.AssignLocustMutation(caster, fam, m)
        end
    end
    return nil
end

local function onFamiliarInit(_, familiar)
    if familiar == nil or familiar.Variant ~= getLocustVariant() then
        return
    end
    local owner = isOwnedAbyssLocust(familiar)
    if owner == nil then
        return
    end
    if capturingAddLocust then
        capturedAddLocust = familiar
    end
    local d = getEntityData(familiar)
    if spawningWorkerLocust then
        if Vector ~= nil then
            familiar.SpriteScale = Vector(0.85, 0.85)
        end
        if d ~= nil then
            d.ApexWorkerLocust = true
        end
        if familiar.InitSeed ~= nil then
            local rData = getOrInitRelicData(owner)
            rData.workerSeeds[tostring(familiar.InitSeed)] = true
        end
        return
    end
    if d ~= nil and d.ApexWorkerLocust == true then
        return
    end
    local existing = PlagueOfTheAbyss.GetLocustMutation(familiar)
    if existing ~= nil then
        applyMutationVisual(familiar, existing)
        return
    end
    local sk = getSlotKey(owner)
    local queue = pendingMutationsBySlot[sk]
    if type(queue) == "table" and #queue > 0 then
        local m = table.remove(queue, 1)
        PlagueOfTheAbyss.AssignLocustMutation(owner, familiar, m)
    end
end

local function onPostEntityTakeDmg(_, entity, _amount, _flags, source)
    if inLocustMutation or entity == nil or source == nil or source.Entity == nil then
        return
    end
    if not getUtils().IsHostileEnemy(entity) then
        return
    end
    local owner = isOwnedAbyssLocust(source.Entity)
    if owner == nil then
        return
    end
    local now = getFrameCount()
    markLocustAttribution(entity, owner, now)
    local mut = PlagueOfTheAbyss.GetLocustMutation(source.Entity)
    if mut ~= nil then
        triggerCalamityMutation(owner, source.Entity, entity, mut)
    end
end

local function onPostFamiliarCollision(_, familiar, collider)
    if inLocustMutation or familiar == nil or collider == nil then
        return
    end
    local owner = isOwnedAbyssLocust(familiar)
    if owner == nil or not getUtils().IsHostileEnemy(collider) then
        return
    end
    local now = getFrameCount()
    markLocustAttribution(collider, owner, now)
    local mut = PlagueOfTheAbyss.GetLocustMutation(familiar)
    if mut ~= nil then
        triggerCalamityMutation(owner, familiar, collider, mut)
    end
end

local function onPostEntityKill(_, entity)
    if entity == nil or type(entity.ToNPC) ~= "function" then
        return
    end
    local npc = entity:ToNPC()
    if npc == nil then
        return
    end
    if EntityFlag ~= nil and EntityFlag.FLAG_FRIENDLY ~= nil and type(npc.HasEntityFlags) == "function" then
        local okF, friendly = pcall(npc.HasEntityFlags, npc, EntityFlag.FLAG_FRIENDLY)
        if okF and friendly == true then
            return
        end
    end
    local utils = getUtils()
    local eKey = utils.GetEntityKey(npc)
    if countedKills[eKey] then
        return
    end
    local attr = lastLocustHitByEnemy[eKey]
    if attr == nil or attr.owner == nil then
        return
    end
    local now = getFrameCount()
    if (now - (attr.frame or -999)) > KILL_ATTRIBUTION_WINDOW then
        return
    end
    if not hasPlague(attr.owner) then
        return
    end

    countedKills[eKey] = true
    lastLocustHitByEnemy[eKey] = nil
    local rData = getOrInitRelicData(attr.owner)
    rData.locustKillCounter = rData.locustKillCounter + 1
    while rData.locustKillCounter >= KILLS_PER_WORKER do
        rData.locustKillCounter = rData.locustKillCounter - KILLS_PER_WORKER
        if rData.floorWorkerCount < MAX_FLOOR_WORKERS then
            -- Snapshot baseline permanent SubType == 0 locusts before hatching workers.
            rData.permSubZeroCount = countPermanentSubZeroLocusts(attr.owner, rData)
            rData.floorWorkerCount = rData.floorWorkerCount + 1
            spawnWorkerLocust(attr.owner, npc.Position or attr.owner.Position)
            if SoundEffect ~= nil and SoundEffect.SOUND_SUMMON_POOF ~= nil then
                utils.PlaySound(SoundEffect.SOUND_SUMMON_POOF, 0.65, 1.25)
            end
        end
    end
end

local function onPostPeffectUpdate(_, player)
    if not hasPlague(player) then
        return
    end
    local sk = getSlotKey(player)
    if sessionWorkersReconciled[sk] == true then
        return
    end
    sessionWorkersReconciled[sk] = true
    local rData = getOrInitRelicData(player)
    local desired = math.min(MAX_FLOOR_WORKERS, rData.floorWorkerCount or 0)
    local live = reconcileLiveWorkersAndPrune(player)
    for _ = live + 1, desired do
        spawnWorkerLocust(player, player.Position)
    end
end

local function onPostNewRoom()
    processedAbyssPickups = {}
    lastProcFrameByLocust = {}
    lastLocustHitByEnemy = {}
    countedKills = {}
    inLocustMutation = false
end

local function onPostNewLevel()
    -- Guard against Continue startup order (MC_POST_NEW_LEVEL fires BEFORE MC_POST_GAME_STARTED(true)).
    if not gameStarted then
        return
    end
    purgeAllFloorWorkers()
    sessionWorkersReconciled = {}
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
    if CollectibleType ~= nil and CollectibleType.COLLECTIBLE_ABYSS ~= nil then
        mod:RemoveCallback(ModCallbacks.MC_PRE_USE_ITEM, onPreUseAbyss)
        mod:RemoveCallback(ModCallbacks.MC_USE_ITEM, onUseAbyss)
    end
    if hasCallback("MC_PRE_PICKUP_VOIDED_ABYSS") then
        mod:RemoveCallback(ModCallbacks.MC_PRE_PICKUP_VOIDED_ABYSS, onPrePickupVoidedAbyss)
    end
    mod:RemoveCallback(ModCallbacks.MC_FAMILIAR_INIT, onFamiliarInit)
    if hasCallback("MC_POST_ENTITY_TAKE_DMG") then
        mod:RemoveCallback(ModCallbacks.MC_POST_ENTITY_TAKE_DMG, onPostEntityTakeDmg)
    end
    if hasCallback("MC_POST_FAMILIAR_COLLISION") then
        mod:RemoveCallback(ModCallbacks.MC_POST_FAMILIAR_COLLISION, onPostFamiliarCollision)
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_ENTITY_KILL, onPostEntityKill)
    mod:RemoveCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    mod:RemoveCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    mod:RemoveCallback(ModCallbacks.MC_POST_NEW_LEVEL, onPostNewLevel)
    mod:RemoveCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    mod:RemoveCallback(ModCallbacks.MC_PRE_GAME_EXIT, onPreGameExit)
end

function PlagueOfTheAbyss.Init(mod, ctx)
    if modRef ~= nil then
        unregisterCallbacks(modRef)
    end

    modRef = mod
    CompatRef = (ctx and ctx.Compat) or defaultCompat
    RegistryRef = (ctx and ctx.Registry) or nil
    SaveManagerRef = (ctx and ctx.SaveManager) or nil
    UtilsRef = (ctx and ctx.Utils) or defaultUtils

    gameStarted = false
    fallbackRelicData = {}
    resetRuntimeState()

    if not modRef or type(modRef.AddCallback) ~= "function" then
        return
    end

    if CollectibleType ~= nil and CollectibleType.COLLECTIBLE_ABYSS ~= nil then
        modRef:AddCallback(ModCallbacks.MC_PRE_USE_ITEM, onPreUseAbyss, CollectibleType.COLLECTIBLE_ABYSS)
        modRef:AddCallback(ModCallbacks.MC_USE_ITEM, onUseAbyss, CollectibleType.COLLECTIBLE_ABYSS)
    end
    if hasCallback("MC_PRE_PICKUP_VOIDED_ABYSS") then
        if type(modRef.AddPriorityCallback) == "function" then
            local late = (CallbackPriority ~= nil and CallbackPriority.LATE) or 100
            modRef:AddPriorityCallback(ModCallbacks.MC_PRE_PICKUP_VOIDED_ABYSS, late, onPrePickupVoidedAbyss, PickupVariant.PICKUP_COLLECTIBLE)
        else
            modRef:AddCallback(ModCallbacks.MC_PRE_PICKUP_VOIDED_ABYSS, onPrePickupVoidedAbyss, PickupVariant.PICKUP_COLLECTIBLE)
        end
    end
    modRef:AddCallback(ModCallbacks.MC_FAMILIAR_INIT, onFamiliarInit, getLocustVariant())
    if hasCallback("MC_POST_ENTITY_TAKE_DMG") then
        modRef:AddCallback(ModCallbacks.MC_POST_ENTITY_TAKE_DMG, onPostEntityTakeDmg)
    end
    if hasCallback("MC_POST_FAMILIAR_COLLISION") then
        modRef:AddCallback(ModCallbacks.MC_POST_FAMILIAR_COLLISION, onPostFamiliarCollision, getLocustVariant())
    end
    modRef:AddCallback(ModCallbacks.MC_POST_ENTITY_KILL, onPostEntityKill)
    modRef:AddCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_LEVEL, onPostNewLevel)
    modRef:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    modRef:AddCallback(ModCallbacks.MC_PRE_GAME_EXIT, onPreGameExit)
end

return PlagueOfTheAbyss
