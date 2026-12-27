local T = require("tests.mock_isaac")

local function loadFresh(moduleName)
    package.loaded[moduleName] = nil
    return require(moduleName)
end

local function setupEnv(hooks)
    T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
    local mod = RegisterMod("ApexRelicsPoolTest", 1)
    loadFresh("scripts.core.compat")
    local Registry = loadFresh("scripts.core.registry")
    Registry.ResolveItemIds()
    local SaveManager = loadFresh("scripts.core.save_manager")
    SaveManager.Init(mod)
    local PoolManager = loadFresh("scripts.core.pool_manager")
    PoolManager.Init(mod, hooks)
    T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)
    return PoolManager, SaveManager, Registry, mod
end

local function findPassingSeed(chance, poolType)
    local rng = RNG()
    for seed = 1000, 50000 do
        rng:SetSeed(seed, 35)
        if rng:RandomFloat() < chance then
            return seed
        end
    end
    error("Failed to find passing seed for chance=" .. tostring(chance) .. " pool=" .. tostring(poolType))
end

local function findFailingSeed(chance, poolType)
    local rng = RNG()
    for seed = 1000, 50000 do
        rng:SetSeed(seed, 35)
        if rng:RandomFloat() >= chance then
            return seed
        end
    end
    error("Failed to find failing seed for chance=" .. tostring(chance) .. " pool=" .. tostring(poolType))
end

local function findSeedMatchingThreshold(PoolManager, poolType, preset, shouldPass)
    local chance = PoolManager.GetPoolChance(poolType, preset)
    if shouldPass then
        return findPassingSeed(chance, poolType)
    end
    return findFailingSeed(chance, poolType)
end

return {
    ["GetPoolChance returns exact preset multipliers for rare, high, frequent, and unknown pools"] = function()
        local PoolManager = setupEnv()

        local function approx(a, b)
            return math.abs(a - b) < 1e-6
        end

        -- Standard baseline
        assert(approx(PoolManager.GetPoolChance(ItemPoolType.POOL_SECRET, "standard"), 0.08))
        assert(approx(PoolManager.GetPoolChance(ItemPoolType.POOL_PLANETARIUM, "standard"), 0.08))
        assert(approx(PoolManager.GetPoolChance(ItemPoolType.POOL_ULTRA_SECRET, "standard"), 0.08))
        assert(approx(PoolManager.GetPoolChance(ItemPoolType.POOL_ANGEL, "standard"), 0.05))
        assert(approx(PoolManager.GetPoolChance(ItemPoolType.POOL_DEVIL, "standard"), 0.05))
        assert(approx(PoolManager.GetPoolChance(ItemPoolType.POOL_CURSE, "standard"), 0.05))
        assert(approx(PoolManager.GetPoolChance(ItemPoolType.POOL_LIBRARY, "standard"), 0.05))
        assert(approx(PoolManager.GetPoolChance(ItemPoolType.POOL_TREASURE, "standard"), 0.03))
        assert(approx(PoolManager.GetPoolChance(ItemPoolType.POOL_SHOP, "standard"), 0.03))

        -- Low (0.5x)
        assert(approx(PoolManager.GetPoolChance(ItemPoolType.POOL_SECRET, "low"), 0.04))
        assert(approx(PoolManager.GetPoolChance(ItemPoolType.POOL_ANGEL, "low"), 0.025))
        assert(approx(PoolManager.GetPoolChance(ItemPoolType.POOL_TREASURE, "low"), 0.015))

        -- High (1.75x)
        assert(approx(PoolManager.GetPoolChance(ItemPoolType.POOL_SECRET, "high"), 0.14))
        assert(approx(PoolManager.GetPoolChance(ItemPoolType.POOL_DEVIL, "high"), 0.0875))
        assert(approx(PoolManager.GetPoolChance(ItemPoolType.POOL_SHOP, "high"), 0.0525))

        -- Unknown / Greed pools return 0
        assert(PoolManager.GetPoolChance(ItemPoolType.POOL_GREED_TREASURE, "standard") == 0)
        assert(PoolManager.GetPoolChance(ItemPoolType.POOL_BOSS, "high") == 0)
        assert(PoolManager.GetPoolChance(ItemPoolType.POOL_NULL, "standard") == 0)
    end,

    ["probe spam, Lemegeton, Metronome, and Glitched Crown rapid draws never consume HasRelicSpawned"] = function()
        local PoolManager, SaveManager = setupEnv()
        local p1 = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 0 })
        local slot = SaveManager.GetPlayerSlotKey(p1)

        -- 1. Bag of Crafting / probe draws with Decrease = false
        for i = 1, 50 do
            local item = ItemPool:GetCollectible(ItemPoolType.POOL_SECRET, false, 2000 + i, CollectibleType.COLLECTIBLE_SAD_ONION)
            assert(item == CollectibleType.COLLECTIBLE_SAD_ONION)
        end
        assert(SaveManager.HasRelicSpawned(slot) == false)

        -- Pedestal spawned with probe seed must not ascend from Decrease=false context
        local probePickup = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_SAD_ONION, Vector(320, 280), { seed = 2001 })
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_INIT, probePickup.Variant, probePickup)
        assert(probePickup.SubType == CollectibleType.COLLECTIBLE_SAD_ONION)
        assert(SaveManager.HasRelicSpawned(slot) == false)

        -- 2. Active Lemegeton context (MC_PRE_USE_ITEM -> MC_POST_GET_COLLECTIBLE(decrease=true) -> MC_USE_ITEM)
        T.FireCallback(ModCallbacks.MC_PRE_USE_ITEM, CollectibleType.COLLECTIBLE_LEMEGETON, CollectibleType.COLLECTIBLE_LEMEGETON, RNG(), p1, 0, ActiveSlot.SLOT_PRIMARY, 0)
        ItemPool:GetCollectible(ItemPoolType.POOL_SECRET, true, 3001, CollectibleType.COLLECTIBLE_SPOON_BENDER)
        T.FireCallback(ModCallbacks.MC_USE_ITEM, CollectibleType.COLLECTIBLE_LEMEGETON, CollectibleType.COLLECTIBLE_LEMEGETON, RNG(), p1, 0, ActiveSlot.SLOT_PRIMARY, 0)
        assert(SaveManager.HasRelicSpawned(slot) == false)
        local lemePickup = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_SPOON_BENDER, Vector(320, 280), { seed = 3001 })
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_INIT, lemePickup.Variant, lemePickup)
        assert(lemePickup.SubType == CollectibleType.COLLECTIBLE_SPOON_BENDER)
        assert(SaveManager.HasRelicSpawned(slot) == false)

        -- 3. Standalone Metronome MC_USE_ITEM context followed by Decrease=true draw on same frame
        p1:UseActiveItem(CollectibleType.COLLECTIBLE_METRONOME)
        ItemPool:GetCollectible(ItemPoolType.POOL_SECRET, true, 3002, CollectibleType.COLLECTIBLE_BRIMSTONE)
        assert(SaveManager.HasRelicSpawned(slot) == false)
        local metroPickup = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_BRIMSTONE, Vector(320, 280), { seed = 3002 })
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_INIT, metroPickup.Variant, metroPickup)
        assert(metroPickup.SubType == CollectibleType.COLLECTIBLE_BRIMSTONE)
        assert(SaveManager.HasRelicSpawned(slot) == false)

        -- 4. Glitched Crown rapid multi-draws with Decrease = true (no pedestal spawned yet)
        T.AdvanceFrames(1)
        for i = 1, 100 do
            ItemPool:GetCollectible(ItemPoolType.POOL_TREASURE, true, 4000 + i, CollectibleType.COLLECTIBLE_INNER_EYE)
        end
        assert(SaveManager.HasRelicSpawned(slot) == false)
    end,

    ["real pedestal ascends via TryAscendPickup and MC_POST_PICKUP_INIT in Normal/Hard, never in Greed"] = function()
        local PoolManager, SaveManager, Registry = setupEnv()
        local p1 = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 0 })
        local slot = SaveManager.GetPlayerSlotKey(p1)
        local genesisId = Registry.GetByKey("isaac").itemId
        assert(genesisId > 0)

        -- Greed mode blocks ascension even with passing seed
        local passSeed = findSeedMatchingThreshold(PoolManager, ItemPoolType.POOL_SECRET, "standard", true)
        T.SetGreedMode(true)
        local greedPickup = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_SAD_ONION, Vector(320, 280), { seed = passSeed })
        assert(PoolManager.TryAscendPickup(greedPickup, ItemPoolType.POOL_SECRET) == false)
        assert(greedPickup.SubType == CollectibleType.COLLECTIBLE_SAD_ONION)
        assert(SaveManager.HasRelicSpawned(slot) == false)

        -- Normal mode with failing seed does not ascend
        T.SetGreedMode(false)
        local failSeed = findSeedMatchingThreshold(PoolManager, ItemPoolType.POOL_SECRET, "standard", false)
        local failPickup = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_SAD_ONION, Vector(320, 280), { seed = failSeed })
        assert(PoolManager.TryAscendPickup(failPickup, ItemPoolType.POOL_SECRET) == false)
        assert(failPickup.SubType == CollectibleType.COLLECTIBLE_SAD_ONION)
        assert(SaveManager.HasRelicSpawned(slot) == false)

        -- Normal mode with passing seed ascends real pedestal, tags owner, marks spawned
        local secretSeed = findSeedMatchingThreshold(PoolManager, ItemPoolType.POOL_SECRET, "standard", true)
        local realPickup = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_SAD_ONION, Vector(320, 280), { seed = secretSeed })
        ItemPool:GetCollectible(ItemPoolType.POOL_SECRET, true, secretSeed, CollectibleType.COLLECTIBLE_SAD_ONION)
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_INIT, realPickup.Variant, realPickup)

        assert(realPickup.SubType == genesisId)
        assert(realPickup:GetData().ApexOwnerSlotKey == slot)
        assert(SaveManager.HasRelicSpawned(slot) == true)

        -- Subsequent pedestal cannot ascend once spawned=true
        local secondPickup = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_INNER_EYE, Vector(320, 280), { seed = secretSeed })
        assert(PoolManager.TryAscendPickup(secondPickup, ItemPoolType.POOL_SECRET) == false)
        assert(secondPickup.SubType == CollectibleType.COLLECTIBLE_INNER_EYE)
    end,

    ["Strawman puppet player with Parent ~= nil is ignored for ascension and ownership"] = function()
        local PoolManager, SaveManager, Registry = setupEnv()
        local p1 = T.CreatePlayer(PlayerType.PLAYER_MAGDALENE, { controllerIndex = 0 })
        local strawman = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 1, parent = p1 })
        local strawmanSlot = SaveManager.GetPlayerSlotKey(strawman)
        local magSlot = SaveManager.GetPlayerSlotKey(p1)
        local genesisId = Registry.GetByKey("isaac").itemId

        -- Pool SECRET belongs to Isaac (Strawman puppet), NOT Magdalene
        local passSeed = findSeedMatchingThreshold(PoolManager, ItemPoolType.POOL_SECRET, "high", true)
        SaveManager.GetConfig().spawnRatePreset = "high"
        local pickup = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_SAD_ONION, Vector(320, 280), { seed = passSeed })
        assert(PoolManager.TryAscendPickup(pickup, ItemPoolType.POOL_SECRET) == false)
        assert(pickup.SubType == CollectibleType.COLLECTIBLE_SAD_ONION)
        assert(SaveManager.HasRelicSpawned(strawmanSlot) == false)
        assert(SaveManager.HasRelicSpawned(magSlot) == false)

        -- Strawman also cannot steal an existing Genesis Die pedestal
        local relicPickup = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, genesisId, Vector(320, 280), { seed = 9001 })
        relicPickup:GetData().ApexOwnerSlotKey = "p0"
        assert(PoolManager.IsAllowedOwner(relicPickup, strawman) == false)
    end,

    ["zero-pollution and Spindown Dice guard redirects all foreign and unowned relic morphs"] = function()
        local PoolManager, _, Registry = setupEnv()
        T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 0 })

        local allDefs = Registry.GetAll()
        assert(#allDefs == 34)

        local isaacDef = Registry.GetByKey("isaac")
        local magDef = Registry.GetByKey("magdalene")
        local tJacobDef = Registry.GetByKey("t_jacob")

        -- Direct SanitizeMorph redirects every one of the 33 foreign relics past all 34 IDs
        for _, def in ipairs(allDefs) do
            if def.key ~= "isaac" then
                local pickup = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_SAD_ONION, Vector(320, 280))
                local redirected = PoolManager.SanitizeMorph(pickup, def.itemId)
                assert(type(redirected) == "number" and redirected > 0, "Expected redirect for " .. def.key)
                assert(not Registry.IsApexRelic(redirected), "Redirect landed on an Apex Relic for " .. def.key)
            end
        end

        -- Non-relic target returns nil (unchanged)
        local normalPickup = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_SAD_ONION, Vector(320, 280))
        assert(PoolManager.SanitizeMorph(normalPickup, CollectibleType.COLLECTIBLE_MAGIC_MUSHROOM) == nil)

        -- Spindown stepping from highest relic ID (t_jacob) skips past all 34 relic IDs to non-relic ID
        local spinPickup = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_BRIMSTONE, Vector(320, 280))
        local morphed = spinPickup:Morph(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE, tJacobDef.itemId, false, false, false)
        assert(morphed == true)
        assert(not Registry.IsApexRelic(spinPickup.SubType), "Spindown morphed into an Apex Relic!")
        assert(spinPickup.SubType == CollectibleType.NUM_COLLECTIBLES - 1)

        -- MC_POST_GET_COLLECTIBLE sanitizes any leaked foreign relic ID immediately
        local leaked = ItemPool:GetCollectible(ItemPoolType.POOL_TREASURE, true, 5555, magDef.itemId)
        assert(not Registry.IsApexRelic(leaked), "GetCollectible leaked Magdalene relic to Isaac run")

        -- Isaac's own relic also cannot leak via unapproved GetCollectible / morph
        local leakedSelf = ItemPool:GetCollectible(ItemPoolType.POOL_TREASURE, true, 5556, isaacDef.itemId)
        assert(not Registry.IsApexRelic(leakedSelf), "GetCollectible leaked Isaac relic outside TryAscendPickup")
    end,

    ["Chaos compatibility allows designated pool ascension to own relic and never foreign relics"] = function()
        local PoolManager, SaveManager, Registry = setupEnv()
        local p1 = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 0 })
        p1:AddCollectible(CollectibleType.COLLECTIBLE_CHAOS, 0, true)
        local slot = SaveManager.GetPlayerSlotKey(p1)
        local isaacId = Registry.GetByKey("isaac").itemId

        -- Non-designated pool (e.g. Devil) cannot ascend for Isaac even with Chaos
        local passDevilSeed = findSeedMatchingThreshold(PoolManager, ItemPoolType.POOL_DEVIL, "high", true)
        SaveManager.GetConfig().spawnRatePreset = "high"
        local devilPickup = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_BRIMSTONE, Vector(320, 280), { seed = passDevilSeed })
        assert(PoolManager.TryAscendPickup(devilPickup, ItemPoolType.POOL_DEVIL) == false)
        assert(not Registry.IsApexRelic(devilPickup.SubType))

        -- Designated pool (Secret) ascends strictly to Isaac's Genesis Die
        local passSecretSeed = findSeedMatchingThreshold(PoolManager, ItemPoolType.POOL_SECRET, "high", true)
        local secretPickup = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_MAGIC_MUSHROOM, Vector(320, 280), { seed = passSecretSeed })
        assert(PoolManager.TryAscendPickup(secretPickup, ItemPoolType.POOL_SECRET) == true)
        assert(secretPickup.SubType == isaacId)
        assert(SaveManager.HasRelicSpawned(slot) == true)
    end,

    ["Local Co-op ownership lock blocks P2 from stealing P1 relic and allows P1 collection"] = function()
        local collectedEvents = {}
        local PoolManager, SaveManager, Registry = setupEnv({
            onRelicCollected = function(player, relicDef)
                collectedEvents[#collectedEvents + 1] = { player = player, key = relicDef.key }
            end,
        })

        local p1 = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 0 })
        local p2 = T.CreatePlayer(PlayerType.PLAYER_MAGDALENE, { controllerIndex = 1 })
        local slot1 = SaveManager.GetPlayerSlotKey(p1)
        local genesisId = Registry.GetByKey("isaac").itemId

        local pickup = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, genesisId, Vector(320, 280), { seed = 6100 })
        pickup:GetData().ApexOwnerSlotKey = slot1
        pickup:GetData().ApexIsQ5 = true

        -- P2 Magdalene collides -> blocked (returns false)
        assert(PoolManager.IsAllowedOwner(pickup, p2) == false)
        local p2Collision = T.FireCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, pickup.Variant, pickup, p2, false)
        assert(p2Collision == false)

        -- P1 Isaac collides -> allowed (does not return false)
        assert(PoolManager.IsAllowedOwner(pickup, p1) == true)
        local p1Collision = T.FireCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, pickup.Variant, pickup, p1, false)
        assert(p1Collision ~= false)

        -- P1 collects Genesis Die -> marks collected & fires onRelicCollected once
        p1:AddCollectible(genesisId, 0, true)
        assert(SaveManager.HasRelicCollected(slot1) == true)
        assert(#collectedEvents == 1)
        assert(collectedEvents[1].player == p1)
        assert(collectedEvents[1].key == "isaac")
    end,

    ["Jacob & Esau shared slot completion, T. Lazarus mirror with re-entrancy guard, and Flip block"] = function()
        local collectedEvents = {}
        local PoolManager, SaveManager, Registry = setupEnv({
            onRelicCollected = function(player, relicDef)
                collectedEvents[#collectedEvents + 1] = { player = player, key = relicDef.key }
            end,
        })

        -- Jacob & Esau share slot key
        local jacob = T.CreatePlayer(PlayerType.PLAYER_JACOB, { controllerIndex = 0 })
        local esau = T.CreatePlayer(PlayerType.PLAYER_ESAU, { controllerIndex = 0 })
        jacob._otherTwin = esau
        esau._otherTwin = jacob
        local twinSlot = SaveManager.GetPlayerSlotKey(jacob)
        assert(twinSlot == SaveManager.GetPlayerSlotKey(esau))

        local knotId = Registry.GetByKey("jacob_esau").itemId
        jacob:AddCollectible(knotId, 0, true)
        assert(SaveManager.HasRelicCollected(twinSlot) == true)
        assert(SaveManager.HasRelicCollected(SaveManager.GetPlayerSlotKey(esau)) == true)
        assert(#collectedEvents == 1)
        assert(collectedEvents[1].key == "jacob_esau")

        -- Tainted Lazarus A-side mirrors Hourglass of Duality onto B-side via GetFlippedForm
        collectedEvents = {}
        local tLazA = T.CreatePlayer(PlayerType.PLAYER_LAZARUS_B, { controllerIndex = 1 })
        local tLazB = T.CreatePlayer(PlayerType.PLAYER_LAZARUS2_B, { controllerIndex = 1 })
        tLazA._flippedForm = tLazB
        tLazB._flippedForm = tLazA
        local tLazSlot = SaveManager.GetPlayerSlotKey(tLazA)
        local hourglassId = Registry.GetByKey("t_lazarus").itemId

        tLazA:AddCollectible(hourglassId, 0, true)
        assert(tLazA:HasCollectible(hourglassId) == true)
        assert(tLazB:HasCollectible(hourglassId) == true, "B-side must receive mirrored Hourglass of Duality")
        assert(SaveManager.HasRelicCollected(tLazSlot) == true)
        assert(#collectedEvents == 1, "onRelicCollected must fire only once during T. Lazarus mirror")
        assert(collectedEvents[1].key == "t_lazarus")

        -- Flip guard blocks flipping/duplicating a Q5 relic pedestal into an extra ghost item
        local q5Pedestal = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, hourglassId, Vector(320, 280), { seed = 7777 })
        q5Pedestal:GetData().ApexOwnerSlotKey = tLazSlot
        q5Pedestal:GetData().ApexIsQ5 = true

        -- MC_PRE_USE_ITEM must NOT cancel Flip (draining charges / blocking T. Lazarus form switch);
        -- instead it captures a GetPtrHash-safe snapshot and strips duplicate ghost spawns.
        local preFlip = T.FireCallback(ModCallbacks.MC_PRE_USE_ITEM, CollectibleType.COLLECTIBLE_FLIP, CollectibleType.COLLECTIBLE_FLIP, RNG(), tLazA, 0, ActiveSlot.SLOT_PRIMARY, 0)
        assert(preFlip == nil, "Flip must not be cancelled via MC_PRE_USE_ITEM return true")

        -- Q5 pedestal refuses direct morph (e.g. Flip morphing into ghost item)
        local didMorph = q5Pedestal:Morph(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_SACRED_HEART, false, false, false)
        assert(didMorph == false)
        assert(q5Pedestal.SubType == hourglassId)

        -- Distinct wrapper table sharing the same GetPtrHash as the real Q5 pedestal must NOT be deleted as a ghost
        local q5Wrapper = setmetatable({
            Type = q5Pedestal.Type,
            Variant = q5Pedestal.Variant,
            SubType = q5Pedestal.SubType,
            Position = Vector(q5Pedestal.Position.X, q5Pedestal.Position.Y),
            Index = q5Pedestal.Index,
            _ptrHash = GetPtrHash(q5Pedestal),
            _removed = false,
            _data = q5Pedestal._data,
            GetData = function(self) return self._data end,
            Exists = function(self) return not self._removed end,
            Remove = function(self) self._removed = true; q5Pedestal._removed = true end,
        }, EntityPickup)
        assert(q5Wrapper ~= q5Pedestal)
        assert(GetPtrHash(q5Wrapper) == GetPtrHash(q5Pedestal))
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_INIT, q5Wrapper.Variant, q5Wrapper)
        assert(q5Wrapper:Exists() == true, "Wrapper sharing GetPtrHash with original Q5 pedestal must NOT be deleted")
        assert(q5Pedestal:Exists() == true)

        -- Duplicate ghost Q5 pedestal (different GetPtrHash) spawned during Flip IS removed
        local ghostDup = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, hourglassId, Vector(320, 280), { seed = 7779 })
        assert(GetPtrHash(ghostDup) ~= GetPtrHash(q5Pedestal))
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_INIT, ghostDup.Variant, ghostDup)
        T.FireCallback(ModCallbacks.MC_USE_ITEM, CollectibleType.COLLECTIBLE_FLIP, CollectibleType.COLLECTIBLE_FLIP, RNG(), tLazA, 0, ActiveSlot.SLOT_PRIMARY, 0)
        assert(ghostDup:Exists() == false, "Duplicate ghost Q5 pedestal spawned during Flip must be removed")
        assert(q5Pedestal:Exists() == true, "Original Q5 pedestal must remain intact")
    end,

    ["MC_PRE_PICKUP_MORPH sanitizes ignoreModifiers=true external morphs and protects live Q5 pedestals"] = function()
        local _, _, Registry = setupEnv()
        T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 0 })
        local magDef = Registry.GetByKey("magdalene")
        local isaacDef = Registry.GetByKey("isaac")

        local normalPickup = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_SAD_ONION, Vector(320, 280))
        local redirected = T.FireCallback(
            ModCallbacks.MC_PRE_PICKUP_MORPH,
            normalPickup.Variant,
            normalPickup,
            EntityType.ENTITY_PICKUP,
            PickupVariant.PICKUP_COLLECTIBLE,
            magDef.itemId,
            false,
            false,
            true
        )
        assert(type(redirected) == "table", "ignoreModifiers=true morph into foreign relic must still be redirected")
        assert(#redirected == 3 and redirected[4] == nil and redirected[5] == nil and redirected[6] == nil,
            "MC_PRE_PICKUP_MORPH must return a strict 3-element table with zero trailing holes")
        assert(not Registry.IsApexRelic(redirected[3]), "Redirected item must not be an Apex Relic")

        -- Live Q5 pedestal resists external morph even with ignoreModifiers=true
        local q5Pickup = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, isaacDef.itemId, Vector(320, 280))
        q5Pickup:GetData().ApexIsQ5 = true
        local blocked = T.FireCallback(
            ModCallbacks.MC_PRE_PICKUP_MORPH,
            q5Pickup.Variant,
            q5Pickup,
            EntityType.ENTITY_PICKUP,
            PickupVariant.PICKUP_COLLECTIBLE,
            CollectibleType.COLLECTIBLE_BREAKFAST,
            false,
            false,
            true
        )
        assert(blocked == false, "Live Q5 pedestal must block external morph even when ignoreModifiers=true")
    end,

    ["ineligible pedestals do not consume cached pool context and stale seeds expire"] = function()
        local PoolManager, SaveManager, Registry = setupEnv()
        local p1 = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 0 })
        local slot = SaveManager.GetPlayerSlotKey(p1)
        local genesisId = Registry.GetByKey("isaac").itemId
        local passSeed = findSeedMatchingThreshold(PoolManager, ItemPoolType.POOL_SECRET, "standard", true)

        -- Same-frame Decrease=true pool draw, followed by an empty and a touched pedestal before the real one
        ItemPool:GetCollectible(ItemPoolType.POOL_SECRET, true, 8880, CollectibleType.COLLECTIBLE_SAD_ONION)
        local emptyPickup = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, 0, Vector(200, 200), { seed = 8881 })
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_INIT, emptyPickup.Variant, emptyPickup)
        local touchedPickup = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_INNER_EYE, Vector(240, 200), { seed = 8882, touched = true })
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_INIT, touchedPickup.Variant, touchedPickup)

        -- The real eligible pedestal on the same frame still receives the cached POOL_SECRET context
        local realPickup = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_MAGIC_MUSHROOM, Vector(320, 280), { seed = passSeed })
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_INIT, realPickup.Variant, realPickup)
        assert(realPickup.SubType == genesisId, "Ineligible pedestals must not steal same-frame cached pool context")
        assert(SaveManager.HasRelicSpawned(slot) == true)

        -- Stale seed entry older than 1 frame must expire without ascending
        local PoolManager2, SaveManager2 = setupEnv()
        local p2 = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 0 })
        local slot2 = SaveManager2.GetPlayerSlotKey(p2)
        local staleSeed = findSeedMatchingThreshold(PoolManager2, ItemPoolType.POOL_SECRET, "standard", true)
        ItemPool:GetCollectible(ItemPoolType.POOL_SECRET, true, staleSeed, CollectibleType.COLLECTIBLE_SAD_ONION)
        T.AdvanceFrames(2)
        local latePickup = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_SAD_ONION, Vector(320, 280), { seed = staleSeed })
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_INIT, latePickup.Variant, latePickup)
        assert(latePickup.SubType == CollectibleType.COLLECTIBLE_SAD_ONION, "Stale cached seed (>1 frame old) must not ascend")
        assert(SaveManager2.HasRelicSpawned(slot2) == false)
    end,

    ["cancelled Lemegeton MC_PRE_USE_ITEM auto-expires next frame and on new room"] = function()
        local PoolManager, SaveManager, Registry = setupEnv()
        local p1 = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 0 })
        local slot = SaveManager.GetPlayerSlotKey(p1)
        local genesisId = Registry.GetByKey("isaac").itemId
        local passSeed = findSeedMatchingThreshold(PoolManager, ItemPoolType.POOL_SECRET, "standard", true)

        -- Simulate another mod cancelling Lemegeton so MC_USE_ITEM never fires
        T.FireCallback(ModCallbacks.MC_PRE_USE_ITEM, CollectibleType.COLLECTIBLE_LEMEGETON, CollectibleType.COLLECTIBLE_LEMEGETON, RNG(), p1, 0, ActiveSlot.SLOT_PRIMARY, 0)
        ItemPool:GetCollectible(ItemPoolType.POOL_SECRET, true, 9100, CollectibleType.COLLECTIBLE_SPOON_BENDER)
        local blockedPickup = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_SPOON_BENDER, Vector(320, 280), { seed = 9100 })
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_INIT, blockedPickup.Variant, blockedPickup)
        assert(blockedPickup.SubType == CollectibleType.COLLECTIBLE_SPOON_BENDER)
        assert(SaveManager.HasRelicSpawned(slot) == false)

        -- Next frame: ignoredItemDepth must have auto-expired cleanly
        T.AdvanceFrames(1)
        ItemPool:GetCollectible(ItemPoolType.POOL_SECRET, true, passSeed, CollectibleType.COLLECTIBLE_SAD_ONION)
        local nextFramePickup = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_SAD_ONION, Vector(320, 280), { seed = passSeed })
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_INIT, nextFramePickup.Variant, nextFramePickup)
        assert(nextFramePickup.SubType == genesisId, "Cancelled Lemegeton must not latch ignoredItemDepth into next frame")
        assert(SaveManager.HasRelicSpawned(slot) == true)

        -- Also verify MC_POST_NEW_ROOM resets cancelled Lemegeton on the very same frame
        local PoolManager2, SaveManager2, Registry2 = setupEnv()
        local p2 = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 0 })
        local slot2 = SaveManager2.GetPlayerSlotKey(p2)
        local genesisId2 = Registry2.GetByKey("isaac").itemId
        local passSeed2 = findSeedMatchingThreshold(PoolManager2, ItemPoolType.POOL_SECRET, "standard", true)
        T.FireCallback(ModCallbacks.MC_PRE_USE_ITEM, CollectibleType.COLLECTIBLE_LEMEGETON, CollectibleType.COLLECTIBLE_LEMEGETON, RNG(), p2, 0, ActiveSlot.SLOT_PRIMARY, 0)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        ItemPool:GetCollectible(ItemPoolType.POOL_SECRET, true, passSeed2, CollectibleType.COLLECTIBLE_SAD_ONION)
        local newRoomPickup = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_SAD_ONION, Vector(320, 280), { seed = passSeed2 })
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_INIT, newRoomPickup.Variant, newRoomPickup)
        assert(newRoomPickup.SubType == genesisId2, "MC_POST_NEW_ROOM must clear cancelled Lemegeton depth even on same frame")
        assert(SaveManager2.HasRelicSpawned(slot2) == true)
    end,

    ["fallback Flip deduplication tracks kept Q5 entity replacement by GetPtrHash"] = function()
        local _, SaveManager, Registry = setupEnv()
        local tLazA = T.CreatePlayer(PlayerType.PLAYER_LAZARUS_B, { controllerIndex = 0 })
        local tLazSlot = SaveManager.GetPlayerSlotKey(tLazA)
        local hourglassId = Registry.GetByKey("t_lazarus").itemId

        -- First pickup is untagged duplicate; second is the real ApexIsQ5 pedestal -> replacement updates kept table
        local untaggedDup = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, hourglassId, Vector(300, 280), { seed = 9501 })
        local realQ5 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, hourglassId, Vector(360, 280), { seed = 9502 })
        realQ5:GetData().ApexOwnerSlotKey = tLazSlot
        realQ5:GetData().ApexIsQ5 = true
        -- Non-relic ghost overlapping the kept realQ5 (at 360,280) must be removed; untagged position (300,280) should not falsely trigger
        local ghostOnReal = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_SAD_ONION, Vector(360, 280), { seed = 9503 })
        local bystanderAtOld = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_INNER_EYE, Vector(300, 280), { seed = 9504 })

        -- Standalone MC_USE_ITEM(FLIP) with no MC_PRE_USE_ITEM triggers fallback deduplication
        T.FireCallback(ModCallbacks.MC_USE_ITEM, CollectibleType.COLLECTIBLE_FLIP, CollectibleType.COLLECTIBLE_FLIP, RNG(), tLazA, 0, ActiveSlot.SLOT_PRIMARY, 0)

        assert(untaggedDup:Exists() == false, "Untagged duplicate must be removed in favor of ApexIsQ5 pedestal")
        assert(realQ5:Exists() == true, "Real ApexIsQ5 pedestal must be kept")
        assert(ghostOnReal:Exists() == false, "Ghost overlapping replacement kept Q5 pedestal must be removed")
        assert(bystanderAtOld:Exists() == true, "Pedestal at removed duplicate's position must not be removed")
    end,

    ["Death Certificate injection spawns only active uncollected players' relics once per visit"] = function()
        local PoolManager, SaveManager, Registry = setupEnv()
        local p1 = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 0 })
        local slot1 = SaveManager.GetPlayerSlotKey(p1)
        local genesisId = Registry.GetByKey("isaac").itemId

        -- Outside Death Certificate dimension -> spawns 0
        T.SetDimension(Dimension.NORMAL)
        assert(PoolManager.TryInjectDeathCertificate() == 0)

        -- Inside Death Certificate dimension -> spawns exactly 1 pedestal (Genesis Die)
        T.SetDimension(Dimension.DEATH_CERTIFICATE)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        local dcPickups = Isaac.FindByType(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE)
        assert(#dcPickups == 1)
        assert(dcPickups[1].SubType == genesisId)
        assert(dcPickups[1]:GetData().ApexOwnerSlotKey == slot1)
        assert(dcPickups[1]:GetData().ApexDeathCertificate == true)

        -- Second call in same DC visit does not duplicate
        assert(PoolManager.TryInjectDeathCertificate() == 0)
        assert(#Isaac.FindByType(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE) == 1)

        -- No foreign relics exist anywhere
        for _, p in ipairs(dcPickups) do
            assert(p.SubType == genesisId)
        end

        -- Already collected player gets 0 pedestals on a fresh DC visit
        T.SetDimension(Dimension.NORMAL)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        T.ClearRoomEntities()
        SaveManager.MarkRelicCollected(slot1)
        T.SetDimension(Dimension.DEATH_CERTIFICATE)
        assert(PoolManager.TryInjectDeathCertificate() == 0)
    end,

    ["receiving a foreign Apex Relic does not mark player slot collected so own relic remains obtainable"] = function()
        local collectedEvents = {}
        local PoolManager, SaveManager, Registry = setupEnv({
            onRelicCollected = function(player, relicDef)
                collectedEvents[#collectedEvents + 1] = { player = player, key = relicDef.key }
            end,
        })

        local p1 = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 0 })
        local slot1 = SaveManager.GetPlayerSlotKey(p1)
        local magDef = Registry.GetByKey("magdalene")
        local isaacDef = Registry.GetByKey("isaac")

        -- Simulate console giveitem granting Magdalene's relic to Isaac
        p1:AddCollectible(magDef.itemId, 0, true)
        assert(SaveManager.HasRelicCollected(slot1) == false, "Foreign Apex Relic must NOT mark Isaac's slot collected")
        assert(#collectedEvents == 0, "Foreign Apex Relic must NOT fire onRelicCollected")

        -- Isaac can still naturally ascend and collect Genesis Die
        local passSeed = findSeedMatchingThreshold(PoolManager, ItemPoolType.POOL_SECRET, "standard", true)
        local pickup = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_SAD_ONION, Vector(320, 280), { seed = passSeed })
        assert(PoolManager.TryAscendPickup(pickup, ItemPoolType.POOL_SECRET) == true)
        assert(pickup.SubType == isaacDef.itemId)

        p1:AddCollectible(isaacDef.itemId, 0, true)
        assert(SaveManager.HasRelicCollected(slot1) == true, "Own Apex Relic must mark Isaac's slot collected")
        assert(#collectedEvents == 1 and collectedEvents[1].key == "isaac")
    end,

    ["natural pedestal retains ApexOwnerSlotKey across GetData wipe and Save and Continue for same-character co-op"] = function()
        local PoolManager, SaveManager, Registry, mod = setupEnv()
        local p1 = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 0 })
        local p2 = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 1 })
        local slot1 = SaveManager.GetPlayerSlotKey(p1)
        local isaacDef = Registry.GetByKey("isaac")

        local passSeed = findSeedMatchingThreshold(PoolManager, ItemPoolType.POOL_SECRET, "standard", true)
        local pickup = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_SAD_ONION, Vector(320, 280), { seed = passSeed })
        assert(PoolManager.TryAscendPickup(pickup, ItemPoolType.POOL_SECRET) == true)
        assert(pickup.SubType == isaacDef.itemId)
        local seedKey = tostring(pickup.InitSeed)
        assert(SaveManager.GetRunState().naturalPedestals[seedKey] ~= nil, "Expected naturalPedestals persisted on ascend")

        -- Save & Continue across a fresh Lua VM (fresh entity with same InitSeed & empty GetData)
        local savedSeed = pickup.InitSeed
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        local savedJson = mod:LoadData()

        T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
        local reloadedMod = RegisterMod("ApexRelicsPoolTest", 1)
        reloadedMod:SaveData(savedJson)
        loadFresh("scripts.core.compat")
        Registry = loadFresh("scripts.core.registry")
        Registry.ResolveItemIds()
        SaveManager = loadFresh("scripts.core.save_manager")
        SaveManager.Init(reloadedMod)
        PoolManager = loadFresh("scripts.core.pool_manager")
        PoolManager.Init(reloadedMod)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)

        local p1Reload = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 0 })
        local p2Reload = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 1 })
        local reloadedPickup = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, isaacDef.itemId, Vector(320, 280), { seed = savedSeed })

        -- Same-character P2 Isaac must STILL be rejected from P1's natural pedestal
        assert(PoolManager.IsAllowedOwner(reloadedPickup, p2Reload) == false, "Same-character P2 must still be rejected after Save & Continue")
        local colP2 = T.FireCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, reloadedPickup.Variant, reloadedPickup, p2Reload, false)
        assert(colP2 == false, "MC_PRE_PICKUP_COLLISION must block same-character P2 after GetData wipe")

        -- P1 Isaac is allowed and picking it up clears naturalPedestals entry
        assert(PoolManager.IsAllowedOwner(reloadedPickup, p1Reload) == true)
        local colP1 = T.FireCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, reloadedPickup.Variant, reloadedPickup, p1Reload, false)
        assert(colP1 ~= false)
        p1Reload:AddCollectible(isaacDef.itemId, 0, true)
        assert(SaveManager.HasRelicCollected(slot1) == true)
        assert(SaveManager.GetRunState().naturalPedestals[seedKey] == nil, "Expected naturalPedestals entry deleted on pickup")
    end,
}
