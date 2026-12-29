-- #25 Tainted Azazel Q5 Relic: Covenant of Hemoptysis (瘟疫血契)
-- Dual-version (1.0.12e & Rep+) blood-curse tracking via native
-- EntityFlag.FLAG_BRIMSTONE_MARKED, COLLECTIBLE_HEMOPTYSIS (726) casts, and
-- module-tracked curse expiry. When a non-fork player Brimstone beam hits a
-- cursed enemy, it refracts up to 3 thick forked Brimstone lasers (with
-- DisableFollowParent = true, ApexHemoptysisFork = true, extraSource guard,
-- and 15f per-target cooldown) to the nearest foes within 280px, dealing 0.85x
-- burst damage and spreading the blood curse. Killing a cursed enemy leaves a
-- 210f Corrosive Blood Mist (radius 88, max 8 per room) that ticks every 10f
-- to re-apply blood curse, poison, and 0.35x corrosive damage.

local defaultUtils = require("scripts.core.utils")

local CovenantOfHemoptysis = {
    Key = "t_azazel",
}

local CURSE_DURATION = 300
local HEMOPTYSIS_MARK_RADIUS = 140.0

local REFRACT_RADIUS = 280.0
local REFRACT_MAX_TARGETS = 3
local REFRACT_COOLDOWN = 15
local FORK_BEAM_TIMEOUT = 10
local FORK_BEAM_DMG_MULT = 1.1
local FORK_BURST_DMG_MULT = 0.85

local MIST_RADIUS = 88.0
local MIST_DURATION = 210
local MIST_TICK_INTERVAL = 10
local MIST_DMG_MULT = 0.35
local MAX_MIST_ZONES = 8

local FORK_FLAG = "ApexHemoptysisFork"
local MIST_FLAG = "ApexHemoptysisMist"

local BRIMSTONE_VARIANT_NAMES = {
    "THICK_RED",
    "THIN_RED",
    "GIANT_RED",
    "THICKER_RED",
    "BRIM_TECH",
    "THICKER_BRIM_TECH",
    "GIANT_BRIM_TECH",
}

local modRef = nil
local CompatRef = nil
local RegistryRef = nil
local SaveManagerRef = nil
local UtilsRef = defaultUtils

local gameStarted = false
local inRefraction = false
local inMistTick = false
local cursedEnemies = {}
local lastRefractFrame = {}
local mistZones = {}
local processedDeathKeys = {}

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

local function hasCovenant(player)
    if player == nil or isPuppetPlayer(player) or isCoopGhost(player) then
        return false, nil
    end
    return getUtils().HasRelic(player, CovenantOfHemoptysis.Key, RegistryRef)
end

local function cloneVec(pos)
    if pos == nil then
        return Vector(0, 0)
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

local function isForkOrChainLaser(entity)
    if entity == nil or type(entity.GetData) ~= "function" then
        return false
    end
    local ok, data = pcall(entity.GetData, entity)
    return ok and type(data) == "table" and (data[FORK_FLAG] == true or data.ApexGehennaChain == true)
end

local function isBrimstoneVariant(variant)
    if type(variant) ~= "number" or LaserVariant == nil then
        return false
    end
    for i = 1, #BRIMSTONE_VARIANT_NAMES do
        local v = LaserVariant[BRIMSTONE_VARIANT_NAMES[i]]
        if type(v) == "number" and variant == v then
            return true
        end
    end
    return false
end

local function isLaserEntity(entity)
    if entity == nil then
        return false
    end
    local laserType = (EntityType ~= nil and EntityType.ENTITY_LASER) or 7
    if entity.Type == laserType then
        return true
    end
    if type(entity.ToLaser) == "function" then
        local ok, l = pcall(entity.ToLaser, entity)
        if ok and l ~= nil then
            return true
        end
    end
    return false
end

local function hasActiveNonForkBrimstone(player)
    if Isaac == nil or type(Isaac.GetRoomEntities) ~= "function" then
        return false
    end
    local okList, list = pcall(Isaac.GetRoomEntities)
    if not okList or type(list) ~= "table" then
        return false
    end
    local utils = getUtils()
    local pKey = utils.GetEntityKey(player)
    for i = 1, #list do
        local ent = list[i]
        if isLaserEntity(ent) and not isForkOrChainLaser(ent) and isBrimstoneVariant(ent.Variant) then
            if type(ent.Exists) ~= "function" or ent:Exists() then
                local owner = utils.ResolveOwnerPlayer(ent)
                if owner ~= nil and utils.GetEntityKey(owner) == pKey then
                    return true
                end
            end
        end
    end
    return false
end

local function applyBloodCurse(npc, now)
    if npc == nil then
        return
    end
    if EntityFlag ~= nil and EntityFlag.FLAG_BRIMSTONE_MARKED ~= nil and type(npc.AddEntityFlags) == "function" then
        pcall(npc.AddEntityFlags, npc, EntityFlag.FLAG_BRIMSTONE_MARKED)
    end
    cursedEnemies[getUtils().GetEntityKey(npc)] = {
        expireFrame = now + CURSE_DURATION,
    }
end

local function isEnemyCursed(npc, now)
    if npc == nil then
        return false
    end
    if EntityFlag ~= nil and EntityFlag.FLAG_BRIMSTONE_MARKED ~= nil and type(npc.HasEntityFlags) == "function" then
        local okF, hasFlag = pcall(npc.HasEntityFlags, npc, EntityFlag.FLAG_BRIMSTONE_MARKED)
        if okF and hasFlag == true then
            cursedEnemies[getUtils().GetEntityKey(npc)] = { expireFrame = now + CURSE_DURATION }
            return true
        end
    end
    local entry = cursedEnemies[getUtils().GetEntityKey(npc)]
    if entry ~= nil and now <= (entry.expireFrame or -1) then
        return true
    end
    return false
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

local function refractFromCursedEnemy(player, hitNpc)
    if inRefraction or player == nil or hitNpc == nil then
        return false
    end
    local utils = getUtils()
    local now = getFrameCount()
    if not isEnemyCursed(hitNpc, now) then
        return false
    end

    local hitKey = utils.GetEntityKey(hitNpc)
    if now < (lastRefractFrame[hitKey] or -999) + REFRACT_COOLDOWN then
        return false
    end

    local hitPos = cloneVec(hitNpc.Position)
    local foes = snapshotHostileEnemies()
    local candidates = {}
    for i = 1, #foes do
        local foe = foes[i]
        local fKey = utils.GetEntityKey(foe)
        if fKey ~= hitKey and foe.Position ~= nil then
            local dist = foe.Position:Distance(hitPos)
            if dist <= REFRACT_RADIUS then
                candidates[#candidates + 1] = { entity = foe, dist = dist }
            end
        end
    end
    if #candidates == 0 then
        return false
    end

    table.sort(candidates, function(a, b)
        return a.dist < b.dist
    end)

    lastRefractFrame[hitKey] = now
    local count = math.min(REFRACT_MAX_TARGETS, #candidates)
    local baseDmg = math.max(1.0, isFinite(player.Damage) and player.Damage or 3.5)
    local forkDmg = baseDmg * FORK_BEAM_DMG_MULT
    local burstDmg = baseDmg * FORK_BURST_DMG_MULT
    local thickRed = (LaserVariant ~= nil and LaserVariant.THICK_RED) or 1
    local laserFlag = (DamageFlag ~= nil and DamageFlag.DAMAGE_LASER) or 0
    local zeroVec = (Vector ~= nil and Vector.Zero) or Vector(0, 0)
    local srcRef = makeEntityRef(player)

    inRefraction = true
    pcall(function()
        for i = 1, count do
            local target = candidates[i].entity
            local dist = candidates[i].dist
            local dx = (target.Position.X or 0) - hitPos.X
            local dy = (target.Position.Y or 0) - hitPos.Y
            local angle = math.deg(math.atan(dy, dx))

            if EntityLaser ~= nil and type(EntityLaser.ShootAngle) == "function" then
                local okBeam, beam = pcall(
                    EntityLaser.ShootAngle,
                    thickRed,
                    hitPos,
                    angle,
                    FORK_BEAM_TIMEOUT,
                    zeroVec,
                    player
                )
                if okBeam and beam ~= nil then
                    pcall(function()
                        beam.DisableFollowParent = true
                        beam.Position = cloneVec(hitPos)
                        beam.ParentOffset = zeroVec
                        if type(beam.SetMaxDistance) == "function" then
                            beam:SetMaxDistance(dist + 16.0)
                        else
                            beam.MaxDistance = dist + 16.0
                        end
                        if type(beam.RecalculateSamplesNextUpdate) == "function" then
                            beam:RecalculateSamplesNextUpdate()
                        end
                        beam.CollisionDamage = forkDmg
                    end)
                    if type(beam.GetData) == "function" then
                        local okD, d = pcall(beam.GetData, beam)
                        if okD and type(d) == "table" then
                            d[FORK_FLAG] = true
                        end
                    end
                end
            end

            applyBloodCurse(target, now)
            if type(target.TakeDamage) == "function" then
                pcall(target.TakeDamage, target, burstDmg, laserFlag, srcRef, 0)
            end
        end
    end)
    inRefraction = false

    if SoundEffect ~= nil and SoundEffect.SOUND_BLOOD_LASER ~= nil then
        utils.PlaySound(SoundEffect.SOUND_BLOOD_LASER, 0.7, 1.2)
    end
    return true
end

local function spawnBloodMist(pos, owner, now)
    if #mistZones >= MAX_MIST_ZONES then
        table.remove(mistZones, 1)
    end
    local zonePos = cloneVec(pos)
    mistZones[#mistZones + 1] = {
        pos = zonePos,
        owner = owner,
        expireFrame = now + MIST_DURATION,
        lastTickFrame = now,
    }

    if Isaac ~= nil and type(Isaac.Spawn) == "function" and EffectVariant ~= nil then
        -- Use strictly non-damaging visual MIST (138) / BLOOD_SPLAT (7), never damaging SMOKE_CLOUD (141).
        local mistVar = EffectVariant.MIST or EffectVariant.BLOOD_SPLAT
        if mistVar ~= nil then
            local ok, eff = pcall(Isaac.Spawn, EntityType.ENTITY_EFFECT, mistVar, 0, zonePos, Vector(0, 0), owner)
            if ok and eff ~= nil then
                pcall(function()
                    if type(eff.SetTimeout) == "function" then
                        eff:SetTimeout(MIST_DURATION)
                    else
                        eff.Timeout = MIST_DURATION
                    end
                    eff.Color = Color(0.85, 0.15, 0.2, 0.85, 0.1, 0, 0)
                end)
                if type(eff.GetData) == "function" then
                    local okD, d = pcall(eff.GetData, eff)
                    if okD and type(d) == "table" then
                        d[MIST_FLAG] = true
                        d.ApexReactionVfx = true
                    end
                end
            end
        end
    end
end

local function findNearestHolder(pos)
    local game = getGame()
    if not game or type(game.GetNumPlayers) ~= "function" or type(game.GetPlayer) ~= "function" then
        return nil
    end
    local best = nil
    local bestDist = math.huge
    local num = game:GetNumPlayers()
    for i = 0, num - 1 do
        local p = game:GetPlayer(i)
        if hasCovenant(p) then
            local d = (pos ~= nil and p.Position ~= nil) and p.Position:Distance(pos) or 0
            if d < bestDist then
                bestDist = d
                best = p
            end
        end
    end
    return best
end

local function resetRoomState()
    inRefraction = false
    inMistTick = false
    cursedEnemies = {}
    lastRefractFrame = {}
    mistZones = {}
    processedDeathKeys = {}
end

-- Pure testable helpers

function CovenantOfHemoptysis.GetMistCount()
    local now = getFrameCount()
    local count = 0
    for i = 1, #mistZones do
        if now <= (mistZones[i].expireFrame or -1) then
            count = count + 1
        end
    end
    return count
end

-- Callbacks

local function onPostGameStarted()
    gameStarted = true
    resetRoomState()
end

local function onPreGameExit()
    gameStarted = false
    resetRoomState()
end

local function onPreChangeRoom()
    resetRoomState()
end

local function onPostNewRoom()
    resetRoomState()
end

local function onPostBrimstoneSneeze(_, player)
    if not hasCovenant(player) then
        return
    end
    local now = getFrameCount()
    local center = player.Position or Vector(320, 280)
    local foes = snapshotHostileEnemies()
    for i = 1, #foes do
        local foe = foes[i]
        if foe.Position ~= nil and foe.Position:Distance(center) <= HEMOPTYSIS_MARK_RADIUS then
            applyBloodCurse(foe, now)
        end
    end
end

local function onPostLaserCollision(_, laser, collider)
    if inRefraction or laser == nil or collider == nil or isForkOrChainLaser(laser) then
        return
    end
    if not isBrimstoneVariant(laser.Variant) then
        return
    end
    local utils = getUtils()
    if not utils.IsHostileEnemy(collider) then
        return
    end
    local owner = utils.ResolveOwnerPlayer(laser)
    if not hasCovenant(owner) then
        return
    end
    refractFromCursedEnemy(owner, collider)
end

local function onEntityTakeDmg(_, entity, _amount, damageFlags, source, _countdown, extraSource)
    if inRefraction or inMistTick or entity == nil then
        return nil
    end
    if DamageFlag == nil or DamageFlag.DAMAGE_LASER == nil then
        return nil
    end
    if type(damageFlags) ~= "number" or (damageFlags & DamageFlag.DAMAGE_LASER) == 0 then
        return nil
    end
    if source == nil or source.Entity == nil or isForkOrChainLaser(source.Entity) then
        return nil
    end

    local extraEnt = nil
    if extraSource ~= nil then
        local okRef, refEnt = pcall(function()
            return extraSource.Entity
        end)
        extraEnt = (okRef and refEnt ~= nil) and refEnt or extraSource
        if isForkOrChainLaser(extraEnt) then
            return nil
        end
    end

    local utils = getUtils()
    if not utils.IsHostileEnemy(entity) then
        return nil
    end

    local owner = nil
    if isLaserEntity(source.Entity) then
        if not isBrimstoneVariant(source.Entity.Variant) then
            return nil
        end
        owner = utils.ResolveOwnerPlayer(source.Entity)
    else
        owner = utils.ResolveOwnerPlayer(source.Entity)
        if owner == nil then
            return nil
        end
        if extraEnt ~= nil and isLaserEntity(extraEnt) then
            if not isBrimstoneVariant(extraEnt.Variant) then
                return nil
            end
        elseif not hasActiveNonForkBrimstone(owner) then
            return nil
        end
    end

    if not hasCovenant(owner) then
        return nil
    end

    refractFromCursedEnemy(owner, entity)
    return nil
end

local function onPostNpcDeath(_, npc)
    if npc == nil then
        return
    end
    local utils = getUtils()
    local nKey = utils.GetEntityKey(npc)
    if processedDeathKeys[nKey] then
        return
    end
    if EntityFlag ~= nil and EntityFlag.FLAG_FRIENDLY ~= nil
        and type(npc.HasEntityFlags) == "function" and npc:HasEntityFlags(EntityFlag.FLAG_FRIENDLY) then
        return
    end

    local now = getFrameCount()
    if not isEnemyCursed(npc, now) then
        return
    end
    cursedEnemies[nKey] = nil
    local holder = findNearestHolder(npc.Position)
    if holder == nil then
        return
    end
    processedDeathKeys[nKey] = true
    spawnBloodMist(npc.Position, holder, now)
end

local function onPostPeffectUpdate(_, player)
    if not hasCovenant(player) or #mistZones == 0 then
        return
    end
    local now = getFrameCount()
    local utils = getUtils()
    local pKey = utils.GetEntityKey(player)
    local baseDmg = math.max(1.0, isFinite(player.Damage) and player.Damage or 3.5)
    local mistDmg = math.max(0.8, baseDmg * MIST_DMG_MULT)
    local srcRef = makeEntityRef(player)

    local foes = nil
    for i = #mistZones, 1, -1 do
        local zone = mistZones[i]
        if now > (zone.expireFrame or -1) then
            table.remove(mistZones, i)
        elseif zone.owner == nil or utils.GetEntityKey(zone.owner) == pKey then
            if now >= (zone.lastTickFrame or -999) + MIST_TICK_INTERVAL then
                zone.lastTickFrame = now
                foes = foes or snapshotHostileEnemies()
                inMistTick = true
                pcall(function()
                    for j = 1, #foes do
                        local foe = foes[j]
                        if utils.IsHostileEnemy(foe) and foe.Position ~= nil
                            and foe.Position:Distance(zone.pos) <= MIST_RADIUS then
                            applyBloodCurse(foe, now)
                            if type(foe.AddPoison) == "function" then
                                pcall(foe.AddPoison, foe, srcRef, 30, 1.0)
                            end
                            if type(foe.TakeDamage) == "function" then
                                pcall(foe.TakeDamage, foe, mistDmg, 0, srcRef, 0)
                            end
                        end
                    end
                end)
                inMistTick = false
            end
        end
    end
end

local function unregisterCallbacks(mod)
    if not mod or type(mod.RemoveCallback) ~= "function" then
        return
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    mod:RemoveCallback(ModCallbacks.MC_PRE_GAME_EXIT, onPreGameExit)
    if hasCallback("MC_PRE_CHANGE_ROOM") then
        mod:RemoveCallback(ModCallbacks.MC_PRE_CHANGE_ROOM, onPreChangeRoom)
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    if hasCallback("MC_POST_BRIMSTONE_SNEEZE") then
        mod:RemoveCallback(ModCallbacks.MC_POST_BRIMSTONE_SNEEZE, onPostBrimstoneSneeze)
    end
    if hasCallback("MC_POST_LASER_COLLISION") then
        mod:RemoveCallback(ModCallbacks.MC_POST_LASER_COLLISION, onPostLaserCollision)
    else
        mod:RemoveCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, onEntityTakeDmg)
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_NPC_DEATH, onPostNpcDeath)
    mod:RemoveCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
end

function CovenantOfHemoptysis.Init(mod, ctx)
    if modRef ~= nil then
        unregisterCallbacks(modRef)
    end

    modRef = mod
    CompatRef = ctx and ctx.Compat or nil
    RegistryRef = ctx and ctx.Registry or nil
    SaveManagerRef = ctx and ctx.SaveManager or nil
    UtilsRef = (ctx and ctx.Utils) or defaultUtils

    gameStarted = false
    resetRoomState()

    if not modRef or type(modRef.AddCallback) ~= "function" then
        return
    end

    modRef:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    modRef:AddCallback(ModCallbacks.MC_PRE_GAME_EXIT, onPreGameExit)
    if hasCallback("MC_PRE_CHANGE_ROOM") then
        modRef:AddCallback(ModCallbacks.MC_PRE_CHANGE_ROOM, onPreChangeRoom)
    end
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    if hasCallback("MC_POST_BRIMSTONE_SNEEZE") then
        modRef:AddCallback(ModCallbacks.MC_POST_BRIMSTONE_SNEEZE, onPostBrimstoneSneeze)
    end
    -- Register onEntityTakeDmg ONLY when MC_POST_LASER_COLLISION is absent:
    -- REPENTOGON 1.0.12e main_ex.lua:1339 drops extraSource in MC_ENTITY_TAKE_DMG, which would
    -- otherwise let refracted fork beams recursively trigger refraction while primary Brimstone is active.
    if hasCallback("MC_POST_LASER_COLLISION") then
        modRef:AddCallback(ModCallbacks.MC_POST_LASER_COLLISION, onPostLaserCollision)
    else
        modRef:AddCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, onEntityTakeDmg)
    end
    modRef:AddCallback(ModCallbacks.MC_POST_NPC_DEATH, onPostNpcDeath)
    modRef:AddCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
end

return CovenantOfHemoptysis
