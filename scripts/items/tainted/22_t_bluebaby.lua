-- #22 Tainted ??? Q5 Relic: Elemental Cesspool (元素化粪池)
-- Unifies elemental classification across thrown ENTITY_POOP (245), GRID_POOP (14),
-- poop/fart/hallowed ENTITY_EFFECTs, and PoopSpellType queue transitions.
-- Distinct elemental pairs trigger zero-self-damage room reactions:
--   * Fire + Poison -> Room-wide Magma Burst (3.5x dmg + burn + poison, shot clear)
--   * Holy + Any    -> Up to 4 Sacred Light Pillars (3.0x) + 4 empowered blue flies
--   * Creep + Any   -> Room-wide Corrosive Slow + poison (2.2x) + green creep + 6 radial tears
-- Every reaction refills +2 poop mana, grants +2 persisted highTierCharges
-- (auto-promoting basic poops into distinct elements), and stacks a 180f Alchemical Surge.
-- Strict inElementalReaction + ApexReactionVfx + ignoredReactionEntities guards prevent recursion.

local defaultUtils = require("scripts.core.utils")

local ElementalCesspool = {
    Key = "t_bluebaby",
}

local REACTION_RADIUS = 135.0
local REACTION_COOLDOWN = 15
local NODE_LIFETIME = 180
local MAX_HIGH_TIER_CHARGES = 8

local MAGMA_DMG_MULT = 3.5
local MAGMA_BULLET_RADIUS = 160.0
local HOLY_DMG_MULT = 3.0
local HOLY_MAX_TARGETS = 4
local HOLY_FLY_COUNT = 4
local CORROSIVE_DMG_MULT = 2.2
local CORROSIVE_TEAR_COUNT = 6
local CASCADE_DMG_MULT = 2.0
local CASCADE_RADIUS = 160.0

local SURGE_DURATION = 180
local SURGE_MAX_STACKS = 3
local SURGE_DMG_PER_STACK = 0.20
local SURGE_TPS_PER_STACK = 0.60

local PROMOTE_CYCLE = { "fire", "poison", "holy", "creep" }

local modRef = nil
local CompatRef = nil
local RegistryRef = nil
local SaveManagerRef = nil
local UtilsRef = defaultUtils

local gameStarted = false
local inElementalReaction = false
local reactionCount = 0
local elementNodes = {}
local naturalGridPoops = {}
local retiredEpKeys = {}
local ignoredReactionEntities = {}
local lastReactionFrame = {}
local surgeStates = {}
local prevSpellSlot0 = {}
local prevPoopMana = {}
local fallbackRelicData = {}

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

local function hasCesspool(player)
    if player == nil or isPuppetPlayer(player) or isCoopGhost(player) then
        return false, nil
    end
    return getUtils().HasRelic(player, ElementalCesspool.Key, RegistryRef)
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
        local loaded = SaveManagerRef.GetRelicData(player, ElementalCesspool.Key)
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
    if not isFinite(data.highTierCharges) or data.highTierCharges < 0 then
        data.highTierCharges = 0
    else
        data.highTierCharges = math.min(MAX_HIGH_TIER_CHARGES, math.floor(data.highTierCharges))
    end
    if not isFinite(data.promoteCursor) or data.promoteCursor < 1 then
        data.promoteCursor = 1
    else
        data.promoteCursor = math.floor(data.promoteCursor)
    end
    return data
end

local function cloneVec(pos)
    if pos == nil then
        return Vector(0, 0)
    end
    return Vector(pos.X or 0, pos.Y or 0)
end

local function makeEntityRef(entity)
    return getUtils().MakeEntityRef(entity)
end

local function isReactionVfx(entity)
    if entity == nil then
        return false
    end
    local key = getUtils().GetEntityKey(entity)
    if ignoredReactionEntities[key] then
        return true
    end
    if type(entity.GetData) == "function" then
        local okData, d = pcall(entity.GetData, entity)
        if okData and type(d) == "table" and d.ApexReactionVfx == true then
            return true
        end
    end
    return false
end

local function markReactionVfx(entity)
    if entity == nil then
        return
    end
    ignoredReactionEntities[getUtils().GetEntityKey(entity)] = true
    if type(entity.GetData) == "function" then
        local okData, d = pcall(entity.GetData, entity)
        if okData and type(d) == "table" then
            d.ApexReactionVfx = true
        end
    end
end

local function spawnTaggedEffect(variant, pos, player, timeout)
    if Isaac == nil or type(Isaac.Spawn) ~= "function" or variant == nil then
        return nil
    end
    local ok, rawEff = pcall(Isaac.Spawn, EntityType.ENTITY_EFFECT, variant, 0, cloneVec(pos), Vector(0, 0), player)
    if not ok or rawEff == nil then
        return nil
    end
    local eff = (type(rawEff.ToEffect) == "function" and rawEff:ToEffect()) or rawEff
    markReactionVfx(eff)
    if timeout ~= nil then
        pcall(function()
            if type(eff.SetTimeout) == "function" then
                eff:SetTimeout(timeout)
            else
                eff.Timeout = timeout
            end
        end)
    end
    return eff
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

local function refreshSurgeCache(player)
    if player == nil or CacheFlag == nil then
        return
    end
    if type(player.AddCacheFlags) == "function" and type(player.EvaluateItems) == "function" then
        player:AddCacheFlags(CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_FIREDELAY)
        player:EvaluateItems()
    end
end

local function grantReactionRewards(player, slotKey, now)
    local rData = getOrInitRelicData(player)
    rData.highTierCharges = math.min(MAX_HIGH_TIER_CHARGES, (rData.highTierCharges or 0) + 2)

    if type(player.AddPoopMana) == "function" then
        pcall(player.AddPoopMana, player, 2)
        if type(player.GetPoopMana) == "function" then
            local okM, m = pcall(player.GetPoopMana, player)
            if okM and isFinite(m) then
                prevPoopMana[slotKey] = m
            end
        end
    elseif Isaac ~= nil and type(Isaac.Spawn) == "function" and PickupVariant ~= nil and PickupVariant.PICKUP_POOP ~= nil then
        for i = 1, 2 do
            local off = Vector(i == 1 and -14 or 14, 0)
            pcall(Isaac.Spawn, EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_POOP, 0, cloneVec(player.Position) + off, Vector(0, 0), player)
        end
    end

    local surge = surgeStates[slotKey] or { stacks = 0, expireFrame = 0 }
    surge.stacks = math.min(SURGE_MAX_STACKS, (surge.stacks or 0) + 1)
    surge.expireFrame = now + SURGE_DURATION
    surgeStates[slotKey] = surge
    refreshSurgeCache(player)
end

local function executeElementalReaction(player, slotKey, elemA, elemB, center, now)
    local utils = getUtils()
    local baseDmg = math.max(1.0, isFinite(player.Damage) and player.Damage or 3.5)
    local srcRef = makeEntityRef(player)
    local isFirePoison = (elemA == "fire" and elemB == "poison") or (elemA == "poison" and elemB == "fire")
    local isHoly = (elemA == "holy" or elemB == "holy")
    local isCreep = (elemA == "creep" or elemB == "creep")

    inElementalReaction = true
    pcall(function()
        local foes = snapshotHostileEnemies()

        if isFirePoison then
            -- Non-self-damaging room-wide Magma Burst (direct hostile damage only; never BombExplosionEffects)
            local dmg = baseDmg * MAGMA_DMG_MULT
            for i = 1, #foes do
                local foe = foes[i]
                if type(foe.TakeDamage) == "function" then
                    pcall(foe.TakeDamage, foe, dmg, 0, srcRef, 0)
                end
                if type(foe.AddBurn) == "function" then
                    pcall(foe.AddBurn, foe, srcRef, 60, math.max(1.0, baseDmg * 0.5))
                end
                if type(foe.AddPoison) == "function" then
                    pcall(foe.AddPoison, foe, srcRef, 60, math.max(1.0, baseDmg * 0.5))
                end
            end
            utils.ClearEnemyProjectiles(center, MAGMA_BULLET_RADIUS)
            if EffectVariant ~= nil then
                -- Use passive non-spawning VFX (never FIRE_WAVE, which emits live child FIRE_JETs on later frames).
                local vfx = spawnTaggedEffect(EffectVariant.BLOOD_EXPLOSION or EffectVariant.POOF01, center, player, 25)
                if vfx ~= nil and Color ~= nil then
                    pcall(function()
                        vfx.Color = Color(1.0, 0.45, 0.12, 0.95, 0.25, 0.08, 0)
                    end)
                end
            end
            if SoundEffect ~= nil and SoundEffect.SOUND_EXPLOSION_STRONG ~= nil then
                utils.PlaySound(SoundEffect.SOUND_EXPLOSION_STRONG, 0.85, 1.0)
            end
        elseif isHoly then
            -- Sacred Light Pillars + 4 empowered blue flies
            local dmg = baseDmg * HOLY_DMG_MULT
            local struck = 0
            for i = 1, #foes do
                if struck >= HOLY_MAX_TARGETS then
                    break
                end
                local foe = foes[i]
                struck = struck + 1
                if EffectVariant ~= nil and EffectVariant.CRACK_THE_SKY ~= nil then
                    spawnTaggedEffect(EffectVariant.CRACK_THE_SKY, foe.Position or center, player, 20)
                end
                if type(foe.TakeDamage) == "function" then
                    pcall(foe.TakeDamage, foe, dmg, 0, srcRef, 0)
                end
            end
            if struck == 0 and EffectVariant ~= nil and EffectVariant.CRACK_THE_SKY ~= nil then
                spawnTaggedEffect(EffectVariant.CRACK_THE_SKY, center, player, 20)
            end
            if type(player.AddBlueFlies) == "function" then
                for _ = 1, HOLY_FLY_COUNT do
                    local okFly, fly = pcall(player.AddBlueFlies, player, 1, center, nil)
                    if okFly and fly ~= nil then
                        pcall(function()
                            fly.CollisionDamage = math.max(10.0, baseDmg * 2.5)
                        end)
                    end
                end
            end
            if SoundEffect ~= nil and SoundEffect.SOUND_HOLY ~= nil then
                utils.PlaySound(SoundEffect.SOUND_HOLY, 0.85, 1.05)
            end
        elseif isCreep then
            -- Room-wide corrosive slow + poison + green creep + 6 radial airborne tears
            local dmg = baseDmg * CORROSIVE_DMG_MULT
            local slowColor = (Color ~= nil) and Color(0.55, 0.9, 0.45, 1, 0, 0, 0) or nil
            for i = 1, #foes do
                local foe = foes[i]
                if type(foe.AddSlowing) == "function" then
                    pcall(foe.AddSlowing, foe, srcRef, 150, 0.55, slowColor)
                end
                if type(foe.AddPoison) == "function" then
                    pcall(foe.AddPoison, foe, srcRef, 90, math.max(1.0, baseDmg * 0.4))
                end
                if type(foe.TakeDamage) == "function" then
                    pcall(foe.TakeDamage, foe, dmg, 0, srcRef, 0)
                end
            end
            if EffectVariant ~= nil and EffectVariant.PLAYER_CREEP_GREEN ~= nil then
                spawnTaggedEffect(EffectVariant.PLAYER_CREEP_GREEN, center, player, 150)
            end
            local stepDeg = 360.0 / CORROSIVE_TEAR_COUNT
            for i = 0, CORROSIVE_TEAR_COUNT - 1 do
                local dir = Vector.FromAngle(i * stepDeg)
                local tear = utils.SafeSpawnTear(player, 0, center, dir * 9.5, baseDmg * 0.9, 1.05)
                if tear ~= nil and TearFlags ~= nil then
                    if TearFlags.TEAR_POISON ~= nil then utils.AddTearFlag(tear, TearFlags.TEAR_POISON) end
                    if TearFlags.TEAR_SLOW ~= nil then utils.AddTearFlag(tear, TearFlags.TEAR_SLOW) end
                    markReactionVfx(tear)
                end
            end
            if SoundEffect ~= nil and SoundEffect.SOUND_FART ~= nil then
                utils.PlaySound(SoundEffect.SOUND_FART, 0.85, 0.85)
            end
        else
            -- Alchemical Cascade for other distinct pairs (e.g. Fire/Poison + Earth)
            local dmg = baseDmg * CASCADE_DMG_MULT
            for i = 1, #foes do
                local foe = foes[i]
                if foe.Position ~= nil and foe.Position:Distance(center) <= CASCADE_RADIUS then
                    if type(foe.TakeDamage) == "function" then
                        pcall(foe.TakeDamage, foe, dmg, 0, srcRef, 0)
                    end
                    if (elemA == "fire" or elemB == "fire") and type(foe.AddBurn) == "function" then
                        pcall(foe.AddBurn, foe, srcRef, 45, math.max(1.0, baseDmg * 0.4))
                    elseif (elemA == "poison" or elemB == "poison") and type(foe.AddPoison) == "function" then
                        pcall(foe.AddPoison, foe, srcRef, 45, math.max(1.0, baseDmg * 0.4))
                    end
                end
            end
            if type(player.AddBlueFlies) == "function" then
                pcall(player.AddBlueFlies, player, 2, center, nil)
            end
            if EffectVariant ~= nil and EffectVariant.POOF01 ~= nil then
                spawnTaggedEffect(EffectVariant.POOF01, center, player, 20)
            end
        end
    end)
    inElementalReaction = false

    reactionCount = reactionCount + 1
    lastReactionFrame[slotKey] = now
    grantReactionRewards(player, slotKey, now)
end

local function registerElementNode(nodeKey, rawElement, pos, now, player, isNatural)
    if nodeKey == nil or rawElement == nil or pos == nil then
        return nil
    end
    local existing = elementNodes[nodeKey]
    if existing ~= nil then
        existing.pos = cloneVec(pos)
        return existing
    end

    local element = rawElement
    -- Never spend highTierCharges auto-promoting untouched natural room layout poops.
    if element == "earth" and not isNatural and player ~= nil then
        local rData = getOrInitRelicData(player)
        if (rData.highTierCharges or 0) > 0 then
            rData.highTierCharges = rData.highTierCharges - 1
            local idx = ((rData.promoteCursor - 1) % #PROMOTE_CYCLE) + 1
            element = PROMOTE_CYCLE[idx]
            rData.promoteCursor = (idx % #PROMOTE_CYCLE) + 1
        end
    end

    local node = {
        key = nodeKey,
        element = element,
        rawElement = rawElement,
        pos = cloneVec(pos),
        createdFrame = now,
        expireFrame = now + NODE_LIFETIME,
        reacted = false,
        isNatural = isNatural == true,
    }
    elementNodes[nodeKey] = node
    return node
end

local function adoptLandedEntityPoopNode(gpKey, rawElement, pos, liveEpKeys)
    if gpKey == nil or rawElement == nil or pos == nil then
        return nil
    end
    local bestKey = nil
    local bestNode = nil
    local bestVanished = false
    local bestDist = math.huge
    for key, node in pairs(elementNodes) do
        if node ~= nil and not node.isNatural and key:sub(1, 3) == "ep:"
            and node.rawElement == rawElement and node.pos ~= nil then
            local dist = node.pos:Distance(pos)
            if dist <= 56.0 then
                local vanished = not (liveEpKeys ~= nil and liveEpKeys[key] == true)
                if bestKey == nil
                    or (vanished and not bestVanished)
                    or (vanished == bestVanished and dist < bestDist) then
                    bestKey = key
                    bestNode = node
                    bestVanished = vanished
                    bestDist = dist
                end
            end
        end
    end
    if bestKey == nil or bestNode == nil then
        return nil
    end
    elementNodes[bestKey] = nil
    retiredEpKeys[bestKey] = true
    local adopted = {
        key = gpKey,
        element = bestNode.element,
        rawElement = bestNode.rawElement,
        pos = cloneVec(pos),
        createdFrame = bestNode.createdFrame,
        expireFrame = bestNode.expireFrame,
        reacted = bestNode.reacted == true,
        isNatural = false,
    }
    elementNodes[gpKey] = adopted
    return adopted
end

local function hasSameFrameEntityNodeNear(pos, radius, now)
    if pos == nil then
        return false
    end
    for key, node in pairs(elementNodes) do
        if node ~= nil and node.createdFrame == now and not node.isNatural
            and (key:sub(1, 3) == "ep:" or key:sub(1, 3) == "ef:" or key:sub(1, 3) == "gp:")
            and node.pos ~= nil and node.pos:Distance(pos) <= radius then
            return true
        end
    end
    return false
end

local function snapshotNaturalGridPoops()
    naturalGridPoops = {}
    local game = getGame()
    local room = (game and type(game.GetRoom) == "function") and game:GetRoom() or nil
    if room == nil or type(room.GetGridSize) ~= "function" or type(room.GetGridEntity) ~= "function" then
        return
    end
    local gridPoopType = (GridEntityType ~= nil and GridEntityType.GRID_POOP) or 14
    local gridSize = room:GetGridSize() or 0
    for idx = 0, gridSize - 1 do
        local grid = room:GetGridEntity(idx)
        if grid ~= nil and type(grid.GetType) == "function" and grid:GetType() == gridPoopType then
            if (grid.State or 0) < 1000 then
                naturalGridPoops[idx] = true
            end
        end
    end
end

local function scanRoomElements(player, now)
    local utils = getUtils()

    -- 1. Thrown / spawned Entity Poops (EntityType.ENTITY_POOP = 245)
    local liveEpKeys = {}
    local poopType = (EntityType ~= nil and EntityType.ENTITY_POOP) or 245
    if Isaac ~= nil and type(Isaac.FindByType) == "function" then
        local ePoops = Isaac.FindByType(poopType) or {}
        for i = 1, #ePoops do
            local ent = ePoops[i]
            if ent ~= nil and (type(ent.Exists) ~= "function" or ent:Exists())
                and not isReactionVfx(ent) and ent.Position ~= nil then
                local elem = ElementalCesspool.ClassifyEntityPoopVariant(ent.Variant)
                local epKey = "ep:" .. utils.GetEntityKey(ent)
                if elem ~= nil and not retiredEpKeys[epKey] then
                    liveEpKeys[epKey] = true
                    registerElementNode(epKey, elem, ent.Position, now, player, false)
                end
            end
        end

        -- 2. Poop / creep / fart / hallowed effects
        local effects = Isaac.FindByType(EntityType.ENTITY_EFFECT) or {}
        for i = 1, #effects do
            local eff = effects[i]
            if eff ~= nil and (type(eff.Exists) ~= "function" or eff:Exists())
                and not isReactionVfx(eff) and eff.Position ~= nil then
                local elem = ElementalCesspool.ClassifyEffectVariant(eff.Variant)
                if elem ~= nil then
                    registerElementNode("ef:" .. utils.GetEntityKey(eff), elem, eff.Position, now, player)
                end
            end
        end
    end

    -- 3. Grid Poops (GridEntityType.GRID_POOP = 14)
    local game = getGame()
    local room = (game and type(game.GetRoom) == "function") and game:GetRoom() or nil
    if room ~= nil and type(room.GetGridSize) == "function" and type(room.GetGridEntity) == "function" then
        local gridPoopType = (GridEntityType ~= nil and GridEntityType.GRID_POOP) or 14
        local gridSize = room:GetGridSize() or 0
        for idx = 0, gridSize - 1 do
            local grid = room:GetGridEntity(idx)
            if grid ~= nil and type(grid.GetType) == "function" and grid:GetType() == gridPoopType then
                local stateVal = grid.State or 0
                if stateVal < 1000 then
                    local variant = (type(grid.GetVariant) == "function" and grid:GetVariant())
                        or (grid.Desc and grid.Desc.Variant)
                        or 0
                    local seed = (grid.Desc and grid.Desc.SpawnSeed) or idx
                    local elem = ElementalCesspool.ClassifyGridPoopVariant(variant)
                    local pos = grid.Position or (type(room.GetGridPosition) == "function" and room:GetGridPosition(idx))
                    if elem ~= nil and pos ~= nil then
                        local gpKey = "gp:" .. tostring(idx) .. ":" .. tostring(seed)
                        local isNat = naturalGridPoops[idx] == true
                        if elementNodes[gpKey] ~= nil then
                            elementNodes[gpKey].pos = cloneVec(pos)
                        elseif not isNat and adoptLandedEntityPoopNode(gpKey, elem, pos, liveEpKeys) ~= nil then
                            -- Handled by adopting the landing thrown ENTITY_POOP node without self-reacting.
                        else
                            registerElementNode(gpKey, elem, pos, now, player, isNat)
                        end
                    end
                end
            end
        end
    end

    -- 4. PoopSpellType slot-0 transition tracking (strict mana drop blocks 0-mana Hold-swap exploit;
    -- deduplicates against same-frame spawned ENTITY_POOP / ENTITY_EFFECT near player).
    if type(player.GetPoopSpell) == "function" then
        local slotKey = getSlotKey(player)
        local okSp, curSpell = pcall(player.GetPoopSpell, player, 0)
        local curMana = (type(player.GetPoopMana) == "function" and player:GetPoopMana()) or 0
        if okSp and type(curSpell) == "number" then
            local prevSpell = prevSpellSlot0[slotKey]
            local lastMana = prevPoopMana[slotKey]
            if prevSpell ~= nil and prevSpell ~= 0 and curSpell ~= prevSpell
                and lastMana ~= nil and curMana < lastMana
                and player.Position ~= nil
                and not hasSameFrameEntityNodeNear(player.Position, 96.0, now) then
                local elem = ElementalCesspool.ClassifyPoopSpell(prevSpell)
                if elem ~= nil then
                    registerElementNode("sp:" .. slotKey .. ":" .. tostring(now) .. ":" .. tostring(prevSpell), elem, player.Position, now, player, false)
                end
            end
            prevSpellSlot0[slotKey] = curSpell
        end
        prevPoopMana[slotKey] = curMana
    end
end

local function tryTriggerReaction(player, slotKey, now)
    if inElementalReaction then
        return false
    end
    if now < (lastReactionFrame[slotKey] or -999) + REACTION_COOLDOWN then
        return false
    end

    local active = {}
    for k, node in pairs(elementNodes) do
        if now > (node.expireFrame or 0) then
            elementNodes[k] = nil
        elseif not node.reacted then
            active[#active + 1] = node
        end
    end

    if #active < 2 then
        return false
    end

    table.sort(active, function(a, b)
        return a.key < b.key
    end)

    for i = 1, #active - 1 do
        local a = active[i]
        for j = i + 1, #active do
            local b = active[j]
            if not (a.isNatural and b.isNatural)
                and a.element ~= b.element
                and a.pos:Distance(b.pos) <= REACTION_RADIUS then
                a.reacted = true
                b.reacted = true
                local mid = Vector((a.pos.X + b.pos.X) * 0.5, (a.pos.Y + b.pos.Y) * 0.5)
                executeElementalReaction(player, slotKey, a.element, b.element, mid, now)
                return true
            end
        end
    end
    return false
end

local function resetRoomState()
    inElementalReaction = false
    elementNodes = {}
    naturalGridPoops = {}
    retiredEpKeys = {}
    ignoredReactionEntities = {}
    lastReactionFrame = {}
end

-- Pure testable helpers

function ElementalCesspool.ClassifyEntityPoopVariant(variant)
    if type(variant) ~= "number" then
        return nil
    end
    local ep = EntityPoopVariant or {}
    if variant == (ep.FLAMING or 13) then
        return "fire"
    elseif variant == (ep.STINKY or 14) or variant == (ep.BLACK or 15) then
        return "poison"
    elseif variant == (ep.HOLY or 16) then
        return "holy"
    end
    return "earth"
end

function ElementalCesspool.ClassifyGridPoopVariant(variant)
    if type(variant) ~= "number" then
        return nil
    end
    local gp = GridPoopVariant or {}
    if variant == (gp.RED or 1) then
        return "fire"
    elseif variant == (gp.HOLY or 6) then
        return "holy"
    elseif variant == (gp.BLACK or 5) or variant == (gp.CHARMING or 11) then
        return "poison"
    end
    return "earth"
end

function ElementalCesspool.ClassifyEffectVariant(variant)
    if type(variant) ~= "number" or EffectVariant == nil then
        return nil
    end
    if variant == EffectVariant.CREEP_LIQUID_POOP
        or variant == EffectVariant.CREEP_SLIPPERY_BROWN
        or variant == EffectVariant.CREEP_SLIPPERY_BROWN_GROWING
        or variant == EffectVariant.CREEP_BROWN then
        return "creep"
    elseif variant == EffectVariant.FART
        or variant == EffectVariant.FART_RING
        or variant == EffectVariant.FARTWAVE
        or variant == EffectVariant.BROWN_CLOUD
        or variant == EffectVariant.SMOKE_CLOUD then
        return "poison"
    elseif variant == EffectVariant.HALLOWED_GROUND
        or variant == EffectVariant.PLAYER_CREEP_HOLYWATER
        or variant == EffectVariant.PLAYER_CREEP_HOLYWATER_TRAIL then
        return "holy"
    elseif variant == EffectVariant.FIRE_JET
        or variant == EffectVariant.FIRE_WAVE then
        return "fire"
    end
    return nil
end

function ElementalCesspool.ClassifyPoopSpell(spellType)
    if type(spellType) ~= "number" or PoopSpellType == nil then
        return nil
    end
    if spellType == PoopSpellType.SPELL_BURNING or spellType == PoopSpellType.SPELL_BOMB then
        return "fire"
    elseif spellType == PoopSpellType.SPELL_STINKY
        or spellType == PoopSpellType.SPELL_FART
        or spellType == PoopSpellType.SPELL_BLACK then
        return "poison"
    elseif spellType == PoopSpellType.SPELL_HOLY then
        return "holy"
    elseif spellType == PoopSpellType.SPELL_LIQUID or spellType == PoopSpellType.SPELL_DIARRHEA then
        return "creep"
    elseif spellType == PoopSpellType.SPELL_POOP
        or spellType == PoopSpellType.SPELL_CORNY
        or spellType == PoopSpellType.SPELL_STONE then
        return "earth"
    end
    return nil
end

function ElementalCesspool.GetReactionCount()
    return reactionCount
end

-- Callbacks

local function onPostGameStarted()
    gameStarted = true
    reactionCount = 0
    surgeStates = {}
    prevSpellSlot0 = {}
    prevPoopMana = {}
    fallbackRelicData = {}
    resetRoomState()
    -- Real Isaac fires MC_POST_NEW_ROOM before MC_POST_GAME_STARTED on start/Continue;
    -- re-snapshot starting/continued room natural grid poops immediately after resetting state.
    snapshotNaturalGridPoops()
end

local function onPreGameExit()
    gameStarted = false
    surgeStates = {}
    prevSpellSlot0 = {}
    prevPoopMana = {}
    resetRoomState()
end

local function onPreChangeRoom()
    resetRoomState()
end

local function onPostNewRoom()
    resetRoomState()
    snapshotNaturalGridPoops()
end

local function onPostEffectInit(_, effect)
    if effect == nil then
        return
    end
    if inElementalReaction then
        markReactionVfx(effect)
    end
end

local function onPostPeffectUpdate(_, player)
    if not hasCesspool(player) then
        return
    end
    local now = getFrameCount()
    local slotKey = getSlotKey(player)

    scanRoomElements(player, now)
    tryTriggerReaction(player, slotKey, now)

    local surge = surgeStates[slotKey]
    if surge ~= nil and (surge.stacks or 0) > 0 and now > (surge.expireFrame or 0) then
        surge.stacks = 0
        refreshSurgeCache(player)
    end
end

local function onEvaluateCache(_, player, cacheFlag)
    if CacheFlag == nil or not hasCesspool(player) then
        return
    end
    local surge = surgeStates[getSlotKey(player)]
    local stacks = (surge ~= nil and surge.stacks) or 0
    if stacks <= 0 then
        return
    end
    if cacheFlag == CacheFlag.CACHE_DAMAGE then
        player.Damage = math.max(0, isFinite(player.Damage) and player.Damage or 3.5) * (1.0 + stacks * SURGE_DMG_PER_STACK)
    elseif cacheFlag == CacheFlag.CACHE_FIREDELAY then
        getUtils().AddFlatTears(player, stacks * SURGE_TPS_PER_STACK)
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
    mod:RemoveCallback(ModCallbacks.MC_POST_EFFECT_INIT, onPostEffectInit)
    mod:RemoveCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    mod:RemoveCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
end

function ElementalCesspool.Init(mod, ctx)
    if modRef ~= nil then
        unregisterCallbacks(modRef)
    end

    modRef = mod
    CompatRef = ctx and ctx.Compat or nil
    RegistryRef = ctx and ctx.Registry or nil
    SaveManagerRef = ctx and ctx.SaveManager or nil
    UtilsRef = (ctx and ctx.Utils) or defaultUtils

    gameStarted = false
    reactionCount = 0
    surgeStates = {}
    prevSpellSlot0 = {}
    prevPoopMana = {}
    fallbackRelicData = {}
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
    modRef:AddCallback(ModCallbacks.MC_POST_EFFECT_INIT, onPostEffectInit)
    modRef:AddCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    modRef:AddCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
end

return ElementalCesspool
