-- #32 Tainted Forgotten Q5 Relic: Meteoric Ossuary (流星骨陨)
-- Twin-aware detection across PLAYER_THEFORGOTTEN_B (35) and PLAYER_THESOUL_B (40).
-- Throwing the skeleton boosts launch velocity (1.55x, cap 28.0) and grants
-- piercing enemy impacts. Landing, wall/solid-grid impact, or final impact
-- unleashes a distance-scaled Bone Meteor Shockwave (2.2x * (1 + dist/220)),
-- clearing enemy projectiles, smashing destructible rocks/poops (never GRID_ROCKB
-- or walls/doors), and bursting 4 airborne bone shard tears.
-- Catching the skeleton triggers 3s (90f) Throw Frenzy: throws launched during
-- Frenzy auto-ricochet ONCE toward the nearest other hostile enemy (280px).

local defaultUtils = require("scripts.core.utils")

local MeteoricOssuary = {
    Key = "t_forgotten",
}

local THROW_SPEED_MULT = 1.55
local THROW_SPEED_CAP = 28.0
local PIERCE_DMG_MULT = 1.5
local METEOR_DMG_MULT = 2.2
local METEOR_DIST_CAP = 320.0
local METEOR_DIST_SCALE = 220.0
local METEOR_BASE_RADIUS = 105.0
local METEOR_EXTRA_RADIUS_CAP = 55.0
local ROCK_SMASH_RADIUS = 95.0
local BONE_SHARD_COUNT = 4
local BONE_SHARD_DMG_MULT = 0.85

local FRENZY_DURATION_FRAMES = 90
local RICOCHET_SEARCH_RADIUS = 280.0
local RICOCHET_SPEED = 18.0
local LANDING_MIN_FLIGHT_FRAMES = 3
local LANDING_SPEED_THRESHOLD = 2.2

local modRef = nil
local CompatRef = nil
local RegistryRef = nil
local SaveManagerRef = nil
local UtilsRef = defaultUtils

local gameStarted = false
local activeThrowBySlot = {}
local frenzyUntilBySlot = {}
local wasHeldBySlot = {}
local inMeteorShockwave = false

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

local function getPlayerType(player)
    if player == nil or type(player.GetPlayerType) ~= "function" then
        return nil
    end
    local ok, pt = pcall(player.GetPlayerType, player)
    return (ok and type(pt) == "number") and pt or nil
end

local function isForgottenBody(entity)
    if entity == nil or type(entity.ToPlayer) ~= "function" then
        return false
    end
    local p = entity:ToPlayer()
    if p == nil or PlayerType == nil then
        return false
    end
    return getPlayerType(p) == PlayerType.PLAYER_THEFORGOTTEN_B
end

local function isSoulTwin(player)
    if player == nil or PlayerType == nil then
        return false
    end
    return getPlayerType(player) == PlayerType.PLAYER_THESOUL_B
end

local function hasMeteoricOssuary(player)
    if player == nil or isPuppetPlayer(player) or isCoopGhost(player) then
        return false, nil, nil
    end
    local utils = getUtils()
    local hasSelf, defSelf = utils.HasRelic(player, MeteoricOssuary.Key, RegistryRef)
    if hasSelf then
        return true, defSelf, player
    end
    if type(player.GetOtherTwin) == "function" then
        local okTwin, twin = pcall(player.GetOtherTwin, player)
        if okTwin and twin ~= nil and twin ~= player and not isPuppetPlayer(twin) then
            local hasTwin, defTwin = utils.HasRelic(twin, MeteoricOssuary.Key, RegistryRef)
            if hasTwin then
                return true, defTwin, twin
            end
        end
    end
    if type(player.GetMainTwin) == "function" then
        local okMain, mainTwin = pcall(player.GetMainTwin, player)
        if okMain and mainTwin ~= nil and mainTwin ~= player and not isPuppetPlayer(mainTwin) then
            local hasMain, defMain = utils.HasRelic(mainTwin, MeteoricOssuary.Key, RegistryRef)
            if hasMain then
                return true, defMain, mainTwin
            end
        end
    end
    return false, nil, nil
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

local function isSmashableGridType(gridType)
    if GridEntityType == nil or type(gridType) ~= "number" then
        return false
    end
    -- Strictly exclude GRID_ROCKB (3, metal blocks), walls, doors, pits, pillars, locks, trapdoors.
    return gridType == GridEntityType.GRID_ROCK
        or gridType == GridEntityType.GRID_ROCKT
        or gridType == GridEntityType.GRID_ROCK_BOMB
        or gridType == GridEntityType.GRID_ROCK_ALT
        or gridType == GridEntityType.GRID_ROCK_SS
        or gridType == GridEntityType.GRID_ROCK_SPIKED
        or gridType == GridEntityType.GRID_ROCK_ALT2
        or gridType == GridEntityType.GRID_ROCK_GOLD
        or gridType == GridEntityType.GRID_TNT
        or gridType == GridEntityType.GRID_POOP
end

local function smashNearbyDestructibles(center, radius)
    local game = getGame()
    local room = (game and type(game.GetRoom) == "function") and game:GetRoom() or nil
    if room == nil or type(room.GetGridSize) ~= "function" or type(room.GetGridEntity) ~= "function" then
        return
    end
    local size = room:GetGridSize() or 0
    for idx = 0, size - 1 do
        local grid = room:GetGridEntity(idx)
        if grid ~= nil and grid.Position ~= nil and grid.Position:Distance(center) <= radius then
            local gType = (type(grid.GetType) == "function" and grid:GetType()) or (grid.Desc and grid.Desc.Type)
            if isSmashableGridType(gType) and type(room.DestroyGrid) == "function" then
                pcall(room.DestroyGrid, room, idx, true)
            end
        end
    end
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

local function detonateMeteorShockwave(sk, throwState, impactPos)
    if inMeteorShockwave or throwState == nil or throwState.impactTriggered == true then
        return
    end
    throwState.impactTriggered = true
    activeThrowBySlot[sk] = nil

    local owner = throwState.owner
    if owner == nil then
        return
    end
    local utils = getUtils()
    local pos = impactPos or owner.Position or Vector(320, 280)
    local startPos = throwState.startPos or pos
    local dist = math.min(METEOR_DIST_CAP, pos:Distance(startPos))
    local distMult = 1.0 + (dist / METEOR_DIST_SCALE)
    local radius = METEOR_BASE_RADIUS + math.min(METEOR_EXTRA_RADIUS_CAP, dist * 0.18)
    local baseDmg = math.max(1.0, isFinite(owner.Damage) and owner.Damage or 3.5)
    local totalDmg = baseDmg * METEOR_DMG_MULT * distMult

    inMeteorShockwave = true

    -- Clear enemy projectiles & smash safe rocks/poops
    utils.ClearEnemyProjectiles(pos, radius * 0.95)
    smashNearbyDestructibles(pos, ROCK_SMASH_RADIUS)

    -- AoE damage to all hostile enemies in shockwave radius
    local foes = snapshotHostileEnemies()
    local ownerRef = utils.MakeEntityRef(owner)
    for i = 1, #foes do
        local foe = foes[i]
        if foe.Position ~= nil and foe.Position:Distance(pos) <= radius and type(foe.TakeDamage) == "function" then
            pcall(foe.TakeDamage, foe, totalDmg, DamageFlag.DAMAGE_CRUSH or 0, ownerRef, 0)
        end
    end

    -- Burst 4 airborne radial bone shard tears
    local boneVar = (TearVariant ~= nil and TearVariant.BONE) or 29
    for k = 0, BONE_SHARD_COUNT - 1 do
        local deg = 45 + k * 90
        local dir = (Vector ~= nil and type(Vector.FromAngle) == "function")
            and Vector.FromAngle(deg)
            or Vector(math.cos(math.rad(deg)), math.sin(math.rad(deg)))
        utils.SafeSpawnTear(owner, boneVar, pos, dir * 10.0, baseDmg * BONE_SHARD_DMG_MULT, 0.95)
    end

    -- Visual rock explosion + bone impact SFX
    if Isaac ~= nil and type(Isaac.Spawn) == "function" and EffectVariant ~= nil then
        local fxVar = EffectVariant.ROCK_EXPLOSION or EffectVariant.POOF01 or 62
        local okEff, eff = pcall(Isaac.Spawn, EntityType.ENTITY_EFFECT, fxVar, 0, pos, Vector(0, 0), owner)
        if okEff and eff ~= nil then
            eff.CollisionDamage = 0
        end
    end
    local sfxId = (SoundEffect ~= nil and (SoundEffect.SOUND_BONE_SNAP or SoundEffect.SOUND_ROCK_CRUMBLE)) or 0
    if sfxId > 0 then
        utils.PlaySound(sfxId, 0.9, 0.95)
    end

    inMeteorShockwave = false
end

local function armThrowState(throwingPlayer, heldEntity, velocity)
    local has, _, relicHolder = hasMeteoricOssuary(throwingPlayer)
    if not has then
        return nil
    end
    local owner = relicHolder or throwingPlayer
    local sk = getSlotKey(owner)
    local now = getFrameCount()
    local pos = (heldEntity ~= nil and heldEntity.Position) or throwingPlayer.Position or Vector(320, 280)
    local frenzyUntil = frenzyUntilBySlot[sk]
    local inFrenzy = (type(frenzyUntil) == "number" and now <= frenzyUntil)
    local st = {
        bodyKey = getUtils().GetEntityKey(heldEntity),
        owner = owner,
        startPos = Vector(pos.X, pos.Y),
        launchFrame = now,
        impactTriggered = false,
        ricocheted = false,
        hitEnemyKeys = {},
        inFrenzy = inFrenzy,
        initialSpeed = velocity and velocity:Length() or 0,
    }
    activeThrowBySlot[sk] = st
    return st
end

function MeteoricOssuary.IsThrowFrenzyActive(player)
    if player == nil then
        return false
    end
    local sk = getSlotKey(player)
    local untilFrame = frenzyUntilBySlot[sk]
    return type(untilFrame) == "number" and getFrameCount() <= untilFrame
end

local function resetRuntimeState()
    activeThrowBySlot = {}
    frenzyUntilBySlot = {}
    wasHeldBySlot = {}
    inMeteorShockwave = false
end

local function onPreEntityThrow(_, throwingPlayer, heldEntity, velocity)
    if throwingPlayer == nil or heldEntity == nil or not isForgottenBody(heldEntity) then
        return nil
    end
    local has = hasMeteoricOssuary(throwingPlayer)
    if not has then
        return nil
    end
    local vel = velocity or Vector(10, 0)
    local len = vel:Length()
    local boostedVel = vel
    if len > 0.01 then
        local newLen = math.min(THROW_SPEED_CAP, len * THROW_SPEED_MULT)
        boostedVel = vel:Resized(newLen)
    end
    armThrowState(throwingPlayer, heldEntity, boostedVel)
    return boostedVel
end

local function onPostEntityThrow(_, throwingPlayer, thrownEntity, velocity)
    if throwingPlayer == nil or thrownEntity == nil or not isForgottenBody(thrownEntity) then
        return
    end
    local has, _, relicHolder = hasMeteoricOssuary(throwingPlayer)
    if not has then
        return
    end
    local sk = getSlotKey(relicHolder or throwingPlayer)
    local existing = activeThrowBySlot[sk]
    local now = getFrameCount()
    if existing == nil or existing.launchFrame ~= now then
        armThrowState(throwingPlayer, thrownEntity, velocity)
    end
end

local function onPostPlayerCollision(_, player, collider)
    if inMeteorShockwave or player == nil or collider == nil or not isForgottenBody(player) then
        return
    end
    local has, _, relicHolder = hasMeteoricOssuary(player)
    if not has then
        return
    end
    local utils = getUtils()
    if not utils.IsHostileEnemy(collider) then
        return
    end
    local owner = relicHolder or player
    local sk = getSlotKey(owner)
    local st = activeThrowBySlot[sk]
    if st == nil or st.impactTriggered == true then
        return
    end

    local eKey = utils.GetEntityKey(collider)
    if st.hitEnemyKeys[eKey] then
        return
    end
    st.hitEnemyKeys[eKey] = true

    -- Piercing bonus throw impact damage
    local baseDmg = math.max(1.0, isFinite(owner.Damage) and owner.Damage or 3.5)
    inMeteorShockwave = true
    if type(collider.TakeDamage) == "function" then
        pcall(collider.TakeDamage, collider, baseDmg * PIERCE_DMG_MULT, DamageFlag.DAMAGE_CRUSH or 0, utils.MakeEntityRef(owner), 0)
    end
    inMeteorShockwave = false

    -- During Throw Frenzy, auto-ricochet ONCE to nearest other hostile enemy
    if st.inFrenzy and not st.ricocheted then
        local foes = snapshotHostileEnemies()
        local best = nil
        local bestDist = math.huge
        local origin = player.Position or collider.Position or Vector(320, 280)
        for i = 1, #foes do
            local foe = foes[i]
            local fKey = utils.GetEntityKey(foe)
            if not st.hitEnemyKeys[fKey] and foe.Position ~= nil then
                local d = foe.Position:Distance(origin)
                if d <= RICOCHET_SEARCH_RADIUS and d < bestDist then
                    bestDist = d
                    best = foe
                end
            end
        end
        if best ~= nil then
            st.ricocheted = true
            -- Reset flight frame so ricochet flies cleanly even if engine clears FLAG_THROWN on impact #1.
            st.launchFrame = getFrameCount()
            local dir = (best.Position - origin):Normalized()
            if dir:LengthSquared() > 0 then
                player.Velocity = dir * RICOCHET_SPEED
            end
            if SoundEffect ~= nil and SoundEffect.SOUND_BONE_BOUNCE ~= nil then
                utils.PlaySound(SoundEffect.SOUND_BONE_BOUNCE, 0.85, 1.15)
            end
            return
        end
    end

    detonateMeteorShockwave(sk, st, player.Position or collider.Position)
end

local function onPlayerGridCollision(_, player, _gridIdx, gridEntity)
    if inMeteorShockwave or player == nil or not isForgottenBody(player) then
        return
    end
    local has, _, relicHolder = hasMeteoricOssuary(player)
    if not has then
        return
    end
    local sk = getSlotKey(relicHolder or player)
    local st = activeThrowBySlot[sk]
    if st == nil or st.impactTriggered == true then
        return
    end
    local hitSolid = false
    if gridEntity ~= nil then
        local gType = (type(gridEntity.GetType) == "function" and gridEntity:GetType()) or (gridEntity.Desc and gridEntity.Desc.Type)
        if GridEntityType ~= nil and (gType == GridEntityType.GRID_WALL or gType == GridEntityType.GRID_DOOR or gType == GridEntityType.GRID_PILLAR or gType == GridEntityType.GRID_ROCKB or isSmashableGridType(gType)) then
            hitSolid = true
        elseif type(gridEntity.CollisionClass) == "number" and GridCollisionClass ~= nil and gridEntity.CollisionClass >= GridCollisionClass.COLLISION_OBJECT then
            hitSolid = true
        end
    end
    if hitSolid then
        detonateMeteorShockwave(sk, st, player.Position)
    end
end

local function onPostPeffectUpdate(_, player)
    if player == nil or isPuppetPlayer(player) then
        return
    end
    local has, _, relicHolder = hasMeteoricOssuary(player)
    if not has then
        return
    end
    local owner = relicHolder or player
    local sk = getSlotKey(owner)
    local now = getFrameCount()

    -- Catch detection on T. Soul -> activates 3s (90f) Throw Frenzy
    if isSoulTwin(player) then
        local utils = getUtils()
        local body = (type(player.GetOtherTwin) == "function") and player:GetOtherTwin() or nil
        local held = (type(player.GetHeldEntity) == "function") and player:GetHeldEntity() or nil
        -- Strictly compare held entity against OWN twin body via GetPtrHash (LuaBridge & co-op safe).
        local isHeldNow = (held ~= nil and body ~= nil and utils.GetPtrHash(held) == utils.GetPtrHash(body))
        if not isHeldNow and body ~= nil and EntityFlag ~= nil and EntityFlag.FLAG_HELD ~= nil and type(body.HasEntityFlags) == "function" then
            local okF, f = pcall(body.HasEntityFlags, body, EntityFlag.FLAG_HELD)
            isHeldNow = okF and f == true
        end
        local prevHeld = wasHeldBySlot[sk]
        if prevHeld == false and isHeldNow == true then
            frenzyUntilBySlot[sk] = now + FRENZY_DURATION_FRAMES
            if SoundEffect ~= nil and SoundEffect.SOUND_BONE_SNAP ~= nil then
                utils.PlaySound(SoundEffect.SOUND_BONE_SNAP, 0.7, 1.3)
            end
        end
        wasHeldBySlot[sk] = isHeldNow
        return
    end

    -- Landing detection on T. Forgotten body
    if isForgottenBody(player) then
        local st = activeThrowBySlot[sk]
        if st ~= nil and st.impactTriggered ~= true then
            if (now - st.launchFrame) >= LANDING_MIN_FLIGHT_FRAMES then
                local speed = (player.Velocity ~= nil) and player.Velocity:Length() or 0
                local stillThrown = false
                if EntityFlag ~= nil and EntityFlag.FLAG_THROWN ~= nil and type(player.HasEntityFlags) == "function" then
                    local okT, t = pcall(player.HasEntityFlags, player, EntityFlag.FLAG_THROWN)
                    stillThrown = okT and t == true
                end
                -- After Frenzy ricochet, engine clears FLAG_THROWN on hit #1; rely on velocity/collision/grid instead.
                if speed < LANDING_SPEED_THRESHOLD or (not st.ricocheted and not stillThrown) then
                    detonateMeteorShockwave(sk, st, player.Position)
                end
            end
        end
    end
end

local function onPostNewRoom()
    activeThrowBySlot = {}
    wasHeldBySlot = {}
    inMeteorShockwave = false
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
    if hasCallback("MC_PRE_ENTITY_THROW") then
        mod:RemoveCallback(ModCallbacks.MC_PRE_ENTITY_THROW, onPreEntityThrow)
    end
    if hasCallback("MC_POST_ENTITY_THROW") then
        mod:RemoveCallback(ModCallbacks.MC_POST_ENTITY_THROW, onPostEntityThrow)
    end
    if hasCallback("MC_POST_PLAYER_COLLISION") then
        mod:RemoveCallback(ModCallbacks.MC_POST_PLAYER_COLLISION, onPostPlayerCollision)
    end
    if hasCallback("MC_PLAYER_GRID_COLLISION") then
        mod:RemoveCallback(ModCallbacks.MC_PLAYER_GRID_COLLISION, onPlayerGridCollision)
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    mod:RemoveCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    mod:RemoveCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    mod:RemoveCallback(ModCallbacks.MC_PRE_GAME_EXIT, onPreGameExit)
end

function MeteoricOssuary.Init(mod, ctx)
    if modRef ~= nil then
        unregisterCallbacks(modRef)
    end

    modRef = mod
    CompatRef = (ctx and ctx.Compat) or nil
    RegistryRef = (ctx and ctx.Registry) or nil
    SaveManagerRef = (ctx and ctx.SaveManager) or nil
    UtilsRef = (ctx and ctx.Utils) or defaultUtils

    gameStarted = false
    resetRuntimeState()

    if not modRef or type(modRef.AddCallback) ~= "function" then
        return
    end

    if hasCallback("MC_PRE_ENTITY_THROW") then
        modRef:AddCallback(ModCallbacks.MC_PRE_ENTITY_THROW, onPreEntityThrow)
    end
    if hasCallback("MC_POST_ENTITY_THROW") then
        modRef:AddCallback(ModCallbacks.MC_POST_ENTITY_THROW, onPostEntityThrow)
    end
    if hasCallback("MC_POST_PLAYER_COLLISION") then
        modRef:AddCallback(ModCallbacks.MC_POST_PLAYER_COLLISION, onPostPlayerCollision)
    end
    if hasCallback("MC_PLAYER_GRID_COLLISION") then
        modRef:AddCallback(ModCallbacks.MC_PLAYER_GRID_COLLISION, onPlayerGridCollision)
    end
    modRef:AddCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    modRef:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    modRef:AddCallback(ModCallbacks.MC_PRE_GAME_EXIT, onPreGameExit)
end

return MeteoricOssuary
