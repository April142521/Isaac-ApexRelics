-- Shared entity, combat, tears, rendering, and audio helpers for Apex Relics modules.

local defaultRegistry = require("scripts.core.registry")

local Utils = {}

local MIN_MAX_FIRE_DELAY = -0.75
local DEFAULT_MAX_FIRE_DELAY = 10
local AIRBORNE_TEAR_HEIGHT = -23.75
local RENDER_WATER_REFLECT_FALLBACK = 5

local function isFinite(n)
    return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

local function hasEntityFlag(entity, flag)
    if entity == nil or type(flag) ~= "number" then
        return false
    end
    if type(entity.HasEntityFlags) == "function" then
        local ok, has = pcall(entity.HasEntityFlags, entity, flag)
        if ok and has == true then
            return true
        end
        if ok and has == false then
            return false
        end
    end
    local okField, mask = pcall(function()
        return entity.EntityFlags
    end)
    if okField and type(mask) == "number" then
        return (mask & flag) == flag
    end
    return false
end

local function hasProjectileFlag(proj, flag)
    if proj == nil or type(flag) ~= "number" then
        return false
    end
    if type(proj.HasProjectileFlags) == "function" then
        local ok, has = pcall(proj.HasProjectileFlags, proj, flag)
        if ok and has == true then
            return true
        end
        if ok and has == false then
            return false
        end
    end
    local okField, mask = pcall(function()
        return proj.ProjectileFlags
    end)
    if okField and type(mask) == "number" then
        return (mask & flag) == flag
    end
    return false
end

local function isEntityAlive(entity)
    if entity == nil then
        return false
    end
    if type(entity.Exists) == "function" then
        local okExists, exists = pcall(entity.Exists, entity)
        if not okExists or exists ~= true then
            return false
        end
    end
    if type(entity.IsDead) == "function" then
        local okDead, dead = pcall(entity.IsDead, entity)
        if okDead and dead == true then
            return false
        end
    end
    return true
end

function Utils.GetPtrHash(entity)
    if entity == nil then
        return 0
    end
    if type(_G.GetPtrHash) == "function" then
        local ok, hash = pcall(_G.GetPtrHash, entity)
        if ok and (type(hash) == "number" or type(hash) == "string") then
            return hash
        end
    end
    local okIdx, idx = pcall(function()
        return entity.Index
    end)
    if okIdx and type(idx) == "number" then
        return idx
    end
    return 0
end

function Utils.GetEntityKey(entity)
    if entity == nil then
        return "0:0"
    end
    local hash = Utils.GetPtrHash(entity)
    local okSeed, initSeed = pcall(function()
        return entity.InitSeed
    end)
    local seed = (okSeed and type(initSeed) == "number") and initSeed or 0
    return tostring(hash) .. ":" .. tostring(seed)
end

-- Construct a real Isaac EntityRef safely (LuaBridge exposes EntityRef as a callable table, not a function).
function Utils.MakeEntityRef(entity)
    if entity ~= nil and _G.EntityRef ~= nil then
        local ok, ref = pcall(_G.EntityRef, entity)
        if ok and ref ~= nil then
            return ref
        end
    end
    return { Entity = entity }
end

function Utils.IsHostileEnemy(entity)
    if not isEntityAlive(entity) or type(entity.ToNPC) ~= "function" then
        return false
    end
    local okNpc, npc = pcall(entity.ToNPC, entity)
    if not okNpc or npc == nil then
        return false
    end
    if EntityFlag ~= nil and EntityFlag.FLAG_FRIENDLY ~= nil and hasEntityFlag(npc, EntityFlag.FLAG_FRIENDLY) then
        return false
    end
    if type(npc.IsActiveEnemy) == "function" then
        local okActive, active = pcall(npc.IsActiveEnemy, npc, false)
        if not okActive or active ~= true then
            return false
        end
    end
    if type(npc.IsVulnerableEnemy) == "function" then
        local okVuln, vuln = pcall(npc.IsVulnerableEnemy, npc)
        if not okVuln or vuln ~= true then
            return false
        end
    end
    return true
end

function Utils.ClearEnemyProjectiles(center, radius)
    if center == nil or not isFinite(radius) or radius < 0 then
        return 0
    end
    if Isaac == nil or type(Isaac.GetRoomEntities) ~= "function" then
        return 0
    end
    local okList, list = pcall(Isaac.GetRoomEntities)
    if not okList or type(list) ~= "table" then
        return 0
    end

    local snapshot = {}
    for i = 1, #list do
        snapshot[i] = list[i]
    end

    local projType = (EntityType ~= nil and EntityType.ENTITY_PROJECTILE ~= nil) and EntityType.ENTITY_PROJECTILE or 9
    local friendlyFlag = EntityFlag ~= nil and EntityFlag.FLAG_FRIENDLY or nil
    local cantHitFlag = ProjectileFlags ~= nil and ProjectileFlags.CANT_HIT_PLAYER or nil
    local removed = 0

    for i = 1, #snapshot do
        local ent = snapshot[i]
        if isEntityAlive(ent) then
            local okType, eType = pcall(function()
                return ent.Type
            end)
            if okType and eType == projType then
                local proj = ent
                if type(ent.ToProjectile) == "function" then
                    local okProj, casted = pcall(ent.ToProjectile, ent)
                    if okProj and casted ~= nil then
                        proj = casted
                    end
                end

                local skip = false
                if friendlyFlag ~= nil and hasEntityFlag(proj, friendlyFlag) then
                    skip = true
                elseif cantHitFlag ~= nil and hasProjectileFlag(proj, cantHitFlag) then
                    skip = true
                end

                if not skip then
                    local okPos, pos = pcall(function()
                        return proj.Position
                    end)
                    if okPos and pos ~= nil and type(pos.Distance) == "function" then
                        local okDist, dist = pcall(pos.Distance, pos, center)
                        if okDist and isFinite(dist) and dist <= radius and type(proj.Remove) == "function" then
                            local okRem = pcall(proj.Remove, proj)
                            if okRem then
                                removed = removed + 1
                            end
                        end
                    end
                end
            end
        end
    end

    return removed
end

function Utils.AddFlatTears(player, flatTps)
    if player == nil or not isFinite(flatTps) or flatTps <= 0 then
        return
    end
    local currentDelay = isFinite(player.MaxFireDelay) and player.MaxFireDelay or DEFAULT_MAX_FIRE_DELAY
    local currentTps = 30.0 / math.max(0.01, currentDelay + 1.0)
    local targetTps = currentTps + flatTps
    if not isFinite(targetTps) or targetTps <= 0 then
        return
    end
    local candidateDelay = math.max(MIN_MAX_FIRE_DELAY, (30.0 / targetTps) - 1.0)
    player.MaxFireDelay = math.min(currentDelay, candidateDelay)
end

function Utils.GetScreenRenderPos(room, worldPos, renderOffset)
    if Isaac == nil or type(Isaac.WorldToScreen) ~= "function" or worldPos == nil then
        return nil
    end
    local okScreen, screenPos = pcall(Isaac.WorldToScreen, worldPos)
    if not okScreen or screenPos == nil then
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
    if room ~= nil and type(room.GetRenderScrollOffset) == "function" then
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

function Utils.IsWaterReflectPass(room)
    if room == nil or type(room.GetRenderMode) ~= "function" then
        return false
    end
    local okMode, mode = pcall(room.GetRenderMode, room)
    if not okMode or type(mode) ~= "number" then
        return false
    end
    local reflectMode = (RenderMode ~= nil and type(RenderMode.RENDER_WATER_REFLECT) == "number")
        and RenderMode.RENDER_WATER_REFLECT
        or RENDER_WATER_REFLECT_FALLBACK
    return mode == reflectMode
end

function Utils.SafeSpawnTear(player, variant, pos, vel, damage, scale)
    if Isaac == nil or type(Isaac.Spawn) ~= "function" then
        return nil
    end
    local tearType = (EntityType ~= nil and EntityType.ENTITY_TEAR ~= nil) and EntityType.ENTITY_TEAR or 2
    local spawnPos = pos or Vector(0, 0)
    local spawnVel = vel or Vector(0, 0)
    local okSpawn, ent = pcall(Isaac.Spawn, tearType, variant or 0, 0, spawnPos, spawnVel, player)
    if not okSpawn or ent == nil then
        return nil
    end
    local tear = ent
    if type(ent.ToTear) == "function" then
        local okTear, casted = pcall(ent.ToTear, ent)
        if okTear and casted ~= nil then
            tear = casted
        end
    end
    tear.Height = AIRBORNE_TEAR_HEIGHT
    tear.FallingSpeed = 0
    if damage ~= nil then
        tear.CollisionDamage = damage
    end
    if scale ~= nil then
        tear.Scale = scale
    end
    return tear
end

function Utils.PlaySound(soundId, volume, pitch)
    if type(soundId) ~= "number" or soundId <= 0 or SFXManager == nil then
        return
    end
    local okSfx, sfx = pcall(SFXManager)
    if okSfx and sfx ~= nil and type(sfx.Play) == "function" then
        pcall(sfx.Play, sfx, soundId, volume or 1.0, 0, false, pitch or 1.0)
    end
end

function Utils.ResolveOwnerPlayer(entity)
    if entity == nil then
        return nil
    end
    local seen = {}
    local function walk(cur, depth)
        if cur == nil or depth > 3 or seen[cur] then
            return nil
        end
        seen[cur] = true
        if type(cur.ToPlayer) == "function" then
            local okPlayer, player = pcall(cur.ToPlayer, cur)
            if okPlayer and player ~= nil then
                return player
            end
        end
        if type(cur.ToFamiliar) == "function" then
            local okCast, fam = pcall(cur.ToFamiliar, cur)
            if okCast and fam ~= nil then
                local okFP, fp = pcall(function()
                    return fam.Player
                end)
                if okFP and fp ~= nil then
                    local resolved = walk(fp, depth + 1)
                    if resolved ~= nil then
                        return resolved
                    end
                end
            end
        end
        local okFamPlayer, famPlayer = pcall(function()
            return cur.Player
        end)
        if okFamPlayer and famPlayer ~= nil then
            local resolved = walk(famPlayer, depth + 1)
            if resolved ~= nil then
                return resolved
            end
        end
        local okSpawner, spawner = pcall(function()
            return cur.SpawnerEntity
        end)
        if okSpawner and spawner ~= nil then
            local resolved = walk(spawner, depth + 1)
            if resolved ~= nil then
                return resolved
            end
        end
        local okParent, parent = pcall(function()
            return cur.Parent
        end)
        if okParent and parent ~= nil then
            local resolved = walk(parent, depth + 1)
            if resolved ~= nil then
                return resolved
            end
        end
        return nil
    end
    return walk(entity, 0)
end

function Utils.AddTearFlag(tear, flags)
    if tear == nil or flags == nil then
        return false
    end
    if type(tear.AddTearFlags) == "function" then
        local ok = pcall(tear.AddTearFlags, tear, flags)
        if ok then
            return true
        end
    end
    local ok = pcall(function()
        if tear.TearFlags == nil then
            tear.TearFlags = flags
        else
            tear.TearFlags = tear.TearFlags | flags
        end
    end)
    return ok == true
end

function Utils.PointToSegmentDistance(p, a, b)
    if p == nil or a == nil or b == nil then
        return math.huge
    end
    local abx = (b.X or 0) - (a.X or 0)
    local aby = (b.Y or 0) - (a.Y or 0)
    local apx = (p.X or 0) - (a.X or 0)
    local apy = (p.Y or 0) - (a.Y or 0)
    local lenSq = abx * abx + aby * aby
    if lenSq <= 1e-9 then
        return math.sqrt(apx * apx + apy * apy)
    end
    local t = math.max(0.0, math.min(1.0, (apx * abx + apy * aby) / lenSq))
    local cx = (a.X or 0) + abx * t
    local cy = (a.Y or 0) + aby * t
    local dx = (p.X or 0) - cx
    local dy = (p.Y or 0) - cy
    return math.sqrt(dx * dx + dy * dy)
end

function Utils.HasRelic(player, relicKey, Registry)
    if player == nil or type(relicKey) ~= "string" or relicKey == "" then
        return false, nil
    end
    local reg = Registry or defaultRegistry
    if reg == nil or type(reg.GetByKey) ~= "function" then
        return false, nil
    end
    local def = reg.GetByKey(relicKey)
    if def == nil or type(def.itemId) ~= "number" or def.itemId <= 0 then
        return false, nil
    end
    if type(player.HasCollectible) ~= "function" then
        return false, nil
    end
    local okHas, has = pcall(player.HasCollectible, player, def.itemId)
    if okHas and has == true then
        return true, def
    end
    return false, nil
end

return Utils
