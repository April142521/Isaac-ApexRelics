-- #16 Bethany Q5 Relic: Codex of Seraphim (圣咏典籍)
-- Doubles Virtue Wisp (FamiliarVariant.WISP = 206) HP once per wisp. Genuine
-- combat shatter fires a homing Sacred Light retaliation beam (2.5x damage) at
-- the attacker or nearest enemy and rolls 35% to split a non-cascading
-- replacement wisp (ApexSplitWisp guard + 15f cooldown). Room/level transitions
-- and 2-to-1 Seraphim fusion removals never trigger shatter retaliation or
-- splits. At >=8 wisps, outer wisps fuse into persisted uncapped Seraphim Grand
-- Wisps (max 6) with 90f projectile-blocking micro-shields and 55f sacred spells.

local defaultUtils = require("scripts.core.utils")

local CodexOfSeraphim = {
    Key = "bethany",
}

local MAX_SERAPHIM = 6
local FUSION_WISP_THRESHOLD = 8
local FUSION_CHECK_INTERVAL = 15
local SHATTER_DMG_MULT = 2.5
local SPLIT_CHANCE = 0.35
local SPLIT_COOLDOWN = 15

local SERAPH_ORBIT_RADIUS = 76.0
local SERAPH_ANGULAR_SPEED = 0.04
local SERAPH_SHIELD_RADIUS = 34.0
local SERAPH_SHIELD_RECHARGE = 90
local SERAPH_SPELL_INTERVAL = 55
local SERAPH_SPELL_DMG_MULT = 1.6

local modRef = nil
local CompatRef = nil
local RegistryRef = nil
local SaveManagerRef = nil
local UtilsRef = defaultUtils

local gameStarted = false
local roomTransitioning = false
local transitionClearFrame = -1
local doubledWisps = {}
local lastWispAttackerKey = {}
local shatteredWisps = {}
local fusedWispKeys = {}
local splitWispKeys = {}
local lastSplitFrame = {}
local lastFusionCheckFrame = {}
local seraphShieldReadyFrame = {}
local lastSeraphSpellFrame = {}
local inSeraphimStrike = false
local fallbackRelicData = {}
local seraphSprite = nil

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

local function hasCodex(player)
    if player == nil or isPuppetPlayer(player) or isCoopGhost(player) then
        return false, nil
    end
    return getUtils().HasRelic(player, CodexOfSeraphim.Key, RegistryRef)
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
        local loaded = SaveManagerRef.GetRelicData(player, CodexOfSeraphim.Key)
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
    if not isFinite(data.seraphimCount) or data.seraphimCount < 0 then
        data.seraphimCount = 0
    else
        data.seraphimCount = math.min(MAX_SERAPHIM, math.floor(data.seraphimCount))
    end
    if type(data.doubledWispSeeds) ~= "table" then
        data.doubledWispSeeds = {}
    end
    return data
end

local function getWispVariant()
    return (FamiliarVariant ~= nil and FamiliarVariant.WISP) or 206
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

local function doubleWispHpOnce(wisp)
    if wisp == nil or wisp.Variant ~= getWispVariant() then
        return
    end
    local utils = getUtils()
    local owner = utils.ResolveOwnerPlayer(wisp)
    if not hasCodex(owner) then
        return
    end
    -- Do not latch prematurely if MC_FAMILIAR_INIT fires before engine populates MaxHitPoints > 0.
    if not isFinite(wisp.MaxHitPoints) or wisp.MaxHitPoints <= 0 then
        return
    end
    local wKey = utils.GetEntityKey(wisp)
    local seedKey = (wisp.InitSeed ~= nil) and tostring(wisp.InitSeed) or nil
    local rData = getOrInitRelicData(owner)
    local data = getEntityData(wisp)
    if doubledWisps[wKey]
        or (data ~= nil and data.ApexWispDoubled == true)
        or (seedKey ~= nil and rData.doubledWispSeeds[seedKey] == true) then
        doubledWisps[wKey] = true
        if data ~= nil then
            data.ApexWispDoubled = true
        end
        return
    end
    doubledWisps[wKey] = true
    if data ~= nil then
        data.ApexWispDoubled = true
    end
    if seedKey ~= nil then
        rData.doubledWispSeeds[seedKey] = true
    end
    wisp.MaxHitPoints = wisp.MaxHitPoints * 2.0
    if isFinite(wisp.HitPoints) and wisp.HitPoints > 0 then
        wisp.HitPoints = wisp.HitPoints * 2.0
    end
end

local function sweepHolderWisps(player)
    if player == nil or Isaac == nil or type(Isaac.FindByType) ~= "function" then
        return {}
    end
    local utils = getUtils()
    local wisps = Isaac.FindByType(EntityType.ENTITY_FAMILIAR, getWispVariant()) or {}
    local owned = {}
    local aliveSeeds = {}
    for i = 1, #wisps do
        local w = wisps[i]
        if w ~= nil and (type(w.Exists) ~= "function" or w:Exists()) then
            local data = getEntityData(w)
            local wKey = utils.GetEntityKey(w)
            if not fusedWispKeys[wKey] and (data == nil or data.ApexFusedWisp ~= true) then
                local owner = utils.ResolveOwnerPlayer(w)
                if isSameEntity(owner, player) then
                    doubleWispHpOnce(w)
                    if w.InitSeed ~= nil then
                        aliveSeeds[tostring(w.InitSeed)] = true
                    end
                    owned[#owned + 1] = w
                end
            end
        end
    end
    -- Prune dead wisp InitSeeds from persisted doubledWispSeeds to keep save payload bounded.
    local rData = getOrInitRelicData(player)
    for sk in pairs(rData.doubledWispSeeds) do
        if not aliveSeeds[sk] then
            rData.doubledWispSeeds[sk] = nil
        end
    end
    return owned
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

local function findEnemyByKey(key, foes)
    if type(key) ~= "string" then
        return nil
    end
    local utils = getUtils()
    for i = 1, #foes do
        if utils.GetEntityKey(foes[i]) == key then
            return foes[i]
        end
    end
    return nil
end

local function absorbOneHostileProjectile(center, radius)
    if center == nil or Isaac == nil or type(Isaac.GetRoomEntities) ~= "function" then
        return false
    end
    local okList, list = pcall(Isaac.GetRoomEntities)
    if not okList or type(list) ~= "table" then
        return false
    end
    local projType = (EntityType ~= nil and EntityType.ENTITY_PROJECTILE) or 9
    local friendlyFlag = EntityFlag ~= nil and EntityFlag.FLAG_FRIENDLY or nil
    local cantHitFlag = ProjectileFlags ~= nil and ProjectileFlags.CANT_HIT_PLAYER or nil

    for i = 1, #list do
        local ent = list[i]
        if ent ~= nil and ent.Type == projType and (type(ent.Exists) ~= "function" or ent:Exists()) then
            local proj = (type(ent.ToProjectile) == "function" and ent:ToProjectile()) or ent
            local skip = false
            if friendlyFlag ~= nil and type(proj.HasEntityFlags) == "function" then
                local okF, f = pcall(proj.HasEntityFlags, proj, friendlyFlag)
                if okF and f == true then skip = true end
            end
            if not skip and cantHitFlag ~= nil and type(proj.HasProjectileFlags) == "function" then
                local okC, c = pcall(proj.HasProjectileFlags, proj, cantHitFlag)
                if okC and c == true then skip = true end
            end
            if not skip and proj.Position ~= nil and proj.Position:Distance(center) <= radius
                and type(proj.Remove) == "function" then
                local okRem = pcall(proj.Remove, proj)
                if okRem then
                    return true
                end
            end
        end
    end
    return false
end

local function computeSeraphPositions(player, count, frame)
    local out = {}
    if player == nil or count <= 0 then
        return out
    end
    local basePos = player.Position or Vector(320, 280)
    local baseAngle = (frame or 0) * SERAPH_ANGULAR_SPEED
    local step = (2.0 * math.pi) / count
    for i = 1, count do
        local a = baseAngle + (i - 1) * step
        out[i] = Vector(basePos.X + math.cos(a) * SERAPH_ORBIT_RADIUS, basePos.Y + math.sin(a) * SERAPH_ORBIT_RADIUS)
    end
    return out
end

local function handleWispShatter(entity, fromKill)
    if entity == nil or entity.Type ~= EntityType.ENTITY_FAMILIAR or entity.Variant ~= getWispVariant() then
        return
    end
    local now = getFrameCount()
    if roomTransitioning or (transitionClearFrame >= 0 and now <= transitionClearFrame) then
        return
    end

    -- Non-lethal removals (room/run unload, 1-room temp wisp expiry) must NOT trigger combat shatter.
    if not fromKill then
        local lethal = (isFinite(entity.HitPoints) and entity.HitPoints <= 0)
        if not lethal and type(entity.IsDead) == "function" then
            local okDead, dead = pcall(entity.IsDead, entity)
            lethal = okDead and dead == true
        end
        if not lethal then
            return
        end
    end

    local utils = getUtils()
    local wKey = utils.GetEntityKey(entity)
    if shatteredWisps[wKey] or fusedWispKeys[wKey] then
        return
    end
    local data = getEntityData(entity)
    if data ~= nil and data.ApexFusedWisp == true then
        return
    end

    local owner = utils.ResolveOwnerPlayer(entity)
    local hasRelic, def = hasCodex(owner)
    if not hasRelic or def == nil then
        return
    end

    shatteredWisps[wKey] = true

    -- Retaliation homing Sacred Light Beam against attacker or nearest hostile foe
    -- Visual LIGHT_BEAM sets CollisionDamage = 0 so damage is strictly a single controlled 2.5x TakeDamage.
    local foes = snapshotHostileEnemies()
    local wPos = entity.Position or owner.Position or Vector(320, 280)
    local target = findEnemyByKey(lastWispAttackerKey[wKey], foes) or findNearestEnemy(wPos, foes)
    lastWispAttackerKey[wKey] = nil

    if target ~= nil and not inSeraphimStrike then
        local baseDmg = math.max(1.0, isFinite(owner.Damage) and owner.Damage or 3.5)
        if EntityLaser ~= nil and type(EntityLaser.ShootAngle) == "function" then
            local diff = target.Position - wPos
            local angle = math.deg(math.atan(diff.Y, diff.X))
            local beamVar = (LaserVariant ~= nil and LaserVariant.LIGHT_BEAM) or 5
            local okBeam, beam = pcall(EntityLaser.ShootAngle, beamVar, wPos, angle, 12, Vector(0, 0), owner)
            if okBeam and beam ~= nil then
                beam.DisableFollowParent = true
                beam.CollisionDamage = 0
            end
        end
        inSeraphimStrike = true
        pcall(target.TakeDamage, target, baseDmg * SHATTER_DMG_MULT, 0, makeEntityRef(owner), 0)
        inSeraphimStrike = false

        if SoundEffect ~= nil and SoundEffect.SOUND_LIGHTBOLT ~= nil then
            utils.PlaySound(SoundEffect.SOUND_LIGHTBOLT, 0.85, 1.0)
        end
    end

    -- 35% split replacement wisp (strictly blocked on ApexSplitWisp + 15f cooldown)
    local isSplitWisp = splitWispKeys[wKey] == true or (data ~= nil and data.ApexSplitWisp == true)
    if not isSplitWisp then
        local slotKey = getSlotKey(owner)
        if now >= (lastSplitFrame[slotKey] or -999) + SPLIT_COOLDOWN then
            local rng = (type(owner.GetCollectibleRNG) == "function") and owner:GetCollectibleRNG(def.itemId) or nil
            local roll = (rng ~= nil and type(rng.RandomFloat) == "function") and rng:RandomFloat() or 1.0
            if roll < SPLIT_CHANCE and type(owner.AddWisp) == "function" then
                lastSplitFrame[slotKey] = now
                local virtuesId = (CollectibleType ~= nil and CollectibleType.COLLECTIBLE_BOOK_OF_VIRTUES) or 584
                local okWisp, newWisp = pcall(owner.AddWisp, owner, virtuesId, wPos, true)
                if okWisp and newWisp ~= nil then
                    local newKey = utils.GetEntityKey(newWisp)
                    splitWispKeys[newKey] = true
                    local newData = getEntityData(newWisp)
                    if newData ~= nil then
                        newData.ApexSplitWisp = true
                    end
                end
            end
        end
    end
end

-- Pure testable helpers

function CodexOfSeraphim.GetSeraphimCount(player)
    if not hasCodex(player) then
        return 0
    end
    local rData = getOrInitRelicData(player)
    return rData.seraphimCount or 0
end

-- Callbacks

local function onPostGameStarted(_, isContinued)
    gameStarted = true
    roomTransitioning = false
    transitionClearFrame = -1
    doubledWisps = {}
    lastWispAttackerKey = {}
    shatteredWisps = {}
    fusedWispKeys = {}
    splitWispKeys = {}
    lastSplitFrame = {}
    lastFusionCheckFrame = {}
    seraphShieldReadyFrame = {}
    lastSeraphSpellFrame = {}
    inSeraphimStrike = false
    if isContinued ~= true then
        fallbackRelicData = {}
    end
end

local function onPreChangeRoom()
    roomTransitioning = true
    transitionClearFrame = getFrameCount() + 2
end

local function onPreRoomExit()
    roomTransitioning = true
    transitionClearFrame = getFrameCount() + 2
end

local function onPreGameExit()
    gameStarted = false
    roomTransitioning = true
    transitionClearFrame = getFrameCount() + 2
end

local function onPostNewLevel()
    roomTransitioning = true
    transitionClearFrame = getFrameCount() + 2
end

local function onPostNewRoom()
    lastWispAttackerKey = {}
    shatteredWisps = {}
    fusedWispKeys = {}
    if roomTransitioning then
        transitionClearFrame = getFrameCount() + 2
    end
end

local function onPostAddCollectible(_, collectibleId, _charge, _firstTime, _slot, _varData, player)
    if player == nil or isPuppetPlayer(player) then
        return
    end
    if RegistryRef == nil or type(RegistryRef.GetByKey) ~= "function" then
        return
    end
    local def = RegistryRef.GetByKey(CodexOfSeraphim.Key)
    if def ~= nil and def.itemId == collectibleId then
        sweepHolderWisps(player)
    end
end

local function onFamiliarInit(_, familiar)
    if not gameStarted then
        return
    end
    doubleWispHpOnce(familiar)
end

local function onEntityTakeDmg(_, entity, _amount, _flags, source)
    if entity == nil or entity.Type ~= EntityType.ENTITY_FAMILIAR or entity.Variant ~= getWispVariant() then
        return nil
    end
    local utils = getUtils()
    local owner = utils.ResolveOwnerPlayer(entity)
    if not hasCodex(owner) then
        return nil
    end
    if source ~= nil and source.Entity ~= nil then
        local srcEnt = source.Entity
        if utils.IsHostileEnemy(srcEnt) then
            lastWispAttackerKey[utils.GetEntityKey(entity)] = utils.GetEntityKey(srcEnt)
        elseif srcEnt.SpawnerEntity ~= nil and utils.IsHostileEnemy(srcEnt.SpawnerEntity) then
            lastWispAttackerKey[utils.GetEntityKey(entity)] = utils.GetEntityKey(srcEnt.SpawnerEntity)
        end
    end
    return nil
end

local function onPostEntityKill(_, entity)
    handleWispShatter(entity, true)
end

local function onPostEntityRemove(_, entity)
    handleWispShatter(entity, false)
end

local function onPostPeffectUpdate(_, player)
    local now = getFrameCount()
    if roomTransitioning and now > transitionClearFrame then
        roomTransitioning = false
        transitionClearFrame = -1
    end

    if not hasCodex(player) then
        return
    end

    local utils = getUtils()
    local slotKey = getSlotKey(player)
    local rData = getOrInitRelicData(player)

    -- Sweep and check 8+ wisps -> 2-to-1 Seraphim Grand Wisp fusion every 15 frames
    if now >= (lastFusionCheckFrame[slotKey] or -999) + FUSION_CHECK_INTERVAL then
        lastFusionCheckFrame[slotKey] = now
        local ownedWisps = sweepHolderWisps(player)
        if #ownedWisps >= FUSION_WISP_THRESHOLD and rData.seraphimCount < MAX_SERAPHIM then
            local pPos = player.Position or Vector(320, 280)
            table.sort(ownedWisps, function(a, b)
                local da = (a.Position and pPos) and a.Position:DistanceSquared(pPos) or 0
                local db = (b.Position and pPos) and b.Position:DistanceSquared(pPos) or 0
                return da > db
            end)
            local idx = 1
            local remaining = #ownedWisps
            while remaining >= FUSION_WISP_THRESHOLD and rData.seraphimCount < MAX_SERAPHIM and idx + 1 <= #ownedWisps do
                local w1 = ownedWisps[idx]
                local w2 = ownedWisps[idx + 1]
                idx = idx + 2
                remaining = remaining - 2
                for _, w in ipairs({ w1, w2 }) do
                    local wk = utils.GetEntityKey(w)
                    fusedWispKeys[wk] = true
                    local wd = getEntityData(w)
                    if wd ~= nil then
                        wd.ApexFusedWisp = true
                    end
                    if type(w.Remove) == "function" then
                        pcall(w.Remove, w)
                    end
                end
                rData.seraphimCount = rData.seraphimCount + 1
            end
        end
    end

    -- Active Seraphim Grand Wisps: micro-shields + sacred spells
    local seraphCount = rData.seraphimCount
    if seraphCount <= 0 then
        return
    end
    local positions = computeSeraphPositions(player, seraphCount, now)
    local shieldTimers = seraphShieldReadyFrame[slotKey] or {}
    seraphShieldReadyFrame[slotKey] = shieldTimers

    for s = 1, seraphCount do
        if now >= (shieldTimers[s] or 0) then
            if absorbOneHostileProjectile(positions[s], SERAPH_SHIELD_RADIUS) then
                shieldTimers[s] = now + SERAPH_SHIELD_RECHARGE
            end
        end
    end

    local foes = snapshotHostileEnemies()
    if #foes > 0 and now >= (lastSeraphSpellFrame[slotKey] or 0) + SERAPH_SPELL_INTERVAL then
        lastSeraphSpellFrame[slotKey] = now
        local baseDmg = math.max(1.0, isFinite(player.Damage) and player.Damage or 3.5)
        for s = 1, seraphCount do
            local pos = positions[s]
            local target = findNearestEnemy(pos, foes)
            if target ~= nil and target.Position ~= nil then
                local diff = target.Position - pos
                local dir = (diff:LengthSquared() > 0) and diff:Normalized() or Vector(1, 0)
                local tear = utils.SafeSpawnTear(player, 0, pos, dir * 11.0, baseDmg * SERAPH_SPELL_DMG_MULT, 1.05)
                if tear ~= nil and TearFlags ~= nil then
                    if TearFlags.TEAR_HOMING ~= nil then
                        utils.AddTearFlag(tear, TearFlags.TEAR_HOMING)
                    end
                    if TearFlags.TEAR_LIGHT_FROM_HEAVEN ~= nil then
                        utils.AddTearFlag(tear, TearFlags.TEAR_LIGHT_FROM_HEAVEN)
                    end
                end
            end
        end
    end
end

local function ensureSeraphSprite()
    if seraphSprite ~= nil then
        return seraphSprite
    end
    if Sprite == nil then
        return nil
    end
    local ok, spr = pcall(function()
        local s = Sprite()
        s:Load("gfx/effects/apex_q5_aura.anm2", true)
        s:Play("Idle", true)
        s.Scale = Vector(0.4, 0.4)
        s.Color = Color(1.0, 0.92, 0.55, 0.9, 0.2, 0.15, 0.05)
        return s
    end)
    if ok then
        seraphSprite = spr
    end
    return seraphSprite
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
    local spr = ensureSeraphSprite()
    if spr == nil then
        return
    end

    local now = getFrameCount()
    local count = game:GetNumPlayers()
    for i = 0, count - 1 do
        local p = game:GetPlayer(i)
        if hasCodex(p) then
            local seraphCount = CodexOfSeraphim.GetSeraphimCount(p)
            if seraphCount > 0 then
                local positions = computeSeraphPositions(p, seraphCount, now)
                spr:SetFrame("Idle", now % 12)
                for s = 1, seraphCount do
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
    if hasCallback("MC_PRE_CHANGE_ROOM") then
        mod:RemoveCallback(ModCallbacks.MC_PRE_CHANGE_ROOM, onPreChangeRoom)
    end
    if hasCallback("MC_PRE_ROOM_EXIT") then
        mod:RemoveCallback(ModCallbacks.MC_PRE_ROOM_EXIT, onPreRoomExit)
    end
    mod:RemoveCallback(ModCallbacks.MC_PRE_GAME_EXIT, onPreGameExit)
    mod:RemoveCallback(ModCallbacks.MC_POST_NEW_LEVEL, onPostNewLevel)
    mod:RemoveCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    if hasCallback("MC_POST_ADD_COLLECTIBLE") then
        mod:RemoveCallback(ModCallbacks.MC_POST_ADD_COLLECTIBLE, onPostAddCollectible)
    end
    mod:RemoveCallback(ModCallbacks.MC_FAMILIAR_INIT, onFamiliarInit)
    mod:RemoveCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, onEntityTakeDmg)
    mod:RemoveCallback(ModCallbacks.MC_POST_ENTITY_KILL, onPostEntityKill)
    mod:RemoveCallback(ModCallbacks.MC_POST_ENTITY_REMOVE, onPostEntityRemove)
    mod:RemoveCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    mod:RemoveCallback(ModCallbacks.MC_POST_RENDER, onPostRender)
end

function CodexOfSeraphim.Init(mod, ctx)
    if modRef ~= nil then
        unregisterCallbacks(modRef)
    end

    modRef = mod
    CompatRef = ctx and ctx.Compat or nil
    RegistryRef = ctx and ctx.Registry or nil
    SaveManagerRef = ctx and ctx.SaveManager or nil
    UtilsRef = (ctx and ctx.Utils) or defaultUtils

    gameStarted = false
    roomTransitioning = false
    transitionClearFrame = -1
    doubledWisps = {}
    lastWispAttackerKey = {}
    shatteredWisps = {}
    fusedWispKeys = {}
    splitWispKeys = {}
    lastSplitFrame = {}
    lastFusionCheckFrame = {}
    seraphShieldReadyFrame = {}
    lastSeraphSpellFrame = {}
    inSeraphimStrike = false
    fallbackRelicData = {}
    seraphSprite = nil

    if not modRef or type(modRef.AddCallback) ~= "function" then
        return
    end

    local wispVar = getWispVariant()
    modRef:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    if hasCallback("MC_PRE_CHANGE_ROOM") then
        modRef:AddCallback(ModCallbacks.MC_PRE_CHANGE_ROOM, onPreChangeRoom)
    end
    if hasCallback("MC_PRE_ROOM_EXIT") then
        modRef:AddCallback(ModCallbacks.MC_PRE_ROOM_EXIT, onPreRoomExit)
    end
    modRef:AddCallback(ModCallbacks.MC_PRE_GAME_EXIT, onPreGameExit)
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_LEVEL, onPostNewLevel)
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    if hasCallback("MC_POST_ADD_COLLECTIBLE") then
        modRef:AddCallback(ModCallbacks.MC_POST_ADD_COLLECTIBLE, onPostAddCollectible)
    end
    modRef:AddCallback(ModCallbacks.MC_FAMILIAR_INIT, onFamiliarInit, wispVar)
    modRef:AddCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, onEntityTakeDmg, EntityType.ENTITY_FAMILIAR)
    modRef:AddCallback(ModCallbacks.MC_POST_ENTITY_KILL, onPostEntityKill, EntityType.ENTITY_FAMILIAR)
    modRef:AddCallback(ModCallbacks.MC_POST_ENTITY_REMOVE, onPostEntityRemove, EntityType.ENTITY_FAMILIAR)
    modRef:AddCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    modRef:AddCallback(ModCallbacks.MC_POST_RENDER, onPostRender)
end

return CodexOfSeraphim
