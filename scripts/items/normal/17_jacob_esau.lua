-- #17 Jacob & Esau Q5 Relic: Twinbound Knot (双子同心结)
-- Automatically mirrors the relic to the sibling twin on any pickup without
-- recursion. Connects twins with a Searing Bond Light Chain (segment distance
-- <= 26, max span 420, (A.Damage + B.Damage) * 0.45 damage + burn every 6f).
-- Shares 50% of sibling TearFlags on fired tears and equalizes 50% of the
-- weaker twin's Damage/TPS deficit via non-recursive pre-bonus snapshots
-- (zero cache ping-pong). When either twin takes real damage, the other gains
-- 90f invincibility and 90f double counter-volley echo tears (ApexTwinEcho
-- tagged so echoes never recursively spawn further echoes).

local defaultUtils = require("scripts.core.utils")

local TwinboundKnot = {
    Key = "jacob_esau",
}

local CHAIN_MAX_SPAN = 420.0
local CHAIN_HIT_WIDTH = 26.0
local CHAIN_TICK_INTERVAL = 6
local CHAIN_DMG_MULT = 0.45
local CHAIN_BURN_DURATION = 30
local CHAIN_BURN_DMG = 1.5
local CHAIN_RENDER_SEGMENTS = 10

local TEAR_SHARE_CHANCE = 0.50
local EQUALIZE_RATIO = 0.50
local EQUALIZE_EPS = 0.01

local RETALIATE_IFRAMES = 90
local RETALIATE_DURATION = 90
local RETALIATE_HURT_COOLDOWN = 60

local DEFAULT_MAX_FIRE_DELAY = 10.0

local modRef = nil
local CompatRef = nil
local RegistryRef = nil
local SaveManagerRef = nil
local UtilsRef = defaultUtils

local isMirroringTwin = false
local inBondChain = false
local inEqualizeRefresh = false
local lastChainTick = {}
local rawBaseStats = {}
local appliedBonus = {}
local lastEqualizedPeer = {}
local lastHurtRetaliateFrame = {}
local retaliateUntil = {}
local chainNodeSprite = nil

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

local function hasTwinboundKnot(player)
    if player == nil or isPuppetPlayer(player) or isCoopGhost(player) then
        return false, nil
    end
    return getUtils().HasRelic(player, TwinboundKnot.Key, RegistryRef)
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

local function getOtherTwin(player)
    if player == nil or type(player.GetOtherTwin) ~= "function" then
        return nil
    end
    local ok, other = pcall(player.GetOtherTwin, player)
    if ok and other ~= nil and not isSameEntity(other, player) then
        if type(other.Exists) ~= "function" or other:Exists() then
            return other
        end
    end
    return nil
end

local function isPairLeader(player, otherTwin)
    local utils = getUtils()
    local h1 = utils.GetPtrHash(player)
    local h2 = utils.GetPtrHash(otherTwin)
    if type(h1) == "number" and type(h2) == "number" and h1 ~= h2 then
        return h1 < h2
    end
    return utils.GetEntityKey(player) < utils.GetEntityKey(otherTwin)
end

local function makePairKey(twinA, twinB)
    local utils = getUtils()
    local k1 = utils.GetEntityKey(twinA)
    local k2 = utils.GetEntityKey(twinB)
    if k1 <= k2 then
        return k1 .. "|" .. k2
    end
    return k2 .. "|" .. k1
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

local function isFakeDamage(flags)
    return type(flags) == "number"
        and DamageFlag ~= nil
        and DamageFlag.DAMAGE_FAKE ~= nil
        and (flags & DamageFlag.DAMAGE_FAKE) ~= 0
end

local function delayToTps(maxFireDelay)
    local d = isFinite(maxFireDelay) and maxFireDelay or DEFAULT_MAX_FIRE_DELAY
    return 30.0 / math.max(0.01, d + 1.0)
end

local function getEstimatedRawStats(player)
    local key = getUtils().GetEntityKey(player)
    local recorded = rawBaseStats[key]
    local applied = appliedBonus[key] or { damage = 0, tps = 0 }
    local rawDmg = (recorded ~= nil and isFinite(recorded.damage))
        and recorded.damage
        or math.max(0, (isFinite(player.Damage) and player.Damage or 3.5) - (applied.damage or 0))
    local rawTps = (recorded ~= nil and isFinite(recorded.tps))
        and recorded.tps
        or math.max(0, delayToTps(player.MaxFireDelay) - (applied.tps or 0))
    return rawDmg, rawTps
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

-- Pure testable helpers

function TwinboundKnot.PointToSegmentDistance(p, a, b)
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

-- Callbacks

local function onPostGameStarted()
    isMirroringTwin = false
    inBondChain = false
    inEqualizeRefresh = false
    lastChainTick = {}
    rawBaseStats = {}
    appliedBonus = {}
    lastEqualizedPeer = {}
    lastHurtRetaliateFrame = {}
    retaliateUntil = {}
end

local function onPostNewRoom()
    lastChainTick = {}
end

local function onPostAddCollectible(_, collectibleId, _charge, _firstTime, _slot, _varData, player)
    if isMirroringTwin or player == nil or isPuppetPlayer(player) then
        return
    end
    if RegistryRef == nil or type(RegistryRef.GetByKey) ~= "function" then
        return
    end
    local def = RegistryRef.GetByKey(TwinboundKnot.Key)
    if def == nil or def.itemId ~= collectibleId then
        return
    end
    local otherTwin = getOtherTwin(player)
    if otherTwin == nil then
        return
    end
    local hasAlready = false
    if type(otherTwin.HasCollectible) == "function" then
        local okHas, res = pcall(otherTwin.HasCollectible, otherTwin, def.itemId)
        hasAlready = okHas and res == true
    end
    if not hasAlready and type(otherTwin.AddCollectible) == "function" then
        isMirroringTwin = true
        pcall(otherTwin.AddCollectible, otherTwin, def.itemId, 0, false)
        isMirroringTwin = false
    end
end

local function onPostPeffectUpdate(_, player)
    if not hasTwinboundKnot(player) then
        return
    end
    local otherTwin = getOtherTwin(player)
    if otherTwin == nil or not hasTwinboundKnot(otherTwin) then
        return
    end

    local now = getFrameCount()
    local utils = getUtils()

    -- Searing Bond Light Chain (evaluated once per twin pair via leader election)
    if isPairLeader(player, otherTwin) and player.Position ~= nil and otherTwin.Position ~= nil then
        local span = player.Position:Distance(otherTwin.Position)
        if span <= CHAIN_MAX_SPAN then
            local pairKey = makePairKey(player, otherTwin)
            if now >= (lastChainTick[pairKey] or -999) + CHAIN_TICK_INTERVAL then
                lastChainTick[pairKey] = now
                local foes = snapshotHostileEnemies()
                if #foes > 0 and not inBondChain then
                    local chainDmg = (math.max(0, isFinite(player.Damage) and player.Damage or 3.5)
                        + math.max(0, isFinite(otherTwin.Damage) and otherTwin.Damage or 3.5)) * CHAIN_DMG_MULT
                    local srcRef = makeEntityRef(player)
                    inBondChain = true
                    pcall(function()
                        for i = 1, #foes do
                            local foe = foes[i]
                            if utils.IsHostileEnemy(foe) and foe.Position ~= nil then
                                local dist = TwinboundKnot.PointToSegmentDistance(foe.Position, player.Position, otherTwin.Position)
                                if dist <= CHAIN_HIT_WIDTH then
                                    if type(foe.TakeDamage) == "function" then
                                        pcall(foe.TakeDamage, foe, chainDmg, 0, srcRef, 0)
                                    end
                                    if type(foe.AddBurn) == "function" then
                                        pcall(foe.AddBurn, foe, srcRef, CHAIN_BURN_DURATION, CHAIN_BURN_DMG)
                                    end
                                end
                            end
                        end
                    end)
                    inBondChain = false
                end
            end
        end
    end

    -- Non-recursive cache sync: only re-evaluate when our snapshot is missing or peer's raw stats shifted.
    -- Never subtract appliedBonus from post-pipeline player.Damage/MaxFireDelay (prevents 60-FPS loop on -0.75 clamp or late hooks).
    if not inEqualizeRefresh and CacheFlag ~= nil then
        local selfKey = utils.GetEntityKey(player)
        local raw = rawBaseStats[selfKey]
        local peerSnap = lastEqualizedPeer[selfKey]
        local otherRawDmg, otherRawTps = getEstimatedRawStats(otherTwin)
        local needsEval = (raw == nil or peerSnap == nil)
            or (math.abs(otherRawDmg - (peerSnap.otherDmg or -1)) > EQUALIZE_EPS)
            or (math.abs(otherRawTps - (peerSnap.otherTps or -1)) > EQUALIZE_EPS)
        if needsEval then
            if type(player.AddCacheFlags) == "function" and type(player.EvaluateItems) == "function" then
                inEqualizeRefresh = true
                player:AddCacheFlags(CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_FIREDELAY)
                player:EvaluateItems()
                inEqualizeRefresh = false
            end
        end
    end
end

local function onEvaluateCache(_, player, cacheFlag)
    if CacheFlag == nil or not hasTwinboundKnot(player) then
        return
    end
    local otherTwin = getOtherTwin(player)
    if otherTwin == nil or not hasTwinboundKnot(otherTwin) then
        return
    end

    local utils = getUtils()
    local selfKey = utils.GetEntityKey(player)
    local raw = rawBaseStats[selfKey] or {}
    local applied = appliedBonus[selfKey] or { damage = 0, tps = 0 }
    local peerSnap = lastEqualizedPeer[selfKey] or {}
    rawBaseStats[selfKey] = raw
    appliedBonus[selfKey] = applied
    lastEqualizedPeer[selfKey] = peerSnap

    -- Never call otherTwin:EvaluateItems() here; read otherTwin's non-recursive raw snapshot only.
    if cacheFlag == CacheFlag.CACHE_DAMAGE then
        local selfRawDmg = math.max(0, isFinite(player.Damage) and player.Damage or 3.5)
        raw.damage = selfRawDmg
        local otherRawDmg = getEstimatedRawStats(otherTwin)
        peerSnap.otherDmg = otherRawDmg
        local delta = math.max(0, (otherRawDmg - selfRawDmg) * EQUALIZE_RATIO)
        applied.damage = delta
        if delta > 0 then
            player.Damage = selfRawDmg + delta
        end
    elseif cacheFlag == CacheFlag.CACHE_FIREDELAY then
        local selfRawTps = delayToTps(player.MaxFireDelay)
        raw.tps = selfRawTps
        local _, otherRawTps = getEstimatedRawStats(otherTwin)
        peerSnap.otherTps = otherRawTps
        local deltaTps = math.max(0, (otherRawTps - selfRawTps) * EQUALIZE_RATIO)
        if deltaTps > 0 then
            utils.AddFlatTears(player, deltaTps)
        end
        -- Store actual post-clamp TPS delta (respecting -0.75 MaxFireDelay floor).
        applied.tps = math.max(0, delayToTps(player.MaxFireDelay) - selfRawTps)
    end
end

local function onEntityTakeDmg(_, entity, amount, flags)
    if entity == nil or type(entity.ToPlayer) ~= "function" then
        return nil
    end
    local player = entity:ToPlayer()
    if not hasTwinboundKnot(player) then
        return nil
    end
    if not isFinite(amount) or amount <= 0 or isFakeDamage(flags) then
        return nil
    end
    -- Only check pre-hit i-frames on the MC_ENTITY_TAKE_DMG fallback; MC_POST_ENTITY_TAKE_DMG fires after real damage already started i-frames.
    if not hasCallback("MC_POST_ENTITY_TAKE_DMG") then
        if type(player.IsInvincible) == "function" then
            local okInv, inv = pcall(player.IsInvincible, player)
            if okInv and inv == true then
                return nil
            end
        end
        if type(player.GetDamageCooldown) == "function" then
            local okCd, cd = pcall(player.GetDamageCooldown, player)
            if okCd and isFinite(cd) and cd > 0 then
                return nil
            end
        end
    end

    local now = getFrameCount()
    local utils = getUtils()
    local hurtKey = utils.GetEntityKey(player)
    if now < (lastHurtRetaliateFrame[hurtKey] or -999) + RETALIATE_HURT_COOLDOWN then
        return nil
    end

    local otherTwin = getOtherTwin(player)
    if otherTwin == nil or not hasTwinboundKnot(otherTwin) then
        return nil
    end

    lastHurtRetaliateFrame[hurtKey] = now
    if type(otherTwin.SetMinDamageCooldown) == "function" then
        pcall(otherTwin.SetMinDamageCooldown, otherTwin, RETALIATE_IFRAMES)
    end
    retaliateUntil[utils.GetEntityKey(otherTwin)] = now + RETALIATE_DURATION
    return nil
end

local function onPostFireTear(_, tear)
    if tear == nil then
        return
    end
    if type(tear.GetData) == "function" then
        local okData, d = pcall(tear.GetData, tear)
        if okData and type(d) == "table" and d.ApexTwinEcho == true then
            return
        end
    end

    local utils = getUtils()
    local owner = utils.ResolveOwnerPlayer(tear.SpawnerEntity)
    local hasRelic, def = hasTwinboundKnot(owner)
    if not hasRelic or def == nil then
        return
    end

    local otherTwin = getOtherTwin(owner)
    if otherTwin ~= nil and hasTwinboundKnot(otherTwin) then
        local okFlags, siblingFlags = pcall(function()
            return otherTwin.TearFlags
        end)
        if okFlags and siblingFlags ~= nil then
            local rng = (type(owner.GetCollectibleRNG) == "function") and owner:GetCollectibleRNG(def.itemId) or nil
            local roll = (rng ~= nil and type(rng.RandomFloat) == "function") and rng:RandomFloat() or 1.0
            if roll < TEAR_SHARE_CHANCE then
                utils.AddTearFlag(tear, siblingFlags)
            end
        end
    end

    -- Protective retaliation double counter-volley (tagged ApexTwinEcho = true to block recursion)
    local now = getFrameCount()
    local ownerKey = utils.GetEntityKey(owner)
    if now <= (retaliateUntil[ownerKey] or -1) then
        local vel = tear.Velocity or Vector(10, 0)
        local perp = Vector(-vel.Y, vel.X)
        if perp:LengthSquared() > 0 then
            perp = perp:Normalized() * 8.0
        else
            perp = Vector(0, 8.0)
        end
        local offsetPos = (tear.Position or owner.Position or Vector(320, 280)) + perp
        local echo = utils.SafeSpawnTear(owner, tear.Variant or 0, offsetPos, vel, tear.CollisionDamage, tear.Scale)
        if echo ~= nil then
            if tear.TearFlags ~= nil then
                utils.AddTearFlag(echo, tear.TearFlags)
            end
            if type(echo.GetData) == "function" then
                local okEchoData, ed = pcall(echo.GetData, echo)
                if okEchoData and type(ed) == "table" then
                    ed.ApexTwinEcho = true
                end
            end
        end
    end
end

local function ensureChainSprite()
    if chainNodeSprite ~= nil then
        return chainNodeSprite
    end
    if Sprite == nil then
        return nil
    end
    local ok, spr = pcall(function()
        local s = Sprite()
        s:Load("gfx/effects/apex_q5_aura.anm2", true)
        s:Play("Particle", true)
        s.Scale = Vector(0.32, 0.32)
        s.Color = Color(1.0, 0.78, 0.35, 0.85, 0.18, 0.08, 0.15)
        return s
    end)
    if ok then
        chainNodeSprite = spr
    end
    return chainNodeSprite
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
    local spr = ensureChainSprite()
    if spr == nil then
        return
    end

    local now = getFrameCount()
    local count = game:GetNumPlayers()
    for i = 0, count - 1 do
        local p = game:GetPlayer(i)
        if hasTwinboundKnot(p) then
            local other = getOtherTwin(p)
            if other ~= nil and hasTwinboundKnot(other) and isPairLeader(p, other)
                and p.Position ~= nil and other.Position ~= nil
                and p.Position:Distance(other.Position) <= CHAIN_MAX_SPAN then
                spr:SetFrame("Particle", now % 12)
                for s = 1, CHAIN_RENDER_SEGMENTS - 1 do
                    local t = s / CHAIN_RENDER_SEGMENTS
                    local worldPos = Vector(
                        p.Position.X + (other.Position.X - p.Position.X) * t,
                        p.Position.Y + (other.Position.Y - p.Position.Y) * t
                    )
                    local screenPos = utils.GetScreenRenderPos(room, worldPos, Vector(0, 0))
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
    if hasCallback("MC_POST_ADD_COLLECTIBLE") then
        mod:RemoveCallback(ModCallbacks.MC_POST_ADD_COLLECTIBLE, onPostAddCollectible)
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    mod:RemoveCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
    if hasCallback("MC_POST_ENTITY_TAKE_DMG") then
        mod:RemoveCallback(ModCallbacks.MC_POST_ENTITY_TAKE_DMG, onEntityTakeDmg)
    else
        mod:RemoveCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, onEntityTakeDmg)
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_FIRE_TEAR, onPostFireTear)
    mod:RemoveCallback(ModCallbacks.MC_POST_RENDER, onPostRender)
end

function TwinboundKnot.Init(mod, ctx)
    if modRef ~= nil then
        unregisterCallbacks(modRef)
    end

    modRef = mod
    CompatRef = ctx and ctx.Compat or nil
    RegistryRef = ctx and ctx.Registry or nil
    SaveManagerRef = ctx and ctx.SaveManager or nil
    UtilsRef = (ctx and ctx.Utils) or defaultUtils

    isMirroringTwin = false
    inBondChain = false
    inEqualizeRefresh = false
    lastChainTick = {}
    rawBaseStats = {}
    appliedBonus = {}
    lastEqualizedPeer = {}
    lastHurtRetaliateFrame = {}
    retaliateUntil = {}
    chainNodeSprite = nil

    if not modRef or type(modRef.AddCallback) ~= "function" then
        return
    end

    modRef:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    if hasCallback("MC_POST_ADD_COLLECTIBLE") then
        modRef:AddCallback(ModCallbacks.MC_POST_ADD_COLLECTIBLE, onPostAddCollectible)
    end
    modRef:AddCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    modRef:AddCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
    if hasCallback("MC_POST_ENTITY_TAKE_DMG") then
        modRef:AddCallback(ModCallbacks.MC_POST_ENTITY_TAKE_DMG, onEntityTakeDmg, EntityType.ENTITY_PLAYER)
    else
        modRef:AddCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, onEntityTakeDmg, EntityType.ENTITY_PLAYER)
    end
    modRef:AddCallback(ModCallbacks.MC_POST_FIRE_TEAR, onPostFireTear)
    modRef:AddCallback(ModCallbacks.MC_POST_RENDER, onPostRender)
end

return TwinboundKnot
