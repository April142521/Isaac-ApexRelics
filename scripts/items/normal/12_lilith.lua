-- #12 Lilith Q5 Relic: Primeval Womb (万魔母胎)
-- Box of Friends uses queue 1-room echo retention (max 4 stacks) that replays
-- via AddCollectibleEffect(COLLECTIBLE_BOX_OF_FRIENDS) on entering the next room
-- and expires strictly after that room. All familiars inherit the holder's
-- TearFlags and gain a 1.35x MC_EVALUATE_FAMILIAR_MULTIPLIER synergy bonus.
-- Every 3 active familiars increases bonus active charge chance on enemy kills.

local defaultUtils = require("scripts.core.utils")

local PrimevalWomb = {
    Key = "lilith",
}

local MAX_ECHO_STACKS = 4
local FAMILIAR_MULT_BONUS = 1.35
local CHARGE_CHANCE_PER_THREE = 0.12
local MAX_CHARGE_CHANCE = 0.60
local MAX_COUNTED_FLIES_SPIDERS = 6

local modRef = nil
local CompatRef = nil
local RegistryRef = nil
local SaveManagerRef = nil
local UtilsRef = defaultUtils

local gameStarted = false
local sessionEchoReconciled = {}
local processedFamiliarTears = {}
local processedKills = {}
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

local function hasPrimevalWomb(player)
    if player == nil or isPuppetPlayer(player) or isCoopGhost(player) then
        return false, nil
    end
    return getUtils().HasRelic(player, PrimevalWomb.Key, RegistryRef)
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
        local loaded = SaveManagerRef.GetRelicData(player, PrimevalWomb.Key)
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
    if not isFinite(data.pendingEchoStacks) or data.pendingEchoStacks < 0 then
        data.pendingEchoStacks = 0
    else
        data.pendingEchoStacks = math.min(MAX_ECHO_STACKS, math.floor(data.pendingEchoStacks))
    end
    if not isFinite(data.activeEchoStacks) or data.activeEchoStacks < 0 then
        data.activeEchoStacks = 0
    else
        data.activeEchoStacks = math.min(MAX_ECHO_STACKS, math.floor(data.activeEchoStacks))
    end
    return data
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

local function invalidateHolderFamiliars(player)
    if player == nil or Isaac == nil or type(Isaac.FindByType) ~= "function" then
        return
    end
    local fams = Isaac.FindByType(EntityType.ENTITY_FAMILIAR) or {}
    local utils = getUtils()
    for i = 1, #fams do
        local fam = fams[i]
        if fam ~= nil and type(fam.InvalidateCachedMultiplier) == "function" then
            local owner = utils.ResolveOwnerPlayer(fam)
            if isSameEntity(owner, player) then
                pcall(fam.InvalidateCachedMultiplier, fam)
            end
        end
    end
end

local function countHolderFamiliars(player)
    if player == nil or Isaac == nil or type(Isaac.FindByType) ~= "function" then
        return 0
    end
    local fams = Isaac.FindByType(EntityType.ENTITY_FAMILIAR) or {}
    local utils = getUtils()
    local blueFly = (FamiliarVariant ~= nil and FamiliarVariant.BLUE_FLY) or 43
    local blueSpider = (FamiliarVariant ~= nil and FamiliarVariant.BLUE_SPIDER) or 73

    local total = 0
    local swarmCount = 0
    for i = 1, #fams do
        local fam = fams[i]
        if fam ~= nil and (type(fam.Exists) ~= "function" or fam:Exists()) then
            local owner = utils.ResolveOwnerPlayer(fam)
            if isSameEntity(owner, player) then
                if fam.Variant == blueFly or fam.Variant == blueSpider then
                    if swarmCount < MAX_COUNTED_FLIES_SPIDERS then
                        swarmCount = swarmCount + 1
                        total = total + 1
                    end
                else
                    total = total + 1
                end
            end
        end
    end
    return total
end

local function inheritPlayerTearFlags(tear)
    if tear == nil then
        return
    end
    local utils = getUtils()
    local key = utils.GetEntityKey(tear)
    if processedFamiliarTears[key] then
        return
    end

    local spawner = nil
    local okSpawner, s = pcall(function()
        return tear.SpawnerEntity
    end)
    if okSpawner then
        spawner = s
    end
    if spawner == nil or spawner.Type ~= EntityType.ENTITY_FAMILIAR then
        local okParent, p = pcall(function()
            return tear.Parent
        end)
        if okParent and p ~= nil and p.Type == EntityType.ENTITY_FAMILIAR then
            spawner = p
        else
            return
        end
    end

    local owner = utils.ResolveOwnerPlayer(spawner)
    if not hasPrimevalWomb(owner) then
        return
    end

    processedFamiliarTears[key] = true
    local okFlags, flags = pcall(function()
        return owner.TearFlags
    end)
    if okFlags and flags ~= nil then
        utils.AddTearFlag(tear, flags)
    end
end

local function applyEchoEffects(player, stacks)
    if player == nil or stacks <= 0 or CollectibleType == nil or CollectibleType.COLLECTIBLE_BOX_OF_FRIENDS == nil then
        return
    end
    if type(player.GetEffects) ~= "function" then
        return
    end
    local okEff, effects = pcall(player.GetEffects, player)
    if not okEff or effects == nil then
        return
    end
    local current = 0
    if type(effects.GetCollectibleEffectNum) == "function" then
        local okNum, num = pcall(effects.GetCollectibleEffectNum, effects, CollectibleType.COLLECTIBLE_BOX_OF_FRIENDS)
        if okNum and isFinite(num) then
            current = num
        end
    end
    local needed = stacks - current
    if needed > 0 and type(effects.AddCollectibleEffect) == "function" then
        pcall(effects.AddCollectibleEffect, effects, CollectibleType.COLLECTIBLE_BOX_OF_FRIENDS, false, needed)
        if CacheFlag ~= nil and CacheFlag.CACHE_FAMILIARS ~= nil
            and type(player.AddCacheFlags) == "function" and type(player.EvaluateItems) == "function" then
            player:AddCacheFlags(CacheFlag.CACHE_FAMILIARS)
            player:EvaluateItems()
        end
    end
end

-- Pure testable helpers

function PrimevalWomb.GetBonusChargeChance(familiarCount)
    if not isFinite(familiarCount) or familiarCount < 3 then
        return 0.0
    end
    return math.min(MAX_CHARGE_CHANCE, math.floor(familiarCount / 3) * CHARGE_CHANCE_PER_THREE)
end

-- Callbacks

local function onPostGameStarted(_, isContinued)
    gameStarted = true
    sessionEchoReconciled = {}
    processedFamiliarTears = {}
    processedKills = {}
    if isContinued ~= true then
        fallbackRelicData = {}
    end
end

local function onPreGameExit()
    gameStarted = false
end

local function onPostNewRoom()
    processedFamiliarTears = {}
    processedKills = {}
    if not gameStarted then
        return
    end
    local game = getGame()
    if not game or type(game.GetNumPlayers) ~= "function" or type(game.GetPlayer) ~= "function" then
        return
    end
    local seenSlots = {}
    local count = game:GetNumPlayers()
    for i = 0, count - 1 do
        local player = game:GetPlayer(i)
        if hasPrimevalWomb(player) then
            local sk = getSlotKey(player)
            if not seenSlots[sk] then
                seenSlots[sk] = true
                local rData = getOrInitRelicData(player)
                -- Previous room's echo expires strictly after 1 room; promote newly queued stacks if any.
                rData.activeEchoStacks = 0
                if rData.pendingEchoStacks > 0 then
                    rData.activeEchoStacks = rData.pendingEchoStacks
                    rData.pendingEchoStacks = 0
                    applyEchoEffects(player, rData.activeEchoStacks)
                end
                sessionEchoReconciled[getUtils().GetEntityKey(player)] = true
            end
        end
    end
end

local function onUseBoxOfFriends(_, _itemId, _rng, player)
    if not hasPrimevalWomb(player) then
        return nil
    end
    local rData = getOrInitRelicData(player)
    rData.pendingEchoStacks = math.min(MAX_ECHO_STACKS, rData.pendingEchoStacks + 1)
    return nil
end

local function onPostPeffectUpdate(_, player)
    local entKey = getUtils().GetEntityKey(player)
    if not hasPrimevalWomb(player) then
        sessionEchoReconciled[entKey] = nil
        return
    end
    if sessionEchoReconciled[entKey] ~= true then
        sessionEchoReconciled[entKey] = true
        invalidateHolderFamiliars(player)
        local rData = getOrInitRelicData(player)
        if rData.activeEchoStacks > 0 then
            applyEchoEffects(player, rData.activeEchoStacks)
        end
    end
end

local function onPostAddCollectible(_, collectibleId, _charge, _firstTime, _slot, _varData, player)
    if player == nil or isPuppetPlayer(player) then
        return
    end
    if RegistryRef == nil or type(RegistryRef.GetByKey) ~= "function" then
        return
    end
    local def = RegistryRef.GetByKey(PrimevalWomb.Key)
    if def ~= nil and def.itemId == collectibleId then
        invalidateHolderFamiliars(player)
    end
end

local function onFamiliarInit(_, familiar)
    if familiar == nil or type(familiar.InvalidateCachedMultiplier) ~= "function" then
        return
    end
    local owner = getUtils().ResolveOwnerPlayer(familiar)
    if hasPrimevalWomb(owner) then
        pcall(familiar.InvalidateCachedMultiplier, familiar)
    end
end

local function onEvaluateFamiliarMultiplier(_, arg1, arg2, arg3)
    -- Handle both standard (familiar, mult, player) and additive-arg1 (mult, familiar, player) safely.
    local familiar, mult, player
    if type(arg1) == "number" then
        mult = arg1
        familiar = arg2
        player = arg3
    else
        familiar = arg1
        mult = arg2
        player = arg3
    end
    if not isFinite(mult) then
        return nil
    end
    local owner = player or getUtils().ResolveOwnerPlayer(familiar)
    if not hasPrimevalWomb(owner) then
        return nil
    end
    return mult * FAMILIAR_MULT_BONUS
end

local function onFamiliarFireProjectile(_, tear)
    inheritPlayerTearFlags(tear)
end

local function onPostTearInit(_, tear)
    inheritPlayerTearFlags(tear)
end

local function onPostNpcDeath(_, npc)
    if npc == nil then
        return
    end
    if EntityFlag ~= nil and EntityFlag.FLAG_FRIENDLY ~= nil and type(npc.HasEntityFlags) == "function" then
        local okFriendly, friendly = pcall(npc.HasEntityFlags, npc, EntityFlag.FLAG_FRIENDLY)
        if okFriendly and friendly == true then
            return
        end
    end
    local utils = getUtils()
    local npcKey = utils.GetEntityKey(npc)
    if processedKills[npcKey] then
        return
    end
    processedKills[npcKey] = true

    local game = getGame()
    if not game or type(game.GetNumPlayers) ~= "function" or type(game.GetPlayer) ~= "function" then
        return
    end
    local primarySlot = (ActiveSlot ~= nil and ActiveSlot.SLOT_PRIMARY) or 0
    local count = game:GetNumPlayers()
    for i = 0, count - 1 do
        local player = game:GetPlayer(i)
        local hasRelic, def = hasPrimevalWomb(player)
        if hasRelic and def ~= nil then
            local famCount = countHolderFamiliars(player)
            local chance = PrimevalWomb.GetBonusChargeChance(famCount)
            if chance > 0 and type(player.NeedsCharge) == "function" then
                local okNeeds, needs = pcall(player.NeedsCharge, player, primarySlot)
                if okNeeds and needs == true then
                    local rng = (type(player.GetCollectibleRNG) == "function") and player:GetCollectibleRNG(def.itemId) or nil
                    local roll = (rng ~= nil and type(rng.RandomFloat) == "function") and rng:RandomFloat() or 1.0
                    if roll < chance then
                        if type(player.AddActiveCharge) == "function" then
                            pcall(player.AddActiveCharge, player, 1, primarySlot, true, false, false)
                        elseif type(player.GetActiveCharge) == "function" and type(player.SetActiveCharge) == "function" then
                            local cur = player:GetActiveCharge(primarySlot) or 0
                            pcall(player.SetActiveCharge, player, cur + 1, primarySlot)
                        end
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
    mod:RemoveCallback(ModCallbacks.MC_PRE_GAME_EXIT, onPreGameExit)
    mod:RemoveCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    mod:RemoveCallback(ModCallbacks.MC_USE_ITEM, onUseBoxOfFriends)
    mod:RemoveCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    if hasCallback("MC_POST_ADD_COLLECTIBLE") then
        mod:RemoveCallback(ModCallbacks.MC_POST_ADD_COLLECTIBLE, onPostAddCollectible)
    end
    mod:RemoveCallback(ModCallbacks.MC_FAMILIAR_INIT, onFamiliarInit)
    if hasCallback("MC_EVALUATE_FAMILIAR_MULTIPLIER") then
        mod:RemoveCallback(ModCallbacks.MC_EVALUATE_FAMILIAR_MULTIPLIER, onEvaluateFamiliarMultiplier)
    end
    if hasCallback("MC_POST_FAMILIAR_FIRE_PROJECTILE") then
        mod:RemoveCallback(ModCallbacks.MC_POST_FAMILIAR_FIRE_PROJECTILE, onFamiliarFireProjectile)
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_TEAR_INIT, onPostTearInit)
    mod:RemoveCallback(ModCallbacks.MC_POST_NPC_DEATH, onPostNpcDeath)
end

function PrimevalWomb.Init(mod, ctx)
    if modRef ~= nil then
        unregisterCallbacks(modRef)
    end

    modRef = mod
    CompatRef = ctx and ctx.Compat or nil
    RegistryRef = ctx and ctx.Registry or nil
    SaveManagerRef = ctx and ctx.SaveManager or nil
    UtilsRef = (ctx and ctx.Utils) or defaultUtils

    gameStarted = false
    sessionEchoReconciled = {}
    processedFamiliarTears = {}
    processedKills = {}
    fallbackRelicData = {}

    if not modRef or type(modRef.AddCallback) ~= "function" then
        return
    end

    modRef:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    modRef:AddCallback(ModCallbacks.MC_PRE_GAME_EXIT, onPreGameExit)
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    if CollectibleType ~= nil and CollectibleType.COLLECTIBLE_BOX_OF_FRIENDS ~= nil then
        modRef:AddCallback(ModCallbacks.MC_USE_ITEM, onUseBoxOfFriends, CollectibleType.COLLECTIBLE_BOX_OF_FRIENDS)
    end
    modRef:AddCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    if hasCallback("MC_POST_ADD_COLLECTIBLE") then
        modRef:AddCallback(ModCallbacks.MC_POST_ADD_COLLECTIBLE, onPostAddCollectible)
    end
    modRef:AddCallback(ModCallbacks.MC_FAMILIAR_INIT, onFamiliarInit)
    if hasCallback("MC_EVALUATE_FAMILIAR_MULTIPLIER") then
        modRef:AddCallback(ModCallbacks.MC_EVALUATE_FAMILIAR_MULTIPLIER, onEvaluateFamiliarMultiplier)
    end
    if hasCallback("MC_POST_FAMILIAR_FIRE_PROJECTILE") then
        modRef:AddCallback(ModCallbacks.MC_POST_FAMILIAR_FIRE_PROJECTILE, onFamiliarFireProjectile)
    end
    modRef:AddCallback(ModCallbacks.MC_POST_TEAR_INIT, onPostTearInit)
    modRef:AddCallback(ModCallbacks.MC_POST_NPC_DEATH, onPostNpcDeath)
end

return PrimevalWomb
