-- #27 Tainted Eden Q5 Relic: Glitch Kernel (故障核心)
-- Soulbound (tags="quest", never rerolled). When a genuine hit triggers T. Eden's
-- inventory reroll (confirmed by MC_POST_TRIGGER_COLLECTIBLE_REMOVED on the hit
-- frame, ignoring self-damage that does not reroll):
--   1. Biases newly rolled collectibles +1 quality higher, preferring the original
--      pool first and falling back to high-tier pools when exhausted (never Breakfast).
--   2. Unleashes a room-wide bullet-clearing Data Pulse (Utils.ClearEnemyProjectiles).
--   3. Enforces a non-lethal HP protection lock: post-reroll HP cannot drop below
--      max(2 half-hearts, preHitTotalHalf - 2), including blocking reroll-container
--      deaths while never resurrecting genuinely lethal hits.

local defaultCompat = require("scripts.core.compat")
local defaultUtils = require("scripts.core.utils")

local GlitchKernel = {
    Key = "t_eden",
}

local PULSE_RADIUS = 1000.0
local MIN_PROTECTED_HALF_HEARTS = 2

local HIGH_TIER_POOL_NAMES = {
    "POOL_ANGEL",
    "POOL_DEVIL",
    "POOL_SECRET",
    "POOL_PLANETARIUM",
    "POOL_ULTRA_SECRET",
    "POOL_TREASURE",
}

local modRef = nil
local CompatRef = defaultCompat
local RegistryRef = nil
local SaveManagerRef = nil
local UtilsRef = defaultUtils

local gameStarted = false
local activeHitWindows = {}
local inGlitchPoolScan = false
local inHpProtectionLock = false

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

local function hasGlitchKernel(player)
    if player == nil or isPuppetPlayer(player) or isCoopGhost(player) then
        return false, nil
    end
    return getUtils().HasRelic(player, GlitchKernel.Key, RegistryRef)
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

local function getBreakfastId()
    return (CollectibleType ~= nil and type(CollectibleType.COLLECTIBLE_BREAKFAST) == "number")
        and CollectibleType.COLLECTIBLE_BREAKFAST
        or 25
end

local function getTotalHalfHearts(player)
    if player == nil then
        return 0
    end
    -- Real Isaac (DEVLOG #4): GetHearts() already counts red hearts inside filled bone hearts;
    -- empty bone hearts add 1 hit of survivability (not 2). Include eternal hearts too.
    local red = (type(player.GetHearts) == "function") and (player:GetHearts() or 0) or 0
    local soul = (type(player.GetSoulHearts) == "function") and (player:GetSoulHearts() or 0) or 0
    local bone = (type(player.GetBoneHearts) == "function") and (player:GetBoneHearts() or 0) or 0
    local eternal = (type(player.GetEternalHearts) == "function") and (player:GetEternalHearts() or 0) or 0
    return red + soul + bone + eternal
end

local function hasConfigTag(cfg, mask)
    if cfg == nil or type(mask) ~= "number" or mask == 0 then
        return false
    end
    if type(cfg.HasTags) == "function" then
        local ok, res = pcall(cfg.HasTags, cfg, mask)
        if ok then
            return res == true
        end
    end
    if type(cfg.Tags) == "number" then
        return (cfg.Tags & mask) == mask
    end
    return false
end

local function isEligibleCandidate(player, itemId, rolledIds, expectedType)
    if type(itemId) ~= "number" or itemId <= 0 then
        return false, 0
    end
    if itemId == getBreakfastId() then
        return false, 0
    end
    if rolledIds ~= nil and rolledIds[itemId] then
        return false, 0
    end
    if RegistryRef ~= nil and type(RegistryRef.IsApexRelic) == "function" and RegistryRef.IsApexRelic(itemId) then
        return false, 0
    end
    if Isaac == nil or type(Isaac.GetItemConfig) ~= "function" then
        return false, 0
    end
    local itemConfig = Isaac.GetItemConfig()
    if not itemConfig or type(itemConfig.GetCollectible) ~= "function" then
        return false, 0
    end
    local cfg = itemConfig:GetCollectible(itemId)
    if not cfg then
        return false, 0
    end
    local okHidden, hidden = pcall(function()
        return cfg.Hidden
    end)
    if okHidden and hidden == true then
        return false, 0
    end
    if type(cfg.IsAvailable) == "function" then
        local okAvail, avail = pcall(cfg.IsAvailable, cfg)
        if okAvail and avail ~= true then
            return false, 0
        end
    end
    local questMask = (ItemConfig ~= nil and type(ItemConfig.TAG_QUEST) == "number")
        and ItemConfig.TAG_QUEST
        or (1 << 15)
    if hasConfigTag(cfg, questMask) then
        return false, 0
    end
    if ItemConfig ~= nil and type(ItemConfig.TAG_NO_EDEN) == "number" and ItemConfig.TAG_NO_EDEN ~= 0 then
        if hasConfigTag(cfg, ItemConfig.TAG_NO_EDEN) then
            return false, 0
        end
    end
    if expectedType ~= nil and type(cfg.Type) == "number" then
        local activeType = (ItemType ~= nil and ItemType.ITEM_ACTIVE) or 3
        if expectedType == activeType then
            if cfg.Type ~= activeType then
                return false, 0
            end
        elseif cfg.Type == activeType then
            return false, 0
        end
    end
    if player ~= nil and type(player.GetCollectibleNum) == "function" then
        local okNum, num = pcall(player.GetCollectibleNum, player, itemId, true, false)
        if okNum and isFinite(num) and num > 0 then
            return false, 0
        end
    end
    return true, tonumber(cfg.Quality) or 0
end

local function collectPoolCandidates(itemPool, poolType, player, minQuality, rolledIds, expectedType)
    local out = {}
    if itemPool == nil or type(itemPool.GetCollectiblesFromPool) ~= "function" or type(poolType) ~= "number" then
        return out
    end
    local okList, list = pcall(itemPool.GetCollectiblesFromPool, itemPool, poolType)
    if not okList or type(list) ~= "table" then
        return out
    end
    local seen = {}
    for i = 1, #list do
        local entry = list[i]
        local availableInPool = true
        local id = entry
        if type(entry) == "table" then
            id = entry.itemID or entry.ItemID
            -- Real REPENTOGON GetCollectiblesFromPool includes exhausted (weight <= 0) and locked (isUnlocked == false) entries.
            if (type(entry.weight) == "number" and entry.weight <= 0) or entry.isUnlocked == false then
                availableInPool = false
            end
        end
        if availableInPool and type(id) == "number" and not seen[id] then
            seen[id] = true
            local eligible, quality = isEligibleCandidate(player, id, rolledIds, expectedType)
            if eligible and quality >= minQuality then
                out[#out + 1] = id
            end
        end
    end
    return out
end

local function collectConfigCandidates(player, minQuality, rolledIds, expectedType)
    local out = {}
    if Isaac == nil or type(Isaac.GetItemConfig) ~= "function" then
        return out
    end
    local itemConfig = Isaac.GetItemConfig()
    if not itemConfig or type(itemConfig.GetCollectible) ~= "function" then
        return out
    end
    local maxId = (CollectibleType ~= nil and type(CollectibleType.NUM_COLLECTIBLES) == "number")
        and (CollectibleType.NUM_COLLECTIBLES - 1)
        or 732
    if type(itemConfig.GetCollectibles) == "function" then
        local okList, list = pcall(itemConfig.GetCollectibles, itemConfig)
        if okList and list ~= nil and type(list.Size) == "number" and list.Size > 0 then
            maxId = math.max(maxId, list.Size - 1)
        end
    end
    for id = 1, maxId do
        local eligible, quality = isEligibleCandidate(player, id, rolledIds, expectedType)
        if eligible and quality >= minQuality then
            out[#out + 1] = id
        end
    end
    return out
end

local function pickFromList(candidates, seed)
    if type(candidates) ~= "table" or #candidates == 0 then
        return nil
    end
    local rng = RNG()
    local safeSeed = (isFinite(seed) and seed > 0) and math.floor(seed) or 1
    rng:SetSeed(safeSeed, 35)
    return candidates[rng:RandomInt(#candidates) + 1]
end

local function getHighTierPools(excludePool)
    local pools = {}
    if ItemPoolType == nil then
        return pools
    end
    for i = 1, #HIGH_TIER_POOL_NAMES do
        local pVal = ItemPoolType[HIGH_TIER_POOL_NAMES[i]]
        if type(pVal) == "number" and pVal ~= excludePool then
            pools[#pools + 1] = pVal
        end
    end
    return pools
end

local function selectUpgradedItem(player, poolType, selectedId, targetQuality, prevQuality, seed, rolledIds, removedItemType)
    local game = getGame()
    local itemPool = (game and type(game.GetItemPool) == "function") and game:GetItemPool() or nil
    -- Prefer the removed item's type so an Active item rolling into Breakfast (passive) stays Active!
    local expectedType = removedItemType
    if expectedType == nil and Isaac ~= nil and type(Isaac.GetItemConfig) == "function" and type(selectedId) == "number" and selectedId > 0 then
        local cfg = Isaac.GetItemConfig():GetCollectible(selectedId)
        if cfg and type(cfg.Type) == "number" then
            expectedType = cfg.Type
        end
    end

    -- 1. Prefer original pool at >= targetQuality
    local origTarget = collectPoolCandidates(itemPool, poolType, player, targetQuality, rolledIds, expectedType)
    if #origTarget > 0 then
        return pickFromList(origTarget, seed)
    end

    -- 2. Try high-tier fallback pools at >= targetQuality (or >= 3 if targetQuality < 3)
    local highTierPools = getHighTierPools(poolType)
    local fallbackMinQ = math.max(targetQuality, 3)
    local highCandidates = {}
    local seenHigh = {}
    for _, hp in ipairs(highTierPools) do
        local list = collectPoolCandidates(itemPool, hp, player, fallbackMinQ, rolledIds, expectedType)
        for i = 1, #list do
            if not seenHigh[list[i]] then
                seenHigh[list[i]] = true
                highCandidates[#highCandidates + 1] = list[i]
            end
        end
    end
    if #highCandidates > 0 then
        return pickFromList(highCandidates, seed + 17)
    end

    -- 3. Relax original pool to >= prevQuality (still never Breakfast)
    local origSame = collectPoolCandidates(itemPool, poolType, player, prevQuality, rolledIds, expectedType)
    if #origSame > 0 then
        return pickFromList(origSame, seed + 31)
    end

    -- 4. Relax high-tier fallback pools to any non-Breakfast valid item
    for minQ = targetQuality, 0, -1 do
        local anyHigh = {}
        local seenAny = {}
        for _, hp in ipairs(highTierPools) do
            local list = collectPoolCandidates(itemPool, hp, player, minQ, rolledIds, expectedType)
            for i = 1, #list do
                if not seenAny[list[i]] then
                    seenAny[list[i]] = true
                    anyHigh[#anyHigh + 1] = list[i]
                end
            end
        end
        if #anyHigh > 0 then
            return pickFromList(anyHigh, seed + 47 + minQ)
        end
    end

    -- 5. Global ItemConfig fallback (strictly excludes Breakfast, Quest, NoEden, Hidden, ApexRelic)
    for minQ = targetQuality, 0, -1 do
        local globalList = collectConfigCandidates(player, minQ, rolledIds, expectedType)
        if #globalList > 0 then
            return pickFromList(globalList, seed + 89 + minQ)
        end
    end

    return nil
end

local function fireDataPulse(player)
    if player == nil then
        return
    end
    local utils = getUtils()
    local pos = player.Position or Vector(320, 280)
    utils.ClearEnemyProjectiles(pos, PULSE_RADIUS)
    if Isaac ~= nil and type(Isaac.Spawn) == "function" and EffectVariant ~= nil then
        local poofVar = EffectVariant.POOF01 or 15
        local okEff, eff = pcall(Isaac.Spawn, EntityType.ENTITY_EFFECT, poofVar, 0, pos, Vector(0, 0), player)
        if okEff and eff ~= nil then
            eff.CollisionDamage = 0
            if Color ~= nil then
                eff.Color = Color(0.55, 0.95, 1.0, 0.9, 0.15, 0.0, 0.25)
            end
        end
    end
    local sfxId = (SoundEffect ~= nil and (SoundEffect.SOUND_EDEN_GLITCH or SoundEffect.SOUND_STATIC)) or 0
    if sfxId > 0 then
        utils.PlaySound(sfxId, 0.9, 1.05)
    end
end

local function enforceHpProtectionLock(player, win)
    if inHpProtectionLock or player == nil or win == nil or win.rerollConfirmed ~= true then
        return false
    end
    if win.preTotalHalf <= win.hitDamageHalf then
        return false
    end
    local minAllowed = math.max(MIN_PROTECTED_HALF_HEARTS, win.preTotalHalf - 2)
    local curTotal = getTotalHalfHearts(player)
    if curTotal >= minAllowed then
        return false
    end
    inHpProtectionLock = true
    local ok = pcall(function()
        local deficit = minAllowed - curTotal
        local curRed = (type(player.GetHearts) == "function") and (player:GetHearts() or 0) or 0
        local effMaxRed = (type(player.GetEffectiveMaxHearts) == "function") and (player:GetEffectiveMaxHearts() or 0) or 0
        local emptyRed = math.max(0, effMaxRed - curRed)
        local redHeal = math.min(deficit, emptyRed)
        if redHeal > 0 and type(player.AddHearts) == "function" then
            pcall(player.AddHearts, player, redHeal)
        end
        local rem = deficit - redHeal
        if rem > 0 and type(player.AddSoulHearts) == "function" then
            pcall(player.AddSoulHearts, player, rem)
        end
    end)
    inHpProtectionLock = false
    return ok
end

local function findActiveRerollWindow(now)
    for _, win in pairs(activeHitWindows) do
        if win ~= nil and win.rerollOpen == true and win.rerollConfirmed == true and (now - win.frame) <= 1 then
            if win.player ~= nil and (type(win.player.Exists) ~= "function" or win.player:Exists()) then
                return win
            end
        end
    end
    return nil
end

local function isNonRerollSelfDamage(flags)
    if DamageFlag == nil or type(flags) ~= "number" or flags == 0 then
        return false
    end
    local mask = (DamageFlag.DAMAGE_IV_BAG or 0)
        | (DamageFlag.DAMAGE_RED_HEARTS or 0)
        | (DamageFlag.DAMAGE_NO_PENALTIES or 0)
        | (DamageFlag.DAMAGE_CURSED_DOOR or 0)
    return (flags & mask) ~= 0
end

local function resetRuntimeState()
    activeHitWindows = {}
    inGlitchPoolScan = false
    inHpProtectionLock = false
end

local function onEntityTakeDmgPlayer(_, entity, amount, flags)
    if entity == nil or type(entity.ToPlayer) ~= "function" then
        return nil
    end
    local player = entity:ToPlayer()
    if player == nil or not hasGlitchKernel(player) then
        return nil
    end
    if not isFinite(amount) or amount <= 0 then
        return nil
    end
    if DamageFlag ~= nil and DamageFlag.DAMAGE_FAKE ~= nil and ((flags or 0) & DamageFlag.DAMAGE_FAKE) ~= 0 then
        return nil
    end
    if isNonRerollSelfDamage(flags) then
        return nil
    end
    if type(player.IsInvincible) == "function" and player:IsInvincible() then
        return nil
    end
    if type(player.GetDamageCooldown) == "function" and (player:GetDamageCooldown() or 0) > 0 then
        return nil
    end

    local now = getFrameCount()
    local sk = getSlotKey(player)
    local preTotal = getTotalHalfHearts(player)

    activeHitWindows[sk] = {
        frame = now,
        player = player,
        preTotalHalf = preTotal,
        hitDamageHalf = math.max(1, math.floor(amount + 0.5)),
        removedQueue = {},
        removedCount = 0,
        rerollOpen = true,
        rerollConfirmed = false,
        pulseFired = false,
        rolledIds = {},
    }
    return nil
end

local function onCollectibleRemoved(_, player, collectibleId, _arg3, isWisp)
    -- Repentance+ adds a 4th boolean arg `isWisp`; ignore Lemegeton wisp removals.
    if isWisp == true or player == nil or type(collectibleId) ~= "number" or collectibleId <= 0 then
        return
    end
    if not hasGlitchKernel(player) then
        return
    end
    local sk = getSlotKey(player)
    local win = activeHitWindows[sk]
    local now = getFrameCount()
    if win == nil or win.rerollOpen ~= true or (now - win.frame) > 1 then
        return
    end

    win.rerollConfirmed = true
    win.removedCount = win.removedCount + 1
    local removedQ = getCompat().GetItemQuality(collectibleId)
    local removedType = nil
    if Isaac ~= nil and type(Isaac.GetItemConfig) == "function" then
        local cfg = Isaac.GetItemConfig():GetCollectible(collectibleId)
        if cfg and type(cfg.Type) == "number" then
            removedType = cfg.Type
        end
    end
    win.removedQueue[#win.removedQueue + 1] = {
        quality = removedQ,
        itemType = removedType,
    }

    if not win.pulseFired then
        win.pulseFired = true
        fireDataPulse(player)
    end
    -- Synchronously guard HP during reroll removals so HP-up loss never hits 0 on a non-lethal hit.
    enforceHpProtectionLock(player, win)
end

local function onPostAddCollectible(_, _collectibleId, _charge, _firstTime, _slot, _varData, player)
    if player == nil or not hasGlitchKernel(player) then
        return
    end
    local sk = getSlotKey(player)
    local win = activeHitWindows[sk]
    if win ~= nil and win.rerollConfirmed == true and (getFrameCount() - win.frame) <= 1 then
        enforceHpProtectionLock(player, win)
    end
end

local function onPostPlayerAddHearts(_, player)
    if player == nil or not hasGlitchKernel(player) then
        return
    end
    local sk = getSlotKey(player)
    local win = activeHitWindows[sk]
    if win ~= nil and win.rerollConfirmed == true and (getFrameCount() - win.frame) <= 1 then
        enforceHpProtectionLock(player, win)
    end
end

local function onPostGetCollectible(_, selectedCollectible, poolType, decrease, seed)
    if inGlitchPoolScan or decrease == false then
        return nil
    end
    local now = getFrameCount()
    local win = findActiveRerollWindow(now)
    if win == nil or win.player == nil then
        return nil
    end
    if not hasGlitchKernel(win.player) then
        return nil
    end

    local prevQ = nil
    local removedItemType = nil
    if #win.removedQueue > 0 then
        local entry = table.remove(win.removedQueue, 1)
        prevQ = entry.quality
        removedItemType = entry.itemType
    else
        prevQ = getCompat().GetItemQuality(selectedCollectible)
    end
    local targetQ = math.min(4, math.max(0, math.floor(prevQ)) + 1)

    local selectedOk, selectedQ = isEligibleCandidate(win.player, selectedCollectible, win.rolledIds, removedItemType)
    if selectedOk and selectedQ >= targetQ then
        win.rolledIds[selectedCollectible] = true
        return nil
    end

    inGlitchPoolScan = true
    local okSel, chosen = pcall(
        selectUpgradedItem,
        win.player,
        poolType,
        selectedCollectible,
        targetQ,
        prevQ,
        (isFinite(seed) and seed or 1) + now + win.removedCount * 13,
        win.rolledIds,
        removedItemType
    )
    inGlitchPoolScan = false

    if okSel and type(chosen) == "number" and chosen > 0 then
        win.rolledIds[chosen] = true
        local game = getGame()
        local itemPool = (game and type(game.GetItemPool) == "function") and game:GetItemPool() or nil
        if itemPool ~= nil and type(itemPool.RemoveCollectible) == "function" then
            pcall(itemPool.RemoveCollectible, itemPool, chosen)
        end
        return chosen
    end
    return nil
end

local function onPostEntityTakeDmgPlayer(_, entity)
    if entity == nil or type(entity.ToPlayer) ~= "function" then
        return
    end
    local player = entity:ToPlayer()
    if player == nil or not hasGlitchKernel(player) then
        return
    end
    local sk = getSlotKey(player)
    local win = activeHitWindows[sk]
    if win ~= nil then
        -- Close the pool-hijack window immediately once TakeDamage finishes so post-hit pedestals are untouched.
        win.rerollOpen = false
        if win.rerollConfirmed == true then
            if type(player.IsDead) ~= "function" or not player:IsDead() then
                enforceHpProtectionLock(player, win)
            end
        end
    end
end

local function onPostPeffectUpdate(_, player)
    if player == nil or isPuppetPlayer(player) then
        return
    end
    local sk = getSlotKey(player)
    local win = activeHitWindows[sk]
    if win == nil then
        return
    end
    local now = getFrameCount()
    if now <= win.frame + 1 then
        if win.rerollConfirmed == true and hasGlitchKernel(player) then
            if type(player.IsDead) ~= "function" or not player:IsDead() then
                enforceHpProtectionLock(player, win)
            end
        end
    else
        activeHitWindows[sk] = nil
    end
end

local function onPostNewRoom()
    resetRuntimeState()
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
    mod:RemoveCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, onEntityTakeDmgPlayer)
    mod:RemoveCallback(ModCallbacks.MC_POST_GET_COLLECTIBLE, onPostGetCollectible)
    mod:RemoveCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    mod:RemoveCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    mod:RemoveCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    mod:RemoveCallback(ModCallbacks.MC_PRE_GAME_EXIT, onPreGameExit)
    if hasCallback("MC_POST_TRIGGER_COLLECTIBLE_REMOVED") then
        mod:RemoveCallback(ModCallbacks.MC_POST_TRIGGER_COLLECTIBLE_REMOVED, onCollectibleRemoved)
    end
    if hasCallback("MC_POST_ADD_COLLECTIBLE") then
        mod:RemoveCallback(ModCallbacks.MC_POST_ADD_COLLECTIBLE, onPostAddCollectible)
    end
    if hasCallback("MC_POST_PLAYER_ADD_HEARTS") then
        mod:RemoveCallback(ModCallbacks.MC_POST_PLAYER_ADD_HEARTS, onPostPlayerAddHearts)
    end
    if hasCallback("MC_POST_ENTITY_TAKE_DMG") then
        mod:RemoveCallback(ModCallbacks.MC_POST_ENTITY_TAKE_DMG, onPostEntityTakeDmgPlayer)
    end
end

function GlitchKernel.Init(mod, ctx)
    if modRef ~= nil then
        unregisterCallbacks(modRef)
    end

    modRef = mod
    CompatRef = (ctx and ctx.Compat) or defaultCompat
    RegistryRef = (ctx and ctx.Registry) or nil
    SaveManagerRef = (ctx and ctx.SaveManager) or nil
    UtilsRef = (ctx and ctx.Utils) or defaultUtils

    gameStarted = false
    resetRuntimeState()

    if not modRef or type(modRef.AddCallback) ~= "function" then
        return
    end

    if type(modRef.AddPriorityCallback) == "function" then
        local early = (CallbackPriority ~= nil and CallbackPriority.EARLY) or -100
        modRef:AddPriorityCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, early, onEntityTakeDmgPlayer, EntityType.ENTITY_PLAYER)
    else
        modRef:AddCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, onEntityTakeDmgPlayer, EntityType.ENTITY_PLAYER)
    end

    if hasCallback("MC_POST_TRIGGER_COLLECTIBLE_REMOVED") then
        modRef:AddCallback(ModCallbacks.MC_POST_TRIGGER_COLLECTIBLE_REMOVED, onCollectibleRemoved)
    end
    if hasCallback("MC_POST_ADD_COLLECTIBLE") then
        modRef:AddCallback(ModCallbacks.MC_POST_ADD_COLLECTIBLE, onPostAddCollectible)
    end
    if hasCallback("MC_POST_PLAYER_ADD_HEARTS") then
        modRef:AddCallback(ModCallbacks.MC_POST_PLAYER_ADD_HEARTS, onPostPlayerAddHearts)
    end
    modRef:AddCallback(ModCallbacks.MC_POST_GET_COLLECTIBLE, onPostGetCollectible)
    if hasCallback("MC_POST_ENTITY_TAKE_DMG") then
        modRef:AddCallback(ModCallbacks.MC_POST_ENTITY_TAKE_DMG, onPostEntityTakeDmgPlayer, EntityType.ENTITY_PLAYER)
    end
    modRef:AddCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    modRef:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    modRef:AddCallback(ModCallbacks.MC_PRE_GAME_EXIT, onPreGameExit)
end

return GlitchKernel
