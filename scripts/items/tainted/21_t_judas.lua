-- #21 Tainted Judas Q5 Relic: Nightfall Verdict (夜幕裁决)
-- Dark Arts (COLLECTIBLE_DARK_ARTS = 705, timed active in SLOT_POCKET or any
-- active slot) incrementally refunds 60%-100% of real MaxCharge when killing
-- >=1 foe or absorbing >=5 enemy projectiles, without overcharging or double
-- refunding. Grants a Shadow Verdict damage buff decaying at half speed (360f).
-- Leaves a Shadow Echo along the dash trajectory that triggers 30f (1s) after
-- dash end for 2.0x delayed slash damage and bounded (depth <= 2) contagious
-- shadow blasts that clear shots via Remove().

local defaultUtils = require("scripts.core.utils")

local NightfallVerdict = {
    Key = "t_judas",
}

local DEFAULT_DARK_ARTS_MAX_CHARGE = 180
local MAX_DASH_DURATION = 32
local POST_DASH_GRACE_FRAMES = 45
local SHATTER_GRACE_FRAMES = 8
local WAYPOINT_INTERVAL = 3
local ABSORB_DETECT_RADIUS = 72.0
local KILL_DETECT_RADIUS = 160.0

local BUFF_PER_KILL = 1.2
local BUFF_PER_SHOT = 0.35
local MAX_SHADOW_BUFF = 15.0
local BUFF_DECAY_DURATION = 360
local BUFF_CACHE_INTERVAL = 15

local ECHO_DELAY_FRAMES = 30
local ECHO_SLASH_WIDTH = 44.0
local ECHO_SLASH_MIN_DMG = 14.0
local ECHO_SLASH_DMG_MULT = 4.8 -- 2.0x amplified shadow slash

local CONTAGION_BLAST_RADIUS = 100.0
local CONTAGION_BULLET_RADIUS = 75.0
local CONTAGION_DMG_MULT = 2.0
local MAX_CONTAGION_DEPTH = 2

local modRef = nil
local CompatRef = nil
local RegistryRef = nil
local SaveManagerRef = nil
local UtilsRef = defaultUtils

local gameStarted = false
local inShadowSlash = false
local activeDashes = {}
local pendingEchoes = {}
local shadowBuffs = {}
local countedKills = {}
local countedShots = {}
local echoSprite = nil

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

local function hasNightfall(player)
    if player == nil or isPuppetPlayer(player) or isCoopGhost(player) then
        return false, nil
    end
    return getUtils().HasRelic(player, NightfallVerdict.Key, RegistryRef)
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

local function resolveDarkArtsSlot(player, preferredSlot)
    local darkArtsId = (CollectibleType ~= nil and CollectibleType.COLLECTIBLE_DARK_ARTS) or 705
    if player == nil or type(player.GetActiveItem) ~= "function" then
        return preferredSlot or ((ActiveSlot ~= nil and ActiveSlot.SLOT_POCKET) or 2)
    end
    if type(preferredSlot) == "number" then
        local okPref, item = pcall(player.GetActiveItem, player, preferredSlot)
        if okPref and item == darkArtsId then
            return preferredSlot
        end
    end
    local slots = {
        (ActiveSlot ~= nil and ActiveSlot.SLOT_POCKET) or 2,
        (ActiveSlot ~= nil and ActiveSlot.SLOT_PRIMARY) or 0,
        (ActiveSlot ~= nil and ActiveSlot.SLOT_SECONDARY) or 1,
        (ActiveSlot ~= nil and ActiveSlot.SLOT_POCKET2) or 3,
    }
    for i = 1, #slots do
        local okItem, item = pcall(player.GetActiveItem, player, slots[i])
        if okItem and item == darkArtsId then
            return slots[i]
        end
    end
    return preferredSlot or slots[1]
end

local function resolveDarkArtsMaxCharge(player, slot)
    local darkArtsId = (CollectibleType ~= nil and CollectibleType.COLLECTIBLE_DARK_ARTS) or 705
    if player ~= nil and type(player.GetActiveMaxCharge) == "function" then
        local okMax, mc = pcall(player.GetActiveMaxCharge, player, slot)
        if okMax and isFinite(mc) and mc > 0 then
            return math.floor(mc)
        end
    end
    if Isaac ~= nil and type(Isaac.GetItemConfig) == "function" then
        local cfgHolder = Isaac.GetItemConfig()
        if cfgHolder ~= nil and type(cfgHolder.GetCollectible) == "function" then
            local cfg = cfgHolder:GetCollectible(darkArtsId)
            if cfg ~= nil and isFinite(cfg.MaxCharges) and cfg.MaxCharges > 0 then
                return math.floor(cfg.MaxCharges)
            end
        end
    end
    return DEFAULT_DARK_ARTS_MAX_CHARGE
end

local function isDarkArtsEffectActive(player)
    if player == nil or type(player.GetEffects) ~= "function" then
        return false
    end
    local okEff, effects = pcall(player.GetEffects, player)
    if not okEff or effects == nil then
        return false
    end
    if NullItemID ~= nil and NullItemID.ID_DARK_ARTS ~= nil and type(effects.HasNullEffect) == "function" then
        local okNull, hasNull = pcall(effects.HasNullEffect, effects, NullItemID.ID_DARK_ARTS)
        if okNull and hasNull == true then
            return true
        end
    end
    if CollectibleType ~= nil and CollectibleType.COLLECTIBLE_DARK_ARTS ~= nil
        and type(effects.HasCollectibleEffect) == "function" then
        local okCol, hasCol = pcall(effects.HasCollectibleEffect, effects, CollectibleType.COLLECTIBLE_DARK_ARTS)
        if okCol and hasCol == true then
            return true
        end
    end
    return false
end

local function refreshDamageCache(player)
    if player == nil or CacheFlag == nil or CacheFlag.CACHE_DAMAGE == nil then
        return
    end
    if type(player.AddCacheFlags) == "function" and type(player.EvaluateItems) == "function" then
        player:AddCacheFlags(CacheFlag.CACHE_DAMAGE)
        player:EvaluateItems()
    end
end

local function getCurrentShadowBuff(slotKey, now)
    local state = shadowBuffs[slotKey]
    if state == nil or not isFinite(state.peak) or state.peak <= 0 then
        return 0.0
    end
    local elapsed = math.max(0, now - (state.startFrame or now))
    if elapsed >= BUFF_DECAY_DURATION then
        return 0.0
    end
    local frac = 1.0 - (elapsed / BUFF_DECAY_DURATION)
    return state.peak * frac
end

local function addShadowBuff(player, slotKey, gain, now)
    if not isFinite(gain) or gain <= 0 then
        return
    end
    local current = getCurrentShadowBuff(slotKey, now)
    local nextPeak = math.min(MAX_SHADOW_BUFF, current + gain)
    shadowBuffs[slotKey] = {
        peak = nextPeak,
        startFrame = now,
        lastCacheFrame = now,
    }
    refreshDamageCache(player)
end

local function applyIncrementalRefund(dash, now)
    if dash == nil or dash.player == nil then
        return
    end
    -- Defer refunds earned on the exact MC_USE_ITEM frame until the next tick,
    -- after vanilla Dark Arts has finished discharging the active slot to 0.
    local frame = now or getFrameCount()
    if frame <= (dash.startFrame or -1) then
        dash.pendingRefund = true
        return
    end
    local player = dash.player
    if type(player.Exists) == "function" and not player:Exists() then
        return
    end
    local ratio = NightfallVerdict.ComputeRefundRatio(dash.kills, dash.shots)
    if ratio <= 0 then
        dash.pendingRefund = false
        return
    end
    local maxCharge = dash.maxCharge or DEFAULT_DARK_ARTS_MAX_CHARGE
    local targetRefund = math.min(maxCharge, math.floor(maxCharge * ratio + 0.5))
    local already = dash.refundedCharge or 0
    local delta = targetRefund - already
    if delta <= 0 then
        dash.pendingRefund = false
        return
    end

    local slot = dash.activeSlot
    if type(player.GetActiveCharge) == "function" and type(player.SetActiveCharge) == "function" then
        local okCur, cur = pcall(player.GetActiveCharge, player, slot)
        local curCharge = (okCur and isFinite(cur)) and cur or 0
        local nextCharge = math.min(maxCharge, curCharge + delta)
        pcall(player.SetActiveCharge, player, nextCharge, slot)
        dash.refundedCharge = targetRefund
        dash.pendingRefund = false
    elseif type(player.AddActiveCharge) == "function" then
        pcall(player.AddActiveCharge, player, delta, slot, true, false, true)
        dash.refundedCharge = targetRefund
        dash.pendingRefund = false
    end
end

local function minDistanceToWaypoints(pos, waypoints)
    if pos == nil or type(waypoints) ~= "table" or #waypoints == 0 then
        return math.huge
    end
    local utils = getUtils()
    if #waypoints == 1 then
        return pos:Distance(waypoints[1])
    end
    local best = math.huge
    for i = 1, #waypoints - 1 do
        local d = utils.PointToSegmentDistance(pos, waypoints[i], waypoints[i + 1])
        if d < best then
            best = d
        end
    end
    return best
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

local function detonateContagiousBlasts(player, initialOrigins, visitedKeys)
    local utils = getUtils()
    local baseDmg = math.max(1.0, isFinite(player.Damage) and player.Damage or 3.5)
    local blastDmg = baseDmg * CONTAGION_DMG_MULT
    local srcRef = makeEntityRef(player)

    local frontier = {}
    for i = 1, #initialOrigins do
        frontier[#frontier + 1] = { pos = initialOrigins[i], depth = 1 }
    end

    local head = 1
    while head <= #frontier do
        local node = frontier[head]
        head = head + 1
        local center = node.pos
        local depth = node.depth

        utils.ClearEnemyProjectiles(center, CONTAGION_BULLET_RADIUS)
        if Isaac ~= nil and type(Isaac.Spawn) == "function" and EffectVariant ~= nil and EffectVariant.BLOOD_EXPLOSION ~= nil then
            pcall(Isaac.Spawn, EntityType.ENTITY_EFFECT, EffectVariant.BLOOD_EXPLOSION, 0, center, Vector(0, 0), player)
        end

        local foes = snapshotHostileEnemies()
        for i = 1, #foes do
            local foe = foes[i]
            local fKey = utils.GetEntityKey(foe)
            if not visitedKeys[fKey] and foe.Position ~= nil
                and foe.Position:Distance(center) <= CONTAGION_BLAST_RADIUS
                and type(foe.TakeDamage) == "function" then
                visitedKeys[fKey] = true
                local foePos = cloneVec(foe.Position)
                pcall(foe.TakeDamage, foe, blastDmg, 0, srcRef, 0)
                local died = (type(foe.IsDead) == "function" and foe:IsDead() == true)
                    or (isFinite(foe.HitPoints) and foe.HitPoints <= 0)
                if died and depth < MAX_CONTAGION_DEPTH then
                    frontier[#frontier + 1] = { pos = foePos, depth = depth + 1 }
                end
            end
        end
    end
end

local function executeShadowEcho(echo)
    if inShadowSlash or echo == nil or echo.player == nil then
        return
    end
    local player = echo.player
    if not hasNightfall(player) then
        return
    end

    local utils = getUtils()
    local baseDmg = math.max(1.0, isFinite(player.Damage) and player.Damage or 3.5)
    local slashDmg = math.max(ECHO_SLASH_MIN_DMG, baseDmg * ECHO_SLASH_DMG_MULT)
    local srcRef = makeEntityRef(player)
    local visitedKeys = {}
    local killedOrigins = {}

    inShadowSlash = true
    pcall(function()
        local foes = snapshotHostileEnemies()
        for i = 1, #foes do
            local foe = foes[i]
            if foe.Position ~= nil then
                local dist = minDistanceToWaypoints(foe.Position, echo.waypoints)
                if dist <= ECHO_SLASH_WIDTH and type(foe.TakeDamage) == "function" then
                    local fKey = utils.GetEntityKey(foe)
                    visitedKeys[fKey] = true
                    local foePos = cloneVec(foe.Position)
                    pcall(foe.TakeDamage, foe, slashDmg, 0, srcRef, 0)
                    local died = (type(foe.IsDead) == "function" and foe:IsDead() == true)
                        or (isFinite(foe.HitPoints) and foe.HitPoints <= 0)
                    if died then
                        killedOrigins[#killedOrigins + 1] = foePos
                    end
                end
            end
        end

        if #killedOrigins > 0 then
            detonateContagiousBlasts(player, killedOrigins, visitedKeys)
        end

        if Isaac ~= nil and type(Isaac.Spawn) == "function" and EffectVariant ~= nil and EffectVariant.CLEAVER_SLASH ~= nil then
            local endPos = echo.waypoints[#echo.waypoints] or player.Position
            pcall(Isaac.Spawn, EntityType.ENTITY_EFFECT, EffectVariant.CLEAVER_SLASH, 0, endPos, Vector(0, 0), player)
        end
    end)
    inShadowSlash = false

    if SoundEffect ~= nil and SoundEffect.SOUND_SWORD_SPIN ~= nil then
        utils.PlaySound(SoundEffect.SOUND_SWORD_SPIN, 0.85, 0.9)
    end
end

local function finalizeDashToEcho(dash, now)
    if dash == nil or dash.echoScheduled then
        return
    end
    dash.dashing = false
    dash.echoScheduled = true
    dash.shatterGraceUntil = now + SHATTER_GRACE_FRAMES
    dash.graceUntil = now + POST_DASH_GRACE_FRAMES
    if dash.player ~= nil and dash.player.Position ~= nil then
        local lastWp = dash.waypoints[#dash.waypoints]
        if lastWp == nil or lastWp:Distance(dash.player.Position) > 4.0 then
            dash.waypoints[#dash.waypoints + 1] = cloneVec(dash.player.Position)
        end
    end
    pendingEchoes[#pendingEchoes + 1] = {
        slotKey = dash.slotKey,
        player = dash.player,
        waypoints = dash.waypoints,
        triggerFrame = now + ECHO_DELAY_FRAMES,
    }
end

local function resetRoomState()
    inShadowSlash = false
    activeDashes = {}
    pendingEchoes = {}
    countedKills = {}
    countedShots = {}
end

-- Pure testable helpers

function NightfallVerdict.ComputeRefundRatio(kills, absorbedShots)
    local k = (isFinite(kills) and kills > 0) and math.floor(kills) or 0
    local s = (isFinite(absorbedShots) and absorbedShots > 0) and math.floor(absorbedShots) or 0
    local killRatio = (k >= 1) and math.min(1.0, 0.60 + (k - 1) * 0.20) or 0.0
    local shotRatio = (s >= 5) and math.min(1.0, 0.60 + (s - 5) * 0.08) or 0.0
    return math.max(killRatio, shotRatio)
end

-- Callbacks

local function onPostGameStarted()
    gameStarted = true
    shadowBuffs = {}
    resetRoomState()
end

local function onPreGameExit()
    gameStarted = false
    shadowBuffs = {}
    resetRoomState()
end

local function onPreChangeRoom()
    resetRoomState()
end

local function onPostNewRoom()
    resetRoomState()
end

local function onUseDarkArts(_, itemId, _rng, player, _useFlags, activeSlot)
    local darkArtsId = (CollectibleType ~= nil and CollectibleType.COLLECTIBLE_DARK_ARTS) or 705
    if itemId ~= darkArtsId or not hasNightfall(player) then
        return nil
    end

    local now = getFrameCount()
    local slotKey = getSlotKey(player)
    local resolvedSlot = resolveDarkArtsSlot(player, activeSlot)
    local maxCharge = resolveDarkArtsMaxCharge(player, resolvedSlot)

    activeDashes[slotKey] = {
        slotKey = slotKey,
        player = player,
        activeSlot = resolvedSlot,
        maxCharge = maxCharge,
        startFrame = now,
        lastSampleFrame = now,
        dashing = true,
        seenActiveEffect = isDarkArtsEffectActive(player),
        echoScheduled = false,
        shatterGraceUntil = now + MAX_DASH_DURATION + SHATTER_GRACE_FRAMES,
        graceUntil = now + MAX_DASH_DURATION + POST_DASH_GRACE_FRAMES,
        kills = 0,
        shots = 0,
        refundedCharge = 0,
        pendingRefund = false,
        waypoints = { cloneVec(player.Position) },
    }
    return nil
end

local function onPostNpcDeath(_, npc)
    if inShadowSlash or npc == nil then
        return
    end
    local utils = getUtils()
    local nKey = utils.GetEntityKey(npc)
    if countedKills[nKey] then
        return
    end
    if EntityFlag ~= nil and EntityFlag.FLAG_FRIENDLY ~= nil
        and type(npc.HasEntityFlags) == "function" and npc:HasEntityFlags(EntityFlag.FLAG_FRIENDLY) then
        return
    end

    local now = getFrameCount()
    for slotKey, dash in pairs(activeDashes) do
        if dash ~= nil and dash.player ~= nil and now <= (dash.graceUntil or -1) then
            local nearPlayer = npc.Position ~= nil and dash.player.Position ~= nil
                and npc.Position:Distance(dash.player.Position) <= KILL_DETECT_RADIUS
            local nearPath = npc.Position ~= nil
                and minDistanceToWaypoints(npc.Position, dash.waypoints) <= KILL_DETECT_RADIUS
            if nearPlayer or nearPath then
                countedKills[nKey] = true
                dash.kills = (dash.kills or 0) + 1
                applyIncrementalRefund(dash, now)
                addShadowBuff(dash.player, slotKey, BUFF_PER_KILL, now)
                return
            end
        end
    end
end

local function onPostEntityRemove(_, entity)
    if inShadowSlash or entity == nil then
        return
    end
    local projType = (EntityType ~= nil and EntityType.ENTITY_PROJECTILE) or 9
    if entity.Type ~= projType then
        return
    end
    if EntityFlag ~= nil and EntityFlag.FLAG_FRIENDLY ~= nil
        and type(entity.HasEntityFlags) == "function" and entity:HasEntityFlags(EntityFlag.FLAG_FRIENDLY) then
        return
    end
    if ProjectileFlags ~= nil and ProjectileFlags.CANT_HIT_PLAYER ~= nil
        and type(entity.HasProjectileFlags) == "function" and entity:HasProjectileFlags(ProjectileFlags.CANT_HIT_PLAYER) then
        return
    end
    local utils = getUtils()
    local pKey = utils.GetEntityKey(entity)
    if countedShots[pKey] then
        return
    end

    local now = getFrameCount()
    for slotKey, dash in pairs(activeDashes) do
        local inWindow = dash ~= nil and (dash.dashing or now <= (dash.shatterGraceUntil or -1))
        if inWindow and dash.player ~= nil then
            local nearPlayer = entity.Position ~= nil and dash.player.Position ~= nil
                and entity.Position:Distance(dash.player.Position) <= ABSORB_DETECT_RADIUS
            local nearPath = entity.Position ~= nil
                and minDistanceToWaypoints(entity.Position, dash.waypoints) <= ABSORB_DETECT_RADIUS
            if nearPlayer or nearPath then
                countedShots[pKey] = true
                dash.shots = (dash.shots or 0) + 1
                applyIncrementalRefund(dash, now)
                addShadowBuff(dash.player, slotKey, BUFF_PER_SHOT, now)
                return
            end
        end
    end
end

local function onPostPeffectUpdate(_, player)
    if not hasNightfall(player) then
        return
    end
    local now = getFrameCount()
    local slotKey = getSlotKey(player)

    local dash = activeDashes[slotKey]
    if dash ~= nil then
        dash.player = player
        if dash.pendingRefund and now > (dash.startFrame or -1) then
            applyIncrementalRefund(dash, now)
        end
        if dash.dashing then
            local effActive = isDarkArtsEffectActive(player)
            if effActive then
                dash.seenActiveEffect = true
            end
            if now >= (dash.lastSampleFrame or now) + WAYPOINT_INTERVAL and player.Position ~= nil then
                dash.lastSampleFrame = now
                local lastWp = dash.waypoints[#dash.waypoints]
                if lastWp == nil or lastWp:Distance(player.Position) > 6.0 then
                    dash.waypoints[#dash.waypoints + 1] = cloneVec(player.Position)
                end
            end
            local endedByEffect = dash.seenActiveEffect and not effActive
            local endedByTimeout = (now - (dash.startFrame or now)) >= MAX_DASH_DURATION
            if endedByEffect or endedByTimeout then
                finalizeDashToEcho(dash, now)
            end
        elseif now > (dash.graceUntil or -1) then
            activeDashes[slotKey] = nil
        end
    end

    -- Fire due shadow echoes owned by this slot
    for i = #pendingEchoes, 1, -1 do
        local echo = pendingEchoes[i]
        if echo.slotKey == slotKey and now >= echo.triggerFrame then
            table.remove(pendingEchoes, i)
            echo.player = player
            executeShadowEcho(echo)
        end
    end

    -- Refresh Shadow Verdict damage cache periodically while buff is active (zero 60-FPS thrash)
    local buff = shadowBuffs[slotKey]
    if buff ~= nil then
        local rem = getCurrentShadowBuff(slotKey, now)
        if rem <= 0.001 then
            shadowBuffs[slotKey] = nil
            refreshDamageCache(player)
        elseif now >= (buff.lastCacheFrame or -999) + BUFF_CACHE_INTERVAL then
            buff.lastCacheFrame = now
            refreshDamageCache(player)
        end
    end
end

local function onEvaluateCache(_, player, cacheFlag)
    if CacheFlag == nil or cacheFlag ~= CacheFlag.CACHE_DAMAGE then
        return
    end
    if not hasNightfall(player) then
        return
    end
    local bonus = getCurrentShadowBuff(getSlotKey(player), getFrameCount())
    if bonus > 0 then
        player.Damage = (isFinite(player.Damage) and player.Damage or 3.5) + bonus
    end
end

local function ensureEchoSprite()
    if echoSprite ~= nil then
        return echoSprite
    end
    if Sprite == nil then
        return nil
    end
    local ok, spr = pcall(function()
        local s = Sprite()
        s:Load("gfx/effects/apex_q5_aura.anm2", true)
        s:Play("Particle", true)
        s.Scale = Vector(0.45, 0.45)
        s.Color = Color(0.28, 0.08, 0.42, 0.85, 0.12, 0.0, 0.22)
        return s
    end)
    if ok then
        echoSprite = spr
    end
    return echoSprite
end

local function onPostRender()
    if #pendingEchoes == 0 then
        return
    end
    local game = getGame()
    local room = (game and type(game.GetRoom) == "function") and game:GetRoom() or nil
    local utils = getUtils()
    if utils.IsWaterReflectPass(room) then
        return
    end
    local spr = ensureEchoSprite()
    if spr == nil then
        return
    end
    if Isaac == nil or type(Isaac.WorldToScreen) ~= "function" then
        return
    end
    local frame = getFrameCount() % 12
    spr:SetFrame("Particle", frame)
    for i = 1, #pendingEchoes do
        local wps = pendingEchoes[i].waypoints
        for j = 1, #wps do
            -- In MC_POST_RENDER there is no entity renderOffset; WorldToScreen already maps to screen space.
            local okPos, screenPos = pcall(Isaac.WorldToScreen, wps[j])
            if okPos and screenPos ~= nil then
                pcall(spr.Render, spr, screenPos)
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
    mod:RemoveCallback(ModCallbacks.MC_USE_ITEM, onUseDarkArts)
    mod:RemoveCallback(ModCallbacks.MC_POST_NPC_DEATH, onPostNpcDeath)
    mod:RemoveCallback(ModCallbacks.MC_POST_ENTITY_REMOVE, onPostEntityRemove)
    mod:RemoveCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    mod:RemoveCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
    mod:RemoveCallback(ModCallbacks.MC_POST_RENDER, onPostRender)
end

function NightfallVerdict.Init(mod, ctx)
    if modRef ~= nil then
        unregisterCallbacks(modRef)
    end

    modRef = mod
    CompatRef = ctx and ctx.Compat or nil
    RegistryRef = ctx and ctx.Registry or nil
    SaveManagerRef = ctx and ctx.SaveManager or nil
    UtilsRef = (ctx and ctx.Utils) or defaultUtils

    gameStarted = false
    shadowBuffs = {}
    echoSprite = nil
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
    local darkArtsId = (CollectibleType ~= nil and CollectibleType.COLLECTIBLE_DARK_ARTS) or 705
    modRef:AddCallback(ModCallbacks.MC_USE_ITEM, onUseDarkArts, darkArtsId)
    modRef:AddCallback(ModCallbacks.MC_POST_NPC_DEATH, onPostNpcDeath)
    modRef:AddCallback(ModCallbacks.MC_POST_ENTITY_REMOVE, onPostEntityRemove)
    modRef:AddCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    modRef:AddCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
    modRef:AddCallback(ModCallbacks.MC_POST_RENDER, onPostRender)
end

return NightfallVerdict
